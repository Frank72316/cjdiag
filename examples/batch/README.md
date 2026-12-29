# 一次检查多份仓颉练习

这个示例把 cjdiag 0.13.0 当作第三方库使用。假设有几份各自有 `main()` 的练习，需要先知道哪几份没通过编译、从哪一行查起。一次指定 1 至 8 个文件。逐份编译临时副本，不执行输入的程序，不改文件，不扫描文件夹，不联网。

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

改成自己的文件路径即可检查其他练习。文件名有空格时请使用双引号。只在正常、可信的本机文件上使用，单份最多 64 KiB，UTF-8 编码。每份独立编译，不解析项目依赖。需要跨文件引用时请在原工程构建。

## 怎样使用返回值

在文件名前加 `--json`，可得到便于 CI 或其他工具读取的简报。结果只含库版本、是否执行、数量、输入序号、编译状态和报错行。输入序号从 1 开始，文件同名也按各自序号区分。没有可用报错位置时 `firstErrorLine` 为 0。用户文件名、源码、路径和原始消息不会进入 JSON。

| 退出码 | 含义 |
| --- | --- |
| 0 | 所有原文编译通过，还需要检查实际运行结果 |
| 1 | 至少一份编译失败，且所有文件已检查 |
| 2 | 参数不合要求、文件不可读或环境问题，至少一项未完成 |

换成 `--demo` 可看三份内置程序的简短示范。内置程序和 samples 目录里的三个文件采用相同的换行和行号。逐项修复可用独立的 cjdiag 命令行，或把原文交给 Doctor。

## 接入到其他项目

打开 [src/main.cj](src/main.cj)，从 `checkOne` 开始看。每个输入只调用一次 `checkSource(source).original`。用 `view.result.status` 区分编译状态，用 `view.primary` 读取第一条问题的行号和中文标题。这个工程不自动选择任何修复。

库的许可为 MIT。在库的源码仓库中，用 `python3 scripts/make-batch.py ../cjdiag-batch.zip` 生成便携工程，或把输出换成一个不存在的目录。生成工具只读仓库源码。独立工程构建时只需要仓颉 SDK，不需要 Python、Git、Node、Doctor 或 API Key。
