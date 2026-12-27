package lookup

import cjdiag.*

main(): Int64 {
    let catalog = [
        ApiEntry("row-cut", "Row", "public func cut(span: Range<Int64>): Unit"),
        ApiEntry("log-index", "Log", "public func cut(at!: Int64): Unit"),
        ApiEntry("log-range", "Log", "public func cut(span: Range<Int64>): Unit")
    ]
    let index = SignatureIndex(catalog)
    let prefix = "func inspect(记录: Log) { 记录.cut("
    let source = prefix + "1..3) }"
    let d = Diagnostic("sema_mismatched_types", "error", "mismatched types",
        "", "main.cj", 1, prefix.size + 1)
    let baseline = ["row-cut", "log-index"]
    let ranked = index.rank(source, [d], baseline)
    if (ranked.isEmpty() || ranked[0] != "log-range") { return 1 }
    println(ranked[0])     // log-range
    println(index.rank(source, [d], baseline, useOwner: false)[0])  // row-cut

    let report = index.explainRank(source, [d], baseline)
    for (call in report.evidence) {
        println(call.owner + "." + call.member)  // Log.cut
        for (hit in call.hits) {
            println(hit.id + "  " + hit.declaration)
        }
    }
    return 0
}
