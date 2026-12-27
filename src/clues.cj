package cjdiag

import std.collection.*

/**
 * A fact or comparison point in the same source snapshot. Its half-open span
 * selects a token, never a suggested replacement. No source files are opened.
 */
public class SourceClue {
    SourceClue(public let kind: String, public let name: String, public let detail: String,
        public let start: SourcePosition, public let end: SourcePosition) {}
}

// A single insertion, deletion, substitution, or adjacent transposition.
// Compare Unicode scalars, not UTF-8 bytes. Never rank ambiguous alternatives.
private func oneChange(a: String, b: String): Bool {
    if (a == b || a.size > 192 || b.size > 192) { return false }
    let x = a.toRuneArray()
    let y = b.toRuneArray()
    if (x.size < 4 || y.size < 4 || x.size > 48 || y.size > 48) { return false }
    if (x.size > y.size + 1 || y.size > x.size + 1) { return false }
    var i = 0
    while (i < x.size && i < y.size && x[i] == y[i]) { i++ }
    var j = i
    if (x.size == y.size) {
        if (i + 1 < x.size && x[i] == y[i + 1] && x[i + 1] == y[i]) { i++ }
        i++
        j = i
    } else if (x.size > y.size) { i++ } else { j++ }
    while (i < x.size && j < y.size && x[i] == y[j]) { i++; j++ }
    i == x.size && j == y.size
}

class SourceClues {
    private let index: SourceIndex
    let tokens: SigTokens
    private let offsets = HashMap<Int64, Int64>()
    private let functions = ArrayList<Int64>()
    private let bindings = ArrayList<Int64>()
    let enabled: Bool

    init(source: String, positions: SourceIndex, file: String, result: CompileResult) {
        index = positions
        var scan = false
        var names = false
        for (d in result.diagnostics) {
            if (d.file != file || d.severity != "error") { continue }
            if (d.code == "sema_undeclared_identifier") { names = true }
            if (d.code == "sema_wrong_number_of_arguments" || d.code == "sema_mismatched_types" ||
                d.code == "sema_no_match_operator_function_call") { scan = true }
        }
        let bounded = source.size <= 65536 && result.diagnostics.size <= 64
        let required = names || (scan && bounded)
        tokens = SigTokens(if (required) { source } else { "" })
        let valid = required && tokens.scan()
        enabled = bounded && valid
        if (valid) {
            for (i in 0..tokens.items.size) {
                let token = tokens.items[i]
                offsets[token.start] = i
                if (!enabled || !token.identifier) { continue }
                let prev = tokens.word(i - 1)
                if (prev == "func" && token.block < 0) { functions.add(i) }
                if (prev == "let" || prev == "var") { bindings.add(i) }
            }
        }
    }

    func tokenAt(d: Diagnostic): Int64 {
        if (d.severity != "error" || offsets.size == 0) { return -1 }
        if (let Some(position) <- index.locate(d.line, d.column)) {
            return offsets.get(position.byteOffset) ?? -1
        }
        -1
    }

    func identifier(at: Int64, d: Diagnostic): String {
        if (d.code == "sema_undeclared_identifier" && tokens.isName(at)) {
            let name = tokens.word(at)
            if (d.message == "undeclared identifier '" + name + "'") { return name }
        }
        ""
    }

    private func mark(at: Int64, count: Int64, kind: String, name: String, detail: String): Array<SourceClue> {
        if (let Some(start) <- index.atByteOffset(tokens.items[at].start)) {
            if (let Some(last) <- index.atByteOffset(tokens.items[at + count - 1].end)) {
                return [SourceClue(kind, name, detail, start, last)]
            }
        }
        []
    }

    private func ancestor(block: Int64, site: Int64): Bool {
        if (block < 0) { return false }
        var cur = tokens.items[site].block
        while (cur >= 0) {
            if (cur == block) { return true }
            cur = tokens.items[cur].block
        }
        false
    }

    private func nearbyBindings(at: Int64, name: String): Array<SourceClue> {
        var later: Int64 = -1
        var closed: Int64 = -1
        for (i in bindings) {
            if (tokens.word(i) != name || !["=", ":"].contains(tokens.word(i + 1))) { continue }
            let block = tokens.items[i].block
            if (block < 0) { continue }
            if (i > at && later < 0 && ancestor(block, at)) { later = i }
            if (tokens.items[block].pair < at && ancestor(tokens.items[block].block, at)) { closed = i }
        }
        let seen = ArrayList<SourceClue>()
        if (closed >= 0) {
            let block = tokens.items[closed].block
            let endLine = tokens.items[tokens.items[block].pair].line
            seen.add(all: mark(closed, 1, "closed_block", name,
                "这处 " + name + " 在第 ${endLine} 行已经结束的代码块内。"))
        }
        if (later >= 0) {
            seen.add(all: mark(later, 1, "declared_later", name,
                "这处 " + name + " 声明在本次使用之后。请核对使用顺序。"))
        }
        seen.toArray()
    }

    func hasSimilarBinding(at: Int64, name: String): Bool {
        for (i in bindings) {
            if (i < at && ancestor(tokens.items[i].block, at) && oneChange(name, tokens.word(i))) {
                return true
            }
        }
        false
    }

