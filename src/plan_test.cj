package cjdiag

import std.collection.*
import std.unittest.*
import std.unittest.testmacro.*

private func errorName(name: String, column: Int64): Diagnostic {
    Diagnostic("sema_undeclared_identifier", "error", "undeclared identifier '" + name + "'", "", "x.cj", 1, column)
}

private func viewFor(source: String, errors: Array<Diagnostic>): Analysis {
    OfflineAnalyzer().analyze(source, "x.cj", CompileResult(1, "compile_failed", "complete", "", errors))
}

@Test
func planSortsDeduplicatesAndRefusesStaleText(): Unit {
    let p = "main() { let n: Int64 = "
    let q = p + "three; let ok: Bool = "
    let r = q + "False; println("
    let source = r + "unbound) }"
    let a = errorName("three", p.size + 1)
    let b = errorName("False", q.size + 1)
    let c = errorName("unbound", r.size + 1)
    let view = viewFor(source, [b, a, a, c])
    let plan = planRepairs(view, source)
    @Expect(plan.state, "ready")
    @Expect(plan.covered, 3)
    @Expect(plan.errors, 4)
    @Expect(plan.edits.size, 2)
    let changed = plan.edits
    changed[0] = changed[1]
    @Expect(plan.edits[0].before, "three")
    @Expect(plan.preview(source).size, 1)
    @Expect(plan.preview(source)[0].before, source)
    @Expect(plan.preview(source)[0].after, p + "3; let ok: Bool = false; println(unbound) }")
    @Expect(plan.preview(source + " ").isEmpty())
    @Expect(plan.edits[0].preview(source)[0].after.contains("Bool = False"))
    @Expect(plan.applyTo(source).getOrThrow(), p + "3; let ok: Bool = false; println(unbound) }")
    @Expect(plan.applyTo(source + " ").isNone())
    @Expect(planRepairs(view, source + " ").state, "stale")
}

@Test
func conflictingHeaderInsertionsAreNotApplied(): Unit {
    let a = "main() { let first = "
    let b = a + "ArrayList<Int64>(); let second = "
    let text = b + "HashSet<Int64>() }"
    let x = errorName("ArrayList", a.size + 1)
    let y = errorName("HashSet", b.size + 1)
    let joined = planRepairs(viewFor(text, [x, y]), text)
    @Expect(joined.state, "overlap")
    @Expect(joined.edits.isEmpty())
    @Expect(joined.applyTo(text).isNone())
    let unique = planRepairs(viewFor(text, [x, x]), text)
    @Expect(unique.edits.size, 1)
    @Expect(unique.applyTo(text).getOrThrow(), "import std.collection.ArrayList\n" + text)
}

@Test
func limitIsOnDistinctEditsRatherThanOriginalErrors(): Unit {
    var text = "main() { "
    let errors = ArrayList<Diagnostic>()
    for (i in 0..9) {
        text += "let n" + i.toString() + ": Int64 = "
        errors.add(errorName("three", text.size + 1))
        text += "three; "
    }
    text += "}"
    let result = planRepairs(viewFor(text, errors.toArray()), text)
    @Expect(result.state, "limit_exceeded")
    @Expect(result.applyTo(text).isNone())
    @Expect(planRepairs(diagnose(text, "x.cj", "", 0), text).state, "none")
    @Expect(planRepairs(diagnose(text, "x.cj", "bad", 1), text).state, "incomplete")
}

@Test
func relatedLocationMustDescribeTheActualOpener(): Unit {
    let prefix = "main() { println"
    let before = prefix + "(12"
    let text = before + " }"
    let at = before.size + 1
    let opening = prefix.size + 1
    let mainHint = DiagnosticRange("x.cj", 1, at, "x.cj", 1, at + 1)
    for ((file, column, valid) in [("x.cj", opening, true), ("other.cj", opening, false),
                                  ("x.cj", opening - 1, false), ("x.cj", 5, false)]) {
        let r = DiagnosticRange(file, 1, column, file, 1, column + 1)
        let hint = DiagnosticRelation("hint", "to match this opening '('", r)
        let d = Diagnostic("parse_expected_right_delimiter", "error", "unclosed delimiter: '('",
            "expected ')' here", "x.cj", 1, at, hintRange: mainHint, related: [hint])
        let item = viewFor(text, [d]).primary.getOrThrow()
        @Expect(item.suggestion.isSome(), valid)
        if (valid) {
            let edit = item.suggestion.getOrThrow()
            @Expect(edit.before, "")
            @Expect(edit.start.byteOffset, edit.end.byteOffset)
            @Expect(edit.applyTo(text).getOrThrow(), before + ") }")
        }
    }
}

