package cjdiag

import std.collection.*

// cjc hint spans have an exclusive end. They may refer to a different file.
public class DiagnosticRange {
    public let beginFile: String
    public let beginLine: Int64
    public let beginColumn: Int64
    public let endFile: String
    public let endLine: Int64
    public let endColumn: Int64

    public init(beginFile: String, beginLine: Int64, beginColumn: Int64,
                endFile: String, endLine: Int64, endColumn: Int64) {
        this.beginFile = beginFile
        this.beginLine = beginLine
        this.beginColumn = beginColumn
        this.endFile = endFile
        this.endLine = endLine
        this.endColumn = endColumn
    }
}

/** Optional cjc secondary location, attached only to its own diagnostic. */
public class DiagnosticRelation {
    public DiagnosticRelation(public let kind: String, public let message: String, public let range: DiagnosticRange,
        public let replacement!: String = "") {}
}

private func hintSpan(item: JsonValue): ?DiagnosticRange {
    readSpan(item.field("MainHint").field("Range"))
}

private func readSpan(span: JsonValue): ?DiagnosticRange {
    let first = span.field("Begin")
    let last = span.field("End")
    if (first.kind != "object" || last.kind != "object") { return None }
    try {
        return DiagnosticRange(first.field("File").stringValue(), first.field("Line").integerValue(),
            first.field("Column").integerValue(), last.field("File").stringValue(),
            last.field("Line").integerValue(), last.field("Column").integerValue())
    } catch (_: Exception) {
        // Auxiliary metadata should not hide a valid primary diagnostic.
        return None
    }
}

private func readRelated(item: JsonValue): Array<DiagnosticRelation> {
    let found = ArrayList<DiagnosticRelation>()
    for (key in ["OtherHints", "Notes"]) {
        let parts = item.field(key)
        if (parts.kind == "null") { continue }
        if (parts.kind != "array" || parts.items.size + found.size > 8) { return [] }
        for (part in parts.items) {
            let other = key == "OtherHints"
            let text = part.field(if (other) { "Content" } else { "Message" }).stringValue()
            let range = if (other) { readSpan(part.field("Range")) } else { hintSpan(part) }
            if (text.isEmpty() || text.size > 512) { continue }
            if (let Some(span) <- range) {
                if (span.beginLine < 1 || span.endLine < span.beginLine || span.beginColumn < 1 ||
                    span.endColumn < 1 || span.beginFile.isEmpty() || span.endFile.isEmpty()) { continue }
                found.add(DiagnosticRelation(if (other) { "hint" } else { "note" }, text, span))
            }
        }
    }
    // Preserve a compiler fix only when it consists of one explicit span.
    // Consumers still have to validate it against the file and diagnostic.
    let helps = item.field("Helps")
    if (helps.kind == "array" && helps.items.size == 1 && found.size < 8) {
        let help = helps.items[0]
        let changes = help.field("Substitutions")
        let text = help.field("Message").stringValue()
        if (changes.kind == "array" && changes.items.size == 1 && !text.isEmpty() && text.size <= 512) {
            let change = changes.items[0]
            let value = change.field("Content").stringValue()
            if (let Some(range) <- readSpan(change.field("Range"))) {
                if (!value.isEmpty() && value.size <= 192 && !range.beginFile.isEmpty() &&
                    range.beginFile == range.endFile && range.beginLine > 0 && range.beginLine == range.endLine &&
                    range.beginColumn > 0 && range.endColumn > range.beginColumn) {
                    found.add(DiagnosticRelation("help", text, range, replacement: value))
                }
            }
        }
    }
    found.toArray()
}

// A cjc location is one-based in UTF-8 bytes. Zero means unavailable.
public class Diagnostic {
    public let code: String
    public let severity: String
    public let message: String
    public let hint: String
    public let file: String
    public let line: Int64
    public let column: Int64
    public let hintRange: ?DiagnosticRange
    public let related: Array<DiagnosticRelation>

    public init(code: String, severity: String, message: String, hint: String, file: String,
                line: Int64, column: Int64, hintRange!: ?DiagnosticRange = None,
                related!: Array<DiagnosticRelation> = []) {
        this.code = code
        this.severity = severity
        this.message = message
        this.hint = hint
        this.file = file
        this.line = line
        this.column = column
        this.hintRange = hintRange
        this.related = related
    }

