"""Developer regression, not an accuracy estimate. Only the inspector is executed.

Compile fixed tiny examples, reproduce their actual errors, consume the library's
UTF-16 edits outside of Cangjie, and compile each specifically expected revision.
Never run these example binaries. No calls to a model or network.
"""
import argparse
from collections import Counter
import json
import os
from pathlib import Path
import shutil
import subprocess
from tempfile import TemporaryDirectory

ROOT = Path(__file__).resolve().parents[1]
EXE = 'main.exe' if os.name == 'nt' else 'main'
CASES = []


def case(name, src, kind=None, before='', after='', clues=()):
    CASES.append((name, src + '\n', kind, before, after, tuple(clues)))


def binding(name, target, token, kind=None, after='', variable='count'):
    case(name, f'main() {{\n    let {variable}: {target} = {token}\n    println({variable})\n}}', kind, token, after)


binding('bare_word', 'Int64', 'three', 'number_word', '3')
binding('quoted_word', 'Int64', '"three"', 'integer_text', '3')
binding('other_identifier', 'Int16', 'twelve', 'number_word', '12', 'tickets')
binding('chinese_text', 'Int32', '"七"', 'integer_text', '7', '张数')
binding('signed_limit', 'Int8', '"-128"', 'integer_text', '-128')
binding('leading_zero', 'UInt16', '"007"', 'integer_text', '7')
binding('truth', 'Bool', '"true"', 'boolean_text', 'true', 'ready')
binding('falsehood', 'Bool', '"false"', 'boolean_text', 'false', 'finished')
case('typo_function', 'func subtotal(price: Int64, count: Int64): Int64 { price * count }\n'
     'main() { println(subtotl(6, 3)) }', 'similar_function', 'subtotl', 'subtotal', ['similar_function'])
case('typo_local', 'main() { let total = 12; println(totla) }', 'similar_local', 'totla', 'total', ['similar_local'])
case('unicode_prefix', 'main() { let total = 12; println("兔🐰"); println(totla) }',
     'similar_local', 'totla', 'total', ['similar_local'])
case('array_size', 'main() { let a = [3, 4]; println(a.size()) }', 'property_read', 'size()', 'size')
case('string_size', 'main() { let txt = "abc"; println(txt.size()) }', 'property_read', 'size()', 'size')
case('array_slice', 'main() {\n    let scores = [52, 81, 94, 66]\n    let middle = scores.slice(1..3)\n'
     '    for (score in middle) { println(score) }\n}', 'array_slice', '1..3', '1, 2', ['range_argument'])
case('different_slice', 'main() { let x = [5, 8, 9, 0, 8]; println(x.slice(2..5)) }',
     'array_slice', '2..5', '2, 3', ['range_argument'])

binding('boolean_capital', 'Bool', 'True', 'boolean_case', 'true', 'ok')
binding('boolean_upper', 'Bool', 'FALSE', 'boolean_case', 'false', 'ready')
binding('decimal_required', 'Float64', '32', 'float_literal', '32.0', 'weight')
binding('negative_float', 'Float32', '-10', 'float_literal', '-10.0', 'temperature')
binding('boolean_as_label', 'String', 'true', 'text_literal', '"true"', 'label')
binding('number_as_label', 'String', '-3', 'text_literal', '"-3"', 'label')
case('plain_assignment', 'main() {\n    let n: Int64 = 1\n    n = n + 3\n    println(n)\n}',
     'mutable_binding', 'let', 'var', ['immutable_binding'])
case('compound_assignment', 'main() { let total = 5; total += 1; println(total) }',
     'mutable_binding', 'let', 'var', ['immutable_binding'])
case('array_length', 'main() { let scores = [52, 98]; println(scores.length) }',
     'array_length', 'length', 'size')
case('array_length_call', 'main() { let scores = [52, 98]; println(scores.length()) }',
     'array_length', 'length()', 'size')
