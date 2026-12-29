# 一次检查多份仓颉练习

这个示例把 cjdiag 0.14.0 当作第三方库使用。假设有几份各自有 `main()` 的练习，需要先知道哪几份没通过编译、从哪一行查起。一次指定 1 至 8 个文件。逐份编译临时副本，不执行输入的程序，不改文件，不扫描文件夹，不联网。

如果多个文件属于**同一个程序**，共用一个 `main`，请在文件名前加 `--together`。两种模式都不会运行被检查的程序。

## 第一次用

需要完整的仓颉 SDK 1.0.5，打开已加载 SDK 的终端。在仓库内进入 `examples/batch`。使用独立模板时，完整解压后进入有 `cjpm.toml` 的目录，保留 `vendor`。Windows 优先使用英文路径，例如 `D:\cj\batch`。只处理自己信任的程序。

Windows PowerShell

```powershell
cjpm build --skip-script
Copy-Item -LiteralPath .\cjdiag-batch.exe.manifest -Destination .\target\release\bin\main.exe.manifest
.\target\release\bin\main.exe .\samples\ok.cj .\samples\count.cj .\samples\add.cj
```

Linux

```sh
cjpm build --skip-script
./target/release/bin/main samples/ok.cj samples/count.cj samples/add.cj
```

应看到 `ok.cj` 编译通过，`count.cj` 在第 2 行把 `three` 当成名字，`add.cj` 在第 3 行少传一个参数。统计应为 **1 份通过、2 份报错、0 份未完成**。这里故意保留了两个错误，所以退出码为 1。

## 一个程序有两份文件

在上面构建的同一目录中，用 `--together` 检查两份互相调用的文件。Windows 运行第一条，Linux 运行第二条。

```text
.\target\release\bin\main.exe --together samples/entry.cj samples/math.cj
./target/release/bin/main --together samples/entry.cj samples/math.cj
```

入口文件第 2 行调用了 `add(2)`，工具会带你查看另一份文件第 1 行的声明 `func add(a: Int64, b: Int64)`。练习要求算出 2 + 3，把入口副本里的调用改为 `add(2, 3)`，再用原来的命令一起编译。两份代码共用一个编译结果。直接在你的工程中调用时，导入 `cjdiag.compiler.*`，把两份源码字符串传给 `checkTogether([entry, math])`。

- 一次 2 至 8 份，按参数顺序确定文件编号。只检查同一包中共用一个入口的程序，不读取工程配置。跨包依赖和库工程请按原工程构建。
- `--json --together` 仅输出整组状态、诊断级别和位置关系。CLI 的 `executed` 恒为 `false`。遇到缺失、重复、无效或超限的文件时整组不编译。详细显示可能包含声明中的代码，请勿把普通终端全文当作匿名记录。
- 两份文件都可以独立运行时，请去掉 `--together`。使用 `--together --demo` 可不传文件直接查看共同编译的例子。

## 逐份编译时如何查看报错

普通模式在每份失败的程序下方多给一行提示。比如下方两份练习。

```text
[2/3] count.cj  ·  第 2 行  把数字写成了未声明的名字
    核对改法  three → 3　修改后再编译。
[3/3] add.cj  ·  第 3 行  调用参数个数不对
    对照第 1 行声明。若前面的实参顺序正确，add 的第 2 个参数 b（Int64）要填什么？
```

1. 在自己的副本里检查第 2 份的类型标注。这里要求将计数设为数字 3，所以把 `three` 改成 `3`。如果只是 `println(three)`，工具会列出数字和文字两种写法，提示也可能需要声明变量。
2. 第 3 份要求算出 2 加 3。第 1 行函数声明有两个整数参数，调用处只给了 `2`。确认第一个数正确后，把 `add(2)` 改成 `add(2, 3)`。工具不会替你猜第二个数。
3. 把三份副本再次传入命令。三份都应编译通过。若要确认程序确实输出 5，需要另行运行自己信任的程序并比对结果。

普通提示可能包含程序中的标识符、字面量或替换片段，仅在本地查看。分享统计时用下方的 `--json`。批量模式不提供复编过的补丁，修改后需要重新检查。

改成自己的文件路径即可检查其他练习。文件名有空格时请使用双引号。只在正常、可信的本机文件上使用，单份最多 64 KiB，UTF-8 编码。默认逐份编译。同一个包的多个文件使用 `--together`，需要跨包或外部依赖时请在原工程构建。

## 怎样使用返回值

在文件名前加 `--json`，可得到便于 CI 或其他工具读取的简报。结果只含库版本、是否执行、数量、输入序号、编译状态和报错行。输入序号从 1 开始，文件同名也按各自序号区分。没有可用报错位置时 `firstErrorLine` 为 0。用户文件名、源码、路径和原始消息不会进入 JSON。

| 退出码 | 含义 |
| --- | --- |
| 0 | 所有原文编译通过，还需要检查实际运行结果 |
| 1 | 至少一份编译失败，且所有文件已检查 |
| 2 | 参数不合要求、文件不可读或环境问题，至少一项未完成 |

换成 `--demo` 可看三份内置程序的简短示范。内置程序和 samples 目录里的三个独立练习文件采用相同的换行和行号。逐项修复可用独立的 cjdiag 命令行，或把原文交给 Doctor。

## 接入到其他项目

打开 [src/main.cj](src/main.cj)，从 `checkOne` 开始看。每个输入只调用一次 `checkSource(source).original`。用 `view.result.status` 区分编译状态，用 `view.primary` 读取第一条问题的行号和中文标题。[next_step.cj](src/next_step.cj) 用 `Issue.argument` 显示要回答的问题，用 `Issue.choices` 区分多种意图，用 `Issue.suggestion` 展示待核对的修改。其余情况提示相关行或匹配到的规则。不会解析中文标题来猜修复。诊断不完整时保留人工核对提示。这个工程不自动选择任何修复。

库的许可为 MIT。在库的源码仓库中，用 `python3 scripts/make-batch.py ../cjdiag-batch.zip` 生成便携工程，或把输出换成一个不存在的目录。生成工具只读仓库源码。独立工程构建时只需要仓颉 SDK，不需要 Python、Git、Node、Doctor 或 API Key。
