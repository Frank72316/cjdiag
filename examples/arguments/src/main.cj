package arguments

import cjdiag.compiler.*

main() {
    let source = "func add(a: Int64, b: Int64): Int64 { a + b }\nmain() { println(add(2)) }"
    let report = reviewSource(source)
    if (let Some(prompt) <- report.argument) {
        println(prompt.question)
        // This example explicitly asks for 2 + 3. In your app, ask the user.
        if (let Some(checked) <- report.supply(source, "3")) {
            if (let Some(copy) <- checked.verifiedCopy(source)) {
                println(copy)
            }
        }
    }
    let invalid = report.supply(source, "3 + 4").isNone()
    let stale = report.supply(source + " ", "3").isNone()
    println("invalid=${invalid} stale=${stale}")
}
