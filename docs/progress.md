# 开发进度

见[共同开发记录](cjdiag-progress.md)。本仓库只放可复用的仓颉源码、文档、测试、示例与构建流程。

## 2026-12-27 · 新项目导入

本轮的开发者检查、发现的问题和修订见[共同记录](cjdiag-progress.md)。`python3 scripts/check-examples.py` 使用临时目录和路径依赖重建 README 首例，运行 5 个跨项目示例并检查失败用例。发布后用 `python3 scripts/check-examples.py --published` 在新项目中验证 GitCode 标签依赖。Windows 可用 `py -3.10` 调用这两个命令。

## 2026-12-28 · 编辑器接入复测

[JavaScript 参考实现](../adapters/README.md)无需额外依赖，保留文件开头的标记和换行，识别内容变化并拒绝无效选区。开发验收同时使用 Python 与 JavaScript 独立按 UTF-16 还原。检查发现的偏移、修正与结果见[共同记录](cjdiag-progress.md)。仓颉库与命令行的实现未变化。

## 2026-12-29 · 0.11.0 逐轮复查与输入法报错

交付独立库、CLI、多轮命令行示例与编辑器适配器。[验证记录](cjdiag-progress.md)列出本地导入、复编和保留原文的计数。[逐轮说明](review.md)列出 5 个单轮不能完成的用例。下一步通过 Linux 原生检查后核对两平台的标签，在新项目使用 GitCode 依赖并接入 Doctor。工作台验收与模型效果单独记录。

### 2026-12-29 · 修正分步运行环境

Linux 首次在新的检查步骤运行时找不到 `cjpm`，日志见[提交记录](submissions.md)。每个 Actions 步骤都是新 shell，本次在多轮检查步骤显式加载与其他步骤相同的 SDK 环境。未修改仓颉实现和测试预期。已在本地复核五个依赖 SDK 的步骤都有独立初始化，需以本次推送的完整运行判断修复结果。
