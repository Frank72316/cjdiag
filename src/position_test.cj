package cjdiag

import std.unittest.*
import std.unittest.testmacro.*

@Test
func testCjcChineseDiagnostic(): Unit {
    // cjc 1.0.5 --diagnostic-format=json reports missingValue at (2, 40).
    let line = "    let 文本 = \"😀中文\"; let x = missingValue"
    let source = "main() {\r\n" + line + "\r\n}"
    let pos = locate(source, 2, 40).getOrThrow()
    @Expect(pos.line, 2)
    @Expect(pos.column, 40)
    @Expect(pos.lineText, line)
    @Expect(pos.byteOffset, 49)
    @Expect(pos.utf16Column, 29)
    @Expect(pos.utf16Offset, 39)
    @Expect(source[pos.byteOffset..pos.byteOffset + 12], "missingValue")
    let back = fromUtf16(source, 1, 29).getOrThrow()
    @Expect(back.line, 2)
    @Expect(back.column, 40)
}

@Test
func testScalarBoundariesRoundTrip(): Unit {
    let index = SourceIndex("\tAé中😀e\u{301}\r\n")
    let bytes: Array<Int64> = [0, 1, 2, 4, 7, 11, 12, 14]
    let units: Array<Int64> = [0, 1, 2, 3, 4, 6, 7, 8]
    for (i in 0..bytes.size) {
        @Expect(index.locate(1, bytes[i] + 1).getOrThrow().utf16Column, units[i])
        @Expect(index.fromUtf16(0, units[i]).getOrThrow().column, bytes[i] + 1)
        @Expect(index.atByteOffset(bytes[i]).getOrThrow().utf16Offset, units[i])
        @Expect(index.atUtf16Offset(units[i]).getOrThrow().byteOffset, bytes[i])
    }
    for (split in [3, 5, 6, 8, 9, 10, 13]) {
        @Expect(index.atByteOffset(split).isNone())
        @Expect(index.locate(1, split + 1).isNone())
    }
    @Expect(index.fromUtf16(0, 5).isNone())
    @Expect(index.atUtf16Offset(5).isNone())
    @Expect(index.fromUtf16(0, 9).isNone())
}

@Test
func testMixedLineBreaksAndEndOfFile(): Unit {
    let index = SourceIndex("中\r\n\n😀\n")
    @Expect(index.lineCount, 4)
    @Expect(index.atByteOffset(3).getOrThrow().lineText, "中")
    @Expect(index.atByteOffset(4).isNone())
    @Expect(index.atUtf16Offset(2).isNone())
    @Expect(index.atByteOffset(5).getOrThrow().line, 2)
    @Expect(index.atUtf16Offset(3).getOrThrow().lineText, "")
    @Expect(index.locate(2, 2).isNone())
    @Expect(index.fromUtf16(2, 2).getOrThrow().byteOffset, 10)
    @Expect(index.atByteOffset(10).getOrThrow().utf16Offset, 6)
    @Expect(index.atUtf16Offset(7).getOrThrow().byteOffset, 11)
    @Expect(index.locate(4, 1).getOrThrow().lineText, "")
    @Expect(index.atByteOffset(12).isNone())
    @Expect(index.atUtf16Offset(8).isNone())
    @Expect(SourceIndex("a\rb").lineCount, 1)
}

@Test
func testEmptyAndOutOfBoundsPositions(): Unit {
    let index = SourceIndex("")
    @Expect(index.lineCount, 1)
    @Expect(index.locate(1, 1).getOrThrow().lineText, "")
    @Expect(index.fromUtf16(0, 0).getOrThrow().column, 1)
    @Expect(index.atByteOffset(0).getOrThrow().utf16Offset, 0)
    @Expect(index.locate(0, 1).isNone())
    @Expect(index.locate(1, 0).isNone())
    @Expect(index.locate(1, 2).isNone())
    @Expect(index.locate(2, 1).isNone())
    @Expect(index.fromUtf16(-1, 0).isNone())
    @Expect(index.fromUtf16(0, -1).isNone())
    @Expect(index.atByteOffset(-1).isNone())
    @Expect(index.atUtf16Offset(-1).isNone())
    @Expect(index.locate(Int64.Min, Int64.Min).isNone())
    @Expect(index.locate(Int64.Max, Int64.Max).isNone())
    @Expect(index.fromUtf16(0, Int64.Max).isNone())
    @Expect(index.atUtf16Offset(Int64.Max).isNone())
}

@Test
func testSourceWithBom(): Unit {
    let index = SourceIndex("\u{FEFF}x\n中")
    let start = index.locate(1, 1).getOrThrow()
    @Expect(start.lineText, "x")
    @Expect(start.byteOffset, 3)
    @Expect(start.utf16Offset, 1)
    @Expect(index.atByteOffset(0).isNone())
    @Expect(index.atUtf16Offset(0).isNone())
    @Expect(index.atByteOffset(5).getOrThrow().line, 2)
    @Expect(index.atUtf16Offset(4).getOrThrow().column, 4)
}
