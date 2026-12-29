# cjdiag

[GitCode 主仓库](https://gitcode.com/A72316/cjdiag) · [GitHub 同步副本](https://github.com/Frank72316/cjdiag) · [参与贡献](CONTRIBUTING.md) · [MIT](LICENSE)

把一次仓颉编译的报错转成中文解释、源码位置和相关 API 声明。可用于编辑器、课程平台和 CI。只依赖仓颉标准库，运行时不联网，不需要 Doctor 服务或 API Key。

**平时用 VS Code？** [离线扩展](adapters/vscode/README.md)可以直接检查当前 `.cj` 文件，包括未保存的内容。安装 Windows x64 VSIX 后，在命令面板选「cjdiag: 打开示例并检查」，就能选改法、看差异、打开新副本。扩展是可选的库使用示例。[从源码打包与复验](docs/vscode.md)

**第一次用，先看一次完整修复。** 准备仓颉 SDK 1.0.5 和 Python 3.9+，在仓库根目录运行下列命令。Windows 可将 `python3` 换成 `py -3`。

```sh
python3 scripts/build-cli.py --out ../cjdiag-bin
../cjdiag-bin/cjdiag --review --diff --demo
```

第一轮修复全角标点，保留引号内的中文。再编译后，第二轮把 `let count: Int64 = three` 试改成 `var count: Int64 = 3`，让下一行的累加可以编译。最后会显示建议副本是否通过。把 `--demo` 换成自己的 `.cj` 文件路径即可检查其他代码。工具只编译可信单文件，不覆盖原件、不运行程序。演示原件有错，退出码为 1。[命令行用法](examples/cli/README.md) · [在项目中调用逐轮复查](docs/review.md)

**看到“找不到 three”，接着怎么做？** 如果代码是 `println(three)`，`--review` 会同时列出输出数字 3 和显示单词 three 的写法。运行 `cjdiag --review --ask --diff word.cj`，输入 `1` 选数字或 `2` 选单词，回车保留原文。如果想读变量，就保留原文，手动检查声明。[看选择示例、数组越界和条件判断](docs/choices.md)

**函数少传了一个参数？** 运行 `cjdiag --review --ask --diff add.cj`。核对声明后填入 `3`，看 `add(2)` 变成 `add(2, 3)`，再确认复编结果。[试一次补参数](docs/arguments.md)

**一个程序拆成了多个文件？** 用 [`checkTogether([entry, math])`](docs/together.md) 一起编译，错误会标明来自哪个文件。调用 `add(2)` 时少传一个参数，还能从入口文件定位到另一份文件的候选声明。每次 2 到 8 份文件，共用一个 `main()`。命令行可以用 `cjdiag-batch --together entry.cj math.cj`。

**要在自己的仓颉工程里查错？** 下面用 `cjdiag.compiler` 直接检查一段源码。已经有编译器 JSON 时，只需 `import cjdiag.*` 做[纯解析](docs/quickstart.md)，这条路径不会启动编译器。

**想一次检查几份练习？** [批量检查示例](examples/batch)接收 1 至 8 份独立的 `.cj` 程序。按顺序显示每份的首条错误和下一步。遇到 `three` 会区分整数赋值、打印单词和引用变量。少传参数时可对照声明行和参数类型。也可以只输出不含文件名、源码与提示内容的 JSON。用 `python3 scripts/make-batch.py ../cjdiag-batch.zip` 可从本仓库生成不需要联网的独立工程。用户解压后只需仓颉 SDK，不必再安装 Python 或 Git。

## 第一次用，从空项目开始

需要仓颉 SDK 1.0.5。先在空目录执行 `cjpm init --name firstlook`。如果已有仓颉项目，跳过初始化。Windows 建议使用 `D:\cj\firstlook` 这样的英文路径。

**第一步，添加一行依赖。** 打开 `cjpm.toml`，找到已有的 `[dependencies]`，把下面一行放在它下方。仅当文件里没有这个区段时才新增区段标题。

```toml
cjdiag = { git = "https://gitcode.com/A72316/cjdiag.git", tag = "v0.14.0" }
```

首次使用 Git 地址需要联网。若下载中断后提示缓存中缺少 `cjpm.toml`，可改用本地依赖，不必清空整套缓存。完全离线时，解压本仓库到项目的同级目录 `cjdiag`，将上面那一行换成 `cjdiag = { path = "../cjdiag" }`。

**第二步，传入一段你信任的源码。** 保留新工程 `src/main.cj` 里的 `package firstlook`，其余内容换成下面这段。这个例子会调用本机仓颉编译器。只分析单文件，不执行被检查的程序。

```cangjie
import cjdiag.compiler.*

main() {
    let code = "main() { let count: Int64 = three; println(count) }"
    let report = checkSource(code, verify: true)
    println(report.original.toText())
    if (let Some(next) <- report.verified) {
        println("建议副本  " + report.proposedSource.getOrThrow())
        println("复编结果  " + next.result.status)
    }
}
```

**第三步，执行 `cjpm run`。** 下面前五行说明原程序的错误，最后两行给出工具检查过的副本和复编状态。

```text
编译未通过。
第 1 行  错误  把数字写成了未声明的名字
three 在这里会被当作变量名，而 count 需要 Int64 整数。如果你想表示数字 3，可以直接写 3。
建议修改  three → 3
请确认意图后修改副本，再编译并检查输出。
建议副本  main() { let count: Int64 = 3; println(count) }
复编结果  compile_passed
```

`checkSource(code)` 默认只编译原文。加 `verify: true` 时，最多额外编译一份建议副本。仍有错误、没找到唯一改法或编译器本身出错时，请[区分这些状态](docs/compiler.md)。不改写原文件，不会把编译通过视为输出正确。

如果你把 `"three"` 的引号删掉，编译器会把 `three` 视作变量。这个库还会核对整数声明，并提示可改成 `3`。[查看可确认的修改、放弃条件和 188 例回归检查](docs/clues.md)。

## 已有编译器输出时

在纯解析模式下，使用 `let view = diagnose(source, "input.cj", raw, exitCode)`。传入编译时的原始源码、与 `Location.File` 完全相同的文件名、`cjc --diagnostic-format=json` 的标准错误文本和实际退出码。库只读这些输入，既不启动编译器，也不执行被诊断的代码。[如何采集这四个输入](docs/quickstart.md)

| 需要的结果 | 调用 |
| --- | --- |
| 给人看的中文说明 | `view.toText()` |
| 对接网站或脚本的结构化结果 | [`view.toJson()`](docs/feedback.md) |
| 同一文件中可核对的声明或表达式 | [每个 issue 的 clues](docs/clues.md) |
| 修改前后、位置与过期检查 | [`issue.suggestion` 和 `edit.applyTo(source)`](docs/clues.md) |
| 多轮修复与复编记录 | [`reviewSource(code)` 和 `report.verifiedCopy(code)`](docs/review.md) |
| 等待使用者选择意图，选定后在原有轮数内复编 | [`report.choices` 和 `report.choose(source, kind)`](docs/choices.md) |
| 同一快照多处修改的预览与冲突检查 | [`planRepairs(view, source)`](docs/plan.md) |
| 一次编译中的多个文件与跨文件位置 | [`diagnoseTogether(units, raw, exitCode)`](docs/together.md) |
| 第一条主要诊断 | `view.primary` |
| 编辑器高亮范围 | `view.editorJson` |
| 编辑器里可选的快速修复 | [`editorCodeActions(source, view, uri, version)`](docs/editor.md) |
| 对象类型、命中理由和候选声明 | `view.signatures.evidence` |
| 整次编译的状态和原始主诊断字段 | `view.result` |

## 项目里的十二个独立示例

从仓库根目录进入下列任一目录后运行 `cjpm run`。Windows 目录含中文时可以在根目录运行 `./scripts/check.ps1`，脚本会在临时目录构建和检查全部示例。

| 目录 | 用途 |
| --- | --- |
| [batch](examples/batch) | 逐份检查独立程序，或将同一程序的多个文件一起编译，输出中文提示或匿名 JSON |
| [arguments](examples/arguments) | 少传参数时确认顺序，填入最后一个值，复编副本，保留原文 |
| [decisions](examples/decisions) | 明确要显示英文单词，选择后复编，拒绝在已改过的正文上沿用旧结果 |
| [review](examples/review) | 多轮检查、逐行差异和编译通过后的候选副本，拒绝过期内容 |
| [cli](examples/cli) | 检查自己的单个 `.cj` 文件，可选重新编译建议副本，支持管道和 JSON |
| [editor](examples/editor) | 输出带文档版本的快速修复，文档改动后停用旧建议 |
| [singlefile](examples/singlefile) | 上面的示例，直接检查源码并复编建议 |
| [firstlook](examples/firstlook) | 传入已有 JSON，单独解释 `"three"` 引发的类型错误 |
| [quickstart](examples/quickstart) | 加载随包的真实诊断，区分数组和列表的同名 `slice` 方法 |
| [inspect](examples/inspect) | 解析用户提供的编译器 JSON，显示源文件行列 |
| [lookup](examples/lookup) | 接入自定义签名目录，对比开关对象类型约束后的排序 |
| [export](examples/export) | 输出静态分析工具可以读取的 SARIF 报告 |

## 怎么判断编译状态

`parseDiagnostics(raw, exitCode)` 可独立调用。也可以读取 `view.result.status`。

- `compile_passed` 表示退出码与编译成功一致。仍需另行验证程序输出。
- `compile_failed` 表示退出码为 1 且编译器报告错误。若 `parseState == "partial"`，有诊断缺失或字段不完整。
- `tool_error` 表示数据损坏、编译器异常或状态不一致。空输出仅在退出码 0 时视作成功。
- `view.result.toJson()` 输出规范化的主诊断，不附带原始 JSON。消息和文件名可能含敏感信息，发布前须自行检查。

## 更多用法

- [默认附带的常见 API 签名](docs/starter.md)
- [UTF-8、UTF-16 与多行源码定位](docs/positions.md)
- [网页与编辑器接入示例](adapters/README.md)，用原始字符串预览一处修改，保留 BOM、中文和 CRLF
- [BM25 检索与自定义文档](docs/bm25.md)
- [40 类中文解释与可编译的小例子](docs/guidance.md)
- [编辑器诊断与 UTF-16 高亮范围](docs/editor.md)
- [导出 SARIF 2.1.0 报告](docs/sarif.md)及[转换程序](examples/export)
- [按签名、参数和对象类型选择 API](docs/signatures.md)及[独立示例](examples/lookup)
- [开发和验证记录](docs/cjdiag-progress.md)

对单次输入最多读取 1 MiB、65,536 个 JSON 节点、64 层嵌套。编译器协议按整数解析，浮点数、重复键、无效转义和尾随内容均会被拒绝。当前只解析单次 cjc 主诊断，不合并多次编译日志。未包含编译器、模型、运行沙箱或第三方文档全文。

## 开发

Windows 下运行 `./scripts/check.ps1`，在临时目录构建并运行示例，避开旧版 cjpm 的非 ASCII 路径问题。Linux 下运行 `cjpm build`、`cjpm test`，再到示例目录执行 `cjpm run`。持续集成下载并校验指定版本 SDK，测试过程不调用外部服务。

项目源自第 14 组 [Cangjie Code Doctor](https://gitcode.com/A72316/cangjie-code-doctor) 的诊断读取、文档检索和教学样例，已拆为独立的 CJPM 静态库。本仓库代码以 [MIT](LICENSE) 发布。该许可只覆盖本仓库提供的材料。
