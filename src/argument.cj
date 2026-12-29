package cjdiag

import std.collection.*
import std.convert.*

/**
 * A conditional question, never an automatic fix. Confirm that the arguments
 * already supplied are the intended prefix before providing the final value.
 * ordinal is one-based. insertion lies before the closing parenthesis.
 */
public class ArgumentPrompt {
    ArgumentPrompt(public let functionName: String, public let parameter: String, public let typeName: String,
        public let ordinal: Int64, public let declaration: SourcePosition, public let insertion: SourcePosition,
        private let snapshot: String) {}

    public prop question: String {
        get() {
            let prefix = if (ordinal > 1) { "若前面的实参顺序正确，" } else { "" }
            prefix + functionName + " 的第 ${ordinal} 个参数 " + parameter + "（" + typeName + "）要填什么？"
        }
    }

    /** Plain input only. No expressions, variable names, or implicit defaults. */
    public func propose(source: String, value: String): ?EditSuggestion {
        if (snapshot != source) { return None }
        let literal = argumentLiteral(typeName, value) ?? return None
        let prefix = if (ordinal == 1) { "" } else { ", " }
        let edit = EditSuggestion("supply_argument", "补上参数 " + parameter,
            "按你的输入补上第 ${ordinal} 个参数，类型为 " + typeName + "。", "", prefix + literal,
            insertion, insertion, snapshot)
        if (!edit.matches(source)) { return None }
        Some(edit)
    }
}

/** Turn an explicitly accepted answer into one snapshot-bound insertion. */
public func planArgument(prompt: ArgumentPrompt, source: String, value: String): ?RepairPlan {
    let change = prompt.propose(source, value) ?? return None
    RepairPlan("ready", 1, 1, [change], source)
}

// Text is entered without quotes. Keep a small, predictable literal subset,
// without interpolation, escapes, embedded quotes or invisible controls.
private func argumentLiteral(typ: String, value: String): ?String {
    if (value.isEmpty() || value.size > 96 || value.trimAscii() != value) { return None }
    if (typ == "String") {
        if (oneLine(value) != value || value.contains("\"") || value.contains("\\") ||
            value.contains("$") || value.contains("\u{FEFF}") || value.contains("\u{200B}")) { return None }
        return "\"" + value + "\""
    }
    if (typ == "Bool") {
        if (value == "true" || value == "false") { return Some(value) }
        return None
    }
    if (value.size > 20) { return None }
    for (i in 0..value.size) {
        if (i == 0 && value[i] == 45) { continue }
        if (value[i] < 48 || value[i] > 57) { return None }
    }
    try {
        if (typ == "UInt64") {
            if (value[0] != 45 && UInt64.parse(value).toString() == value) { return Some(value) }
        } else {
            let number = Int64.parse(value)
            if (fits(number, typ) && number.toString() == value) { return Some(value) }
        }
    } catch (_: Exception) { return None }
    None
}

private func simpleArgument(t: SigTokens, first: Int64, end: Int64, typ: String): Bool {
    let value = t.word(first)
    if (end == first + 1) {
        if (typ == "String") { return value.startsWith("\"") && value.endsWith("\"") }
        return argumentLiteral(typ, value).isSome()
    }
    end == first + 2 && value == "-" && typ != "String" && argumentLiteral(typ, "-" + t.word(first + 1)).isSome()
}

// Also allow an unambiguous local bound to a matching literal in this block.
// No type inference across functions, imports, captures, shadowing or aliases.
private func priorArgument(t: SigTokens, first: Int64, end: Int64, typ: String): Bool {
    if (simpleArgument(t, first, end, typ)) { return true }
    if (end != first + 1 || !t.isName(first) || ["true", "false"].contains(t.word(first))) { return false }
    let word = t.word(first)
    var decl: Int64 = -1
    for (k in 0..first) {
        if (t.word(k) != word) { continue }
        if (decl >= 0 || t.word(k - 1) != "let" || t.items[k].block != t.items[first].block) { return false }
        decl = k
    }
    if (decl < 0) { return false }
    let typed = t.word(decl + 1) == ":" && t.word(decl + 2) == typ
    if (!typed && !["Int64", "Bool", "String"].contains(typ)) { return false }
    let eq = if (typed) { decl + 3 } else { decl + 1 }
    if (t.word(eq) != "=" || eq + 1 >= first) { return false }
    let finish = if (t.word(eq + 1) == "-") { eq + 3 } else { eq + 2 }
    if (finish >= first || (t.word(finish) != ";" && t.items[finish].line == t.items[finish - 1].line)) { return false }
    simpleArgument(t, eq + 1, finish, typ)
}

