"""Exercise what an outside consumer actually installs. Python 3.9+ and SDK 1.0.5."""
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import tempfile
import sys
sys.dont_write_bytecode = True
from cli_checks import check_cli, install_binary
from check_batch import check_batch

ROOT = Path(__file__).resolve().parents[1]
PROGRAM = Path('target/release/bin') / ('main.exe' if os.name == 'nt' else 'main')


def require(ok, detail):
    if not ok:
        raise SystemExit(detail)


def run(cmd, cwd, expected=0):
    p = subprocess.run(cmd, cwd=cwd, capture_output=True, encoding='utf-8', timeout=120,
                       errors='replace', stdin=subprocess.DEVNULL)
    if p.returncode != expected:
        raise SystemExit(f'{cwd.name} / {cmd[0]} exit {p.returncode} (expected {expected})\n{p.stdout}\n{p.stderr}')
    return p.stdout


def compiled(path):
    run(['cjpm', 'build', '--skip-script'], path)
    require((path / PROGRAM).is_file(), 'Consumer executable not found')
    return run([path / PROGRAM], path)


def fenced(text, language):
    return text.split(chr(96) * 3 + language + '\n', 1)[1].split(chr(96) * 3, 1)[0].strip()


def fresh_consumer(base, dependency):
    project = base / 'blank'
    project.mkdir()
    run(['cjpm', 'init', '--name', 'firstlook'], project)
    manifest = project / 'cjpm.toml'
    original = manifest.read_text(encoding='utf-8')
    require(original.count('[dependencies]') == 1, 'Check the SDK project template')
    manifest.write_text(original.replace('[dependencies]', '[dependencies]\n  ' + dependency), encoding='utf-8')
    main = project / 'src/main.cj'
    package = main.read_text(encoding='utf-8').splitlines()[0]
    main.write_text(package + '\n\n' + fenced(readme, 'cangjie') + '\n', encoding='utf-8')
    actual = compiled(project).strip()
    require(actual == fenced(readme, 'text'), 'README program output differs:\n' + actual)
    print('PASS  new cjpm project using the README only')
    adapter_doc = (ROOT / 'docs/compiler.md').read_text(encoding='utf-8')
    main.write_text(package + '\n\n' + fenced(adapter_doc, 'cangjie') + '\n', encoding='utf-8')
    result = compiled(project)
    require('three → 3' in result and 'square(3)' in result and '第 1 个参数 n' in result and
            '编译通过' in result, 'Compiler adapter guide differs:\n' + result)
    print('PASS  compiler guide with the same consumer dependency')
    review = (ROOT / 'examples/review/src/main.cj').read_text(encoding='utf-8')
    main.write_text(review.replace('package review', package, 1), encoding='utf-8')
    check = compiled(project)
    require('verified 2/3' in check and 'stale=true' in check and 'var count: Int64 = 3' in check,
            'Review example failed in a new consumer')
    print('PASS  multi-round review in fresh consumer')
    decisions = (ROOT / 'examples/decisions/src/main.cj').read_text(encoding='utf-8')
    main.write_text(decisions.replace('package decisions', package, 1), encoding='utf-8')
    verify_choices(compiled(project))
    print('PASS  explicit choice in fresh consumer')
    guide = (ROOT / 'docs/choices.md').read_text(encoding='utf-8')
    main.write_text(package + '\n\n' + fenced(guide, 'cangjie') + '\n', encoding='utf-8')
    require(compiled(project).strip() == fenced(guide, 'text'), 'Choices guide output does not match')
    print('PASS  choice guide with the same consumer dependency')
    arguments = (ROOT / 'examples/arguments/src/main.cj').read_text(encoding='utf-8')
    main.write_text(arguments.replace('package arguments', package, 1), encoding='utf-8')
    verify_arguments(compiled(project))
    print('PASS  typed argument prompt in fresh consumer')
    guide = (ROOT / 'docs/arguments.md').read_text(encoding='utf-8')
    main.write_text(package + '\n\n' + fenced(guide, 'cangjie') + '\n', encoding='utf-8')
    require(compiled(project).strip() == fenced(guide, 'text'), 'Argument guide output does not match')
    print('PASS  argument guide with the same consumer dependency')
    guide = (ROOT / 'docs/together.md').read_text(encoding='utf-8')
    main.write_text(package + '\n\n' + fenced(guide, 'cangjie') + '\n', encoding='utf-8')
    require(compiled(project).strip() == fenced(guide, 'text'), 'Together guide output does not match')
    print('PASS  multi-file program in fresh consumer')


def verify_arguments(output):
    require('第 2 个参数 b（Int64）' in output and 'println(add(2, 3))' in output and
            'invalid=true stale=true' in output, 'Argument prompt failed:\n' + output)


def verify_choices(output):
    require('print_number  输出数字 3' in output and 'print_text  输出文字 three' in output and
            'main() { println("three") }' in output and 'stale=true' in output,
            'Explicit choices example failed:\n' + output)


