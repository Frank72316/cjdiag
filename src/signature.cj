package cjdiag

import std.collection.*

/** An API document's stable ID, declaring type and Cangjie declaration. */
public class ApiEntry {
    public ApiEntry(public let id: String, public let owner: String, public let declaration: String) {}
}

private class SigEntry {
    SigEntry(let doc: ApiEntry, let name: String, let kind: String, let isStatic: Bool,
             let params: ArrayList<SigArgument>) {}

    func fit(args: ArrayList<SigArgument>, required: String, baselineRank: Int64): SignatureHit {
        let diff = params.size - args.size
        let arity = if (diff > 0) { -4 * diff } else { 4 * diff }
        var labels: Int64 = 0
        var types: Int64 = 0
        var prefix: Int64 = 0
        for (i in 0..params.size) {
            let p = params[i]
            if (!required.isEmpty() && p.label == required) { prefix = 5 }
            if (i >= args.size) { continue }
            let a = args[i]
            if (!a.label.isEmpty()) { labels += if (a.label == p.label) { 4 } else { -2 } }
            if (!a.typeName.isEmpty() && a.typeName == p.typeName) { types += 3 }
            if (p.typeName == "Collection" && ["Array", "ArrayList", "HashSet", "TreeSet"].contains(a.typeName)) {
                types++
            }
        }
        SignatureHit(doc.id, doc.owner, doc.declaration, baselineRank, arity, labels, types, prefix)
    }
}

private func sigParse(doc: ApiEntry): ?SigEntry {
    let t = SigTokens(doc.declaration)
    if (!t.scan()) { return None }
    var isStatic = false
    for (i in 0..t.items.size) {
        let key = t.word(i)
        if (key == "operator") { return None }
        if (key == "static") { isStatic = true; continue }
        if (key == "const" && ["init", "func"].contains(t.word(i + 1))) { continue }
        if (!["init", "func", "prop", "let", "const"].contains(key)) { continue }
        let name = if (key == "init") { i } else { i + 1 }
        if (!t.isName(name)) { return None }
        let kind = if (key == "init" || key == "func") { key } else { "prop" }
        let params = ArrayList<SigArgument>()
        if (kind != "prop") {
            let open = t.callOpen(name)
            if (open < 0) { return None }
            for ((first, end) in t.parts(open)) {
                let named = t.word(first + 1) == "!" && t.word(first + 2) == ":"
                let colon = if (named) { first + 2 } else { first + 1 }
                let typ = if (colon < end && t.word(colon) == ":") { colon + 1 } else { first }
                let label = if (named) { t.word(first) } else { "" }
                params.add(SigArgument(label, sigTypeName(t, typ)))
            }
        }
        return Some(SigEntry(doc, t.word(name), kind, isStatic, params))
    }
    None
}

private func sigRequired(message: String): String {
    let prefix = "missing argument prefix '"
    let start = message.indexOf(prefix) ?? -1
    if (start < 0) { return "" }
    let rest = message[start + prefix.size..message.size]
    let end = rest.indexOf(":'") ?? -1
    if (end < 0) { "" } else { rest[0..end] }
}

// Stable insertion keeps only three candidates; a tie preserves catalog order.
private func sigInsert(hits: ArrayList<SignatureHit>, hit: SignatureHit) {
    if (hits.size == 3 && !hit.betterThan(hits[2])) { return }
    if (hits.size < 3) { hits.add(hit) }
    var j = hits.size - 1
    while (j > 0 && hit.betterThan(hits[j - 1])) {
        hits[j] = hits[j - 1]
        j--
    }
    hits[j] = hit
}

/** Reusable, read-only index. Parse a caller-supplied catalog once for a batch. */
public class SignatureIndex {
    private let owners = HashSet<String>()
    private let groups = HashMap<String, ArrayList<SigEntry>>()

