# 少传一个参数，怎样让使用者自己填值

想算 2 + 3，写完函数却只传了第一个数。把下面的内容保存为 `add.cj`。

```cj
func add(a: Int64, b: Int64): Int64 { a + b }
main() { println(add(2)) }
```

## 先在命令行试一次

按[首页](../README.md)构建命令行后，在仓库根目录运行以下命令。

```sh
../cjdiag-bin/cjdiag --review --ask --diff add.cj
```

1. 看到「若前面的实参顺序正确，add 的第 2 个参数 b（Int64）要填什么？」时，先确认 `2` 是第一个加数。若缺的是第一个，直接回车退出，手动调整顺序。
2. 输入 `3` 并回车。在变化中核对 `add(2)` 变成 `add(2, 3)`。重新检查时也可输入 `0`，这会生成 `add(2, 0)`。
3. 复编通过只表示新副本能编译。这两种填法都能编译，只有前一种满足「算出 5」的目标。确认后再把改动用到自己的文件并运行，核对输出。

工具不会运行待查程序或覆盖文件。返回值反映原文的编译状态，因此这个例子仍返回 1。没有提供值、输入不合要求或等待期间改动文件时，不会应用改法。

## 在仓颉工程里接入

进入 [examples/arguments](../examples/arguments) 运行 `cjpm run`，即可在本机安装的仓颉 SDK 1.0.5 上查看完整示例。应用层只需要保留检查时的原文，把使用者实际确认的值传给 `supply`。

```cangjie
import cjdiag.compiler.*

main() {
    let source = "func add(a: Int64, b: Int64): Int64 { a + b }\nmain() { println(add(2)) }"
    let report = reviewSource(source)
    if (let Some(prompt) <- report.argument) {
        println(prompt.question)
        // 这里用题目给出的 3 演示。集成时从输入框取得用户确认的值。
        if (let Some(checked) <- report.supply(source, "3")) {
            if (let Some(copy) <- checked.verifiedCopy(source)) {
                println(copy)
            }
        }
    }
}
```

这个示例会显示以下结果。

```text
若前面的实参顺序正确，add 的第 2 个参数 b（Int64）要填什么？
func add(a: Int64, b: Int64): Int64 { a + b }
main() { println(add(2, 3)) }
```

`supply` 和 `verifiedCopy` 的第一个参数都应传**当前编辑框的完整原文**。原文有变化就重新检查。填写前已经修过全角标点时，库会把用户输入加到最新临时副本，最终一起核对。已达 3 轮或 8 处编辑的默认上限时需另行检查。

已有编译器诊断的程序可读 `issue.argument`。在该次诊断对应的源码上，`prompt.propose(source, value)` 只产生一项插入建议，`planArgument(prompt, source, value)` 只产生计划。它们都不编译。网页或编辑器可参考[适配器](../adapters/README.md)。

## 什么情况会提问

只处理同文件中能核对到唯一普通顶层函数、少一个位置参数、调用括号在同一行、已有值和前面形参的简单类型一致的情况。参数表最多八项。函数名、编译器候选声明、参数数量、类型、诊断范围都要对上。即使两个参数类型相同，编译器也无法判断缺的是哪一个，必须由使用者确认顺序。

| 参数类型 | 可以输入 | 需要手动写进代码 |
| --- | --- | --- |
| Int8 至 Int64、UInt8 至 UInt64 | 对应范围内的十进制整数，如 `0` 或有符号的 `-6` | 表达式、变量、类型后缀、前导零 |
| Bool | `true` 或 `false` | 条件表达式 |
| String | 不带双引号的普通单行文字，最多 96 个 UTF-8 字节 | 空字符串、带引号、转义、插值或首尾空格的内容 |

出现重载、导入、复杂表达式、多个错误、参数过多或少传多个参数时，先看原始诊断并自行调整。不会把一个猜测作为自动修复交给编辑器。
