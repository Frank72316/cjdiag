package cjdiag

// Accept only cjc's complete decimal message. In particular, no invented
// bound for an unknown index and no "last element" for an empty array.
func indexGuidance(d: Diagnostic): Guidance {
    let example = "main() { let a = [7, 8, 9]; println(a[2]) }"
    let title = "数组下标越界了"
    let general = "先确认数组不为空，再检查下标 i 是否满足 0 <= i 且 i < 数组.size。"
    let fallback = Guidance(title, "数组下标从 0 开始，不能为负数，也不能达到数组长度。",
        general, example, true)
    if (d.message != "array index is out of bounds") { return fallback }
    if (d.hint == "array index can not be negative") {
        return Guidance(title, "这里算出的下标是负数。仓颉数组不能用负数从末尾倒数。",
            "检查下标计算中的减法。若要访问末尾，请先确认数组非空，再用 数组.size - 1。", example, true)
    }
    let words = d.hint.split(" ")
    if (words.size != 13) { return fallback }
    let at = decimal(words[2]) ?? return fallback
    let length = decimal(words[11]) ?? return fallback
    if (at < length || length < 0 || d.hint !=
        "array index ${at} is past the end of array (which contains ${length} elements)") { return fallback }
    if (length == 0) {
        return Guidance(title, "数组为空，连下标 0 也不能访问。", "先处理空数组的情况，再读取元素。",
            example, true)
    }
    let reason = "访问了下标 ${at}，但数组只有 ${length} 个元素。有效下标是 0 到 ${length - 1}。"
    let action = if (at == length) {
        "检查循环是否多走了一次。若要取最后一个元素，下标应为 ${length - 1}。"
    } else { "请检查下标的计算过程，确认想取哪个元素。不要直接把越界值改成最后一个下标。" }
    Guidance(title, reason, action, example, true)
}

func integerRangeReason(d: Diagnostic): ?String {
    if (d.severity != "error" || d.code != "sema_exceed_num_value_range") { return None }
    let parts = d.message.split("'")
    if (parts.size != 5 || parts[0] != "the number " || parts[2] != " exceeds the value range of type " ||
        !parts[4].isEmpty()) { return None }
    let value = decimal(parts[1]) ?? return None
    if (value.toString() != parts[1] || fits(value, parts[3])) { return None }
    let bounds = match (parts[3]) {
        case "Int8" => "-128 到 127"
        case "UInt8" => "0 到 255"
        case "Int16" => "-32768 到 32767"
        case "UInt16" => "0 到 65535"
        case "Int32" => "-2147483648 到 2147483647"
        case "UInt32" => "0 到 4294967295"
        case _ => return None
    }
    parts[3] + " 只能表示 " + bounds + " 之间的整数，" + parts[1] + " 超出了范围。"
}
