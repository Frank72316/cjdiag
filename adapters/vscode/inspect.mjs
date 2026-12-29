// Run the bundled checker only. No path, flags or environment from a project.
import {spawn} from 'node:child_process';
import {basename,dirname,join} from 'node:path';
import {tmpdir} from 'node:os';
import {createReadStream} from 'node:fs';
import {lstat,mkdtemp,readFile,realpath,rm,stat} from 'node:fs/promises';
import {createHash} from 'node:crypto';
import {previewArgument,previewChoices,previewReview,utf16Offsets} from '../editor.mjs';

export const VERSION='0.14.0';
const MAX_BYTES=65536, MAX_REPLY=4*1024*1024;
const invalid=()=>new Error('检查结果不完整，未提供改法。请重新检查或重新安装完整扩展。');
const aborted=()=>Object.assign(new Error('已取消检查。'),{name:'AbortError'});
const clean=s=>typeof s==='string' && s.length<=4096 && !/[\u0000\u202A-\u202E\u2066-\u2069]/u.test(s);
export function validate(text,choice){
  if(typeof text!=='string' || !text.trim() || /[\0\uD800-\uDFFF]/u.test(text))
    throw Error('请在仓颉文件中提供非空的 UTF-8 源码。');
  if(Buffer.byteLength(text)>MAX_BYTES)throw Error('仅检查 64 KiB 以内的单文件。请单独提取要检查的片段。');
  if(choice!==null && (typeof choice!=='string' ||
      !/^(?:print_(?:number|text|bool)|if_(?:positive|nonzero|zero|negative)|index_[0-5])$/.test(choice)))throw invalid();
}

export function compilerEnv(sdk,system=process.env){
  const env={};
  for(const key of ['SystemRoot','WINDIR','TEMP','TMP','USERPROFILE','COMSPEC','PATHEXT']){
    if(system[key])env[key]=system[key];
  }
  if(!env.SystemRoot)throw Error('无法找到 Windows 系统目录。');
  const bins=[join(sdk,'runtime','lib','windows_x86_64_cjnative'),join(sdk,'lib','windows_x86_64_cjnative'),
    join(sdk,'bin'),join(sdk,'third_party','llvm','bin'),join(env.SystemRoot,'System32'),env.SystemRoot];
  if(bins.some(p=>p.includes(';')))throw Error('扩展和系统目录名称中不能含有分号。');
  return {...env,CANGJIE_HOME:sdk,PATH:bins.join(';')};
}

// cjc is a large executable. Hash it in bounded chunks, once per file revision.
const checked=new Map();
async function matches(name,expected){
  const info=await stat(name);
  if(!info.isFile() || !/^[a-f0-9]{64}$/.test(expected))return false;
  const stamp=[info.ino,info.size,info.mtimeMs,info.ctimeMs,expected].join('/');
  if(checked.get(name)===stamp)return true;
  const hash=createHash('sha256');
  for await(const chunk of createReadStream(name))hash.update(chunk);
  if(hash.digest('hex')!==expected)return false;
  checked.set(name,stamp);
  return true;
}
async function runtime(root){
  if(process.platform!=='win32'||process.arch!=='x64')throw Error('此离线扩展需要 Windows x64。本地库也支持 Linux。');
  try{
    const dir=join(root,'runtime'),sdk=join(dir,'sdk'),program=join(dir,'cli','cjdiag.exe');
    const files=['cli/cjdiag.exe','cli/cjdiag.exe.manifest','sdk/bin/cjc.exe'];
    const receipt=JSON.parse(await readFile(join(dir,'build.json'),'utf8'));
    if(receipt.library!==VERSION || receipt.sdk!=='1.0.5')throw invalid();
    for(const path of files){
      const name=join(dir,path);
      if(!await matches(name,receipt.sha256[path]))throw invalid();
    }
    return {program,sdk,dir};
  }catch{throw Error('扩展中的查错工具不完整，或版本不一致。请重新安装完整 VSIX。');}
}

export function decode(text,selected,status,report){
  validate(text,selected);
  const original=report?.original;
  if(report?.schemaVersion!==1 || report.mode!=='review'||report.executed!==false ||
     original?.libraryVersion!==VERSION || original.schemaVersion!==1 ||
     !Number.isSafeInteger(status) || ![0,1].includes(status) || status!==original.exitCode ||
     original.status!==(status===0?'compile_passed':'compile_failed') ||
     !Array.isArray(original.issues) || original.diagnosticCount!==original.issues.length ||
     original.issues.length>256 || !Array.isArray(report.rounds) || report.rounds.length>3 ||
     !Number.isSafeInteger(report.appliedCount)||report.appliedCount<0 ||report.appliedCount>8 ||
     !['empty','complete'].includes(original.parseState))throw invalid();
  for(const issue of original.issues){
    if(!issue || ![issue.title,issue.reason,issue.action].every(clean) ||
        !['error','warning','note','help','info'].includes(issue.severity))throw invalid();
  }
  let preview=null,menu=null;
  if(report.state==='already_passed'){
    if(status || selected!==null || report.rounds.length || report.appliedCount || original.issues.some(i=>i.severity==='error'))throw invalid();
  }else if(status!==1 || !original.issues.some(i=>i.severity==='error'))throw invalid();
  if(report.state==='verified'){
    preview=previewReview(text,text,report,selected);
    if(!preview)throw invalid();
  }else if(report.state==='needs_input' && selected===null){
    menu=previewChoices(text,text,report) ?? previewArgument(text,text,report);
    if(menu?.choices?.some(c=>!clean(c.title)||!clean(c.reason)))throw invalid();
  }else if(!['already_passed','needs_input','round_limit','limit_exceeded','overlap','cycle','stale','too_large',
             'incomplete','unsupported','not_applicable'].includes(report.state))throw invalid();
  const last=report.rounds.at(-1)?.verification?.issues?.find(i=>i?.severity==='error');
  return {issues:original.issues,state:report.state,preview,menu,selected,
    count:report.appliedCount,rounds:report.rounds.length,
    last:last && [last.title,last.action].every(clean)?last:null};
}

