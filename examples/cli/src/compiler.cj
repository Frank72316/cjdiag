package cjdiag_tool

import std.fs.*
import std.io.*

func boundedUtf8(input: InputStream, limit: Int64): String {
    let buffer = Array<UInt8>(limit + 1, repeat: 0)
    var at: Int64 = 0
    while (at < buffer.size) {
        let count = input.read(buffer[at..buffer.size])
        if (count == 0) { break }
        at += count
    }
    if (at > limit) { throw Exception("Size limit") }
    return String.fromUtf8(buffer[0..at])
}

func limitedText(path: Path, limit: Int64): String {
    try (file = File(path, OpenMode.Read)) {
        if (file.length > limit) { throw Exception("Size limit") }
        return boundedUtf8(file, limit)
    }
    throw Exception("Read failed")
}
