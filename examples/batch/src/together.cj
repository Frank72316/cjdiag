package batch

import cjdiag.*
import cjdiag.compiler.*
import std.collection.*
import std.fs.*

private func problem(json: Bool, kind: String, message: String): Int64 {
    if (json) {
        println("{\"schemaVersion\":1,\"mode\":\"together\",\"executed\":false,\"error\":\"${kind}\"}")
    } else { println(message) }
    2
}

private func refLabel(role: String): String {
    match (role) {
        case "candidate" => "候选声明"
        case "conflict" => "冲突的声明"
        case "package" => "另一份包声明"
        case _ => "相关位置"
    }
}

private func showTogether(report: TogetherReport, paths: Array<String>): Unit {
    println("一起编译  ·  ${report.parts} 个文件，1 个程序")
    for (i in 0..paths.size) { println("[${i + 1}] " + label(paths[i])) }
    if (report.result.status == "compile_passed") {
        println("整组编译通过，尚未运行。")
    } else {
        println("整组编译未通过。请改好后一起复编。")
    }
    if (report.result.parseState == "partial") { println("编译器只返回部分诊断，请检查原始记录。") }
    if (report.truncated) { println("这里只列前 64 条诊断，请先处理当前错误再编译。") }
    for (issue in report.issues) {
        let position = if (let Some(p) <- issue.location) {
            "[${p.part}] 第 ${p.position.line} 行"
        } else { "位置未核实" }
        let kind = match (issue.diagnostic.severity) {
            case "error" => "错误"
            case "warning" => "警告"
            case _ => "提示"
        }
        println(position + "  " + kind + "  " + issue.title)
        if (displayable(issue.reason) && issue.reason.size <= 480) { println("    " + issue.reason) }
        for (r in issue.references) {
            println("    " + refLabel(r.role) + "  [${r.part}] 第 ${r.position.line} 行")
            let line = r.position.lineText.trimAscii()
            if (!line.isEmpty() && line.size <= 240 && displayable(line)) { println("    " + line) }
        }
        if (issue.action != issue.reason && displayable(issue.action) && issue.action.size <= 480) {
            println("    " + issue.action)
        }
    }
}

func runTogether(paths: Array<String>, json: Bool): Int64 {
    let demo = paths.size == 1 && paths[0] == "--demo"
    if (!demo && (paths.size < 2 || paths.size > 8)) {
        return problem(json, "file_count", "请选择同一个程序的 2 到 8 个 .cj 文件。独立练习请去掉 --together。")
    }
    let sources = ArrayList<String>()
    if (demo) {
        sources.add("main() {\n    println(add(2))\n}\n")
        sources.add("func add(a: Int64, b: Int64): Int64 {\n    a + b\n}\n")
    } else {
        let seen = ArrayList<Path>()
        for (i in 0..paths.size) {
            try {
                let name = paths[i]
                if (!name.endsWith(".cj") || name.size > 4096) { throw Exception("Invalid name") }
                let file = Path(name)
                let key = canonicalize(file)
                if (seen.contains(key)) {
                    return problem(json, "duplicate", "第 ${i + 1} 份文件重复选择了。去掉重复项再一起编译。")
                }
                seen.add(key)
                sources.add(readProgram(file))
            } catch (_: Exception) {
                return problem(json, "input_error", "第 ${i + 1} 份文件无法读取。请选择非空的 UTF-8 .cj 文件，每份最多 64 KiB。整组尚未编译。")
            }
        }
    }
    try {
        let report = checkTogether(sources.toArray())
        if (report.result.status != "tool_error") {
            if (json) {
                let body = report.toJson()
                println("{\"executed\":false," + body[1..body.size])
            } else {
                showTogether(report, if (demo) { ["entry.cj", "math.cj"] } else { paths })
            }
            return if (report.result.status == "compile_passed") { 0 } else { 1 }
        }
    } catch (_: Exception) {}
    problem(json, "tool_error", "没有得到可靠的编译结果，请检查 SDK 1.0.5 和临时目录。")
}
