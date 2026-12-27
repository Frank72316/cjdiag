# cjdiag

[GitCode 主仓库](https://gitcode.com/A72316/cjdiag) · [GitHub 同步副本](https://github.com/Frank72316/cjdiag) · [参与贡献](CONTRIBUTING.md) · [MIT](LICENSE)

用仓颉写的离线编译诊断库。把一次 `cjc --diagnostic-format=json` 的标准错误输出和退出码传给库，就能得到报错类型、文件、行列和下一步建议。适合 IDE 插件、代码检查工具和课程平台。仅依赖仓颉标准库，运行时不访问网络，不需要密钥或 Doctor 服务。

## 安装

使用仓颉 SDK 1.0.5。下载本仓库并解压，在使用方项目的 `cjpm.toml` 里添加依赖。相对路径指向包含本库 `cjpm.toml` 的目录。

```toml
[dependencies]
  cjdiag = { path = "../cjdiag" }
```

## 从第一条报错开始

```cangjie
import cjdiag.*
import std.fs.File

main() {
    // 示范读取已知退出码为 1 的编译记录。实际使用时传入真实退出码。
    let raw = String.fromUtf8(File.readFrom("slice.json"))
    let result = parseDiagnostics(raw, 1)
    println(result.status)
    for (d in result.diagnostics) {
        println("${d.file}:${d.line}:${d.column}  ${d.message}")
        println(explainDiagnostic(d))
    }
}
```

[可直接运行的独立项目](examples/inspect)附有编译器原始 JSON 和示例源码。在该目录执行 `cjpm run`。数组调用 `scores.slice(1..3)` 的报错位于第 3 行第 30 字节，按 UTF-16 计的编辑器坐标为零基 (2, 29)。示例只读文件，不运行被诊断的程序。

- `compile_passed` 表示退出码与编译成功一致。仍需另行验证程序输出。
- `compile_failed` 表示退出码为 1 且编译器报告错误。若 `parseState == "partial"`，有诊断缺失或字段不完整。
- `tool_error` 表示数据损坏、编译器异常或状态不一致。空输出仅在退出码 0 时视作成功。
- `toJson()` 输出规范化的主诊断，不附带原始 JSON。消息和文件名可能含敏感信息，发布前须自行检查。

## 更多用法

- [UTF-8、UTF-16 与多行源码定位](docs/positions.md)
- [BM25 检索与自定义文档](docs/bm25.md)
- [26 类中文解释与可编译的小例子](docs/guidance.md)
- [编辑器诊断与 UTF-16 高亮范围](docs/editor.md)
- [按签名、参数和对象类型选择 API](docs/signatures.md)及[独立示例](examples/lookup)
- [开发和验证记录](docs/cjdiag-progress.md)

对单次输入最多读取 1 MiB、65,536 个 JSON 节点、64 层嵌套。编译器协议按整数解析，浮点数、重复键、无效转义和尾随内容均会被拒绝。当前只解析单次 cjc 主诊断，不合并多次编译日志。未包含编译器、模型、运行沙箱或第三方文档全文。

## 开发

Windows 下运行 `./scripts/check.ps1`，在临时目录构建并运行示例，避开旧版 cjpm 的非 ASCII 路径问题。Linux 下运行 `cjpm build`、`cjpm test`，再到示例目录执行 `cjpm run`。持续集成下载并校验指定版本 SDK，测试过程不调用外部服务。

项目源自第 14 组 [Cangjie Code Doctor](https://gitcode.com/A72316/cangjie-code-doctor) 的诊断读取、文档检索和教学样例，已拆为独立的 CJPM 静态库。本仓库代码以 [MIT](LICENSE) 发布。该许可只覆盖本仓库提供的材料。
