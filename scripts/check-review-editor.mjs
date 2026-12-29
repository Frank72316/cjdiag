// Only the reviewed developer fixtures produced by scripts/check-review.py.
import assert from 'node:assert/strict';
import {readFile} from 'node:fs/promises';
import {previewPlan,previewReview} from '../adapters/editor.mjs';

const data=JSON.parse(await readFile(process.argv[2],'utf8'));
assert.equal(data.kind,'cjdiag-review-editor-v1');
assert.ok(data.cases.length>0);
let good=0,steps=0;
for (const {report,sources,case:name} of data.cases) {
  const [start]=sources;
  assert.equal(report.rounds.length+1,sources.length,name);
  assert.equal(previewReview(start,start+' ',report),null,name);
  let view=report.original;
  for (const [i,step] of report.rounds.entries()) {
    const plan=previewPlan(sources[i],sources[i],view);
    assert.equal(plan?.changed,sources[i+1],name);
    assert.equal(plan.changes.length,step.appliedCount,name);
    assert.equal(previewPlan(sources[i],sources[i]+' ',view),null,name);
    view=step.verification;
    steps++;
  }
  const result=previewReview(start,start,report);
  if (report.state==='verified') {
    assert.equal(result?.changed,sources.at(-1),name);
    assert.deepEqual(result.rounds.map(s=>s.changed),sources.slice(1),name);
    good++;
  } else assert.equal(result,null,name);
}
assert.ok(good>0 && good<data.cases.length && steps>good);
console.log('PASS editor replay:',data.cases.length,'reviews,',steps,'steps,',good,'compiled copies.');
