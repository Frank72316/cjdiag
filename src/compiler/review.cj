package cjdiag.compiler

import cjdiag.*
import std.collection.*

/** All plan positions refer to this round's input, never a later revision. */
public class ReviewRound {
    ReviewRound(public let plan: RepairPlan, public let result: Analysis, private let input: String,
                public let selected!: String = "") {}

    /** Includes the original and new lines. Display locally only. */
    public func preview(): Array<LineChange> { plan.preview(input) }
}

/**
 * A bounded compile-only trace. No partial proposal can be mistaken for
 * a verified copy. Check the exact input again before retrieving the copy.
 */
public class RepairReview {
    RepairReview(public let original: Analysis, public let last: Analysis, public let state: String,
        public let applied: Int64, public let maxRounds: Int64, private let history: Array<ReviewRound>,
        private let snapshot: String, private let candidate: String) {}

    public prop rounds: Array<ReviewRound> { get() { history.clone() } }

    /** Offers on the last snapshot. None are included in ordinary repair plans. */
    public prop choices: Array<EditSuggestion> {
        get() {
            if (state != "needs_input" || history.size >= maxRounds || applied >= 8 || last.issues.size != 1 ||
                (!history.isEmpty() && !history[history.size - 1].selected.isEmpty())) { return [] }
            last.issues[0].choices
        }
    }

    /** A single final parameter the user can supply after checking the order. */
    public prop argument: ?ArgumentPrompt {
        get() {
            if (state != "needs_input" || history.size >= maxRounds || applied >= 8 || last.issues.size != 1 ||
                (!history.isEmpty() && !history[history.size - 1].selected.isEmpty())) { return None }
            last.issues[0].argument
        }
    }

    /** A value must be explicitly supplied. Stale input does not start cjc. */
    public func supply(source: String, value: String): ?RepairReview {
        if (source != snapshot) { return None }
        let prompt = argument ?? return None
        let plan = planArgument(prompt, candidate, value) ?? return None
        compileSelection(plan, "supply_argument")
    }

    /**
     * Compile one explicitly chosen alternative on the paused copy. Never
     * execute it or write the source. Stale input and unknown keys return
     * None without starting a compiler. Limits include this final step.
     */
    public func choose(source: String, kind: String): ?RepairReview {
        if (source != snapshot || choices.isEmpty()) { return None }
        let plan = planChoice(last, candidate, kind) ?? return None
        compileSelection(plan, kind)
    }

    private func compileSelection(plan: RepairPlan, kind: String): ?RepairReview {
        let next = plan.applyTo(candidate) ?? return None
        if (next == snapshot || next == candidate) { return None }
        let checked = checkSource(next).original
        let steps = ArrayList<ReviewRound>()
        for (step in history) { steps.add(step) }
        steps.add(ReviewRound(plan, checked, candidate, selected: kind))
        let status = if (checked.result.status == "tool_error") { "tool_error" }
            else if (checked.result.parseState == "partial") { "incomplete" }
            else if (checked.result.status == "compile_passed") { "verified" }
            else { "needs_input" }
        RepairReview(original, checked, status, applied + 1, maxRounds, steps.toArray(), snapshot, next)
    }

    public func verifiedCopy(source: String): ?String {
        if (state != "verified" || snapshot != source || history.isEmpty()) { return None }
        Some(candidate)
    }

    /** No entire input, final text, compiler streams, or filesystem paths. */
    public func toJson(): String {
        let rows = ArrayList<String>()
        for (step in history) {
            let selected = if (step.selected.isEmpty()) { "" } else { "\"selected\":\"${step.selected}\"," }
            rows.add("{" + selected + "\"appliedCount\":${step.plan.edits.size},\"verification\":" + step.result.toJson() + "}")
        }
        "{\"schemaVersion\":1,\"mode\":\"review\",\"executed\":false,\"maxRounds\":${maxRounds}," +
            "\"appliedCount\":${applied},\"state\":\"${state}\",\"original\":" + original.toJson() +
            ",\"rounds\":[" + String.join(rows.toArray(), delimiter: ",") + "]}"
    }

