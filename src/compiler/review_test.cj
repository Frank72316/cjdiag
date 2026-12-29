package cjdiag.compiler

import cjdiag.*
import std.unittest.*
import std.unittest.testmacro.*

@Test
func boundedReviewKeepsDistinctSnapshotsAndNeverPublishesPartialCopies(): Unit {
    let source = "main() { let count： Int64 = three; println(count) }"
    let first = reviewSource(source, maxRounds: 1)
    @Expect(first.state, "round_limit")
    @Expect(first.applied, 1)
    @Expect(first.verifiedCopy(source).isNone())
    @Expect(first.last.result.status, "compile_failed")

    let result = reviewSource(source)
    @Expect(result.state, "verified")
    @Expect(result.original.result.status, "compile_failed")
    @Expect(result.last.result.status, "compile_passed")
    @Expect(result.rounds.size, 2)
    @Expect(result.rounds[0].preview().size, 1)
    @Expect(result.applied, 2)
    @Expect(result.rounds[1].plan.applyTo(source).isNone())
    @Expect(result.verifiedCopy(source).getOrThrow(), "main() { let count: Int64 = 3; println(count) }")
    @Expect(result.verifiedCopy(" " + source).isNone())
    @Expect(!result.toText().contains("main() {"))
    @Expect(result.toText(diff: true).contains("main() {"))
    @Expect(!result.toJson().contains("main() {"))
    @Expect(result.toJson().contains("\"executed\":false"))
}

@Test
func reviewHonoursBoundsAndIdentity(): Unit {
    let _ = @ExpectThrows[IllegalArgumentException](reviewSource("main() {}", maxRounds: 0))
    let _ = @ExpectThrows[IllegalArgumentException](reviewSource("main() {}", maxRounds: 4))
    let _ = @ExpectThrows[IllegalArgumentException](reviewSource(""))
    let source = "main() { println(3) }"
    let clean = reviewSource(source)
    @Expect(clean.state, "already_passed")
    @Expect(clean.rounds.isEmpty())
    @Expect(clean.verifiedCopy(source).isNone())
}

@Test
func toolFailureCannotBecomeAReviewSuccess(): Unit {
    let source = "main() { let n: Int64 = three; println(n) }"
    let analyzer = OfflineAnalyzer()
    let diagnostic = Diagnostic("sema_undeclared_identifier", "error",
        "undeclared identifier 'three'", "", "input.cj", 1, 25)
    let result = traceRepairs(source, 3, { text: String, n: Int64 =>
        let raw = if (n == 0) {
            CompileResult(1, "compile_failed", "complete", "", [diagnostic])
        } else { CompileResult(2, "tool_error", "invalid", "input rejected", []) }
        analyzer.analyze(text, "input.cj", raw)
    })
    @Expect(result.state, "tool_error")
    @Expect(result.rounds.size, 1)
    @Expect(result.verifiedCopy(source).isNone())
}

@Test
func explicitChoicesAreBoundToThePausedSnapshotAndRoundBudget(): Unit {
    let source = "main() { println（three） }"
    let check = reviewSource(source)
    @Expect(check.state, "needs_input")
    @Expect(check.choices.size, 2)
    @Expect(check.verifiedCopy(source).isNone())
    @Expect(check.choose(source, "if_zero").isNone())
    @Expect(check.choose(" " + source, "print_text").isNone())
    let verified = check.choose(source, "print_text").getOrThrow()
    @Expect(verified.state, "verified")
    @Expect(verified.applied, 3)
    @Expect(verified.rounds.size, 2)
    @Expect(verified.rounds[1].selected, "print_text")
    @Expect(verified.verifiedCopy(source).getOrThrow(), "main() { println(\"three\") }")
    @Expect(verified.verifiedCopy(source + " ").isNone())
    @Expect(verified.choices.isEmpty())
    @Expect(verified.choose(source, "print_number").isNone())
    @Expect(verified.toJson().contains("\"selected\":\"print_text\""))
    @Expect(!verified.toJson().contains("main()"))
    let short = reviewSource(source, maxRounds: 1)
    @Expect(short.choices.isEmpty())
    @Expect(short.choose(source, "print_number").isNone())
}

@Test
func explicitArgumentAfterPunctuationHasOneCompileAndHonorsRoundBudget(): Unit {
    let source = "func add(a: Int64, b: Int64): Int64 {a+b}\nmain(){println(add（2）)}"
    let paused = reviewSource(source)
    @Expect(paused.state, "needs_input")
    @Expect(paused.argument.isSome())
    @Expect(paused.choices.isEmpty())
    @Expect(paused.verifiedCopy(source).isNone())
    @Expect(paused.choose(source, "supply_argument").isNone())
    @Expect(paused.supply(source, "3 + 5").isNone())
    @Expect(paused.supply(source + " ", "5").isNone())
    let result = paused.supply(source, "5").getOrThrow()
    @Expect(result.state, "verified")
    @Expect(result.rounds.size, 2)
    @Expect(result.rounds[1].selected, "supply_argument")
    @Expect(result.verifiedCopy(source).getOrThrow(), source.replace("add（2）", "add(2, 5)"))
    @Expect(result.verifiedCopy(source + " ").isNone())
    @Expect(result.supply(source, "6").isNone())
    @Expect(!result.toJson().contains("println"))
    let capped = reviewSource(source, maxRounds: 1)
    @Expect(capped.argument.isNone())
    @Expect(capped.supply(source, "5").isNone())
}
