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
        "word.cj": "main() { println(three) }\n".encode('utf-8'),
        "name.cj": "main() {\n    println(currentPoints)\n}\n".encode('utf-8'),
        "bounds.cj": "main() {\n    let scores = [81, 94, 66]\n    println(scores[3])\n}\n".encode('utf-8'),
        "rule.cj": "main() {\n    let balance: Int64 = -1\n    if (balance) { println(1) }\n}\n".encode('utf-8'),
        "missing.cj": "func greet(friend: String): String { friend }\nmain() { println(greet()) }\n".encode('utf-8'),
        "plural.cj": "func add(a: Int64, b: Int64): Int64 { a + b }\nmain() { println(add()) }\n".encode('utf-8'),
        "punct.cj": "main() { println（\"hello\"） }\n".encode('utf-8'),
        "latin.cj": "main() {\n    let ss = 5\n    println(SS)\n}\n".encode('utf-8'),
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
    detail = run(1, '--demo')
    expect('three → 3' in detail and '对照第 1 行声明' in detail and 'add 的第 2 个参数 b（Int64）' in detail,
           'missing explicit edit or parameter')
    paths = ('word.cj','name.cj','bounds.cj','rule.cj','missing.cj','plural.cj','punct.cj','latin.cj')
    text = run(1, *paths)
    expect(all(marker in text for marker in ('输出数字 3 用 3', '输出文字 three 用 "three"', '若要读取变量',
           '可用下标为 0 到 2', 'balance > 0', 'balance != 0', 'balance == 0', 'balance < 0',
           'greet 的第 1 个参数 friend（String）', '对照第 1 行。核对函数声明', '（ → (', 'SS → ss')),
           'contextual next steps')
    expect('add 的第' not in text and 'currentPoints →' not in text, 'do not guess missing values or identifiers')
    safe = run(1, '--json', *paths)
    items = json.loads(safe)['items']
    expect(all(set(x)=={'index','status','firstErrorLine'} for x in items) and len(items)==8 and
           not any(s in safe for s in ('balance','currentPoints','friend','.cj','three','输出','Int64')),
           'no hints or project content in summary')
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
    expect('\u200b' not in run(2, 'a\u200b.cj') and '\u2066' not in run(2, 'b\u2066.cj'), 'invisible text suppressed')
    expect(read(2, 'directory.cj')['unchecked']==1, 'directory rejected')
    expect(read(2)['error']=='file_count' and read(2,*(['正常.cj']*9))['error']=='file_count','file limits')
    from check_together import check_together
    check_together(stage, run, version)
    if os.name != 'nt':
        (stage / 'linked.cj').symlink_to(stage / '正常.cj')
        expect(read(2, 'linked.cj')['unchecked']==1, 'symlink rejected')
        expect(read(2, '--together', 'linked.cj', 'word.cj')['error']=='input_error','combined symlink rejected')
    expect(all((stage/k).read_bytes()==v for k,v in inputs.items()), 'original files cannot change')
    print('PASS  batch: 1-8 independent files, next steps for 10 failures, duplicate names, unchanged JSON and original files')
