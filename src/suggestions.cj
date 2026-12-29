package cjdiag

/**
 * A proposed, single-span edit. The caller chooses whether to apply it.
 * applyTo produces a new String or None if the original source has changed.
 * It does not persist, compile, run, or certify the proposed code.
 */
public class EditSuggestion {
    EditSuggestion(public let kind: String, public let title: String, public let reason: String,
        public let before: String, public let after: String, public let start: SourcePosition,
        public let end: SourcePosition, private let snapshot: String) {}

    func matches(source: String): Bool {
        source == snapshot && start.byteOffset >= 0 && end.byteOffset >= start.byteOffset &&
            end.byteOffset <= source.size && source[start.byteOffset..end.byteOffset] == before &&
            source.size + after.size - before.size <= 65536
    }

    /** Opt-in comparison on the exact original snapshot. */
    public func preview(source: String): Array<LineChange> {
        if (!matches(source)) { return [] }
        reviewLines(source, [this])
    }

    public func applyTo(source: String): ?String {
        if (!matches(source)) { return None }
        Some(source[0..start.byteOffset] + after + source[end.byteOffset..source.size])
    }
}

func decimal(text: String): ?Int64 {
    if (text.isEmpty() || text.size > 18) { return None }
    let negative = text[0] == 45
    let begin = if (negative) { 1 } else { 0 }
    if (begin >= text.size) { return None }
    var value: Int64 = 0
    for (i in begin..text.size) {
        let c = text[i]
        if (c < 48 || c > 57) { return None }
        value = value * 10 + Int64(c - 48)
    }
    if (negative) { -value } else { value }
}

func numberWord(text: String): ?Int64 {
    let english = ["zero", "one", "two", "three", "four", "five", "six", "seven",
        "eight", "nine", "ten", "eleven", "twelve", "thirteen", "fourteen", "fifteen",
        "sixteen", "seventeen", "eighteen", "nineteen", "twenty"]
    let chinese = ["零", "一", "二", "三", "四", "五", "六", "七", "八", "九", "十"]
    if (let Some(x) <- english.indexOf(text)) { return x }
    chinese.indexOf(text)
}

func fits(n: Int64, target: String): Bool {
    match (target) {
        case "Int8" => n >= -128 && n <= 127
        case "UInt8" => n >= 0 && n <= 255
        case "Int16" => n >= -32768 && n <= 32767
        case "UInt16" => n >= 0 && n <= 65535
        case "Int32" => n >= -2147483648 && n <= 2147483647
        case "UInt32" => n >= 0 && n <= 4294967295
        case "Int64" => true
        case "UInt64" => n >= 0
        case _ => false
    }
}

class EditPlanner {
    private let source: String
    private let positions: SourceIndex
    private let context: SourceClues
    private let t: SigTokens
    private let report: SignatureReport
    private let signatures: SignatureIndex

    init(text: String, index: SourceIndex, context: SourceClues, report: SignatureReport, signatures: SignatureIndex) {
        source = text
        positions = index
        this.context = context
        t = context.tokens
        this.report = report
        this.signatures = signatures
    }

    private func edit(kind: String, title: String, reason: String, i: Int64, last: Int64,
                      after: String): ?EditSuggestion {
        let start = positions.atByteOffset(t.items[i].start) ?? return None
        let end = positions.atByteOffset(t.items[last].end) ?? return None
        if (start.line != end.line || end.byteOffset - start.byteOffset > 192) { return None }
        let before = source[start.byteOffset..end.byteOffset]
        if (before == after || before.isEmpty() || after.isEmpty() || source.size + after.size - before.size > 65536) { return None }
        EditSuggestion(kind, title, reason, before, after, start, end, source)
    }

    private func endOfValue(i: Int64): Bool { endsSimpleValue(t, i) }

    private func hasDeclaration(name: String): Bool {
        for (k in 0..t.items.size) {
            if (t.word(k) != name) { continue }
            if (["let", "var", "func", "class", "struct", "enum", "type", "import"].contains(t.word(k - 1)) ||
                [":", "=>", "in"].contains(t.word(k + 1))) { return true }
        }
        false
    }

