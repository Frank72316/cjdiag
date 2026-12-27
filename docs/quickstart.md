# 接入自己的仓颉工程

如果手里只有一段可信的 `.cj` 源码，可直接使用[单文件检查](compiler.md)。下面介绍如何复用宿主已经采集的诊断。

## 1. 从已保存的诊断开始

安装仓颉 SDK 1.0.5。将 cjdiag 的源代码放到与自己的项目相邻的目录中，在项目 `cjpm.toml` 已有的 `[dependencies]` 下加入 `cjdiag = { path = "../cjdiag" }`。如果使用 Git 标签依赖，第一次下载需要网络，库运行时无需联网。

仓库内的 [quickstart](../examples/quickstart) 就是一个单独的仓颉项目。进入该目录执行 `cjpm run`，不需要 Doctor、Python、Node 或模型。Windows 的旧版 cjpm 如果在含中文的路径报错，请在仓库根目录运行 `./scripts/check.ps1`，或将两个项目解压到纯英文路径再运行。

## 2. 从自己的编译命令取得输入

在手写的 `input.cj` 所在目录执行命令，保存标准错误和退出码。本文的纯解析入口不启动进程。

**PowerShell** 中用进程重定向保留原始 UTF-8 字节，避免旧版 PowerShell 把非 ASCII 文本转码。

```powershell
$p = Start-Process -FilePath cjc -ArgumentList '--diagnostic-format=json','input.cj','-o','probe.exe' -RedirectStandardError 'stderr.json' -WindowStyle Hidden -PassThru -Wait
$p.ExitCode
```

**Linux** 下可直接重定向标准错误。

```sh
cjc --diagnostic-format=json input.cj -o probe 2>stderr.json
code=$?
echo "$code"
```

应在独立的工作目录执行，避免覆盖已有的同名文件。使用编译时的源码快照和编译器报告的原始文件名，不要在定位前换行、格式化或截取源码。读取空的 stderr 文件也要保留进程退出码。

## 3. 取出报错、原因和声明

```cangjie
import cjdiag.*

func printResult(source: String, stderr: String, exitCode: Int64): Unit {
    let view = diagnose(source, "input.cj", stderr, exitCode)
    if (view.result.status == "tool_error") {
        println(view.result.detail)
        return
    }
    if (let Some(issue) <- view.primary) {
        println(issue.title)
        println(issue.reason)
        println(issue.action)
        if (let Some(span) <- issue.span) { println(span.start.lineText) }
    }
    for (call in view.signatures.evidence) {
        for (hit in call.hits) { println(hit.declaration) }
    }
}
```

- `view.result` 描述整次编译，保留其他文件和无位置诊断。`view.issues` 只列文件名精确匹配的条目。`primary` 优先选错误，再选警告和提示。
- `view.signatures` 只列能够定位到调用且匹配对象类型的声明。没有匹配时可以查看 `fallbackReason`。声明是核对依据，未自动修改代码。
- `view.editorJson` 是 UTF-16 的 LSP 诊断数组。若给定位置无效，文字说明仍可读，但不会强行画线。请勿把空数组当作编译成功。
- `tool_error` 时保留原始解析结果以供排查，不输出选定文件的建议和高亮。

## 4. 处理多个文件或自带 API

用 `let result = parseDiagnostics(raw, exitCode)` 解析一次，复用 `let analyzer = OfflineAnalyzer()`，然后逐个文件调用 `analyzer.analyze(source, file, result)`。默认索引只覆盖仓颉 1.0.5 的部分常见接口，详见[内置目录](starter.md)。

使用其他 SDK 版本或自定义 API 时，传入 `OfflineAnalyzer(catalog)` 替换默认目录，其中 `catalog` 是 `Array<ApiEntry>`。需要同时检索自己的正文、保留普通检索初排或做类型对照时，可直接组合 [Bm25Index](bm25.md) 和 [SignatureIndex](signatures.md)。

## 5. 报错只标了首字母时

某些未声明标识符的编译器范围只占一个字节。例如 `println(tickets)` 可能只标出 `t`。`issue.identifier` 仅在报错中写明的名字与源码中该位置起始的完整词相符时返回 `tickets`。换过源码、词法分析不支持或没有明确名字时返回空字符串。`issue.span` 和 `view.editorJson` 仍保留原范围和位置回退规则。
