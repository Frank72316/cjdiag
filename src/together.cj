package cjdiag

import std.collection.*

/** One snapshot from the same cjc invocation. name must match Location.File exactly. */
public class SourceUnit {
    public SourceUnit(public let name: String, public let source: String) {}
}

/** File ordinal and line start at one. UTF-16 columns start at zero. */
public class ProgramPoint {
    ProgramPoint(public let part: Int64, public let position: SourcePosition, public let role: String) {}

    func json(): String {
        "{\"part\":${part},\"line\":${position.line},\"column\":${position.column}," +
        "\"utf16Column\":${position.utf16Column},\"role\":" + jsonString(role) + "}"
    }
}

/** A diagnostic plus the secondary locations attached to it by cjc. */
public class TogetherIssue {
    TogetherIssue(public let diagnostic: Diagnostic, public let location: ?ProgramPoint,
        public let references: Array<ProgramPoint>, public let title: String, public let reason: String,
        public let action: String) {}

    func json(details: Bool): String {
        let point = if (let Some(p) <- location) { p.json() } else { "null" }
        let refs = ArrayList<String>()
        for (ref in references) { refs.add(ref.json()) }
        let level = if (["error", "warning", "note"].contains(diagnostic.severity)) {
            diagnostic.severity
        } else { "unknown" }
        let text = if (details) {
            ",\"code\":" + jsonString(diagnostic.code) + ",\"title\":" + jsonString(title) +
            ",\"reason\":" + jsonString(reason) + ",\"action\":" + jsonString(action) +
            ",\"message\":" + jsonString(oneLine(diagnostic.message)) + ",\"hint\":" + jsonString(oneLine(diagnostic.hint))
        } else { "" }
        "{\"severity\":" + jsonString(level) + ",\"location\":" + point +
        ",\"references\":[" + String.join(refs.toArray(), delimiter: ",") + "]" + text + "}"
    }
}

/** One build has one status. Absence of a diagnostic is not success for a file. */
public class TogetherReport {
    TogetherReport(public let result: CompileResult, public let parts: Int64, public let issues: Array<TogetherIssue>) {}

    /** Full raw diagnostics remain available through result. */
    public prop truncated: Bool { get() { result.status != "tool_error" && result.diagnostics.size > issues.size } }

    /** Default JSON contains no source, names, compiler text or free-form fields. */
    public func toJson(includeText!: Bool = false): String {
        let rows = ArrayList<String>()
        for (issue in issues) { rows.add(issue.json(includeText)) }
        "{\"schemaVersion\":1,\"libraryVersion\":" + jsonString(cjdiagVersion()) +
        ",\"mode\":\"together\",\"parts\":${parts},\"status\":" + jsonString(result.status) +
        ",\"parseState\":" + jsonString(result.parseState) + ",\"exitCode\":${result.exitCode}," +
        "\"truncated\":${truncated},\"issues\":[" + String.join(rows.toArray(), delimiter: ",") + "]}"
    }
}

private func referenceRole(d: Diagnostic, ref: DiagnosticRelation): String {
    if (ref.kind == "note" && ref.message == "found candidate") { return "candidate" }
    if (ref.kind == "note" && ref.message == "conflict with the declaration") { return "conflict" }
    if (d.code == "package_multiple_package_declarations" && ref.kind == "note" &&
        ref.message.startsWith("another different package declaration ")) { return "package" }
    "related"
}

private class UnitIndex {
    private let names = HashMap<String, Int64>()
    private let positions = ArrayList<SourceIndex>()

    init(units: Array<SourceUnit>) {
        for (unit in units) {
            if (unit.name.trimAscii().isEmpty() || unit.name.contains("\u{0000}") || names.contains(unit.name) ||
                unit.source.size > 65536 || unit.source.contains("\u{0000}")) {
                throw IllegalArgumentException("Expected distinct file names and UTF-8 source of at most 64 KiB per file")
            }
            names[unit.name] = positions.size
            positions.add(SourceIndex(unit.source))
        }
    }

    func point(name: String, line: Int64, column: Int64, role: String): ?ProgramPoint {
        if (!names.contains(name) || line < 1 || column < 1) { return None }
        let i = names[name]
        if (let Some(p) <- positions[i].locate(line, column)) {
            return ProgramPoint(i + 1, p, role)
        }
        None
    }

    func links(d: Diagnostic): Array<ProgramPoint> {
        let refs = ArrayList<ProgramPoint>()
        for (ref in d.related) {
            let r = ref.range
            if (ref.kind == "help" || r.beginFile == d.file || r.beginFile != r.endFile) { continue }
            let first = point(r.beginFile, r.beginLine, r.beginColumn, referenceRole(d, ref)) ?? continue
            let last = point(r.endFile, r.endLine, r.endColumn, "end") ?? continue
            if (first.position.byteOffset > last.position.byteOffset) { continue }
            var duplicate = false
            for (p in refs) {
                if (p.part == first.part && p.position.byteOffset == first.position.byteOffset) { duplicate = true }
            }
            if (!duplicate) { refs.add(first) }
        }
        refs.toArray()
    }
}

/**
 * Interpret one captured cjc command over 2 to 8 related source files.
 * Never reads a path, joins unrelated outputs or proposes a cross-file edit.
 */
public func diagnoseTogether(units: Array<SourceUnit>, raw: String, exitCode: Int64): TogetherReport {
    if (units.size < 2 || units.size > 8) { throw IllegalArgumentException("Expected 2 to 8 source files") }
    let index = UnitIndex(units)
    let result = parseDiagnostics(raw, exitCode)
    let rows = ArrayList<TogetherIssue>()
    if (result.status != "tool_error") {
        for (d in result.diagnostics) {
            if (rows.size == 64) { break }
            let at = index.point(d.file, d.line, d.column, "primary")
            let links: Array<ProgramPoint> = if (at.isSome() && result.parseState == "complete") {
                index.links(d)
            } else { [] }
            let info = Issue(d, guidance(d), None, "", [], None)
            rows.add(TogetherIssue(d, at, links, info.title, oneLine(info.reason), oneLine(info.action)))
        }
    }
    TogetherReport(result, units.size, rows.toArray())
}
