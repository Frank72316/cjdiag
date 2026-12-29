package batch

import cjdiag.*
import std.collection.*

// Human output is local. Keep file names, titles and all source-derived
// values out of the machine-readable summary. A terminal line must not
// contain a control sequence, direction override or a misleading truncation.
func displayable(value: String): Bool {
    if (value.size > 720) { return false }
    for (r in value.runes()) {
        let c = UInt32(r)
        if (c < 32 || (c >= 127 && c <= 159) || c == 0x061C || c == 0xFEFF ||
            (c >= 0x200B && c <= 0x200F) || (c >= 0x2028 && c <= 0x202E) ||
            (c >= 0x2060 && c <= 0x206F)) { return false }
    }
    true
}

private func showOptions(options: Array<EditSuggestion>): String {
    let lines = ArrayList<String>()
    for (entry in options) { lines.add(entry.title + " 用 " + entry.after) }
    String.join(lines.toArray(), delimiter: "，")
}

private func explain(issue: Issue): String {
    if (let Some(q) <- issue.argument) {
        return "对照第 ${q.declaration.line} 行声明。" + q.question
    }
    let options = issue.choices
    if (!options.isEmpty()) {
        let kind = options[0].kind
        if (kind.startsWith("index_")) {
            return "下标从 0 开始。先确定要取第几项，可用下标为 0 到 ${options.size - 1}。"
        }
        if (kind.startsWith("if_")) {
            return "按题意选择条件。" + showOptions(options) + "。"
        }
        if (kind.startsWith("print_")) {
            return showOptions(options) + "。若要读取变量，请先核对声明。"
        }
    }
    if (let Some(edit) <- issue.suggestion) {
        let location = if (edit.start.line == issue.diagnostic.line) { "" } else { "第 ${edit.start.line} 行，" }
        if (edit.kind == "input_symbol" && edit.after == " ") { return location + "把全角空格改为普通空格。" }
        if (edit.before.isEmpty()) { return location + "核对位置后补上 " + edit.after.trimAscii() + "。" }
        return location + "核对改法  " + edit.before + " → " + edit.after + "　修改后再编译。"
    }
    let related = if (!issue.clues.isEmpty() && issue.clues[0].start.line != issue.diagnostic.line) {
        "对照第 ${issue.clues[0].start.line} 行。"
    } else { "" }
    // For unmatched codes advice.action can be raw compiler text.
    related + (if (issue.advice.matched) { issue.action } else { "请单独查看编译器原文。" })
}

func failureNote(issue: Issue, complete: Bool): String {
    let title = if (displayable(issue.title)) { issue.title } else { "编译报错" }
    let line = issue.diagnostic.line
    let at = if (issue.span.isSome()) { "第 ${line} 行  " } else { "位置待核对  " }
    let head = at + title + "\n    "
    if (!complete || issue.span.isNone()) { return head + "诊断或位置不完整，请单独检查原文。" }
    let next = explain(issue)
    head + (if (displayable(next) && !next.trimAscii().isEmpty()) { next } else { "请单独检查这一行的源码与诊断。" })
}
