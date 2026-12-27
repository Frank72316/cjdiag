package cjdiag

import std.collection.*
import std.math.log
import std.sort.*

// One search unit. The ID and URL are metadata, never query terms.
public class SearchDocument {
    public let id: String
    public let text: String
    public let title: String
    public let section: String
    public let url: String
    private let bmKeywords: Array<String>

    public prop keywords: Array<String> {
        get() { bmKeywords.clone() }
    }

    public init(id: String, text: String, title!: String = "", section!: String = "",
        url!: String = "", keywords!: Array<String> = []) {
        this.id = id
        this.text = text
        this.title = title
        this.section = section
        this.url = url
        bmKeywords = keywords.clone()
    }
}

// matchedTerms follows first occurrence in the query. A hit belongs to one
// result only, so callers may freely edit this array without changing the index.
public class SearchHit {
    SearchHit(public let document: SearchDocument, public let score: Float64,
        public let matchedTerms: Array<String>) {}
}

private func bmCjk(code: UInt32): Bool {
    (code >= 0x3400 && code <= 0x4DBF) || (code >= 0x4E00 && code <= 0x9FFF) ||
    (code >= 0xF900 && code <= 0xFAFF) || (code >= 0x20000 && code <= 0x3134F)
}

// ASCII identifiers are lowercased; contiguous Han characters yield both unigrams
// and adjacent bigrams. Punctuation/whitespace break bigrams. No synonym expansion.
public func tokenizeSearchText(input: String): Array<String> {
    let tokens = ArrayList<String>()
    let ascii = ArrayList<UInt8>()
    var previousHan = ""
    for (r in input.runes()) {
        let code = UInt32(r)
        let identifier = (code >= 65 && code <= 90) || (code >= 97 && code <= 122) ||
            (code >= 48 && code <= 57) || code == 95
        if (identifier) {
            previousHan = ""
            ascii.add(UInt8(if (code >= 65 && code <= 90) { code + 32 } else { code }))
        } else {
            if (!ascii.isEmpty()) {
                tokens.add(String.fromUtf8(ascii.toArray()))
                ascii.clear()
            }
            if (bmCjk(code)) {
                let han = r.toString()
                tokens.add(han)
                if (!previousHan.isEmpty()) { tokens.add(previousHan + han) }
                previousHan = han
            } else { previousHan = "" }
        }
    }
    if (!ascii.isEmpty()) { tokens.add(String.fromUtf8(ascii.toArray())) }
    tokens.toArray()
}

private func bmContainsAny(tokens: HashSet<String>, words: Array<String>): Bool {
    for (word in words) {
        if (tokens.contains(word)) { return true }
    }
    false
}

// compiler-glossary-v1 is a fixed, transparent language bridge for English cjc
// diagnostics and the official Chinese corpus. It is not learned from evaluation
// cases. Each matched group is appended once, in the order below; the original
// query is always preserved. Call this explicitly before search to opt in.
public func expandDiagnosticQuery(query: String): String {
    let tokens = HashSet<String>(tokenizeSearchText(query))
    var effective = query
    if (bmContainsAny(tokens, ["mismatched", "mismatch", "types", "type", "conversion", "cast"])) {
        effective += "\n类型 初始化 转换"
    }
    if (bmContainsAny(tokens, ["undefined", "undeclared", "notfound", "name", "identifier", "scope"]) ||
        (tokens.contains("not") && tokens.contains("found"))) {
        effective += "\n标识符 作用域 声明"
    }
    if (bmContainsAny(tokens, ["argument", "arguments", "parameter", "parameters", "function", "call"])) {
        effective += "\n函数 参数 调用"
    }
    if (bmContainsAny(tokens, ["int8", "int16", "int32", "int64", "intnative",
        "uint8", "uint16", "uint32", "uint64", "uintnative", "integer"])) {
        effective += "\n整数 类型"
    }
    if (tokens.contains("string")) { effective += "\n字符串" }
    effective
}

private class BmMatch {
    BmMatch(let document: SearchDocument) {}
    let terms = ArrayList<String>()
    var score: Float64 = 0.0
}

// In the constructor each posting changes once from (row, term frequency)
// to (row, exact BM25 contribution). Queries only read postings they match.
public class Bm25Index {
    private let documents: Array<SearchDocument>
    private let postings = HashMap<String, ArrayList<(Int64, Float64)>>()

    public init(documents: Array<SearchDocument>) {
        if (documents.isEmpty()) {
            throw IllegalArgumentException("BM25 needs at least one document")
        }
        this.documents = documents.clone()
        let ids = HashSet<String>()
        let lengths = Array<Int64>(documents.size, repeat: 0)
        var total: Int64 = 0
        for (row in 0..documents.size) {
            let doc = this.documents[row]
            if (doc.id.trimAscii().isEmpty() || !ids.add(doc.id)) {
                throw IllegalArgumentException("BM25 document IDs must be nonblank and unique")
            }
            let aliases = String.join(doc.keywords, delimiter: "\n")
            let text = String.join([doc.title, doc.section, doc.text, aliases], delimiter: "\n")
            let terms = tokenizeSearchText(text)
            if (terms.isEmpty()) {
                throw IllegalArgumentException("Document has no searchable tokens: " + doc.id)
            }
            lengths[row] = terms.size
            total += terms.size
            let counts = HashMap<String, Int64>()
            for (term in terms) {
                counts[term] = (counts.get(term) ?? 0) + 1
            }
            for ((term, count) in counts) {
                if (!postings.contains(term)) {
                    postings[term] = ArrayList<(Int64, Float64)>()
                }
                postings[term].add((row, Float64(count)))
            }
        }

        let average = Float64(total) / Float64(documents.size)
        for ((_, entries) in postings) {
            let df = entries.size
            let idf = log(1.0 + (Float64(documents.size - df) + 0.5) / (Float64(df) + 0.5))
            for (i in 0..entries.size) {
                let (row, frequency) = entries[i]
                let denominator = frequency + 1.2 * (1.0 - 0.75 + 0.75 * Float64(lengths[row]) / average)
                entries[i] = (row, idf * frequency * (1.2 + 1.0) / denominator)
            }
        }
    }

    public func search(query: String): Array<SearchHit> {
        search(query, 3)
    }

    public func search(query: String, topK: Int64): Array<SearchHit> {
        if (topK <= 0) {
            throw IllegalArgumentException("BM25 topK must be positive")
        }
        let seen = HashSet<String>()
        let matches = HashMap<Int64, BmMatch>()
        // Accumulation order matters for reproducible floating-point scores.
        for (term in tokenizeSearchText(query)) {
            if (!seen.add(term)) { continue }
            if (let Some(entries) <- postings.get(term)) {
                for ((row, contribution) in entries) {
                    if (!matches.contains(row)) { matches[row] = BmMatch(documents[row]) }
                    let hit = matches[row]
                    hit.score += contribution
                    hit.terms.add(term)
                }
            }
        }
        let ranked = matches.values().toArray()
        sort(ranked, by: { left, right =>
            if (left.score == right.score) {
                left.document.id.compare(right.document.id)
            } else {
                right.score.compare(left.score)
            }
        })
        let count = if (topK < ranked.size) { topK } else { ranked.size }
        Array<SearchHit>(count, { i =>
            let hit = ranked[i]
            SearchHit(hit.document, hit.score, hit.terms.toArray())
        })
    }
}
