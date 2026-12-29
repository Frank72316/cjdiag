"""Verify bounded reviews with real cjc and an independent UTF-16 editor. Never run submitted code."""
import argparse
from collections import Counter
import json
from pathlib import Path
import subprocess
import sys
from tempfile import TemporaryDirectory

sys.dont_write_bytecode = True
from repair_checks import apply, command, ROOT
from review_cases import CASES


def edits(view):
    unique = {}
    for issue in view['issues']:
        edit = issue['suggestion']
        if edit is not None:
            key = json.dumps([edit['range'], edit['before'], edit['after']], sort_keys=True)
            unique[key] = edit
    return sorted(unique.values(), key=lambda e: (e['range']['start']['line'], e['range']['start']['character']),
                  reverse=True)


def inspect(program, folder, case, interop, editor):
    p = subprocess.run([program, '--json', '--review', '--stdin'], input=case.source.encode('utf-8'),
                       cwd=folder, capture_output=True, timeout=220)
    assert p.returncode == (0 if case.state == 'already_passed' else 1) and not p.stderr, p.stdout[:280]
    data = json.loads(p.stdout)
    assert data['schemaVersion'] == 1 and data['executed'] is False and data['mode'] == 'review'
    assert data['state'] == case.state and data['maxRounds'] == 3, (data['state'], case.state)
    assert len(data['rounds']) == len(case.steps) <= 3, (data['rounds'], case.steps)
    assert data['appliedCount'] == sum(n for _, n in case.steps) <= 8
    sources = [case.source, *(s for s, _ in case.steps)]
    views = [data['original'], *(r['verification'] for r in data['rounds'])]
    expected_reason = {'bounds': '有效下标是 0 到 2', 'empty_array': '数组为空', 'negative_index': '负数',
                       'too_large': '-128 到 127', 'negative_unsigned': '0 到 255'}.get(case.name)
    if expected_reason:
        assert any(expected_reason in issue['reason'] for issue in views[0]['issues']), expected_reason
    raw = []
    for index, (text, view) in enumerate(zip(sources, views)):
        success = index == len(case.steps) and case.state in ('verified', 'already_passed')
        assert view['status'] == ('compile_passed' if success else 'compile_failed'), view['status']
        assert not {'source', 'proposedSource', 'stderr', 'stdout', 'path'} & set(view)
        if index < len(case.steps):
            expected, n = case.steps[index]
            changes = edits(view)
            assert len(changes) == data['rounds'][index]['appliedCount'] == n, changes
            replay = text
            for change in changes:
                replay = apply(replay, change)
            assert expected == replay, (expected, replay)
        elif case.state == 'needs_input':
            assert edits(view) == [], edits(view)
        # Independently compile every snapshot. Do not use the library's analysis
        # or suggestions as the expected input to another consuming editor.
        path = folder / 'input.cj'
        path.write_bytes(text.encode('utf-8'))
        compiler = command(['cjc', '--diagnostic-format=json', '--error-count-limit', '8',
                            'input.cj', '-o', f'check-{case.name}-{index}'], folder)
        assert compiler.returncode == view['exitCode'] and (compiler.returncode == 0) == success
        assert path.read_bytes() == text.encode('utf-8')
        raw.append(dict(source=text, stderr=(compiler.stderr + compiler.stdout).decode('utf-8'),
                        exitCode=compiler.returncode))
    if editor is not None:
        editor.append(dict(case=case.name, report=data, sources=sources))
    if interop is not None:
        interop.append(dict(case=case.name, state=case.state, snapshots=raw,
                            edits=[n for _, n in case.steps]))
    return dict(case=case.name, state=data['state'], changes=[n for _, n in case.steps],
                originalExit=views[0]['exitCode'], finalExit=views[-1]['exitCode'])


def write(path, payload):
    if path:
        with path.open('x', encoding='utf-8', newline='\n') as f:
            json.dump(payload, f, ensure_ascii=False, indent=2)
            f.write('\n')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--cli', type=Path, help='Already built trusted cjdiag executable (optional)')
    parser.add_argument('--interop', type=Path, help='New file of fixed test inputs and cjc output for external replay')
    parser.add_argument('--editor', type=Path, help='New file of CLI reports and exact texts for adapter tests')
    parser.add_argument('--report', type=Path, help='New file for a summary without source code')
    args = parser.parse_args()
    if not __debug__:
        raise SystemExit('Run without -O so all checks are active')
    assert len(set(c.name for c in CASES)) == len(CASES)
    captures = [] if args.interop else None
    editor = [] if args.editor else None
    with TemporaryDirectory(prefix='cjdiag-review-') as tmp:
        folder = Path(tmp)
        if args.cli:
            program = args.cli.resolve(strict=True)
        else:
            subprocess.run([sys.executable, '-B', ROOT / 'scripts/build-cli.py', '--out', folder / 'bin'],
                           check=True, cwd=ROOT, timeout=180)
            program = folder / 'bin' / ('cjdiag.exe' if sys.platform == 'win32' else 'cjdiag')
        version = command(['cjc', '--version'], folder).stdout.decode().splitlines()
        rows, failed = [], []
        for case in CASES:
            try:
                rows.append(inspect(program, folder, case, captures, editor))
            except (AssertionError, KeyError, ValueError) as exc:
                failed.append(case.name)
                print('FAIL', case.name, str(exc)[:320], flush=True)
        if failed:
            raise SystemExit('Failed ' + str(len(failed)) + ' reviews: ' + ', '.join(failed))
        states = Counter(row['state'] for row in rows)
        total = sum(len(r['changes']) for r in rows)
        print('PASS', len(rows), 'bounded reviews,', total, 'steps,', len(rows) + total,
              'independently compiled snapshots. No example executed.')
        print(dict(states))
        write(args.editor, dict(kind='cjdiag-review-editor-v1', cases=editor))
        write(args.interop, dict(kind='cjdiag-review-v1', compiler=version, cases=captures))
        write(args.report, dict(compiler=version, scope='developer regression, no program executed',
                                counts=states, cases=rows))


if __name__ == '__main__':
    main()
