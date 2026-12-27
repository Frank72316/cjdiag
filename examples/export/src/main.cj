package report_export

import cjdiag.*
import std.fs.File
import std.convert.*

main(args: Array<String>): Int64 {
    if (!args.isEmpty() && args.size != 5) {
        println("usage: main <source> <stderr.json> <exit-code> <cjc-file-name> <workspace-relative-path>")
        return 2
    }
    try {
        let sample = args.isEmpty()
        let source = String.fromUtf8(File.readFrom(if (sample) { "../inspect/input.cj.txt" } else { args[0] }))
        let raw = String.fromUtf8(File.readFrom(if (sample) { "../inspect/slice.json" } else { args[1] }))
        let code = if (sample) { 1 } else { Int64.parse(args[2]) }
        let compilerFile = if (sample) { "input.cj" } else { args[3] }
        let path = if (sample) { "src/input.cj" } else { args[4] }
        println(sarifReport(source, compilerFile, path, parseDiagnostics(raw, code)))
        return 0
    } catch (e: Exception) {
        println("Export failed: " + e.message)
        return 2
    }
}
