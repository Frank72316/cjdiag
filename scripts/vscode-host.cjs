'use strict';
// Only the fresh profile created by test-vscode.py is suitable for this check.
const v=require('vscode');
const assert=require('node:assert/strict');
const fs=require('node:fs');
const path=require('node:path');
const log=s=>fs.appendFileSync(path.join(__dirname,'result.txt'),s+'\n');
const cmd=(id,...args)=>v.commands.executeCommand(id,...args);
const wait=ms=>new Promise(resolve=>setTimeout(resolve,ms));
const editor=()=>v.window.activeTextEditor;
const until=async(fn,why,max=5000)=>{
  const start=Date.now();
  do{if(await fn())return;await wait(80);}while(Date.now()-start<max);
  throw Error('Timeout: '+why);
};
async function open(file,source){
  const dest=path.join(__dirname,file);
  fs.writeFileSync(dest,source,{flag:'wx'});
  const doc=await v.workspace.openTextDocument(v.Uri.file(dest));
  await v.window.showTextDocument(doc,{preview:false});
  return doc;
}
const diagnostic=doc=>v.languages.getDiagnostics(doc.uri).filter(x=>x.source==='cjdiag');
const watching=()=>editor()?.document.uri.scheme==='cjdiag-preview';
const hasPreview=()=>until(watching,'read-only preview');
const original=doc=>v.window.showTextDocument(doc,{preview:false});
const diffText=()=>editor().document.getText().replaceAll('\r\n','\n');
async function run(){
  try{
    log('Host '+v.version+' trusted='+v.workspace.isTrusted);
    const ext=v.extensions.getExtension('cjdiag-team.cjdiag');
    assert.ok(ext,'VSIX was not detected');
    const base=path.dirname(__dirname);
    assert.equal(process.env.CJDIAG_TEST_PROFILE?.toLowerCase(),path.join(base,'profile').toLowerCase());
    assert.equal(path.dirname(ext.extensionPath).toLowerCase(),path.join(base,'extensions').toLowerCase());
    assert.ok(v.workspace.isTrusted && !v.env.remoteName);
    await ext.activate();
    log('PASS local activation');
    const text='main() {\n    let count: Int64 = three\n    println(count)\n}\n';
    const doc=await open('新的练习 1.cj',text);
    await cmd('cjdiag.check');
    await hasPreview();
    assert.equal(diffText(),text.replace('three','3'));
    const items=diagnostic(doc);
    assert.equal(items.length,1);
    assert.equal(doc.getText(items[0].range),'three');
    assert.equal(doc.getText(),text);
    assert.equal(doc.isDirty,false);
    log('PASS native compile, diagnostic range and read-only diff');
    await cmd('cjdiag.copy');
    await until(()=>editor().document.isUntitled,'untitled copy');
    assert.equal(diffText(),text.replace('three','3'));
    await cmd('workbench.action.revertAndCloseActiveEditor');
    await original(doc);
    assert.equal(fs.readFileSync(doc.uri.fsPath,'utf8'),text);
    log('PASS new unsaved copy, original unchanged');
    const commands=await v.commands.getCommands();
    for(const id of ['workbench.action.quickOpenSelectNext','workbench.action.acceptSelectedQuickOpenItem','workbench.action.closeQuickOpen']){
      assert.ok(commands.includes(id),id);
    }
    const pick=async (id,n=0,ready=()=>true)=>{
      let timer;
      const done=cmd(id);
      await until(ready,'menu for '+id,12000);
      await wait(400);
      if(n<0)await cmd('workbench.action.closeQuickOpen');
      else {
        for(let i=0;i<n;i++)await cmd('workbench.action.quickOpenSelectNext');
        await cmd('workbench.action.acceptSelectedQuickOpenItem');
      }
      try {
        await Promise.race([done,new Promise((_,reject)=>{timer=setTimeout(()=>reject(Error('Menu timeout '+id)),16000);})]);
      }finally{clearTimeout(timer);}
    };
    await cmd('cjdiag.diff');
    await hasPreview();
    const edits=await cmd('vscode.executeCodeActionProvider',doc.uri,items[0].range,'quickfix');
    assert.ok(edits.some(c=>c.command?.command==='cjdiag.diff' || c.command==='cjdiag.diff'));
    log('PASS VS Code quick fixes');
    await pick('cjdiag.apply',0);
    assert.equal(doc.getText(),text);
    await pick('cjdiag.apply',1);
    await until(()=>doc.isDirty && editor()?.document===doc,'apply changed the original buffer');
    assert.equal(doc.getText(),text.replace('three','3'));
    await until(()=>diagnostic(doc).length===0,'discard stale diagnostic');
    await cmd('undo');
    await until(()=>doc.getText()===text,'undo');
    assert.equal(fs.readFileSync(doc.uri.fsPath,'utf8'),text);
    log('PASS cancel, confirmed application and single undo without writing to disk');

    const ans='main() { println（three） }\r\n';
    const askDoc=await open('选择.cj',ans);
    await pick('cjdiag.check',2,()=>diagnostic(askDoc).length>0);
    await hasPreview();
    assert.equal(diffText(),'main() { println("three") }\n');
    assert.equal(askDoc.getText(),ans);
    await pick('cjdiag.choose',1);
    await until(()=>watching() && diffText()==='main() { println(3) }\n','switch choice');
    await pick('cjdiag.choose',-1);
    assert.equal(diffText(),'main() { println(3) }\n');
    await pick('cjdiag.choose',0);
    assert.equal(editor().document,askDoc);
    await cmd('cjdiag.copy');
    assert.equal(editor().document,askDoc);
    await pick('cjdiag.choose',1);
    await hasPreview();
    await pick('cjdiag.apply',1);
    await until(()=>askDoc.isDirty,'CRLF edit applied');
    assert.equal(askDoc.getText(),'main() { println(3) }\r\n');
    await cmd('undo');
    await until(()=>askDoc.getText()===ans,'CRLF restored');
    assert.equal(fs.readFileSync(askDoc.uri.fsPath,'utf8'),ans);
    log('PASS two rounds, word or number, Esc, return to manual editing, CRLF and undo');

    const good=await open('正常.cj','main() { println("ok") }\n');
    await cmd('cjdiag.check');
    assert.equal(editor().document,good);
    assert.equal(diagnostic(good).length,0);
    const bad=await open('自己处理.cj','main() { println(unknown(1)) }\n');
    await cmd('cjdiag.check');
    assert.equal(editor().document,bad);
    assert.equal(bad.getText(editor().selection),'unknown');
    assert.ok(diagnostic(bad)[0].message.includes('unknown'));
    log('PASS already passing and manual-only paths');
    const blank='main() { println("saved") }\r\n';
    const live=await open('工作中的修改.cj',blank);
    const rewrite=async (d,t)=>{
      const ed=editor();
      assert.equal(ed.document,d);
      assert.ok(await ed.edit(b=>b.replace(new v.Range(d.positionAt(0),d.positionAt(d.getText().length)),t)));
    };
    const unstored='main() { let n: Int64 = three; println(n) }\r\n';
    await rewrite(live,unstored);
    await cmd('cjdiag.check');
    await hasPreview();
    assert.equal(diffText(),unstored.replace('three','3').replaceAll('\r\n','\n'));
    await original(live);
    await rewrite(live,blank);
    await until(()=>diagnostic(live).length===0,'old text discarded');
    await cmd('cjdiag.copy');
    assert.equal(editor().document,live);
    assert.equal(fs.readFileSync(live.uri.fsPath,'utf8'),blank);
    log('PASS unsaved source inspected, editing rejects stale copy');

    const transition=await open('异步.cj',text);
    const inFlight=cmd('cjdiag.check');
    await wait(75);
    await rewrite(transition,blank);
    await inFlight;
    await wait(150);
    assert.equal(editor().document,transition);
    assert.equal(diagnostic(transition).length,0);
    assert.equal(fs.readFileSync(transition.uri.fsPath,'utf8'),text);
    await cmd('workbench.action.revertAndCloseActiveEditor');
    log('PASS typing cancels pending compilation and prevents stale preview');

    const a=await open('甲.cj',text);
    const b=await open('乙.cj',text.replace('three','two'));
    await original(a);
    const inBackground=cmd('cjdiag.check');
    await wait(50);
    await original(b);
    await inBackground;
    assert.equal(editor().document,b);
    await until(()=>diagnostic(a).length===1,'completed in original tab');
    assert.equal(diagnostic(b).length,0);
    await cmd('cjdiag.copy');
    assert.equal(editor().document,b);
    await original(a);
    await cmd('cjdiag.diff');
    await hasPreview();
    assert.equal(diffText(),text.replace('three','3'));
    log('PASS checking A does not switch away from B or apply A to B');

    // Only the fresh profile in this test is adjusted, never the user's VS Code settings.
    const files=v.workspace.getConfiguration('files');
    try{
      await files.update('autoSave','onFocusChange',v.ConfigurationTarget.Global);
      await until(()=>v.workspace.getConfiguration('files',a).get('autoSave')==='onFocusChange','temporary save setting');
      await cmd('cjdiag.apply');
      assert.equal(a.getText(),text);
      await cmd('cjdiag.copy');
      await until(()=>editor().document.isUntitled,'safe alternative');
      assert.equal(diffText(),text.replace('three','3'));
      assert.equal(fs.readFileSync(a.uri.fsPath,'utf8'),text);
      await cmd('workbench.action.revertAndCloseActiveEditor');
    }finally {
      await files.update('autoSave','off',v.ConfigurationTarget.Global);
    }
    log('PASS auto-save profile offers a copy without editing the original');

    const cross='func square(n: Int64): Int64 { n * n }\nmain() {\n    println(square(three))\n}';
    const ar=await open('跨行调用.cj',cross);
    await cmd('cjdiag.check');
    await hasPreview();
    assert.equal(diffText(),cross.replace('three','3'));
    const finding=diagnostic(ar)[0];
    assert.equal(ar.getText(finding.range),'three');
    assert.ok(finding.relatedInformation?.some(info=>info.location.range.start.line===0));
    log('PASS related information links the call to a parameter on another line');
    await pick('cjdiag.example',1);
    await hasPreview();
    assert.ok(diffText().includes('var count: Int64 = 3'));
    assert.ok(diffText().includes('println("你好，仓颉！")'));
    log('PASS new user example loads and repairs multiple rounds');
    await cmd('cjdiag.report');
    await until(()=>editor().document.isUntitled,'explanation opened');
    const note=diffText();
    assert.match(note,/试改 6 处/);
    assert.match(note,/第 1 轮[\s\S]*第 2 轮[\s\S]*"let" → "var"/);
    assert.ok(!note.includes(__dirname));
    await cmd('workbench.action.revertAndCloseActiveEditor');
    log('PASS human-readable receipt in a fresh unsaved tab');
    const pair='func add(a: Int64, b: Int64): Int64 {a+b}\nmain(){println(add(2))}';
    const missing=await open('少一个参数.cj',pair);
    await pick('cjdiag.check',-1,()=>diagnostic(missing).length>0);
    assert.equal(missing.getText(),pair);
    assert.equal(missing.isDirty,false);
    const d=diagnostic(missing)[0];
    assert.ok(d.relatedInformation?.some(info=>info.location.range.start.line===0));
    const offered=await cmd('vscode.executeCodeActionProvider',missing.uri,d.range,'quickfix');
    assert.ok(offered.some(x=>x.title.includes('填写缺少的参数')));
    log('PASS missing parameter prompt, cancel, quick fix and related declaration');
    // No OS keyboard or clipboard is used. Execute typed values through the
    // installed adapter in this actual extension host and isolated runtime.
    const adapter=await import(require('node:url').pathToFileURL(path.join(ext.extensionPath,'vscode','inspect.mjs')).href);
    const report=await adapter.inspect(ext.extensionPath,pair);
    assert.equal(report.menu.argument.parameter,'b');
    assert.equal(report.menu.argument.typeName,'Int64');
    assert.equal(report.preview,null);
    await assert.rejects(adapter.inspectAnswer(ext.extensionPath,pair,report,'a+1'));
    await assert.rejects(adapter.inspectAnswer(ext.extensionPath,pair+' ',report,'3'));
    for(const n of ['3','0']){
      const answer=await adapter.inspectAnswer(ext.extensionPath,pair,report,n);
      assert.equal(answer.state,'verified');
      assert.equal(answer.preview.changed,pair.replace('add(2)','add(2, '+n+')'));
      assert.equal(answer.selected,'supply_argument');
    }
    const wide=pair.replace('add(2)','add（2）');
    const again=await adapter.inspect(ext.extensionPath,wide);
    const filled=await adapter.inspectAnswer(ext.extensionPath,wide,again,'-6');
    assert.equal(filled.rounds,2);
    assert.equal(filled.preview.changed,pair.replace('add(2)','add(2, -6)'));
    assert.equal(fs.readFileSync(missing.uri.fsPath,'utf8'),pair);
    log('PASS installed adapter fills 3, 0 and -6, rejects invalid and stale input, no writes');
    log('DONE');
  }catch(e){log(String(e.stack||e));throw e;}
}
exports.run=run;
