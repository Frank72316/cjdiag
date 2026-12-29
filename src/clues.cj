package cjdiag

import std.collection.*
import std.unicode.*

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
func oneChange(a: String, b: String, minimum!: Int64 = 4): Bool {
    if (a == b || a.size > 192 || b.size > 192) { return false }
    let x = a.toRuneArray()
    let y = b.toRuneArray()
    if (x.size < minimum || y.size < minimum || x.size > 48 || y.size > 48) { return false }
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
            if (d.code == "sema_invalid_binary_expr" || d.code == "sema_invalid_loop_control" ||
                d.code == "parse_expected_right_delimiter" || d.code == "chir_idx_out_of_bounds" ||
                d.code == "parse_expected_one_of_identifier_or_pattern" || d.code == "sema_need_named_argument" ||
                d.code == "parse_expected_left_paren_after" ||
                d.code == "sema_redefinition" || d.code == "sema_undeclared_type_name" || d.code == "sema_wrong_number_of_arguments" ||
                d.code == "sema_mismatched_types" || d.code == "sema_invalid_access_control" ||
                d.code == "sema_no_match_operator_function_call" || d.code == "sema_cannot_assign_to_immutable" ||
                d.code == "sema_not_member_of" || d.code == "sema_cannot_convert_literal") { scan = true }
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

    func hasCloseAfter(open: SourcePosition, point: SourcePosition): Bool {
        if (!enabled) { return false }
        let k = offsets.get(open.byteOffset) ?? return false
        let partner = tokens.items[k].pair
        partner > k && tokens.items[partner].start >= point.byteOffset
    }

    func isIdentifierAt(point: SourcePosition, name: String): Bool {
        let k = offsets.get(point.byteOffset) ?? return false
        tokens.isName(k) && tokens.word(k) == name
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
                "这处 " + name + " 在第 ${endLine} 行已经结束的代码块内。若只在块内使用，把读取移回块内。若块外也要用，请在外层声明并保证读取前已赋值。"))
        }
        if (later >= 0) {
            seen.add(all: mark(later, 1, "declared_later", name,
                "这处 " + name + " 声明在本次使用之后。请核对使用顺序。"))
        }
        seen.toArray()
    }

    func hasSimilarBinding(at: Int64, name: String): Bool {
        for (i in bindings) {
            if (i < at && ancestor(tokens.items[i].block, at) && nearLocalName(name, tokens.word(i))) {
                return true
            }
        }
        false
    }

    // A binding does not become a candidate while its own initializer is
    // being read. Skip nested calls so a newline inside one is not a boundary.
    private func initializedBefore(binding: Int64, at: Int64): Bool {
        var j = binding + 1
        if (tokens.word(j) == ":") { j += 2 }
        if (tokens.word(j) != "=") { return false }
        j++
        while (j < at) {
            if (tokens.word(j) == ";") { return true }
            let close = tokens.items[j].pair
            if (close >= at) { return false }
            if (close > j) { j = close }
            let next = j + 1
            if (tokens.items[next].line > tokens.items[j].line && tokens.isName(next) &&
                (tokens.isName(j) || [")", "]", "}"].contains(tokens.word(j)) ||
                 tokens.word(j).startsWith("\"") || tokens.word(j).toRuneArray()[0].isNumber())) {
                return true
            }
            j++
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
            if (!nearLocalName(name, tokens.word(i))) { continue }
            if (candidate >= 0) { return [] }
            candidate = i
        }
        if (candidate < 0 || !initializedBefore(candidate, at)) { return [] }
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
                !tokens.isName(start + 2) || tokens.word(start + 2).size > 96 || tokens.word(start).size > 96 || names.size >= 8) { return None }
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
        let step = if (found + 1 == params.size) {
            let (a,_) = tokens.parts(candidate + 1)[found]
            let typ = tokens.word(a + 2)
            let ordinal = (found + 1).toString()
            "请确认已有实参的顺序。若前面的实参都对，第 " + ordinal + " 个形参 " +
                params[found] + " 需要 " + typ + "，请按题意补充这个值。"
        } else if (found < params.size) {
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

    // Match an ordinary assignment statement to a unique, same-block local.
    // A property, parameter, capture, pattern, or shadowed name is not a grant
    // to change the mutability of some other declaration.
    func immutableKeyword(at: Int64): Int64 {
        if (!tokens.isName(at) || at == 0 || tokens.items[at].block < 0 ||
            tokens.word(at - 1) == "." || tokens.word(at).size > 96) { return -1 }
        let line = tokens.items[at].line
        if (tokens.items[at - 1].line == line && !["{", ";"].contains(tokens.word(at - 1))) { return -1 }
        let op = tokens.word(at + 1)
        let simple = op == "=" && tokens.word(at + 2) != "="
        let compound = ["+", "-", "*", "/", "%"].contains(op) && tokens.word(at + 2) == "="
        if (!simple && !compound) { return -1 }
        var candidate: Int64 = -1
        for (i in bindings) {
            if (tokens.word(i) != tokens.word(at)) { continue }
            if (candidate >= 0 || i >= at || tokens.items[i].block != tokens.items[at].block ||
                tokens.word(i - 1) != "let") { return -1 }
            let typed = tokens.word(i + 1) == ":" && tokens.isName(i + 2) && tokens.word(i + 3) == "="
            if (tokens.word(i + 1) != "=" && !typed) { return -1 }
            candidate = i - 1
        }
        candidate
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

    private func valueFacts(at: Int64): Array<SourceClue> {
        let site = expectedValue(tokens, at) ?? return []
        let target = tokens.word(site.typeIndex)
        if (!["Int8", "UInt8", "Int16", "UInt16", "Int32", "UInt32", "Int64", "UInt64", "Bool"].contains(target)) {
            return []
        }
        mark(site.typeIndex, 1, site.kind, target, site.description + " 声明为 " + target + "，请按这个类型提供值。")
    }

    // If there is no unique edit, still tell a reader which use to inspect.
    // These alternatives must never be passed to applyTo as a guessed fix.
    func adviceAt(at: Int64, d: Diagnostic, identifier: String, facts: Array<SourceClue>): Guidance {
        let base = guidance(d)
        if (enabled && d.severity == "error" && at >= 0 && facts.isEmpty()) {
            if (let Some(cause) <- explainExpression(tokens, at, d)) { return cause }
        }
        if (d.code == "sema_mismatched_types" && facts.size == 1 && facts[0].kind == "return_type" &&
            tokens.word(at).startsWith("\"") && d.hint == "expected '" + facts[0].name + "', found 'Struct-String'") {
            let target = facts[0].name
            return Guidance("返回的文字与函数声明不一致", "函数声明要求 " + target + "，这里返回了字符串。",
                "如果函数应该返回文字，核对调用处后把返回类型改成 String。如果需要 " + target +
                "，请改为返回这种类型的值。", "", true)
        }
        let fallback = if (!identifier.isEmpty() && identifier.size <= 192) {
            Guidance(base.title, "在报错位置找不到名为 " + identifier + " 的声明。", base.action, base.example, base.matched)
        } else { base }
        if (!identifier.isEmpty() && facts.size == 2 && facts[0].kind == "closed_block" &&
            facts[1].kind == "declared_later") {
            return Guidance("有两个同名声明，这一行都不能用", identifier +
                " 的一处声明只在上面的代码块内有效，另一处声明还没执行到。", "请核对两处声明，再决定这一行要读取哪个值。", "", true)
        }
        if (facts.size == 1 && facts[0].kind == "closed_block") {
            return Guidance("变量的作用域已经结束", "上面的代码块里声明了 " + identifier +
                "。离开右大括号后，这一行就不能再读取它。", facts[0].detail, "", true)
        }
        if (facts.size == 1 && facts[0].kind == "declared_later") {
            return Guidance("使用变量的时间早于声明", identifier +
                " 的声明写在了这次使用之后。", facts[0].detail, "", true)
        }
        if (facts.size == 1 && facts[0].kind == "similar_local") {
            if (let Some(n) <- numberWord(identifier)) {
                return Guidance("这里有两种可能的写法", identifier + " 没有声明，附近还有名字相近的 " +
                    facts[0].name + "。", "如果想用这个变量，请核对拼写。如果想表示整数 " + n.toString() +
                    "，可以直接写 " + n.toString() + "。请先确认原意。", "", true)
            }
        }
        if (!identifier.isEmpty() && facts.size == 1 &&
            ["parameter_type", "assignment_type", "return_type", "array_element_type"].contains(facts[0].kind)) {
            return Guidance("这里需要 " + facts[0].name + " 类型的值", "当前作用域读不到 " + identifier +
                "。请先确认这是变量名还是直接要填的值。", facts[0].detail, "", true)
        }
        if (!enabled || !tokens.isName(at) || !facts.isEmpty() || d.severity != "error" ||
            tokens.word(at - 1) == "." || tokens.word(at).size > 96) { return fallback }
        let name = tokens.word(at)
        let undeclaredType = d.code == "sema_undeclared_type_name" && d.message == "undeclared type name '" + name + "'"
        if (identifier != name && !undeclaredType) { return fallback }
        let next = tokens.word(at + 1)
        if (["HashMap", "HashSet", "ArrayList"].contains(name) && (undeclaredType || next == "<" || next == "(")) {
            return Guidance("检查集合类型的导入", "当前作用域缺少 " + name + "。仓颉标准库在 std.collection 中提供这个名称。",
                "如果要用标准集合，在文件顶部的 package 声明之后、函数之前加入 import std.collection." + name +
                "。没有 package 声明时可以放在首行。", "", true)
        }
        if (identifier.isEmpty()) { return fallback }
        if (next == "(") {
            if (["printLn", "Println", "PrintLn", "PRINTLN"].contains(name)) {
                return Guidance("核对输出函数的大小写", "编译器把 " + name + " 识别为一个未声明的函数名。",
                    "如果想输出一行，请把函数名写成全小写的 println，保留原括号和参数。", "", true)
            }
            return Guidance("核对要调用的函数", "这里调用了 " + name + "，当前作用域里没有这个名字。",
                "在本文件查找 func " + name + "。如果函数来自别的包，核对 import 和函数的访问权限。", "", true)
        }
        if (["print", "println"].contains(tokens.word(at - 2)) && tokens.word(at - 1) == "(" && next == ")") {
            let output = tokens.word(at - 2)
            if (let Some(n) <- numberWord(name)) {
                return Guidance("要输出数字、文字，还是变量？", output + " 会尝试读取叫 " + name + " 的变量，但这里看不到它。",
                    "要输出数字 " + n.toString() + "，写 " + output + "(" + n.toString() + ")。要原样输出 " +
                    name + "，写 " + output + "(\"" + name + "\")。如果它是变量，请先声明并赋值。", "", true)
            }
            return Guidance("要输出文字，还是变量的值？", output + " 正在读取变量 " + name + "，但这一行看不到它的声明。",
                "想原样输出文字就写 " + output + "(\"" + name + "\")。想输出变量的值，请先在能访问的位置声明 " +
                name + "，再调用 " + output + "。", "", true)
        }
        if (tokens.word(at - 1) == "=" && tokens.word(at - 3) == ":" && tokens.isName(at - 4) &&
            tokens.isName(at - 2) && tokens.word(at - 4).size <= 96 && tokens.word(at - 2).size <= 32 &&
            ["let", "var"].contains(tokens.word(at - 5))) {
            return Guidance("等号右边的名字还没有声明", tokens.word(at - 4) + " 需要 " + tokens.word(at - 2) +
                " 类型的值，这里却读不到 " + name + "。",
                "若要引用变量，请在这行之前声明 " + name + " 并给它赋值。若要直接填值，请按题意换成对应类型的值。", "", true)
        }
        if (tokens.word(at - 1) == "=" && tokens.isName(at - 2) &&
            ["let", "var"].contains(tokens.word(at - 3)) && endsSimpleValue(tokens, at)) {
            if (let Some(n) <- numberWord(name)) {
                return Guidance("这里没有写明变量类型", name + " 会被当作其他变量的名字，编译器没有找到它。",
                    "如果要存整数 " + n.toString() + "，请写 " + n.toString() + "。要存文字请写 \"" + name +
                    "\"。要引用变量，请先声明 " + name + " 并赋值。", "", true)
            }
        }
        fallback
    }

    func find(at: Int64, d: Diagnostic, name: String): Array<SourceClue> {
        if (!enabled || at < 0 || d.severity != "error") { return [] }
        if (d.code == "sema_cannot_assign_to_immutable" && d.message == "cannot assign to immutable value") {
            let keyword = immutableKeyword(at)
            if (keyword >= 0) {
                return mark(keyword, 1, "immutable_binding", "let", tokens.word(at) +
                    " 在这里用 let 声明。请核对是否确实要给同一个变量重新赋值。")
            }
        }
        if (d.code == "sema_mismatched_types") {
            let typed = typeClue(at, d)
            if (!typed.isEmpty() || !tokens.word(at).startsWith("\"")) { return typed }
            return valueFacts(at)
        }
        if (d.code == "sema_wrong_number_of_arguments") { return argumentClues(at, d) }
        if (name.isEmpty() || name.size > 192 || tokens.word(at - 1) == ".") { return [] }
        let bindingsFound = nearbyBindings(at, name)
        if (!bindingsFound.isEmpty()) { return bindingsFound }
        if (tokens.word(at + 1) == "(") { return functionClue(at, true, d) }
        let similar = similarLocal(at, name)
        if (!similar.isEmpty()) { return similar }
        valueFacts(at)
    }
}
