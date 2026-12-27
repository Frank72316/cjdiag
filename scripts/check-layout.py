"""Metamorphic checks of public UTF-16 patches, using trusted, fixed examples only.

An edit is specified on a marked *span*, never by replacing the first text
match. The marker and the expected copy stay outside the library. Do not run
the input or corrected binaries. This is a robustness check, not a population.
"""
import argparse
from collections import Counter
import hashlib
import json
from pathlib import Path
import sys
from tempfile import TemporaryDirectory

sys.dont_write_bytecode = True
from repair_checks import command, build, apply

# $ is a renameable identifier. @ marks a line before the statement and
# «» enclose the exact expected edit, including zero-width insertions.
EXAMPLES = [
    ('word', 'main() {\n    @let $: UInt8 = «nine»\n    println($)\n}', '9'),
    ('text', 'main() {\n    @let $: Int16 = «"八"»\n    println($)\n}', '8'),
    ('bool', 'main() {\n    @let $: Bool = «TRUE»\n    println($)\n}', 'true'),
    ('member', 'main() {\n    let $ = [3, 8]\n    @println($.«szie»)\n}', 'size'),
    ('property', 'main() {\n    let $ = [24, 12]\n    @println($.«length()»)\n}', 'size'),
    ('slice', 'main() {\n    let $ = [1, 6, 4, 5]\n    @println($.slice(«1..4»))\n}', '1, 3'),
    ('mutate', 'main() {\n    @«let» $ = 9\n    $ += 7\n    println($)\n}', 'var'),
    ('argument', 'func tax($: Int64): Int64 { $ * 2 }\nmain() {\n    @println(tax(«nine»))\n}', '9'),
    ('array', 'main() {\n    @let $: Array<Int64> = [7, «"8"», 9]\n    println($)\n}', '8'),
    ('comma', 'func mix($: Int64, y: Int64): Int64 { $ + y }\nmain() {\n    @println(mix(5«» 8))\n}', ','),
    ('colon', '@func tax($«» Int64): Int64 { $ * 2 }\nmain() { println(tax(5)) }', ':'),
    ('quote', 'main() {\n    @println("茶点🫖«»)\n}', '"'),
    ('choice', 'main() {\n    @println(nine)\n}', None),
    ('range', 'main() {\n    @let $: Int8 = "256"\n    println($)\n}', None),
    ('bounds', 'main() {\n    let $ = [1, 8]\n    @println($.slice(1..4))\n}', None),
    ('condition', 'main() {\n    let $ = 8\n    @if ($) { println(1) }\n}', None)
]
LAYOUTS = ('plain', 'windows', 'tabs', 'chinese', 'utf16', 'comment', 'bom', 'combined')


def variants():
    for name, template, replacement in EXAMPLES:
        for layout in LAYOUTS:
            variable = '票数' if layout in ('chinese', 'combined') else 'quantity'
            annotated = template.replace('$', variable)
            if layout in ('tabs', 'combined'):
                annotated = annotated.replace('    ', '\t')
            if layout in ('utf16', 'combined'):
                annotated = annotated.replace('@', '/*🪁中🌿*/ @')
            if layout in ('comment', 'combined'):
                annotated = '// let quantity = nine; println(items.szie)\n' + annotated
                annotated = annotated.replace('@', '/* let x: Int64 = nine */ @')
            if layout in ('bom', 'combined'):
                annotated = '\ufeff' + annotated
            text = annotated.replace('@', '') + '\n'
            if layout in ('windows', 'combined'):
                text = text.replace('\n', '\r\n')
            if replacement is None:
                assert '«' not in text and '»' not in text
                yield name, layout, text, None
            else:
                left, rest = text.split('«')
                token, right = rest.split('»')
                yield name, layout, left + token + right, left + replacement + right


def fingerprint(specs):
    return hashlib.sha256(json.dumps(specs, separators=(',', ':'), ensure_ascii=False).encode()).hexdigest()


