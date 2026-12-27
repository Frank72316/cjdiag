package cjdiag.compiler

import std.unittest.*
import std.unittest.testmacro.*

@Test
func badInputStopsBeforeTheCompiler(): Unit {
    for (bad in ["", "  \t\n", "\u{0000}", String.fromUtf8(Array<UInt8>(65537, repeat: 120))]) {
        let _ = @ExpectThrows[IllegalArgumentException](checkSource(bad))
    }
    let _ = @ExpectThrows[IllegalArgumentException](checkSource("main() {}", firstOnly: true))
}

@Test
func trustedSourceCheckKeepsTheOriginalAndRechecksOnlyByRequest(): Unit {
    let broken = "main() { let n: Int64 = three; let ok: Bool = False; println(n); println(ok) }"
    let original = checkSource(broken)
    @Expect(original.original.result.status, "compile_failed")
    @Expect(original.planState, "not_requested")
    @Expect(original.applied, 0)
    @Expect(original.verified.isNone() && original.proposedSource.isNone())
    let first = checkSource(broken, verify: true, firstOnly: true)
    @Expect(first.verified.getOrThrow().result.status, "compile_failed")
    @Expect(first.applied, 1)
    @Expect(first.proposedSource.getOrThrow().contains("False"))
    let all = checkSource(broken, verify: true)
    @Expect(all.original.result.status, "compile_failed")
    @Expect(all.applied, 2)
    @Expect(all.proposedSource.getOrThrow(),
        "main() { let n: Int64 = 3; let ok: Bool = false; println(n); println(ok) }")
    @Expect(all.verified.getOrThrow().result.status, "compile_passed")
}

@Test
func noSecondBuildWithoutACandidate(): Unit {
    let clean = checkSource("main() { println(1) }", verify: true)
    @Expect(clean.original.result.status, "compile_passed")
    @Expect(clean.verified.isNone() && clean.proposedSource.isNone())
    let missing = checkSource("main() { println(unknown) }", verify: true)
    @Expect(missing.original.result.status, "compile_failed")
    @Expect(missing.verified.isNone() && missing.proposedSource.isNone())
}
