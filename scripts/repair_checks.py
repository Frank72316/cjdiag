"""Shared build and independent UTF-16 checks for reviewed, fixed fixtures."""
import os
from pathlib import Path
import shutil
import subprocess

ROOT = Path(__file__).resolve().parents[1]
EXE = 'main.exe' if os.name == 'nt' else 'main'


def command(args, cwd):
    return subprocess.run(args, cwd=cwd, stdin=subprocess.DEVNULL, capture_output=True, timeout=90)


def build(folder):
    shutil.copytree(ROOT / 'src', folder / 'src', ignore=shutil.ignore_patterns('*_test.cj'))
    shutil.copyfile(ROOT / 'cjpm.toml', folder / 'cjpm.toml')
    inspector = folder / 'examples/inspect'
    shutil.copytree(ROOT / 'examples/inspect', inspector, ignore=shutil.ignore_patterns('target', 'cjpm.lock'))
    built = command(['cjpm', 'build', '--skip-script'], inspector)
    if built.returncode:
        raise RuntimeError((built.stdout + built.stderr).decode(errors='replace'))
    return inspector / 'target/release/bin' / EXE


def apply(source, edit):
    """Use the public wire format as an editor with UTF-16 indexing would."""
    # Match cjc's LF and CRLF line boundaries, not Python's additional
    # Unicode line separators. A file BOM contributes to absolute offsets
    # but not to the compiler's first column, even for empty insertions.
    lines = source.split('\n')

    def at(position):
        i, c = position['line'], position['character']
        assert type(i) is int and type(c) is int and 0 <= i < len(lines)
        bom = int(i == 0 and lines[0].startswith('\ufeff'))
        line = lines[i][bom:]
        if i + 1 < len(lines):
            line = line.removesuffix('\r')
        encoded = line.encode('utf-16-le')
        assert 0 <= c <= len(encoded) // 2
        prefix = encoded[:c * 2].decode('utf-16-le')
        return sum(len(s) + 1 for s in lines[:i]) + bom + len(prefix)

    a, b = at(edit['range']['start']), at(edit['range']['end'])
    assert a <= b and source[a:b] == edit['before'], (source, edit)
    if a == b:
        assert edit['kind'] in {'close_delimiter', 'collection_import', 'close_quote', 'parameter_colon',
                                'local_colon', 'return_colon', 'argument_comma', 'array_comma'} and edit['after'], edit
    return source[:a] + edit['after'] + source[b:]
