# 将单文件诊断交给 CI

`sarifReport(source, file, artifactPath, result)` 返回一份 [SARIF 2.1.0](https://docs.oasis-open.org/sarif/sarif/v2.1.0/os/sarif-v2.1.0-os.html) JSON 字符串。函数在内存中转换数据，不读写文件，不调用编译器，也不上传报告。CI 可以在转换成功后自行保存报告，并用编译状态决定任务是否通过。

## 示例

这里保留了 cjc 1.0.5 的类型错误及主要提示。实际接入时将 `raw` 和 `1` 替换为编译器的 JSON 输出与进程退出码。

```cangjie
import cjdiag.*

main() {
    let source = "main() { let x: Int64 = \"中😀\" }"
    let raw = "{\"Diags\":[{\"DiagKind\":\"sema_mismatched_types\",\"Severity\":\"error\"," +
        "\"Message\":\"mismatched types\",\"Location\":{\"File\":\"a.cj\",\"Line\":1,\"Column\":25}," +
        "\"MainHint\":{\"Content\":\"expected 'Int64', found 'Struct-String'\",\"Range\":{" +
        "\"Begin\":{\"File\":\"a.cj\",\"Line\":1,\"Column\":25}," +
        "\"End\":{\"File\":\"a.cj\",\"Line\":1,\"Column\":34}}}}],\"Num\":{\"Errors\":1}}"
    let result = parseDiagnostics(raw, 1)
    println(sarifReport(source, "a.cj", "src/示例 #1.cj", result))
}
```

编译器看到的文件名是 `a.cj`，仓库中的路径是 `src/示例 #1.cj`。报告的 `artifactLocation.uri` 为 `src/%E7%A4%BA%E4%BE%8B%20%231.cj`，相对基准 `%SRCROOT%` 表示仓库根目录。对应的 `region` 如下。

```json
{"startLine":1,"startColumn":25,"endLine":1,"endColumn":30}
```

编译器给出的 UTF-8 字节列区间为 `[25, 34)`。报告声明 `columnKind = utf16CodeUnits`，行和列都从 1 开始，结束位置不含在范围内。示例中的两个引号、一个汉字和一个 emoji 合计占 5 个 UTF-16 码元。

## 接入约定

| 输入 | 要求 |
| --- | --- |
| `source` | 使用编译时的源码快照，保留原始换行。只用于核对位置和转换坐标。 |
| `file` | 精确匹配编译器的 `Location.File`，包括路径、大小写和分隔符。 |
| `artifactPath` | 传入仓库内的原始相对路径。支持 `/` 和 `\`，分隔符统一为 `/`。空格、中文、`#`、`%` 等按 UTF-8 字节编码，请勿提前编码。 |
| `result` | 传入 `parseDiagnostics` 的返回值。只有完整的结果或成功编译产生的空输出可以导出。 |

- 规则以诊断代码为 ID，按首次出现顺序登记。缺失代码使用 `cjc.unknown`，新代码原样保留。严重级别保留 `error`、`warning`、`note`。
- [高亮范围](editor.md)采用同文件、位置有效且顺序正确的 `MainHint.Range`。缺失或无效时退回主位置，起点与终点相同。文件末尾换行后的插入点按 SARIF 第 3.30.2 节计入最后一行的换行符。
- 报告不附源码片段、编译命令或完整日志。诊断消息和提示仍可能引用标识符或字面量，对外分享前应检查内容。
- 路径检查在字符串层面完成。绝对路径、盘符、冒号、控制字符、空路径段以及以点或空格结尾的路径段会触发异常。实际文件与符号链接由宿主程序核对。

## 遇到异常

工具失败、输出截断、解析失败、当前文件的主位置无效，都会使函数抛出异常。其他文件的诊断会被跳过。如果所有诊断都属于其他文件，或者编译失败但当前文件没有可报告的错误，也会抛出异常。CI 应保留失败状态，并检查源码版本和文件映射，避免用空报告覆盖上次结果。

检查导出内容可使用 [OASIS 官方 JSON Schema](https://docs.oasis-open.org/sarif/sarif/v2.1.0/os/schemas/sarif-schema-2.1.0.json)。[仓颉测试](../src/sarif_test.cj) 覆盖路径、级别、坐标、规则和异常分支。

## 命令行示例

进入 [examples/export](../examples/export) 运行 `cjpm run`，查看随附数组切片错误的转换结果。需要重定向纯 JSON 时请先执行 `cjpm build`，再直接调用生成的可执行文件。示例使用 Linux 路径。

```sh
./target/release/bin/main ../inspect/input.cj.txt ../inspect/slice.json 1 input.cj src/input.cj
```

参数依次为源码路径、已保存的编译器输出、实际编译退出码、编译器报告的文件名、仓库相对路径。转换程序只读取前两个路径。转换成功返回 0，失败返回 2 并输出说明。请在确认转换成功后再保存标准输出，编译是否通过仍由原编译进程决定。
