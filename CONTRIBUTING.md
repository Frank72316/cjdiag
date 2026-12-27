# 参与 cjdiag 开发

请在 [GitCode 主仓](https://gitcode.com/A72316/cjdiag) 提交问题和合并请求。[GitHub](https://github.com/Frank72316/cjdiag) 是同步副本，负责运行 Linux 持续集成。

1. 在问题中写明 SDK 版本、平台、预期结果、实际结果和最小可复现输入。删除路径中的个人信息，避免提交真实作业、账号或密钥。
2. 修改解析和排序时附上精简的测试。中文和 emoji 的列号需说明使用 UTF-8 字节还是 UTF-16 码元。新增报错说明要附真实诊断码和可编译的独立示例。
3. 在 Windows 用 `./scripts/check.ps1` 构建并验证示例。在 Linux 用 `cjpm test` 验证整套测试。
4. 保持仓颉库只依赖标准库。顶层纯解析包不启动进程、不读取环境变量。可选的 `cjdiag.compiler` 子包只在显式调用时检查可信的本地 SDK，并通过固定的 `cjc` 参数编译临时副本。两个包都不访问网络、不执行被检查的程序。
5. 维护编辑器坐标或插入建议时，用 `python3 scripts/check-layout.py --interop ../layout.json` 检查原文，再用 `node scripts/check-editor.mjs ../layout.json` 独立验证 JavaScript 接入。勿修改预期位置以迁就错误结果。若需修改已固定的输入，先说明依据并复核新的指纹。

引入新代码前请检查其授权是否允许 MIT 发行。不要把 SDK 的文档全文或他人的完整程序放进样例。
