package cjdiag

import std.collection.*

class SigCall {
    SigCall(let name: String, let kind: String, let index: Int64, let receiver: Int64,
            let open: Int64, let start: Int64, let end: Int64) {}
}

class SigFunction {
    SigFunction(let name: String, let open: Int64, let body: Int64, let result: String) {}
}

class SigArgument {
    SigArgument(let label: String, let typeName: String) {}
}

func sigTypeName(t: SigTokens, i: Int64): String {
    if (t.word(i) == "?") { return "Option" }
    if (t.word(i) == "(" && t.word(t.items[i].pair + 1) == "->") { return "Function" }
    if (t.isName(i)) { t.word(i) } else { "" }
}

private func sigNumber(v: String, fractional: Bool): String {
    let lower = v.toAsciiLower()
    for (width in ["8", "16", "32", "64"]) {
        if (lower.endsWith("i" + width)) { return "Int" + width }
        if (lower.endsWith("u" + width)) { return "UInt" + width }
        if (width != "8" && lower.endsWith("f" + width)) { return "Float" + width }
    }
    if (fractional) { "Float64" } else { "Int64" }
}

private func sigDigit(v: String): Bool { v.size > 0 && v[0] >= 48 && v[0] <= 57 }

// A deliberately narrow source model. It infers the outer type name of
// simple expressions, without invoking a compiler or evaluating the source.
class SigSource {
    let sites = ArrayList<SigCall>()
    private let functions = ArrayList<SigFunction>()
    private let constructors = HashMap<Int64, String>()
    private let owners: HashSet<String>
    private let t: SigTokens
    private let positions: SourceIndex

    init(tokens: SigTokens, owners: HashSet<String>, source: String) {
        t = tokens
        positions = SourceIndex(source)
        this.owners = owners
        for (i in 0..t.items.size) {
            if (t.word(i) == "func") { recordFunction(i + 1) }
            if (t.isName(i)) { recordSite(i) }
        }
    }

    private func recordFunction(i: Int64) {
        let open = t.callOpen(i)
        if (open < 0 || !t.isName(i)) { return }
        let after = t.items[open].pair + 1
        var body = after
        while (body < t.items.size && !["{", ";", "func", "}"].contains(t.word(body))) { body++ }
        if (t.word(body) == "{") {
            let result = if (t.word(after) == ":") { sigTypeName(t, after + 1) } else { "" }
            functions.add(SigFunction(t.word(i), open, body, result))
        }
    }

    private func recordSite(i: Int64) {
        let member = t.word(i - 1) == "."
        if (!member && (!owners.contains(t.word(i)) || t.word(i - 1) == "func")) { return }
        let open = t.callOpen(i)
        if (!member && open < 0) { return }
        let receiver = if (member) { i - 2 } else { i }
        if (receiver < 0) { return }
        var first = receiver
        if (t.word(receiver) == ")") {
            let f = t.items[receiver].pair - 1
            if (t.isName(f)) { first = f }
        }
        let last = if (open < 0) { i } else { t.items[open].pair }
        if (!member) { constructors[last] = t.word(i) }
        let name = if (member) { t.word(i) } else { "init" }
        let kind = if (!member) { "init" } else if (open < 0) { "prop" } else { "func" }
        sites.add(SigCall(name, kind, i, receiver, open, t.items[first].start, t.items[last].end))
    }

    private func tupleSite(d: Diagnostic, at: Int64): Int64 {
        // A tuple pattern diagnostic can precede its initializer.
        for (i in 0..t.items.size) {
            if (t.items[i].line != d.line || t.word(i) != "let" || t.word(i + 1) != "(") { continue }
            let eq = t.items[i + 1].pair + 1
            if (t.word(eq) != "=" || at < t.items[i].start || at >= t.items[eq].start) { continue }
            var found: Int64 = -1
            for (j in 0..sites.size) {
                let name = sites[j].index
                if (name > eq && t.items[name].line == d.line) {
                    if (found >= 0) { return -1 }
                    found = j
                }
            }
            return found
        }
        -1
    }

    // Prefer the innermost call that contains this error. If the compiler
    // reports an undeclared name, that name itself must be the member.
    func locate(d: Diagnostic): Int64 {
        let at = if (let Some(location) <- positions.locate(d.line, d.column)) {
            location.byteOffset
        } else { return -1 }
        if (!t.covers(at)) { return -1 }
        var best: Int64 = -1
        for (i in 0..sites.size) {
            let site = sites[i]
            if (at < site.start || at >= site.end) { continue }
            let method = t.items[site.index]
            if (d.code == "sema_undeclared_identifier" && (at < method.start || at >= method.end)) {
                continue
            }
            if (d.code == "sema_mismatched_types" && site.open >= 0 && at == site.start) {
                let next = t.word(t.items[site.open].pair + 1)
                if (["+", "-", "*", "/", "%", "<", ">", "&", "|", "."].contains(next)) { continue }
            }
            if (best < 0 || site.end - site.start < sites[best].end - sites[best].start) { best = i }
        }
        if (best < 0 && d.code == "sema_tuple_pattern_not_match") { return tupleSite(d, at) }
        best
    }

    private func declaredType(name: String, called: Bool): String {
        var result = ""
        var known = false
        for (f in functions) {
            if (f.name != name) { continue }
            if (known) { return "" }
            known = true
            result = if (called) { f.result } else { "Function" }
        }
        result
    }

