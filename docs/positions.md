# 把编译器报错定位到编辑器

仓颉编译器的 JSON 诊断按 UTF-8 字节报告列号，许多编辑器按 UTF-16 码元定位。遇到中文或 emoji，直接把列号减一会使下划线偏移。

在 Windows 上用 cjc 1.0.5 编译下面的样例，`--diagnostic-format=json` 把未声明的 `missingValue` 定位在第 2 行第 40 列。该行在标识符前有 39 个 UTF-8 字节，对应 29 个 UTF-16 码元。因此使用 UTF-16 坐标的编辑器应定位到零基的 `(1, 29)`。

```cangjie
main() {
    let 文本 = "😀中文"; let x = missingValue
}
```

## 双向转换

给同一份源码的多条诊断共用一个 `SourceIndex`。下面显式保留 CRLF，便于复现绝对偏移。

```cangjie
import cjdiag.*

main() {
    let line = "    let 文本 = \"😀中文\"; let x = missingValue"
    let source = "main() {\r\n" + line + "\r\n}"
    let index = SourceIndex(source)

    if (let Some(pos) <- index.locate(2, 40)) {
        println(pos.line - 1)       // 1
        println(pos.utf16Column)    // 29
        println(pos.byteOffset)     // 49
        println(pos.utf16Offset)    // 39
    }
    if (let Some(pos) <- index.fromUtf16(1, 29)) {
        println(pos.column)         // 40
    }
}
```

单次转换可以直接调用 `locate(source, 2, 40)` 或 `fromUtf16(source, 1, 29)`。所有转换都返回 `?SourcePosition`，无效位置返回 `None`。收到 `None` 时，先检查编辑器内容和编译时的源码是否一致，再决定是否重新编译。

| 索引方法 | 输入 | 结果中对应的字段 |
| --- | --- | --- |
| `locate(line, column)` | 从 1 开始的行和 UTF-8 字节列 | `line`、`column` |
| `fromUtf16(lineIndex, utf16Column)` | 从 0 开始的行和 UTF-16 码元列 | `line - 1`、`utf16Column` |
| `atByteOffset(offset)` | 从 0 开始的全文 UTF-8 字节偏移 | `byteOffset` |
| `atUtf16Offset(offset)` | 从 0 开始的全文 UTF-16 码元偏移 | `utf16Offset` |

`lineText` 返回该行文本，去掉换行符及文件开头的 BOM。索引的 `lineCount` 包含末尾换行产生的空行。

## 位置边界

- 允许光标位于行尾或文件末尾。空字符串只有一个合法位置，编译器坐标为 `(1, 1)`。
- LF 和 CRLF 都换行。CRLF 在绝对偏移中占两个单位，中间的位置无效。单独的 CR 与 cjc 1.0.5 保持一致，计入当前行。
- 文件开头的 UTF-8 BOM 不占编译器列号。编辑器 `range` 的第一行也从 BOM 后开始计列。[示例和复核方法](../adapters/README.md)覆盖零宽插入和保留 CRLF 的源码。若传入的字符串保留 BOM，首个有效位置的字节偏移为 3、UTF-16 偏移为 1。若读取时已去掉 BOM，两者都为 0。
- 超出范围、落在 UTF-8 多字节字符内部、落在 UTF-16 代理对内部均返回 `None`。制表符计一个码元，组合字符逐个码点计数。屏幕上的显示宽度取决于编辑器。
- 编辑源码后需为新文本重建索引。构建时顺序扫描一次，额外保存每行的两个起始偏移。按行列查询只扫描目标行，按绝对偏移查询先二分查找所在行。

[查看对应的仓颉单元测试](../src/position_test.cj)
