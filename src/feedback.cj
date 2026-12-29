package cjdiag

import std.collection.*

/** Version of the library creating a report, independent of the project's SDK. */
public func cjdiagVersion(): String { "0.14.0" }

private func countLiteral(text: String): Bool {
    if (text.isEmpty() || text.size > 8) { return false }
    for (c in text.toArray()) {
        if (c < 48 || c > 57) { return false }
    }
    true
}

// Only translate exact cjc shapes. Unexpected hints are left to the generic
// explanation and remain available, verbatim, in Issue.diagnostic.
func diagnosticReason(issue: Issue): String {
    let d = issue.diagnostic
    if (let Some(reason) <- integerRangeReason(d)) { return reason }
    if (d.severity == "error" && d.code == "sema_wrong_number_of_arguments") {
        let words = d.hint.split(" ")
        if (words.size == 5 && words[0] == "expected" && countLiteral(words[1]) &&
            (words[2] == "argument," || words[2] == "arguments,") && words[3] == "found" &&
            countLiteral(words[4])) {
            return "这里需要 " + words[1] + " 个参数，实际传入了 " + words[4] + " 个。"
        }
    }
    if (d.severity == "error" && d.code == "sema_mismatched_types") {
        let parts = d.hint.split("'")
        if (parts.size == 5 && parts[0] == "expected " && parts[2] == ", found " &&
            parts[4].isEmpty() && typeLabel(parts[1]) && typeLabel(parts[3])) {
            let want = readableType(parts[1])
            let got = readableType(parts[3])
            if (want != got) { return "这里需要 " + want + "，实际得到的是 " + got + "。" }
        }
    }
    if (!issue.advice.matched) {
        return if (d.message.isEmpty()) { issue.advice.reason } else { oneLine(d.message) }
    }
    issue.advice.reason.split("\n")[0]
}

private func typeLabel(text: String): Bool {
    !text.isEmpty() && text.size <= 96 && oneLine(text) == text
}

private func readableType(value: String): String {
    match (value) {
        case "Struct-String" | "String" => "String（字符串）"
        case "Int64" => "Int64（整数）"
        case "Bool" => "Bool（布尔值）"
        case _ => value
    }
}

func oneLine(value: String): String {
    let out = StringBuilder()
    for (r in value.runes()) {
        let c = UInt32(r)
        if (c < 32 || (c >= 127 && c <= 159) || c == 0x2028 || c == 0x2029 ||
            (c >= 0x202A && c <= 0x202E) || (c >= 0x2066 && c <= 0x2069)) {
            out.append(" ")
        } else { out.append(r.toString()) }
    }
    out.toString()
}

func analysisText(view: Analysis): String {
    let result = view.result
    if (result.status == "tool_error") {
        return "无法确认编译结果。请核对 cjc 原始 JSON 和进程退出码。\n" + oneLine(result.detail)
    }
    let lines = ArrayList<String>()
    if (result.status == "compile_passed") {
        lines.add("编译通过。运行结果仍需单独验证。")
    } else { lines.add("编译未通过。") }
    if (result.parseState == "partial") { lines.add("编译器输出不完整，只展示已取得的诊断。") }
    if (result.diagnostics.size > view.issues.size) {
        lines.add("有诊断未关联到当前文件。请核对传入的文件名与 Location.File。")
    }
    for (issue in view.issues) {
        let d = issue.diagnostic
        let position = if (issue.span.isSome()) { "第 ${d.line} 行  " } else { "位置待核对  " }
        let kind = if (d.severity == "warning") { "警告" } else if (d.severity == "note") { "提示" } else { "错误" }
        lines.add(position + kind + "  " + oneLine(issue.title))
        if (let Some(edit) <- issue.suggestion) {
            lines.add(oneLine(edit.reason))
            let location = if (edit.start.line == d.line) { "" } else { "第 ${edit.start.line} 行  " }
            if (edit.kind == "input_symbol" && edit.after == " ") {
                lines.add("建议修改  全角空格 → 普通空格")
            } else if (edit.before.isEmpty()) {
                lines.add(location + "建议补上  " + oneLine(edit.after).trimAscii())
            } else { lines.add(location + "建议修改  " + oneLine(edit.before) + " → " + oneLine(edit.after)) }
            lines.add("请确认意图后修改副本，再编译并检查输出。")
            continue
        }
        lines.add(issue.reason)
        let action = oneLine(issue.action)
        let needAction = issue.clues.isEmpty() || ["opening_delimiter", "previous_definition", "return_type", "similar_local"].contains(issue.clues[0].kind)
        if (needAction && action != issue.reason) { lines.add(action) }
        for (item in issue.clues) {
            lines.add("第 ${item.start.line} 行  " + oneLine(item.detail))
        }
    }
    for (call in view.signatures.evidence) {
        lines.add("第 ${call.line} 行  参考声明  " + oneLine(call.owner + "." + call.member))
        for (hit in call.hits) { lines.add("  " + oneLine(hit.declaration)) }
    }
    String.join(lines.toArray(), delimiter: "\n")
}

