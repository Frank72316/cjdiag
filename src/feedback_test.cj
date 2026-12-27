package cjdiag

import std.unittest.*
import std.unittest.testmacro.*

private func feedbackCase(code: String, hint: String): Analysis {
    let raw = "{\"Diags\":[{\"DiagKind\":" + jsonString(code) + ",\"Severity\":\"error\"," +
        "\"Message\":\"original compiler message\", \"Location\":{\"File\":\"app.cj\",\"Line\":1,\"Column\":1}," +
        "\"MainHint\":{\"Content\":" + jsonString(hint) + "}}],\"Num\":{\"Errors\":1}}"
    diagnose("sourceIsLocal", "app.cj", raw, 1)
}

@Test
func feedbackNamesTheTypes(): Unit {
    let view = feedbackCase("sema_mismatched_types", "expected 'Int64', found 'Struct-String'")
    let reason = "这里需要 Int64（整数），实际得到的是 String（字符串）。"
    @Expect(view.primary.getOrThrow().reason, reason)
    @Expect(view.toText().contains(reason))
    let report = JsonReader(view.toJson()).parse()
    @Expect(report.field("libraryVersion").stringValue(), cjdiagVersion())
    @Expect(report.field("diagnosticCount").integerValue(), 1)
    @Expect(report.field("issues").items[0].field("reason").stringValue(), reason)
    @Expect(!view.toJson().contains("sourceIsLocal"))
    @Expect(!view.toJson().contains("app.cj"))
}

@Test
func feedbackUsesExactCompilerShapes(): Unit {
    let code = "sema_wrong_number_of_arguments"
    @Expect(feedbackCase(code, "expected 2 arguments, found 1").primary.getOrThrow().reason,
        "这里需要 2 个参数，实际传入了 1 个。")
    @Expect(feedbackCase(code, "expected 1 argument, found 0").primary.getOrThrow().reason,
        "这里需要 1 个参数，实际传入了 0 个。")
    for (bad in ["expected x arguments, found 2", "expected 3 arguments, found -1",
        "expected 2 arguments, found 1.", "expected 2 arguments, found 1 today"]) {
        @Expect(!feedbackCase(code, bad).primary.getOrThrow().reason.contains("实际传入"))
    }
    let unknown = feedbackCase("future_unknown", "expected 2 arguments, found 1")
    @Expect(unknown.primary.getOrThrow().reason, "original compiler message")
    @Expect(!unknown.primary.getOrThrow().advice.matched)
}

@Test
func feedbackDistinguishesFailuresAndMissingFiles(): Unit {
    let ok = diagnose("", "app.cj", "", 0)
    @Expect(ok.toText().contains("运行结果仍需单独验证"))
    @Expect(JsonReader(ok.toJson()).parse().field("issues").items.size, 0)
    let mismatch = OfflineAnalyzer().analyze("x", "other.cj", feedbackCase("demo", "x").result)
    @Expect(mismatch.toText().contains("Location.File"))
    @Expect(!mismatch.toText().contains("编译通过"))
    let broken = diagnose("", "app.cj", "invalid", 0)
    @Expect(broken.toText().contains("无法确认编译结果"))
    @Expect(JsonReader(broken.toJson()).parse().field("status").stringValue(), "tool_error")
}

@Test
func feedbackSignatureExport(): Unit {
    let prefix = "main() { let s = [1, 2]; s.slice"
    let raw = "{\"Diags\":[{\"DiagKind\":\"sema_wrong_number_of_arguments\",\"Severity\":\"error\"," +
        "\"Message\":\"bad arguments\",\"Location\":{\"File\":\"app.cj\",\"Line\":1,\"Column\":${prefix.size + 1}}}]," +
        "\"Num\":{\"Errors\":1}}"
    let view = diagnose(prefix + "(0..1) }", "app.cj", raw, 1)
    let report = JsonReader(view.toJson()).parse()
    @Expect(report.field("evidence").items[0].field("hits").items[0].field("id").stringValue(), "Array.slice")
    @Expect(view.toText().contains("len: Int64"))
    let start = report.field("issues").items[0].field("range").field("start")
    @Expect(start.field("character").integerValue(), prefix.size)
    @Expect(start.field("line").integerValue(), 0)
}

@Test
func feedbackSanitizesUntrustedConsoleText(): Unit {
    let view = feedbackCase("future_unknown", "A\u{1B}[31m\nB\t\u{202e}C")
    let text = view.toText()
    @Expect(!text.contains("\u{1B}"))
    @Expect(!text.contains("\u{202e}"))
    @Expect(!text.contains("\t"))
    let item = JsonReader(view.toJson()).parse().field("issues").items[0]
    @Expect(item.field("action").stringValue(), "A\u{1B}[31m\nB\t\u{202e}C")
}
