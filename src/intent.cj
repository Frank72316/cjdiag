package cjdiag

import std.collection.*

// These are mutually exclusive, user-selected meanings. Do not feed them
// to the ordinary edit collector, even when only one option can be offered.
class IntentMenu {
    IntentMenu(private let source: String, private let positions: SourceIndex, private let t: SigTokens) {}

    private func choices(first: Int64, last: Int64, labels: Array<(String, String, String, String)>): Array<EditSuggestion> {
        let start = positions.atByteOffset(t.items[first].start) ?? return []
        let end = positions.atByteOffset(t.items[last].end) ?? return []
        if (start.line != end.line || end.byteOffset <= start.byteOffset || end.byteOffset - start.byteOffset > 80) {
            return []
        }
        let before = source[start.byteOffset..end.byteOffset]
        let out = ArrayList<EditSuggestion>()
        for ((id, title, reason, after) in labels) {
            if (after == before || after.isEmpty() || source.size + after.size - before.size > 65536) { return [] }
            out.add(EditSuggestion(id, title, reason, before, after, start, end, source))
        }
        out.toArray()
    }

    func output(i: Int64): Array<EditSuggestion> {
        let name = t.word(i)
        let quoted = "\"" + name + "\""
        let labels = ArrayList<(String, String, String, String)>()
        if (let Some(n) <- numberWord(name)) {
            labels.add(("print_number", "输出数字 ${n}", "把 ${name} 当作数字来写，值为 ${n}。", n.toString()))
        } else if (["True", "False", "TRUE", "FALSE"].contains(name)) {
            let value = name.toAsciiLower()
            labels.add(("print_bool", "输出布尔值 " + value, "仓颉的布尔字面量使用小写。", value))
        }
        labels.add(("print_text", "输出文字 " + name, "加引号后会显示文字本身，不读取同名变量。", quoted))
        choices(i, i, labels.toArray())
    }

    func condition(i: Int64): Array<EditSuggestion> {
        let name = t.word(i)
        choices(i, i, [
            ("if_positive", "只在正数时进入", "例如 -1 和 0 都不进入，1 进入。", name + " > 0"),
            ("if_nonzero", "只在非零时进入", "例如 -1 和 1 都进入，0 不进入。", name + " != 0"),
            ("if_zero", "只在零时进入", "例如 -1 和 1 都不进入，0 进入。", name + " == 0"),
            ("if_negative", "只在负数时进入", "例如 -1 进入，0 和 1 不进入。", name + " < 0")])
    }

    func arrayIndex(i: Int64, length: Int64, d: Diagnostic, span: SourceRange): Array<EditSuggestion> {
        if (length < 1 || length > 6 || d.message != "array index is out of bounds" ||
            t.word(i + 1) != "[" || t.word(i - 1) == ".") { return [] }
        let open = i + 1
        let close = t.items[open].pair
        if (close < 0 || span.end.byteOffset != t.items[close].end) { return [] }
        // Accept a single decimal literal only. Never rewrite an expression,
        // a variable, a loop counter, or an offset computed elsewhere.
        let minus = t.word(open + 1) == "-"
        let number = if (minus) { open + 2 } else { open + 1 }
        if (number + 1 != close) { return [] }
        let value = decimal(t.word(number)) ?? return []
        if (value < 0 || t.word(number) != value.toString()) { return [] }
        if (minus) {
            if (value == 0 || d.hint != "array index can not be negative" ||
                t.items[open + 1].end != t.items[number].start) { return [] }
        } else if (value < length ||
            d.hint != "array index ${value} is past the end of array (which contains ${length} elements)") { return [] }
        let labels = ArrayList<(String, String, String, String)>()
        for (j in 0..length) {
            labels.add(("index_${j}", "取第 ${j + 1} 项", "从 0 开始数，第 ${j + 1} 项对应下标 ${j}。", j.toString()))
        }
        choices(open + 1, number, labels.toArray())
    }
}

/** Select one of the offers from this exact failed compilation. No fallback. */
public func planChoice(view: Analysis, source: String, kind: String): ?RepairPlan {
    if (kind.isEmpty() || view.issues.size != 1 || view.result.diagnostics.size != 1 ||
        view.result.status != "compile_failed" || view.result.parseState != "complete") { return None }
    let issue = view.issues[0]
    if (issue.diagnostic.severity != "error" || issue.suggestion.isSome()) { return None }
    for (choice in issue.choices) {
        if (choice.kind == kind && choice.matches(source)) {
            return RepairPlan("ready", 1, 1, [choice], source)
        }
    }
    None
}