private func feedbackPosition(p: SourcePosition): String {
    "{\"line\":${p.line - 1},\"character\":${p.utf16Column}}"
}

private func feedbackSuggestion(edit: ?EditSuggestion): String {
    let e = edit ?? return "null"
    "{\"kind\":" + jsonString(e.kind) + ",\"title\":" + jsonString(e.title) + ",\"reason\":" +
        jsonString(e.reason) + ",\"before\":" + jsonString(e.before) + ",\"after\":" + jsonString(e.after) +
        ",\"range\":{\"start\":" + feedbackPosition(e.start) + ",\"end\":" + feedbackPosition(e.end) + "}}"
}

private func feedbackIssue(issue: Issue): String {
    let d = issue.diagnostic
    let clues = ArrayList<String>()
    for (c in issue.clues) {
        clues.add("{\"kind\":" + jsonString(c.kind) + ",\"name\":" + jsonString(c.name) +
            ",\"detail\":" + jsonString(c.detail) + ",\"line\":${c.start.line},\"column\":${c.start.column}" +
            ",\"range\":{\"start\":" + feedbackPosition(c.start) + ",\"end\":" + feedbackPosition(c.end) + "}}")
    }
    let choices = ArrayList<String>()
    for (choice in issue.choices) { choices.add(feedbackSuggestion(choice)) }
    let extra = if (choices.isEmpty()) { "" } else {
        ",\"choices\":[" + String.join(choices.toArray(), delimiter: ",") + "]"
    }
    let prompt = if (let Some(q) <- issue.argument) {
        ",\"argument\":{\"functionName\":" + jsonString(q.functionName) + ",\"parameter\":" +
        jsonString(q.parameter) + ",\"typeName\":" + jsonString(q.typeName) + ",\"ordinal\":${q.ordinal}" +
        ",\"declaration\":" + feedbackPosition(q.declaration) + ",\"insertion\":" + feedbackPosition(q.insertion) + "}"
    } else { "" }
    let span = if (let Some(s) <- issue.span) {
        "{\"start\":" + feedbackPosition(s.start) + ",\"end\":" + feedbackPosition(s.end) +
        ",\"fromHint\":${s.fromHint}}"
    } else { "null" }
    "{\"code\":" + jsonString(d.code) + ",\"severity\":" + jsonString(d.severity) +
    ",\"line\":${d.line},\"column\":${d.column},\"range\":" + span +
    ",\"matched\":${issue.advice.matched},\"identifier\":" + jsonString(issue.identifier) +
    ",\"title\":" + jsonString(issue.title) + ",\"reason\":" + jsonString(issue.reason) +
    ",\"action\":" + jsonString(issue.action) + ",\"clues\":[" +
    String.join(clues.toArray(), delimiter: ",") + "],\"suggestion\":" + feedbackSuggestion(issue.suggestion) + extra + prompt + "}"
}

private func feedbackCall(call: SignatureEvidence): String {
    let hits = ArrayList<String>()
    for (hit in call.hits) {
        hits.add("{\"id\":" + jsonString(hit.id) + ",\"declaration\":" + jsonString(hit.declaration) +
            ",\"score\":${hit.score}}")
    }
    "{\"line\":${call.line},\"column\":${call.column},\"owner\":" + jsonString(call.owner) +
    ",\"member\":" + jsonString(call.member) + ",\"kind\":" + jsonString(call.kind) +
    ",\"hits\":[" + String.join(hits.toArray(), delimiter: ",") + "]}"
}

// Raw source, path and original compiler streams are deliberately omitted.
// An identifier, a diagnostic or a caller's declaration can still be sensitive.
func analysisJson(view: Analysis): String {
    let issues = ArrayList<String>()
    let evidence = ArrayList<String>()
    for (issue in view.issues) { issues.add(feedbackIssue(issue)) }
    for (call in view.signatures.evidence) { evidence.add(feedbackCall(call)) }
    let result = view.result
    "{\"schemaVersion\":1,\"libraryVersion\":" + jsonString(cjdiagVersion()) +
    ",\"status\":" + jsonString(result.status) + ",\"parseState\":" + jsonString(result.parseState) +
    ",\"exitCode\":${result.exitCode},\"diagnosticCount\":${result.diagnostics.size},\"issues\":[" +
    String.join(issues.toArray(), delimiter: ",") + "],\"evidence\":[" +
    String.join(evidence.toArray(), delimiter: ",") + "],\"fallbackReason\":" +
    jsonString(view.signatures.fallbackReason) + "}"
}