@Test
func relatedCompilerHintsStayWithTheirOwnIssue(): Unit {
    let raw = #"{"Diags":[{"DiagKind":"sema_redefinition","Severity":"error",
      "Message":"redefinition of declaration 'n'","Location":{"File":"x.cj","Line":1,"Column":23},
      "Notes":[{"Message":"'n' is previously declared here","MainHint":{"Range":{
      "Begin":{"File":"x.cj","Line":1,"Column":14},"End":{"File":"x.cj","Line":1,"Column":15}}}}]}],
      "Num":{"Errors":1}}"#
    let view = diagnose("main() { let n=1; let n=2; println(n) }", "x.cj", raw, 1)
    let issue = view.primary.getOrThrow()
    @Expect(issue.diagnostic.related.size, 1)
    @Expect(issue.diagnostic.related[0].kind, "note")
    @Expect(issue.clues[0].kind, "previous_definition")
    @Expect(issue.suggestion.isNone())
}

@Test
func similarMembersRequireMatchingOwnerAndUnambiguousName(): Unit {
    let start = "main() { let a = [1,2]; println(a."
    let text = start + "szie) }"
    let message = "'szie' is not a member of struct 'Array<Int64>'"
    let d = Diagnostic("sema_not_member_of", "error", message, "", "x.cj", 1, start.size + 1)
    let item = viewFor(text, [d]).primary.getOrThrow()
    @Expect(item.suggestion.getOrThrow().after, "size")
    let wrong = Diagnostic("sema_not_member_of", "error", "'szie' is not a member of struct 'String'",
        "", "x.cj", 1, start.size + 1)
    @Expect(viewFor(text, [wrong]).primary.getOrThrow().suggestion.isNone())
    let custom = OfflineAnalyzer([ApiEntry("a", "Array", "prop size: Int64"),
        ApiEntry("b", "Array", "prop szip: Int64")])
    let v = custom.analyze(text, "x.cj", CompileResult(1, "compile_failed", "complete", "", [d]))
    @Expect(v.primary.getOrThrow().suggestion.isNone())
}

@Test
func editorFixesUseUtf16AndOnlyTheEditorsOwnUri(): Unit {
    let prefix = "main() { println(\"中😀\"); let n: Int64 = "
    let text = prefix + "three; println(n) }"
    let d = errorName("three", prefix.size + 1)
    let view = viewFor(text, [d, d])
    let uri = "file:///D:/study/a%20b.cj"
    let payload = editorCodeActions(text, view, uri, 17)
    let items = JsonReader(payload).parse().items
    @Expect(items.size == 1)
    @Expect(items[0].field("kind").stringValue() == "quickfix")
    @Expect(!payload.contains("\"command\""))
    let edits = items[0].field("edit").field("documentChanges").items
    @Expect(edits.size == 1)
    @Expect(edits[0].field("textDocument").field("uri").stringValue() == uri)
    @Expect(edits[0].field("textDocument").field("version").integerValue() == 17)
    let change = edits[0].field("edits").items[0]
    @Expect(change.field("range").field("start").field("character").integerValue() == 40)
    @Expect(change.field("range").field("end").field("character").integerValue() == 45)
    @Expect(change.field("newText").stringValue() == "3")
    @Expect(editorCodeActions(text + " ", view, uri, 18), "[]")
    @Expect(editorCodeActions(text, view, uri, -1), "[]")
    @Expect(editorCodeActions(text, view, uri, 2147483648), "[]")
    for (bad in ["", "app:run", "file:///", "file://host/path", "file:///d?x", "file:///a b", "file:///b\n"]) {
        @Expect(editorCodeActions(text, view, bad, 0), "[]")
    }
}

@Test
func editorImportUsesAnEmptySelectionAndPreservesCrLf(): Unit {
    let prefix = "main() { let a = "
    let text = prefix + "ArrayList<Int64>() }\r\n"
    let d = errorName("ArrayList", prefix.size + 1)
    let view = viewFor(text, [d])
    let payload = editorCodeActions(text, view, "file:///src/a.cj", 0)
    let root = JsonReader(payload).parse().items[0]
    let edit = root.field("edit").field("documentChanges").items[0].field("edits").items[0]
    @Expect(edit.field("range").field("start").field("character").integerValue() == 0)
    @Expect(edit.field("range").field("end").field("character").integerValue() == 0)
    @Expect(edit.field("newText").stringValue() == "import std.collection.ArrayList\r\n")
}

@Test
func reviewLinesRespectBOMAndHideControlSequences(): Unit {
    let prefix = "main() { let n: Int64 = "
    let text = "\u{FEFF}" + prefix + "three; println(n) }\r\n"
    let record = viewFor(text, [errorName("three",prefix.size + 1)])
    let edit = record.primary.getOrThrow().suggestion.getOrThrow()
    let preview = edit.preview(text)
    @Expect(preview.size,1)
    @Expect(preview[0].line,1)
    @Expect(preview[0].after,prefix + "3; println(n) }")
    @Expect(edit.preview(text.trimAscii()).isEmpty())
    let dangerous = LineChange(3, "x\u{001b}[31m", "y\u{202E}z")
    @Expect(!dangerous.toText().contains("\u{001b}") && !dangerous.toText().contains("\u{202E}"))
}
