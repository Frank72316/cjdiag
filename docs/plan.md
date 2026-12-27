# 预览同一次编译给出的多处修改

有两行分别写成 `let n: Int64 = three` 和 `let done: Bool = False` 时，可以一起预览 `3`、`false`，再编译一份副本。单条建议依然可以单独查看。命令行用户运行 `cjdiag --verify-all main.cj` 即可检查，[用法见 CLI](../examples/cli/README.md)。

## 在项目里调用

```cangjie
import cjdiag.*

func preview(source: String, raw: String, exitCode: Int64): Unit {
    let view = diagnose(source, "input.cj", raw, exitCode)
    let plan = planRepairs(view, source)
    println(plan.state)
    for (edit in plan.edits) {
        println(edit.start.line.toString() + "  " + edit.before + " → " + edit.after)
    }
    // 向使用者展示整份候选。保存与编译由接入方决定。
    if (let Some(candidate) <- plan.applyTo(source)) {
        println(candidate)
    }
}
```

`errors` 是这一文件中的错误数。`covered` 是获得改法的错误数。`edits.size` 是去重后的修改数。两次引用 `ArrayList` 可能只需插入一条导入语句。没有改法的错误仍然保留。三项数字都不能直接表示修复成功。

## 什么时候生成候选

| `state` | 接入方可以怎么做 |
| --- | --- |
| `ready` | 逐项展示改动，在相同源码上调用 `applyTo`，得到内存中的新字符串 |
| `none` | 没有可以组合的建议，继续查看原始诊断或解释 |
| `overlap` | 两处范围相交，或插入点落在另一改动的边界或内部。分开核对并重新编译 |
| `stale` | 建议对应的源码已变化。放弃这批改动，重新编译现有源码 |
| `incomplete` | 编译工具异常或诊断不完整。先检查输入与编译环境 |
| `limit_exceeded` | 去重后多于 8 处。分步处理 |
| `too_large` | 原文或合成候选超过 64 KiB。缩小程序后再检查 |

只有 `ready` 返回非空修改列表。`plan.edits` 每次返回数组副本，并按**原始**字节位置排序。相同位置、原文和替换内容才合并。两种集合需要插入到同一位置时会返回 `overlap`。调用 `applyTo` 时，如果正文有任何变化，包括换行和其他位置的空白，将返回 `None`。

建议只根据本次编译生成。重新编译的结果可能出现下一条错误，调用方要把结果与原文分开显示。编译通过后还应根据程序用途检查输出。`planRepairs` 本身只在内存中计算计划。可参考[计划测试](../src/plan_test.cj)与[单文件复编接口](compiler.md)。

## 按原行查看修改

```cangjie
let plan = planRepairs(view, source)
for (row in plan.preview(source)) {
    println(row.toText())
}
```

`RepairPlan.preview` 将同一行的编辑合并成一条 `LineChange`，按原行号排序。只看一处时使用 `EditSuggestion.preview(source)`。原文件有任何变化，或计划不可用，返回空数组。`line` 按原文件从 1 开始计数。`before` 和 `after` 包含修改涉及的完整行，不包括原行结尾的换行符。新增导入时 `after` 内部可能新增一行。对照行可能含有敏感信息，请只在用户需要的界面上显示。

`toText()` 为终端替换控制字符。请用 `applyTo` 生成准确的源码副本，不要用终端文本回写。命令行示例为 `cjdiag --diff --verify-all main.cj`。
