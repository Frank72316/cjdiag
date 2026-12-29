"""Exercise the installed command using only local, author-written programs."""
import json
import os
from pathlib import Path
import shutil
import subprocess
from threading import Timer


def install_binary(built, directory, manifest):
    directory.mkdir(parents=True, exist_ok=False)
    target = directory / ('cjdiag.exe' if os.name == 'nt' else 'cjdiag')
    # The manifest must be in place before Windows first starts this image.
    if os.name == 'nt':
        shutil.copyfile(manifest, directory / 'cjdiag.exe.manifest')
    shutil.copy2(built, target)
    return target


def check_cli(program, folder, version):
    """Check file, pipe, demo, compiler and user error paths. Never run a submitted binary."""
    def expect(ok, message):
        if not ok:
            raise RuntimeError(message)

    def invoke(*flags, rc=1, data=b'', environment=None):
        p = subprocess.run([program, *flags], cwd=folder, input=data, capture_output=True,
                           env=environment, timeout=110)
        expect(p.returncode == rc and not p.stderr,
               f'{flags!r} expected {rc}, got {p.returncode}: {p.stdout[:240]!r} {p.stderr[:240]!r}')
        output = p.stdout.decode('utf-8')
        if '--json' not in flags:
            return output
        report = json.loads(output)
        expect(report['schemaVersion'] == 1, 'Unexpected CLI output')
        if rc == 2:
            expect('error' in report, 'Missing CLI error message')
        else:
            expect(report['executed'] is False, 'The command must not run source')
            expect(report['original']['libraryVersion'] == version, 'CLI and library versions differ')
            if '--review' in flags:
                expect(report['mode'] == 'review' and report['maxRounds'] == 3, 'Expected bounded review')
            else:
                expect(report['verificationRequested'] == ('--verify' in flags or '--verify-all' in flags), 'Incorrect verification flag')
        return report

    expect(invoke('--version', rc=0).strip() == version, 'CLI --version')
    expect('--verify' in invoke('--help', rc=0), 'CLI usage')
    report = invoke('--json', '--verify', '--demo')
    edit = report['original']['issues'][0]['suggestion']
    expect((edit['before'], edit['after']) == ('three', '3'), 'Demo edit')
    expect(report['verification']['status'] == 'compile_passed', 'Demo recompile')
    preview = invoke('--verify', '--diff', '--demo')
    expect('-     let count: Int64 = three' in preview and '+     let count: Int64 = 3' in preview and
           'println(count)' not in preview, 'Expected only the changed line')
    loop = invoke('--json', '--verify-all', '--stdin',
                  data=b'main(){for (unsafe in [1,2]){println(unsafe)}}\n')
    first = loop['original']['issues'][0]
    expect(first['code'] == 'parse_expected_pattern' and 'unsafe' in first['reason'] and
           'item' in first['action'] and first['suggestion'] is None and loop['verification'] is None,
           'Reserved loop variable requires a consistent rename')
    same_line = b'main(){let n:Int64=three; let b:Bool=True;println(n);println(b)}\n'
    diff = invoke('--verify-all', '--diff', '--stdin', data=same_line)
    expect(diff.count('+ main()') == 1 and 'n:Int64=3; let b:Bool=true' in diff, 'Grouped diff')
    expect('println(n);println(b)' not in invoke('--verify-all', '--stdin', data=same_line), 'Default leaked a line')
    invoke('--verify', '--json', '--diff', '--demo', rc=2)
    invoke('--diff', '--demo', rc=2)
    exercise = folder / '练习 & 检查 s'
    exercise.mkdir()
    source = exercise / '第 1 题.cj'
    raw = 'main() {\r\n    let 张数: Int16 = twelve\r\n    println(张数)\r\n}\r\n'.encode()
    source.write_bytes(raw)
    printed = invoke('--verify', source)
    expect('twelve → 12' in printed and '建议副本已重新编译通过' in printed, printed)
    expect(source.read_bytes() == raw and list(exercise.iterdir()) == [source], 'Changed the original folder')
    report = invoke('--json', source)
    expect(report['verification'] is None and report['original']['status'] == 'compile_failed', 'Implicit retry')
    good = 'main() { println("已编译，未运行") }\n'.encode()
    data = invoke('--json', '--verify', '--stdin', data=good, rc=0)
    expect(data['original']['status'] == 'compile_passed' and data['verification'] is None,
           'Retry on successful input')
    multiple = b'main() { let n: Int64 = three; println(n); println(missing) }\n'
    data = invoke('--json', '--verify', '--stdin', data=multiple)
    expect(data['original']['diagnosticCount'] == 2 and data['verification']['status'] == 'compile_failed'
           and data['verification']['issues'][0]['identifier'] == 'missing', 'Second error was lost')
    data = invoke('--json', '--verify', '--stdin', data=b'main() { println(unknown) }\n')
    expect(data['verification'] is None and data['original']['issues'][0]['suggestion'] is None,
           'Guessed an unknown name')
    expect('println("unknown")' in data['original']['issues'][0]['action'], 'No contextual output hint')
    data = invoke('--json', '--verify', '--stdin',
                  data=b'main() { let a = ArrayList<Int64>(); println(a.size) }')
    expect('import std.collection.ArrayList' in data['original']['issues'][0]['action']
           and data['verification']['status'] == 'compile_passed', 'Missing standard library fix')
    double = b'main() { let n: Int64 = three; let ok: Bool = False; println(n); println(ok) }\n'
    first = invoke('--json', '--verify', '--stdin', data=double)
    expect(first['planState'] == 'first' and first['appliedCount'] == 1 and
           first['verification']['status'] == 'compile_failed', 'Expected just the first edit')
    all_edits = invoke('--json', '--verify-all', '--stdin', data=double)
    expect(all_edits['planState'] == 'ready' and all_edits['appliedCount'] == 2 and
           all_edits['verification']['status'] == 'compile_passed', 'Both edits on original coordinates')
    duplicate = b'main() { let a: HashSet<Int64> = HashSet<Int64>(); println(a.size) }\n'
    combined = invoke('--json', '--verify-all', '--stdin', data=duplicate)
    expect(combined['original']['diagnosticCount'] == 2 and combined['appliedCount'] == 1
           and combined['verification']['status'] == 'compile_passed', 'Duplicate inserts')
    conflict = b'main() { let a=HashSet<Int64>(); let b=ArrayList<Int64>(); println(a.size+b.size) }\n'
    skipped = invoke('--json', '--verify-all', '--stdin', data=conflict)
    expect(skipped['planState'] == 'overlap' and skipped['appliedCount'] == 0 and
           skipped['verification'] is None, 'Conflicting inserts were applied')
    invoke('--json', '--verify-all', '--verify', '--demo', rc=2)
    for mode in ['--verify', '--verify-all']:
        invoke('--json', '--review', mode, '--demo', rc=2)
    multi = invoke('--json', '--review', '--demo')
    expect(multi['state'] == 'verified' and multi['appliedCount'] == 6 and
           [s['appliedCount'] for s in multi['rounds']] == [4, 2], 'Expected two-stage demo')
    expect(multi['rounds'][-1]['verification']['status'] == 'compile_passed', 'Review did not finish')
    timeline = invoke('--diff', '--review', '--demo')
    expect('第 2 轮' in timeline and '+     var count: Int64 = 3' in timeline and
           'println("中文，标点！")' in timeline, 'Missing changes in review')
    clean = invoke('--json', '--review', '--stdin', data=b'main(){println(42)}', rc=0)
    expect(clean['state'] == 'already_passed' and not clean['rounds'], 'Extra clean check')
    unsure = folder / '待确认.cj'
    original = 'main() { println（three） }'.encode('utf-8')
    unsure.write_bytes(original)
    pending = invoke('--json', '--review', unsure)
    expect(pending['state'] == 'needs_input' and pending['appliedCount'] == 2 and
           'println(3)' in pending['rounds'][0]['verification']['issues'][0]['action'] and
           unsure.read_bytes() == original, 'Never accept a partial proposal')
    for invalid in [b'', b'\0', b'   ', b'\xff', b'x' * 65537]:
        invoke('--json', '--stdin', data=invalid, rc=2)
    for extra in [[], ['--demo', '--stdin'], ['--demoo'], [source, source],
                  ['--stdin', source], ['missing.cj'], ['config.txt']]:
        invoke('--json', *extra, rc=2)
    invoke('--json', '--demo', rc=2, environment={**os.environ, 'CANGJIE_HOME': str(folder / 'absent')})
    # Interactive mode must require a real decision and re-read the original
    # file before applying a selection. It must not read source and choice
    # from the same input stream.
    pick = exercise / '选择意图.cj'
    original = 'main(){ println(three) }'.encode()
    pick.write_bytes(original)
    for key, name, rendered in [(b'1\n', 'print_number', 'println(3)'),
                                (b'2\r\n', 'print_text', 'println("three")')]:
        output = invoke('--review', '--diff', '--ask', pick, data=key)
        expect('[1]  输出数字 3' in output and '[2]  输出文字 three' in output and
               '已按你的选择复编  ' + name in output and rendered in output, 'Wrong interactive choice')
    for key in [b'', b'0\n', b'\n']:
        output = invoke('--review', '--ask', pick, data=key)
        expect('未选择改法' in output and '已按你的选择' not in output, 'Missing explicit decision')
    expect('未选择改法' in invoke('--review', '--ask', pick, rc=2, data=b'1foo\n'), 'Invalid answer accepted')
    invoke('--ask', pick, rc=2)
    invoke('--json', '--review', '--ask', pick, rc=2)
    invoke('--review', '--ask', '--stdin', data=original, rc=2)
    invoke('--review', '--ask', '--choose=print_text', pick, rc=2)
    expect(pick.read_bytes() == original, 'Interactive mode changed input')
    with subprocess.Popen([program, '--review', '--ask', pick], cwd=folder, stdin=subprocess.PIPE,
                          stdout=subprocess.PIPE, stderr=subprocess.PIPE) as proc:
        guard = Timer(90, proc.kill)
        guard.start()
        try:
            ready = False
            for line in proc.stdout:
                if '输入 1 到'.encode() in line:
                    ready = True
                    pick.write_bytes(original + b' ')
                    break
            tail, err = proc.communicate(b'1\n', timeout=60)
            expect(ready and proc.returncode == 2 and not err and '文件已经变化'.encode() in tail and
                   pick.read_bytes() == original + b' ', 'Used a stale file after prompting')
        finally:
            guard.cancel()
    print('PASS  interactive CLI: numeric/text, CRLF, cancellation, invalid input and stale file')
    # Use the known CLI's --version output instead of installing a second SDK.
    # It cannot satisfy the compiler version contract.
    other = folder / 'other-sdk'
    (other / 'bin').mkdir(parents=True)
    shutil.copy2(program, other / 'bin' / ('cjc.exe' if os.name == 'nt' else 'cjc'))
    invoke('--json', '--demo', rc=2, environment={**os.environ, 'CANGJIE_HOME': str(other)})
    invoke('--json', '--demo', rc=2, environment={k: v for k, v in os.environ.items() if k != 'CANGJIE_HOME'})
    print('PASS  CLI: Unicode paths, unchanged sources, demo, pipe, second error, no guess, merge, duplicates, conflicts, invalid inputs')