    private func literal(i: Int64, d: Diagnostic, name: String, clues: Array<SourceClue>): ?EditSuggestion {
        var target = ""
        var variable = ""
        if (i >= 5 && ["let", "var"].contains(t.word(i - 5)) && t.isName(i - 4) &&
            t.word(i - 3) == ":" && t.word(i - 1) == "=" && endOfValue(i)) {
            target = t.word(i - 2)
            variable = t.word(i - 4)
        } else {
            if (clues.size != 1 || !["assignment_type", "return_type", "parameter_type", "array_element_type"].contains(clues[0].kind)) {
                return None
            }
            let site = expectedValue(t, i) ?? return None
            if (t.items[site.typeIndex].start != clues[0].start.byteOffset || site.kind != clues[0].kind) { return None }
            target = clues[0].name
            variable = "第 " + clues[0].start.line.toString() + " 行声明的 " + site.description
        }
        if (variable.size > 96 || target.size > 16) { return None }
        let token = t.word(i)
        if (token.size > 36) { return None }
        if (!name.isEmpty()) {
            if (name != token || hasDeclaration(name) || context.hasSimilarBinding(i, name)) { return None }
            if (target == "Bool" && ["True", "False", "TRUE", "FALSE"].contains(name)) {
                let value = if (["True", "TRUE"].contains(name)) { "true" } else { "false" }
                return edit("boolean_case", "布尔值要用小写", variable + " 需要 Bool。这里的 " + name +
                    " 会被当成名字。如果要表示布尔值，请写 " + value + "。", i, i, value)
            }
            let n = numberWord(name) ?? return None
            if (!fits(n, target)) { return None }
            let reason = name + " 在这里会被当作变量名，而 " + variable + " 需要 " + target +
                " 整数。如果你想表示数字 " + n.toString() + "，可以直接写 " + n.toString() + "。"
            return edit("number_word", "把数字写成了未声明的名字", reason, i, i, n.toString())
        }
        if (d.code != "sema_mismatched_types" || !token.startsWith("\"") || !token.endsWith("\"") ||
            token.size < 3 || !["expected '" + target + "', found 'Struct-String'",
            "expected '" + target + "', found 'String'"].contains(d.hint)) { return None }
        let text = token[1..token.size - 1]
        if (target == "Bool" && ["true","false"].contains(text)) {
            return edit("boolean_text", "布尔值写成了字符串", variable +
                " 需要 Bool。去掉引号后才是布尔值。", i, i, text)
        }
        let n = numberWord(text) ?? (decimal(text) ?? return None)
        if (!fits(n, target)) { return None }
        let value = n.toString()
        let reason = variable + " 需要 " + target + " 整数。引号里的内容是 String（字符串）。" +
            if (numberWord(text).isSome()) {
                "仅去掉引号会把 " + text + " 当作名字。如果要表示数字 " + value + "，请直接写数字。"
            } else {
                "如果要保留它的十进制数值，可以直接写 " + value + "。"
            }
        edit("integer_text", "整数写成了字符串", reason, i, i, value)
    }

    private func conversion(i: Int64, d: Diagnostic): ?EditSuggestion {
        if (i < 5 || !["let", "var"].contains(t.word(i - 5)) || !t.isName(i - 4) ||
            t.word(i - 3) != ":" || t.word(i - 1) != "=") { return None }
        let target = t.word(i - 2)
        let variable = t.word(i - 4)
        if (variable.size > 96 || target.size > 16) { return None }
        let last = if (t.word(i) == "-") { i + 1 } else { i }
        if (last >= t.items.size || !endOfValue(last)) { return None }
        let original = source[t.items[i].start..t.items[last].end]
        if (original.size > 16) { return None }
        let value = decimal(original)
        let integer = if (let Some(n) <- value) { n.toString() == original } else { false }
        let boolValue = ["true", "false"].contains(original)
        if (target == "String" && ((integer && d.message == "cannot convert an integer literal to type 'Struct-String'") ||
            (boolValue && d.message == "cannot convert a boolean literal to type 'Struct-String'"))) {
            return edit("text_literal", "文本值缺少引号", variable + " 声明为 String。如果想原样显示 " +
                original + "，用双引号把它括起来。", i, last, "\"" + original + "\"")
        }
        if (integer && ["Float32", "Float64"].contains(target) &&
            d.message == "cannot convert an integer literal to type '" + target + "'") {
            // Keep the conversion exact even on Float32.
            let n = value ?? return None
            if (n < -16777216 || n > 16777216) { return None }
            return edit("float_literal", "浮点数缺少小数点", variable + " 需要 " + target + "。这里的 " +
                original + " 写成了整数，加上 .0 可保留原数值。", i, last, original + ".0")
        }
        None
    }

