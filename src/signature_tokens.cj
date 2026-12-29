package cjdiag

import std.collection.*
import std.unicode.*

// Indices into tokens are distinct from cjc's UTF-8 byte offsets. All token
// ranges are half-open. A missing partner, block or token has index -1.
class SigToken {
    var pair: Int64 = -1
    SigToken(let value: String, let start: Int64, let end: Int64, let line: Int64,
             let block: Int64, let identifier: Bool) {}
}

class SigTokens {
    let items = ArrayList<SigToken>()
    private var lineNumber: Int64 = 1
    private let stack = ArrayList<Int64>()
    private let source: String
    private let chars: Array<Rune>
    private var pos: Int64 = 0
    private var offset: Int64 = 0
    private var block: Int64 = -1

    init(source: String) {
        this.source = source
        chars = source.toRuneArray()
    }

    private func peek(ahead!: Int64 = 0): Rune {
        let i = pos + ahead
        if (i < chars.size) { chars[i] } else { Rune(0) }
    }

    private func advance() {
        let code = UInt32(chars[pos])
        offset += if (code < 128) { 1 } else if (code < 2048) { 2 } else if (code < 65536) { 3 } else { 4 }
        pos++
        if (code == 10) { lineNumber++ }
    }

    private func has(x: Rune, y: Rune): Bool {
        peek() == x && peek(ahead: 1) == y
    }

    private func skipComment(): Bool {
        advance()
        advance()
        var depth = 1
        while (pos < chars.size) {
            if (has(r'/', r'*')) {
                depth++
                advance()
            } else if (has(r'*', r'/')) {
                depth--
                advance()
            }
            advance()
            if (depth == 0) { return true }
        }
        false
    }

    // Do not treat a string's contents as code. Raw, interpolated and
    // multiline strings require a real lexer, so abstain on the whole input.
    private func skipString(): Bool {
        let q = peek()
        if (pos > 0 && chars[pos - 1] == r'#' || has(q, q) && peek(ahead: 2) == q) { return false }
        advance()
        while (pos < chars.size) {
            if (peek() == q) { advance(); return true }
            if (peek() == r'\n' || has(r'$', r'{')) { return false }
            if (peek() == r'\\') {
                advance()
                if (pos == chars.size) { return false }
            }
            advance()
        }
        false
    }

    private func pairToken(i: Int64): Bool {
        let t = items[i]
        let v = t.value
        if (v == "(" || v == "[" || v == "{") {
            if (stack.size >= 128) { return false }
            stack.add(i)
            if (v == "{") { block = i }
        } else if (v == ")" || v == "]" || v == "}") {
            if (stack.size == 0) { return false }
            let j = stack.remove(at: stack.size - 1)
            let want = if (v == ")") { "(" } else if (v == "]") { "[" } else { "{" }
            if (items[j].value != want) { return false }
            items[j].pair = i
            t.pair = j
            if (v == "}") { block = items[j].block }
        }
        true
    }

    // Recovery is only requested by the input-method diagnostic pass. The
    // normal lexer and signature ranker must still see the original tokens.
    private func skipDisplayQuotes(): Bool {
        let close = if (peek() == r'“') { r'”' } else { r'＂' }
        advance()
        while (pos < chars.size) {
            let c = peek()
            if (c == close) { advance(); return true }
            if (c == r'“' || c == r'”' || c == r'＂' || c == r'"' ||
                c == r'\\' || c == r'$' || UInt32(c) < 32) { return false }
            advance()
        }
        false
    }

    func scan(recoverMarks!: Bool = false): Bool {
        while (pos < chars.size) {
            let c = peek()
            if ((c.isWhiteSpace() && !(recoverMarks && c == Rune(0x3000))) || (pos == 0 && c == Rune(0xFEFF))) { advance(); continue }
            if (has(r'/', r'/')) {
                while (pos < chars.size && peek() != r'\n') { advance() }
                continue
            }
            if (has(r'/', r'*')) {
                if (!skipComment()) { return false }
                continue
            }
            let start = offset
            let line = lineNumber
            let name = c == r'_' || c.isLetter()
            if (c == r'"' || c == r'\'') {
                if (!skipString()) { return false }
            } else if (recoverMarks && (c == r'“' || c == r'＂')) {
                if (!skipDisplayQuotes()) { return false }
            } else if (recoverMarks && (c == r'”' || c == r'‘' || c == r'’')) {
                return false
            } else if (name || c.isNumber()) {
                advance()
                while (pos < chars.size && (peek().isLetter() || peek().isNumber() || peek() == r'_')) {
                    advance()
                }
            } else if (c == Rune(96) || c == r'@') {
                return false
            } else {
                if (has(r'-', r'>') || has(r'=', r'>')) { advance() }
                advance()
            }
            let raw = source[start..offset]
            let value = if (recoverMarks) { codeSymbol(raw) } else { raw }
            items.add(SigToken(value, start, offset, line, block, name))
            if (!pairToken(items.size - 1)) { return false }
        }
        stack.size == 0
    }

    func word(i: Int64): String {
        if (i >= 0 && i < items.size) { items[i].value } else { "" }
    }

    func isName(i: Int64): Bool { i >= 0 && i < items.size && items[i].identifier }

    func covers(at: Int64): Bool {
        // Find the last token starting at or before the location. Comments
        // and whitespace between tokens cannot nominate a call.
        var low: Int64 = 0
        var high = items.size
        while (low < high) {
            let mid = (low + high) / 2
            if (items[mid].start <= at) { low = mid + 1 } else { high = mid }
        }
        low > 0 && at < items[low - 1].end
    }

    private func afterGeneric(open: Int64): Int64 {
        var depth = 1
        for (i in open + 1..items.size) {
            let v = word(i)
            if (v == "<") { depth++ }
            if (v == ">") { depth-- }
            if (depth == 0) { return i + 1 }
            if (v == "{" || v == "}" || v == ";") { break }
        }
        -1
    }

    func callOpen(name: Int64): Int64 {
        var i = name + 1
        if (word(i) == "<") { i = afterGeneric(i) }
        if (word(i) == "(") { i } else { -1 }
    }

    // Split both declaration and call arguments. A comparison like a < b
    // should not hide commas later in the argument list.
    func parts(open: Int64): ArrayList<(Int64, Int64)> {
        let parts = ArrayList<(Int64, Int64)>()
        if (open < 0) { return parts }
        let end = items[open].pair
        var first = open + 1
        var i = first
        while (i <= end) {
            if (word(i) == "," || i == end) {
                if (first < i) { parts.add((first, i)) }
                first = i + 1
            } else if (items[i].pair > i) {
                i = items[i].pair
            } else if (word(i) == "<") {
                let next = afterGeneric(i)
                if (next > i && next <= end && ([":", "?", "->"].contains(word(i - 2)) || word(next) == "(")) {
                    i = next - 1
                }
            }
            i++
        }
        parts
    }
}
