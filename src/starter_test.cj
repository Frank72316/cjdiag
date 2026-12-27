package cjdiag

import std.collection.HashSet
import std.unittest.*
import std.unittest.testmacro.*

private func starterError(line: Int64, column: Int64): Diagnostic {
    Diagnostic("sema_wrong_number_of_arguments", "error", "", "", "slice_bad.cj", line, column)
}

@Test
func testStarterCatalogIdsAndIsolation(): Unit {
    let docs = starterCatalog()
    let ids = HashSet<String>()
    let types = HashSet<String>()
    for (doc in docs) {
        @Expect(doc.id.startsWith(doc.owner + "."), true)
        @Expect(doc.declaration.isEmpty(), false)
        let unique = ids.add(doc.id)
        @Expect(unique, true)
        types.add(doc.owner)
    }
    @Expect(ids.size, 43)
    @Expect(types.size, 5)
    let first = docs[0].id
    docs[0] = ApiEntry("local", "Local", "func inspect(): Unit")
    @Expect(starterCatalog()[0].id, first)
}

@Test
func testStarterSliceReceivers(): Unit {
    // CJC 1.0.5 reports two argument-count errors at the opening parentheses.
    let source = "import std.collection.ArrayList\n\nmain() {\n" +
        "    let 数组 = [8, 5, 3, 2]\n    let 列表 = ArrayList<Int64>(数组)\n" +
        "    println(数组.slice(1..3))\n    println(列表.slice(1, 2))\n}\n"
    let index = SignatureIndex(starterCatalog())
    let array = starterError(6, 25)
    let list = starterError(7, 25)
    @Expect(index.rank(source, [array], ["ArrayList.slice"])[0], "Array.slice")
    @Expect(index.rank(source, [list], ["Array.slice"])[0], "ArrayList.slice")
    let report = index.explainRank(source, [array, list], [])
    @Expect(report.ids, ["Array.slice", "ArrayList.slice"])
    @Expect(report.evidence[0].hits[0].declaration, "func slice(start: Int64, len: Int64): Array<T>")
    @Expect(report.evidence[1].hits[0].declaration, "func slice(range: Range<Int64>): ArrayList<T>")
}

@Test
func testStarterNamedAndTypedOverloads(): Unit {
    let index = SignatureIndex(starterCatalog())
    let queries = [
        ("xs: ArrayList<Int64>", "xs.add(1, at: 0)", "ArrayList.add.at"),
        ("xs: ArrayList<Int64>", "xs.add(all: [1], at: 0)", "ArrayList.add.allAt"),
        ("s: String", "s.indexOf(\"key\", 2)", "String.indexOf.textFrom"),
        ("s: String, b: Byte", "s.indexOf(b)", "String.indexOf.byte"),
        ("m: HashMap<Int64, String>", "m.contains(all: [1])", "HashMap.contains.all"),
        ("h: HashSet<Int64>", "h.contains(3)", "HashSet.contains")
    ]
    for ((params, call, id) in queries) {
        let prefix = "func check(" + params + ") { "
        let source = prefix + call + " }"
        let d = starterError(1, prefix.size + 1)
        @Expect(index.rank(source, [d], [])[0], id)
    }
}
