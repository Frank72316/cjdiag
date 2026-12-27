package cjdiag

import std.unittest.*
import std.unittest.testmacro.*

@Test
func bmTokenBoundaries(): Unit {
    let terms = tokenizeSearchText("Int64 范围_2值。中 文 😀 API.API")
    @Expect(String.join(terms, delimiter: "|"), "int64|范|围|范围|_2|值|中|文|api|api")
    @Expect(String.join(tokenizeSearchText("𠀀字"), delimiter: "|"), "𠀀|字|𠀀字")
    @Expect(tokenizeSearchText("!!!").size, 0)
}

@Test
func bmReferenceScores(): Unit {
    let apple = SearchDocument("a", "apple apple banana", title: "fixture", section: "test")
    let index = Bm25Index([apple, SearchDocument("b", "banana pear pear", title: "fixture", section: "test")])
    // N=2, df=1, tf=2, equal lengths: ln(2) * 4.4 / 3.2.
    let rare = index.search("apple")[0].score
    @Expect(rare > 0.9530773732699 && rare < 0.9530773732700)
    let common = index.search("banana")[0].score
    @Expect(common > 0.1823215567939 && common < 0.1823215567940)
    let pear = SearchDocument("b", "banana pear pear peach plum", title: "fixture", section: "test")
    let normalized = Bm25Index([apple, pear]).search("apple")[0].score
    @Expect(normalized > 0.9999500309717 && normalized < 0.9999500309718)
}

@Test
func bmTopKAndTieBreak(): Unit {
    let index = Bm25Index([
        SearchDocument("z", "same"), SearchDocument("a", "same"),
        SearchDocument("c", "same"), SearchDocument("b", "same")
    ])
    @Expect(index.search("same", 1)[0].document.id, "a")
    @Expect(index.search("same").size, 3)
    @Expect(index.search("same")[2].document.id, "c")
    @Expect(index.search("same", 10)[3].document.id, "z")
    @Expect(index.search("absent").size, 0)
    @Expect(index.search("").size, 0)
    @Expect(index.search("!! 😀").size, 0)
}

@Test
func bmKeywordsAndFields(): Unit {
    let entry = SearchDocument("ref", "方法", title: "容器", section: "增删",
        url: "https://example.invalid", keywords: ["append", "ArrayList.add"])
    let index = Bm25Index([entry])
    @Expect(index.search("APPEND")[0].document.id, "ref")
    @Expect(index.search("容器")[0].document.title, "容器")
    @Expect(index.search("增删")[0].document.section, "增删")
    @Expect(index.search("ref example").size, 0)
    let hit = index.search("ADD ArrayList.add 未知")[0]
    @Expect(hit.score, index.search("add arraylist")[0].score)
    @Expect(String.join(hit.matchedTerms, delimiter: "|"), "add|arraylist")
}

@Test
func bmChineseMatchesStayInsideEachField(): Unit {
    let index = Bm25Index([
        SearchDocument("separate", "型", title: "类"),
        SearchDocument("together", "", keywords: ["类型"])
    ])
    let hits = index.search("类型")
    @Expect(hits[0].document.id, "together")
    @Expect(String.join(hits[0].matchedTerms, delimiter: "|"), "类|型|类型")
    @Expect(String.join(hits[1].matchedTerms, delimiter: "|"), "类|型")
}

@Test
func bmIndependentCopies(): Unit {
    let aliases = ["push"]
    let doc = SearchDocument("one", "append", keywords: aliases)
    aliases[0] = "pop"
    let docs = [doc]
    let index = Bm25Index(docs)
    docs[0] = SearchDocument("two", "pop")
    let first = index.search("push")
    first[0].matchedTerms[0] = "pop"
    let copy = first[0].document.keywords
    copy[0] = "pop"
    let second = index.search("push")[0]
    @Expect(second.matchedTerms[0], "push")
    @Expect(second.document.keywords[0], "push")
    @Expect(second.document.id, "one")
    @Expect(index.search("pop").size, 0)
    @Expect(Bm25Index(docs).search("push").size, 0)
}

@Test
func bmGlossaryOptIn(): Unit {
    let index = Bm25Index([SearchDocument("types", "类型 初始化 转换"), SearchDocument("args", "函数 参数")])
    @Expect(index.search("mismatched types").size, 0)
    @Expect(index.search(expandDiagnosticQuery("mismatched types"))[0].document.id, "types")
    @Expect(expandDiagnosticQuery("not found"), "not found\n标识符 作用域 声明")
    @Expect(expandDiagnosticQuery("参数"), "参数")
    @Expect(expandDiagnosticQuery("call arguments Int64 String"), "call arguments Int64 String\n函数 参数 调用\n整数 类型\n字符串")
}

@Test
func bmInvalidInputs(): Unit {
    let doc = SearchDocument("one", "append")
    let _ = @ExpectThrows[IllegalArgumentException](Bm25Index([]))
    let _ = @ExpectThrows[IllegalArgumentException](Bm25Index([doc, doc]))
    let _ = @ExpectThrows[IllegalArgumentException](Bm25Index([SearchDocument(" \t", "append")]))
    let _ = @ExpectThrows[IllegalArgumentException](Bm25Index([SearchDocument("id", "!! 😀")]))
    let index = Bm25Index([doc])
    let _ = @ExpectThrows[IllegalArgumentException](index.search("append", 0))
    let _ = @ExpectThrows[IllegalArgumentException](index.search("append", -1))
}
