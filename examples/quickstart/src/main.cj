package quickstart

import cjdiag.*
import std.fs.File

main(): Int64 {
    try { return showRecord() } catch (_: Exception) {
        println("无法读取入门样例。请在含 input.cj.txt 和 slice.json 的 examples/quickstart 目录运行。")
        return 2
    }
}

private func showRecord(): Int64 {
    // Use the saved cjc output and matching input. No compiler or network is started here.
    let source = String.fromUtf8(File.readFrom("input.cj.txt"))
    let stderr = String.fromUtf8(File.readFrom("slice.json"))
    let report = diagnose(source, "input.cj", stderr, 1)
    if (let Some(issue) <- report.primary) {
        println(issue.advice.title)
        if (let Some(span) <- issue.span) {
            println(span.start.lineText)
            println("出错片段  " + source[span.start.byteOffset..span.end.byteOffset])
        }
        println(issue.reason)
        println(issue.advice.action)
    }
    for (call in report.signatures.evidence) {
        println("相关声明  " + call.owner + "." + call.member)
        for (hit in call.hits) { println(hit.declaration) }
    }
    println(report.editorJson)
    if (report.result.status != "compile_failed" || report.issues.size != 1 ||
        report.signatures.ids.isEmpty() || report.signatures.ids[0] != "Array.slice") { return 1 }
    return 0
}
