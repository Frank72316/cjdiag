package cjdiag

// Local, explicit type evidence only. A site must identify one complete
// value, not a token inside a larger arithmetic expression.
class ValueSite {
    ValueSite(let kind: String, let typeIndex: Int64, let description: String) {}
}

func endsSimpleValue(t: SigTokens, i: Int64): Bool {
    let next = t.word(i + 1)
    if (next.isEmpty() || next == ";" || next == "}") { return true }
    if (t.items[i + 1].line <= t.items[i].line || !t.isName(i + 1)) { return false }
    let op = t.word(i + 2)
    if (["let", "var", "return", "if", "for", "while"].contains(next) || op == "(") { return true }
    // In particular, a following "count += 1" starts a separate statement.
    // Do not mistake a comparison or the continuation of a value for one.
    if (op == "=") { return t.word(i + 3) != "=" }
    ["+", "-", "*", "/", "%"].contains(op) && t.word(i + 3) == "=" && t.word(i + 4) != "="
}

// A local declared as 'var n: Type = ...', subsequently assigned on its own.
// Exclude properties, nested scopes and declarations shadowing this name.
private func assignedValue(t: SigTokens, at: Int64): ?ValueSite {
    if (at < 3 || !endsSimpleValue(t, at) || !t.isName(at - 2) || t.word(at - 1) != "=") { return None }
    let before = t.word(at - 3)
    let name = t.word(at - 2)
    let block = t.items[at].block
    if (name.size > 96 || block < 0 || before == "." ||
        (!["{", ";"].contains(before) && t.items[at - 3].line == t.items[at - 2].line)) { return None }
    var found: Int64 = -1
    for (i in 0..t.items.size) {
        if (t.word(i) != name || !["var", "let"].contains(t.word(i - 1))) { continue }
        if (found >= 0 || i >= at - 2 || t.word(i - 1) != "var" || t.items[i].block != block ||
            t.word(i + 1) != ":" || !t.isName(i + 2) || t.word(i + 3) != "=") { return None }
        found = i
    }
    if (found < 0) { return None }
    ValueSite("assignment_type", found + 2, "变量 " + name)
}

// Only a top-level func's own body, never the return of a nested closure.
private func returnedValue(t: SigTokens, at: Int64): ?ValueSite {
    let block = t.items[at].block
    if (block < 5 || t.items[block].block >= 0 || t.word(block - 2) != ":" ||
        !t.isName(block - 1) || t.word(block - 3) != ")") { return None }
    let declared = t.items[block - 3].pair - 1
    if (!t.isName(declared) || t.word(declared - 1) != "func" || t.word(declared).size > 96) { return None }
    let explicit = t.word(at - 1) == "return" && endsSimpleValue(t, at)
    let expression = at == block + 1 && t.items[block].pair == at + 1
    if (!explicit && !expression) { return None }
    ValueSite("return_type", block - 1, "函数 " + t.word(declared) + " 的返回值")
}

// Match the actual argument position to a single same-file declaration. This
// is intentionally narrower than overload resolution in the compiler.
private func argumentValue(t: SigTokens, at: Int64): ?ValueSite {
    if (!["(", ","].contains(t.word(at - 1)) || ![",", ")"].contains(t.word(at + 1))) { return None }
    var open = at - 1
    while (open >= 0 && open >= at - 128) {
        if (t.word(open) == "(" && t.items[open].pair > at) { break }
        open--
    }
    if (open < 1 || open < at - 128 || !t.isName(open - 1) ||
        [".", "func", "class", "struct"].contains(t.word(open - 2))) { return None }
    let name = t.word(open - 1)
    if (name.size > 96) { return None }
    var declared: Int64 = -1
    for (i in 0..t.items.size) {
        if (t.word(i) != name) { continue }
        if (["let", "var", "class", "struct", "import"].contains(t.word(i - 1)) || t.word(i + 1) == ":") {
            return None
        }
        if (t.word(i - 1) != "func") { continue }
        if (declared >= 0 || t.items[i].block >= 0 || t.word(i + 1) != "(") { return None }
        declared = i
    }
    if (declared < 0) { return None }
    let params = t.parts(declared + 1)
    let args = t.parts(open)
    if (params.isEmpty() || params.size > 8 || args.size != params.size) { return None }
    var site: ?ValueSite = None
    for (i in 0..params.size) {
        let (a,b) = params[i]
        let (x,y) = args[i]
        if (b != a + 3 || !t.isName(a) || t.word(a + 1) != ":" || !t.isName(a + 2) ||
            t.word(a).size > 96 || t.word(x + 1) == ":") { return None }
        if (x == at && y == at + 1) {
            site = ValueSite("parameter_type", a + 2, name + " 的第 " + (i + 1).toString() + " 个参数 " + t.word(a))
        }
    }
    site
}

// An explicitly typed array initializer, never a subscript or a nested list.
private func arrayValue(t: SigTokens, at: Int64): ?ValueSite {
    if (!["[", ","].contains(t.word(at - 1)) || ![",", "]"].contains(t.word(at + 1))) { return None }
    var open = at - 1
    while (open >= 8 && open >= at - 128) {
        if (t.word(open) == "[" && t.items[open].pair > at) { break }
        open--
    }
    if (open < 8 || open < at - 128 || t.word(open - 1) != "=" || t.word(open - 2) != ">" ||
        !t.isName(open - 3) || t.word(open - 4) != "<" || t.word(open - 5) != "Array" ||
        t.word(open - 6) != ":" || !t.isName(open - 7) || t.word(open - 7).size > 72 ||
        !["let", "var"].contains(t.word(open - 8))) { return None }
    let parts = t.parts(open)
    if (parts.size > 64 || t.items[open].pair > open + 256) { return None }
    var found: Int64 = -1
    for (i in 0..parts.size) {
        let (x,y) = parts[i]
        if (x == at && y == at + 1) { found = i }
        if (x >= y || (i > 0 && x != parts[i - 1][1] + 1) || (i == 0 && x != open + 1)) { return None }
    }
    if (found < 0) { return None }
    ValueSite("array_element_type", open - 3, "数组 " + t.word(open - 7) + " 的第 " + (found + 1).toString() + " 个元素")
}

func expectedValue(t: SigTokens, at: Int64): ?ValueSite {
    if (at < 0 || at >= t.items.size) { return None }
    if (t.word(at - 1) == "=") { return assignedValue(t, at) }
    if (t.word(at - 1) == "return" || t.word(at - 1) == "{") { return returnedValue(t, at) }
    if (let Some(element) <- arrayValue(t, at)) { return element }
    argumentValue(t, at)
}

func nearLocalName(a: String, b: String): Bool {
    // For short identifiers only accept a case difference. A one-letter
    // substitution (x -> y) is far too ambiguous.
    a != b && a.size <= 192 && b.size <= 192 && (a.toAsciiLower() == b.toAsciiLower() || oneChange(a, b))
}
