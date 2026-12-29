"""Compile a clean offline export. This script uses only the bundled fixtures."""
from pathlib import Path, PurePosixPath
import json
import os
import shutil
import subprocess
import sys
import tempfile
import zipfile

ROOT = Path(__file__).resolve().parents[1]
MAKE = ROOT / 'scripts/make-batch.py'


def run(path, expected, *command):
    p = subprocess.run(command, cwd=path, capture_output=True, encoding='utf-8', errors='strict',
                       stdin=subprocess.DEVNULL, timeout=150)
    if p.returncode != expected:
        raise SystemExit(f'Unexpected exit {p.returncode}\n{p.stdout}\n{p.stderr}')
    return p.stdout


with tempfile.TemporaryDirectory(prefix='batch-acceptance-') as tmp:
    dest = Path(tmp)
    archive = dest / 'source.zip'
    run(dest, 0, sys.executable, MAKE, archive)
    prior = archive.read_bytes()
    run(dest, 1, sys.executable, MAKE, archive)
    if archive.read_bytes() != prior:
        raise SystemExit('Archive was overwritten')
    duplicate = dest / 'duplicate'
    run(dest, 0, sys.executable, MAKE, duplicate)
    run(dest, 1, sys.executable, MAKE, duplicate)
    project = dest / 'cjdiag-batch'
    with zipfile.ZipFile(archive) as z:
        names = z.namelist()
        if not names or len(set(names)) != len(names) or z.testzip():
            raise SystemExit('Unexpected archive structure')
        for name in names:
            file = PurePosixPath(name)
            if (file.is_absolute() or '..' in file.parts or '\\' in name or ':' in name or
                    file.parts[0] != project.name or file.name.endswith('_test.cj') or
                    file.suffix not in ('', '.toml','.cj','.md','.manifest')):
                raise SystemExit('Unexpected archive member')
            if (duplicate.joinpath(*file.parts[1:])).read_bytes() != z.read(file.as_posix()):
                raise SystemExit('Directory does not match archive')
        z.extractall(dest)
    if 'git =' in (project / 'cjpm.toml').read_text(encoding='utf-8'):
        raise SystemExit('Unexpected network dependency')
    run(project, 0, 'cjpm', 'build', '--skip-script')
    exe = project / 'target/release/bin' / ('main.exe' if os.name == 'nt' else 'main')
    if os.name == 'nt':
        shutil.copyfile(project / 'cjdiag-batch.exe.manifest', exe.with_suffix('.exe.manifest'))
    samples = ['samples/ok.cj','samples/count.cj','samples/add.cj']
    text = run(project, 1, exe, *samples)
    if 'three → 3' not in text or '第 2 个参数 b（Int64）' not in text:
        raise SystemExit('Missing human next steps')
    demo = json.loads(run(project, 1, exe, '--json','--demo'))
    actual = json.loads(run(project, 1, exe, '--json', *samples))
    if actual != demo or (actual['passed'],actual['failed'],actual['unchecked'],actual['executed'])!=(1,2,0,False):
        raise SystemExit('Unexpected sample results')
    if [item['firstErrorLine'] for item in actual['items']] != [0,2,3]:
        raise SystemExit('Unexpected error line')
    sources = ['samples/entry.cj', 'samples/math.cj']
    joined = json.loads(run(project, 1, exe, '--json', '--together', *sources))
    if (joined != json.loads(run(project, 1, exe, '--together', '--json', '--demo')) or
            joined['issues'][0]['references'][0]['role'] != 'candidate'):
        raise SystemExit('Missing cross-file location')
    (project/'fixed.cj').write_text('main() { println(add(2, 3)) }',encoding='utf8')
    fixed = json.loads(run(project, 0, exe, '--json', '--together', 'fixed.cj', sources[1]))
    if fixed['status'] != 'compile_passed' or fixed['issues'] or fixed['executed']:
        raise SystemExit('Unexpected combined result')
    print(f'PASS offline batch consumer: {len(names)} source files, clean build, results at lines 2 and 3, no overwrite.')
