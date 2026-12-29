import {test} from 'node:test';
import assert from 'node:assert/strict';
import {utf16Offsets,previewSuggestion,previewPlan,previewReview} from './editor.mjs';


function result(issues=[]) {
  return {schemaVersion:1, libraryVersion:'0.11.0', issues, diagnosticCount:issues.length,
    exitCode:issues.length?1:0, status:issues.length?'compile_failed':'compile_passed',
    parseState:issues.length?'complete':'empty'};
}
function issue(start,end,before,after) {
  return {severity:'error',suggestion:{range:range(0,start,end),before,after}};
}
function complete() {
  return {schemaVersion:1, mode:'review', executed:false, maxRounds:3, state:'verified', appliedCount:2,
    original:result([issue(0,1,'A','小明')]),
    rounds:[{appliedCount:1,verification:result([issue(2,3,'x','🙂')])},
            {appliedCount:1,verification:result()}]};
}

test('plans deduplicate, sort and preserve adjacent replacements while refusing ambiguous inserts',()=>{
  const a=issue(0,1,'1','one'),b=issue(1,2,'2','two');
  const plan=previewPlan('12','12',result([b,a,a]));
  assert.deepEqual(plan.changes.map(c=>c.start),[0,1]);
  assert.equal(plan.changed,'onetwo');
  for (const tail of [issue(0,0,'','+'),issue(1,1,'','+'),issue(0,1,'1','+'),
                      issue(1,2,'3','+'),issue(0,2,'12','+')]) {
    assert.equal(previewPlan('12','12',result([a,tail])),null);
  }
  assert.equal(previewPlan('12','21',result([a])),null);
  assert.equal(previewPlan('12','12',{...result([a]),parseState:'partial'}),null);
  assert.equal(previewPlan('12','12',result([a,{severity:'warning',suggestion:a.suggestion}])),null);
  const nine=Array.from({length:9},(_,i)=>issue(i,i+1,'a','b'));
  assert.equal(previewPlan('aaaaaaaaa','aaaaaaaaa',result(nine)),null);
  assert.equal(previewPlan('1','1',result([issue(0,1,'1','字'.repeat(23000))])),null);
});
test('only an exact, terminal verified review replays on its source',()=>{
  const plan=previewReview('Ax','Ax',complete());
  assert.equal(plan.changed,'小明🙂');
  assert.equal(plan.rounds[0].changed,'小明x');
  assert.equal(previewReview('Ax','Ax ',complete()),null);
  for(const change of [
    x=>x.state='needs_input', x=>x.appliedCount=1, x=>x.executed=true, x=>x.maxRounds=1,
    x=>x.rounds.pop(), x=>x.rounds[0].appliedCount=2, x=>x.rounds[1].verification.exitCode=1,
    x=>x.rounds[0].verification.libraryVersion='another', x=>x.rounds[1].verification.parseState='partial',
    x=>x.original.issues[0].suggestion.before='Z',
    x=>x.rounds[0].verification=result([issue(0,2,'小明','A')]),
    x=>x.rounds[1].verification=result([issue(0,2,'小明','A')])
  ]) {
    const broken=complete();
    change(broken);
    assert.equal(previewReview('Ax','Ax',broken),null);
  }
});

const range=(line,start,end)=>({start:{line,character:start},end:{line,character:end}});
const sample='\uFEFFfunc tax(quantity Int64): Int64 { quantity * 2 }\r\n';
const colon={range:range(0,17,17),before:'',after:':'};

test('a first-line insertion omits one leading BOM from line columns only',()=>{
  const view=previewSuggestion(sample,sample,colon);
  assert.equal(view.start,18);
  assert.equal(view.changed,sample.replace('quantity Int64','quantity: Int64'));
  const plain=sample.slice(1);
  assert.equal(previewSuggestion(plain,plain,colon).start,17);
  assert.deepEqual(utf16Offsets(sample,range(1,0,0)),{start:sample.length,end:sample.length});
  assert.equal(utf16Offsets('\uFEFF',range(0,0,0)).start,1);
});
test('BOM in later text, tabs, emoji and CRLF preserve the original string',()=>{
  const source='\uFEFF甲🌿\r\n\t\uFEFF🐰abc\r\n';
  const pos=utf16Offsets(source,range(1,4,7));
  assert.equal(source.slice(pos.start,pos.end),'abc');
  const whole={start:{line:0,character:1},end:{line:1,character:4}};
  const section=utf16Offsets(source,whole);
  assert.equal(source.slice(section.start,section.end),'🌿\r\n\t\uFEFF🐰');
  assert.equal(utf16Offsets(source,range(0,2,3)),null);
  assert.equal(utf16Offsets(source,range(1,3,4)),null);
  assert.equal(utf16Offsets(source,range(0,3,4)),null);
  assert.equal(utf16Offsets('x\u2028y',range(0,2,3)).start,2);
});
test('mismatched snapshots do not allow even zero-width insertions',()=>{
  assert.equal(previewSuggestion(sample,sample+' ',colon),null);
  assert.equal(previewSuggestion(sample,sample.replace('\r\n','\n'),colon),null);
  assert.equal(previewSuggestion(sample,sample,{...colon,before:'x'}),null);
  assert.equal(previewSuggestion(sample,sample,{...colon,after:''}),null);
  assert.equal(previewSuggestion(sample,sample,null),null);
});
test('invalid, split and out-of-bounds coordinates fail closed',()=>{
  for(const invalid of [undefined,null,{},range(0,-1,0),range(0,2,1),range(0,1.2,1.2),range(0,0,100),
    range('0',0,0),range(2,0,0),range(0,0,NaN),range(Number.MAX_SAFE_INTEGER,0,0)]) {
    assert.equal(utf16Offsets(sample,invalid),null);
  }
  for(const bad of ['\uD800','\uDC00','\0',[],null,3]){
    assert.equal(utf16Offsets(bad,range(0,0,0)),null);
    assert.equal(previewSuggestion(sample,sample,{...colon,after:bad}),null);
  }
});
