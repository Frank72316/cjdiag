package cjdiag_tool

import cjdiag.*
import cjdiag.compiler.*
import std.env.*
import std.fs.*

private func usage(): Unit {
    println("cjdiag ${cjdiagVersion()}  ·  仓颉单文件离线诊断")
    println("  cjdiag main.cj              编译副本，给出解释和建议")
    println("  cjdiag --verify main.cj     另编译一份采用首条建议的副本")
    println("  cjdiag --verify-all main.cj 核对最多 8 处互不冲突的建议，合成一份副本编译")
    println("  cjdiag --review main.cj     逐轮复查后续错误，最多 3 轮、合计 8 处，不运行程序")
    println("  cjdiag --review --choose=选项名 main.cj   明确选择一次，原文件不变")
    println("  cjdiag --diff --verify-all main.cj  额外显示改动行，可能含有私密内容")
    println("  cjdiag --json main.cj       输出结构化诊断，可与 --verify 合用")
    println("  cjdiag --stdin              从标准输入读取 UTF-8 源码")
    println("  cjdiag --demo               检查内置示例。试试 --review --diff --demo 查看两轮改动")
    println("只处理自己信任的 UTF-8 单文件，最大 64 KiB。需要已配置的 SDK 1.0.5。")
    println("不改写源文件，不运行编译产物。退出码 0 原件编译通过 / 1 原件编译失败 / 2 工具错误。")
}

private func failure(machine: Bool, message: String): Int64 {
    // All messages are fixed. Do not echo arguments, command lines or paths.
    if (machine) {
        println("{\"schemaVersion\":1,\"error\":\"" + message + "\"}")
    } else { println(message) }
    2
}

private func preview(result: CompilerReport, source: String): Array<LineChange> {
    if (result.planState == "ready") { return planRepairs(result.original, source).preview(source) }
    if (result.planState == "first") {
        if (let Some(issue) <- result.original.primary) {
            if (let Some(edit) <- issue.suggestion) { return edit.preview(source) }
        }
    }
    []
}

private func show(result: CompilerReport, machine: Bool, verify: Bool, source: String, diff: Bool): Int64 {
    let original = result.original
    if (machine) {
        let second = if (let Some(r) <- result.verified) { r.toJson() } else { "null" }
        println("{\"schemaVersion\":1,\"original\":" + original.toJson() +
            ",\"verificationRequested\":${verify},\"verification\":" + second + ",\"executed\":false," +
            "\"appliedCount\":${result.applied},\"planState\":\"${result.planState}\"}")
    } else {
        println("cjdiag ${cjdiagVersion()}  ·  原始程序")
        println(original.toText())
        if (let Some(r) <- result.verified) {
            println("")
            if (diff) { for (change in preview(result, source)) { println(change.toText()) } }
            if (result.planState == "ready") { println("复查同一份副本，共试改 ${result.applied} 处。") }
            if (r.result.status == "compile_passed") {
                println("建议副本已重新编译通过。原文件未修改，程序未运行。")
                if (!r.issues.isEmpty()) { println(r.toText()) }
            } else if (r.result.status == "tool_error") {
                println("复查时编译器没有返回可信结果。请检查本机 SDK。")
            } else {
                println("建议副本仍未编译通过。以下是复查结果，未继续改写。")
                println(r.toText())
            }
        } else if (verify && original.result.status == "compile_failed") {
            match (result.planState) {
                case "overlap" => println("多条建议涉及同一位置。请逐处确认，本次未合并或再次编译。")
                case "limit_exceeded" | "too_large" => println("建议超过合并限制，请先逐处处理。")
                case "incomplete" => println("原始报错不完整，未再次编译。")
                case _ => println("未取得可直接复查的改法，未再次编译。请核对上面的源码线索。")
            }
        }
    }
    if (let Some(r) <- result.verified) {
        if (r.result.status == "tool_error") { return 2 }
    }
    match (original.result.status) {
        case "compile_passed" => 0
        case "compile_failed" => 1
        case _ => 2
    }
}

main(args: Array<String>): Int64 {
    if (args.isEmpty() || args.contains("--help") || args.contains("-h")) { usage(); return 0 }
    if (args.size == 1 && args[0] == "--version") { println(cjdiagVersion()); return 0 }
    let machine = args.contains("--json")
    let review = args.contains("--review")
    let batch = args.contains("--verify-all")
    if (review && (batch || args.contains("--verify"))) {
        return failure(machine, "--review 不能与单轮验证选项合用。")
    }
    let verify = batch || args.contains("--verify")
    if (batch && args.contains("--verify")) { return failure(machine, "请选择 --verify 或 --verify-all。") }
    let diff = args.contains("--diff")
    if (diff && (machine || (!review && !verify))) { return failure(machine, "--diff 需要 --verify、--verify-all 或 --review，不能同时输出 JSON。") }
    let demo = args.contains("--demo")
    let pipe = args.contains("--stdin")
    if (demo && pipe) { return failure(machine, "请选择一项输入，文件、--stdin 或 --demo。") }
    var file = ""
    var choice = ""
    for (arg in args) {
        if (arg.startsWith("--choose=")) {
            if (!review || !choice.isEmpty() || arg.size <= 9 || arg.size > 48) {
                return failure(machine, "仅在 --review 下使用一次 --choose=选项名。")
            }
            choice = arg[9..arg.size]
            continue
        }
        if (["--json", "--review", "--verify", "--verify-all", "--diff", "--demo", "--stdin"].contains(arg)) { continue }
        if (demo || pipe || arg.startsWith("-") || !arg.endsWith(".cj") || !file.isEmpty()) {
            return failure(machine, "请传入一个 .cj 文件。使用 --help 查看用法。")
        }
        file = arg
    }
    if (file.isEmpty() && !demo && !pipe) { return failure(machine, "请指定 .cj 文件，或用 --demo 检查内置示例。") }
    var source = "main() {\n    let count: Int64 = three\n    println(count)\n}\n"
    if (demo && review) {
        source = "main() {\n    let count： Int64 = three\n    count += 1\n    println（“中文，标点！”）\n    println(count)\n}\n"
    }
    if (!demo) {
        try { source = if (pipe) { boundedUtf8(getStdIn(), 65536) } else { limitedText(Path(file), 65536) } }
        catch (_: Exception) { return failure(machine, "无法读取源码。请检查路径、UTF-8 编码和 64 KiB 大小限制。") }
    }
    if (source.trimAscii().isEmpty() || source.contains("\u{0000}")) {
        return failure(machine, "源码为空或含有空字符。请提供 UTF-8 编码的仓颉源码。")
    }
    try {
        if (review) {
            var result = reviewSource(source)
            if (!choice.isEmpty()) {
                if (let Some(next) <- result.choose(source, choice)) {
                    result = next
                } else {
                    return failure(machine, "当前代码没有这项选择。去掉 --choose 后重新检查。")
                }
            }
            if (machine) { println(result.toJson()) } else {
                println("cjdiag ${cjdiagVersion()}  ·  逐轮复查")
                println(result.toText(diff: diff))
                if (!result.choices.isEmpty()) {
                    println("在 --review 后加 --choose=选项名 可试编译一种改法。")
                }
            }
            if (result.state == "tool_error") { return 2 }
            return if (result.state == "already_passed") { 0 } else { 1 }
        }
        return show(checkSource(source, verify: verify, firstOnly: verify && !batch), machine, verify, source, diff)
    }
    catch (_: Exception) {
        return failure(machine, "无法完成本机编译。请核对 CANGJIE_HOME、仓颉 SDK 1.0.5 和可写的临时目录。")
    }
}
