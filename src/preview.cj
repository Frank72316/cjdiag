package cjdiag

import std.collection.ArrayList

/** A preview for one affected line of the original document, without its EOL.
 * An import may introduce a newline inside after. Source text is confidential.
 */
public class LineChange {
    LineChange(public let line: Int64, public let before: String, public let after: String) {}

    /** Opt-in terminal output. Replaces terminal controls; do not apply this as a patch. */
    public func toText(): String {
        let lines = ArrayList<String>()
        lines.add("第 ${line} 行")
        lines.add("- " + oneLine(before))
        for (part in after.replace("\r\n", "\n").split("\n")) { lines.add("+ " + oneLine(part)) }
        String.join(lines.toArray(), delimiter: "\n")
    }
}

// Changes here come from a single validated suggestion or an ordered,
// conflict-free repair plan. Coordinates always refer to the original file.
func reviewLines(source: String, edits: Array<EditSuggestion>): Array<LineChange> {
    let rows = ArrayList<LineChange>()
    var i: Int64 = 0
    while (i < edits.size) {
        let first = edits[i].start
        let start = first.byteOffset - first.column + 1
        let end = start + first.lineText.size
        if (start < 0 || end > source.size || source[start..end] != first.lineText) { return [] }
        let revised = StringBuilder()
        var cursor = start
        while (i < edits.size && edits[i].start.line == first.line) {
            let edit = edits[i]
            if (!edit.matches(source) || edit.end.line != first.line ||
                edit.start.byteOffset < cursor || edit.end.byteOffset > end) { return [] }
            revised.append(source[cursor..edit.start.byteOffset])
            revised.append(edit.after)
            cursor = edit.end.byteOffset
            i++
        }
        revised.append(source[cursor..end])
        rows.add(LineChange(first.line, first.lineText, revised.toString()))
    }
    rows.toArray()
}
