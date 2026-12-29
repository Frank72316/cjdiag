package cjdiag

// A separate example, never a patch to the user's source. For an unmatched
// diagnostic the example is empty and the compiler's words are preserved.
public class Guidance {
    Guidance(public let title: String, public let reason: String, public let action: String,
        public let example: String, public let matched: Bool) {}
}

private func guideKnown(d: Diagnostic, title: String, reason: String, action: String, example: String): Guidance {
    let detail = if (d.hint.trimAscii().isEmpty()) { reason } else { reason + "\n" + d.hint }
    Guidance(title, detail, action, example, true)
}

private func guideUnknown(d: Diagnostic): Guidance {
    let action = if (!d.hint.trimAscii().isEmpty()) {
        d.hint
    } else if (!d.message.trimAscii().isEmpty()) {
        d.message
    } else {
        "查看编译器的完整输出，先检查首条错误及其附近的代码。"
    }
    Guidance("查看编译器提示", "此诊断暂时没有对应的内置说明。", action, "", false)
}

// Match cjc 1.0.5 JSON fields exactly. Never infer a fix from unstructured text.
public func guidance(d: Diagnostic): Guidance {
    if (d.severity == "warning" && d.code == "chir_dce_unused_variable") {
        return guideKnown(d, "变量声明后没有使用",
            "编译器没有发现对这个变量的有效读取。这是一条警告。",
            "检查是否漏用了这个值。删除多余变量前，保留初始化时必须执行的操作。",
            "main() { let age = 6; println(age) }")
    }
    if (d.severity != "error") { return guideUnknown(d) }
    match (d.code) {
        case "chir_idx_out_of_bounds" => indexGuidance(d)
        case "lex_illegal_unicode" | "lex_unknown_start_of_token" =>
            guideKnown(d, "这里的字符不能用作代码",
                "编译器无法识别这个位置的字符。中文输入法产生的符号有时和英文符号很像。",
                "切到英文输入，重输标出位置的标点或空格。如果它是要显示的文字，请核对两侧引号。",
                "main() { println(\"你好，仓颉！\") }")
        case "lex_expected_digit" =>
            guideKnown(d, "检查数字和后面的符号",
                "编译器在读取数字时遇到了意外字符。",
                "先看数字的写法和进制，再核对相邻值之间的分隔符。英文逗号写作 , 。",
                "main() { let scores = [81, 94]; println(scores[0]) }")
        case "sema_undeclared_identifier" =>
            guideKnown(d, "找不到这个名字",
                "当前位置看不到同名的声明。",
                "核对标识符拼写和大小写，再检查声明位置、作用域及导入。",
                "main() { let count = 5; println(count) }")
        case "sema_undeclared_type_name" =>
            guideKnown(d, "找不到类型声明",
                "类型名必须与当前作用域中可见的声明一致。",
                "核对类型名的大小写。自定义类型还要检查包名和导入路径。",
                "main() { let length: Int64 = 7; println(length) }")
        case "parse_expected_one_of_identifier_or_pattern" =>
            guideKnown(d, "声明需要有效的名字",
                "请检查 let 或 var 后面是否使用了关键字或缺少变量名。",
                "取一个含义明确、没有与关键字冲突的名字，后面引用时也使用同一个名字。",
                "main() { let itemCount = 2; println(itemCount) }")
        case "sema_missing_entry" =>
            guideKnown(d, "可执行程序缺少入口",
                "这次编译需要生成一个可执行程序，但没有找到 main 函数。",
                "如果这是辅助文件，请把含 main 的入口文件一起编译。库项目请按原工程的构建方式检查。",
                "main() { println(5) }")
        case "sema_redefinition_entry" =>
            guideKnown(d, "同一程序有多个 main",
                "一次生成一个可执行程序，只需要一个入口。",
                "如果每份练习都能独立运行，请改用逐份编译。否则只选择同一程序需要的文件。", "main() { println(5) }")
        case "sema_overload_conflicts" =>
            guideKnown(d, "函数声明冲突",
                "编译器不能区分这几份声明。",
                "对照函数名和参数列表。多个 main 通常意味着选中了不同程序的入口。", "func show(n: Int64) { println(n) }\nmain() { show(5) }")
        case "package_multiple_package_declarations" =>
            guideKnown(d, "这些文件的包名不一致",
                "本次一起编译的文件需要属于同一个包。",
                "核对每份文件开头的 package 行。跨包依赖请回原工程构建。", "package demo\nmain() { println(5) }")
        case "sema_redefinition" =>
            guideKnown(d, "名称重复声明",
                "当前作用域已有与这条声明冲突的名字。",
                "找到同名声明。两个不同的值可分别命名，更新同一个变量则检查能否直接赋值。",
                "main() { let start = 2; let end = 6; println(end - start) }")
        case "parse_expected_one_of_type_or_initializer" =>
            guideKnown(d, "声明缺少类型或初值",
                "编译器没有足够的信息确定这个变量的类型。",
                "在变量名后补上类型标注，或用等号提供可以推断类型的初值。",
                "main() { let total = 8; println(total) }")
        case "sema_used_before_initialization" =>
            guideKnown(d, "变量在赋值前被读取",
                "至少有一条执行路径可能在变量获得初值之前读取它。",
                "从读取处向前检查每个分支，保证所有到达这里的路径都已完成赋值。",
                "main() { var total: Int64; total = 7; println(total) }")
        case "sema_cannot_assign_to_immutable" =>
            guideKnown(d, "不能修改不可变的值",
                "赋值目标不允许这次写入。",
                "先检查赋值左侧。局部变量需要重新赋值时可用 var，若要保留原值则另起一个名字。",
                "main() { var visits = 1; visits += 1; println(visits) }")
        case "sema_mismatched_types" =>
            guideKnown(d, "表达式的类型不匹配",
                "表达式产生的类型与当前位置要求的类型不同。",
                "对照期望类型和实际类型，检查赋值、函数实参或返回值。需要转换时先确认转换规则。",
                "main() { let label: String = \"north\"; println(label) }")
        case "sema_cannot_convert_literal" =>
            guideKnown(d, "字面量无法转换",
                "直接写出的值不能作为目标类型使用。",
                "先核对声明或参数要求的是数字、字符串还是其他类型，再选择相应的写法。",
                "main() { println(\"north\".contains(\"or\")) }")
        case "sema_exceed_num_value_range" =>
            guideKnown(d, "数值超出类型范围",
                "写出的数值超出了所选数值类型的表示范围。",
                "核对数值、正负号和单位，再按实际范围选择类型，避免截断数据。",
                "main() { let distance: Int16 = 640; println(distance) }")
        case "sema_inconsistency_elemType" =>
            guideKnown(d, "数组元素类型不一致",
                "编译器无法为这组数组元素确定一致的类型。",
                "逐个检查元素的类型。确实需要混合字段时，可考虑元组或自定义类型。",
                "main() { let levels = [2, 4, 6]; println(levels[0]) }")
        case "sema_invalid_binary_expr" =>
            guideKnown(d, "运算符不适用于这两个值",
                "左右两侧的类型不支持当前二元运算。",
                "先确认运算目标，再检查两侧类型。拼接文字时可先将数字转为字符串。",
                "main() { let n = 4; println(\"items=\" + n.toString()) }")
        case "chir_divisor_is_zero" =>
            guideKnown(d, "除数为零",
                "编译器检测到除法或取余的除数为零。",
                "检查除数的来源。在运算前单独处理零值分支。",
                "main() { let n = 3; if (n != 0) { println(12 / n) } }")
        case "sema_wrong_number_of_arguments" =>
            guideKnown(d, "调用参数个数不对",
                "传入的实参数量与函数声明不一致。",
                "核对函数声明中的参数个数，检查调用处是否漏传或多传，再确认哪些参数有默认值。",
                "func sum(a: Int64, b: Int64): Int64 { a + b }\nmain() { println(sum(2, 5)) }")
        case "sema_parameters_and_arguments_mismatch" =>
            guideKnown(d, "实参与形参不匹配",
                "编译器无法把这组实参与候选参数列表对应起来。",
                "先查看同一行更具体的类型报错，再逐项核对参数顺序、类型和命名方式。",
                "func twice(n: Int64): Int64 { n * 2 }\nmain() { println(twice(4)) }")
        case "sema_need_named_argument" =>
            guideKnown(d, "调用时缺少参数名",
                "函数声明中有需要按名称传入的参数。",
                "找到声明中带 ! 的参数，在调用处写出相同的参数名和冒号。",
                "func show(level!: Int64) { println(level) }\nmain() { show(level: 4) }")
        case "sema_invalid_named_arguments" =>
            guideKnown(d, "普通参数多写了名称",
                "这次调用给一个位置参数加上了名称前缀。",
                "核对声明中该参数是否带 !。位置参数按声明顺序传值，去掉多余的名称前缀。",
                "func show(level: Int64) { println(level) }\nmain() { show(4) }")
        case "sema_generic_argument_no_match" =>
            guideKnown(d, "泛型类型实参数量不对",
                "尖括号里的类型数量与泛型声明不一致。",
                "先数声明中 <...> 里的类型形参，再核对使用处的类型实参数量。圆括号内的值单独检查。",
                "class Box<T> {}\nmain() { let _ = Box<Int64>() }")
        case "sema_unable_to_infer_generic_func" =>
            guideKnown(d, "无法推断泛型实参",
                "现有的调用参数和上下文不足以确定具体类型。",
                "查看泛型声明，尝试在调用处显式填写尖括号内的类型实参。",
                "func same<T>(v: T): T { v }\nmain() { println(same<Int64>(4)) }")
        case "sema_no_match_operator_function_call" =>
            guideKnown(d, "这个值不能按当前方式调用",
                "编译器找不到与圆括号内参数相匹配的调用操作。",
                "检查括号前的值是否可调用，是否把变量当成函数，或传错了参数。",
                "func amount(): Int64 { 8 }\nmain() { println(amount()) }")
        case "sema_not_member_of" =>
            guideKnown(d, "对象上找不到这个成员",
                "当前对象的类型没有匹配到这个成员名。",
                "先确定点号左侧表达式的类型，再查该类型在当前 SDK 下的成员名、大小写和导入。",
                "main() { let label = \"north\"; println(label.contains(\"n\")) }")
        case "sema_invalid_access_control" =>
            guideKnown(d, "成员不可访问",
                "当前调用位置没有访问该成员的权限。",
                "优先使用类型已公开的方法或属性。自定义类型只公开确实需要的接口。",
                "class Meter { public let value = 8 }\nmain() { println(Meter().value) }")
        case "sema_invalid_loop_control" =>
            guideKnown(d, "循环控制语句位置不对",
                "break 或 continue 没有位于可控制的循环内。",
                "检查循环体的大括号范围。若想提前结束整个函数，核对返回类型后再考虑 return。",
                "main() { for (i in 0..5) { if (i == 2) { break }; println(i) } }")
        case "lex_unterminated_single_line_string" =>
            guideKnown(d, "字符串缺少结束引号",
                "这一行有一处字符串开头，但编译器没有读到配对的结束引号。",
                "从标出的位置向右看。输出文字时，把结束引号放在右括号前。若文字中有引号，请检查转义。",
                "main() { println(\"hello\") }")
        case "parse_expected_expr_or_decl_in" =>
            if (d.message == "expected expression or declaration, found keyword 'else'") {
                guideKnown(d, "else 前缺少能配对的 if",
                    "编译器在这里遇到 else，却没有找到可以连接的 if 分支。",
                    "向上检查 if 的条件和大括号。把 else 紧接在对应分支的右大括号后，不要夹入其他语句。",
                    "main() { let x = 3; if (x > 0) { println(1) } else { println(0) } }")
            } else {
                guideKnown(d, "这里需要表达式或声明",
                    "编译器无法把这部分读成一条完整的语句。",
                    "先看前一行是否漏写值、分隔符或括号，再检查这里是否多了关键字。",
                    "main() { let size = 3; println(size) }")
            }
        case "parse_expected_pattern" =>
            let fields = d.message.split("'")
            if (fields.size == 3 && fields[0] == "expected pattern, found keyword " &&
                fields[1].size > 0 && fields[1].size <= 48 && fields[2].isEmpty()) {
                guideKnown(d, "关键字不能直接用作变量名",
                    fields[1] + " 是仓颉关键字。这里需要一个合法的名字或解构模式。",
                    "若在写 for 循环，可把循环变量改成 item 等未使用的名字，同时更新循环体里对它的引用。",
                    "main() { for (item in [1, 2]) { println(item) } }")
            } else {
                guideKnown(d, "这里需要能匹配值的模式",
                    "编译器在模式位置无法识别当前内容。",
                    "检查循环变量或解构写法。尝试先用一个合法变量名接收整个值。",
                    "main() { for (item in [1, 2]) { println(item) } }")
            }
        case "parse_expected_character" =>
            guideKnown(d, "请检查报错位置前的分隔符",
                "相邻内容没有按当前语法分开。更早的语法错误也可能让这里产生后续报错。",
                "先核对第一条错误。形参名与类型之间用冒号，两个实参之间用逗号，独立语句可另起一行。",
                "func sum(a: Int64, b: Int64): Int64 { a + b }\nmain() { println(sum(1, 2)) }")
        case "parse_missing_body" =>
            guideKnown(d, "请核对函数声明和函数体",
                "编译器读完声明后没有在预期位置找到函数体。",
                "检查参数列表后的返回类型前是否有冒号，再核对函数体左右大括号。",
                "func answer(): Int64 { 42 }\nmain() { println(answer()) }")
        case "parse_expected_expression" =>
            guideKnown(d, "这里缺少完整的表达式",
                "这段代码还需要一个值或可以求值的表达式。",
                "查看报错位置前的等号或运算符，补上右侧内容，再检查括号是否配对。",
                "main() { let n = 2 + 3; println(n) }")
        case "parse_expected_right_delimiter" =>
            guideKnown(d, "缺少配对的结束符",
                "编译器读到了开始符号，却没有找到对应的结束符。",
                "从报错位置向前找最近未闭合的括号，先配对内层，再检查外层。",
                "main() { println((2 + 3) * 4) }")
        case "parse_expected_left_paren_after" =>
            guideKnown(d, "缺少左圆括号",
                "当前语法位置要求出现左圆括号。",
                "查看报错前的关键字或声明，补齐成对的圆括号并检查其中的表达式。",
                "main() { if (2 < 5) { println(\"ok\") } }")
        case _ => guideUnknown(d)
    }
}
