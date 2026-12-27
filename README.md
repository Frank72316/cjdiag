# cjdiag

[GitCode 主仓库](https://gitcode.com/A72316/cjdiag) · [GitHub 同步副本](https://github.com/Frank72316/cjdiag) · [参与贡献](CONTRIBUTING.md) · [MIT](LICENSE)

用仓颉写的离线编译诊断库。把一次 `cjc --diagnostic-format=json` 的标准错误输出和退出码传给库，就能得到报错类型、文件、行列和下一步建议。适合 IDE 插件、代码检查工具和课程平台。仅依赖仓颉标准库，运行时不访问网络，不需要密钥或 Doctor 服务。

## 安装

使用仓颉 SDK 1.0.5。在使用方项目的 `cjpm.toml` 中加入以下依赖。首次从 GitCode 下载时需要联网。

```toml
[dependencies]
  cjdiag = { git = "https://gitcode.com/A72316/cjdiag.git", tag = "v0.4.0" }
```

完全离线时，解压源码并把依赖改成 `cjdiag = { path = "../cjdiag" }`。库只用仓颉标准库，无需下载模型或文档包。

## 用一次调用看懂报错

进入 [examples/quickstart](examples/quickstart) 执行 `cjpm run`。它读取一份随附的真实编译记录和对应源码。

```cangjie
import cjdiag.*
import std.fs.File

main() {
    let source = String.fromUtf8(File.readFrom("input.cj.txt"))
    let raw = String.fromUtf8(File.readFrom("slice.json"))
    // 示例编译的退出码是 1。接入实际编译时请传入真实退出码。
    let view = diagnose(source, "input.cj", raw, 1)
    if (let Some(issue) <- view.primary) {
        println(issue.advice.title)
        println(issue.advice.reason)
        println(issue.advice.action)
    }
    for (call in view.signatures.evidence) {
        for (hit in call.hits) { println(hit.declaration) }
    }
}
```

`scores.slice(1..3)` 为什么会报错？这里的 `scores` 是数组，编译器提示调用只给了一个参数。库会把报错定位到 `(1..3)`，展示数组方法的声明 `func slice(start: Int64, len: Int64): Array<T>`。另一个类型 `ArrayList` 的同名方法接受范围，不能把两者混用。

[接入自己的编译流程](docs/quickstart.md) · [只解析诊断 JSON](examples/inspect) · [自定义签名目录](examples/lookup)

## 怎么判断编译状态

`parseDiagnostics(raw, exitCode)` 可独立调用。也可以读取 `view.result.status`。

- `compile_passed` 表示退出码与编译成功一致。仍需另行验证程序输出。
- `compile_failed` 表示退出码为 1 且编译器报告错误。若 `parseState == "partial"`，有诊断缺失或字段不完整。
- `tool_error` 表示数据损坏、编译器异常或状态不一致。空输出仅在退出码 0 时视作成功。
- `toJson()` 输出规范化的主诊断，不附带原始 JSON。消息和文件名可能含敏感信息，发布前须自行检查。

## 更多用法

- [默认附带的常见 API 签名](docs/starter.md)
- [UTF-8、UTF-16 与多行源码定位](docs/positions.md)
- [BM25 检索与自定义文档](docs/bm25.md)
- [26 类中文解释与可编译的小例子](docs/guidance.md)
- [编辑器诊断与 UTF-16 高亮范围](docs/editor.md)
- [导出 SARIF 2.1.0 报告](docs/sarif.md)及[转换程序](examples/export)
- [按签名、参数和对象类型选择 API](docs/signatures.md)及[独立示例](examples/lookup)
- [开发和验证记录](docs/cjdiag-progress.md)

对单次输入最多读取 1 MiB、65,536 个 JSON 节点、64 层嵌套。编译器协议按整数解析，浮点数、重复键、无效转义和尾随内容均会被拒绝。当前只解析单次 cjc 主诊断，不合并多次编译日志。未包含编译器、模型、运行沙箱或第三方文档全文。

## 开发

Windows 下运行 `./scripts/check.ps1`，在临时目录构建并运行示例，避开旧版 cjpm 的非 ASCII 路径问题。Linux 下运行 `cjpm build`、`cjpm test`，再到示例目录执行 `cjpm run`。持续集成下载并校验指定版本 SDK，测试过程不调用外部服务。

项目源自第 14 组 [Cangjie Code Doctor](https://gitcode.com/A72316/cangjie-code-doctor) 的诊断读取、文档检索和教学样例，已拆为独立的 CJPM 静态库。本仓库代码以 [MIT](LICENSE) 发布。该许可只覆盖本仓库提供的材料。
