package cjdiag

import std.collection.*

// artifactPath is a raw workspace path. Only percent-encode bytes after
// checking its segments, so "dir/../file" cannot become a report location.
private func sarifUri(artifactPath: String): String {
    let path = artifactPath.replace("\\", "/")
    let bytes = path.toArray()
    let output = ArrayList<UInt8>()
    let hex = "0123456789ABCDEF".toArray()
    var start: Int64 = 0
    for (i in 0..(bytes.size + 1)) {
        if (i == bytes.size || bytes[i] == 47) {
            // Reject empty segments, "." and "..", including Windows aliases.
            if (i == start || bytes[i - 1] == 46 || bytes[i - 1] == 32) {
                throw Exception("Expected a workspace-relative artifact path")
            }
            if (i < bytes.size) { output.add(47) }
            start = i + 1
            continue
        }
        let b = bytes[i]
        if (b < 32 || b == 127 || b == 58) {
            throw Exception("Invalid character in artifact path")
        }
        if ((b >= 65 && b <= 90) || (b >= 97 && b <= 122) || (b >= 48 && b <= 57) ||
            b == 45 || b == 46 || b == 95 || b == 126) {
            output.add(b)
        } else {
            output.add(37)
            output.add(hex[Int64(b) / 16])
            output.add(hex[Int64(b) % 16])
        }
    }
    String.fromUtf8(output.toArray())
}

private func sarifMessage(d: Diagnostic): String {
    let text = d.message.trimAscii()
    let hint = d.hint.trimAscii()
    let message = if (text.isEmpty()) { hint }
        else if (hint.isEmpty() || text.contains(hint)) { text }
        else { text + "\n" + hint }
    if (message.isEmpty()) { throw Exception("Diagnostic has no message") }
    // SARIF 3.11.5 reserves braces for indexed argument placeholders.
    jsonString(message.replace("{", "{{").replace("}", "}}"))
}

private func sarifPoint(index: SourceIndex, p: SourcePosition): (Int64, Int64) {
    // An insertion after a final newline belongs to the preceding physical
    // line, counting the trailing LF or CRLF (SARIF 3.30.2, example 8).
    if (p.line == index.lineCount && p.line > 1 && p.lineText.isEmpty()) {
        let prior = index.locate(p.line - 1, 1).getOrThrow()
        return (prior.line, p.utf16Offset - prior.utf16Offset + 1)
    }
    (p.line, p.utf16Column + 1)
}

private func sarifRegion(index: SourceIndex, span: SourceRange): String {
    let (line, col) = sarifPoint(index, span.start)
    let (last, endCol) = sarifPoint(index, span.end)
    "{\"startLine\":${line},\"startColumn\":${col},\"endLine\":${last},\"endColumn\":${endCol}}"
}

/**
 * Export one source snapshot as SARIF 2.1.0 without reading or writing files.
 * file must match cjc's Location.File. artifactPath is a raw workspace-relative
 * path. Invalid paths and incomplete or unlocatable reports raise an exception.
 */
public func sarifReport(source: String, file: String, artifactPath: String, result: CompileResult): String {
    if (file.trimAscii().isEmpty()) { throw Exception("Missing compiler file name") }
    if ((result.status != "compile_passed" && result.status != "compile_failed") ||
        (result.parseState != "complete" && result.parseState != "empty")) {
        throw Exception("Cannot report incomplete compiler output")
    }
    let artifact = "{\"uriBaseId\":\"%SRCROOT%\",\"uri\":" + jsonString(sarifUri(artifactPath)) + "}"
    let index = SourceIndex(source)
    let ruleNumbers = HashMap<String, Int64>()
    let rules = ArrayList<String>()
    let findings = ArrayList<String>()
    var hasError = false
    for (d in result.diagnostics) {
        if (d.file != file) { continue }
        if (!["error", "warning", "note"].contains(d.severity)) {
            throw Exception("Unsupported cjc severity")
        }
        let location = diagnosticRange(index, file, d)
        if (location.isNone()) { throw Exception("Diagnostic location does not match the source") }
        let region = sarifRegion(index, location.getOrThrow())
        let code = if (d.code.trimAscii().isEmpty()) { "cjc.unknown" } else { d.code }
        if (!ruleNumbers.contains(code)) {
            ruleNumbers[code] = rules.size
            rules.add("{\"id\":" + jsonString(code) + "}")
        }
        if (d.severity == "error") { hasError = true }
        let ruleIndex = ruleNumbers[code]
        findings.add("{\"ruleId\":" + jsonString(code) + ",\"ruleIndex\":${ruleIndex},\"level\":" +
            jsonString(d.severity) + ",\"message\":{\"text\":" + sarifMessage(d) +
            "},\"locations\":[{\"physicalLocation\":{\"artifactLocation\":" + artifact +
            ",\"region\":" + region + "}}]}")
    }
    if (((result.status == "compile_failed") != hasError) ||
        (!result.diagnostics.isEmpty() && findings.isEmpty())) {
        throw Exception("No matching diagnostics for this compiler file")
    }
    let schema = "https://docs.oasis-open.org/sarif/sarif/v2.1.0/os/schemas/sarif-schema-2.1.0.json"
    "{\"$schema\":" + jsonString(schema) + ",\"version\":\"2.1.0\",\"runs\":[{" +
        "\"columnKind\":\"utf16CodeUnits\",\"tool\":{\"driver\":{\"name\":\"cjc\",\"rules\":[" +
        String.join(rules.toArray(), delimiter: ",") + "]}},\"results\":[" +
        String.join(findings.toArray(), delimiter: ",") + "]}]}"
}
