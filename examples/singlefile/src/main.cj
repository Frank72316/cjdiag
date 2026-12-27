package singlefile

import cjdiag.compiler.*

main() {
    let code = "main() { let count: Int64 = three; println(count) }"
    let report = checkSource(code, verify: true)
    println(report.original.toText())
    if (let Some(next) <- report.verified) {
        println("建议副本  " + report.proposedSource.getOrThrow())
        println("复编结果  " + next.result.status)
    }
}
