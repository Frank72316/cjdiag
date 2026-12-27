// Replay only JSON, never launch a compiler or run any program in the file.
import assert from 'node:assert/strict';
import {readFile} from 'node:fs/promises';
import {createHash} from 'node:crypto';
import {previewSuggestion,utf16Offsets} from '../adapters/editor.mjs';

assert.equal(process.argv.length,3,'Usage: node scripts/check-editor.mjs layout-interop.json');
const inputs=JSON.parse(await readFile(process.argv[2],'utf8'));
assert.equal(inputs.kind,'cjdiag-layout-v1');
assert.match(inputs.compiler[0],/^Cangjie Compiler: 1\.0\.5 \(/);
assert.equal(inputs.cases.length,128);
const specs=inputs.cases.map(r=>[r.case,r.layout,r.source,r.expected]);
assert.equal(inputs.fingerprint,'10e7deb5e1cd7cedc9d21420bc587f263013ec813a00152bee9f3752a9b32a15');
assert.equal(createHash('sha256').update(JSON.stringify(specs)).digest('hex'),inputs.fingerprint);
let changed=0,withheld=0;
for(const {source,issues,expected,exitCode} of inputs.cases){
  assert.equal(exitCode,1);
  assert.ok(issues.length);
  for(const issue of issues){
    for(const clue of issue.clues){
      const {start,end}=utf16Offsets(source,clue.range);
      assert.equal(source.slice(start,end),clue.name);
    }
  }
  if (expected===null){
    assert.ok(issues.every(i=>!i.suggestion));
    withheld++;continue;
  }
  const suggestion=issues[0].suggestion;
  const preview=previewSuggestion(source,source,suggestion);
  assert.equal(preview?.changed,expected);
  assert.equal(previewSuggestion(source,source+' ',suggestion),null);
  changed++;
}
assert.equal(changed,96);
assert.equal(withheld,32);
console.log('PASS 128 editor variants. 96 exact source previews, 96 stale snapshots rejected, 32 controls without edits.');
