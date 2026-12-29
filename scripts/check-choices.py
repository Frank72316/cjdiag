"""Compile only trusted fixtures. Check each meaning in isolation, without running it."""
import argparse
import json
from pathlib import Path
import subprocess
import sys
from tempfile import TemporaryDirectory

sys.dont_write_bytecode = True
from repair_checks import apply, command, ROOT
from choice_cases import CASES, BLOCKED


def write(path, payload):
    if path:
        with path.open('x', encoding='utf-8', newline='\n') as f:
            json.dump(payload, f, ensure_ascii=False, indent=2)
            f.write('\n')


def ask(cli, folder, source, *args, code=1):
    p = subprocess.run([cli, '--stdin', '--json', *args], input=source.encode(),
                       capture_output=True, cwd=folder, timeout=180)
    assert p.returncode == code and not p.stderr, (p.returncode, p.stdout[:200], p.stderr[:160])
    return json.loads(p.stdout)


def independent(folder, text, expect):
    path = folder / 'input.cj'
    path.write_bytes(text.encode('utf-8'))
    p = command(['cjc', '--diagnostic-format=json', '--error-count-limit', '8',
                 'input.cj', '-o', 'snapshot'], folder)
    assert p.returncode == expect and path.read_bytes() == text.encode(), (expect, p.returncode, p.stderr[:180])
    return dict(source=text, exitCode=p.returncode, stderr=(p.stderr + p.stdout).decode('utf-8'))


def inspect(cli, folder, case):
    paused = ask(cli, folder, case.source, '--review')
    assert paused['state'] == 'needs_input' and not paused['executed']
    prior = paused['rounds']
    assert len(prior) == int(case.source != case.shown)
    view = prior[-1]['verification'] if prior else paused['original']
    assert view['diagnosticCount'] == 1 and view['status'] == 'compile_failed'
    issue = view['issues'][0]
    assert issue['suggestion'] is None
    options = issue['choices']
    assert [opt['kind'] for opt in options] == list(case.outcomes)
    assert all(opt['title'] and opt['reason'] for opt in options)
    raw = independent(folder, case.shown, view['exitCode'])
    answers = {}
    for opt in options:
        key = opt['kind']
        proposed = apply(case.shown, opt)
        assert proposed == case.outcomes[key], (key, proposed)
        report = ask(cli, folder, case.source, '--review', '--choose=' + key)
        assert not report['executed'] and report['state'] == 'verified'
        assert report['original'] == paused['original'] and report['rounds'][:-1] == prior
        assert report['appliedCount'] == paused['appliedCount'] + 1 <= 8
        final = report['rounds'][-1]
        assert final['appliedCount'] == 1 and final['selected'] == key
        assert final['verification']['status'] == 'compile_passed'
        assert final['verification']['exitCode'] == 0
        independent(folder, proposed, 0)
        answers[key] = dict(report=report, expected=proposed)
    return dict(case=case.name, source=case.source, paused=paused, answers=answers), dict(
        case=case.name, snapshot=raw, expected=case.outcomes)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--cli', type=Path)
    parser.add_argument('--editor', type=Path, help='CLI reports and snapshots for adapter replay')
    parser.add_argument('--interop', type=Path, help='Raw compiler output for independent Doctor replay')
    parser.add_argument('--report', type=Path, help='Counts and option names without source text')
    args = parser.parse_args()
    assert len(CASES) == len({c.name for c in CASES}) and not set(BLOCKED).intersection(c.name for c in CASES)
    with TemporaryDirectory(prefix='cjdiag-intent-') as tmp:
        folder = Path(tmp)
        if args.cli:
            program = args.cli.resolve()
        else:
            subprocess.run([sys.executable, '-B', ROOT / 'scripts/build-cli.py', '--out', folder / 'bin'],
                           check=True, cwd=ROOT, timeout=180)
            program = folder / 'bin' / ('cjdiag.exe' if sys.platform == 'win32' else 'cjdiag')
        compiler = command(['cjc', '--version'], folder).stdout.decode().splitlines()
        version = command([program, '--version'], folder).stdout.decode().strip()
        editor, raw, failed = [], [], []
        for case in CASES:
            try:
                row, record = inspect(program, folder, case)
                editor.append(row)
                raw.append(record)
            except (AssertionError, KeyError, ValueError) as exc:
                failed.append(case.name)
                print('FAIL', case.name, str(exc)[:250], flush=True)
        for name, source in BLOCKED.items():
            data = ask(program, folder, source, '--review')
            view = data['original']
            assert view['status'] == 'compile_failed' and view['parseState'] == 'complete', name
            assert not any(item.get('choices') for item in view['issues']), name
            assert not any('selected' in item for item in data['rounds']), name
            raw.append(dict(case=name, snapshot=independent(folder, source, view['exitCode']), expected={}))
        if failed:
            raise SystemExit('Failed: ' + ', '.join(failed))
        first = CASES[0].source
        for args_ in [('--choose=print_text',), ('--review', '--choose='),
                      ('--review', '--choose=print_text', '--choose=print_number'),
                      ('--review', '--choose=if_positive'), ('--review', '--choose=missing')]:
            error = ask(program, folder, first, *args_, code=2)
            assert error.get('state') != 'verified' and 'rounds' not in error
        total = sum(len(c.outcomes) for c in CASES)
        write(args.editor, dict(kind='cjdiag-choice-editor-v1', cases=editor))
        write(args.interop, dict(kind='cjdiag-choice-v1', compiler=compiler, cases=raw))
        write(args.report, dict(compiler=compiler, library=version, scope='developer regression, no program executed',
                                cases={c.name: list(c.outcomes) for c in CASES}, selections=total,
                                withheld=list(BLOCKED)))
        print('PASS', len(CASES), 'menus,', total, 'explicit selections independently recompiled,',
              len(BLOCKED), 'cases with no menu, 5 invalid selections rejected. No user program executed.')


if __name__ == '__main__':
    main()
