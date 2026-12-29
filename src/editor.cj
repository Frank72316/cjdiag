package cjdiag

import std.collection.ArrayList
import std.collection.HashSet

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

/**
 * LSP quick fixes for one open file. The host supplies the trusted URI and the
 * version compiled with this exact UTF-16 document snapshot. No file or command
 * is read from the diagnostic stream. No action is marked preferred.
 */
public func editorCodeActions(source: String, view: Analysis, uri: String, version: Int64): String {
    editorActions(source, view, uri, version, false)
}

/**
 * Opt-in menu of mutually exclusive choices. Show these separately from
 * fixes. A host must never select a default or combine multiple choices.
 */
public func editorChoiceActions(source: String, view: Analysis, uri: String, version: Int64): String {
    if (view.issues.size != 1 || view.result.diagnostics.size != 1) { return "[]" }
    editorActions(source, view, uri, version, true)
}

private func editorActions(source: String, view: Analysis, uri: String, version: Int64, explicit: Bool): String {
    if (view.result.status != "compile_failed" || view.result.parseState != "complete" ||
        version < 0 || version > 2147483647 || !uri.startsWith("file:///") || uri.size <= 8 || uri.size > 4096 ||
        source.size > 65536 || view.issues.size > 64) { return "[]" }
    for (ch in uri.runes()) {
        if (UInt32(ch) <= 32 || UInt32(ch) == 127 || ch == r'\\' || ch == r'?' || ch == r'#') { return "[]" }
    }
    let seen = HashSet<String>()
    let items = ArrayList<String>()
    let document = "{\"uri\":" + jsonString(uri) + ",\"version\":${version}}"
    for (issue in view.issues) {
        let edits: Array<EditSuggestion> = if (explicit) { issue.choices }
            else if (let Some(change) <- issue.suggestion) { [change] }
            else { [] }
        for (change in edits) {
            if (!change.matches(source)) { return "[]" }
            let span = "{\"start\":" + editorPosition(change.start) + ",\"end\":" + editorPosition(change.end) + "}"
            let replacement = "{\"range\":" + span + ",\"newText\":" + jsonString(change.after) + "}"
            if (!seen.add(replacement)) { continue }
            let location = "第 ${change.start.line} 行"
            let action = if (change.before.isEmpty()) { "补上 " + change.after.trimAscii() } else {
                change.before + " → " + change.after
            }
            let label = if (explicit) { oneLine(change.title) + "  ·  " } else { "" }
            let title = "cjdiag · " + location + "  " + label + oneLine(action)
            items.add("{\"title\":" + jsonString(title) + ",\"kind\":\"quickfix\",\"edit\":{\"documentChanges\":[" +
                "{\"textDocument\":" + document + ",\"edits\":[" + replacement + "]}]}}")
        }
    }
    "[" + String.join(items.toArray(), delimiter: ",") + "]"
}
