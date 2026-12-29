# 有几种改法时，先问清程序要做什么

假设你在编辑器里写了 `main() { println（three） }`。改正两边的全角括号后，编译器还是找不到 `three`。单看这一行，没人能判断你要显示数字、英文单词，还是一个变量的值。cjdiag 把这些可能性分开，等用户决定。

| 想得到的结果 | 选择 | 核对的代码 |
| --- | --- | --- |
| 显示数字 3 | `print_number` | `println(3)` |
| 显示英文单词 three | `print_text` | `println("three")` |
| 读取变量 three | 不选，回到编辑器 | 核对声明、拼写和作用域，保留变量引用 |

## 用仓颉调用

需要完整的仓颉 SDK 1.0.5。把 [decisions 工程](../examples/decisions/src/main.cj) 放在本库目录里直接构建，或者按[首页说明](../README.md)添加依赖，保留自己工程的包名。一次编译只检查自己信任的 UTF-8 单文件。

```cangjie
import cjdiag.compiler.*

main() {
    let source = "main() { println（three） }"
    let report = reviewSource(source)
    for (item in report.choices) {
        println(item.kind + "  " + item.title + "  →  " + item.after)
    }
    // 本例任务明确要求显示单词。实际应用需从用户选择中取得此项。
    if (let Some(checked) <- report.choose(source, "print_text")) {
        if (let Some(copy) <- checked.verifiedCopy(source)) {
            println(copy)
        }
    }
}
```

这段调用程序会显示以下内容。最后一行是建议的源码，不会执行它。

```text
print_number  输出数字 3  →  3
print_text  输出文字 three  →  "three"
main() { println("three") }
```

- `report.choices` 只列出当前可选择的改法。即使只剩下一个选项，也不会替你决定。默认的单条建议、`planRepairs`、`checkSource` 和多轮复查都不会自行选择。
- `choose(当前编辑框正文, 选项名)` 在最后一轮临时副本上试改一处，并再编译一次。整次复查最多 3 轮、合计 8 处，人工选择也占一轮。一个报告最多追加一步，不能在选中的新报告上继续套用另一项。原文有变化或选项不存在时返回 `None`，不启动编译器。
- 编译完成后再取一次编辑框正文，传入 `checked.verifiedCopy(当前正文)`。只有正文仍与最初的快照一致、并且最后编译通过时才返回副本。最后一步仍报错时看 `checked.last`。没有保存、执行或正确性承诺。
- 完整 SDK 只用于调用编译器。若已有 cjc JSON，使用 `diagnose` 获得 `view`，查看 `view.primary` 的 `choices`。用户选定后，`planChoice(view, source, kind)` 可返回单项 `RepairPlan`，它只计算差异，复编由应用负责。

## 用命令行试

把前面的报错程序保存为 `word.cj`，按[命令行说明](../examples/cli/README.md)构建工具。用下面的命令查看本次能选择的写法。

```sh
cjdiag --review --ask --diff word.cj
```

对本例，输入 `1` 得到 `println(3)`，输入 `2` 得到 `println("three")`。输入 `0`、直接回车或结束输入均保留原文。选完会重新读取文件，如果正文已变，请重新检查。输入编号只适用于文件模式，一次选择一个编号。不要把编号写死在脚本中。

脚本可以先运行第一行，读完这次出现的选项后，按需要执行第二行或第三行。

```sh
cjdiag --review --diff word.cj
cjdiag --review --diff --choose=print_text word.cj
cjdiag --review --diff --choose=print_number word.cj
```

每次都重新读取该文件。只接受当前提供的一个选项名，不接受替换用的任意代码。原程序编译失败时，即使副本通过，CLI 仍返回 1。参数错误或该选项不适用时返回 2。加 `--json` 时去掉 `--diff`。复编结果保留用户选中的 `rounds[i].selected`，普通轮次没有该字段。

## 哪些情况会看到选择

前提是当前文件只有一条完整、能核对位置的错误，并且没有常规单处建议。候选范围使用该轮副本的 UTF-16 坐标。不同轮次不能混用。

| 代码 | 会提供的选择 | 仍要人判断的地方 |
| --- | --- | --- |
| `print(三)` 或 `println(three)` | 数字或文字 | 也可能是变量，调用者要保留手动编辑入口 |
| `println(True)` | 布尔值 `true` 或文字 `"True"` | 不改变其他名字的大小写 |
| `println(你好)` | 显示文字 | 若想读变量，请自己补上声明 |
| `if (n)`，编译器确认 n 为 Int64 | 正数、非零、等于零、负数 | 用 -1、0、1 区分各个条件，循环条件不套用 |
| `let a = [7, 8, 9]` 后访问 `a[3]` | 取第 1、2 或 3 项 | 下标从 0 开始，需自己确定要取哪一项 |

输出选项只覆盖非限定的单参数 `print`、`println`。有导入、同名声明、相似局部变量等歧义时不提供这种选项。英文数词限 zero 到 twenty，中文数词限零到十。直接下标只处理同一代码块内由 `let` 声明、含 1 至 6 个简单非负整数的数组，核对编译器位置、错误内容和数组长度。负下标的错误只报告不能为负，长度从明确的数组声明读取。不会把下标变量、表达式或空数组直接改成某个数字。

## 接到编辑器

`editorChoiceActions(source, view, uri, version)` 返回多个彼此排斥的快速操作。只传入编辑器实际打开的文件 URI 和匹配版本。请让用户选择其中一项，不能拿来批量应用。默认 `editorCodeActions` 仍然只列出常规建议。

[JavaScript 示例](../adapters/README.md)提供 `previewChoices` 和 `previewReview`。预览列表不返回整体修改后的文本。第二步必须传入应用单独保存的用户选项名。报告自带的 `selected` 供核对使用，不代表用户授权。

## 开发复核

```sh
python3 scripts/check-choices.py --editor ../choice-inputs.json
node scripts/check-choice-editor.mjs ../choice-inputs.json
```

[固定用例](../scripts/choice_cases.py)包含 18 份出现选项的程序，逐项核对 44 份改法及复编结果。另有 19 个不应出现选择菜单的输入、5 种错误参数。部分对照程序可以通过原有确定性建议解决。用例按功能设计，仅用于开发回归，不估计陌生题目的修复率。