case('boolean_member', 'main() { let label = "abc"; if (label.isEmpty) { println(1) } }',
     'boolean_call', 'isEmpty', 'isEmpty()')
case('boolean_value', 'main() { let scores = [1, 2]; let empty: Bool = scores.isEmpty; println(empty) }',
     'boolean_call', 'isEmpty', 'isEmpty()')
case('compare', 'main() { var x = 2; if (x = 1) { println(x) } }',
     'compare_equal', '=', '==')

# Negative controls: useful explanations should not turn into arbitrary patches.
binding('overflows', 'Int8', '"128"')
binding('negative_unsigned', 'UInt8', '"-3"')
binding('non_numeric', 'Int64', '"room12"')
binding('unknown_word', 'Int64', 'total')
binding('ambiguous_bool', 'Bool', '"yes"')
binding('compound_expression', 'Int64', 'three + 1')
case('same_name_later', 'main() {\n    let count: Int64 = three\n    println(count)\n'
     '    let three = 42\n    println(three)\n}', clues=['declared_later'])
case('scope_conflict', 'main() {\n    if (true) {\n        let tickets = 2\n        println(tickets)\n'
     '    }\n    println("余票"); println(tickets)\n    let tickets = 5\n    println(tickets)\n}',
     clues=['closed_block', 'declared_later'])
case('unrelated_scope', 'func other(): Unit { let total = 2; println(total) }\nmain() { println(total) }')
case('two_locals', 'main() { let price = 2; let prize = 3; println(price); println(prize); println(prime) }')
case('two_functions', 'func splitA(x: Int64): Int64 { x }\nfunc splitB(x: Int64): Int64 { x + 1 }\n'
     'main() { println(splitC(1)) }')
case('arity_conflict', 'func subtotal(p: Int64, n: Int64): Int64 { p * n }\nmain() { println(subtotl(5)) }')
case('missing_argument', 'func add(a: Int64, b: Int64): Int64 { a + b }\nmain() { println(add(2)) }',
     clues=['local_parameters'])
case('bounds', 'main() { let a = [1,2]; println(a.slice(1..3)) }', clues=['range_argument'])
case('reverse', 'main() { let a = [1,2,3]; println(a.slice(2..1)) }', clues=['range_argument'])
case('comment', 'main() { let a = [1,2,3]; println(a.slice(1/*keep*/..3)) }', clues=['range_argument'])
case('unrelated_call', 'main() { let a = 3; println(a()) }')
case('non_empty_call', 'main() { let a = [1,2]; println(a.size(1)) }')
case('unknown_method', 'class Demo { public let size: Int64 = 3 }\nmain() { let d = Demo(); println(d.size()) }')
case('hidden_in_string', 'main() { println("func subtotal(price: Int64) {}"); println(subtotl(1)) }')
case('hidden_in_comment', 'main() { /* let total = 42 */ println(totla) }')


binding('non_exact_float', 'Float32', '16777217')
binding('non_integer', 'Int64', '3.75')
binding('unknown_case', 'Bool', 'Maybe')
binding('float_expression', 'Float64', '12 + 3')
case('binding_inside_different_block', 'main() { let n = 2; if (n == 2) { n = 4 }; println(n) }')
case('parameter_binding', 'func adjust(n: Int64): Int64 { n = n + 1; n }\nmain() { println(adjust(2)) }')
case('not_array', 'main() { let label = "abc"; println(label.length) }')
case('nonempty_call', 'main() { let a = [1, 2]; println(a.length(1)) }')
case('length_comment', 'main() { let a = [1, 2]; println(a.length(/*keep*/)) }')
case('assign_compound', 'main() { var a = 1; if (a = 1 + 2) { println(a) } }')
case('unit_call', 'main() { if (println(1)) { println(0) } }')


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
    lines = source.splitlines(keepends=True)

    def at(position):
        i, c = position['line'], position['character']
        assert 0 <= i < len(lines) and 0 <= c <= len(lines[i].rstrip('\r\n').encode('utf-16-le')) // 2
        prefix = lines[i].encode('utf-16-le')[:c * 2].decode('utf-16-le')
        return sum(map(len, lines[:i])) + len(prefix)

    a, b = at(edit['range']['start']), at(edit['range']['end'])
    assert a < b and source[a:b] == edit['before'], (source, edit)
    return source[:a] + edit['after'] + source[b:]