func missingArgument(source: String, positions: SourceIndex, t: SigTokens, open: Int64,
    d: Diagnostic, primary: ?SourceRange, clues: Array<SourceClue>): ?ArgumentPrompt {
    if (d.severity != "error" || d.code != "sema_wrong_number_of_arguments" || d.related.size != 1 ||
        clues.size != 1 || clues[0].kind != "local_parameters" || open < 1 || t.word(open) != "(" ||
        !t.isName(open - 1) || t.word(open - 1) != clues[0].name || t.word(open - 2) == ".") { return None }
    let span = primary ?? return None
    let close = t.items[open].pair
    if (!span.fromHint || close <= open || span.start.byteOffset != t.items[open].start ||
        span.end.byteOffset != t.items[close].end || span.start.line != span.end.line ||
        t.word(close - 1) == "," || t.items[close - 1].end != t.items[close].start) { return None }
    let ref = d.related[0]
    let note = ref.range
    let clue = clues[0]
    if (ref.kind != "note" || ref.message != "found candidate" ||
        note.beginFile != d.file || note.endFile != d.file || note.beginLine != clue.start.line ||
        note.endLine != clue.end.line || note.beginColumn != clue.start.column ||
        note.endColumn != clue.end.column) { return None }
    var decl: Int64 = -1
    for (i in 0..t.items.size) {
        if (t.word(i) == "import") { return None }
        if (t.word(i) != clue.name) { continue }
        if (t.word(i - 1) == "func" && t.items[i].block < 0 && t.items[i].start == clue.start.byteOffset) {
            decl = i
        } else if (t.word(i + 1) != "(" || ["func", "let", "var", "."].contains(t.word(i - 1))) {
            return None
        }
    }
    if (decl < 0 || t.word(decl + 1) != "(") { return None }
    let parameters = t.parts(decl + 1)
    let args = t.parts(open)
    if (parameters.size != args.size + 1 || parameters.size > 8) { return None }
    let count = parameters.size
    let hint = if (count == 1) { "expected 1 argument, found 0" }
        else { "expected ${count} arguments, found ${args.size}" }
    if (d.hint != hint) { return None }
    let signature = ArrayList<String>()
    var expectedStart = open + 1
    for (i in 0..count) {
        let (a,b) = parameters[i]
        if (b != a + 3 || !t.isName(a) || t.word(a + 1) != ":" || !t.isName(a + 2) ||
            t.word(a) == "_" || t.word(a).size > 96 || t.items[a].line != t.items[a + 2].line) { return None }
        let typ = t.word(a + 2)
        if (!fits(0, typ) && typ != "String" && typ != "Bool") { return None }
        signature.add(if (typ == "String") { "Struct-String" } else { typ })
        if (i < args.size) {
            let (first,end) = args[i]
            if (first != expectedStart || !priorArgument(t, first, end, typ)) { return None }
            expectedStart = end + 1
        }
    }
    if (d.message != "missing argument for parameter list '(" +
        String.join(signature.toArray(), delimiter: ", ") + ")' in call") { return None }
    let (last,_) = parameters[count - 1]
    let declaration = positions.atByteOffset(t.items[last].start) ?? return None
    let insert = positions.atByteOffset(t.items[close].start) ?? return None
    ArgumentPrompt(clue.name, t.word(last), t.word(last + 2), count, declaration, insert, source)
}
