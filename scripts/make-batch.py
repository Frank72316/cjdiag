"""Export a self-contained CJPM consumer from this source checkout. Standard library only."""
import argparse
from pathlib import Path
import re
import time
import zipfile

ROOT = Path(__file__).resolve().parents[1]
EXAMPLE = ROOT / 'examples/batch'
NAME = 'cjdiag-batch'


def text(file):
    if not file.is_file() or file.is_symlink() or file.stat().st_size > 262144:
        raise SystemExit('Invalid input file ' + file.name)
    return file.read_text(encoding='utf-8').replace('\r\n', '\n')


def contents():
    for folder in (ROOT / 'src', ROOT / 'src/compiler', EXAMPLE, EXAMPLE / 'src', EXAMPLE / 'samples'):
        if not folder.is_dir() or folder.is_symlink():
            raise SystemExit('Not a regular source directory')
    manifest = text(EXAMPLE / 'cjpm.toml')
    if manifest.count('cjdiag = { path = "../.." }') != 1:
        raise SystemExit('Unexpected dependency declaration')
    files = {'cjpm.toml': manifest.replace('path = "../.."', 'path = "./vendor/cjdiag"')}
    for rel in ('README.md', 'src/main.cj', 'src/next_step.cj', 'src/together.cj', 'cjdiag-batch.exe.manifest',
                'samples/ok.cj', 'samples/count.cj', 'samples/add.cj', 'samples/entry.cj', 'samples/math.cj'):
        files[rel] = text(EXAMPLE / rel)
    for name in ('LICENSE','cjpm.toml'):
        files['vendor/cjdiag/' + name] = text(ROOT / name)
    for directory in ('src', 'src/compiler'):
        for path in sorted((ROOT / directory).glob('*.cj')):
            if path.name.endswith('_test.cj'):
                continue
            if not re.fullmatch(r'[a-z0-9_]+\.cj', path.name):
                raise SystemExit('Unexpected source name')
            files['vendor/cjdiag/' + directory + '/' + path.name] = text(path)
    if len(files) > 128 or sum(len(s.encode()) for s in files.values()) > 2*1024*1024:
        raise SystemExit('Source kit too large')
    return files


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('output', type=Path, help='New directory, or a new .zip file')
    args = parser.parse_args()
    destination = args.output.absolute()
    if destination.is_symlink() or destination.exists() or not destination.parent.is_dir():
        raise SystemExit('Select a new destination under an existing directory. Nothing was overwritten.')
    files = contents()
    if destination.suffix.lower() == '.zip':
        with zipfile.ZipFile(destination, 'x', compression=zipfile.ZIP_DEFLATED) as z:
            for name, data in files.items():
                info = zipfile.ZipInfo(NAME + '/' + name, date_time=time.localtime()[:6])
                info.compress_type = zipfile.ZIP_DEFLATED
                info.create_system = 3
                info.external_attr = 0o100644 << 16
                z.writestr(info, data.encode('utf-8'))
    else:
        destination.mkdir()
        for name, data in files.items():
            path = destination / name
            path.parent.mkdir(parents=True, exist_ok=True)
            with path.open('xb') as out:
                out.write(data.encode('utf-8'))
    print(f'Created {destination} ({len(files)} files). See README.md. No network, build or execution.')


if __name__ == '__main__':
    main()