def inspect_one(inspector, folder, spec):
    name, source, kind, before, after, clues = spec
    source = source.replace('\n', '\r\n') if name in ('bare_word', 'array_slice', 'unicode_prefix') else source
    (folder / 'input.cj').write_bytes(source.encode())
    compiler = ['cjc', '--diagnostic-format', 'json', 'input.cj', '-o', 'unused']
    initial = command(compiler, folder)
    assert initial.returncode == 1, (initial.returncode, initial.stderr[:260])
    (folder / 'stderr.json').write_bytes(initial.stderr)
    output = command([inspector, '--json', 'stderr.json', str(initial.returncode), 'input.cj', 'input.cj'], folder)
    assert output.returncode == 0, (output.stdout[:250], output.stderr[:250])
    result = json.loads(output.stdout)
    errors = [x for x in result['issues'] if x['severity'] == 'error']
    if name == 'unit_call':
        assert sorted(x['code'] for x in errors) == [
            'sema_mismatched_types', 'sema_no_match_function_declaration_for_call']
        assert all(x['suggestion'] is None for x in errors)
    else:
        assert len(errors) == 1, [(x['code'], x['line']) for x in errors]
    error = errors[0]
    if clues:
        assert tuple(x['kind'] for x in error['clues']) == clues, error['clues']
    for clue in error['clues']:
        assert apply(source, dict(clue, before=clue['name'], after=clue['name'])) == source
    edit = error['suggestion']
    if kind is None:
        assert edit is None, edit
    else:
        assert edit and (edit['kind'], edit['before'], edit['after']) == (kind, before, after), edit
        revised = apply(source, edit)
        # Repeated '=' tokens are distinguished by the expression under test.
        expected = source.replace('(x = 1)', '(x == 1)') if name == 'compare' else source.replace(before, after, 1)
        assert revised == expected, 'Unexpected edit'
        (folder / 'input.cj').write_bytes(revised.encode())
        second = command(compiler, folder)
        assert second.returncode == 0, second.stderr[:260]
    return dict(case=name, code=error['code'], codes=[x['code'] for x in errors], proposal=kind, before=before if kind else None,
                after=after if kind else None, clues=[x['kind'] for x in error['clues']],
                originalExit=initial.returncode, recompiledExit=0 if kind else None)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--report', type=Path, help='Optional new JSON report, outside the package')
    args = parser.parse_args()
    if not __debug__:
        raise SystemExit('Run without -O so all checks are active')
    with TemporaryDirectory(prefix='cjdiag-repairs-') as workspace:
        base = Path(workspace)
        inspector = build(base)
        version = command(['cjc', '--version'], base).stdout.decode().splitlines()
        rows, failures = [], []
        for spec in CASES:
            try:
                rows.append(inspect_one(inspector, base, spec))
            except (AssertionError, ValueError, KeyError) as exc:
                failures.append(spec[0])
                print('FAIL', spec[0], str(exc)[:370], flush=True)
        if failures:
            raise SystemExit('Failed ' + str(len(failures)) + ' of ' + str(len(CASES)) + ': ' + ', '.join(failures))
        counts = Counter(r['proposal'] or 'withheld' for r in rows)
        print('PASS', len(rows), 'programs with real cjc errors.', len(rows) - counts['withheld'],
              'expected one-span edits recompiled,', counts['withheld'], 'negative controls withheld.')
        print(dict(counts))
        if args.report:
            with args.report.open('x', encoding='utf-8') as f:
                json.dump(dict(compiler=version, scope='developer regression; no example executed', rows=rows),
                          f, indent=2, ensure_ascii=False)


if __name__ == '__main__':
    main()
