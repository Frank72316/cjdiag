# 从编译报错到一处可确认的修改

例如 `let count: Int64 = three`。编译器看到的是未声明的名字。库还会检查报错位置、完整标识符、左侧类型和右侧表达式。如果本意是数字三，建议把 `three` 改为 `3`。若它本来是变量，应核对声明和作用域。工具不替使用者决定程序意图。

## 在仓颉项目中取出建议

```cangjie
import cjdiag.*

func review(source: String, stderr: String, exitCode: Int64): Unit {
    let report = diagnose(source, "input.cj", stderr, exitCode)
    println(report.toText())
    if (let Some(issue) <- report.primary) {
        for (clue in issue.clues) {
            println(clue.start.line.toString() + "  " + clue.detail)
        }
        if (let Some(change) <- issue.suggestion) {
            println(change.before + " → " + change.after)
            // 这里只在内存预览。调用方应让用户核对后再保存副本。
            if (let Some(preview) <- change.applyTo(source)) {
                println(preview)
            }
        }
    }
}
```

`applyTo` 对照产生建议时的完整字符串。换行、注释或其他行变化都会返回 `None`，需要重新编译获取当前诊断。一次只应用一处建议。原文件不会被库改写。不要合并多条基于旧版本的选区。采集时就要把源码和该次编译的输出配对，库无法从任意 JSON 证明来源。

## 哪些情况会给改法

| 本地证据 | 可供核对的改法 | 何时放弃 |
| --- | --- | --- |
| 显式整数声明，右侧为独立数字词或十进制文本 | `three`、`"three"` 或 `"003"` → `3` | 存在同名声明、复合表达式、越界或不能确认类型 |
| 明确要求 Bool | `"true"` → `true` | 例如 `"yes"` 没有唯一转换规则 |
| 明确的 Bool、浮点或文本声明与编译器报错一致 | `False` → `false`、`-10` → `-10.0`、`3` → `"3"` | 复合表达式或转换结果不确定 |
| 唯一同块局部声明，后面直接重新赋值 | 到声明行把 `let` 改成 `var` | 参数、属性、跨块、重名或初始化不明确 |
| cjc 确认 Array 缺少 length 成员 | `a.length()` → `a.size` | 字符串、未知类型、带实参或括号内有注释 |
| 条件有精确的类型报错与语法形状 | `a.isEmpty` → `a.isEmpty()` 或 `if (x = 1)` → `if (x == 1)` | 函数需要参数、赋值右侧复杂、条件意图不明 |
| 本地唯一相近变量，或同文件参数个数相符的简单函数 | `subtotl` → `subtotal`，列出对照行号 | 过短、多个候选、属性、重载、实参数量不符 |
| 编译器拒绝空调用，目录中对应接收类型的成员是属性 | `txt.size()` → `txt.size` | 自定义未知类型、存在参数、缺少属性声明 |
| 已知长度的同块整数字面量数组，签名需要起点与长度 | `scores.slice(1..3)` → `scores.slice(1, 2)` | 反向、越界、带注释、动态下标或不同接收类型 |

整数词支持小写英文 zero 至 twenty 和中文零至十。支持 Int8、Int16、Int32、Int64 以及对应的无符号类型。十进制文本最多 18 个 ASCII 字符，允许负号。名称按 Unicode 码点比较，长度 4 至 48，最多一次插入、删除、替换或相邻换位。建议采用启发式规则，拼写相近无法证明意图相同。

`Issue.clues` 保存同文件的核对位置。`closed_block` 和 `declared_later` 分别指向已结束代码块中的声明和使用位置之后的声明。两处同时出现时，使用者需要自行决定要用哪一个值。`local_parameters` 指向形参声明，缺失的业务值留给使用者填写。原始诊断范围、核对位置、建议修改范围可互不相同。

只有完整的编译失败记录才会生成修改建议。补充分析限单个文件 64 KiB、整次最多 64 条诊断。词法分析会跳过普通字符串和注释。插值、原始字符串、宏、不平衡括号等不支持的输入会保留原始诊断。实现没有跨文件符号表，也没有通用类型推导。

## 用真实编译器复核

运行 `python3 scripts/check-repairs.py`，Windows 可以用 `py -3.10 scripts/check-repairs.py`。可加 `--report 新文件.json` 保存逐项记录。脚本先构建独立消费者，然后对 60 个固定小程序收集真实 cjc 输出。它会按编辑器实际使用的 UTF-16 坐标还原改动，与事先写下的唯一预期修改比较，再交给 cjc 编译。未运行题目产物，未调用模型。

| 开发回归组 | 案例数 | 通过条件 |
| --- | ---: | --- |
| 数字词、数值文本与布尔值 | 8 | 只替换对应字面量并重新编译通过 |
| 相近函数名和变量名 | 3 | 只修改指定标识符，含中文和表情前缀 |
| 属性读取与切片 | 4 | 校验对象类型、范围和修改结果后重新编译 |
| 其他显式类型与大小写 | 6 | 保留原数值或文本拼写，核对改后编译 |
| 重新赋值、数组长度与条件表达式 | 7 | 核对报错位置与实际修改位置，重新编译 |
| 不应自动提议改写的反例 | 32 | 仍能读到真实报错，没有具体替换建议 |

报错位置未必就是修改位置。比如第 3 行出现 `n += 1` 时，建议可能指向第 2 行声明里的 `let`。界面应使用 `suggestion.range`，并在由用户确认后针对原始快照操作。未显示改法时仍可能有用途提示。比如想输出 `price` 这段文字可以写 `println("price")`，想输出其值则应先声明变量。工具不会代选其中一种目的。

这套回归用例由开发者选定，目的在于防止功能退化。不能换算为通用修复率，也不代表学生学习效果。编译通过后仍要检查真实输出与题意。

## 作为外部工具使用

在 `examples/inspect` 目录构建 `cjpm build --skip-script`。下面两条命令使用随包数据，Windows 将程序名换成 `main.exe`。

```sh
./target/release/bin/main --explain slice.json 1 input.cj.txt input.cj
./target/release/bin/main --json slice.json 1 input.cj.txt input.cj
```

最后两个参数分别是磁盘上的源码副本和本次编译器报告中的精确文件名。工具返回 0 表示本次读取完成，编译判定要看输出里的 `status`。文件打不开、退出码与材料矛盾或指定文件无法覆盖记录时返回 2。它不执行传入的源码。
