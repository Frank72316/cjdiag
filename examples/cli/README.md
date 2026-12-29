# 用自己的 .cj 文件查错

这是 [cjdiag.compiler](../../docs/compiler.md) 的独立命令行示例。它会在临时目录启动你指定的 SDK 编译器。纯解析入口 `cjdiag.diagnose` 无需调用编译器。只检查自己信任的单文件程序。不能用它代替运行陌生代码所需的隔离环境。

遇到 `println(three)` 时，运行 `cjdiag --review --ask --diff word.cj`，看清改法后输入编号即可试编。在编号菜单中，直接回车或输入 `0` 取消。脚本可改用 `cjdiag --review --choose=print_text --diff word.cj` 来选择显示单词。`--ask` 需要文件路径，不能与 `--json`、`--choose`、`--demo` 或标准输入源码一起使用。用户没有选择时，工具保留原文。仅接受本次提供的一项。[更多例子](../../docs/choices.md)

同一条 `--review --ask --diff` 命令也能处理[少传一个参数](../../docs/arguments.md)。按提示填值，工具复编副本并显示变化。填参数时 `0` 是数字零，留空才取消。输入不会作为命令行选项传递。

## 在 Windows 上第一次使用

安装并配置仓颉 SDK 1.0.5，确认 `cjc --version` 输出 `1.0.5`，`CANGJIE_HOME` 指向 SDK 根目录。下载并解压项目源码，在仓库根目录的 PowerShell 中执行以下命令。请选尚不存在的输出文件夹。

```powershell
py -3 scripts/build-cli.py --out ../cjdiag-bin
../cjdiag-bin/cjdiag.exe --verify --demo
../cjdiag-bin/cjdiag.exe --verify "D:\作业\练习 1.cj"
```

构建命令要求 Python 3.9+。运行已编译的工具只需 SDK 环境。Windows 下将 `cjdiag.exe.manifest` 与 `cjdiag.exe` 放在一起，首次启动前就要放好。清单让支持[进程 UTF-8 代码页](https://learn.microsoft.com/en-us/windows/apps/design/globalizing/use-utf8-code-page)的 Windows 为本程序启用 UTF-8，便于识别中文文件名。它不更改系统设置。旧版 CJPM 的构建临时路径仍建议只含英文。`scripts/build-cli.py` 使用独立临时目录，附加 `--check` 可以运行开发检查。

## 在 Linux 上第一次使用

先加载 SDK 1.0.5 的 `envsetup.sh`，再在仓库根目录执行下面的命令。

```sh
python3 scripts/build-cli.py --out ../cjdiag-bin
../cjdiag-bin/cjdiag --verify --demo
../cjdiag-bin/cjdiag --json --verify --stdin < main.cj
```

## 想一次看完后续报错

用 `../cjdiag-bin/cjdiag --review --diff --demo` 试一次。第一轮先纠正 4 处标点，第二轮再处理变量声明和整数。换成 `../cjdiag-bin/cjdiag --review --diff main.cj` 检查自己的程序。只想看摘要就去掉 `--diff`，避免把包含私密信息的源码行带入终端记录。

脚本使用 `--review --json`。只在 `state` 为 `verified` 时提供复编通过的候选副本。已通过的原件为 `already_passed`，中途停止时读取最后一轮的诊断。[复查状态、代码示例与限制](../../docs/review.md)

## 如何看结果

`--demo` 里有一行 `let count: Int64 = three`。工具指出 `three` 在这里被当作名字。如果指数字三，完整的一行应写成 `let count: Int64 = 3`。加上 `--verify` 后，会在临时目录把首条错误的建议应用一次，再交给 cjc 编译。看到“建议副本已重新编译通过”后，自行确认要表达的意思，修改自己的副本，再按题意检查输出。

| 需要做什么 | 传入的参数 | 结果 |
| --- | --- | --- |
| 只检查一次 | `main.cj` | 原始程序的中文反馈 |
| 核对建议 | `--verify main.cj` | 有明确改法时多编译一次。其他错误会继续显示 |
| 核对多处建议 | `--verify-all main.cj` | 同一份临时副本合并最多 8 处互不冲突的改动，额外编译一次 |
| 逐轮复查 | `--review main.cj` | 最多复编 3 轮、总计 8 个改动，独立于 `--verify` 和 `--verify-all` |
| 显示实际修改行 | `--diff --verify-all main.cj` | 合并同一行内的多项修改，只显示建议涉及的行。也可配合 `--verify` |
| 脚本接入 | `--json --verify main.cj` | 输出 UTF-8 JSON，不混入终端说明 |
| 不把源码写入项目目录 | `--stdin` | 从标准输入读取 UTF-8 字节直到 EOF。仍会写入临时文件 |
| 查看版本或帮助 | `--version` 或 `--help` | 不编译源码 |

退出码以原程序为准。`0` 表示原程序编译通过，`1` 表示原程序有编译错误，即使建议副本通过，仍返回 `1`。`2` 表示工具、输入或 SDK 出错，不能推断代码对错。请直接运行构建产物，便于脚本拿到实际退出码。

## 输出与限制

- `--diff` 显示原始行号、以 `-` 开头的原行和以 `+` 开头的修改后内容。有新增导入时会显示插入行和原行。需要复编选项，不与 `--json` 共用。输出可能包含私人源码，分享前请检查。终端上的对照文本不能当作可直接应用的补丁。
- JSON 包含 `schemaVersion`、`original`、`verificationRequested`、`verification`、`executed`。0.8.0 新增 `appliedCount` 和 `planState`，表示试改处数和[修改计划状态](../../docs/plan.md)。仅第一处已试改时状态为 `first`，未要求复查时为 `not_requested`。两个编译结果沿用[库的反馈格式](../../docs/feedback.md)。没有复查时 `verification` 为 `null`。输入等错误可返回 `schemaVersion` 与 `error`。输出可能含变量名及局部源码，分享前请检查。
- 文件、标准输入、内置例子三选一。接受最多 64 KiB 的 UTF-8 单文件，不读项目依赖配置，不解释 CJPM 工作区。临时文件固定为 `input.cj`。每次 cjc 调用的等待上限为 45 秒，最多请求 8 条错误。文件需能作为单文件程序编译。
- 各次编译分别保留退出状态。`--verify` 只看首条错误。`--verify-all` 使用同一次编译的建议，遇到冲突或过期时整批停止，未覆盖的错误仍需核对。两项互斥，都不会自动循环。产品代码没有执行编译产物的入口。编译成功不能证明输出、算法或边界条件正确。
- 工具信任本机 SDK 和运行环境。临时目录、自行编写的规则与超时都不构成安全沙箱。不要用这个示例开设接收他人任意源码的网络服务。
