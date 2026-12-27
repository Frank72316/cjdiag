package cjdiag

// Narrow recovery for a single unterminated, plain, one-line string.
// Only accept a boundary at a simple declaration or a complete print call.
func quoteIssue(source: String, d: Diagnostic, span: ?SourceRange, index: SourceIndex): ?Issue {
    let first = index.locate(d.line, d.column) ?? return None
    let hint = d.hintRange ?? return None
    if (d.message != "unterminated single-line string" || d.hint != d.message ||
        hint.beginFile != d.file || hint.endFile != d.file || hint.beginLine != d.line || hint.endLine != d.line ||
        hint.beginColumn != d.column || hint.endColumn < first.lineText.size + 1 ||
        hint.endColumn > first.lineText.size + 3 || first.column > first.lineText.size) { return None }
    let rest = first.lineText[first.column - 1..first.lineText.size]
    if (!rest.startsWith("\"") && !rest.startsWith("'")) { return None }
    let q = rest[0..1]
    var tail = rest.trimAscii()
    if (tail.endsWith("}")) { tail = tail[0..tail.size - 1].trimAscii() }
    if (tail.endsWith(";")) { tail = tail[0..tail.size - 1].trimAscii() }
    let call = tail.endsWith(")")
    if (call) { tail = tail[0..tail.size - 1] }
    if (tail.size < 2 || tail.size > 192 || tail.trimAscii() != tail) { return None }
    let word = tail[1..tail.size]
    for (bad in [q, "\\", "$", "//", "/*", "*/", "(", ")", "{", "}", "[", "]", ";", "\t"]) {
        if (word.contains(bad)) { return None }
    }
    let at = first.byteOffset + tail.size
    let here = index.atByteOffset(at) ?? return None
    let afterQuote = index.atByteOffset(first.byteOffset + 1) ?? return None
    let revised = source[0..at] + q + source[at..source.size]
    let t = SigTokens(revised)
    if (!t.scan()) { return None }
    for (i in 0..t.items.size) {
        if (t.items[i].start != first.byteOffset || t.items[i].end != at + 1 || t.word(i) != tail + q) { continue }
        if (call) {
            if (t.word(i - 1) != "(" || !["println", "print"].contains(t.word(i - 2)) ||
                t.word(i - 3) == "." || t.items[i - 1].pair != i + 1 || !endsSimpleValue(t, i + 1)) { return None }
        } else {
            if (t.word(i - 1) != "=" || !endsSimpleValue(t, i) ||
                !((["let", "var"].contains(t.word(i - 3)) && t.isName(i - 2)) ||
                 (["let", "var"].contains(t.word(i - 5)) && t.isName(i - 4) &&
                  t.word(i - 3) == ":" && t.word(i - 2) == "String"))) { return None }
        }
        let reason = if (call) { "文字从 " + q + " 开始，右括号却也被读成了文字。请在右括号前补上相同的引号。" }
            else { "字符串从 " + q + " 开始，到这一行结束时仍未闭合。请核对文字的末尾。" }
        let info = Guidance("字符串缺少结束引号", reason, "请先确认引号内应该保留哪些文字。", "", true)
        let clue = SourceClue("opening_quote", q, "从这个引号开始读取字符串。", first, afterQuote)
        let fix = EditSuggestion("close_quote", info.title, info.reason, "", q, here, here, source)
        return Issue(d, info, span, "", [clue], fix)
    }
    None
}
