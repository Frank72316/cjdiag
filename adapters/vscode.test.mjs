import {test} from 'node:test';
import assert from 'node:assert/strict';
import {readFile} from 'node:fs/promises';
import {VERSION,compilerEnv,validate,spanForIssue,decode,inspect} from './vscode/inspect.mjs';
import {examples} from './vscode/examples.mjs';
import {explain} from './vscode/report.mjs';

const span=(line,a,b)=>({start:{line,character:a},end:{line,character:b}});
const clean=()=>({schemaVersion:1,mode:'review',executed:false,state:'already_passed',maxRounds:3,
  appliedCount:0,rounds:[],original:{schemaVersion:1,libraryVersion:VERSION,exitCode:0,
    status:'compile_passed',parseState:'empty',diagnosticCount:0,issues:[]}});

test('Win64 packaging and auto-activation are limited to explicit commands',async()=>{
  const p=JSON.parse(await readFile(new URL('./package.json',import.meta.url),'utf8'));
  assert.equal(p.capabilities.untrustedWorkspaces.supported,false);
  assert.equal(p.capabilities.virtualWorkspaces.supported,false);
  assert.deepEqual(p.activationEvents,[]);
  for(const file of ['editor.mjs','argument.mjs','vscode/*.cjs','vscode/*.mjs','runtime/**/*'])assert.ok(p.files.includes(file),file);
  assert.equal(p.dependencies,undefined);
  assert.equal(p.contributes.configuration,undefined);
  const names=p.contributes.commands.map(c=>c.command);
  assert.deepEqual(names.sort(),['apply','check','choose','copy','diff','example','report','review'].map(s=>'cjdiag.'+s));
  const sdk=await readFile(new URL('../cjpm.toml',import.meta.url),'utf8');
  assert.ok(sdk.includes('version = "'+VERSION+'"'));
});
test('examples are small nonempty Cangjie single files, command-line content stays data',()=>{
  assert.equal(examples.length,6);
  for(const e of examples)validate(e.source,null);
  for(const bad of [null,'',' \n','\0','a\udfff','中'.repeat(21846)])assert.throws(()=>validate(bad,null));
  validate('a'.repeat(65536),'print_text');
  validate('--choose=print_text\nmain() {}','index_0');
  for(const bad of ['','--help','print_text ','print_text=3','index_6','if_true','foo',3,{}]){
    assert.throws(()=>validate('main() {}',bad));
  }
});
test('compiler does not inherit user tokens, PATH entries or compiler switches',()=>{
  const e=compilerEnv('fixed-sdk',{SystemRoot:'root',TEMP:'temporary',PATH:'user-bin',CANGJIE_HOME:'other',
    DEEPSEEK_API_KEY:'fixture',CANGJIE_PATH:'unsafe',NODE_OPTIONS:'other',HOME:'unused'});
  assert.equal(e.CANGJIE_HOME,'fixed-sdk');
  assert.equal(e.TEMP,'temporary');
  assert.ok(!e.PATH.includes('user-bin'));
  assert.deepEqual(Object.keys(e).sort(),['CANGJIE_HOME','PATH','SystemRoot','TEMP']);
  assert.throws(()=>compilerEnv('bad;path',{SystemRoot:'root'}));
});
test('diagnostic word expands at an exact Unicode start with CRLF; no surrogate splitting',()=>{
  const text='main(){\r\n🙂三号\r\n}';
  const d={range:span(1,2,3),line:2,identifier:'三号'};
  const hit=spanForIssue(text,d);
  assert.equal(text.slice(hit.start,hit.end),'三号');
  assert.equal(spanForIssue(text,{...d,range:span(1,1,3)}),null);
  assert.equal(spanForIssue(text,{...d,line:1}),null);
  assert.equal(spanForIssue(text,{...d,range:null}),null);
  assert.equal(spanForIssue(text,{...d,range:span(1,2,99)}),null);
  assert.equal(spanForIssue(text.replace('三号','三号机'),d).end,hit.start+1);
});
test('an already passing program stays separate from an offered repair',()=>{
  const text='main() {}';
  const r=decode(text,null,0,clean());
  assert.equal(r.state,'already_passed');
  assert.equal(r.preview,null);
  assert.equal(r.menu,null);
  assert.throws(()=>decode(text,'print_text',0,clean()));
  for(const mutate of [r=>r.mode='execute',r=>r.executed=true,r=>r.original.libraryVersion='1.0.0',
      r=>r.original.exitCode=1,r=>r.original.status='compile_failed',r=>r.state='verified',
      r=>r.original.parseState='partial',r=>r.original.diagnosticCount=1,r=>r.appliedCount=8,
      r=>r.original.issues.push({severity:'error'}),r=>r.rounds.push({}),r=>r.original=undefined]){
    const data=clean();mutate(data);
    assert.throws(()=>decode(text,null,0,data));
  }
});
test('a canceled request cannot even try to load the compiler',async()=>{
  const controller=new AbortController();
  controller.abort();
  await assert.rejects(inspect('not-a-package','main() {}',null,controller.signal),{name:'AbortError'});
});

test('readable notes distinguish user choices, show the relevant lines and omit unrelated source',()=>{
  const code='// PRIVATE_TEST\nmain(){println(three)}';
  const start=code.indexOf('three');
  const step={changes:[{start,before:'three',after:'"three"'}],changed:code.replace('three','"three"')};
  const note=explain(code,{issues:[],preview:{rounds:[step]},selected:'print_text',rounds:1,count:1},VERSION);
  assert.match(note,/行 2.*用户选择/);
  assert.match(note,/未执行程序/);
  assert.ok(!note.includes('PRIVATE_TEST'));
  const pending=explain(code,{issues:[],menu:{choices:[{title:'显示英文',before:'three',after:'"three"'}]}},VERSION);
  assert.match(pending,/等待你选择原意/);
  assert.ok(!pending.includes('副本已通过'));
});