    private func condition(i: Int64, d: Diagnostic): ?EditSuggestion {
        if (!t.isName(i) || t.word(i).size > 96) { return None }
        let conditional = t.word(i - 1) == "(" && ["if", "while"].contains(t.word(i - 2)) &&
            t.items[i - 1].pair == i + 3
        let typed = t.word(i - 1) == "=" && t.word(i - 2) == "Bool" && t.word(i - 3) == ":" &&
            t.isName(i - 4) && ["let", "var"].contains(t.word(i - 5)) && endOfValue(i + 2)
        if (d.hint == "expected 'Bool', found '() -> Bool'" && (conditional || typed) &&
            t.word(i + 1) == "." && t.isName(i + 2)) {
            let member = t.word(i + 2)
            if (member.size > 80) { return None }
            return edit("boolean_call", "这里需要调用函数", member + " 是一个无需参数、返回 Bool 的函数。" +
                "只写名字得到的是函数本身，加上 () 才能得到判断结果。", i + 2, i + 2, member + "()")
        }
        if (conditional && d.hint == "expected 'Bool', found 'Unit'" && t.word(i + 1) == "=" &&
            (t.isName(i + 2) || decimal(t.word(i + 2)).isSome())) {
            return edit("compare_equal", "条件里写成了赋值", "单个 = 表示赋值，得不到条件所需的 Bool。" +
                "如果想比较两边是否相等，请用 ==。", i + 1, i + 1, "==")
        }
        None
    }

    private func keyword(i: Int64, d: Diagnostic): ?EditSuggestion {
        let name = t.word(i)
        let before = t.word(i - 1)
        if (name.size > 48 || !t.isName(i) || !["let", "var"].contains(before) || d.related.size != 1 ||
            d.message != "expected identifier or pattern after '" + before + "', found keyword '" + name + "'") {
            return None
        }
        let info = d.related[0]
        let range = info.range
        let quoted = Rune(96).toString() + name + Rune(96).toString()
        if (info.kind != "help" || info.replacement != quoted ||
            info.message != "escape the keyword " + quoted + " to use it as an identifier" ||
            range.beginFile != d.file || range.endFile != d.file || range.beginLine != d.line ||
            range.endLine != d.line || range.beginColumn != d.column || range.endColumn != d.column + name.size) {
            return None
        }
        for (k in 0..t.items.size) {
            if (k != i && t.word(k) == name) { return None }
        }
        edit("escaped_keyword", "关键字不能直接当变量名", name + " 是仓颉关键字。可另取名字，或按编译器建议用反引号包住它。",
            i, i, quoted)
    }

    private func namedArgument(i: Int64, d: Diagnostic): ?EditSuggestion {
        let prefix = "missing argument prefix '"
        let suffix = ":' for named parameter"
        if (!d.message.startsWith(prefix) || !d.message.endsWith(suffix) ||
            d.message.size <= prefix.size + suffix.size || d.message.size > prefix.size + suffix.size + 64 ||
            !["(", ","].contains(t.word(i - 1)) || ![")", ","].contains(t.word(i + 1))) { return None }
        let name = d.message[prefix.size..d.message.size - suffix.size]
        let label = SigTokens(name)
        if (!label.scan() || label.items.size != 1 || !label.isName(0) || label.word(0) != name) { return None }
        let value = t.word(i)
        if (value.size > 96 || (!t.isName(i) && decimal(value).isNone() && !value.startsWith("\""))) { return None }
        edit("named_argument", "实参缺少参数名", "编译器要求为这个实参写出参数名 " + name +
            "。保留原值，在前面写参数名和冒号。", i, i, name + ": " + value)
    }

    private func conditionBrackets(i: Int64, d: Diagnostic): ?EditSuggestion {
        let control = t.word(i - 1)
        let expr = t.word(i)
        if (!["if", "while"].contains(control) || !t.isName(i) || expr.size > 96 || t.word(i + 1) != "{" ||
            d.message != "expected '(' after '" + control + "', found '" + expr + "'" ||
            d.hint != "expected '(' here") { return None }
        edit("condition_parentheses", "条件两边缺少圆括号", control + " 后面的判断条件需要放在一对圆括号内。",
            i, i, "(" + expr + ")")
    }