// Convert the exact original text, never the coordinates of a later copy.
export function spanForIssue(text,issue){
  const r=utf16Offsets(text,issue?.range);
  if(!r || issue.line!==issue.range.start.line+1 || issue.range.start.line!==issue.range.end.line)return null;
  const name=issue.identifier;
  if(name && typeof name==='string' && /^[\p{L}_][\p{L}\p{N}_]*$/u.test(name) &&
     r.end<=r.start+name.length && text.startsWith(name,r.start) &&
     !/^[\p{L}\p{N}_]/u.test(text.slice(r.start+name.length)))r.end=r.start+name.length;
  return r;
}

export async function inspect(root,text,selected=null,signal){
  validate(text,selected);
  const args=['--stdin','--review','--json'];
  if(selected!==null)args.push('--choose='+selected);
  return call(root,text,args,(status,report)=>decode(text,selected,status,report),signal);
}

// A filled argument is a private value, never a CLI flag. Check only the
// resulting draft, once, without issuing any more automatic repair attempts.
export async function inspectAnswer(root,text,initial,value,signal){
  validate(text,null);
  const draft=initial?.menu?.propose?.(text,value);
  if(!draft || !initial.menu.argument || initial.state!=='needs_input')throw invalid();
  const result=await call(root,draft.changed,['--stdin','--json'],(status,report)=>{
    if(report?.schemaVersion!==1 || report.executed!==false || report.verificationRequested!==false ||
       report.verification!==null || report.appliedCount!==0 || report.planState!=='not_requested')throw invalid();
    return decode(draft.changed,null,status,{schemaVersion:1,mode:'review',original:report.original,executed:false,
      rounds:[],maxRounds:3,appliedCount:0,state:status===0?'already_passed':'needs_input'});
  },signal);
  const ok=result.state==='already_passed';
  return {issues:initial.issues,state:ok?'verified':'needs_input',preview:ok?draft:null,
    menu:null,selected:'supply_argument',count:initial.count+1,rounds:initial.rounds+1,
    last:ok?null:result.issues.find(i=>i.severity==='error')??null};
}

async function call(root,text,args,interpret,signal){
  signal?.throwIfAborted();
  const {program,sdk,dir}=await runtime(root);
  signal?.throwIfAborted();
  const parent=await realpath(tmpdir());
  const temp=await mkdtemp(join(parent,'cjdiag-vscode-'));
  try{
    signal?.throwIfAborted();
    const env={...compilerEnv(sdk),TEMP:temp,TMP:temp,TMPDIR:temp};
    return await invoke(program,args,{shell:false,windowsHide:true,cwd:dir,env,stdio:['pipe','pipe','pipe']},
                        text,interpret,signal);
  }finally{
    // Normal exit cleans the checker's own workspace. A crash may leave
    // children in this invocation's private directory. Never sweep other runs.
    if(dirname(temp)!==parent || !/^cjdiag-vscode-[a-z0-9]{6}$/i.test(basename(temp)) ||
       (await lstat(temp)).isSymbolicLink() || await realpath(temp)!==temp)throw invalid();
    await rm(temp,{recursive:true,force:false,maxRetries:8,retryDelay:100});
  }
}

function invoke(program,args,options,text,interpret,signal){
  return new Promise((resolve,reject)=>{
    let done=false,bytes=0;
    const chunks=[];
    const child=spawn(program,args,options);
    // Let cjdiag finish its bounded compiler call and execute its finally
    // cleanup even when the editor has stopped accepting results.
    const abort=()=>{chunks.length=0;};
    const timer=setTimeout(()=>finish(new Error('编译检查用时过长，已停止。请缩小到单文件再试。')),100000);
    const finish=(err,result)=>{
      if(done)return;
      done=true;
      clearTimeout(timer);
      signal?.removeEventListener('abort',abort);
      if(err){
        if(child.exitCode===null)child.kill();
        reject(err);
      }else resolve(result);
    };
    signal?.addEventListener('abort',abort,{once:true});
    child.on('error',()=>finish(new Error('无法启动打包的 cjdiag。请检查安装目录是否完整。')));
    child.stdin.on('error',()=>finish(new Error('本机查错工具提前退出。')));
    child.stderr.resume(); // Never log compiler output or source to the extension host.
    child.stdout.on('data',chunk=>{
      if(signal?.aborted)return;
      bytes+=chunk.length;
      if(bytes>MAX_REPLY)finish(invalid());
      else chunks.push(chunk);
    });
    child.on('close',status=>{
      if(done)return;
      if(signal?.aborted)return finish(aborted());
      try{
        const parsed=JSON.parse(new TextDecoder('utf-8',{fatal:true}).decode(Buffer.concat(chunks)));
        if(status===2 || parsed?.error)throw invalid();
        finish(null,interpret(status,parsed));
      }catch{finish(invalid());}
    });
    child.stdin.end(Buffer.from(text,'utf8'));
  });
}