    public func toJson(): String {
        "{\"code\":" + jsonString(code) + ",\"severity\":" + jsonString(severity) +
        ",\"message\":" + jsonString(message) + ",\"hint\":" + jsonString(hint) +
        ",\"file\":" + jsonString(file) + ",\"line\":${line},\"column\":${column}}"
    }
}

public class CompileResult {
    public let exitCode: Int64
    public let status: String
    public let parseState: String
    public let detail: String
    public let diagnostics: Array<Diagnostic>

    init(exitCode: Int64, status: String, parseState: String, detail: String,
         diagnostics: Array<Diagnostic>) {
        this.exitCode = exitCode
        this.status = status
        this.parseState = parseState
        this.detail = detail
        this.diagnostics = diagnostics
    }

    public func toJson(): String {
        let rows = ArrayList<String>()
        for (item in diagnostics) { rows.add(item.toJson()) }
        "{\"status\":" + jsonString(status) + ",\"exitCode\":${exitCode},\"parseState\":" +
        jsonString(parseState) + ",\"detail\":" + jsonString(detail) +
        ",\"diagnostics\":[" + String.join(rows.toArray(), delimiter: ",") + "]}"
    }
}

private func readDiagnostic(item: JsonValue): Diagnostic {
    let location = item.field("Location")
    let line = location.field("Line").integerValue()
    let column = location.field("Column").integerValue()
    if (line < 0 || column < 0) { throw Exception("Negative diagnostic coordinates") }
    Diagnostic(item.field("DiagKind").stringValue(), item.field("Severity").stringValue(),
        item.field("Message").stringValue(), item.field("MainHint").field("Content").stringValue(),
        location.field("File").stringValue(), line, column, hintRange: hintSpan(item), related: readRelated(item))
}

private func incompleteCount(num: JsonValue, key: String, seen: Int64): Bool {
    let field = num.field(key)
    if (field.kind == "null" && key == "Warnings") { return false }
    if (field.kind != "number") { throw Exception("Missing diagnostic counts") }
    let total = field.integerValue()
    if (total < seen) { throw Exception("Inconsistent diagnostic counts") }
    let printed = num.field("Printed" + key)
    if (printed.kind != "null" && printed.integerValue() != seen) {
        throw Exception("Inconsistent printed counts")
    }
    total > seen
}

// Parse one invocation. The process exit code is independent evidence of success.
public func parseDiagnostics(raw: String, exitCode: Int64): CompileResult {
    try {
        let reader = JsonReader(raw)
        if (raw.trimAscii().isEmpty()) {
            if (exitCode == 0) { return CompileResult(0, "compile_passed", "empty", "", []) }
            return CompileResult(exitCode, "tool_error", "empty", "No compiler diagnostics", [])
        }
        let root = reader.parse()
        let items = root.field("Diags")
        let num = root.field("Num")
        if (items.kind != "array" || num.kind != "object") { throw Exception("Missing Diags or Num") }
        let rows = ArrayList<Diagnostic>()
        var errors: Int64 = 0
        var warnings: Int64 = 0
        var partial = false
        for (item in items.items) {
            let d = readDiagnostic(item)
            if (d.severity == "error") { errors++ }
            else if (d.severity == "warning") { warnings++ }
            else if (d.severity != "note") { partial = true }
            if (d.message.trimAscii().isEmpty() || (d.line == 0) != (d.column == 0)) { partial = true }
            rows.add(d)
        }
        let missingErrors = incompleteCount(num, "Errors", errors)
        let missingWarnings = incompleteCount(num, "Warnings", warnings)
        partial = partial || missingErrors || missingWarnings
        let state = if (partial) { "partial" } else { "complete" }
        let detail = if (partial) { "Some diagnostics are missing or incomplete" } else { "" }
        if (exitCode == 0 && errors == 0 && !partial) {
            return CompileResult(0, "compile_passed", state, detail, rows.toArray())
        }
        if (exitCode == 1 && (errors > 0 || missingErrors)) {
            return CompileResult(1, "compile_failed", state, detail, rows.toArray())
        }
        CompileResult(exitCode, "tool_error", state, "Exit code and diagnostics do not confirm compilation", rows.toArray())
    } catch (e: Exception) {
        CompileResult(exitCode, "tool_error", "invalid", e.message, [])
    }
}

// Stable rule-based next steps. Preserve the compiler's own message separately.
public func explainDiagnostic(d: Diagnostic): String {
    guidance(d).action
}
