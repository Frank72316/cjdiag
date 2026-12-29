# 一个程序有多个 .cj 文件时

假设入口文件里调用 `add(2)`，函数定义放在另一份文件。单独编译入口会找不到 `add`。单独编译函数又会缺少 `main`。从 0.14.0 起，可以把属于同一个包的源文件一次交给 cjc，让它按完整调用关系诊断。

| 你的代码 | 调用方式 |
| --- | --- |
| 2 到 8 份互相调用的文件，共用一个 main | `checkTogether([entry, math])`，检查整个程序 |
| 每份练习都有自己的 main | 逐份调用 [checkSource](compiler.md) 或使用[批量示例](../examples/batch)的默认模式 |
| 已经拿到一次包含多个文件的 cjc JSON | `diagnoseTogether(units, raw, exitCode)`，只解析这份记录 |
| 跨包、依赖第三方库、依赖工程配置或需要构建脚本 | 在原工程构建。只传同一次 cjc 调用的源码和记录做纯解析 |

## 试一次从报错跳到声明

按[首页](../README.md)添加依赖，保留工程原来的 package 行，下面的字符串分别代表两份文件。只检查你信任的程序。

```cangjie
import cjdiag.compiler.*

main() {
    let entry = "main() {\n    println(add(2))\n}"
    let math = "func add(a: Int64, b: Int64): Int64 { a + b }"
    let report = checkTogether([entry, math])
    for (issue in report.issues) {
        if (let Some(p) <- issue.location) {
            println("文件 ${p.part} 第 ${p.position.line} 行  " + issue.reason)
        }
        for (ref in issue.references) {
            println("文件 ${ref.part} 第 ${ref.position.line} 行  " + ref.position.lineText)
        }
    }
    // 本例的题意是计算 2 + 3。由调用者确认第二个值后，再一起编译副本。
    let revised = "main() {\n    println(add(2, 3))\n}"
    println(checkTogether([revised, math]).result.status)
}
```

用仓颉 SDK 1.0.5 运行这个示例时，可以看到

```text
文件 1 第 2 行  这里需要 2 个参数，实际传入了 1 个。
文件 2 第 1 行  func add(a: Int64, b: Int64): Int64 { a + b }
compile_passed
```

`checkTogether` 在临时目录按顺序写入 `part1.cj`、`part2.cj` 等固定名称，只传给已配置的 SDK。每份最多 64 KiB，使用 UTF-8，内容不能为空或包含 NUL。调用方没有传路径、选项和构建脚本的入口。工具核对 SDK、编译结果和副本后清理目录。它不会运行程序、保存改动或为缺失的参数猜一个值。确认编译通过后仍要自行核对输出。此功能不提供运行不可信源码的沙箱。

## 已有工程编译记录时

```cangjie
import cjdiag.*

func inspect(entry: String, math: String, raw: String, exitCode: Int64): Unit {
    let files = [SourceUnit("src/main.cj", entry), SourceUnit("src/math.cj", math)]
    let report = diagnoseTogether(files, raw, exitCode)
    println(report.toJson())
}
```

`SourceUnit` 中的名称必须与 JSON 中的 `Location.File` 或范围中的 `File` 完全相同。库只读取传入的数据，不会打开这些文件。输入顺序决定编号。若编译器用绝对路径，调用者也要用相同的字符串。需要自行保证记录和源码来自同一快照。库会拒绝同名条目。不同目录的同名文件不会按文件名末尾猜测匹配。

- `result.status` 是整组唯一的编译状态。某个文件没有收到诊断，不能据此认为它可以独立编译。退出码、解析状态和完整主诊断在 `result`。
- `issues` 保留前 64 条，`truncated` 表示视图截短。若编译器本身省略了诊断，`parseState` 为 `partial`。此时不建立跨文件跳转。异常、损坏或退出码不一致时按 `tool_error` 处理。
- 每项的 `location` 对应主位置。文件序号、行和 UTF-8 字节列从 1 开始。给编辑器用的 `utf16Column` 从 0 开始。位置无法核对时为 `None`。
- `references` 仅保留同一条诊断中指向其他文件、起止位置都能核实的附加信息。角色包括候选声明 `candidate`、声明冲突 `conflict`、包声明 `package` 和其他相关位置 `related`。它可能为空，也可能有多个候选。不会扫描同名标识符来推断引用。
- 默认 `toJson()` 只含版本、状态、数量、级别和定位信息。仅在本地需要看详细内容时用 `toJson(includeText: true)`。详细提示、源码行和编译器原文可能包含私有内容，请勿当作匿名统计发布。
