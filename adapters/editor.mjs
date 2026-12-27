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