readme = (ROOT / 'README.md').read_text(encoding='utf-8')
dep = fenced(readme, 'toml')
version = re.search(r'(?m)^\s*version\s*=\s*"([^"]+)"', (ROOT / 'cjpm.toml').read_text()).group(1)
require(dep == 'cjdiag = { git = "https://gitcode.com/A72316/cjdiag.git", tag = "v' + version + '" }',
        'README must give a single GitCode dependency at the package version')
require('cjdiagVersion(): String { "' + version + '" }' in (ROOT / 'src/feedback.cj').read_text(encoding='utf-8'),
        'Version returned to consumers must match the manifest')
require(sys.argv[1:] in ([], ['--published']), 'Usage: check-examples.py [--published]')
with tempfile.TemporaryDirectory(prefix='cjdiag-consumer-') as folder:
    base = Path(folder)
    if sys.argv[1:] == ['--published']:
        fresh_consumer(base, dep)
    else:
        lib = base / 'cjdiag'
        shutil.copytree(ROOT / 'src', lib / 'src')
        shutil.copyfile(ROOT / 'cjpm.toml', lib / 'cjpm.toml')
        shutil.copytree(ROOT / 'examples', lib / 'examples', ignore=shutil.ignore_patterns('target', 'cjpm.lock'))
        fresh_consumer(base, 'cjdiag = { path = "../cjdiag" }')
        samples = lib / 'examples'
        for item in sorted(samples.iterdir()):
            if not item.is_dir():
                continue
            output = compiled(item)
            if item.name == 'cli':
                cli = install_binary(item / PROGRAM, base / '诊断 工具', item / 'cjdiag.exe.manifest')
                check_cli(cli, base, version)
            elif item.name == 'batch':
                check_batch(item / PROGRAM, base, version, item / 'cjdiag-batch.exe.manifest')
            elif item.name == 'arguments':
                verify_arguments(output)
            elif item.name == 'decisions':
                verify_choices(output)
            elif item.name == 'review':
                require('第 2 轮' in output and 'var count: Int64 = 3' in output and
                        'verified 2/3' in output and 'stale=true' in output, 'Review API example failed')
            elif item.name == 'singlefile':
                require(output.strip() == fenced(readme, 'text'), 'Unexpected compiled sample output')
                require((item / 'src/main.cj').read_text(encoding='utf-8').strip() ==
                        'package singlefile\n\n' + fenced(readme, 'cangjie'), 'README is out of sync')
            elif item.name == 'firstlook':
                require('cjdiag 已就绪' in output and 'Int64' in output and 'String' in output and
                        '"three" → 3' in output, 'Unexpected firstlook output')
            elif item.name == 'editor':
                actions, stale = map(json.loads, output.splitlines())
                require(len(actions) == 1 and stale == [], 'Stale or duplicate action')
                [action] = actions
                require(action['kind'] == 'quickfix' and 'command' not in action, 'Unexpected editor command')
                [change] = action['edit']['documentChanges']
                require(change['textDocument'] == {'uri': 'file:///project/main.cj', 'version': 7}, 'Document identity')
                [patch] = change['edits']
                require(patch == {'range': {'start': {'line': 0, 'character': 24},
                                              'end': {'line': 0, 'character': 29}}, 'newText': '3'},
                        'Unexpected UTF-16 edit')
            elif item.name == 'export':
                result = json.loads(output)['runs'][0]['results'][0]
                require(result['ruleId'] == 'sema_wrong_number_of_arguments', 'Unexpected SARIF rule')
                run([item / PROGRAM, 'missing'], item, 2)
            elif item.name == 'inspect':
                require(json.loads(output.splitlines()[0])['status'] == 'compile_failed', 'Expected saved error')
                run([item / PROGRAM, 'absent.json', '1'], item, 2)
                run([item / PROGRAM, 'slice.json', 'invalid'], item, 2)
                base_args = ['slice.json', '1', 'input.cj.txt', 'input.cj']
                rich = json.loads(run([item / PROGRAM, '--json', *base_args], item))
                edit = rich['issues'][0]['suggestion']
                require(edit['before'] == '1..3' and edit['after'] == '1, 2', 'Unexpected range edit')
                require('建议修改' in run([item / PROGRAM, '--explain', *base_args], item), 'Missing suggestion')
                wrong = json.loads(run([item / PROGRAM, '--json', *base_args[:-1], 'other.cj'], item, 2))
                require(not wrong['issues'] and not wrong['evidence'], 'Wrong-file association')
            elif item.name == 'lookup':
                require(output.splitlines()[:2] == ['log-range', 'row-cut'], 'Wrong receiver ordering')
            elif item.name == 'quickstart':
                require('Array.slice' in output and '实际传入了 1 个' in output, 'Unexpected slice output')
                require(json.loads(output.splitlines()[-1])[0]['range']['start']['character'] == 29, 'Invalid LSP position')
                run([item / PROGRAM], base, 2)
            else:
                raise SystemExit('Add an output check for example ' + item.name)
            print('PASS ', item.name)
