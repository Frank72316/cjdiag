package batch

import cjdiag.*
import cjdiag.compiler.*
import std.collection.*
import std.fs.*

// One isolated call to the public API per trusted independent program.
// No directory traversal, project builds, repair attempts or program runs.
private class Item {
    Item(public let status: String, public let message: String, public let line: Int64) {}
}

func readProgram(path: Path): String {
    let info = FileInfo(path)
    if (!info.isRegular() || info.isSymbolicLink()) { throw Exception("Expected a regular file") }
    try (input = File(path, OpenMode.Read)) {
        let bytes = Array<UInt8>(65537, repeat: 0)
        var at: Int64 = 0
        while (at < bytes.size) {
            let n = input.read(bytes[at..bytes.size])
            if (n == 0) { break }
            at += n
        }
        if (at > 65536) { throw Exception("File too large") }
        let source = String.fromUtf8(bytes[0..at])
        if (source.trimAscii().isEmpty() || source.contains("\u{0000}")) { throw Exception("Invalid source") }
        return source
    }
    throw Exception("Read failed")
}

private func checkOne(source: String): Item {
    try {
        let view = checkSource(source).original
        if (view.result.status == "compile_passed") {
            return Item("compile_passed", "编译通过，尚未运行。", 0)
        }
        if (view.result.status == "compile_failed") {
            if (let Some(first) <- view.primary) {
                if (first.diagnostic.severity == "error") {
                    let line = if (first.span.isSome()) { first.diagnostic.line } else { 0 }
                    return Item("compile_failed", failureNote(first, view.result.parseState == "complete"), line)
                }
            }
            return Item("compile_failed", "编译失败，请单独查看编译器原文。", 0)
        }
    } catch (_: Exception) {}
    Item("tool_error", "检查未完成，请核对 SDK 1.0.5 和临时目录。", 0)
}

private func checkPath(name: String): Item {
    let bad = Item("input_error", "未检查。请选择有效的 UTF-8 .cj 文件，最大 64 KiB。", 0)
    if (!name.endsWith(".cj") || name.size > 4096) { return bad }
    try {
        return checkOne(readProgram(Path(name)))
    } catch (_: Exception) { return bad }
}

func label(name: String): String {
    if (!name.endsWith(".cj")) { return "输入文件" }
    try {
        let leaf = Path(name).fileName
        if (leaf.size > 128 || !displayable(leaf)) { return "输入文件" }
        return leaf
    } catch (_: Exception) { return "输入文件" }
}

private func usage(): Unit {
    println("cjdiag ${cjdiagVersion()}  ·  批量检查独立练习")
    println("  cjdiag-batch --demo")
    println("  cjdiag-batch a.cj b.cj")
    println("  cjdiag-batch --json a.cj b.cj")
    println("  cjdiag-batch --together entry.cj math.cj")
    println("每份都有自己的 main 时逐份编译，1 到 8 份。共用一个 main 时用 --together，2 到 8 份。")
    println("普通模式给出首条错误和下一步。--json 只给出匿名统计与行号。")
    println("只处理可信的本地代码，不运行、不改写。退出码 0 编译通过，1 有编译错误，2 未完成。")
}

main(args: Array<String>): Int64 {
    if (args.isEmpty() || (args.size == 1 && ["-h", "--help"].contains(args[0]))) { usage(); return 0 }
    let json = args[0] == "--json"
    let offset: Int64 = if (json) { 1 } else { 0 }
    if (args.size > offset && args[offset] == "--together") {
        let after = offset + 1
        let second = !json && args.size > after && args[after] == "--json"
        let start = if (second) { after + 1 } else { after }
        return runTogether(args[start..args.size], json || second)
    }
    let demo = args.size == offset + 1 && args[offset] == "--demo"
    let samples = [
        "main() {\n    println(5)\n}",
        "main() {\n    let count: Int64 = three\n    println(count)\n}",
        "func add(a: Int64, b: Int64): Int64 { a + b }\nmain() {\n    println(add(2))\n}"
    ]
    let names = ["ok.cj", "count.cj", "add.cj"]
    let total = if (demo) { samples.size } else { args.size - offset }
    if (total < 1 || total > 8) {
        if (json) { println("{\"schemaVersion\":1,\"executed\":false,\"error\":\"file_count\"}") }
        else { usage() }
        return 2
    }
    var passed: Int64 = 0
    var failed: Int64 = 0
    let rows = ArrayList<String>()
    for (i in 0..total) {
        let name = if (demo) { names[i] } else { args[offset + i] }
        let item = if (demo) { checkOne(samples[i]) } else { checkPath(name) }
        if (item.status == "compile_passed") { passed++ }
        if (item.status == "compile_failed") { failed++ }
        if (json) {
            // Keep names, source, directories and free-form messages out of the summary.
            rows.add("{\"index\":${i + 1},\"status\":\"${item.status}\",\"firstErrorLine\":${item.line}}")
        } else {
            println("[${i + 1}/${total}] " + label(name) + "  ·  " + item.message)
        }
    }
    let uncheckedCount = total - passed - failed
    if (json) {
        println("{\"schemaVersion\":1,\"libraryVersion\":\"${cjdiagVersion()}\",\"executed\":false," +
            "\"total\":${total},\"passed\":${passed},\"failed\":${failed},\"unchecked\":${uncheckedCount}," +
            "\"items\":[" + String.join(rows.toArray(), delimiter: ",") + "]}")
    } else {
        println("编译通过 ${passed} 份，报错 ${failed} 份，未完成 ${uncheckedCount} 份。程序未运行，原件未修改。")
        if (failed > 0) { println("以上改法有待复编。需要逐份预览时，可使用 cjdiag --review --ask --diff。") }
    }
    if (uncheckedCount > 0) { return 2 }
    if (failed > 0) { return 1 }
    0
}
