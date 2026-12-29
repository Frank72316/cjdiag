# 发布与核验

提交时间只描述本地 Git 记录，平台运行时间用于查证推送后的检查。精确上传时间未留存。

## 2026-12-27 · 初始库

本节所在提交引入独立 CJPM 静态库、18 项测试和跨项目示例。Windows 验证记录见[开发记录](cjdiag-progress.md)。两端 main 及 Linux 运行结果待推送后核对。

## 2026-12-27 · 诊断指导、编辑器与签名匹配

`06e3b9221e901a815c6ae4d7d699330c35d68f90` 于北京时间 21:12:53 提交，GitCode 与 GitHub main 已核对一致。[Linux 检查](https://github.com/Frank72316/cjdiag/actions/runs/52113806015)于北京时间 21:13:01 创建，结果为成功。

本节所在提交新增三类接口和跨项目检索示例。具体检查见[共同记录](cjdiag-progress.md)。

## 2026-12-27 · 单次调用诊断与内置签名目录

`aa0cf89f114ef8d5fc6f0aee7f4a8f28d7c51382` 于北京时间 21:16:42 创建，GitCode 和 GitHub 已同步，标签 `v0.2.0` 指向同一提交。[Linux 检查](https://github.com/Frank72316/cjdiag/actions/runs/52114265484)于 21:16:56 创建，结果成功。Doctor 已通过[独立消费者检查](https://github.com/Frank72316/cangjie-code-doctor/actions/runs/52114465493)。

本次提交增加单次调用入口、42 条签名和真实编译器交叉检查。Windows 本机预检见[共同开发记录](cjdiag-progress.md)。

## 2026-12-27 · 编辑器与 CI 的报告保持一致

`50daefb7663ac07f1e14ef6c8921e696952d176b` 于北京时间 21:22:01 创建，GitCode 和 GitHub 已同步，两端 `v0.3.0` 指向同一提交。[Linux 检查](https://github.com/Frank72316/cjdiag/actions/runs/52114906102)于 21:22:15 创建，结果成功，含单元测试、示例和真实 cjc 调用。独立的新工程从 GitCode 使用标签拉取后成功运行。

本节所在提交加入 SARIF 导出、完整标识符核对和转换程序，原始编译器位置不变。

## 2026-12-27 · 首次安装与展示接口

`f5c24827f488d228e42bb9cc92356401a9642a4b` 于北京时间 21:24:59 提交，两端 main 与 `v0.4.0` 核对一致。[Linux 检查](https://github.com/Frank72316/cjdiag/actions/runs/52115262917)于北京时间 21:25:14 创建，结果成功。已从 GitCode 按标签拉取并在独立工程使用。Doctor 的[跨项目复核](https://github.com/Frank72316/cangjie-code-doctor/actions/runs/52115452595)和[工作台检查](https://github.com/Frank72316/cangjie-code-doctor/actions/runs/52115452600)均通过。

本节所在提交加入空项目试装、终端与结构化结果、新手入门和失败用例。检查记录见[共同进度](cjdiag-progress.md)。

## 2026-12-27 · 根据调用点和声明给出修改建议

`65935b7f79e9af13844f2767205fc20dabdd59c7` 于北京时间 21:43:07 提交，GitCode、GitHub 的 main 与 v0.5.0 均核对一致。[推送检查](https://github.com/Frank72316/cjdiag/actions/runs/52117415644)于 21:43:22 创建并通过。精确上传完成时间未留存。

下游 Doctor 使用 v0.5.0 的 `ee068f25669a3d9174ef2a208c5f4af0e701c01a` 已在两端同步。[接入检查](https://github.com/Frank72316/cangjie-code-doctor/actions/runs/52118822259)与[原生和工作台检查](https://github.com/Frank72316/cangjie-code-doctor/actions/runs/52118822292)均成功。本节所在提交新增源码线索、受限的单处修改和真实编译器回归脚本。最初入门样例没有再显示实际类型 String，Windows 检查检出了这一遗漏，已把实际类型补回说明。

## 2026-12-27 · 单文件复查与常用编译错误

`43f4ee848b96075adcd65aa9e7715c1e9462a8d1` 于北京时间 22:07:01 提交，GitCode 和 GitHub 的 main 与 v0.6.0 均已核对。[Linux 检查](https://github.com/Frank72316/cjdiag/actions/runs/52120259787)于 22:07:18 创建并成功。从 GitCode 标签实际新建了消费项目。工作台 `b37d30ba71fbafd4feb5fbf73c2a9480cd5bd6e5` 同步完成，两个平台的主分支均已核对。[接入检查](https://github.com/Frank72316/cangjie-code-doctor/actions/runs/52121017910)和[主检查](https://github.com/Frank72316/cangjie-code-doctor/actions/runs/52121017847)均通过。平台精确上传完成时间未留存。

本节所在提交增加 CLI 及其 Windows、Linux 检查，扩展库内的条件判断、赋值、类型和数组修复。Windows 已通过新工程、6 个示例、文件和标准输入、错误路径与 60 个真实编译回归程序。可复核范围见[共同进度](cjdiag-progress.md)。

## 2026-12-27 · 编辑器快速修复与整份副本复查

上一轮库提交 `2b7b2b959f2a2f871c3d571db7acfb599ec0f14d` 在北京时间 22:25:12 提交。[库检查](https://github.com/Frank72316/cjdiag/actions/runs/52122487432)于 22:25:29 创建并通过。Doctor `4810aa7ea46795b5d1ac5fa52216fac6341e18cb` 于 22:38:13 提交，[接入检查](https://github.com/Frank72316/cangjie-code-doctor/actions/runs/52124080905)和[工作台检查](https://github.com/Frank72316/cangjie-code-doctor/actions/runs/52124080918)均通过。22:38:42 已核对 GitCode 和 GitHub 的两个 main、库标签 v0.7.0 对应的提交及共同进度。未记录精确上传完成时间。

本次增加带版本的编辑器消费者、关联诊断、受限插入和多点修改计划。Windows 检查覆盖空工程、7 个独立消费者和 92 个开发回归程序，范围见[共同进度](cjdiag-progress.md)。

## 2026-12-27 · 单文件接口与跨行类型依据

上轮 `512b8edc6adf11c727ba665c17c63a8c28889fdc` 于北京时间 22:52:20 提交，[库检查](https://github.com/Frank72316/cjdiag/actions/runs/52125796589)于 22:52:38 创建并通过。两平台 v0.8.0 标签均指向该提交。Doctor `eb96c236670687cbe9453910c2bac46d03775eee` 于 22:58:14 提交，[工作台检查](https://github.com/Frank72316/cangjie-code-doctor/actions/runs/52126486906)和[接入检查](https://github.com/Frank72316/cangjie-code-doctor/actions/runs/52126486879)均通过。后续自带程序入口 `dffa3e4a3c52f2cda948a835ea3a9c38f731140c` 于 23:08:36 提交，[工作台检查](https://github.com/Frank72316/cangjie-code-doctor/actions/runs/52127797787)于 23:08:54 创建并通过。23:08:57 已核对四个 main、库标签及共同进度。未留存精确上传完成时间。

本次把可信单文件检查抽为可复用的可选子包，扩展标识符、类型证据和歧义处理。Windows 检查覆盖空工程、8 个示例和 140 个真实编译报错回归程序。详见[共同进度](cjdiag-progress.md)。

## 2026-12-27 · 配对错误消息和改动行预览

上一轮 `e51877a0e2d807300a8779bd063aa0806be3583b` 在北京时间 23:21:12 提交，23:21:30 创建的[库检查](https://github.com/Frank72316/cjdiag/actions/runs/52129389633)通过。工作台 `9656f9aab688ed38131048331b6d44f9e2c88af6` 于 23:26:11 提交，23:26:28 创建的[工作台检查](https://github.com/Frank72316/cangjie-code-doctor/actions/runs/52130012104)和[接入检查](https://github.com/Frank72316/cangjie-code-doctor/actions/runs/52130011998)均成功。23:26:40 核对 GitCode、GitHub 双项目 main、v0.9.0 标签指向和共同日志一致。精确上传完成时间未留存。

本轮新增语法消息联合核对和可选源码改动预览，逐项检查见[共同进度](cjdiag-progress.md)。完整原始诊断仍可访问。语法恢复不会根据题目编号、答案或模型输出改写源码。

## 2026-12-27 · 修正循环变量关键字，并用同一类错误做复查

库 `59e32062a1e3d9ee1a03cd1d568dd1704e5ff47d` 于北京时间 23:39:04 提交，GitCode 与 GitHub 的 main 均核对到该提交。23:39:20 创建的 [Linux 检查](https://github.com/Frank72316/cjdiag/actions/runs/52131610133)在编译新增测试时失败。测试文件把仓颉保留字 `unsafe` 用作 for 的循环变量。此提交没有发布版本标签，精确上传完成时间未留存。

本次改用 `rejected`。另用真实 cjc 核对循环变量误用关键字的 `parse_expected_pattern`，添加中文说明和独立 CLI 检查。提示同时修改声明和引用，避免只改一处。保留原始失败记录。Windows 在临时普通工程中检查了 10 个断言场景，不运行系统测试调度器。正式原生单测以修复提交的 Linux 检查为准。

## 2026-12-28 · 首行文件标记与外部编辑器接入

北京时间 2026-12-27 23:43:05 提交的 `71503759454eed68f0e2190726aa12a86b251621` 在 GitCode 和 GitHub 的 main 复核一致，[库检查](https://github.com/Frank72316/cjdiag/actions/runs/52132116894)于 23:43:23 创建并成功。通过后发布带注释的 v0.10.0，两平台引用的标签对象为 `480086bd5f0e2849ce19621a1c96bf8a5f5bf8d5`，指向该提交。

工作台 `8fc53b2c8e8e677bc5a9d4afeb342424cd337533` 于北京时间 12 月 27 日 23:51:05 提交，23:51:24 创建的[主检查](https://github.com/Frank72316/cangjie-code-doctor/actions/runs/52133098352)和[库接入检查](https://github.com/Frank72316/cangjie-code-doctor/actions/runs/52133098259)均成功。工作台 `4a335f131c6a8d12e3286ca96c82af07680184bd` 于 12 月 28 日 00:00:58 提交，00:01:13 创建的[主检查](https://github.com/Frank72316/cangjie-code-doctor/actions/runs/52134295182)和[库接入检查](https://github.com/Frank72316/cangjie-code-doctor/actions/runs/52134295240)均成功。00:01:32 核对了双方两平台的 main、库标签与共同日志。服务器上传完成的精确时间未留存。

本次增加外部应用的 JavaScript 参考代码、128 个格式变体复核和维护者指南。首轮偏移错误、排查和复测见[共同日志](cjdiag-progress.md)。仓颉依赖仍可直接使用 v0.10.0，无需改动项目版本。

## 2026-12-29 · 逐轮复查提交前复核

库 `09c087701e949ea2d9f60e7f80ee8f42d7748e97` 于 2026-12-28 00:09:57 提交，加入编辑器坐标参考实现和格式变体检查。00:10:12 创建的[库检查](https://github.com/Frank72316/cjdiag/actions/runs/52135424573)已成功。工作台 `663f2caebb1607d3607833989f6ab9a17cbb59f0` 于同日 00:14:17 提交，复核库的编辑器坐标。00:14:31 创建的[工作台检查](https://github.com/Frank72316/cangjie-code-doctor/actions/runs/52135970700)和[库接入检查](https://github.com/Frank72316/cangjie-code-doctor/actions/runs/52135970665)均成功。两项目均已分别核对 GitCode 主仓库和 GitHub 同步仓库 main 一致。以上为北京时间，Actions 均由 push 触发。精确上传完成时间未留存。

包含本节的提交准备 0.11.0，增加离线多轮检查和实用提示，发布与下游验收以对应标签、平台运行和下游记录为准。

2026-12-29 北京时间 19:18:18 提交的库 `c1148e519e7a28815a7c2dc118b6d16959a1f77e` 已按顺序推送并核对 GitCode 与 GitHub main。19:18:38 创建的 [push 检查](https://github.com/Frank72316/cjdiag/actions/runs/52509302384)失败。原生测试、示例和 188 例已通过。独立的多轮检查步骤未加载 SDK 环境，构建检查器找不到 `cjpm`，后续格式检查被跳过。未在该提交打标签。服务器精确上传时间未留存。

2026-12-29 北京时间 19:22:17 提交库 `a2c82720b18ad126252b459b00825cacd596dd9a`，为独立检查步骤加载 SDK 环境。两个平台 main 均已核对。[19:22:33 创建的 push 检查](https://github.com/Frank72316/cjdiag/actions/runs/52509938815)通过。两平台均已核对附注标签 `v0.11.0` 指向本次提交。GitCode 标签的独立导入复验通过。服务器精确上传完成时间未留存。

工作台提交 `23b516e3e893dedc75bea72e99d44c886e1261a0` 于 2026-12-29 北京时间 19:40:04 接入 v0.11.0，多轮预览、逐轮差异、工作台撤销、打包复查和离线演示通过本地检查。已按顺序推送并核对 GitCode 与 GitHub main。19:40:25 创建的 [push 工作台检查](https://github.com/Frank72316/cangjie-code-doctor/actions/runs/52512820284)和[库接入检查](https://github.com/Frank72316/cangjie-code-doctor/actions/runs/52512820283)均成功。两项目 main、库标签与共同进度文件通过四仓检查。精确上传完成时间未留存。

包含本节的提交准备 0.12.0，增加独立选择和一轮复编。发布状态以最后通过的 CI 与实际标签为准。

库提交 `fe2d00542aa6275808eaf751186507c5e4962998` 于 2026-12-29 北京时间 19:54:50 记录选择含义、复编及编辑器接入。GitCode 主仓和 GitHub 镜像的 main 均已核对。[19:55:11 创建的 push 检查](https://github.com/Frank72316/cjdiag/actions/runs/52515167790)通过。这里记录的是提交与检查创建时间，精确上传完成时间未留存。

2026-12-29 北京时间 20:04:59，库提交 `cf9aa74df027cd07b65aacb889198c2e60c9286c` 增加命令行编号选择。首轮 GitCode 推送遇到 TLS 握手失败，正常重试后 GitCode 与 GitHub main 均核对一致。[20:05:37 创建的 push 检查](https://github.com/Frank72316/cjdiag/actions/runs/52516838272)通过。20:12:40 建立附注标签 `v0.12.0`，两平台均核对到该提交。工作台已从 GitCode 单独拉取并构建，课程 30 例首条错误复查通过。以上为提交、检查创建和本地打标签的时间，平台精确上传完成时间未留存。

Doctor 提交 `635e917e89fafdbbb8301e2c16ec1d845aaf52bd` 于 2026-12-29 北京时间 20:16:51 接入 v0.12.0，提供显式选择、离线包与可导出实测记录。GitCode、GitHub main 均已精确核对。20:17:13 创建的 [Doctor 主检查](https://github.com/Frank72316/cangjie-code-doctor/actions/runs/52518755888)和[接入检查](https://github.com/Frank72316/cangjie-code-doctor/actions/runs/52518755904)均通过。20:17:25 完成两项目、四个远端、库正式标签和共同记录的核查。未留存精确上传完成时间。

包含本段的提交新增可选的 VS Code 扩展。正式包经隔离配置安装、实际宿主复验和全部 232 个包内文件比对。该次本机生成的安装包 SHA-256 为 `66f5abd82202ae118be87934e753fa230200393ca401c4ce483d30749b06c220`，供本批次交付核对。重新编译的文件摘要可能不同。

cjdiag 提交 `8ad3e1a9a1473cd60a282c5680de7857725319b4` 于 2026-12-29 北京时间 20:32:57 增加离线编辑器扩展。GitCode、GitHub main 已核对一致。[20:33:17 创建的 push 检查](https://github.com/Frank72316/cjdiag/actions/runs/52521445092)通过。北京时间 20:40:34 创建独立的附注标签 `vscode-v0.1.0`，两端均已核对到上述提交，未移动已有 `v0.12.0`。未留存平台精确上传完成时间。

Doctor 提交 `430a402423406b42975896939b09e11e5e8571fa` 于 2026-12-29 北京时间 20:51:42 增加开源库独立入口和离线工程包，并修正慢速加载时仍能点击上一份历史记录的问题。GitCode 主仓与 GitHub 同步副本均已核对。20:52:10 创建的 [Doctor 主检查](https://github.com/Frank72316/cangjie-code-doctor/actions/runs/52524588445)和[库接入检查](https://github.com/Frank72316/cangjie-code-doctor/actions/runs/52524588624)通过。20:52:17 完成四个远端、库与扩展标签和共同进度记录核查。未留存平台精确上传完成时间。

包含本段的提交增加 cjdiag 0.13.0 和 VS Code 扩展 0.2.0 的源码及验收用例。空白配置下测试并核对 233 个安装文件。该次 Windows x64 安装包 SHA-256 为 `64e7b5c6eb6bf6648c300c07f7ee40452d6921e27cb45d25a52b5b5d8fa1c673`，用于核对本批交付，重新构建的文件摘要可能不同。

cjdiag 提交 `370938a2e34ad98966a5ddb970fc96112645b056` 于 2026-12-29 北京时间 21:10:53 实现显式填写参数、CLI 和编辑器接入。先推送 GitCode 主仓，再同步 GitHub，两个 main 均核对到该提交。[21:11:14 创建的 Linux 检查](https://github.com/Frank72316/cjdiag/actions/runs/52527820087)通过。北京时间 21:19:21 创建库标签 `v0.13.0`，21:19:49 创建扩展标签 `vscode-v0.2.0`，均为附注标签，两端均已核对。未留存精确上传完成时间。

Doctor 提交 `36d43d86c0dd61679863cc93b7168504df3609a0` 于 2026-12-29 北京时间 21:27:36 接入 cjdiag 0.13.0，支持填写最后一个参数、预览差异和验证不符后回退重填。先推 GitCode，后同步 GitHub。北京时间 21:27:58 创建的 [Doctor 主检查](https://github.com/Frank72316/cangjie-code-doctor/actions/runs/52530706594)与[库接入检查](https://github.com/Frank72316/cangjie-code-doctor/actions/runs/52530706898)均已通过。21:28:01 核对四个 main、库与扩展标签及共同进度文件。未留存服务器精确上传完成时间。

包含本节的提交增加批量检查示例、便携导出和回归检查。库接口和扩展的已发布版本保持不变。独立源码压缩包 `cjdiag-batch-0.1.0.zip` 的本次 SHA-256 为 `ab40cb195f7980a7fe9bdf26ef82a7fc45b76274cbe3b4d7eb84e198edd250ae`。生成时间写入 ZIP，重新打包的字节可能不同。

cjdiag 提交 `6f28ef63ec18865c491961993f9dfdae9668d824` 于 2026-12-29 北京时间 21:44:22 增加独立的批量检查工程、离线导出与回归检查。先推送 GitCode 主仓，再同步 GitHub。两个 main 已核对。[21:44:46 创建的 Linux 检查](https://github.com/Frank72316/cjdiag/actions/runs/52533617692)通过。北京时间 21:52:43 创建附注标签 `batch-v0.1.0`，两端对象和指向均已核对。库仍为 `v0.13.0`，VS Code 扩展仍为 `vscode-v0.2.0`。精确上传完成时间未留存。

Doctor 提交 `cbf770c8e0c011265f54f0d91f80a285b3ef07da` 于 2026-12-29 北京时间 22:08:44 增加多文件逐项编译、返回复查、匿名对照报告和选择性导出副本。先推送 GitCode 主仓，再同步 GitHub。两边 main 一致。22:09:04 创建的 [Doctor 检查](https://github.com/Frank72316/cangjie-code-doctor/actions/runs/52537916600)和[库接入检查](https://github.com/Frank72316/cangjie-code-doctor/actions/runs/52537916705)均通过。22:09:18 核对四个 main、库、扩展、批量示例标签及共同进度文件。精确上传完成时间未留存。

包含本节的提交更新批量检查普通模式。给本次 SDK 1.0.5 使用的独立工程 `cjdiag-batch-0.2.0.zip` 的 SHA-256 为 `e8882deeae79072188bcea9c82efd2c535e39b29eae71d142277683d466036c8`。ZIP 保留导出时间，其他构建不保证逐字节一致。

cjdiag 提交 `561c45877e6e577d024dbe4e1d5a0c42e5f5182b` 于 2026-12-29 北京时间 22:19:23 增加批量首条报错的具体改法。[Linux 检查](https://github.com/Frank72316/cjdiag/actions/runs/52539861736)于 22:19:43 创建并通过。标签 `batch-v0.2.0` 指向此提交。

Doctor 提交 `a08248c3959f77427359eceb7b331016d4297914` 于 2026-12-29 北京时间 22:32:52 接入同一套提示、下一份报错和批量工程下载。GitCode 推送后回读遇到一次 TLS 握手失败，再次读取成功后同步 GitHub。22:33:36 创建的[工作台检查](https://github.com/Frank72316/cangjie-code-doctor/actions/runs/52542404402)和[库接入检查](https://github.com/Frank72316/cangjie-code-doctor/actions/runs/52542404509)均通过。22:33:43 核对两个项目的 GitCode、GitHub 主分支和依赖标签，共同记录一致。精确上传完成时间未留存。

包含本节的提交增加同一程序多文件诊断、独立示例和开发检查。Windows 单文件扩展 0.2.1 安装包 SHA-256 为 `312373c58639c27d9c9087950198c0436ee35a349b98c2efcd8f64f243fab760`。
