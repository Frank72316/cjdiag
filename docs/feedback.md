# 给终端和工作台提供同一份诊断

`let view = diagnose(source, file, raw, exitCode)` 产生一份按文件筛选的 `Analysis`。需要多次处理时可保留 `OfflineAnalyzer()` 并调用它的 `analyze` 方法。

- `view.toText()` 适合直接打印。它将已识别的类型不匹配、参数个数和未声明标识符写成中文，列出参考声明。不能可靠识别的内容保留编译器信息。
- `view.toJson()` 给其他程序使用。它不包含整个源文件、原始日志或文件路径。名称、编译器消息和自定义接口声明仍可能包含私人内容，输出前须自行检查。
- `view.editorJson` 保持 UTF-16 的 LSP 诊断数组。`view.result.toJson()` 保留从编译器解析的主诊断。两者与本文的展示格式分开维护。

## 展示格式 1

每次调用返回一个 JSON 对象。接收方应先检查 `schemaVersion` 和 `status`，再读取条目，不要根据空数组判断编译成功。

| 字段 | 含义 |
| --- | --- |
| `schemaVersion`、`libraryVersion` | 整数 1 与生成报告的库版本，后者由 `cjdiagVersion()` 提供 |
| `status`、`exitCode`、`parseState` | 整次编译的判定、进程退出码和解析完整度 |
| `diagnosticCount` | 整次编译解析出的主诊断数，包括其他文件 |
| `issues` | 按原顺序列出所选文件的诊断。每条含编译器 `code`、`severity`、`line`、`column`、`range`，以及 `matched`、`identifier`、`title`、`reason`、`action` |
| `issues[].clues` | 同文件声明或操作符的 `kind`、`name`、`detail`、`line`、`column` 和 `range` |
| `issues[].suggestion` | 无建议时为 null。否则含 `kind`、`title`、`reason`、`before`、`after` 和独立的替换 `range` |
| `evidence` | 按调用点列出 `line`、`column`、`owner`、`member`、`kind` 和 `hits`。每个候选含 `id`、`declaration` 和相对分数 `score` |
| `fallbackReason` | 有签名匹配时为空。没有时说明放弃匹配的原因，见[签名说明](signatures.md) |

编译器的 `line` 和 `column` 从 1 开始，列按 UTF-8 字节计。`range.start` 和 `range.end` 含零基的 `line` 与 UTF-16 `character`，右端不包含在选区内。`range.fromHint` 表示是否使用编译器的有效提示范围。主位置失效时 `range` 为 null。不要把显示宽度当成上述任何一种列号。若字符串开头保留 U+FEFF，第一行的第 0 列在这个标记之后。可以用 [JavaScript 示例](../adapters/README.md)把行列转换为字符串绝对位置。插入建议的 `before` 为空，单凭原片段比对发现不了偏一位的错误。

`matched` 只说明命中内置说明规则。确认过的 `identifier` 可单独显示，但不改变编译器位置。关联 API 时按同一文件的行与字节列共同匹配，不能仅按行或只用第一个结果。候选顺序不是正确率，不能据此自动改写程序。

0.8.0 新增两类插入。`close_delimiter` 补上右括号，`collection_import` 在 main 前补上完整的导入行。这时 `before` 是空串，起点等于终点。导入行的 `after` 包含末尾换行。其他新增类型有 `similar_member`、`condition_parentheses`、`escaped_keyword`、`named_argument`。接入时只允许已支持的编辑类型。不认识的改法仍可展示说明。关联线索见[核对位置](clues.md)，多处试改见[修改计划](plan.md)。

0.7.0 会在同一份源文件内区分报错行和建议行。编辑器请分别读取 `issue.range` 和 `issue.suggestion.range`。跨行定位仍只替换单行的一个片段，新加入的 `mutable_binding` 会用 `immutable_binding` 线索标明对应的声明。未知建议类型可以仅显示解释。

0.6.0 在版本 1 上增加两个可选字段。接收旧版本时，缺失字段按空线索和无建议处理。具体用法见[修改建议](clues.md)。高亮范围与修改范围分开。修改前须核对源码版本、范围及 `before` 对应的片段，并由使用者确认。导出结果可能含局部名称、数值与字符串片段，请先核对内容。

## 失败时怎样处理

- `tool_error` 时不要渲染修复或高亮，提示检查工具链、输出和退出码。
- `partial` 时说明信息不完整。文件名不匹配、没有足够的类型信息、语法损坏时都可以不显示 API 匹配。
- 原始源码、文件名或编译记录变更后，丢弃前一次展示结果。网页异步请求还应检查响应所属记录与当前记录是否相同。

0.9.0 的 `builtin_type` 和 `output_name` 分别表示常用类型名与输出函数名的单处修改。`assignment_type`、`return_type`、`parameter_type` 线索用于核对预计的值类型。即使实际出错的名字在第 2 行，第 1 行声明的参数类型仍可作为核对位置。接入方应分别使用 `issue.range`、`clue.range` 和 `suggestion.range`。没有建议时仍应显示 `action`。支持直接[编译单文件](compiler.md)的调用方还应分开保存原文和复编结果。

0.10.0 新增 `close_quote`、`parameter_colon`、`local_colon`、`return_colon`、`argument_comma`、`array_comma` 六种单字符插入。前者的原始报错指向开始引号，插入点位于文字末尾。其余五种要求左侧线索结束处与插入点一致，空格仍保留。`opening_quote`、`separator_after`、`array_element_type` 是相应的源码线索。某条建议同时解释了连续的语法错误时，原始报错仍逐条保留，只有第一条带建议。重新编译后再判断后续语法报错是否消失。

## 0.11.0 的扩展

原有 `Analysis` 结构保持不变。新增可选的建议种类 `input_symbol`、`string_quotes`、`string_join` 和 `array_count`，具体边界见[建议说明](clues.md)。多轮结果是[单独的 review 结构](review.md)，每个 `verification` 仍是一份 `Analysis`。

## 0.12.0 的可选改法

当一条确定位置的报错有多种合理意图时，`issues[i].suggestion` 保持 `null`。可选字段 `issues[i].choices` 使用与建议相同的范围、原文和修改后文本，并用 `kind` 区分含义，条目互斥。没有选择时省略此字段。所有默认预览和合并规则继续忽略这些条目。参见[用户选定与复编](choices.md)。

## 可选的填参信息

从 0.13.0 起，符合条件的单项诊断可附带 `argument`。其中 `functionName` 是调用的函数名，`parameter` 和 `typeName` 是最后一个形参的名字和类型，`ordinal` 从 1 开始。形参名起点 `declaration` 与插入点 `insertion` 都具有从 0 开始的 `line` 和 UTF-16 `character`，只对应产生该诊断的文本。没有此字段时不要自行猜测。缺少的值由使用者填写，此问题不会作为自动改动出现在 LSP 动作中。见[填参示例](arguments.md)。
