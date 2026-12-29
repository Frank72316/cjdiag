package cjdiag

import std.collection.*

/** One issue from the selected file. Its source line is available only for valid coordinates. */
public class Issue {
    Issue(public let diagnostic: Diagnostic, public let advice: Guidance, public let span: ?SourceRange,
          public let identifier: String, public let clues: Array<SourceClue>, public let suggestion: ?EditSuggestion,
          private let offers!: Array<EditSuggestion> = [], public let argument!: ?ArgumentPrompt = None) {}

    /** Optional alternatives only. Never selected by automatic planning. */
    public prop choices: Array<EditSuggestion> { get() { offers.clone() } }

    /** A specific heading when the source supports a proposed edit. */
    public prop title: String {
        get() {
            if (let Some(edit) <- suggestion) { return edit.title }
            advice.title
        }
    }

    /** A one-line reason derived from trusted patterns in cjc fields. */
    public prop reason: String {
        get() {
            if (let Some(edit) <- suggestion) { return edit.reason }
            diagnosticReason(this)
        }
    }

    /** Next step for a human, separate from the original compiler hint. */
    public prop action: String {
        get() {
            if (let Some(edit) <- suggestion) {
                if (edit.kind == "input_symbol" && edit.after == " ") { return "把这里的全角空格改成普通空格，再编译。" }
                if (edit.before.isEmpty()) { return "核对位置后，在第 ${edit.start.line} 行补上 " + edit.after.trimAscii() + " 再编译。" }
                return "确认意图后，把 " + edit.before + " 改为 " + edit.after + "，再编译并检查输出。"
            }
            advice.action
        }
    }
}

/** A single-file view of one cjc invocation. The unfiltered status and diagnostics stay in result. */
public class Analysis {
    Analysis(public let result: CompileResult, public let issues: Array<Issue>,
        public let signatures: SignatureReport, public let editorJson: String) {}

    /** Render concise feedback for a terminal. Never includes the whole source. */
    public func toText(): String { analysisText(this) }

    /** A versioned bridge format. editorJson remains the LSP representation. */
    public func toJson(): String { analysisJson(this) }

    /** First error, or the first warning/note when there are no errors. */
    public prop primary: ?Issue {
        get() {
            for (issue in issues) {
                if (issue.diagnostic.severity == "error") { return issue }
            }
            for (issue in issues) {
                if (issue.diagnostic.severity == "warning") { return issue }
            }
            if (issues.isEmpty()) { return None }
            issues[0]
        }
    }
}

/** Keeps a locally supplied signature catalog, not compilation contents. */
public class OfflineAnalyzer {
    private let signatures: SignatureIndex

    public init() { signatures = SignatureIndex(starterCatalog()) }
    public init(catalog: Array<ApiEntry>) { signatures = SignatureIndex(catalog) }

    /** Use an explicit file name to avoid applying a dependency's location to the user's source. */
    public func analyze(source: String, file: String, raw: String, exitCode: Int64): Analysis {
        analyze(source, file, parseDiagnostics(raw, exitCode))
    }

    /** Reuse a parsed compilation when diagnosing several files from the same command. */
    public func analyze(source: String, file: String, result: CompileResult): Analysis {
        if (file.isEmpty()) { throw IllegalArgumentException("Expected a cjc file name") }
        if (result.status == "tool_error") {
            return Analysis(result, [], SignatureReport([], true, [], "tool_error"), "[]")
        }
        let positions = SourceIndex(source)
        let context = SourceClues(source, positions, file, result)
        let matched = ArrayList<Diagnostic>()
        let issues = ArrayList<Issue>()
        let spans = ArrayList<?SourceRange>()
        for (d in result.diagnostics) {
            if (d.file != file || !["error", "warning", "note"].contains(d.severity)) { continue }
            let span = diagnosticRange(positions, file, d)
            spans.add(span)
            if (span.isSome()) { matched.add(d) }
        }
        let report = signatures.forAnalysis(source, matched.toArray())
        let allowFix = result.parseState == "complete" && result.status == "compile_failed"
        let marks = InputMarks(source, positions, file, result)
        let planner = EditPlanner(source, positions, context, report, signatures)
        let punctuation: ?Issue = if (allowFix && !spans.isEmpty() && result.diagnostics[0].file == file) {
            punctuationIssue(source, result.diagnostics, spans[0], positions)
        } else { None }
        for (d in result.diagnostics) {
            if (d.file != file || !["error", "warning", "note"].contains(d.severity)) { continue }
            if (let Some(inputIssue) <- marks.issue(d)) {
                issues.add(inputIssue)
                continue
            }
            if (let Some(leading) <- punctuation) {
                if (issues.isEmpty()) {
                    issues.add(leading)
                } else {
                    let note = Guidance("先复查前面的标点", "这条消息可能由同一处漏写的标点引起。",
                        "先检查第一处建议，再编译一次，看看这条消息是否还在。", "", true)
                    issues.add(Issue(d, note, spans[issues.size], "", [], None))
                }
                continue
            }
            if (result.diagnostics.size <= 64) {
                if (let Some(related) <- relatedIssue(source, d, spans[issues.size], positions, context,
                    allowFix && result.diagnostics.size == 1)) {
                    issues.add(related)
                    continue
                }
            }
            let at = context.tokenAt(d)
            let name = context.identifier(at, d)
            let clues = context.find(at, d, name)
            let suggestion: ?EditSuggestion = if (allowFix) {
                planner.plan(at, d, name, clues)
            } else { None }
            let advice = if (suggestion.isNone()) { context.adviceAt(at, d, name, clues) } else { guidance(d) }
            let options: Array<EditSuggestion> = if (allowFix && result.diagnostics.size == 1 && suggestion.isNone()) {
                planner.choices(at, d, name, clues, spans[issues.size])
            } else { [] }
            let prompt: ?ArgumentPrompt = if (allowFix && result.diagnostics.size == 1 && suggestion.isNone() &&
                options.isEmpty() && context.enabled && d.code == "sema_wrong_number_of_arguments") {
                missingArgument(source, positions, context.tokens, at, d, spans[issues.size], clues)
            } else { None }
            issues.add(Issue(d, advice, spans[issues.size], name, clues, suggestion, offers: options, argument: prompt))
        }
        Analysis(result, issues.toArray(), report, editorDiagnostics(positions, file, result))
    }
}

/** Offline convenience entry point. It does not start cjc, run source code or open files. */
public func diagnose(source: String, file: String, raw: String, exitCode: Int64): Analysis {
    OfflineAnalyzer().analyze(source, file, raw, exitCode)
}
