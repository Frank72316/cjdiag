# 给编辑器标出仓颉报错范围

`editorDiagnostics(source, file, result)` 生成一个文件的 [LSP 3.17 Diagnostic 数组](https://github.com/microsoft/language-server-protocol/blob/gh-pages/_specifications/lsp/3.17/types/diagnostic.md)。返回值是 JSON 字符串，可解析后放入 `textDocument/publishDiagnostics` 的 `params.diagnostics`。调用方负责 URI、文档版本和消息发送。此接口适用于使用 UTF-16 定位的客户端。

## 试一个带中文和 emoji 的类型错误

下面的 `raw` 保留了 Windows 上 cjc 1.0.5 对示例源码输出的关键字段。实际接入时，请传入 `cjc --diagnostic-format=json` 的原始 JSON 和对应进程的退出码。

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
    println(editorDiagnostics(source, "a.cj", result))
}
```

输出中的范围包含两侧引号，恰好选中 `"中😀"`。编译器返回的一基 UTF-8 字节列是 25 到 34，编辑器使用零基 UTF-16 列 24 到 29。[范围的右端点](https://github.com/microsoft/language-server-protocol/blob/gh-pages/_specifications/lsp/3.17/types/range.md)不包含在选区中。

```json
[
  {
    "range": {
      "start": { "line": 0, "character": 24 },
      "end": { "line": 0, "character": 29 }
    },
    "severity": 1,
    "code": "sema_mismatched_types",
    "source": "cjc",
    "message": "mismatched types\nexpected 'Int64', found 'Struct-String'"
  }
]
```

## 如何选择高亮区域

- `file` 必须非空并与诊断的 `Location.File` 完全相同。大小写、目录、斜杠均保留。请传入编译时同一份源码，并先在宿主程序中完成路径映射。
- 主位置必须在有效的字符边界上。文件不符或主位置无效时跳过这条诊断。
- 优先选取 `MainHint.Range` 的 `Begin` 到 `End`。允许跨行，要求两端都属于指定文件，位置有效且顺序正确。
- 缺少范围或范围无效时，仅标出主位置，起点与终点相同。例如 cjc 1.0.5 可对未声明的 `未知名字` 给出只跨一个字节的范围，终点落在汉字内部。此时返回零长度位置，避免误选其他字符。
- 编译器的 `error`、`warning`、`note` 分别映射到严重级别 1、2、3。提示尚未出现在消息中时，另起一行附加。跳过未知级别以及消息和提示均为空的记录。

空数组只表示该文件没有可展示的诊断。判断编译是否成功，请检查 `result.status`。当 `result.parseState` 为 `partial` 或 `invalid` 时，宿主程序应提示用户检查原始输出。

## 直接使用范围

复用 [SourceIndex](positions.md) 可以同时获取编辑器坐标和原始字节偏移。以下代码承接上面的 `source` 和 `result`。

```cangjie
let index = SourceIndex(source)
for (d in result.diagnostics) {
    if (let Some(span) <- diagnosticRange(index, "a.cj", d)) {
        if (span.fromHint) {
            println(source[span.start.byteOffset..span.end.byteOffset])
        }
    }
}
let payload = editorDiagnostics(index, "a.cj", result)
```

`diagnosticRange` 返回 `?SourceRange`。其中 `start` 和 `end` 均为 `SourcePosition`，`fromHint` 说明本次是否采用编译器提供的范围。源码变更后需重建索引并重新编译。

[查看跨行、错文件、无效范围和消息转义测试](../src/editor_test.cj)

## 在编辑器里提供可选的快速修复

`editorCodeActions(source, view, uri, version)` 返回 [CodeAction](https://github.com/microsoft/language-server-protocol/blob/gh-pages/_specifications/lsp/3.17/language/codeAction.md) 数组的 JSON 字符串。独立示例在 [examples/editor](../examples/editor)。在该目录运行 `cjpm run`，会先看到把 `three` 换成 `3` 的建议，然后看到文档改变后返回的 `[]`。

```cangjie
let view = diagnose(source, "input.cj", raw, exitCode)
let proposals = editorCodeActions(source, view, "file:///project/main.cj", 7)
```

接入方应保存编译时的原文、它对应的已打开文档 URI 和版本号，并在用户请求的位置过滤操作。上例中的 `input.cj` 是编译器报告的临时文件名，URI 由宿主提供。库不从报错或文件名猜测原始工作区。请将路径正确编码成 URI，例如空格写成 `%20`。仅支持非空的 `file:///` 本地地址，版本号限定为 0 到 2147483647。调用方仍须验证 URI 指向同一文档。

每条 `quickfix` 包含一个 [WorkspaceEdit](https://github.com/microsoft/language-server-protocol/blob/gh-pages/_specifications/lsp/3.17/types/workspaceEdit.md)，其中 `documentChanges` 有一个带版本的 [TextDocumentEdit](https://github.com/microsoft/language-server-protocol/blob/gh-pages/_specifications/lsp/3.17/types/textDocumentEdit.md)。范围使用 UTF-16，插入的起止位置相同。操作只包含文本修改，不包含命令。相同改动只列一次。诊断不完整、没有建议、传入不同正文时返回空数组。

客户端需支持上述格式，并在应用前复核版本和源码。选择一条后应重新编译。若要一起试改多处，请先调用[修改计划](plan.md)检查冲突。该示例演示如何产生数据，未包含语言服务器或编辑器扩展。

## 由用户明确选择

`editorChoiceActions(source, view, uri, version)` 只提供可选意图。它与普通的 `editorCodeActions` 分开，返回的每个选项只包含一项带文件版本的编辑，不标记首选。不要执行全部修复或默认选中第一项。使用者应能随时取消。例如 `println(three)` 可显示数字或显示单词，也可以回去检查变量声明。[可运行的选择示例](choices.md)