    private func standardOutput(i: Int64, name: String): ?EditSuggestion {
        if (name.size > 9 || i < 1 || t.items[i].block < 0 || t.word(i + 1) != "(" ||
            t.items[i + 1].pair != i + 3 || t.word(i - 1) == "." ||
            (!["{", ";"].contains(t.word(i - 1)) && t.items[i - 1].line >= t.items[i].line)) { return None }
        let value = t.word(i + 2)
        if (!t.isName(i + 2) && decimal(value).isNone() && !value.startsWith("\"")) { return None }
        let lower = name.toAsciiLower()
        let line = lower == "println" || (oneChange(lower, "println") && !oneChange(lower, "print"))
        if (lower != "print" && !line) { return None }
        let wanted = if (line) { "println" } else { "print" }
        if (name == wanted || hasDeclaration(name) || hasDeclaration(wanted) || context.hasSimilarBinding(i, name)) {
            return None
        }
        for (k in 0..t.items.size) {
            if (t.word(k - 1) == "func" && oneChange(name, t.word(k))) { return None }
        }
        let effect = if (line) { "输出一行" } else { "输出内容并保留当前行" }
        edit("output_name", "核对输出函数的拼写", name + " 在当前作用域没有声明。如果想" + effect +
            "，可以用仓颉的 " + wanted + "，保留原来的参数。", i, i, wanted)
    }

    private func builtinType(i: Int64, d: Diagnostic): ?EditSuggestion {
        let name = t.word(i)
        if (i < 3 || name.size > 16 || !t.isName(i) || t.word(i - 1) != ":" || !t.isName(i - 2) ||
            !["let", "var"].contains(t.word(i - 3)) || t.word(i + 1) != "=" ||
            d.message != "undeclared type name '" + name + "'" || hasDeclaration(name)) { return None }
        let value = t.word(i + 2)
        if (value.isEmpty() || !endOfValue(i + 2)) { return None }
        let lower = name.toAsciiLower()
        for (target in ["Int8", "UInt8", "Int16", "UInt16", "Int32", "UInt32", "Int64", "UInt64", "Bool", "String"]) {
            if (name == target || (lower != target.toAsciiLower() && !(target == "Bool" && lower == "boolean"))) {
                continue
            }
            if (target == "Bool") {
                if (value != "true" && value != "false") { return None }
            } else if (target == "String") {
                if (!value.startsWith("\"") || !value.endsWith("\"")) { return None }
            } else {
                let n = decimal(value) ?? return None
                if (!fits(n, target)) { return None }
            }
            if (hasDeclaration(target)) { return None }
            return edit("builtin_type", "核对仓颉类型名", "这里写的是类型 " + name +
                "。按右边的值，如果使用仓颉的标准类型，请写 " + target + "。", i, i, target)
        }
        None
    }

    private func collectionImport(i: Int64, d: Diagnostic): ?EditSuggestion {
        let name = t.word(i)
        if (!["ArrayList", "HashSet", "HashMap"].contains(name) ||
            !["undeclared identifier '" + name + "'", "undeclared type name '" + name + "'"].contains(d.message) ||
            (d.code == "sema_undeclared_identifier" && !["<", "("].contains(t.word(i + 1))) ||
            t.word(i - 1) == "." || hasDeclaration(name) || context.hasSimilarBinding(i, name)) { return None }
        var declaration: Int64 = 0
        if (t.word(0) == "package") {
            declaration = 1
            while (declaration < i && t.items[declaration].line == t.items[0].line) {
                if (!t.isName(declaration) && t.word(declaration) != ".") { return None }
                declaration++
            }
        }
        if (t.word(declaration) != "main" || t.word(declaration + 1) != "(") { return None }
        let first = positions.atByteOffset(t.items[declaration].start) ?? return None
        if (first.column != 1) { return None }
        let newline = if (source.contains("\r\n")) { "\r\n" } else { "\n" }
        let statement = "import std.collection." + name
        if (source.size + statement.size + newline.size > 65536) { return None }
        EditSuggestion("collection_import", "标准集合需要先导入", "如果要使用标准库中的 " + name +
            "，请在 main 之前导入 std.collection 中的这个类型。", "", statement + newline, first, first, source)
    }