    private func infer(i: Int64, bindings: HashMap<String, String>): String {
        let v = t.word(i)
        if (v.startsWith("\"")) { return "String" }
        if (v.startsWith("'") || (v == "r" && t.word(i + 1).startsWith("'"))) { return "Rune" }
        if (v == "[") { return "Array" }
        if (v == "{") { return "Function" }
        if (v == "true" || v == "false") { return "Bool" }
        if (v == "Some" || v == "None") { return "Option" }
        let n = if (v == "-") { i + 1 } else { i }
        if (sigDigit(t.word(n))) {
            if (t.word(n + 1) == "." && sigDigit(t.word(n + 2))) { return sigNumber(t.word(n + 2), true) }
            return sigNumber(t.word(n), false)
        }
        if (bindings.contains(v)) {
            // A bound member or subscript result need not have the receiver's type.
            if (t.word(i + 1) == "." || t.word(i + 1) == "[") { return "" }
            return bindings[v]
        }
        if (owners.contains(v)) {
            let open = t.callOpen(i)
            if (open >= 0 && t.word(t.items[open].pair + 1) == ".") { return "" }
            if (t.word(i + 1) == "." && t.callOpen(i + 2) >= 0) { return "" }
            return v
        }
        if (["Byte", "Rune", "Bool", "Int8", "Int16", "Int32", "Int64",
            "UInt8", "UInt16", "UInt32", "UInt64", "Float16", "Float32", "Float64"].contains(v)) {
            return v
        }
        declaredType(v, t.callOpen(i) >= 0)
    }

    // Loop and lambda parameters shadow a same-named outer binding even if
    // their type is unavailable. Restrict the pattern to a simple identifier.
    private func blockParameters(open: Int64, result: HashMap<String, String>) {
        if (t.word(open - 1) == ")") {
            let left = t.items[open - 1].pair
            if (t.word(left - 1) == "for" && t.isName(left + 1) && t.word(left + 2) == "in") {
                result[t.word(left + 1)] = ""
            }
        }
        var i = open + 1
        let pending = ArrayList<(String, String)>()
        while (t.isName(i)) {
            let name = t.word(i)
            i++
            var typ = ""
            if (t.word(i) == ":") {
                typ = sigTypeName(t, i + 1)
                i++
                while (i < t.items[open].pair && !["=>", ",", ";", "{"].contains(t.word(i))) {
                    if (t.items[i].pair > i) { i = t.items[i].pair }
                    i++
                }
            }
            pending.add((name, typ))
            if (t.word(i) == "=>") {
                for ((key, value) in pending) { result[key] = value }
                break
            }
            if (t.word(i) != ",") { break }
            i++
        }
    }

    // Only blocks enclosing the use can contribute a declaration. Store even
    // unknown types, so a new binding shadows an older one of the same name.
    func locals(use: Int64): HashMap<String, String> {
        let result = HashMap<String, String>()
        let visible = HashSet<Int64>()
        var body = t.items[use].block
        while (body >= 0) {
            visible.add(body)
            body = t.items[body].block
        }
        var begin: Int64 = 0
        for (f in functions) {
            if (visible.contains(f.body) && f.body > begin) {
                begin = f.body
                for ((first, end) in t.parts(f.open)) {
                    for (k in first + 1..end) {
                        if (t.word(k) == ":") {
                            result[t.word(first)] = sigTypeName(t, k + 1)
                            break
                        }
                    }
                }
            }
        }
        for (i in begin..use) {
            if (visible.contains(i)) { blockParameters(i, result) }
            if (!visible.contains(t.items[i].block) || (t.word(i) != "let" && t.word(i) != "var")) { continue }
            if (t.word(i + 1) == "(") {
                for (j in i + 2..t.items[i + 1].pair) {
                    if (t.isName(j) && ["(", ","].contains(t.word(j - 1))) { result[t.word(j)] = "" }
                }
            }
            if (!t.isName(i + 1)) { continue }
            let sep = t.word(i + 2)
            let typ = if (sep == ":") { sigTypeName(t, i + 3) }
                else if (sep == "=") { infer(i + 3, result) } else { "" }
            result[t.word(i + 1)] = typ
        }
        result
    }

    func receiverType(site: SigCall, bindings: HashMap<String, String>): (String, Bool) {
        let receiver = t.word(site.receiver)
        if (bindings.contains(receiver)) { return (bindings[receiver], false) }
        if (site.kind == "init") { return (receiver, false) }
        if (receiver == ")") {
            if (constructors.contains(site.receiver)) { return (constructors[site.receiver], false) }
            let called = t.items[site.receiver].pair - 1
            return (declaredType(t.word(called), true), false)
        }
        let isStatic = site.kind != "init" && owners.contains(receiver)
        if (isStatic) { return (receiver, true) }
        (infer(site.receiver, bindings), false)
    }

    func arguments(site: SigCall, bindings: HashMap<String, String>): ArrayList<SigArgument> {
        let args = ArrayList<SigArgument>()
        for ((first, end) in t.parts(site.open)) {
            let named = t.word(first + 1) == ":"
            let label = if (named) { t.word(first) } else { "" }
            let i = if (named) { first + 2 } else { first }
            var typ = infer(i, bindings)
            for (j in i..end) {
                if (t.word(j) == "." && t.word(j + 1) == ".") { typ = "Range"; break }
            }
            args.add(SigArgument(label, typ))
        }
        args
    }
}
