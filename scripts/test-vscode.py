"""Exercise a locally built VSIX only, in a fresh VS Code profile. Windows x64."""
import argparse
import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import time
import zipfile

ROOT = Path(__file__).resolve().parents[1]


def run():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument('vsix', type=Path)
    ap.add_argument('--folder', type=Path, help='Keep the isolated run in a new directory')
    args = ap.parse_args()
    pkg = args.vsix.resolve()
    if not pkg.is_file() or pkg.suffix.lower() != '.vsix':
        raise SystemExit('Use a local VSIX built from this project')
    with zipfile.ZipFile(pkg) as z:
        manifest = json.loads(z.read('extension/package.json'))
        if manifest['name'] != 'cjdiag' or manifest['publisher'] != 'cjdiag-team':
            raise SystemExit('Not the expected extension')
        for f in ['editor.mjs', 'argument.mjs', 'vscode/extension.cjs', 'vscode/inspect.mjs', 'vscode/controller.mjs', 'vscode/report.mjs', 'vscode/examples.mjs']:
            if 'extension/' + f not in z.namelist():
                raise SystemExit('Missing runtime source in the VSIX. Check package.json files: ' + f)
            if z.read('extension/' + f) != (ROOT / 'adapters' / f).read_bytes():
                raise SystemExit('Rebuild the VSIX. Unexpected extension source: ' + f)
    cli = shutil.which('code.cmd') if os.name == 'nt' else None
    if not cli or not (Path(cli).resolve().parents[1] / 'Code.exe').is_file():
        raise SystemExit('Install VS Code for Windows x64 and put its bin directory on PATH')
    exe = Path(cli).resolve().parents[1] / 'Code.exe'
    env = {k: v for k, v in os.environ.items() if k.upper() in {
        'SYSTEMROOT', 'WINDIR', 'PATHEXT', 'TEMP', 'TMP', 'USERPROFILE', 'APPDATA', 'COMSPEC', 'LOCALAPPDATA',
        'HOMEDRIVE', 'HOMEPATH', 'PROGRAMFILES', 'PROGRAMDATA', 'PROCESSOR_ARCHITECTURE'}}
    env['PATH'] = os.pathsep.join([str(Path(env['SYSTEMROOT']) / 'System32'), env['SYSTEMROOT']])
    startup = subprocess.STARTUPINFO()
    startup.dwFlags |= subprocess.STARTF_USESHOWWINDOW
    startup.wShowWindow = subprocess.SW_HIDE
    with tempfile.TemporaryDirectory(prefix='cjdiag-host-') as temp:
        base = args.folder.resolve() if args.folder else Path(temp) / 'session'
        base.mkdir(exist_ok=False)
        profile, extensions, harness = [base / n for n in ['profile', 'extensions', 'harness']]
        harness.mkdir()
        scratch = base / 'scratch'
        scratch.mkdir()
        env.update(TEMP=str(scratch), TMP=str(scratch), TMPDIR=str(scratch))
        env['CJDIAG_TEST_PROFILE'] = str(profile)
        (profile / 'User').mkdir(parents=True)
        (profile / 'User/settings.json').write_text(json.dumps({
            'telemetry.telemetryLevel': 'off', 'update.mode': 'none', 'extensions.autoUpdate': False,
            'extensions.autoCheckUpdates': False, 'workbench.startupEditor': 'none', 'files.hotExit': 'off',
            'window.restoreWindows': 'none', 'files.autoSave': 'off', 'workbench.tips.enabled': False
        }), encoding='utf8')
        (harness / 'package.json').write_text(json.dumps({'name': 'check-host', 'version': '0.0.1',
            'publisher': 'cjdiag-local', 'engines': {'vscode': '^1.96.0'}, 'main': './index.js'}), encoding='utf8')
        (harness / 'index.js').write_text('exports.activate=()=>{};', encoding='utf8')
        shutil.copyfile(ROOT / 'scripts/vscode-host.cjs', harness / 'test.cjs')
        options = ['--user-data-dir=' + str(profile), '--extensions-dir=' + str(extensions),
                   '--disable-telemetry', '--disable-updates']
        def launch(cmd, timeout, environment):
            return subprocess.run(cmd, cwd=base, env=environment, startupinfo=startup, timeout=timeout,
                                  stdout=subprocess.PIPE, stderr=subprocess.STDOUT, encoding='utf8', errors='replace')
        local = base / 'check.vsix'
        shutil.copyfile(pkg, local)
        p = launch([cli, *options, '--install-extension', str(local)], 100, env)
        if p.returncode or not any(extensions.glob('cjdiag-team.cjdiag-*/package.json')):
            raise SystemExit('Installation failed: ' + p.stdout[-720:])
        print('PASS local VSIX installation. Opening isolated extension host.', flush=True)
        p = launch([exe, *options, '--new-window', '--skip-welcome', '--skip-release-notes', '--disable-gpu',
                    '--extensionDevelopmentPath=' + str(harness), '--extensionTestsPath=' + str(harness / 'test.cjs')],
                   180, env)
        result = harness / 'result.txt'
        if result.exists():
            print(result.read_text(encoding='utf8'))
        if p.returncode or not result.exists() or not result.read_text(encoding='utf8').endswith('DONE\n'):
            raise SystemExit('Host check failed: ' + str(p.returncode))
        if list(scratch.glob('cjdiag-*')):
            raise SystemExit('The checker left temporary files behind')
        print('PASS no retained checker workspaces after cancellation')
        # Give the isolated editor process time to release its profile files.
        time.sleep(0.5)


if __name__ == '__main__':
    run()
