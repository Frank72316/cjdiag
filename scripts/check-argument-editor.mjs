import {readFile} from 'node:fs/promises';
import assert from 'node:assert/strict';
import {argumentPrompt} from '../adapters/argument.mjs';
import {previewArgument,previewChoices,previewReview} from '../adapters/editor.mjs';
import {VERSION,decode} from '../adapters/vscode/inspect.mjs';

const capture=JSON.parse(await readFile(process.argv[2],'utf8'));
assert.equal(capture.version,VERSION);
const {rows,blocked}=capture;
assert.equal(rows.length,16);
assert.equal(blocked.length,26);
for(const {source,paused,answer,expected,snapshot} of rows){
  const latest=paused.rounds.at(-1)?.verification??paused.original;
  assert.equal(previewReview(source,source,paused),null);
  assert.equal(previewChoices(source,source,paused),null);
  assert.equal(previewArgument(source,source+' ',paused),null);
  const menu=previewArgument(source,source,paused);
  assert.ok(menu,source);
  const p=argumentPrompt(snapshot.source,snapshot.source,latest);
  assert.ok(p);
  assert.equal(menu.argument.question,p.question);
  assert.equal(p.edit(snapshot.source+' ',answer),null);
  const edit=p.edit(snapshot.source,answer);
  assert.equal(edit.start,edit.end);
  assert.equal(snapshot.source.slice(0,edit.start)+edit.after+snapshot.source.slice(edit.end),expected);
  assert.equal(menu.propose(source,answer).changed,expected);
  assert.equal(menu.propose(source+' ',answer),null);
  const adapter=decode(source,null,1,paused);
  assert.equal(adapter.menu.propose(source,answer).changed,expected);
  assert.equal(adapter.preview,null);
  for(const bad of [null,{},[],0,'','x\n','z'.repeat(97),'abc\\foo','$'+'{x}','"abc"','a\u202Eb','\uDC00'])
    assert.equal(menu.propose(source,bad),null);
  for(const mutate of [
    q=>q.ordinal++,q=>q.functionName+='x',q=>q.parameter+='x',q=>q.declaration.character++,
    q=>q.insertion.character--,q=>q.typeName='Int128',q=>q.typeName=q.typeName==='Bool'?'String':'Bool'
  ]){
    const report=structuredClone(latest);
    mutate(report.issues[0].argument);
    assert.equal(argumentPrompt(snapshot.source,snapshot.source,report),null);
  }
}
for(const {source,paused} of blocked){
  assert.equal(previewArgument(source,source,paused),null);
}
console.log('PASS editor: 16 exact typed drafts, 26 withheld, stale, misplaced, malformed and oversized responses rejected.');
