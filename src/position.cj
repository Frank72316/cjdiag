package cjdiag

import std.collection.ArrayList

/** A compiler location and its offsets into the exact source supplied to the index. */
public class SourcePosition {
    /** One-based compiler line. */
    public let line: Int64
    /** One-based UTF-8 byte column. */
    public let column: Int64
    /** Zero-based UTF-8 byte offset from the start of the source. */
    public let byteOffset: Int64
    /** Zero-based UTF-16 code unit column, suitable for a UTF-16 editor. */
    public let utf16Column: Int64
    /** Zero-based UTF-16 code unit offset from the start of the source. */
    public let utf16Offset: Int64
    /** Source line without its line terminator or file BOM. */
    public let lineText: String

    init(line: Int64, column: Int64, byteOffset: Int64, utf16Column: Int64, utf16Offset: Int64, lineText: String) {
        this.line = line
        this.column = column
        this.byteOffset = byteOffset
        this.utf16Column = utf16Column
        this.utf16Offset = utf16Offset
        this.lineText = lineText
    }
}

/** Convert a one-based cjc line and UTF-8 byte column. Reuse SourceIndex for multiple queries. */
public func locate(source: String, line: Int64, column: Int64): ?SourcePosition {
    SourceIndex(source).locate(line, column)
}

/** Convert a zero-based editor line and UTF-16 code unit column. */
public func fromUtf16(source: String, lineIndex: Int64, utf16Column: Int64): ?SourcePosition {
    SourceIndex(source).fromUtf16(lineIndex, utf16Column)
}

/** Immutable line index for a single source snapshot. Invalid or split positions return None. */
public class SourceIndex {
    private let source: String
    private let byteStarts = ArrayList<Int64>()
    private let utf16Starts = ArrayList<Int64>()

    public init(source: String) {
        this.source = source
        // cjc omits a leading BOM from its columns. Absolute offsets still include it.
        let bom = source.startsWith("\u{FEFF}")
        var cursor: Int64 = if (bom) {
            3
        } else {
            0
        }
        var units: Int64 = if (bom) {
            1
        } else {
            0
        }
        byteStarts.add(cursor)
        utf16Starts.add(units)
        while (cursor < source.size) {
            let lead = source[cursor]
            cursor += scalarBytes(lead)
            units += utf16Width(lead)
            if (lead == 10) {
                byteStarts.add(cursor)
                utf16Starts.add(units)
            }
        }
    }

    /** Includes the empty final line when the source ends with a line break. */
    public prop lineCount: Int64 {
        get() {
            byteStarts.size
        }
    }

    /** One-based line and UTF-8 byte column, as in cjc JSON. */
    public func locate(line: Int64, column: Int64): ?SourcePosition {
        if (line < 1 || column < 1) {
            return None
        }
        resolve(line - 1, column - 1, false)
    }

    /** Both arguments are zero-based. A location inside a surrogate pair is invalid. */
    public func fromUtf16(lineIndex: Int64, utf16Column: Int64): ?SourcePosition {
        resolve(lineIndex, utf16Column, true)
    }

    /** Zero-based byte offset. The position between CR and LF is invalid. */
    public func atByteOffset(offset: Int64): ?SourcePosition {
        atOffset(byteStarts, offset, false)
    }

    /** Zero-based absolute UTF-16 code unit offset. */
    public func atUtf16Offset(offset: Int64): ?SourcePosition {
        atOffset(utf16Starts, offset, true)
    }

    private func atOffset(starts: ArrayList<Int64>, offset: Int64, utf16: Bool): ?SourcePosition {
        if (offset < starts[0]) {
            return None
        }
        var low: Int64 = 0
        var high = starts.size
        while (low + 1 < high) {
            let mid = low + (high - low) / 2
            if (starts[mid] <= offset) {
                low = mid
            } else {
                high = mid
            }
        }
        resolve(low, offset - starts[low], utf16)
    }

    private func lineEnd(i: Int64): Int64 {
        if (i + 1 == byteStarts.size) {
            return source.size
        }
        let lf = byteStarts[i + 1] - 1
        if (lf > byteStarts[i] && source[lf - 1] == 13) {
            lf - 1
        } else {
            lf
        }
    }

    private func resolve(i: Int64, target: Int64, utf16: Bool): ?SourcePosition {
        if (i < 0 || i >= byteStarts.size || target < 0) {
            return None
        }
        let start = byteStarts[i]
        let end = lineEnd(i)
        // Code units never exceed UTF-8 bytes. Check bounds before adding any offsets.
        if (target > end - start) {
            return None
        }
        var cursor = start
        var units: Int64 = 0
        while (cursor <= end) {
            let current = if (utf16) {
                units
            } else {
                cursor - start
            }
            if (current == target) {
                return Some(SourcePosition(i + 1, cursor - start + 1, cursor, units, utf16Starts[i] + units,
                    source[start..end]))
            }
            if (current > target || cursor == end) {
                return None
            }
            let lead = source[cursor]
            cursor += scalarBytes(lead)
            units += utf16Width(lead)
        }
        None
    }

    private static func utf16Width(lead: UInt8): Int64 {
        if (lead >= 0xF0) {
            2
        } else {
            1
        }
    }

    // String is UTF-8. Only read a leading byte, then advance by one Unicode scalar.
    private static func scalarBytes(lead: UInt8): Int64 {
        if (lead < 0x80) {
            1
        } else if (lead < 0xE0) {
            2
        } else if (lead < 0xF0) {
            3
        } else {
            4
        }
    }
}