def inspect(folder, tool, spec, captures):
    name, layout, source, expected = spec
    file = folder / 'input.cj'
    compiler = ['cjc', '--diagnostic-format=json', 'input.cj', '-o', 'unused']
    file.write_bytes(source.encode())
    original = command(compiler, folder)
    assert original.returncode == 1 and original.stderr, (name, layout, original.returncode)
    (folder / 'stderr.json').write_bytes(original.stderr)
    check = command([tool, '--json', 'stderr.json', '1', 'input.cj', 'input.cj'], folder)
    assert check.returncode == 0, check.stderr[:160]
    result = json.loads(check.stdout)
    assert result['status'] == 'compile_failed', result['status']
    errors = [i for i in result['issues'] if i['severity'] == 'error']
    assert errors, name
    proposals = [i['suggestion'] for i in errors if i['suggestion']]
    if captures is not None:
        captures.append(dict(case=name, layout=layout, source=source, expected=expected,
                             exitCode=original.returncode, stderr=original.stderr.decode('utf-8'), issues=errors))
    row = dict(example=name, layout=layout, first=errors[0]['code'], matched=errors[0]['matched'],
               edit=proposals[0]['kind'] if proposals else None, outcome=None)
    if expected is None:
        row['outcome'] = 'unexpected' if proposals else 'withheld'
        return row
    # Certify the *fixed, pre-written* output, not an arbitrary library guess.
    file.write_bytes(expected.encode())
    verify = command(compiler, folder)
    assert verify.returncode == 0, (name, layout, verify.stderr[:200])
    if not proposals:
        row['outcome'] = 'missed'
    elif not errors[0]['suggestion'] or any(apply(source, p) != expected for p in proposals):
        row['outcome'] = 'wrong'
    else:
        row['outcome'] = 'exact'
    return row


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--report', type=Path, help='Create a new JSON file, even on a mismatch')
    parser.add_argument('--list', action='store_true', help='Print the input-and-expectation fingerprint without compiling')
    parser.add_argument('--interop', type=Path, help='Create JSON inputs for a downstream editor check')
    args = parser.parse_args()
    captures = [] if args.interop else None
    if not __debug__:
        raise SystemExit('Run without -O')
    specs = list(variants())
    signature = fingerprint(specs)
    assert signature == '10e7deb5e1cd7cedc9d21420bc587f263013ec813a00152bee9f3752a9b32a15', 'Changing a layout fixture requires review'
    assert len(specs) == 128 and len(set((s[0], s[1]) for s in specs)) == len(specs)
    print(len(EXAMPLES), 'examples x', len(LAYOUTS), 'layouts. SHA-256', signature, flush=True)
    if args.list:
        return
    for target in (args.report, args.interop):
        if target and target.exists():
            raise SystemExit('Choose a new output path')
    if args.report and args.interop and args.report.resolve() == args.interop.resolve():
        raise SystemExit('Use different output paths')
    with TemporaryDirectory(prefix='cjdiag-layout-') as tmp:
        folder = Path(tmp)
        version = command(['cjc', '--version'], folder).stdout.decode().splitlines()
        assert version[0].startswith('Cangjie Compiler: 1.0.5 (')
        tool = build(folder)
        rows = []
        for spec in specs:
            try:
                row = inspect(folder, tool, spec, captures)
            except (AssertionError, KeyError, ValueError, IndexError) as e:
                print('INVALID', spec[:2], str(e)[:210], flush=True)
                row = dict(example=spec[0], layout=spec[1], outcome='invalid')
            rows.append(row)
            if row['outcome'] not in ('exact', 'withheld'):
                print(row, flush=True)
    counts = dict(Counter(r['outcome'] for r in rows))
    print(counts, flush=True)
    if args.report:
        with args.report.open('x', encoding='utf-8', newline='\n') as f:
            json.dump(dict(compiler=version, scope='fixed layout variants, no programs executed',
                           fingerprint=signature, counts=counts, rows=rows), f, indent=2)
            f.write('\n')
    if counts != {'exact': 96, 'withheld': 32}:
        raise SystemExit('Investigate lost, inaccurate, unexpected, or invalid cases')
    if args.interop:
        with args.interop.open('x', encoding='utf-8', newline='\n') as f:
            json.dump(dict(kind='cjdiag-layout-v1', compiler=version, fingerprint=signature,
                           cases=captures), f, ensure_ascii=False)
            f.write('\n')


if __name__ == '__main__':
    main()
