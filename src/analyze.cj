package cjdiag

import std.collection.*

/** One issue from the selected file. Its source line is available only for valid coordinates. */
public class Issue {
    Issue(public let diagnostic: Diagnostic, public let advice: Guidance, public let span: ?SourceRange) {}
}

/** A single-file view of one cjc invocation. The unfiltered status and diagnostics stay in result. */
public class Analysis {
    Analysis(public let result: CompileResult, public let issues: Array<Issue>,
        public let signatures: SignatureReport, public let editorJson: String) {}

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
        let matched = ArrayList<Diagnostic>()
        let issues = ArrayList<Issue>()
        for (d in result.diagnostics) {
            if (d.file != file || !["error", "warning", "note"].contains(d.severity)) { continue }
            let span = diagnosticRange(positions, file, d)
            issues.add(Issue(d, guidance(d), span))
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
