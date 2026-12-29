// Replay our fixed compiler fixtures only. No model calls, filesystem writes or execution.
import assert from 'node:assert/strict';
import {readFile} from 'node:fs/promises';
import {previewChoices,previewReview} from '../adapters/editor.mjs';
import {decode} from '../adapters/vscode/inspect.mjs';

const data=JSON.parse(await readFile(process.argv[2],'utf8'));
assert.equal(data.kind,'cjdiag-choice-editor-v1');
assert.ok(data.cases.length>0);
let verified=0;
for(const {case:name,source,paused,answers} of data.cases){
  const menu=previewChoices(source,source,paused);
  assert.deepEqual(decode(source,null,1,paused).menu,menu,name);
  assert.deepEqual(menu?.choices.map(c=>c.kind),Object.keys(answers),name);
  assert.equal(previewReview(source,source,paused),null,name);
  assert.equal(previewChoices(source,source+' ',paused),null,name);
  assert.equal(Object.hasOwn(menu,'changed'),false);
  const base=menu.rounds.at(-1)?.changed??source;
  for(const {kind,start,end,before,after} of menu.choices){
    const {report,expected}=answers[kind];
    assert.equal(base.slice(start,end),before,name);
    assert.equal(base.slice(0,start)+after+base.slice(end),expected,name);
    assert.equal(previewReview(source,source,report),null,name);
    assert.equal(previewReview(source,source,report,kind+'?'),null,name);
    assert.equal(previewReview(source+' ',source,report,kind),null,name);
    assert.equal(previewReview(source,source,report,kind)?.changed,expected,name);
    assert.equal(decode(source,kind,1,report).preview.changed,expected,name);
    assert.throws(()=>decode(source,null,1,report));
    assert.equal(previewChoices(source,source,report),null,name);
    verified++;
  }
}
console.log('PASS',data.cases.length,'explicit menus,',verified,'selections. Unchosen, wrong-key and stale results rejected.');
