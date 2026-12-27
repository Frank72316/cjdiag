package cjdiag

import std.collection.*

/** One issue from the selected file. Its source line is available only for valid coordinates. */
public class Issue {
    Issue(public let diagnostic: Diagnostic, public let advice: Guidance, public let span: ?SourceRange,
          public let identifier: String) {}

    /** A one-line reason derived from trusted patterns in cjc fields. */
    public prop reason: String { get() { diagnosticReason(this) } }
}

// Some cjc undeclared-name hints span one byte, even on a multi-byte name.
// Keep the compiler range intact and expose a name only if the source agrees.
private func confirmedNames(source: String, file: String, result: CompileResult): HashMap<Int64, String> {
    let names = HashMap<Int64, String>()
    for (d in result.diagnostics) {
        if (d.file != file || d.code != "sema_undeclared_identifier" || d.severity != "error") { continue }
        let tokens = SigTokens(source)
        if (tokens.scan()) {
            for (token in tokens.items) {
                if (token.identifier) { names[token.start] = token.value }
            }
        }
        break
    }
    names
}

private func confirmedName(index: SourceIndex, names: HashMap<Int64, String>, d: Diagnostic): String {
    if (d.code == "sema_undeclared_identifier" && d.severity == "error") {
        if (let Some(pos) <- index.locate(d.line, d.column)) {
            if (let Some(name) <- names.get(pos.byteOffset)) {
                if (d.message == "undeclared identifier '" + name + "'") { return name }
            }
        }
    }
    ""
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
        let names = confirmedNames(source, file, result)
        let matched = ArrayList<Diagnostic>()
        let issues = ArrayList<Issue>()
        for (d in result.diagnostics) {
            if (d.file != file || !["error", "warning", "note"].contains(d.severity)) { continue }
            let span = diagnosticRange(positions, file, d)
            issues.add(Issue(d, guidance(d), span, confirmedName(positions, names, d)))
            if (span.isSome()) { matched.add(d) }
        }
        // Never suggest unrelated lexical matches as if they were confirmed API signatures.
        let report = signatures.explainRank(source, matched.toArray(), [])
        Analysis(result, issues.toArray(), report, editorDiagnostics(positions, file, result))
    }
}

/** Offline convenience entry point. It does not start cjc, run source code or open files. */
public func diagnose(source: String, file: String, raw: String, exitCode: Int64): Analysis {
    OfflineAnalyzer().analyze(source, file, raw, exitCode)
}
