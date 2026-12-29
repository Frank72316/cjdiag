# 网页和编辑器接入

**直接使用 VS Code**　查看[离线扩展](vscode/README.md)和[构建说明](../docs/vscode.md)。该扩展实际使用下面的适配器，把命令行结果映射到问题面板和只读对比页。

## 在网页或编辑器中预览一个改法

已有仓颉应用的 `Analysis.toJson()` 时，请同时复制 [editor.mjs](editor.mjs) 和 [argument.mjs](argument.mjs)。这两个小文件处理坐标换算、单处与多轮预览及用户选择，兼容浏览器与 Node.js，不需要 npm 安装。仓颉代码直接用 `EditSuggestion.applyTo` 即可。以下接口对应 cjdiag v0.13.0。

## 把建议用在正确的副本上

调用者保存本次编译前的原始文本，以及文件标识、版本号和请求编号。只处理可信的本地诊断。以下假设已识别本次响应，`report` 是解析过的诊断对象。若调用的是独立命令 `--json`，先取响应的 `original`。示范只允许三种已知改法，接入者按实际支持的种类选择。

```javascript
import { previewSuggestion } from './editor.mjs'

function preview(report, original, current) {
  if (report.schemaVersion !== 1 || report.libraryVersion !== '0.13.0' ||
      report.status !== 'compile_failed' || report.parseState !== 'complete') return null
  const issue = report.issues.find(x => x.severity === 'error')
  const edit = issue?.suggestion
  if (!['parameter_colon', 'number_word', 'integer_text'].includes(edit?.kind)) return null
  return previewSuggestion(original, current, edit)
}
```

结果为 `null` 时先显示解释和核对步骤。成功时 `start` 与 `end` 可传入 JavaScript 的 `slice`，`changed` 是预览文本。请用 `textContent` 显示，等用户确认再修改副本。不要自动保存或运行。编辑器发生变化后请重新编译。此示例不能核实未经信任的第三方提供的操作，文件身份和请求关联仍由调用方检查。

`utf16Offsets(text, range)` 可用于诊断、线索或建议。三者允许各自指向不同位置。无效范围会返回 `null`。换行必须与生成范围时一致。若网页使用自动转成 LF 的文本框，应先统一换行再送编译，或在显示层单独换算。

## 一个容易漏掉的首行偏移

设源码在 `func tax(quantity Int64)` 前有一个 U+FEFF 文件标记。编译器不把它计入列号。补冒号的位置为第 0 行第 17 个 UTF-16 码元之后。在保留该标记的 JavaScript 字符串里，绝对偏移是 18。若直接使用 17，结果会变成 `quantit:y`。原片段为空时，即使核对 `before` 也看不出这次偏移。只有首行开头的一个文件标记需要排除，后续行以及字符串中的 U+FEFF 仍是普通字符。

```javascript
const text = '\uFEFFfunc tax(quantity Int64): Int64 { quantity * 2 }\r\n'
const point = { line: 0, character: 17 }
const edit = { range: { start: point, end: point }, before: '', after: ':' }
const result = previewSuggestion(text, text, edit)
console.log(result.start, result.changed.includes('quantity: Int64')) // 18 true
console.log(previewSuggestion(text, text + ' ', edit))               // null
```

## 复核

仓库根目录下，用仓颉 SDK 1.0.5、Python 3.9+ 和 Node.js 22。Windows 可把 `python3` 换成 `py -3.10`。参数指定的两个输出文件必须是新文件。

```sh
node --test adapters/editor.test.mjs
python3 scripts/check-layout.py --report ../layout-summary.json --interop ../layout-inputs.json
node scripts/check-editor.mjs ../layout-inputs.json
```

16 个基础例子各有 8 种版本，包括原文、CRLF、制表符、中文标识符、含表情的前缀、相似注释、文件标记与多项组合。12 个例子要求精确替换，4 个要求保留原文。标识符变体对没有可改名标识符的个别例子沿用原文，因此 128 次检查不是 128 个不同问题。检查目标是相同问题换一种写法时是否仍能正确定位。

程序先按预写的标记生成输入和预期源码，核对固定指纹，再只把源码和真实 cjc 诊断交给库。Python 按公开范围重建副本，逐字核对和独立编译预期文本。JavaScript 在原文上另行预览，检查过期源码会被拒绝。不会执行输入程序或修正后的产物。与 188 个开发回归用例分开记录。

## 一轮或多轮预览

```js
import {previewPlan, previewReview} from './editor.mjs';
const next = previewPlan(compiledSource, editorText, analysis);
const verified = previewReview(compiledSource, editorText, reviewReport);
if (verified) showDiff(editorText, verified.changed);
```

`analysis` 取自受信任的 `Analysis.toJson()`，`reviewReport` 取自 `--review --json`。使用前还需确认是同一文件、同一版本和同一次请求。第一个接口合并同一轮的建议，返回 `{changes,changed}`，**不能证明复编成功**。第二个只重建最后编译通过的整条链，返回 `{rounds,changed}`。不满足条件都返回 `null`，均不写入文件。范围换算和状态检查不能鉴别来源，也不能验证程序输出。见[逐轮说明](../docs/review.md)。

## 在最后一轮让用户选一次

对可信 `--review --json` 的结果，调用 `previewChoices(snapshot,current,report)`。它只允许在编辑框仍是最初的快照、复查因需要判断原意而暂停、还剩至少一轮和一处改动额度时列出选项。每项有 `kind`、`title`、`reason`、`before` 和 `after`。其中的坐标对应最后一轮临时副本。

```js
import {previewChoices, previewReview} from './editor.mjs';

const menu = previewChoices(snapshot, editor.getText(), paused);
if (menu) {
  const key = await askUser(menu.choices); // 取消时返回 null
  if (menu.choices.some(item => item.kind === key) && editor.getText() === snapshot) {
    const checked = await reviewWithChoice(snapshot, key);
    const preview = previewReview(snapshot, editor.getText(), checked, key);
    if (preview) showDiff(snapshot, preview.changed);
  }
}
```

这里的 `editor`、`askUser`、`reviewWithChoice` 和 `showDiff` 由宿主提供。`reviewWithChoice` 将固定的 `--review --stdin --json` 和单独的 `--choose=选项名` 参数传给本地受信任程序，通过标准输入传入最初快照，不拼接 shell 命令。宿主还应绑定文档 URI、版本和请求序号。最后校验使用自己保存的用户选择，不能把结果中的 `selected` 直接当成授权。仅用于显示差异，保存或运行仍应另外确认。

## 少传一个参数时先问使用者

传入 `--review --json` 返回的整份记录。普通编号菜单和填空分开处理，数字 `0` 也是一个有效的填写值。这里的 `readCurrent`、`askUser` 和 `compileCopy` 由宿主实现。

```js
import {previewArgument} from './editor.mjs';

const step = previewArgument(snapshot, readCurrent(), report);
if (step) {
  const answer = await askUser(step.argument.question, step.argument.hint);
  const draft = step.propose(readCurrent(), answer);
  if (draft) {
    const checked = await compileCopy(draft.changed);
    if (snapshot === readCurrent() && checked.status === 'compile_passed') {
      showReadOnlyDiff(snapshot, draft.changed);
    }
  }
}
```

手动取消、输入越界、原文改变和不支持的诊断都不会得到草稿。实际应用还须核对文档标识与版本，等待中切换文档或取消时丢弃结果。可参考[VS Code 接入](vscode/inspect.mjs)。