    public init(catalog: Array<ApiEntry>) {
        let seen = HashSet<String>()
        for (doc in catalog) {
            if (doc.id.trimAscii().isEmpty() || doc.owner.trimAscii().isEmpty() || seen.contains(doc.id)) {
                continue
            }
            owners.add(doc.owner)
            if (let Some(entry) <- sigParse(doc)) {
                seen.add(doc.id)
                if (!groups.contains(entry.name)) { groups[entry.name] = ArrayList<SigEntry>() }
                groups[entry.name].add(entry)
            }
        }
    }

    // A typo is eligible only if both the source binding and the exact cjc
    // message agree on the receiver. This is independent of the ranking API.
    func correctedMember(source: String, t: SigTokens, at: Int64, d: Diagnostic): ?(String, String, Bool) {
        if (at < 2 || !t.isName(at) || t.word(at - 1) != "." || !t.isName(at - 2) || t.word(at - 3) == "." ||
            groups.isEmpty() || groups.size > 4096 || t.word(at).size > 96) { return None }
        let model = SigSource(t, owners, source)
        let locals = model.locals(at)
        let owner = locals.get(t.word(at - 2)) ?? return None
        if (owner.isEmpty() || !owners.contains(owner) || owner.size > 96) { return None }
        let name = t.word(at)
        var agrees = false
        for (kind in ["struct", "class"]) {
            let expected = "'" + name + "' is not a member of " + kind + " '" + owner
            if (d.message == expected + "'" || (d.message.startsWith(expected + "<") && d.message.endsWith(">'"))) {
                agrees = true
            }
        }
        if (!agrees || t.word(at + 1) == "<") { return None }
        let called = t.word(at + 1) == "("
        let args = if (called) {
            model.arguments(SigCall(name, "func", at, at - 2, at + 1, at, at + 1), locals)
        } else { ArrayList<SigArgument>() }
        var candidate = ""
        var property = false
        for ((member, entries) in groups) {
            if (member != name && !oneChange(member, name, minimum: 3)) { continue }
            for (entry in entries) {
                if (entry.doc.owner != owner || entry.isStatic || entry.kind == "init") { continue }
                if (member == name) { return None }
                if (entry.kind == "func" && !called) { continue }
                if (entry.params.size != args.size) { continue }
                var compatible = true
                for (j in 0..args.size) {
                    let p = entry.params[j]
                    let a = args[j]
                    if (p.label != a.label || (!a.typeName.isEmpty() && !p.typeName.isEmpty() &&
                        !["T", "K", "V", "E"].contains(p.typeName) && p.typeName != a.typeName)) { compatible = false }
                }
                if (!compatible) { continue }
                let isProperty = entry.kind == "prop"
                if (!candidate.isEmpty() && (candidate != member || property != isProperty)) { return None }
                candidate = member
                property = isProperty
            }
        }
        if (candidate.isEmpty()) { return None }
        Some((owner, candidate, property))
    }

    private func choices(site: SigCall, args: ArrayList<SigArgument>, baseline: Array<String>,
                         required: String, owner: String, isStatic: Bool, useOwner: Bool): Array<SignatureHit> {
        let hits = ArrayList<SignatureHit>()
        for (entry in groups[site.name]) {
            if (entry.kind != site.kind || (site.kind != "init" && entry.isStatic != isStatic)) { continue }
            if (useOwner && entry.doc.owner != owner) { continue }
            let prior = (baseline.indexOf(entry.doc.id) ?? -1) + 1
            sigInsert(hits, entry.fit(args, required, prior))
        }
        hits.toArray()
    }

    /** Return up to three IDs. Disable useOwner only to compare against unconstrained matching. */
    public func rank(source: String, diagnostics: Array<Diagnostic>, baseline: Array<String>,
                     useOwner!: Bool = true): Array<String> {
        explainRank(source, diagnostics, baseline, useOwner: useOwner).ids
    }

