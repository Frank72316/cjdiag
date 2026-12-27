"""Install the SDK-dependent checker in a new directory. No downloaded components."""
import argparse
import os
from pathlib import Path
import re
import shutil
import subprocess
import tempfile
import sys
sys.dont_write_bytecode = True
from cli_checks import check_cli, install_binary

ROOT = Path(__file__).resolve().parents[1]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--out', required=True, type=Path, help='A new directory for the executable and manifest')
    parser.add_argument('--check', action='store_true', help='Run small local integration checks after installation')
    args = parser.parse_args()
    output = args.out.resolve()
    if output.exists() or output.is_symlink():
        raise SystemExit('Output already exists. Choose a new directory.')
    with tempfile.TemporaryDirectory(prefix='cjdiag-build-') as tmp:
        stage = Path(tmp)
        shutil.copytree(ROOT / 'src', stage / 'src')
        shutil.copyfile(ROOT / 'cjpm.toml', stage / 'cjpm.toml')
        example = stage / 'examples' / 'cli'
        shutil.copytree(ROOT / 'examples/cli', example, ignore=shutil.ignore_patterns('target', 'cjpm.lock'))
        subprocess.run(['cjpm', 'build', '--skip-script'], cwd=example, check=True, timeout=150)
        name = 'main.exe' if os.name == 'nt' else 'main'
        cli = install_binary(example / 'target/release/bin' / name, output, example / 'cjdiag.exe.manifest')
        shutil.copyfile(ROOT / 'LICENSE', output / 'LICENSE')
        if args.check:
            version = re.search(r'(?m)^\s*version\s*=\s*"([^"]+)"',
                                (stage / 'cjpm.toml').read_text(encoding='utf-8')).group(1)
            check_cli(cli, stage, version)
        print('Installed', cli)


if __name__ == '__main__':
    main()
