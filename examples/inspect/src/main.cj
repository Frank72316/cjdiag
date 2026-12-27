package inspect

import cjdiag.*
import std.fs.File
import std.convert.*

main(args: Array<String>): Int64 {
    try { return inspectRecord(args) } catch (_: Exception) {
        println("读取失败。请检查 JSON 文件和源码路径，并确认退出码为整数。无参数时请在 examples/inspect 目录运行。")
        return 2
    }
}

private func inspectRecord(args: Array<String>): Int64 {
    if (args.size == 5 && (args[0] == "--json" || args[0] == "--explain")) {
        let raw = String.fromUtf8(File.readFrom(args[1]))
        let source = String.fromUtf8(File.readFrom(args[3]))
        let view = diagnose(source, args[4], raw, Int64.parse(args[2]))
        println(if (args[0] == "--json") { view.toJson() } else { view.toText() })
        return if (view.result.status == "tool_error" || view.issues.size < view.result.diagnostics.size) { 2 } else { 0 }
    }
    if (args.size != 0 && args.size != 2 && args.size != 3 && args.size != 4) {
        println("usage: inspect [stderr.json exitCode [source.cj [recordedFile]]]")
        println("       inspect --json|--explain stderr.json exitCode source.cj recordedFile")
        return 2
    }
    let sample = args.isEmpty()
    let path = if (sample) { "slice.json" } else { args[0] }
    let code = if (sample) { 1 } else { Int64.parse(args[1]) }
    let report = parseDiagnostics(String.fromUtf8(File.readFrom(path)), code)
    println(report.toJson())
    if (report.status == "tool_error") { return 2 }
    if (sample || args.size >= 3) {
        let recorded = if (sample) { "input.cj" } else { args[args.size - 1] }
        let source = String.fromUtf8(File.readFrom(if (sample) { "input.cj.txt" } else { args[2] }))
        let index = SourceIndex(source)
        for (d in report.diagnostics) {
            if (d.file != recorded) {
                println("跳过其他文件的源码定位。若使用副本，请补充原编译器记录的文件名。")
                continue
            }
            if (let Some(pos) <- index.locate(d.line, d.column)) {
                println("${d.file}:${d.line}:${d.column}  UTF-16 [${d.line - 1}, ${pos.utf16Column}]")
                println(pos.lineText)
            }
            println(explainDiagnostic(d))
        }
    }
    return 0
}
