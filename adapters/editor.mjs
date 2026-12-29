// Optional browser / Node.js adapter for Analysis.toJson() schemaVersion 1.
// It never edits a document. Pair the report with the exact compiled snapshot.
// A range is half-open and expressed in zero-based UTF-16 line coordinates.
import {argumentPrompt} from './argument.mjs';
const validText = s => typeof s==='string' && !/[\0\uD800-\uDFFF]/u.test(s);
const index = n => Number.isSafeInteger(n) && n>=0;

function offset(text, point) {
  if (!point || !index(point.line) || !index(point.character) || point.line>text.length) return null;
  let start=text.startsWith('\uFEFF')?1:0;
  for (let i=0;i<point.line;i++) {
    const end=text.indexOf('\n',start);
    if (end<0) return null;
    start=end+1;
  }
  const lf=text.indexOf('\n',start);
  const end=lf<0?text.length:lf-(lf>start && text[lf-1]==='\r'?1:0);
  if (point.character>end-start) return null;
  const at=start+point.character;
  // Do not let a malformed range split an emoji or another surrogate pair.
  if (at<end && /[\uDC00-\uDFFF]/.test(text[at])) return null;
  return at;
}

/** Convert a diagnostic, clue or suggestion range to String.slice offsets. */
export function utf16Offsets(text, range) {
  if (!validText(text) || !range) return null;
  const start=offset(text,range.start),end=offset(text,range.end);
  return start===null || end===null || start>end ? null : {start,end};
}

/** For trusted results only. Returns a separate preview, or null for a stale
 *  document, malformed range, changed original fragment, or no change.
 *  The caller must also verify document identity and request/version binding. */
export function previewSuggestion(snapshot, current, suggestion) {
  if (snapshot!==current || !suggestion) return null;
  const {range,before,after}=suggestion;
  if (!validText(before) || !validText(after) || before===after) return null;
  const offsets=utf16Offsets(snapshot,range);
  if (!offsets) return null;
  const {start,end}=offsets;
  if (snapshot.slice(start,end)!==before) return null;
  return {start,end,before,after,changed:snapshot.slice(0,start)+after+snapshot.slice(end)};
}

const small = value => validText(value) && value.length<=65536 && new TextEncoder().encode(value).length<=65536;

// Inputs must be bound to the same file and run by the caller. A valid
// structure is not a signature and does not prove where the data came from.
function analysis(view,passed) {
  if (view?.schemaVersion!==1 || typeof view.libraryVersion!=='string' || !view.libraryVersion ||
      !Array.isArray(view.issues) || view.issues.length>64 || view.diagnosticCount!==view.issues.length ||
      !view.issues.every(x=>x && ['error','warning','note'].includes(x.severity))) return false;
  if (passed) return view.status==='compile_passed' && view.exitCode===0 &&
    (view.parseState==='complete' || (view.parseState==='empty' && !view.issues.length)) &&
    view.issues.every(x=>x.severity!=='error' && x.suggestion===null);
  return view.status==='compile_failed' && Number.isSafeInteger(view.exitCode) && view.exitCode>0 &&
    view.parseState==='complete' && view.issues.some(x=>x.severity==='error');
}

/** Preview one round, deduplicating identical suggestions. Reject every
 *  partial, conflicting, stale or oversized plan as a whole. */
export function previewPlan(snapshot,current,view) {
  if (snapshot!==current || !small(snapshot) || !analysis(view,false)) return null;
  const changes=[];
  for (const issue of view.issues) {
    const s=issue.suggestion;
    if (s===null) continue;
    if (issue.severity!=='error' || !s || !small(s.before) || !small(s.after) || !s.after) return null;
    const pos=previewSuggestion(snapshot,current,s);
    if (!pos) return null;
    const {start,end,before,after}=pos;
    if (changes.some(x=>x.start===start && x.end===end && x.after===after && x.before===before)) continue;
    if (changes.length===8 || changes.some(x=>start===end || x.start===x.end
        ? start<=x.end && x.start<=end : start<x.end && x.start<end)) return null;
    changes.push({start,end,before,after});
  }
  if (!changes.length) return null;
  changes.sort((a,b)=>a.start-b.start);
  let changed='', cursor=0;
  for (const edit of changes) {
    changed+=snapshot.slice(cursor,edit.start)+edit.after;
    cursor=edit.end;
  }
  changed+=snapshot.slice(cursor);
  return changed!==snapshot && small(changed) ? {changes,changed} : null;
}

// An offer is never a default edit. Bind the exact option and the exact
// snapshot independently of the selection echoed by the compiler adapter.
const numberWords=['zero','one','two','three','four','five','six','seven','eight','nine','ten',
  'eleven','twelve','thirteen','fourteen','fifteen','sixteen','seventeen','eighteen','nineteen','twenty'];
