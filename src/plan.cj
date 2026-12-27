package cjdiag

import std.collection.*

/**
 * One optional transaction over the exact input to an Analysis. Entries use
 * the original document's coordinates. A successful apply never mutates it.
 */
public class RepairPlan {
    RepairPlan(public let state: String, public let covered: Int64, public let errors: Int64,
        private let changes: Array<EditSuggestion>, private let snapshot: String) {}

    /** A detached view. Reordering or replacing its elements cannot alter this plan. */
    public prop edits: Array<EditSuggestion> {
        get() { changes.clone() }
    }

    /** A detached preview, grouped by original line. Includes potentially private source. */
    public func preview(source: String): Array<LineChange> {
        if (state != "ready" || source != snapshot) { return [] }
        reviewLines(source, changes)
    }

    /** Nothing is returned if any byte changed or this plan was rejected. */
    public func applyTo(source: String): ?String {
        if (state != "ready" || source != snapshot || changes.isEmpty()) { return None }
        let result = StringBuilder()
        var first: Int64 = 0
        for (edit in changes) {
            result.append(source[first..edit.start.byteOffset])
            result.append(edit.after)
            first = edit.end.byteOffset
        }
        result.append(source[first..source.size])
        result.toString()
    }
}

private func sameChange(a: EditSuggestion, b: EditSuggestion): Bool {
    a.start.byteOffset == b.start.byteOffset && a.end.byteOffset == b.end.byteOffset &&
        a.before == b.before && a.after == b.after
}

private func collides(a: EditSuggestion, b: EditSuggestion): Bool {
    // A zero-length insertion at either end of a replacement is ambiguous.
    if (a.before.isEmpty() || b.before.isEmpty()) {
        return a.start.byteOffset <= b.end.byteOffset && b.start.byteOffset <= a.end.byteOffset
    }
    a.start.byteOffset < b.end.byteOffset && b.start.byteOffset < a.end.byteOffset
}

/**
 * Collect at most eight independent edits; never silently prefer an edit in
 * a conflict. A plan can leave errors without proposals. Its covered count
 * describes input diagnostics, not successful compilations.
 */
public func planRepairs(view: Analysis, source: String): RepairPlan {
    var errors: Int64 = 0
    var covered: Int64 = 0
    for (issue in view.issues) {
        if (issue.diagnostic.severity == "error") { errors++ }
    }
    let total = errors
    let reject = { reason: String => RepairPlan(reason, 0, total, [], "") }
    if (view.result.status == "tool_error" || view.result.parseState == "partial") { return reject("incomplete") }
    if (view.result.status != "compile_failed" || errors == 0) { return reject("none") }
    if (source.size > 65536) { return reject("too_large") }
    let edits = ArrayList<EditSuggestion>()
    var size = source.size
    for (issue in view.issues) {
        if (let Some(edit) <- issue.suggestion) {
            if (!edit.matches(source)) { return reject("stale") }
            covered++
            var duplicate = false
            var at: Int64 = 0
            for (prior in edits) {
                if (sameChange(prior, edit)) { duplicate = true; break }
                if (collides(prior, edit)) { return reject("overlap") }
                if (prior.start.byteOffset < edit.start.byteOffset) { at++ }
            }
            if (duplicate) { continue }
            if (edits.size >= 8) { return reject("limit_exceeded") }
            edits.add(edit, at: at)
            size += edit.after.size - edit.before.size
        }
    }
    if (edits.isEmpty()) { return reject("none") }
    if (size > 65536) { return reject("too_large") }
    RepairPlan("ready", covered, errors, edits.toArray(), source)
}
