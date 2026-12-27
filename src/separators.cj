package cjdiag

// The compiler can report "unclosed delimiter" where a colon or comma
// actually went missing. Use the balanced token stream and a second,
// aligned diagnostic before inferring a different punctuation mark.
private class Separator {
    Separator(let kind: String, let character: String, let title: String, let reason: String) {}
}

private func commonValueType(name: String): Bool {
    ["Int8", "UInt8", "Int16", "UInt16", "Int32", "UInt32", "Int64", "UInt64", "Bool", "String"].contains(name)
}

private func atomFits(word: String, target: String): Bool {
    if (word.isEmpty() || word.size > 96) { return false }
    if (target == "Bool") { return word == "true" || word == "false" }
    if (target == "String") {
        return word.size >= 2 && word.startsWith("\"") && word.endsWith("\"") && !word.contains("\\")
    }
    let n = decimal(word) ?? return false
    fits(n, target)
}

private func simpleParameters(t: SigTokens, open: Int64, missing!: Int64 = -1): Bool {
    if (open < 2 || t.word(open) != "(" || t.word(open - 2) != "func" || !t.isName(open - 1) ||
        t.items[open].block >= 0 || t.items[open].pair <= open) { return false }
    let parts = t.parts(open)
    if (parts.size > 8) { return false }
    var next = open + 1
    var seen = false
    for ((a,b) in parts) {
        if (a != next || !t.isName(a) || t.word(a).size > 72) { return false }
        if (a == missing) {
            if (b != a + 2 || !commonValueType(t.word(a + 1))) { return false }
            seen = true
        } else if (b != a + 3 || t.word(a + 1) != ":" || !commonValueType(t.word(a + 2))) { return false }
        next = b + 1
    }
    (missing < 0 || seen) && (parts.isEmpty() || next == t.items[open].pair + 1)
}

private func callComma(t: SigTokens, open: Int64, left: Int64): ?Separator {
    if (!t.isName(open - 1) || [".", "func"].contains(t.word(open - 2))) { return None }
    let name = t.word(open - 1)
    if (name.size > 72) { return None }
    var signature: Int64 = -1
    for (i in 0..t.items.size) {
        if (t.word(i) != name) { continue }
        if (["let", "var", "import", "class", "struct"].contains(t.word(i - 1)) || t.word(i + 1) == ":") { return None }
        if (t.word(i - 1) == "func") {
            if (signature >= 0 || !simpleParameters(t, i + 1)) { return None }
            signature = i + 1
        }
    }
    if (signature < 0) { return None }
    let params = t.parts(signature)
    if (params.size < 2) { return None }
    var j = open + 1
    var hit: Int64 = -1
    for (i in 0..params.size) {
        if (!atomFits(t.word(j), t.word(params[i][0] + 2))) { return None }
        if (j == left && i + 1 < params.size) {
            hit = i
        } else if (i + 1 < params.size) {
            if (t.word(j + 1) != ",") { return None }
            j++
        }
        j++
    }
    if (j != t.items[open].pair || hit < 0) { return None }
    let a = t.word(params[hit][0])
    let b = t.word(params[hit + 1][0])
    Separator("argument_comma", ",", "两个实参之间缺少逗号", name + " 的形参 " + a + " 和 " + b +
        " 各需要一个值。这里的两个值只用空格隔开，请核对参数顺序。")
}

private func arrayComma(t: SigTokens, open: Int64, left: Int64): ?Separator {
    if (t.word(open - 1) != "=") { return None }
    let typed = t.word(open - 2) == ">" && t.word(open - 4) == "<" && t.word(open - 5) == "Array" &&
        t.word(open - 6) == ":" && t.isName(open - 7) && ["let", "var"].contains(t.word(open - 8))
    if (!typed && !(t.isName(open - 2) && ["let", "var"].contains(t.word(open - 3)))) { return None }
    let end = t.items[open].pair
    if (end - open > 128 || end - open < 5 || !endsSimpleValue(t, end)) { return None }
    let first = t.word(open + 1)
    let typ = if (typed) { t.word(open - 3) } else if (first.startsWith("\"")) { "String" }
        else if (["true", "false"].contains(first)) { "Bool" } else { "Int64" }
    var j = open + 1
    var hit = false
    while (j < end) {
        if (!atomFits(t.word(j), typ)) { return None }
        if (j == left) { hit = true }
        else if (j + 1 < end) {
            if (t.word(j + 1) != "," || j + 2 >= end) { return None }
            j++
        }
        j++
    }
    if (!hit || j != end) { return None }
    Separator("array_comma", ",", "两个数组元素之间缺少逗号",
        "这对方括号已经闭合。中间有两个相邻的值只用空格隔开，请核对它们是否是两个元素。")
}

private func openingIndex(t: SigTokens, d: Diagnostic, index: SourceIndex, left: Int64): Int64 {
    if (d.related.size != 1) { return -1 }
    let note = d.related[0]
    let r = note.range
    if (r.beginFile != d.file || r.endFile != d.file || r.beginLine != r.endLine ||
        r.beginColumn + 1 != r.endColumn || note.kind != "hint") { return -1 }
    let point = index.locate(r.beginLine, r.beginColumn) ?? return -1
    for (i in 0..left) {
        if (t.items[i].start != point.byteOffset) { continue }
        let open = t.word(i)
        if ((open != "[" && open != "(") || t.items[i].pair <= left + 1) { return -1 }
        let close = if (open == "[") { "]" } else { ")" }
        if (note.message != "to match this opening '" + open + "'" ||
            d.message != "unclosed delimiter: '" + open + "'" || d.hint != "expected '" + close + "' here") { return -1 }
        return i
    }
    -1
}

