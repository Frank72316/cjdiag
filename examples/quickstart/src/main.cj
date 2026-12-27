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
        println(issue.title)
        if (let Some(span) <- issue.span) {
            println(span.start.lineText)
            println("出错片段  " + source[span.start.byteOffset..span.end.byteOffset])
        }
        println(issue.reason)
        println(issue.action)
        if (let Some(change) <- issue.suggestion) {
            if (change.applyTo(source + " ").isSome()) { return 1 }
            let preview = change.applyTo(source) ?? return 1
            if (!preview.contains("scores.slice(1, 2)")) { return 1 }
            println("预览已核对。原始程序没有被改写。")
        } else { return 1 }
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
