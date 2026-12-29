"""Batch consumer tests. Only known example inputs are compiled, never run."""
import json
import os
from pathlib import Path
import shutil
import subprocess


def check_batch(program, folder, version, manifest):
    stage = folder / 'batch-check'
    stage.mkdir()
    dest = stage / ('cjdiag-batch.exe' if os.name == 'nt' else 'cjdiag-batch')
    if os.name == 'nt':
        shutil.copyfile(manifest, stage / 'cjdiag-batch.exe.manifest')
    shutil.copy2(program, dest)

    def run(rc, *args):
        p = subprocess.run([dest, *args], cwd=stage, timeout=90, capture_output=True,
                           stdin=subprocess.DEVNULL, encoding='utf-8', errors='strict')
        if p.returncode != rc or p.stderr:
            raise SystemExit(f'batch exit {p.returncode}, expected {rc}\n{p.stdout}\n{p.stderr}')
        return p.stdout

    def read(rc, *args):
        return json.loads(run(rc, '--json', *args))

    inputs = {
        '正常.cj': b'main() { println(5) }\n',
        'same name.cj': b'main() {\r\n    let count: Int64 = three\r\n    println(count)\r\n}\r\n',
        'bad.cj': b'\xff\xfe',
        'too-big.cj': b'x' * 65537,
        'empty.cj': b'  \n\t',
        'ignored.txt': b'main() { println(9) }\n',
        'nested/same name.cj': b'main() { println(7) }\n',
        'secret.cj': b'main() { println("DO_NOT_ECHO_12839") }\n',
    }
    for name, data in inputs.items():
        (stage / name).parent.mkdir(exist_ok=True)
        (stage / name).write_bytes(data)
    (stage / 'directory.cj').mkdir()

    def expect(value, info):
        if not value:
            raise SystemExit('Batch contract: ' + info)

    expect('cjdiag-batch' in run(0), 'help')
    demo = read(1, '--demo')
    expect(demo == dict(schemaVersion=1, libraryVersion=version, executed=False, total=3, passed=1, failed=2,
                        unchecked=0, items=[dict(index=1,status='compile_passed',firstErrorLine=0),
                        dict(index=2,status='compile_failed',firstErrorLine=2),
                        dict(index=3,status='compile_failed',firstErrorLine=3)]), 'demo')
    expect('正常.cj' in run(0, '正常.cj'), 'Unicode file name')
    expect('第 2 行' in run(1, '正常.cj', 'same name.cj'), 'line number')
    mixed = read(2, 'same name.cj', 'empty.cj', 'nested/same name.cj', 'absent.cj',
                 'bad.cj', 'too-big.cj', 'secret.cj', 'ignored.txt')
    expect([mixed[k] for k in ('passed','failed','unchecked','executed')]==[2,1,5,False], 'mixed counts')
    expect([r['status'] for r in mixed['items']]==['compile_failed','input_error','compile_passed',
        'input_error','input_error','input_error','compile_passed','input_error'], 'order')
    expect([r['index'] for r in mixed['items']]==list(range(1,9)), 'ordinals')
    expect(all(x not in json.dumps(mixed) for x in ['secret','same name','DO_NOT_ECHO','three','.cj']), 'privacy')
    expect('\u202a' not in run(2, 'a\u202a.cj') and '\x9b' not in run(2, 'b\x9b.cj'), 'display controls')
    expect(read(2, 'directory.cj')['unchecked']==1, 'directory rejected')
    expect(read(2)['error']=='file_count' and read(2,*(['正常.cj']*9))['error']=='file_count','file limits')
    if os.name != 'nt':
        (stage / 'linked.cj').symlink_to(stage / '正常.cj')
        expect(read(2, 'linked.cj')['unchecked']==1, 'symlink rejected')
    expect(all((stage/k).read_bytes()==v for k,v in inputs.items()), 'original files cannot change')
    print('PASS  batch: 1-8 independent files, Chinese and duplicate names, errors, privacy and unchanged inputs')
