# 直接检查一段仓颉源码

从 0.9.0 起，只需要单文件源码就可以调用 `cjdiag.compiler.checkSource`。如果宿主已经取得 cjc JSON 和退出码，选 [`cjdiag.diagnose`](quickstart.md) 即可省去第二次采集。两条路径共用同一套定位、解释和建议规则。

如果多个文件共用一个入口，改用 [checkTogether](together.md)。分别编译入口和辅助文件容易出现找不到函数或缺少 main 的提示。

## 复制到新工程

按 [README](../README.md) 添加 CJPM 依赖，或直接构建 [singlefile](../examples/singlefile)。配置可信的仓颉 SDK 1.0.5，使 `CANGJIE_HOME` 指向 SDK 根目录并载入其环境。程序只依赖仓颉标准库。检查时不需要网络、模型、密钥、Node.js 或 Python。

```cangjie
import cjdiag.compiler.*

main() {
    let code = "func square(n: Int64): Int64 {n * n}\nmain(){println(square(three))}"
    try {
        let report = checkSource(code, verify: true)
        println(report.original.toText())
        if (let Some(proposal) <- report.proposedSource) {
            println(proposal)
        }
        if (let Some(recheck) <- report.verified) {
            println(recheck.toText())
        }
    } catch (_: IllegalArgumentException) {
        println("请检查输入大小、内容和复编选项。")
    } catch (_: Exception) {
        println("无法检查。请确认 SDK 版本、环境变量与临时目录的写入权限。")
    }
}
```

错误在第 2 行的 `three`，依据在第 1 行的 `n: Int64`。在能确定参数类型的情况下，建议副本把 `square(three)` 改成 `square(3)`。返回的编译结果只回答副本能否通过本次编译。它不会运行平方函数。

## 何时会再编译

| 调用 | 行为 |
| --- | --- |
| `checkSource(code)` | 只编译原文，仍可查看具体建议和类型依据 |
| `checkSource(code, verify: true)` | 用[合并计划](plan.md)去重并检查冲突，最多再编译一份副本 |
| `checkSource(code, verify: true, firstOnly: true)` | 只尝试第一条主要问题的建议。若它没有建议，不跳到其他问题 |

`CompilerReport.original` 总是说明原文。`verified` 和 `proposedSource` 分别保存复编分析和对应的源码副本。没有复编时二者都是 `None`。`applied` 统计副本实际应用的不同编辑数。`planState` 为 `not_requested`、`first`、`none` 或[计划状态](plan.md)。即使计划可执行，复编仍可能发现其他错误。

| 读到的状态 | 下一步 |
| --- | --- |
| `original.result.status == "compile_passed"` | 原文通过本次编译，查看警告，按需求另行验证输出 |
| `compile_failed` 且 `verified.isNone()` | 检查是否请求复编。阅读 `original.primary` 的 `action`、`clues` 和原始报错 |
| `verified` 里是 `compile_passed` | 显示差异，请用户核对含义再决定是否保存副本 |
| `verified` 里仍是 `compile_failed` | 在 `proposedSource` 中定位第二次诊断。不可把这个行列套回原文 |
| 任一次结果是 `tool_error` 或捕获异常 | 先修复编译环境或输入材料，不能计作程序本身出错 |

## 适用边界

- 用于自己信任的单个 UTF-8 仓颉程序。传源码字符串，不能传磁盘路径、编译参数或工程目录。临时文件名固定为 `input.cj`。项目依赖、包内相对路径和多文件构建请交给宿主，再用纯解析入口处理。
- 拒绝空白、NUL、超过 65,536 字节的源码，以及未请求复编却启用 `firstOnly` 的组合。拒绝的输入抛出 `IllegalArgumentException`。
- 每次检查先核对 SDK 版本。每次子进程等待上限为 45 秒。cjc 的错误条数上限设为 8。每个输出文件读回时限制 1 MiB。环境、超时、文件访问、版本或输出异常可能抛出异常。调用为同步操作，图形界面应在后台调度。
- 在临时目录调用配置好的 cjc，结束后清理。不覆盖用户路径，不递归自动改写，不运行编译产生的程序。临时目录和限额不能提供对外服务所需的安全隔离。处理陌生源码时，请由受控构建环境采集诊断，应用端只接收必要的信息。
- 报告中的变量名、诊断和源码副本可能含私人内容。分享前需检查，不建议把副本自动写入日志。

## 逐轮处理后续错误

`reviewSource(source)` 最多再编译 3 轮。每轮先在当前副本上合并建议，下一轮重新定位。只有最后编译通过并且原文仍一致时，`report.verifiedCopy(currentText)` 才返回候选。[独立示例与停止条件](review.md)。
