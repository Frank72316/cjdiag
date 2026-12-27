import {test} from 'node:test';
import assert from 'node:assert/strict';
import {utf16Offsets,previewSuggestion} from './editor.mjs';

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
