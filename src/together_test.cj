package cjdiag

import std.unittest.*
import std.unittest.testmacro.*

private func joinedRaw(entry: String, helper: String, column: Int64, errors: Int64): String {
    let pos = "{\"File\":" + jsonString(helper) + ",\"Line\":1,\"Column\":${column}}"
    let note = "{\"Message\":\"found candidate\",\"MainHint\":{\"Range\":{\"Begin\":" + pos +
        ",\"End\":" + pos + "}}}"
    "{\"Num\":{\"Errors\":${errors}},\"Diags\":[{\"DiagKind\":\"sema_wrong_number_of_arguments\"," +
        "\"Severity\":\"error\",\"Message\":\"private argument message\",\"Location\":{\"File\":" +
        jsonString(entry) + ",\"Line\":1,\"Column\":1},\"Notes\":[" + note + "," + note + "]}]}"
}

@Test
func crossFileEvidenceRequiresExactPathsAndValidOffsets(): Unit {
    let files = [SourceUnit("a/code.cj", "go()"), SourceUnit("b/code.cj", "茶go")]
    let raw = joinedRaw("a/code.cj", "b/code.cj", 4, 1)
    let report = diagnoseTogether(files, raw, 1)
    @Expect(report.parts, 2)
    @Expect(report.issues.size, 1)
    let issue = report.issues[0]
    @Expect(issue.location.getOrThrow().part, 1)
    @Expect(issue.references.size, 1)
    @Expect(issue.references[0].part, 2)
    @Expect(issue.references[0].role, "candidate")
    @Expect(issue.references[0].position.utf16Column, 1)
    @Expect(!report.toJson().contains("private"))
    @Expect(!report.toJson().contains("code.cj"))
    @Expect(report.toJson(includeText: true).contains("private argument message"))
    let other = diagnoseTogether(files, joinedRaw("code.cj", "b/code.cj", 4, 1), 1)
    @Expect(other.issues[0].location.isNone())
    @Expect(other.issues[0].references.isEmpty())
    for (text in [joinedRaw("a/code.cj", "code.cj", 4, 1), joinedRaw("a/code.cj", "b/code.cj", 2, 1),
        joinedRaw("a/code.cj", "b/code.cj", 99, 1), joinedRaw("a/code.cj", "b/code.cj", 4, 2),
        joinedRaw("a/code.cj", "a/code.cj", 1, 1)]) {
        @Expect(diagnoseTogether(files, text, 1).issues[0].references.isEmpty())
    }
    @Expect(diagnoseTogether(files, raw, 0).issues.isEmpty())
    @Expect(diagnoseTogether(files, "not-json", 1).result.status, "tool_error")
    @Expect(diagnoseTogether(files, "", 0).result.status, "compile_passed")
    let _ = @ExpectThrows[IllegalArgumentException](diagnoseTogether([files[0]], raw, 1))
    let _ = @ExpectThrows[IllegalArgumentException](diagnoseTogether([files[0], files[0]], raw, 1))
}
