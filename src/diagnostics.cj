package cjdiag

import std.collection.*

// A cjc location is one-based in UTF-8 bytes. Zero means unavailable.
public class Diagnostic {
    public let code: String
    public let severity: String
    public let message: String
    public let hint: String
    public let file: String
    public let line: Int64
    public let column: Int64

    public init(code: String, severity: String, message: String, hint: String, file: String,
                line: Int64, column: Int64) {
        this.code = code
        this.severity = severity
        this.message = message
        this.hint = hint
        this.file = file
        this.line = line
        this.column = column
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
        location.field("File").stringValue(), line, column)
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
    match (d.code) {
        case "sema_wrong_number_of_arguments" => "核对函数声明中的参数个数，再检查调用处是否漏传或多传了参数。"
        case "sema_mismatched_types" => "对照期望类型和实际类型，检查赋值、传参或返回值。"
        case "sema_undeclared_identifier" => "检查标识符拼写、声明位置、作用域和导入。"
        case _ => if (d.hint.isEmpty()) { d.message } else { d.hint }
    }
}