private func selectSeparator(t: SigTokens, d: Diagnostic, index: SourceIndex, left: Int64): ?Separator {
    let word = t.word(left)
    let typ = t.word(left + 1)
    if (d.code == "parse_expected_one_of_type_or_initializer" && t.isName(left) &&
        ["let", "var"].contains(t.word(left - 1)) && commonValueType(typ) && t.word(left + 2) == "=" &&
        atomFits(t.word(left + 3),typ) && endsSimpleValue(t,left + 3) &&
        d.message == "variable declaration '" + word + "' needs either type or initializer" &&
        d.hint == "expected ':' or '=' after variable name") {
        return Separator("local_colon", ":", "变量名和类型之间缺少冒号",
            "已有初值和类型。把声明写成 " + word + ": " + typ + "，保留等号右边的值。")
    }
    if (d.code == "parse_missing_body" && word == ")" && commonValueType(typ) &&
        t.word(left + 2) == "{" && d.hint == "missing function body here") {
        let open = t.items[left].pair
        if (!simpleParameters(t, open) || d.message != "body of function '" + t.word(open - 1) + "' is missing") {
            return None
        }
        return Separator("return_colon", ":", "返回类型前缺少冒号",
            "函数体已有大括号。请用冒号把返回类型 " + typ + " 和参数列表分开。")
    }
    if (d.code != "parse_expected_right_delimiter") { return None }
    let open = openingIndex(t, d, index, left)
    if (open < 0) { return None }
    if (t.word(open) == "[") { return arrayComma(t, open, left) }
    if (simpleParameters(t, open, missing: left)) {
        return Separator("parameter_colon", ":", "形参名和类型之间缺少冒号",
            "参数列表已有右括号。这里的 " + word + " 是形参名，" + typ + " 是类型，请写成 " + word + ": " + typ + "。")
    }
    callComma(t, open, left)
}

private func relatedError(ds: Array<Diagnostic>, kind: String, t: SigTokens, left: Int64, index: SourceIndex): Bool {
    if (kind == "array_comma") { return ds.size == 1 }
    if (ds.size < 2 || ds.size > 3) { return false }
    let second = ds[1]
    let expected = if (kind == "parameter_colon") { "':'" } else { "';' or '<NL>'" }
    if (second.file != ds[0].file || second.severity != "error" || second.code != "parse_expected_character" ||
        second.hint != "expected " + expected + " here" || !second.message.startsWith("expected " + expected + ", found ")) {
        return false
    }
    let span = diagnosticRange(index, second.file, second) ?? return false
    if (!span.fromHint || span.start.byteOffset != t.items[left + 1].start ||
        span.end.byteOffset != t.items[left + 1].end || span.start.column != second.column) { return false }
    if (ds.size == 3) {
        let last = ds[2]
        let point = index.locate(last.line, last.column) ?? return false
        if (last.file != second.file || last.severity != "error" || last.code != "parse_expected_expr_or_decl_in" ||
            point.byteOffset <= span.end.byteOffset || !point.lineText[point.column - 1..point.lineText.size].startsWith("}")) {
            return false
        }
    }
    true
}

func punctuationIssue(source: String, ds: Array<Diagnostic>, original: ?SourceRange, index: SourceIndex): ?Issue {
    if (ds.isEmpty() || ds.size > 3 || source.size >= 65536 || ds[0].severity != "error") { return None }
    let d = ds[0]
    let span = original ?? return None
    if (d.code == "lex_unterminated_single_line_string" && ds.size == 1) {
        return quoteIssue(source, d, original, index)
    }
    if (!["parse_expected_one_of_type_or_initializer", "parse_missing_body", "parse_expected_right_delimiter"].contains(d.code) ||
        !span.fromHint || span.start.column != d.column || span.start.line != d.line ||
        span.end.byteOffset != span.start.byteOffset + 1) { return None }
    let t = SigTokens(source)
    if (!t.scan()) { return None }
    for (i in 0..t.items.size) {
        if (t.items[i].end != span.start.byteOffset || i + 1 >= t.items.size) { continue }
        let right = t.items[i + 1]
        let gap = right.start - span.start.byteOffset
        if (right.line != d.line || gap < 1 || gap > 12 || t.word(i).size > 96 ||
            !source[span.start.byteOffset..right.start].trimAscii().isEmpty()) { return None }
        let found = selectSeparator(t,d,index,i) ?? return None
        if (!relatedError(ds, found.kind, t, i, index)) { return None }
        let start = index.atByteOffset(t.items[i].start) ?? return None
        let clue = SourceClue("separator_after", t.word(i), "在这段内容的末尾核对分隔符。", start, span.start)
        let info = Guidance(found.title, found.reason, "请核对位置后再补上 " + found.character + "。", "", true)
        let change = EditSuggestion(found.kind, info.title, info.reason, "", found.character, span.start, span.start, source)
        return Issue(d, info, original, "", [clue], change)
    }
    None
}
