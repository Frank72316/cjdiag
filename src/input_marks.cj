package cjdiag

import std.collection.*

// Never normalize a file wholesale. Only the recovery token view maps the
// following punctuation. The stored byte ranges always refer to the original.
func codeSymbol(glyph: String): String {
    match (glyph) {
        case "：" => ":"
        case "，" => ","
        case "；" => ";"
        case "（" => "("
        case "）" => ")"
        case "［" => "["
        case "］" => "]"
        case "｛" => "{"
        case "｝" => "}"
        case "＝" => "="
        case "。" => "."
        case "．" => "."
        case "　" => " "
        case _ => glyph
    }
}

private func symbolCode(glyph: String): String {
    match (glyph) {
        case "：" => "FF1A"
        case "，" => "FF0C"
        case "；" => "FF1B"
        case "（" => "FF08"
        case "）" => "FF09"
        case "［" => "FF3B"
        case "］" => "FF3D"
        case "｛" => "FF5B"
        case "｝" => "FF5D"
        case "＝" => "FF1D"
        case "。" => "3002"
        case "．" => "FF0E"
        case "　" => "3000"
        case "“" => "201C"
        case "”" => "201D"
        case "＂" => "FF02"
        case "！" => "FF01"
        case "【" => "3010"
        case "】" => "3011"
        case "＋" => "FF0B"
        case "－" => "FF0D"
        case "？" => "FF1F"
        case "‘" => "2018"
        case "’" => "2019"
        case _ => ""
    }
}

private func reportedGlyph(d: Diagnostic, glyph: String): Bool {
    let code = symbolCode(glyph)
    if (code.isEmpty()) { return false }
    match (d.code) {
        case "lex_illegal_unicode" => d.message == "illegal character:\\u{" + code + "}" && d.hint == d.message
        case "lex_unknown_start_of_token" => d.message == "unknown start of token: " + glyph && d.hint == d.message
        case "lex_expected_digit" =>
            d.message == "expected decimal digit, found '" + glyph + "'" && d.hint == "expected decimal digit"
        case _ => false
    }
}

private func typedMarkName(value: String): String {
    match (value) {
        case ":" => "冒号"
        case "," => "逗号"
        case ";" => "分号"
        case "=" => "等号"
        case "." => "点号"
        case " " => "空格"
        case _ => "括号"
    }
}

private func safeSymbol(t: SigTokens, at: Int64): Bool {
    let value = t.word(at)
    let left = t.word(at - 1)
    let right = t.word(at + 1)
    match (value) {
        case "," =>
            // A decimal comma outside an argument list or array is ambiguous.
            if (["", "(", "[", ","].contains(left) || ["", ")", "]", ","].contains(right)) { return false }
            var i = at - 1
            while (i >= 0) {
                if (t.items[i].pair > at) { return t.word(i) == "(" || t.word(i) == "[" }
                i--
            }
            false
        case "." => t.isName(at - 1) && t.isName(at + 1)
        case ":" => (t.isName(at - 1) || left == ")") && t.isName(at + 1)
        case "=" =>
            // Avoid silently turning a comparison into an assignment.
            let decl = if (t.word(at - 2) == ":") { at - 3 } else { at - 1 }
            t.isName(decl) && ["let", "var"].contains(t.word(decl - 1)) && right != "=" && !right.isEmpty()
        case ";" => !left.isEmpty() && !["(", "[", "=", ","].contains(left) &&
            (t.isName(at + 1) || right == "}" || right.isEmpty())
        case " " => true
        case "(" | ")" | "{" | "}" | "[" | "]" => t.items[at].pair >= 0
        case _ => false
    }
}

// This pass runs once per complete compiler snapshot. A paired Chinese quote
// becomes ONE edit, preserving all characters between its two endpoints.
class InputMarks {
    private let text: String
    private let index: SourceIndex
    private let tokens: SigTokens
    private let reported = HashSet<Int64>()
    private let tokenAt = HashMap<Int64, Int64>()
    private let protectedByQuotes = HashSet<Int64>()

    init(source: String, positions: SourceIndex, file: String, result: CompileResult) {
        text = source
        index = positions
        if (source.size <= 65536 && result.status == "compile_failed" &&
            result.parseState == "complete" && result.diagnostics.size <= 64) {
            for (d in result.diagnostics) {
                if (d.file != file || d.severity != "error" ||
                    !["lex_illegal_unicode", "lex_unknown_start_of_token", "lex_expected_digit"].contains(d.code)) {
                    continue
                }
                let p = index.locate(d.line, d.column) ?? continue
                let glyph = source[p.byteOffset..source.size].runes().iterator().next() ?? continue
                if (reportedGlyph(d, glyph.toString())) { reported.add(p.byteOffset) }
            }
        }
        tokens = SigTokens(if (reported.isEmpty()) { "" } else { text })
        if (!reported.isEmpty() && tokens.scan(recoverMarks: true)) {
            for (i in 0..tokens.items.size) {
                let t = tokens.items[i]
                if (reported.contains(t.start)) { tokenAt[t.start] = i }
                if (t.value.startsWith("“") || t.value.startsWith("＂")) {
                    for (point in reported) {
                        if (t.start < point && point < t.end) { protectedByQuotes.add(point) }
                    }
                }
            }
        }
    }

    func issue(d: Diagnostic): ?Issue {
        if (reported.isEmpty() || d.severity != "error") { return None }
        let point = index.locate(d.line, d.column) ?? return None
        let offset = point.byteOffset
        if (!reported.contains(offset)) { return None }
        let glyph = text[offset..text.size].runes().iterator().next() ?? return None
        let raw = glyph.toString()
        if (!reportedGlyph(d, raw)) { return None }
        let next = index.atByteOffset(offset + raw.size) ?? return None
        let exact = SourceRange(point, next, false)
        if (protectedByQuotes.contains(offset)) {
            let note = Guidance("先检查这一对引号", "这里可能是要输出的文字。不要逐个改动文字中的符号。",
                "先核对外层的左右双引号，再重新编译。", "", true)
            return Issue(d, note, exact, "", [], None)
        }
        let i = tokenAt.get(offset) ?? return None
        let t = tokens.items[i]
        if (raw == "“" || raw == "＂") {
            if (t.end - offset > 192 || t.end - offset < 6 || !reported.contains(t.end - 3) ||
                !["(", "[", ",", "=", "return", ":", "+"].contains(tokens.word(i - 1))) { return None }
            let last = index.atByteOffset(t.end) ?? return None
            let value = text[offset + 3..t.end - 3]
            if (point.line != last.line || value != oneLine(value) || value.contains("//") ||
                value.contains("/*") || value.contains("*/")) { return None }
            let why = "字符串两端用了中文或全角双引号。只替换两端，保留中间的文字和标点。"
            let swap = EditSuggestion("string_quotes", "请用英文双引号包住文字", why,
                text[offset..t.end], "\"" + value + "\"", point, last, text)
            return Issue(d, guidance(d), exact, "", [], swap)
        }
        let symbol = codeSymbol(raw)
        if (raw == symbol || !safeSymbol(tokens, i) || t.end != next.byteOffset) { return None }
        let label = typedMarkName(symbol)
        let why = if (symbol == " ") {
            "这里是全角空格（U+3000）。请切到英文输入，改用普通空格。"
        } else {
            "第 ${d.line} 行的「" + raw + "」是中文或全角符号。这里需要英文" + label + " " + symbol + "。"
        }
        let swap = EditSuggestion("input_symbol", "请换成英文" + label, why, raw, symbol, point, next, text)
        Issue(d, guidance(d), exact, "", [], swap)
    }
}