    private func memberName(i: Int64, d: Diagnostic): ?EditSuggestion {
        if (let Some(fix) <- length(i, d)) { return fix }
        let (owner, member, property) = signatures.correctedMember(source, t, i, d) ?? return None
        var last = i
        if (property && t.word(i + 1) == "(") {
            last = i + 2
            if (t.word(last) != ")" || source[t.items[i].start..t.items[last].end] != t.word(i) + "()") { return None }
        }
        let kind = if (property) { "属性" } else { "方法" }
        let usage = if (property) { "读取属性时不用加括号。" } else { "已核对实参数量和参数标签，请再核对用途。" }
        edit("similar_member", "核对" + kind + "名的拼写", "点号左边的类型是 " + owner + "。查不到 " +
            t.word(i) + "，本地目录中有拼写相近的" + kind + " " + member + "。" + usage, i, last, member)
    }

    private func length(i: Int64, d: Diagnostic): ?EditSuggestion {
        if (t.word(i) != "length" || t.word(i - 1) != "." || !t.isName(i - 2) ||
            !d.message.startsWith("'length' is not a member of struct 'Array<") || !d.message.endsWith(">'") ||
            hasDeclaration("Array")) { return None }
        var last = i
        if (t.word(i + 1) == "(") {
            if (t.word(i + 2) != ")" || source[t.items[i].start..t.items[i + 2].end] != "length()") { return None }
            last = i + 2
        }
        edit("array_length", "数组长度要读 size 属性", "编译器确认点号左边是 Array。若要取元素个数，" +
            "请把 length 换成 size，后面不用加括号。", i, last, "size")
    }

    private func typo(i: Int64, name: String, clue: SourceClue): ?EditSuggestion {
        if (hasDeclaration(name)) { return None }
        if (clue.kind == "similar_local" && (numberWord(name).isSome() ||
            ["True", "False", "TRUE", "FALSE"].contains(name) ||
            (t.word(i - 1) == "=" && t.word(i - 2) == clue.name))) { return None }
        if (clue.kind == "similar_function" || clue.kind == "similar_local") {
            return edit(clue.kind, "可能拼错了名字",
                "没有找到 " + name + "。如果你要用的是第 ${clue.start.line} 行声明的 " + clue.name +
                "，请核对这两个名字的拼写。", i, i, clue.name)
        }
        None
    }

    private func property(i: Int64, matchInfo: SignatureEvidence): ?EditSuggestion {
        if (matchInfo.kind != "prop" || matchInfo.hits.size != 1 || !matchInfo.hits[0].declaration.startsWith("prop ") ||
            !t.isName(i) || t.word(i + 1) != "." || t.word(i + 2) != matchInfo.member ||
            t.word(i + 3) != "(" || t.word(i + 4) != ")" || t.word(i - 1) == ".") { return None }
        let token = source[t.items[i + 2].start..t.items[i + 4].end]
        if (token != matchInfo.member + "()") { return None }
        edit("property_read", "把属性当作函数调用了", matchInfo.owner + " 的 " + matchInfo.member +
            " 是属性。直接读取它的值，不需要在后面加括号。", i + 2, i + 4, matchInfo.member)
    }

    // Limit range conversion to a unique immutable local array literal with
    // known bounds. Never translate a list's slice(range) or an arbitrary API.
    private func arrayLength(site: Int64): Int64 {
        let name = t.word(site)
        var count: Int64 = -1
        for (k in 0..site) {
            if (t.word(k) != name || !["let", "var"].contains(t.word(k - 1))) { continue }
            if (count >= 0 || t.word(k - 1) != "let" || t.word(k + 1) != "=" || t.word(k + 2) != "[" ||
                t.items[k].block != t.items[site].block) { return -1 }
            let open = k + 2
            if (!endOfValue(t.items[open].pair)) { return -1 }
            let parts = t.parts(open)
            for ((first, last) in parts) {
                if (last != first + 1 || decimal(t.word(first)).isNone()) { return -1 }
            }
            count = parts.size
        }
        count
    }

