"""Assemble the offline Windows x64 extension from a trusted local SDK and checkout."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys

ROOT = Path(__file__).resolve().parents[1]
CODE = ROOT / 'adapters'


def require(ok, why):
    if not ok:
        raise SystemExit(why)


def sha(path):
    with path.open('rb') as f:
        h = hashlib.sha256()
        for block in iter(lambda: f.read(1 << 20), b''):
            h.update(block)
    return h.hexdigest()


def copy(src, dest, base):
    require(src.is_file() and not src.is_symlink() and base.resolve() in src.resolve().parents, 'Bad input ' + src.name)
    dest.parent.mkdir(exist_ok=True, parents=True)
    require(not dest.exists(), 'Duplicate file ' + dest.name)
    shutil.copyfile(src, dest)


def copy_sdk(home, dest):
    def include(p):
        copy(p, dest / p.relative_to(home), home)
    for name in ['LICENSE', 'Open_Source_Software_Notice.docx', 'bin/cjc.exe']:
        include(home / name)
    for tree, types in [('lib', {'.o', '.a'}), ('modules', {'.cjo'}), ('runtime', {'.dll', '.a', '.o'}),
                        ('third_party/mingw', {'.a', '.o'})]:
        for f in sorted((home / tree).rglob('*')):
            if f.is_file() and f.suffix in types:
                include(f)
    for f in sorted((home / 'third_party/llvm/bin').iterdir()):
        if (f.suffix in {'.exe', '.dll'} and not f.name.startswith('lldb') and
                f.name not in ('libclang.dll', 'libclang-cpp.dll', 'liblldb.dll')):
            include(f)


def main():
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument('--out', required=True, type=Path, help='A new extension staging directory')
    dest = cli.parse_args().out.resolve()
    require(os.name == 'nt' and os.environ.get('CANGJIE_HOME'), 'Load the Windows x64 Cangjie 1.0.5 SDK first')
    sdk = Path(os.environ['CANGJIE_HOME']).resolve()
    require(sdk not in dest.parents and ROOT not in dest.parents, 'Use a new directory outside the SDK and checkout')
    require(not dest.exists() and not dest.is_symlink(), 'Output must be a new directory')
    for tool in ['cjpm', 'cjc']:
        exe = shutil.which(tool)
        require(exe and sdk in Path(exe).resolve().parents, 'Use the configured SDK for ' + tool)
    compiler = subprocess.check_output(['cjc', '--version'], encoding='utf8', timeout=20)
    require('Cangjie Compiler: 1.0.5 (' in compiler and 'x86_64-w64-mingw32' in compiler, 'Use SDK 1.0.5 Windows x64')
    version = re.search(r'(?m)^\s*version\s*=\s*"([^"]+)"', (ROOT / 'cjpm.toml').read_text('utf8')).group(1)
    require(("export const VERSION='" + version + "';") in (CODE / 'vscode/inspect.mjs').read_text('utf8'),
            'Check the editor adapter against this library version')
    dest.mkdir(parents=True)
    copy(ROOT / 'LICENSE', dest / 'LICENSE', ROOT)
    for name in ['package.json', 'editor.mjs', 'argument.mjs', 'vscode/inspect.mjs', 'vscode/controller.mjs',
                 'vscode/examples.mjs', 'vscode/report.mjs', 'vscode/extension.cjs']:
        copy(CODE / name, dest / name, CODE)
    copy(CODE / 'vscode/README.md', dest / 'README.md', CODE)
    runtime = dest / 'runtime'
    subprocess.run([sys.executable, '-B', ROOT / 'scripts/build-cli.py', '--out', runtime / 'cli'],
                   check=True, timeout=200)
    copy_sdk(sdk, runtime / 'sdk')
    files = ['cli/cjdiag.exe', 'cli/cjdiag.exe.manifest', 'sdk/bin/cjc.exe']
    receipt = dict(library=version, sdk='1.0.5', sha256={p: sha(runtime / p) for p in files})
    (runtime / 'build.json').write_text(json.dumps(receipt, indent=2) + '\n', encoding='utf8')
    require(not list(runtime.rglob('std.testrunner.exe')), 'The test runner must not be included')
    print('Staged cjdiag', version, 'at', dest)
    print('In this directory use vsce package --target win32-x64 --no-dependencies --out ../cjdiag.vsix')


if __name__ == '__main__':
    main()