    private func similarLocal(at: Int64, name: String): Array<SourceClue> {
        // Compare direct local reads, not arguments in a declaration, members or labels.
        if (["(", ":", "."].contains(tokens.word(at + 1)) || !["(", ",", "=", "return"].contains(tokens.word(at - 1))) {
            return []
        }
        var candidate: Int64 = -1
        for (i in bindings) {
            if (i >= at || !ancestor(tokens.items[i].block, at)) { continue }
            if (tokens.word(i) == name) { return [] }
            if (!oneChange(name, tokens.word(i))) { continue }
            if (candidate >= 0) { return [] }
            candidate = i
        }
        if (candidate < 0) { return [] }
        let other = tokens.word(candidate)
        mark(candidate, 1, "similar_local", other, "同一作用域附近声明了 " + other + "。请与 " + name + " 对照拼写。")
    }

    // Restrict a parameter comparison to plain declarations. Named, defaulted,
    // variadic, generic or overloaded signatures need a fuller resolver.
    private func parameters(i: Int64): ?Array<String> {
        if (tokens.word(i + 1) != "(") { return None }
        let names = ArrayList<String>()
        for ((start, end) in tokens.parts(i + 1)) {
            if (end != start + 3 || !tokens.isName(start) || tokens.word(start + 1) != ":" ||
                !tokens.isName(start + 2) || tokens.word(start).size > 96 || names.size >= 8) { return None }
            names.add(tokens.word(start))
        }
        Some(names.toArray())
    }

    private func functionClue(at: Int64, typo: Bool, d: Diagnostic): Array<SourceClue> {
        if (!tokens.isName(at) || tokens.word(at + 1) != "(" || tokens.word(at).size > 192 ||
            [".", ":", "func"].contains(tokens.word(at - 1))) { return [] }
        let name = tokens.word(at)
        var candidate: Int64 = -1
        for (i in functions) {
            let same = tokens.word(i) == name
            if (same && typo) { return [] }
            if (same || (typo && oneChange(name, tokens.word(i)))) {
                if (candidate >= 0) { return [] }
                candidate = i
            }
        }
        if (candidate < 0) { return [] }
        let params = parameters(candidate) ?? return []
        let found = tokens.parts(at + 1).size
        let target = tokens.word(candidate)
        if (typo) {
            if (params.size != found) { return [] }
            return mark(candidate, 1, "similar_function", target,
                "文件中有参数个数相同的函数 " + target + "。请与 " + name + " 对照拼写。")
        }
        if (params.size == found || d.hint != expectedCount(params.size, found)) { return [] }
        let check = if (params.size == 0) { "没有形参" } else {
            "形参依次是 " + String.join(params, delimiter: "、")
        }
        let step = if (found < params.size) {
            "还有 " + (params.size - found).toString() + " 个参数需要按题意补充。"
        } else {
            "多传了 " + (found - params.size).toString() + " 个参数，请核对顺序。"
        }
        mark(candidate, 1, "local_parameters", target, target + " 的声明中" + check + "。" + step)
    }

    private func expectedCount(count: Int64, found: Int64): String {
        let unit = if (count == 1) { " argument, found " } else { " arguments, found " }
        "expected ${count}" + unit + found.toString()
    }

    private func argumentClues(at: Int64, d: Diagnostic): Array<SourceClue> {
        if (tokens.word(at) != "(") { return [] }
        let close = tokens.items[at].pair
        if (d.hint == expectedCount(2, 1) && close == at + 5 && tokens.word(at + 2) == "." &&
            tokens.word(at + 3) == "." && tokens.items[at + 2].end == tokens.items[at + 3].start &&
            boundToken(at + 1) && boundToken(at + 4)) {
            return mark(at + 2, 2, "range_argument", "..",
                "两个点把两端连成一个范围，整体只算一个实参。请核对两个形参各自的含义。")
        }
        functionClue(at - 1, false, d)
    }

    private func boundToken(at: Int64): Bool {
        let word = tokens.word(at)
        tokens.isName(at) || (word.size > 0 && word[0] >= 48 && word[0] <= 57)
    }

    private func typeClue(at: Int64, d: Diagnostic): Array<SourceClue> {
        if (!["expected 'Int64', found 'Struct-String'", "expected 'Int64', found 'String'"].contains(d.hint) ||
            !tokens.word(at).startsWith("\"") || tokens.word(at - 1) != "=" || tokens.word(at - 2) != "Int64" ||
            tokens.word(at - 3) != ":" || !tokens.isName(at - 4) || !["let", "var"].contains(tokens.word(at - 5))) {
            return []
        }
        let name = tokens.word(at - 4)
        if (name.size > 96) { return [] }
        mark(at - 2, 1, "type_annotation", "Int64",
            name + " 声明为 Int64。双引号里是文本，去掉引号后还需确认内容是有效的整数表达式。")
    }

    func find(at: Int64, d: Diagnostic, name: String): Array<SourceClue> {
        if (!enabled || at < 0 || d.severity != "error") { return [] }
        if (d.code == "sema_mismatched_types") { return typeClue(at, d) }
        if (d.code == "sema_wrong_number_of_arguments") { return argumentClues(at, d) }
        if (name.isEmpty() || name.size > 192 || tokens.word(at - 1) == ".") { return [] }
        let bindingsFound = nearbyBindings(at, name)
        if (!bindingsFound.isEmpty()) { return bindingsFound }
        if (tokens.word(at + 1) == "(") { return functionClue(at, true, d) }
        similarLocal(at, name)
    }
}
