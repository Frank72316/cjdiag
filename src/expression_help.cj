package cjdiag

// These diagnoses require the programmer's intention. Show alternatives
// grounded in the actual expression, never issue an automatic edit.
func explainExpression(t: SigTokens, at: Int64, d: Diagnostic): ?Guidance {
    let word = t.word(at)
    if (word.isEmpty() || word.size > 48) { return None }
    if (d.code == "sema_invalid_binary_expr" && ["+", "-", "*", "/"].contains(word)) {
        let left = t.word(at - 1)
        let right = t.word(at + 1)
        for (typ in ["Int8", "UInt8", "Int16", "UInt16", "Int32", "UInt32", "Int64", "UInt64"]) {
            let front = "invalid binary operator '" + word + "' on type '"
            let reversed = d.message == front + "Bool' and '" + typ + "'"
            if (!reversed && d.message != front + typ + "' and 'Bool'") { continue }
            let flag = if (reversed) { left } else { right }
            let which = if (reversed) { at - 1 } else { at + 1 }
            if (!t.isName(which) || flag.size > 48 ||
                (reversed && !["{", "(", "=", "return"].contains(t.word(at - 2))) ||
                (!reversed && !endsSimpleValue(t, at + 1))) { return None }
            return Guidance("布尔值不能直接参与整数运算", flag + " 的类型是 Bool，不能直接用 " + word +
                " 和 " + typ + " 运算。", "若它决定是否计算，用 if (" + flag +
                ") 分支分别给出结果。若它代表数量，请先约定 true 和 false 各对应多少。", "", true)
        }
    }
    if (d.code == "sema_mismatched_types" && d.hint == "expected 'Bool', found 'Int64'") {
        if (t.isName(at) && ["if", "while"].contains(t.word(at - 2)) && t.word(at - 1) == "(" &&
            t.items[at - 1].pair == at + 1) {
            return Guidance("条件需要一个真假判断", word + " 是整数，条件需要 Bool。",
                "如果要判断正数，写 " + word + " > 0。若要判断非零，写 " + word +
                " != 0。用负数检查两种条件的区别。", "", true)
        }
        if (t.word(at - 1) == "=" && t.word(at - 2) == "Bool" && t.word(at - 3) == ":" &&
            t.isName(at - 4) && ["let", "var"].contains(t.word(at - 5)) &&
            ["+", "-", "*", "/"].contains(t.word(at + 1)) && decimal(word).isSome() &&
            decimal(t.word(at + 2)).isSome() && endsSimpleValue(t, at + 2)) {
            return Guidance("算式得到的是整数，变量需要真假值", "这里把算式的结果存进了 Bool。",
                "如果想比较大小，可按题意写成 " + word + " > " + t.word(at + 2) +
                " 等比较式。若需要计算结果，请把声明的类型改为 Int64，并检查后续用法。", "", true)
        }
    }
    if (d.code == "sema_invalid_loop_control" && ["break", "continue"].contains(word)) {
        let meaning = if (word == "break") { "结束当前循环" } else { "跳过当前这一轮" }
        return Guidance("这里没有可控制的循环", word + " 只能在循环中使用，用来" + meaning + "。",
            "先核对 for 或 while 的右大括号。若只是让函数在末尾自然结束，请检查是否多写了 " + word + "。", "", true)
    }
    None
}