    /** Explain the same ranking with per-call score components or a fallback reason. */
    public func explainRank(source: String, diagnostics: Array<Diagnostic>, baseline: Array<String>,
                            useOwner!: Bool = true): SignatureReport {
        selectEvidence(source, diagnostics, baseline, useOwner, false)
    }

    // A failed empty function call can be a property read. This extra check
    // is only for diagnostic explanations. Keep the ranking API reproducible.
    func forAnalysis(source: String, diagnostics: Array<Diagnostic>): SignatureReport {
        selectEvidence(source, diagnostics, [], true, true)
    }

    private func selectEvidence(source: String, diagnostics: Array<Diagnostic>, baseline: Array<String>,
                                useOwner: Bool, allowProperties: Bool): SignatureReport {
        let count = if (baseline.size < 3) { baseline.size } else { 3 }
        let original = baseline[0..count].clone()
        let fallback = { reason: String => SignatureReport(original, useOwner, [], reason) }
        if (groups.isEmpty()) { return fallback("empty_catalog") }
        var semantic = false
        for (d in diagnostics) {
            if (d.severity == "error" && d.code.startsWith("sema_")) { semantic = true; break }
        }
        if (!semantic) { return fallback("no_semantic_error") }
        let tokens = SigTokens(source)
        if (!tokens.scan()) { return fallback("unsupported_source") }
        let model = SigSource(tokens, owners, source)
        let selected = HashSet<Int64>()
        let evidence = ArrayList<SignatureEvidence>()
        var reason = "no_call"
        for (d in diagnostics) {
            if (d.severity != "error" || !d.code.startsWith("sema_")) { continue }
            let i = model.locate(d)
            if (i < 0 || !selected.add(i)) { continue }
            let site = model.sites[i]
            let bindings = model.locals(site.index)
            let (owner, isStatic) = model.receiverType(site, bindings)
            if (useOwner && !owners.contains(owner)) {
                if (reason == "no_call") { reason = "unknown_owner" }
                continue
            }
            reason = "no_matching_signature"
            if (!groups.contains(site.name)) { continue }
            let args = model.arguments(site, bindings)
            var hits = choices(site, args, original, sigRequired(d.message), owner, isStatic, useOwner)
            var kind = site.kind
            if (allowProperties && hits.isEmpty() && d.code == "sema_no_match_operator_function_call" &&
                site.kind == "func" && site.open >= 0 && tokens.items[site.open].pair == site.open + 1 && !isStatic) {
                let propertySite = SigCall(site.name, "prop", site.index, site.receiver, -1, site.start, site.end)
                hits = choices(propertySite, args, original, "", owner, false, true)
                kind = "prop"
            }
            if (!hits.isEmpty()) {
                evidence.add(SignatureEvidence(d.line, d.column, owner, site.name, kind, hits))
            }
        }
        if (evidence.isEmpty()) { return fallback(reason) }
        let ids = sigMerge(evidence, original)
        SignatureReport(ids, useOwner, evidence.toArray(), "")
    }
}

// Give distinct diagnosed calls a turn before alternate overloads.
private func sigMerge(evidence: ArrayList<SignatureEvidence>, original: Array<String>): Array<String> {
    let result = ArrayList<String>()
    for (rank in 0..3) {
        for (site in evidence) {
            let hits = site.hits
            if (rank < hits.size && !result.contains(hits[rank].id)) { result.add(hits[rank].id) }
            if (result.size == 3) { return result.toArray() }
        }
    }
    for (id in original) {
        if (!result.contains(id)) { result.add(id) }
        if (result.size == 3) { break }
    }
    result.toArray()
}

/** Match semantic diagnostics to documented API signatures, falling back to baseline IDs. */
public func rankApiSignatures(source: String, diagnostics: Array<Diagnostic>, catalog: Array<ApiEntry>,
                              baseline: Array<String>, useOwner!: Bool = true): Array<String> {
    SignatureIndex(catalog).rank(source, diagnostics, baseline, useOwner: useOwner)
}