const operators={if_positive:' > 0',if_nonzero:' != 0',if_zero:' == 0',if_negative:' < 0'};
function allowed(issue,choice) {
  const {kind,before,after}=choice;
  if (issue.code==='chir_idx_out_of_bounds') {
    return /^index_[0-5]$/.test(kind) && /^-?[0-9]{1,18}$/.test(before) && after===kind.slice(6);
  }
  if (!/^[\p{L}_][\p{L}\p{N}_]*$/u.test(before)) return false;
  if (issue.code==='sema_mismatched_types') return Object.hasOwn(operators,kind) && after===before+operators[kind];
  if (issue.code!=='sema_undeclared_identifier' || issue.identifier!==before) return false;
  if (kind==='print_text') return after==='"'+before+'"';
  if (kind==='print_bool') return ['TRUE','FALSE','True','False'].includes(before) && after===before.toLowerCase();
  const n=Math.max(numberWords.indexOf(before),Array.from('零一二三四五六七八九十').indexOf(before));
  return kind==='print_number' && n>=0 && String(n)===after;
}

function menu(text,view) {
  if (!analysis(view,false) || view.issues.length!==1) return null;
  const issue=view.issues[0];
  if (issue.suggestion!==null || !Array.isArray(issue.choices) ||
      !issue.choices.length || issue.choices.length>6) return null;
  const origin=utf16Offsets(text,issue.range);
  if (!origin) return null;
  const options=[];
  for (const c of issue.choices) {
    if (!c || typeof c.kind!=='string' || !small(c.before) || !small(c.after) ||
        !small(c.title) || !small(c.reason) || !allowed(issue,c) ||
        options.some(x=>x.kind===c.kind || x.after===c.after)) return null;
    const edit=previewSuggestion(text,text,c);
    if (!edit || !small(edit.changed)) return null;
    if (c.kind.startsWith('index_')) {
      if (origin.start>=edit.start || origin.end<=edit.end ||
          !text.slice(origin.start,edit.start).trimEnd().endsWith('[') ||
          text.slice(edit.end,origin.end).trim()!==']') return null;
    } else if (origin.start!==edit.start || origin.end>edit.end) return null;
    if (options.length && (edit.start!==options[0].start || edit.end!==options[0].end)) return null;
    const {start,end,before,after}=edit;
    options.push({kind:c.kind,title:c.title,reason:c.reason,start,end,before,after});
  }
  return options;
}

function walkReview(snapshot,current,report,paused,selected) {
  if (snapshot!==current || !small(snapshot) || report?.schemaVersion!==1 ||
      report.mode!=='review' || report.executed!==false || report.state!==(paused?'needs_input':'verified') ||
      !index(report.maxRounds) || !report.maxRounds || report.maxRounds>3 || !Array.isArray(report.rounds) ||
      (!paused && !report.rounds.length) || report.rounds.length>report.maxRounds ||
      !index(report.appliedCount) || report.appliedCount>8) return null;
  const seen=new Set([snapshot]),rounds=[];
  let changed=snapshot,view=report.original,count=0,chosen=false;
  for (const step of report.rounds) {
    if (!step || typeof step!=='object') return null;
    let plan;
    if (Object.hasOwn(step,'selected')) {
      if (paused || !selected || step.selected!==selected || rounds.length+1!==report.rounds.length) return null;
      const option=menu(changed,view)?.find(c=>c.kind===selected);
      if (!option) return null;
      const {start,end,before,after}=option;
      plan={changes:[{start,end,before,after}],changed:changed.slice(0,start)+after+changed.slice(end)};
      chosen=true;
    } else {
      plan=previewPlan(changed,changed,view);
    }
    if (!plan || seen.has(plan.changed) || plan.changes.length!==step.appliedCount ||
        step.verification?.libraryVersion!==view.libraryVersion) return null;
    count+=plan.changes.length;
    if (count>8) return null;
    rounds.push(plan);
    changed=plan.changed;
    seen.add(changed);
    view=step.verification;
  }
  if (count!==report.appliedCount || (selected!==null)!==chosen) return null;
  if (paused) {
    if (count>=8 || rounds.length>=report.maxRounds) return null;
    if(paused==='argument'){
      const argument=argumentPrompt(changed,changed,view);
      if(!argument || view.libraryVersion!==report.original?.libraryVersion)return null;
      // A draft must still be independently compiled. Keep earlier edits
      // bound to the same snapshot and never expose a generic edit command.
      return Object.freeze({argument,propose(text,value){
        if(text!==snapshot)return null;
        const edit=argument.edit(changed,value);
        if(!edit)return null;
        const copy=changed.slice(0,edit.start)+edit.after+changed.slice(edit.end);
        if(seen.has(copy) || !small(copy))return null;
        const prior=rounds.map(p=>({changed:p.changed,changes:p.changes.map(c=>({...c}))}));
        return {rounds:[...prior,{changed:copy,changes:[edit]}],changed:copy};
      }});
    }
    const choices=menu(changed,view);
    return choices ? {rounds,choices} : null;
  }
  return analysis(view,true) ? {rounds,changed} : null;
}

/** Only when the last checked copy needs one explicit argument.
 *  propose(currentText, answer) returns a DRAFT, not a compile result. */
export function previewArgument(snapshot,current,report) {
  return walkReview(snapshot,current,report,'argument',null);
}

/** Display options from a paused review without selecting any of them.
 *  Ranges refer to the last temporary copy, never the original editor. */
export function previewChoices(snapshot,current,report) {
  return walkReview(snapshot,current,report,true,null);
}

/** Reconstruct a verified report from a trusted invocation. If the user
 *  chose a meaning, pass their saved key, never a value read from the report. */
export function previewReview(snapshot,current,report,selected=null) {
  return walkReview(snapshot,current,report,false,selected);
}
