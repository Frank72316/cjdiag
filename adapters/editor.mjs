// Optional browser / Node.js adapter for Analysis.toJson() schemaVersion 1.
// It never edits a document. Pair the report with the exact compiled snapshot.
// A range is half-open and expressed in zero-based UTF-16 line coordinates.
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

/** Reconstruct only a finished --review --json from a trusted invocation.
 *  Intermediate coordinates always refer to that round's own input. */
export function previewReview(snapshot,current,report) {
  if (snapshot!==current || !small(snapshot) || report?.schemaVersion!==1 ||
      report.mode!=='review' || report.executed!==false || report.state!=='verified' ||
      !index(report.maxRounds) || report.maxRounds>3 || !Array.isArray(report.rounds) ||
      !report.rounds.length || report.rounds.length>report.maxRounds ||
      !index(report.appliedCount) || report.appliedCount>8) return null;
  const seen=new Set([snapshot]),rounds=[];
  let changed=snapshot, view=report.original, count=0;
  for (const step of report.rounds) {
    const plan=previewPlan(changed,changed,view);
    if (!plan || seen.has(plan.changed) || plan.changes.length!==step?.appliedCount ||
        step.verification?.libraryVersion!==view.libraryVersion) return null;
    count+=plan.changes.length;
    if (count>8) return null;
    rounds.push(plan);
    changed=plan.changed;
    seen.add(changed);
    view=step.verification;
  }
  return count===report.appliedCount && analysis(view,true) ? {rounds,changed} : null;
}
