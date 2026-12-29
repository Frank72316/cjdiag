# 在 VS Code 里使用仓颉查错库

安装包的[使用说明](../adapters/vscode/README.md)列出了首次体验、修改确认、查看报错与适用范围。这里介绍离线包如何产生和复验。库本身仍可直接 `import cjdiag.*` 或 `import cjdiag.compiler.*`，无需安装扩展。扩展版本为 0.2.0，使用 cjdiag 0.13.0。

## 从开源代码构建

在 Windows x64 上准备仓颉 SDK 1.0.5、Python 3.10、Node.js 22 和 [VS Code 官方打包工具](https://code.visualstudio.com/api/working-with-extensions/publishing-extension)。请使用包含 `adapters/vscode` 的主分支或对应的编辑器版本标签。早先的仓颉库版本标签不含此扩展。下面使用 PowerShell，输出目录和文件应当尚不存在。

```powershell
py -3.10 -B scripts/build-vscode.py --out ../cjdiag-vscode
Push-Location ../cjdiag-vscode
try {
    npx --yes --package @vscode/vsce@4.1.1 vsce package --target win32-x64 --no-dependencies --out ../cjdiag-0.2.0-win32-x64.vsix
} finally {
    Pop-Location
}
```

首次通过 npm 取得打包工具需要网络。也可以在已有打包工具的机器上使用 `vsce package`。脚本在新的临时目录构建 CLI，打包时只从明确的清单复制库适配器、SDK 编译所需的文件、许可和第三方说明。仓库不提交预编译工具链或用户的源码、密钥、设置与日志。Windows 安装包约 112 MiB。

## 真实安装与检查

只测试自己构建、确认可信的安装包。需要 Windows x64 桌面版 VS Code，且 `code.cmd` 在 PATH 中。使用[官方扩展宿主测试入口](https://code.visualstudio.com/api/working-with-extensions/testing-extension)。脚本打开一次独立的 VS Code 测试会话，配置、已安装扩展和临时目录都与常用配置分开，不会把插件安装到日常使用的配置中。

```powershell
py -3.10 -B scripts/test-vscode.py ../cjdiag-0.2.0-win32-x64.vsix
```

测试开始前逐字节比对将装入的扩展代码与当前检出文件。使用本地构建产物，不能据此认为外来 VSIX 的二进制可信。测试使用空白配置和已知的练习。包括中文路径、差异、快速修复、改选、Esc、手动修改、CRLF、跨行参数、撤销、后台完成、自动保存保护、复查记录、原文件不变和取消清理。不会运行练习程序。保留一次开发检查目录可另加 `--folder ../cjdiag-host-check`。

跨平台的纯数据检查无需打开编辑器。

```sh
node --test adapters/editor.test.mjs adapters/vscode.test.mjs
python3 scripts/check-choices.py --editor ../editor-results.json
node scripts/check-choice-editor.mjs ../editor-results.json
python3 scripts/check-arguments.py --interop ../arguments.json
node scripts/check-argument-editor.mjs ../arguments.json
```

两项 Python 检查需要 SDK 1.0.5。新增的填参检查逐字符比对 16 个候选，并验证 26 份不应提问的输入。选择清单来自本仓库的固定开发用例。其中 18 份输入提供了 44 种经复编的选择。这里复核的是编辑器适配器是否重建同样的文本。它们不计作新实验样本。

## 如何接入

1. 只响应本机可信工作区的主动命令。保存文档身份、编号、版本与原文快照，不扫描文件夹或监听自动保存。
2. 用随包的可执行文件和固定参数传递源码标准输入。`--review --json --stdin` 不需要用户源文件路径。子进程只得到必要的本机系统目录、临时目录和 SDK 路径。程序不调用模型，不把源文件送到网络上。
3. 把原文的 UTF-16 范围转换成 VS Code 的问题位置，保留同文件声明的跳转。遇到可选项先让用户选，重新从原文复编。编辑器独立重放该轮改动，核对选择、范围与前后文本。遇到少传一个参数时，先展示声明和类型，用户填值后单独编译该副本。
4. 只有已复编的副本可用于差异页面。关闭文件、改动原文或取消时拒绝旧结果。保留原文与按 Esc 含义不同，前者撤下已选择的规则，后者只关闭选择框。
5. 对照页只读。打开新副本默认不写盘。在关闭自动保存的编辑框中还可以二次确认应用修改，使用一次完整编辑操作以便撤销。不替使用者判断程序输出。