    // A .len error does not name the receiver's type. Only translate the
    // exact, comment-free forms for a local, immutable numeric array literal.
    private func arrayCount(i: Int64, d: Diagnostic): ?EditSuggestion {
        if (!t.isName(i) || t.word(i - 1) == "." || !d.hint.isEmpty()) { return None }
        var last = i
        var receiver = i
        var original = ""
        if (d.code == "sema_undeclared_identifier") {
            let functionName = t.word(i)
            if (!["len", "length"].contains(functionName) || d.message != "undeclared identifier '" + functionName + "'" ||
                t.word(i + 1) != "(" || !t.isName(i + 2) || t.word(i + 3) != ")" || hasDeclaration(functionName)) {
                return None
            }
            receiver = i + 2
            last = i + 3
            original = functionName + "(" + t.word(receiver) + ")"
        } else if (t.word(i + 1) == "." && t.word(i + 2) == "len") {
            original = t.word(i) + ".len"
            if (d.code == "sema_invalid_access_control" && d.message == "can not access field 'len'" &&
                t.word(i + 3) != "(") { last = i + 2 }
            else if (d.code == "sema_no_match_operator_function_call" &&
                d.message == "no matching function for operator '()' function call" &&
                t.word(i + 3) == "(" && t.word(i + 4) == ")") {
                last = i + 4
                original += "()"
            } else { return None }
        } else { return None }
        if (source[t.items[i].start..t.items[last].end] != original || arrayLength(receiver) < 1 ||
            hasDeclaration("Array") || t.word(last + 1) == "=" || t.word(last + 1) == "(") { return None }
        let name = t.word(receiver)
        edit("array_count", "读取数组的元素个数", name + " 是这里声明的数组。若要取元素个数，写 " +
            name + ".size，属性后面不加括号。", i, last, name + ".size")
    }

    private func slice(i: Int64, matchInfo: SignatureEvidence): ?EditSuggestion {
        if (matchInfo.owner != "Array" || matchInfo.member != "slice" || matchInfo.hits.size != 1 ||
            !matchInfo.hits[0].declaration.contains("slice(start: Int64, len: Int64)") ||
            i < 3 || t.word(i - 2) != "." || !t.isName(i - 3) || t.word(i - 4) == ".") { return None }
        let first = decimal(t.word(i + 1)) ?? return None
        let last = decimal(t.word(i + 4)) ?? return None
        if (first < 0 || last <= first || last > arrayLength(i - 3)) { return None }
        let original = source[t.items[i + 1].start..t.items[i + 4].end]
        if (original != "${first}..${last}") { return None }
        let length = last - first
        edit("array_slice", "切片需要起点和长度", "需要 2 个参数，实际传入了 1 个。${original} 是一个范围。" +
            "若从下标 ${first} 取到 ${last} 之前，长度是 ${last} − ${first} = ${length}。第二个参数要填长度。",
            i + 1, i + 4, "${first}, ${length}")
    }

    // Only a single binary expression and a simple name. A call or a
    // compound value could require parentheses or a different evaluation order.
    private func stringJoin(i: Int64, d: Diagnostic): ?EditSuggestion {
        if (i < 2 || i + 1 >= t.items.size || t.word(i) != "+" ||
            t.items[i - 1].line != d.line || t.items[i + 1].line != d.line) { return None }
        let left = t.word(i - 1)
        let right = t.word(i + 1)
        if ((!t.isName(i - 1) && !left.startsWith("\"")) ||
            (!t.isName(i + 1) && !right.startsWith("\""))) { return None }
        let paren = t.word(i - 2) == "(" && t.items[i - 2].pair == i + 2
        if (!paren && (!["=", "return", "{"].contains(t.word(i - 2)) || !endsSimpleValue(t, i + 1))) { return None }
        let prefix = "invalid binary operator '+' on type '"
        for (typ in ["Int8", "Int16", "Int32", "Int64", "UInt8", "UInt16", "UInt32", "UInt64",
                "Float16", "Float32", "Float64", "Bool"]) {
            let front = d.message == prefix + typ + "' and 'Struct-String'"
            if (!front && d.message != prefix + "Struct-String' and '" + typ + "'") { continue }
            let at = if (front) { i - 1 } else { i + 1 }
            let word = t.word(at)
            if (!t.isName(at) || word.size > 80 || ["true", "false", "this", "super"].contains(word)) { return None }
            return edit("string_join", "拼接文字前，先把值转成字符串",
                word + " 是 " + typ + " 类型，不能直接和 String 相加。若要拼接文字，可用 " +
                word + ".toString()。若要计算，请先核对另一边的类型。", at, at, word + ".toString()")
        }
        None
    }

