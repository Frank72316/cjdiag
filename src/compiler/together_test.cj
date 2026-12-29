package cjdiag.compiler

import std.unittest.*
import std.unittest.testmacro.*

@Test
func togetherValidatesBeforeCallingTheTool(): Unit {
    let _ = @ExpectThrows[IllegalArgumentException](checkTogether([]))
    let _ = @ExpectThrows[IllegalArgumentException](checkTogether(["main() {}"]))
    let _ = @ExpectThrows[IllegalArgumentException](checkTogether(Array<String>(9, repeat: "main() {}")))
    for (bad in [" ", "text\u{0000}", String.fromUtf8(Array<UInt8>(65537, repeat: 120))]) {
        let _ = @ExpectThrows[IllegalArgumentException](checkTogether(["main() {}", bad]))
    }
}

@Test
func compileOnePackageAndPreserveTheCrossFileNote(): Unit {
    let math = "func add(a: Int64, b: Int64): Int64 { a + b }"
    let entry = "main() {\n    println(add(2))\n}"
    let first = checkTogether([entry, math])
    @Expect(first.result.status, "compile_failed")
    @Expect(first.issues[0].location.getOrThrow().part, 1)
    @Expect(first.issues[0].location.getOrThrow().position.line, 2)
    @Expect(first.issues[0].references[0].part, 2)
    @Expect(first.issues[0].references[0].role, "candidate")
    let next = checkTogether(["main() { println(add(2, 3)) }", math])
    @Expect(next.result.status, "compile_passed")
    @Expect(next.issues.isEmpty())
}
