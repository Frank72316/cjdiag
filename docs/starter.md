# 用基础目录定位常用 API

`starterCatalog()` 返回 43 条仓颉 SDK 1.0.5 的紧凑签名，可以直接传入 `SignatureIndex`。它只包含接口事实和文档 ID，无需下载文档。每次调用都返回新的数组，修改其中的条目不会影响其他调用方。

## 为什么两个 `slice` 会给出不同提示

下面的程序把两种切片写法用反了。`Array` 的 `slice` 需要起点和长度，`ArrayList` 的 `slice` 需要一个范围。检索器根据报错位置和对象类型区分这两个同名方法。

```cangjie
import cjdiag.*

main() {
    let source = "import std.collection.ArrayList\n\nmain() {\n" +
        "    let 数组 = [8, 5, 3, 2]\n    let 列表 = ArrayList<Int64>(数组)\n" +
        "    println(数组.slice(1..3))\n    println(列表.slice(1, 2))\n}\n"

    // 用 cjc 1.0.5 在该源码上报出的行、列和错误类型复现检索。
    let code = "sema_wrong_number_of_arguments"
    let first = Diagnostic(code, "error", "", "", "slice_bad.cj", 6, 25)
    let second = Diagnostic(code, "error", "", "", "slice_bad.cj", 7, 25)
    let index = SignatureIndex(starterCatalog())
    let report = index.explainRank(source, [first, second], [])
    for (call in report.evidence) {
        let best = call.hits[0]
        println(best.id + "  " + best.declaration)
    }
}
```

运行示例会打印两条提示。

```text
Array.slice  func slice(start: Int64, len: Int64): Array<T>
ArrayList.slice  func slice(range: Range<Int64>): ArrayList<T>
```

若要取下标 1、2 两个元素，分别写 `数组.slice(1, 2)` 和 `列表.slice(1..3)`。示例仅对源码字符串做检索。接入真实编译器时，使用 `parseDiagnostics(raw, exitCode).diagnostics` 中与当前文件相符的诊断替换 `[first, second]`。列号按 UTF-8 字节计，中文标识符会影响列号。

## 目录范围

完整 ID 由类型名、点号和下表中的后缀组成。例如 `ArrayList.add.at` 表示按下标插入一个元素，`ArrayList.add.allAt` 表示按下标插入一组元素。后缀只区分文档条目，调用时仍写 `列表.add(7, at: 0)`。

| 类型 | 条数 | ID 后缀 |
| --- | ---: | --- |
| `Array` | 8 | `first`、`last`、`get`、`slice`、`splitAt`、`concat`、`copyTo`、`copyTo.range` |
| `String` | 9 | `size`、`contains`、`indexOf.byte`、`indexOf.byteFrom`、`indexOf.text`、`indexOf.textFrom`、`split`、`split.limit`、`join` |
| `ArrayList` | 9 | `size`、`get`、`slice`、`add`、`add.all`、`add.at`、`add.allAt`、`remove.at`、`remove.range` |
| `HashMap` | 8 | `size`、`get`、`add`、`add.all`、`contains`、`contains.all`、`remove`、`remove.all` |
| `HashSet` | 8 | `size`、`add`、`add.all`、`contains`、`contains.all`、`remove`、`remove.all`、`retain` |

## 边界与扩充

- 目录只覆盖表中列出的属性、方法和重载，不含构造器或完整标准库文档。其他 SDK 版本请先核对签名。
- `SignatureIndex` 按调用形状和类型线索推荐阅读顺序。默认参数、泛型约束和复杂表达式都可能影响排序。没有可用证据时会退回调用方提供的初排结果，初排为空时可能返回空数组。
- 需要补充项目自己的类型时，把 `starterCatalog()` 的条目和自定义 `ApiEntry` 合入一个数组，给每个重载分配唯一 ID，再新建索引。详见[签名排序和回退原因](signatures.md)。

[查看对应测试](../src/starter_test.cj)
