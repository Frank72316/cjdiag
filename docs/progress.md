# 开发进度

见[共同开发记录](cjdiag-progress.md)。本仓库只放可复用的仓颉源码、文档、测试、示例与构建流程。

## 2026-12-27 · 新项目导入

本轮的开发者检查、发现的问题和修订见[共同记录](cjdiag-progress.md)。`python3 scripts/check-examples.py` 使用临时目录和路径依赖重建 README 首例，运行 5 个跨项目示例并检查失败用例。发布后用 `python3 scripts/check-examples.py --published` 在新项目中验证 GitCode 标签依赖。Windows 可用 `py -3.10` 调用这两个命令。