    /** Compact timeline. Entire affected lines only appear with diff: true. */
    public func toText(diff!: Bool = false): String {
        if (state == "already_passed") { return original.toText() }
        let rows = ArrayList<String>()
        if (!history.isEmpty()) {
            rows.add("原程序编译未通过。在临时副本中复查，共 ${history.size} 轮，试改 ${applied} 处。")
        }
        for (i in 0..history.size) {
            let step = history[i]
            let next = match (step.result.result.status) {
                case "compile_passed" => "复编通过"
                case "compile_failed" => "仍有报错"
                case _ => "没有可靠的编译结果"
            }
            rows.add("\n第 ${i + 1} 轮  ·  " + next)
            if (step.selected == "supply_argument") { rows.add("已按你填写的参数复编。") }
            else if (!step.selected.isEmpty()) { rows.add("已按你的选择复编  " + step.selected) }
            for (edit in step.plan.edits) {
                let action = if (edit.kind == "input_symbol" && edit.after == " ") {
                    "全角空格 → 普通空格"
                } else if (edit.before.isEmpty()) {
                    "补上 " + brief(edit.after).trimAscii()
                } else { brief(edit.before) + " → " + brief(edit.after) }
                rows.add("第 ${edit.start.line} 行  " + action + "  ·  " + brief(edit.title))
            }
            if (diff) { for (change in step.preview()) { rows.add(change.toText()) } }
        }
        if (state == "verified") {
            rows.add("\n建议副本已重新编译通过。请核对以上改动，再自行检查运行结果。")
            if (!last.issues.isEmpty()) { rows.add(last.toText()) }
        } else {
            if (!history.isEmpty()) { rows.add("\n最后一份副本的诊断") }
            rows.add(last.toText())
            rows.add(match (state) {
                case "round_limit" => "已达到本次复查轮数上限。请先逐项核对以上修改。"
                case "limit_exceeded" => "建议合计超过 8 处。请分步核对后重新编译。"
                case "overlap" => "多个改法会动到同一位置。请先选择要保留的改法。"
                case "cycle" => "这个版本已检查过，已停止重复修改。"
                case "too_large" => "建议副本超过 64 KiB，未继续编译。"
                case "needs_input" => "需要你判断原意，暂时没有可继续试改的建议。"
                case _ => "无法确认后续改法，本次复查已停止。"
            })
        }
        let offers = choices
        if (!offers.isEmpty()) {
            rows.add("\n请按原意选择。也可以保留原文，自己修改。")
            for (i in 0..offers.size) {
                let offer = offers[i]
                rows.add("  [${i + 1}]  " + offer.kind + "  " + brief(offer.title) + "  ·  " + brief(offer.before) +
                    " → " + brief(offer.after) + "  " + brief(offer.reason))
            }
        }
        if (let Some(q) <- argument) { rows.add("\n" + q.question) }
        rows.add("原文件未改写，程序未运行。")
        String.join(rows.toArray(), delimiter: "\n")
    }
}

// Plan output is for display, not for applying changes back to disk.
private func brief(text: String): String {
    let out = StringBuilder()
    for (r in text.runes()) {
        let n = UInt32(r)
        if (n < 32 || (n >= 127 && n <= 159) || (n >= 0x2028 && n <= 0x202E) ||
            (n >= 0x2066 && n <= 0x2069)) { out.append(" ") } else { out.append(r.toString()) }
    }
    out.toString()
}

func traceRepairs(source: String, limit: Int64, compile: (String, Int64) -> Analysis): RepairReview {
    let original = compile(source, 0)
    var current = original
    var text = source
    var count: Int64 = 0
    let steps = ArrayList<ReviewRound>()
    let seen = HashSet<String>()
    seen.add(source)
    while (steps.size <= limit) {
        let (checked, total, candidate) = (current, count, text)
        let finish = { state: String =>
            RepairReview(original, checked, state, total, limit, steps.toArray(), source, candidate)
        }
        let status = current.result.status
        if (status == "tool_error") { return finish("tool_error") }
        if (current.result.parseState == "partial") { return finish("incomplete") }
        if (status == "compile_passed") { return finish(if (steps.isEmpty()) { "already_passed" } else { "verified" }) }
        let plan = planRepairs(current, text)
        if (plan.state == "none") { return finish("needs_input") }
        if (plan.state != "ready") { return finish(plan.state) }
        if (steps.size >= limit) { return finish("round_limit") }
        if (count + plan.edits.size > 8) { return finish("limit_exceeded") }
        let next = plan.applyTo(text) ?? return finish("stale")
        if (!seen.add(next)) { return finish("cycle") }
        let after = compile(next, steps.size + 1)
        steps.add(ReviewRound(plan, after, text))
        count += plan.edits.size
        current = after
        text = next
    }
    throw Exception("Unexpected end of review")
}
