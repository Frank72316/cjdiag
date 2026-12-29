import {basename} from 'node:path';
import {utf16Offsets} from '../editor.mjs';
import {explain} from './report.mjs';
import {inspect,inspectAnswer,spanForIssue,validate,VERSION} from './inspect.mjs';
import {examples} from './examples.mjs';

const SCHEME='cjdiag-preview';
const notes={
  round_limit:'已达到 3 轮上限，请逐处调整再检查。',
  limit_exceeded:'已达到 8 处修改上限，请先处理一部分错误。',
  overlap:'改法涉及相同位置，请先判断哪条建议合适。',
  incomplete:'编译信息不完整，请先核对第一条错误。',
  cycle:'继续修改可能回到之前的代码，请手动判断。'
};
const safe=s=>String(s??'').replace(/[\u0000-\u001F\u007F\u202A-\u202E\u2066-\u2069]/gu,' ').trim();

export function register(v,context){
  const {window:ui,workspace,commands,languages}=v;
  const keep=item=>{context.subscriptions.push(item);return item;};
  const diagnostics=keep(languages.createDiagnosticCollection('cjdiag'));
  const status=keep(ui.createStatusBarItem('cjdiag.result',v.StatusBarAlignment.Left,12));
  status.name='cjdiag · 检查结果';
  status.command='cjdiag.review';
  const previews=new Map(),sessions=new Map(),examplesOpen=new WeakSet();
  const changes=keep(new v.EventEmitter());
  let serial=0,job=null;
  const trusted=()=>workspace.isTrusted && !v.env.remoteName;
  const active=()=>ui.activeTextEditor?.document;
  const same=s=>Boolean(s && trusted() && !s.doc.isClosed && sessions.get(s.doc)===s &&
      s.doc.version===s.version && s.doc.getText()===s.text);
  const lookup=doc=>doc && (doc.uri.scheme===SCHEME?previews.get(doc.uri.toString()):sessions.get(doc));
  const here=s=>same(s) && lookup(active())===s;
  const stale=()=>ui.setStatusBarMessage('cjdiag · 代码或当前文件已变化，请重新检查。',4500);
  const range=(d,a,b)=>new v.Range(d.positionAt(a),d.positionAt(b));
  const show=s=>ui.showTextDocument(s.doc,{viewColumn:s.column,preview:false,preserveFocus:false});
  const key=(name,state)=>commands.executeCommand('setContext','cjdiag.'+name,Boolean(state));
  const prompt=async (items,title,placeHolder)=>ui.showQuickPick(items,{title,placeHolder,matchOnDetail:true,ignoreFocusOut:false});

  function refresh(){
    const doc=active(),s=lookup(doc);
    const valid=same(s) && Boolean(s.result);
    const ok=valid && Boolean(s.result.preview);
    void key('exampleActive',doc && examplesOpen.has(doc));
    void key('hasPreview',ok);
    void key('hasSession',valid);
    void key('hasChoice',valid && Boolean(s.menu));
    if(!valid){status.hide();return;}
    const r=s.result;
    status.text=ok?'$(diff) cjdiag · 查看或采用 '+r.count+' 处修改':
      s.menu?.argument?'$(edit) cjdiag · 填写缺少的参数':s.menu?'$(list-selection) cjdiag · 选择改法':r.state==='already_passed'?
      '$(check) cjdiag · 编译通过':'$(warning) cjdiag · 查看报错';
    status.tooltip=ok?'复编通过，尚未运行。可打开新副本或确认修改。':'查看当前文件的诊断和可用操作';
    status.show();
  }
  function retirePreview(s){
    if(!s.uri)return;
    previews.delete(s.uri.toString());
    changes.fire(s.uri);
    s.uri=null;
  }
  function drop(s){
    if(!s || sessions.get(s.doc)!==s)return;
    s.controller?.abort();
    sessions.delete(s.doc);
    diagnostics.delete(s.doc.uri);
    retirePreview(s);
    refresh();
  }
  keep(workspace.registerTextDocumentContentProvider(SCHEME,{
    onDidChange:changes.event,
    provideTextDocumentContent(uri){
      const s=previews.get(uri.toString());
      return same(s) && s.result?.preview?s.result.preview.changed:'// 此预览已过期，请回到原文件重新检查。';
    }
  }));
  keep(workspace.onDidChangeTextDocument(e=>{
    const s=sessions.get(e.document);
    if(s && !same(s))drop(s);
  }));
  keep(workspace.onDidCloseTextDocument(doc=>drop(sessions.get(doc))));
  keep(ui.onDidChangeActiveTextEditor(refresh));
  keep({dispose(){job?.abort();previews.clear();sessions.clear();}});

  function decorate(s,issues){
    const severity={error:v.DiagnosticSeverity.Error,warning:v.DiagnosticSeverity.Warning,
      note:v.DiagnosticSeverity.Information,help:v.DiagnosticSeverity.Hint,info:v.DiagnosticSeverity.Information};
    const items=issues.map(issue=>{
      const line=Number.isSafeInteger(issue.line) && issue.line>0 && issue.line<=s.doc.lineCount?issue.line-1:0;
      const b=spanForIssue(s.text,issue);
      const at=b?range(s.doc,b.start,b.end):s.doc.lineAt(line).range;
      const message=[issue.title,issue.reason,issue.action].map(safe).filter(Boolean).join('\n');
      const item=new v.Diagnostic(at,message||'请核对编译器提示。',severity[issue.severity]);
      item.source='cjdiag';
      if(issue.code)item.code=safe(issue.code);
      const related=[];
      for(const clue of issue.clues??[]){
        const where=utf16Offsets(s.text,clue?.range);
        if(!where || s.text.slice(where.start,where.end)!==clue.name || !clue.detail)continue;
        const at=new v.Location(s.doc.uri,range(s.doc,where.start,where.end));
        related.push(new v.DiagnosticRelatedInformation(at,safe(clue.detail)));
      }
      if(related.length)item.relatedInformation=related;
      return item;
    });
    diagnostics.set(s.doc.uri,items);
    s.items=items;
  }
  async function locate(s,i=0){
    if(!same(s))return stale();
    const editor=await show(s);
    if(!here(s) || !s.items[i])return;
    const at=s.items[i].range;
    editor.selection=new v.Selection(at.start,at.end);
    editor.revealRange(at,v.TextEditorRevealType.InCenterIfOutsideViewport);
  }
  async function diff(s){
    if(!here(s) || !s.result?.preview)return stale();
    if(!s.uri){
      s.uri=v.Uri.from({scheme:SCHEME,path:'/check-'+(++serial)+'/main.cj'});
      previews.set(s.uri.toString(),s);
    }
    const label=safe(basename(s.doc.fileName))+' ↔ 复编通过 · '+s.result.rounds+' 轮 '+s.result.count+' 处';
    await commands.executeCommand('vscode.diff',s.doc.uri,s.uri,label,{viewColumn:s.column,preview:true});
    refresh();
  }

  async function compile(s,choice=null){
    if(!here(s))return stale();
    if(job){ui.setStatusBarMessage('cjdiag · 请等待当前检查，或先取消它。',4000);return;}
    const controller=new AbortController();
    s.controller=controller;
    job=controller;
    let result;
    try{
      result=await ui.withProgress({location:v.ProgressLocation.Notification,cancellable:true,
        title:choice?'cjdiag · 复编所选副本':'cjdiag · 只编译临时副本，不执行程序'},async (_,cancellation)=>{
        const sub=cancellation.onCancellationRequested(()=>controller.abort());
        try{
          if(choice?.kind==='supply_argument')return await inspectAnswer(context.extensionPath,s.text,s.initial,choice.value,controller.signal);
          return await inspect(context.extensionPath,s.text,choice,controller.signal);
        }
        finally{sub.dispose();}
      });
      if(!same(s) || controller.signal.aborted)return;
    }catch(error){
      if(!s.result)drop(s);
      if(error.name!=='AbortError')throw error;
      ui.setStatusBarMessage('cjdiag · 已取消，原文件未修改。',4000);
      return;
    }finally{
      if(job===controller)job=null;
      s.controller=null;
    }
    // The user can switch choices from the right side of a diff. Keep that
    // URI associated with this session until the replacement is visible.
    const focused=here(s);
    if(choice===null){s.menu=result.menu;s.initial=result;}
    s.result=result;
    if(s.uri && result.preview)changes.fire(s.uri);
    else if(!result.preview)retirePreview(s);
    decorate(s,result.issues);
    refresh();
    if(!focused)return; // Finishing in the background must not steal focus.
    if(result.preview)return diff(s);
    if(result.state==='already_passed'){
      ui.setStatusBarMessage('cjdiag · 原程序已通过编译，尚未运行。'+(result.issues.length?'请在问题面板查看提示。':''),7000);
      return;
    }
    if(result.menu)return choose(s);
    const i=Math.max(0,result.issues.findIndex(x=>x.severity==='error'));
    await locate(s,i);
    if(!here(s))return;
    const issue=result.issues[i];
    const summary=notes[result.state] || (result.rounds?'临时副本仍有错误，原文未改。':'请手动核对。');
    const reason=result.rounds && result.last?result.last:issue;
    void ui.showInformationMessage('cjdiag · '+summary+' '+safe(reason.title)+' '+safe(reason.action));
  }

  async function choose(s){
    if(!here(s) || !s.menu)return stale();
    if(s.menu.argument){
      const {question,hint,callLine,declarationLine}=s.menu.argument;
      const answer=await ui.showInputBox({
        title:'cjdiag · '+question,placeHolder:hint,
        prompt:'第 '+callLine+' 行调用，第 '+declarationLine+' 行声明。请先核对原有参数。留空或 Esc 取消，只复编副本。',
        validateInput:value=>value && !s.menu.propose(s.text,value)?hint+' 请核对输入和长度。':undefined
      });
      if(!answer)return;
      if(!here(s))return stale();
      return compile(s,{kind:'supply_argument',value:answer});
    }
    const choices=s.menu.choices;
    const kind=choices[0].kind;
    const question=kind.startsWith('if_')?'什么情况下进入 if 分支？':
      kind.startsWith('index_')?'想取数组里的第几项？':'想输出什么？';
    const options=choices.map(c=>({label:safe(c.title),description:safe(c.before)+' → '+safe(c.after),
      detail:safe(c.reason),id:c.kind}));
    // Enter must be safe even when the user has not read the choices yet.
    const pick=await prompt([{label:'保留原文，自己改',detail:kind.startsWith('print_')?
      '如果这是一个变量，请先检查声明和拼写。':'回到原文，查看编译器标出的位置。'},...options],
      'cjdiag · '+question,'选一项仅复编临时副本。Esc 关闭，原文保持不变。');
    if(!pick)return;
    if(!here(s))return stale();
    if(!pick.id){
      // A deliberate return to manual editing also clears an earlier choice.
      // Esc, in contrast, only dismisses the menu.
      retirePreview(s);
      s.result=s.initial;
      await locate(s);
      refresh();
      return;
    }
    if(!options.some(o=>o.id===pick.id))return;
    return compile(s,pick.id);
  }

  function manualSave(s){
    return s.doc.isUntitled || workspace.getConfiguration('files',s.doc).get('autoSave')==='off';
  }
  async function copy(s){
    if(!here(s) || !s.result?.preview)return stale();
    const doc=await workspace.openTextDocument({content:s.result.preview.changed,language:s.doc.languageId});
    if(!same(s))return stale();
    examplesOpen.add(doc);
    await ui.showTextDocument(doc,{preview:false});
    refresh();
    ui.setStatusBarMessage('cjdiag · 已打开新副本。原文件未改动，另存时请使用 .cj 后缀。',7000);
  }
  async function apply(s){
    if(!here(s) || !s.result?.preview)return stale();
    if(!manualSave(s)){
      void ui.showInformationMessage('cjdiag · 检测到自动保存或无法确认保存设置。请使用“打开修复后的新副本”，避免改动原文件。');
      return;
    }
    const result=s.result;
    const answer=await prompt([{label:'取消，保留原文'},
      {label:'确认应用这 '+result.count+' 处修改',detail:'只改当前编辑框，不主动保存或运行。可用一次撤销还原。',ok:true}],
      'cjdiag · 应用到 '+safe(basename(s.doc.fileName))+'？','核对过差异后再确认。也可以返回打开一份新的副本。');
    if(!answer?.ok)return;
    if(!here(s) || s.result!==result)return stale();
    const editor=await show(s);
    if(!here(s)||s.result!==result||!manualSave(s)||editor.document!==s.doc)return stale();
    const all=range(s.doc,0,s.text.length);
    const ok=await editor.edit(builder=>builder.replace(all,result.preview.changed),
                               {undoStopBefore:true,undoStopAfter:true});
    if(!ok)return stale();
    drop(s);
    ui.setStatusBarMessage('cjdiag · 已修改编辑框，可按 Ctrl+Z 撤销。请重新检查并核对输出。',6500);
  }
  async function report(s){
    if(!here(s)||!s.result)return stale();
    const note=explain(s.text,s.result,VERSION);
    const doc=await workspace.openTextDocument({language:'plaintext',content:note});
    if(!same(s))return stale();
    await ui.showTextDocument(doc,{preview:false});
    ui.setStatusBarMessage('cjdiag · 说明尚未保存，分享前请核对其中的代码片段。',6000);
  }
  async function review(s){
    if(!here(s)||!s.result)return stale();
    const actions=[];
    if(s.result.preview){
      actions.push({label:'打开修复后的新副本',detail:'新建未保存的编辑框，原文件不变。',run:copy});
      actions.push({label:'查看修复前后对比',detail:'左边是原文，右边是复编通过的只读副本。',run:diff});
      if(manualSave(s))actions.push({label:'确认应用到原编辑框…',detail:'需要再次确认。可一次撤销。',run:apply});
    }
    if(s.menu)actions.push({label:s.menu.argument?(s.result.preview?'重新填写参数':'填写缺少的参数'):s.result.preview?'换一种改法':'选择改法',detail:'按原始文本重新复编。',run:choose});
    actions.push({label:'打开本次检查说明',detail:'在新文本页查看当前提示、依据和逐轮改动。',run:report});
    actions.push(...s.items.map((d,i)=>({label:'第 '+(d.range.start.line+1)+' 行　'+d.message.split('\n')[0],
      detail:d.message.split('\n').slice(1).join(' '),run:()=>locate(s,i)})));
    const pick=await prompt(actions,'cjdiag · 当前文件','核对改动，或跳转到原始报错位置。');
    if(pick && here(s))return pick.run(s);
  }

  async function check(){
    const editor=ui.activeTextEditor,doc=editor?.document;
    if(!doc || !((doc.uri.scheme==='file' && /\.cj$/i.test(doc.fileName)) ||
                (doc.isUntitled && examplesOpen.has(doc)))){
      void ui.showInformationMessage('请打开本机的 .cj 文件，或在命令面板选择“cjdiag: 打开示例并检查”。');
      return;
    }
    if(job){ui.setStatusBarMessage('cjdiag · 请等待当前检查，或先取消它。',4000);return;}
    const text=doc.getText();
    validate(text,null);
    drop(sessions.get(doc));
    if(sessions.size>=12)drop(sessions.values().next().value);
    const s={doc,text,version:doc.version,column:editor.viewColumn,items:[],result:null};
    sessions.set(doc,s);
    return compile(s);
  }
  async function example(){
    const picked=await prompt(examples,'cjdiag · 试试这六个小程序','选一个示例，在新编辑框里打开并检查。');
    if(!picked || !trusted())return;
    const language=(await languages.getLanguages()).find(id=>id.toLowerCase()==='cangjie')??'plaintext';
    const doc=await workspace.openTextDocument({language,content:picked.source});
    examplesOpen.add(doc);
    await ui.showTextDocument(doc,{preview:false});
    refresh();
    if(active()===doc && doc.getText().replaceAll('\r\n','\n')===picked.source)return check();
  }
  const handlers={check,example,review,choose,diff,copy,apply,report};
  for(const [name,handler] of Object.entries(handlers)){
    // Never take file names, edits, source or choices supplied by callers.
    keep(commands.registerCommand('cjdiag.'+name,async()=>{
      if(!trusted()){
        void ui.showInformationMessage('cjdiag 只在可信的本机窗口使用。');return;
      }
      try{await handler(lookup(active()));}
      catch(error){
        const message=error?.message;
        void ui.showErrorMessage('cjdiag · '+(typeof message==='string' && /^[\u3400-\u9FFF]/u.test(message)?
          safe(message).slice(0,160):'本次检查没有完成。请确认文件和扩展可用，再试一次。'));
      }
    }));
  }
  const fix=v.CodeActionKind.QuickFix;
  keep(languages.registerCodeActionsProvider([{scheme:'file',pattern:'**/*.cj'},{scheme:'untitled'}],{
    provideCodeActions(doc,selection){
      const s=sessions.get(doc);
      if(!same(s) || !s.items.some(x=>x.range.intersection(selection)))return [];
      const items=[['review','查看报错与依据']];
      if(s.menu)items.unshift(['choose',s.menu.argument?'填写缺少的参数后复编…':'选择原意后复编…']);
      if(s.result.preview)items.unshift(['diff','核对复编通过的改法']);
      return items.map(([id,label])=>{
        const action=new v.CodeAction('cjdiag · '+label,fix);
        action.diagnostics=s.items.filter(x=>x.range.intersection(selection));
        action.command={command:'cjdiag.'+id,title:action.title};
        return action;
      });
    }
  },{providedCodeActionKinds:[fix]}));
  refresh();
}
