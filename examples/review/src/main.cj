package review

import cjdiag.compiler.*

main() {
    let source = "main() {\n    let count： Int64 = three\n    count += 1\n    println(count)\n}\n"
    let report = reviewSource(source)
    println(report.toText(diff: true))
    println("${report.state} ${report.rounds.size}/${report.maxRounds}")
    if (let Some(copy) <- report.verifiedCopy(source)) {
        println(copy) // Display the proposal. Nothing is saved or run.
    }
    // If the user kept editing, discard the old result and check the new text.
    let stale = report.verifiedCopy(source + " ").isNone()
    println("stale=${stale}")
}
