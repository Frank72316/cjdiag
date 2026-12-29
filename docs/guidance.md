# 用内置规则解释编译报错

`guidance(d: Diagnostic): Guidance` 接收一条诊断，返回简短标题、原因、下一步操作和独立示例。它直接匹配编译器 JSON 中的 `Severity` 与 `DiagKind`，无需文档索引、模型或网络。

## 从一条报错开始

已接入 `cjdiag` 的程序可以把 `parseDiagnostics(raw, exitCode).diagnostics` 中的每一项直接传给 `guidance`。下面用一条构造好的诊断演示输出。

```cangjie
package consumer

import cjdiag.*

main(): Int64 {
    let d = Diagnostic("sema_wrong_number_of_arguments", "error",
        "extra argument given for parameter list '(Int64)' in call",
        "expected 1 argument, found 2", "TooMany.cj", 2, 24)
    let advice = guidance(d)
    println(advice.title)
    println(advice.reason)
    println(advice.action)
    if (advice.matched) { println(advice.example) }
    return 0
}
```

运行后会看到以下提示。

```text
调用参数个数不对
传入的实参数量与函数声明不一致。
expected 1 argument, found 2
核对函数声明中的参数个数，检查调用处是否漏传或多传，再确认哪些参数有默认值。
func sum(a: Int64, b: Int64): Int64 { a + b }
main() { println(sum(2, 5)) }
```

这条原始报错说明函数要求一个参数，调用时却传入两个。示例另外定义了需要两个参数的 `sum`，用来演示如何对照声明与调用。实际修改前要检查自己调用的函数声明。

## 如何展示

| 字段 | 用途 |
| --- | --- |
| `matched: Bool` | 表示已按严重程度和诊断码命中内置规则。不能据此认定代码已被修复。 |
| `title: String` | 在编辑器或命令行中作为中文标题。 |
| `reason: String` | 给出原因。多数规则在下一行保留非空的 `MainHint.Content`。数组越界会将确认的长度和下标译为有效范围。原文始终可以从 `Diagnostic.hint` 读取。 |
| `action: String` | 指出首先应检查的位置或写法。未匹配时依次使用非空的原始提示、消息和通用检查建议。 |
| `example: String` | 已匹配时提供可独立编译的单文件示例，未匹配时为空。 |

保留原始诊断的文件名、行列、严重程度和消息，尤其在 `matched == false` 时。界面按纯文本展示原始提示及示例，避免将其中的类型参数或用户输入解释为 HTML。多条诊断指向同一行时，可先处理较具体的那一条，然后重新编译。

## 内置规则

以下 40 个诊断码均使用 Cangjie SDK 1.0.5 的 `cjc --diagnostic-format json` 核对过。前 39 条匹配 `error`，最后一条匹配 `warning`。大小写必须一致。其他 SDK 若更改诊断码，调用方仍可读取原始提示。

| 编译器诊断码 | 中文标题 |
| --- | --- |
| `lex_illegal_unicode` | 这里的字符不能用作代码 |
| `lex_unknown_start_of_token` | 这里的字符不能用作代码 |
| `lex_expected_digit` | 检查数字和后面的符号 |
| `chir_idx_out_of_bounds` | 数组下标越界了 |
| `sema_undeclared_identifier` | 找不到这个名字 |
| `sema_undeclared_type_name` | 找不到类型声明 |
| `sema_redefinition` | 名称重复声明 |
| `parse_expected_one_of_type_or_initializer` | 声明缺少类型或初值 |
| `sema_used_before_initialization` | 变量在赋值前被读取 |
| `sema_cannot_assign_to_immutable` | 不能修改不可变的值 |
| `sema_mismatched_types` | 表达式的类型不匹配 |
| `sema_cannot_convert_literal` | 字面量无法转换 |
| `sema_exceed_num_value_range` | 数值超出类型范围 |
| `sema_inconsistency_elemType` | 数组元素类型不一致 |
| `sema_invalid_binary_expr` | 运算符不适用于这两个值 |
| `chir_divisor_is_zero` | 除数为零 |
| `sema_wrong_number_of_arguments` | 调用参数个数不对 |
| `sema_parameters_and_arguments_mismatch` | 实参与形参不匹配 |
| `sema_need_named_argument` | 调用时缺少参数名 |
| `sema_invalid_named_arguments` | 普通参数多写了名称 |
| `sema_generic_argument_no_match` | 泛型类型实参数量不对 |
| `sema_unable_to_infer_generic_func` | 无法推断泛型实参 |
| `sema_no_match_operator_function_call` | 这个值不能按当前方式调用 |
| `sema_not_member_of` | 对象上找不到这个成员 |
| `sema_invalid_access_control` | 成员不可访问 |
| `sema_invalid_loop_control` | 循环控制语句位置不对 |
| `parse_expected_one_of_identifier_or_pattern` | 声明需要有效的名字 |
| `lex_unterminated_single_line_string` | 字符串缺少结束引号 |
| `parse_expected_expr_or_decl_in` | 这里需要表达式或声明，孤立的 else 另有说明 |
| `parse_expected_pattern` | 需要有效模式，提示关键字不能直接用作循环变量名 |
| `parse_expected_character` | 请检查报错位置前的分隔符 |
| `parse_missing_body` | 请核对函数声明和函数体 |
| `parse_expected_expression` | 这里缺少完整的表达式 |
| `parse_expected_right_delimiter` | 缺少配对的结束符 |
| `parse_expected_left_paren_after` | 缺少左圆括号 |
| `sema_missing_entry` | 可执行程序缺少入口 |
| `sema_redefinition_entry` | 同一程序有多个 main |
| `sema_overload_conflicts` | 函数声明冲突 |
| `package_multiple_package_declarations` | 这些文件的包名不一致 |
| `chir_dce_unused_variable` | 变量声明后没有使用 |

普通调用的参数放在圆括号中，如 `sum(2, 5)`。泛型的类型实参放在尖括号中，如 `Box<Int64>()`。二者有不同的诊断码和检查步骤。成员查找失败时，先确认点号左侧表达式的类型，再核对该类型公开的成员。
