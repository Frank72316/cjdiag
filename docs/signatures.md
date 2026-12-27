# 从编译错误找到正确的 API 声明

假设 `Row` 和 `Log` 都有 `cut` 方法，而 `Log` 还有两个重载。只搜 `cut` 会把三个声明混在一起。`SignatureIndex` 先看报错位置对应哪一次调用，再从函数参数 `记录: Log` 判断接收对象是 `Log`，最后用实参 `1..3` 的范围类型区分重载。

## 一个可运行的例子

下面用自定义 API 和一条模拟诊断演示排序。检索过程全在本地，源码只作为字符串读取。

```cangjie
import cjdiag.*

main() {
    let catalog = [
        ApiEntry("row-cut", "Row", "public func cut(span: Range<Int64>): Unit"),
        ApiEntry("log-index", "Log", "public func cut(at!: Int64): Unit"),
        ApiEntry("log-range", "Log", "public func cut(span: Range<Int64>): Unit")
    ]
    let index = SignatureIndex(catalog)
    let prefix = "func inspect(记录: Log) { 记录.cut("
    let source = prefix + "1..3) }"
    let d = Diagnostic("sema_mismatched_types", "error", "mismatched types",
        "", "main.cj", 1, prefix.size + 1)
    let baseline = ["row-cut", "log-index"]
    let ranked = index.rank(source, [d], baseline)
    println(ranked[0])     // log-range
    println(index.rank(source, [d], baseline, useOwner: false)[0])  // row-cut

    let report = index.explainRank(source, [d], baseline)
    for (call in report.evidence) {
        println(call.owner + "." + call.member)  // Log.cut
        for (hit in call.hits) {
            println(hit.id + "  " + hit.declaration)
        }
    }
}
```

`log-range` 没在原先的前两条里，仍能成为首条结果。索引会搜索整个签名目录。关闭 `useOwner` 后，两个范围重载同分，词法检索原本排在前面的 `row-cut` 优先。这个开关适合做对照实验。

## 接入自己的文档

1. 用 `ApiEntry(id, owner, declaration)` 表示一条声明。不同重载使用不同 ID。`owner` 填声明所属的外层类型名，如 `ArrayList`，`declaration` 填单条仓颉声明，去掉 Markdown 代码围栏。无需固定的文档格式或题库。
2. 把同一版本文档的词法检索结果按原顺序放入 `baseline`。使用 `Bm25Index.search` 时，取每一项的 `hit.document.id`。没有初排结果时可传 `Array<String>()`。
3. 按文件筛选诊断，传入与诊断对应的**原始源码**。`line` 和 `column` 都从 1 开始，列按 UTF-8 字节计算。定位复用 [SourceIndex](positions.md)，能处理中文、emoji、CRLF 和开头的 BOM。
4. 多次检索可复用 `SignatureIndex(catalog)`，每次调用 `index.rank(source, diagnostics, baseline)`。只用一次可直接调用 `rankApiSignatures(source, diagnostics, catalog, baseline)`。两种方式都返回最多三个文档 ID，请按实际长度读取。更新文档后重建签名索引。

## 如何排序

只处理严重级别为 `error` 且代码以 `sema_` 开头的诊断。对嵌套调用优先选覆盖错误位置的最内层调用。按成员名、调用种类、静态或实例成员及所属类型筛选。局部变量的类型来自可见的声明、简单初始化表达式或明确的函数返回类型。内层同名变量会遮蔽外层变量，即使无法确定新变量的类型。

| 可用线索 | 对重载分数的影响 |
| --- | --- |
| 形参与实参数量相差 1 个 | 每差 1 个扣 4 分 |
| 命名实参与同位置形参标签 | 一致加 4 分，不一致扣 2 分 |
| 同位置类型外层名称相同 | 加 3 分 |
| 形参是 `Collection`，实参是 `Array`、`ArrayList`、`HashSet` 或 `TreeSet` | 加 1 分 |
| 诊断提示 `missing argument prefix '名称:'`，声明含该命名参数 | 加 5 分 |

同分先看 `baseline` 前三条的顺序，再看目录顺序。多个调用各取一个首选，再逐轮补入其他重载和初排结果，按 ID 去重。没有可用证据时按原顺序返回 `baseline` 的前三条。

## 在界面里解释排序

`index.explainRank(source, diagnostics, baseline)` 与 `rank` 使用同一套排序逻辑，也接受 `useOwner: false`。返回的 `SignatureReport` 中，`ids` 是最终顺序。`mode` 为 `signature` 时，`evidence` 按诊断顺序列出命中的独立调用。同一调用重复报错只保留第一次。每个调用最多展示三个匹配候选，最终结果可能还包含补位的词法检索文档。

| 字段 | 解释 |
| --- | --- |
| `call.line`、`call.column` | 编译器报告的原始位置 |
| `call.owner`、`call.member`、`call.kind` | 推断的接收类型、成员名和调用种类。种类为 `func`、`prop` 或 `init` |
| `call.hits` | 该次调用的有序候选。`hit.id`、`hit.owner`、`hit.declaration` 可直接用于展示文档 ID、所属类型和原声明 |
| `hit.baselineRank` | 原排位 1 至 3。0 表示词法检索前三条未包含该声明 |
| `hit.score` | `arityScore`、`labelScore`、`typeScore`、`prefixScore` 四项之和，分别对应参数个数、显式标签、类型和缺失前缀提示 |

关闭类型约束后，`call.owner` 仍会记录能推断出的类型，未知时为空串。此时 `hit.owner` 可能与它不同。可通过 `report.useOwner` 区分两种模式。报告保留候选文档声明，不保存输入程序或诊断正文。

`mode` 为 `baseline` 时，`evidence` 为空。可根据 `fallbackReason` 解释原因。

| 原因 | 含义 |
| --- | --- |
| `empty_catalog` | 目录里没有可用声明 |
| `no_semantic_error` | 未提供语义错误 |
| `unsupported_source` | 扫描源码失败 |
| `no_call` | 位置无效、位于注释内或没有可对应的调用 |
| `unknown_owner` | 找到调用，但无法将接收类型对应到目录 |
| `no_matching_signature` | 已处理接收类型约束，仍没有名称、种类等条件相符的声明 |

多条诊断都未匹配时，报告说明其中走得最远的一步。有任何匹配时，`fallbackReason` 为空字符串。

## 使用边界

- 名称区分大小写。类型比较只看外层名称，`?T` 映射为 `Option`。不推导完整的泛型、继承、类型别名、链式成员返回值或跨文件绑定。同名但不同包的类型应由调用方预先区分。
- 支持普通函数、属性、常量与构造器。目录中空 ID、空所属类型、运算符及无法识别的声明会被跳过。同一 ID 只采用第一条可解析声明。
- 位置无效、接收对象未知或不在目录内时，默认跳过该次匹配。遇到括号不配对、括号嵌套超过 128 层、未闭合注释、宏或原始字符串等不支持的源码时，退回词法检索。
- 分数用于安排阅读顺序。候选声明可能与预期不符，修复后仍需要编译和测试。

[查看可复现的仓颉用例](../src/signature_test.cj)