    func choices(i: Int64, d: Diagnostic, name: String, clues: Array<SourceClue>,
                 span: ?SourceRange): Array<EditSuggestion> {
        let mark = span ?? return []
        if (!context.enabled || i < 0 || !t.isName(i) || !clues.isEmpty() || d.severity != "error" ||
            mark.start.byteOffset != t.items[i].start || mark.end.line != mark.start.line ||
            t.word(i).size > 48 || t.word(i - 1) == ".") { return [] }
        if (!mark.fromHint) {
            // cjc sometimes highlights only the first byte of a multi-byte name.
            // Require both the exact identifier message and this one-byte hint.
            let h = d.hintRange ?? return []
            if (name.isEmpty() || name[0] < 128 || h.beginFile != d.file || h.endFile != d.file ||
                h.beginLine != d.line || h.endLine != d.line || h.beginColumn != d.column ||
                h.endColumn != d.column + 1) { return [] }
        }
        let menu = IntentMenu(source, positions, t)
        if (d.code == "chir_idx_out_of_bounds") { return menu.arrayIndex(i, arrayLength(i), d, mark) }
        if (t.word(i - 1) != "(" || t.word(i + 1) != ")" || t.items[i - 1].pair != i + 1 ||
            t.word(i - 3) == "." || mark.end.byteOffset > t.items[i].end) { return [] }
        let caller = t.word(i - 2)
        if (d.code == "sema_undeclared_identifier" && !name.isEmpty() && name == t.word(i) &&
            ["println", "print"].contains(caller) && !hasDeclaration(caller) && !hasDeclaration(name) &&
            !context.hasSimilarBinding(i, name)) {
            for (token in t.items) { if (token.value == "import") { return [] } }
            return menu.output(i)
        }
        if (d.code == "sema_mismatched_types" && d.message == "mismatched types" &&
            d.hint == "expected 'Bool', found 'Int64'" && caller == "if" && t.word(i + 2) == "{") {
            return menu.condition(i)
        }
        []
    }

    func plan(i: Int64, d: Diagnostic, name: String, clues: Array<SourceClue>): ?EditSuggestion {
        if (!context.enabled || i < 0 || d.severity != "error") { return None }
        if (["sema_invalid_access_control", "sema_undeclared_identifier", "sema_no_match_operator_function_call"].contains(d.code)) {
            if (let Some(count) <- arrayCount(i, d)) { return count }
        }
        if (d.code == "parse_expected_one_of_identifier_or_pattern") { return keyword(i, d) }
        if (d.code == "sema_need_named_argument") { return namedArgument(i, d) }
        if (d.code == "parse_expected_left_paren_after") { return conditionBrackets(i, d) }
        if (d.code == "sema_undeclared_identifier" || d.code == "sema_undeclared_type_name") {
            if (clues.isEmpty()) {
                if (let Some(change) <- collectionImport(i, d)) { return change }
                if (d.code == "sema_undeclared_type_name") { return builtinType(i, d) }
                if (!name.isEmpty() && t.word(i + 1) == "(") { return standardOutput(i, name) }
            }
        }
        if (d.code == "sema_invalid_binary_expr") { return stringJoin(i, d) }
        if (d.code == "sema_cannot_convert_literal") { return conversion(i, d) }
        if (d.code == "sema_not_member_of") { return memberName(i, d) }
        if (d.code == "sema_cannot_assign_to_immutable" && clues.size == 1 && clues[0].kind == "immutable_binding") {
            let keyword = context.immutableKeyword(i)
            if (keyword < 0) { return None }
            return edit("mutable_binding", "用 let 声明后又重新赋值了", t.word(i) +
                " 在第 ${clues[0].start.line} 行用 let 声明，只能赋值一次。如果确实需要更新它，把声明处改为 var。" +
                "如果要保留原值，请另外声明变量。", keyword, keyword, "var")
        }
        if (d.code == "sema_mismatched_types") {
            if (let Some(change) <- condition(i, d)) { return change }
        }
        if (d.code == "sema_mismatched_types" || !name.isEmpty()) {
            if (!name.isEmpty() && !clues.isEmpty() &&
                !["assignment_type", "return_type", "parameter_type", "array_element_type"].contains(clues[0].kind)) {
                if (clues.size == 1) { return typo(i, name, clues[0]) }
                return None
            }
            return literal(i, d, name, clues)
        }
        for (info in report.evidence) {
            if (info.line != d.line || info.column != d.column) { continue }
            if (d.code == "sema_no_match_operator_function_call") { return property(i, info) }
            if (d.code == "sema_wrong_number_of_arguments" && clues.size == 1 && clues[0].kind == "range_argument") {
                return slice(i, info)
            }
        }
        None
    }
}
