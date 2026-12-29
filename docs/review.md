# 修好一处以后，还有别的错误吗？

`reviewSource` 从本机 cjc 取得诊断，按同一份源码合并互不冲突的建议，在临时目录重新编译。下一轮只读取上轮副本的编译结果。默认最多 3 轮，合计最多 8 个编辑。整个过程不执行待查程序、不写回原件、不调用模型。

如果 `report.argument` 有值，请先展示 `prompt.question`，等用户确认再调用 `report.supply(当前原文, 用户输入)`。取消时保留原文。[看完整示例和支持范围](arguments.md)

## 先试一次

```sh
python3 scripts/build-cli.py --out ../cjdiag-bin
../cjdiag-bin/cjdiag --review --diff --demo
```

换成自己的文件时，把 `--demo` 换成路径。CLI 的退出码仍取决于**原程序**。示例原件有错，因此即使副本复编通过，退出码仍为 1。

| 看到的内容 | 可以做什么 |
| --- | --- |
| 第一轮更换标点 | 确认只换了冒号、圆括号和两端的引号。字符串里要打印的中文逗号和感叹号保留。 |
| 第二轮处理 `three` 和 `let` | 结合整数声明、后续的 `count += 1`，判断原意是否确实是可变计数器，初值为 3。 |
| 建议副本复编通过 | 核对差异后自行决定是否采用。请另行检查对给定输入的实际输出。 |

## 在仓颉项目里使用

按 [README](../README.md) 添加依赖。以下代码来自可独立构建的 [review 示例](../examples/review/src/main.cj)。

```cangjie
import cjdiag.compiler.*

main() {
    let source = "main() { let n： Int64 = three; println(n) }"
    let report = reviewSource(source)
    println(report.toText(diff: true))
    if (let Some(copy) <- report.verifiedCopy(source)) {
        println(copy)
    }
}
```

在编辑器里，传给 `verifiedCopy` 的参数应该是**用户现在看到的全文**。调用方还应核对文档 ID、版本和请求号，撤销或切换文件后丢弃旧结果。只有 `verified` 且全文逐字一致时才能取出候选。所有其他情况返回 `None`。想限制工作量可用 `reviewSource(source, maxRounds: 1)`，允许 1 至 3。启动失败、超时、无效数值和输入等异常由调用者处理。

- `original` 与 `last` 分别是初次与最后一次的 `Analysis`。没有复编时，两者指向同一次分析。
- `rounds` 中的每项包含 `plan`、`result` 与 `preview()`。第 2 轮的行号属于第 1 轮完成后的副本。不能把几轮的位置一起应用到原文件。
- `applied` 是临时副本中试改的独立编辑总数。重复建议合并计一次。相交或同一点的不同插入会让整轮停下。
- `toText()` 给出摘要，`toText(diff: true)` 另列完整受影响行。只在本地显示含源码的差异。

## 停止时怎么处理

| state | 含义 |
| --- | --- |
| `already_passed` | 原件已编译通过。没有改动。 |
| `verified` | 至少一轮修改后，最后一份副本编译通过。仍须人工核对意图。 |
| `needs_input` | 没有可安全继续的建议。例如 `println（three）` 改好括号后，要由作者判断是数字、文字还是变量。看 `last.primary`。若 `choices` 有内容，可[选择一项复编](choices.md)。 |
| `overlap`、`stale`、`cycle` | 修改冲突、源码不符或回到已经检查过的版本。 |
| `round_limit`、`limit_exceeded`、`too_large` | 达到轮数、总编辑数或 64 KiB 大小限制。请分步核对。 |
| `incomplete`、`tool_error` | 编译器输出不完整或状态无法确认。检查 SDK 后再试。 |

## 接入其他编辑器

`--review --json` 与 `report.toJson()` 输出相同结构。与单轮 `--verify-all` 的结果分开解析。识别 `schemaVersion: 1`、`mode: "review"` 和 `executed: false`。属性包括 `original`、`state`、`maxRounds`、`appliedCount` 和 `rounds`。各轮的 `appliedCount` 描述该轮编辑数，`verification` 是改后分析。完整源码不在结果中，诊断和局部片段仍可能敏感。

浏览器和 Node 可以用 [previewReview](../adapters/README.md) 逐轮还原已通过的副本。固定用例的独立复编、冲突、越界和过期检查如下。

```sh
python3 scripts/check-review.py --editor ../review-inputs.json
node scripts/check-review-editor.mjs ../review-inputs.json
```

请使用新的输出文件名。检查只读开发者手写样例并编译，得到的数量用于软件回归检查。它们不能衡量模型修复率、学生使用效果或新项目上的准确率。只处理自己信任的单文件，临时目录不提供沙箱隔离。

## 哪些用例需要复查下一轮

2026-12-29 用仓颉 SDK 1.0.5 在 Windows 上检查了 [54 个固定用例](../scripts/review_cases.py)。这批用例专门覆盖新规则、停止和拒绝条件。2 例原件通过。其余 52 例中，0.10.0 的 `--verify-all` 没有生成整批候选。0.11.0 的 `--verify-all` 有 21 例复编通过，8 例仍报错，23 例没有整批候选。0.11.0 的 `--review` 有 26 例复编通过。多完成的五例可以逐一对照。

| 用例名 | 改动顺序 |
| --- | --- |
| `two_stages` | 修正输入法标点，再处理计数器的初值和可变性 |
| `local_then_mutation` | 补局部声明的冒号，再处理下一行的累加 |
| `array_then_property` | 更正数组逗号和调用括号，再将 `size()` 改为属性 `size` |
| `identifier_offsets` | 中文变量名后改用英文冒号，再核对整数初值和文本拼接 |
| `three_stages` | 更正括号，补参数冒号，最后核对实参 `three` 是否应为整数 |

复核时按用例逐一将 `source` 原文以 UTF-8 字节传给各版本的 `--json --verify-all --stdin` 和新版的 `--json --review --stdin`。前者看 `verification.status`，后者看 `state`。这里仅比较这批已知缺口，不能据此估计一般程序上的提升比例。
