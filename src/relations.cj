package cjdiag

// Only offer an insertion if the proposed closer actually pairs with the
// compiler's reported opener in a complete new token scan of this snapshot.
private func closingEdit(source: String, start: SourcePosition, point: SourcePosition, open: String,
                         close: String, advice: Guidance): ?EditSuggestion {
    if (point.byteOffset == 0 || point.byteOffset <= start.byteOffset + 1) { return None }
    let tail = source[point.byteOffset..source.size]
    let rest = point.lineText[point.column - 1..point.lineText.size].trimAscii()
    if (!rest.isEmpty() && !rest.startsWith("//") && !rest.startsWith(";") &&
        !rest.startsWith(")") && !rest.startsWith("]") && !rest.startsWith("}")) { return None }
    if (open == "{" && !tail.trimAscii().isEmpty()) { return None }
    let left = source[0..point.byteOffset].trimAscii()
    if (left.isEmpty()) { return None }
    for (suffix in ["(", "[", "{", "=", "+", "-", "*", "/", ",", ".", ":"]) {
        if (left.endsWith(suffix)) { return None }
    }
    let addition = if (open == "{") { " }" } else { close }
    let patched = source[0..point.byteOffset] + addition + tail
    if (patched.size > 65536) { return None }
    let check = SigTokens(patched)
    if (!check.scan()) { return None }
    for (token in check.items) {
        if (token.start != start.byteOffset || token.value != open || token.pair < 0) { continue }
        let partner = check.items[token.pair]
        if (partner.value == close && partner.end == point.byteOffset + addition.size) {
            return EditSuggestion("close_delimiter", advice.title, advice.reason, "", addition, point, point, source)
        }
    }
    None
}

private func missingCloser(source: String, d: Diagnostic, span: ?SourceRange, point: SourcePosition,
                           start: SourcePosition, end: SourcePosition, allow: Bool, paired: Bool): ?Issue {
    let open = source[start.byteOffset..end.byteOffset]
    let close = match (open) {
        case "(" => ")"
        case "[" => "]"
        case "{" => "}"
        case _ => return None
    }
    let hint = d.related[0]
    let primary = d.hintRange ?? return None
    if (primary.beginFile != d.file || primary.endFile != d.file || primary.beginLine != d.line ||
        primary.beginColumn != d.column || hint.kind != "hint" ||
        hint.message != "to match this opening '" + open + "'" || d.message != "unclosed delimiter: '" + open + "'" ||
        d.hint != "expected '" + close + "' here") { return None }
    if (paired) {
        let info = Guidance("先检查括号里的分隔符",
            "源码里能找到与 " + open + " 配对的 " + close + "。前面的内容仍可能让编译器提前结束解析。",
            "请核对相邻值之间是否漏写逗号或运算符。若是函数声明，还要检查形参名与类型间的冒号。", "", true)
        let clue = SourceClue("opening_delimiter", open, "从这个位置开始，逐项核对内容。", start, end)
        return Issue(d, info, span, "", [clue], None)
    }
    let reason = "第 ${start.line} 行的 " + open + " 没有配对。编译器在第 ${point.line} 行期待 " + close + "。"
    let info = Guidance("缺少右括号 " + close, reason, "核对括号内的内容是否完整，再补上 " + close + "。", "", true)
    let clue = SourceClue("opening_delimiter", open, "从这个 " + open + " 开始检查括号内的内容。", start, end)
    let change: ?EditSuggestion = if (allow) { closingEdit(source, start, point, open, close, info) } else { None }
    Issue(d, info, span, "", [clue], change)
}

func relatedIssue(source: String, d: Diagnostic, span: ?SourceRange, index: SourceIndex,
                  context: SourceClues, allow: Bool): ?Issue {
    if (source.size > 65536 || d.severity != "error" || d.related.size != 1 || span.isNone() ||
        !["parse_expected_right_delimiter", "sema_redefinition"].contains(d.code)) { return None }
    let relation = d.related[0]
    let r = relation.range
    if (r.beginFile != d.file || r.endFile != d.file || r.beginLine != r.endLine) { return None }
    let point = index.locate(d.line, d.column) ?? return None
    let start = index.locate(r.beginLine, r.beginColumn) ?? return None
    let end = index.locate(r.endLine, r.endColumn) ?? return None
    if (end.byteOffset <= start.byteOffset || end.byteOffset > point.byteOffset ||
        end.byteOffset - start.byteOffset > 96) { return None }
    if (d.code == "parse_expected_right_delimiter") {
        return missingCloser(source, d, span, point, start, end, allow, context.hasCloseAfter(start, point))
    }
    let name = source[start.byteOffset..end.byteOffset]
    let i = context.tokenAt(d)
    if (!context.enabled || !context.tokens.isName(i) || context.tokens.word(i) != name ||
        d.message != "redefinition of declaration '" + name + "'" || relation.kind != "note" ||
        relation.message != "'" + name + "' is previously declared here") { return None }
    if (!context.isIdentifierAt(start, name)) { return None }
    let clue = SourceClue("previous_definition", name, name + " 在这里已经声明。", start, end)
    let info = Guidance("同一个名字声明了两次", name + " 在第 ${start.line} 行已经声明，第 ${point.line} 行又声明了一次。",
        "想保存两个值时，请给它们不同的名字。想更新同一个值时，核对第一次声明能否重新赋值。", "", true)
    Issue(d, info, span, "", [clue], None)
}
