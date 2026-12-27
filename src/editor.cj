package cjdiag

import std.collection.ArrayList

/** A half-open selection in one source snapshot. A point fallback has fromHint == false. */
public class SourceRange {
    public let start: SourcePosition
    public let end: SourcePosition
    public let fromHint: Bool

    init(start: SourcePosition, end: SourcePosition, fromHint: Bool) {
        this.start = start
        this.end = end
        this.fromHint = fromHint
    }
}

/** Require an exact file and a valid primary location before considering MainHint.Range. */
public func diagnosticRange(index: SourceIndex, file: String, diagnostic: Diagnostic): ?SourceRange {
    if (file.isEmpty() || diagnostic.file != file) {
        return None
    }
    if (let Some(point) <- index.locate(diagnostic.line, diagnostic.column)) {
        if (let Some(hint) <- diagnostic.hintRange) {
            if (let Some(span) <- resolveHintRange(index, file, hint, point)) {
                return Some(span)
            }
        }
        return Some(SourceRange(point, point, false))
    }
    None
}

private func resolveHintRange(index: SourceIndex, file: String, hint: DiagnosticRange, point: SourcePosition): ?SourceRange {
    if (hint.beginFile != file || hint.endFile != file) {
        return None
    }
    // Most hints begin at Location. Avoid decoding that line twice.
    let begin = if (point.line == hint.beginLine && point.column == hint.beginColumn) {
        Some(point)
    } else {
        index.locate(hint.beginLine, hint.beginColumn)
    }
    if (let Some(start) <- begin) {
        if (let Some(end) <- index.locate(hint.endLine, hint.endColumn)) {
            if (start.byteOffset <= end.byteOffset) {
                return Some(SourceRange(start, end, true))
            }
        }
    }
    None
}

/** Serialize one file's diagnostics as a JSON array for an LSP client using UTF-16. */
public func editorDiagnostics(source: String, file: String, result: CompileResult): String {
    editorDiagnostics(SourceIndex(source), file, result)
}

/** Reuse a SourceIndex for the exact text supplied to cjc. */
public func editorDiagnostics(index: SourceIndex, file: String, result: CompileResult): String {
    let items = ArrayList<String>()
    for (d in result.diagnostics) {
        let severity = match (d.severity) {
            case "error" => 1
            case "warning" => 2
            case "note" => 3
            case _ => 0
        }
        if (severity == 0) {
            continue
        }
        let message = editorMessage(d)
        if (message.isEmpty()) {
            continue
        }
        if (let Some(span) <- diagnosticRange(index, file, d)) {
            items.add(
                "{\"range\":{\"start\":" + editorPosition(span.start) + ",\"end\":" + editorPosition(span.end) +
                    "},\"severity\":${severity},\"code\":" + jsonString(d.code) + ",\"source\":\"cjc\",\"message\":" +
                    jsonString(message) + "}")
        }
    }
    "[" + String.join(items.toArray(), delimiter: ",") + "]"
}

private func editorMessage(d: Diagnostic): String {
    let text = d.message.trimAscii()
    let hint = d.hint.trimAscii()
    if (text.isEmpty()) {
        return hint
    }
    if (hint.isEmpty() || text.contains(hint)) {
        return text
    }
    text + "\n" + hint
}

private func editorPosition(p: SourcePosition): String {
    "{\"line\":${p.line - 1},\"character\":${p.utf16Column}}"
}
