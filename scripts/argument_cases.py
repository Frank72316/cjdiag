"""Handwritten developer cases. No class evaluation tasks or answer keys."""
from typing import NamedTuple


class Case(NamedTuple):
    name: str
    source: str
    shown: str
    answer: str
    expected: str
    function: str
    parameter: str
    type: str
    ordinal: int


def sample(name, typ, value, *, params='', args='', fn='selectValue', field='last',
           lead='', shown=None, newline='\n'):
    declaration = f'func {fn}({params}{field}: {typ}): {typ} {{ {field} }}'
    # All earlier parameters are used to avoid unrelated unused-variable warnings.
    if params:
        declaration = declaration.replace('{ '+field, '{ '+''.join(
            f'println({p.strip().split(":")[0]}); ' for p in params.split(',') if p.strip())+field)
    head = declaration+newline+'main() { '+lead+'println('+fn+'('+args
    body = head + ')) }' + newline
    encoded = '"'+value+'"' if typ == 'String' else value
    fixed = head+(', ' if args else '')+encoded+')) }'+newline
    source = body if shown is None else body.replace(fn+'('+args+')',fn+'（'+args+'）')
    return Case(name, source, body, value, fixed, fn, field, typ, 1 + params.count(','))


CASES = [
    sample('empty', 'Int64', '0'),
    sample('zero_after_prefix', 'Int64', '0', params='base: Int64, ', args='6'),
    sample('negative', 'Int64', '-8', params='base: Int64, ', args='-3'),
    sample('two_prefixes', 'String', '仓颉', params='code: Int64, ready: Bool, ', args='7, true'),
    sample('boolean', 'Bool', 'false', params='name: String, ', args='"a,b"'),
    sample('text_leaf', 'String', 'Room 26, north'),
    sample('local_name', 'Bool', 'true', params='base: Int64, ', args='n', lead='let n = 4; '),
    sample('typed_name', 'UInt8', '255', params='base: Int16, ', args='x', lead='let x: Int16 = -1; '),
    sample('chinese', 'Int32', '5', params='初值: Int64, ', args='7', fn='计算', field='增量'),
    sample('surrogate_and_crlf', 'String', '🍊', params='base: String, ', args='"🌿"', newline='\r\n'),
    sample('first_fix_punctuation', 'Int64', '17', params='base: Int64, ', args='2', shown=True),
    sample('minimum_int8', 'Int8', '-128'),
    sample('max_uint16', 'UInt16', '65535'),
    sample('max_uint32', 'UInt32', '4294967295'),
    sample('max_uint64', 'UInt64', '18446744073709551615'),
    sample('minimum_int64', 'Int64', '-9223372036854775808'),
]


def program(params='a: Int64, b: Int64', args='42', *, call='calc', decl='calc', prefix='', lead=''):
    return prefix+'func '+decl+'('+params+'): Int64 { 1 }\nmain(){ '+lead+'println('+call+'('+args+')) }'


BLOCKED = {
    'missing_two': program(args=''),
    'too_many': program(args='2, 4, 8'),
    'complete': program(args='2, 4'),
    'mismatched_prefix': program(args='"bad"'),
    'bool_prefix': program(args='true'),
    'qualified': program(call='math.calc'),
    'unknown': 'main(){println(absent(42))}',
    'import': program(prefix='import std.collection.*\n'),
    'overload': program(prefix='func calc(a: String, b: String): String { a+b }\n'),
    'named': program(params='a: Int64, b!: Int64'),
    'generic': program(decl='calc<T>', params='a: T, b: T'),
    'parameter_wildcard': program(params='a: Int64, _: Int64'),
    'type_alias': program(params='a: Int64, b: Age', prefix='type Age = Int64\n'),
    'float': program(params='a: Int64, b: Float64'),
    'range': program(args='1..4'),
    'expression': program(args='7+9'),
    'nested': program(args='calc(1, 2)'),
    'mutable': program(lead='var n = 1; ', args='n'),
    'written_name': program(lead='let n = 1; println(n); ', args='n'),
    'final_comma': program(args='1,'),
    'comment': program(args='1/*value*/'),
    'another_error': program(lead='println(unresolved); '),
    'multi_line_call': program(args='\n  2\n'),
    'two_sites': program(lead='println(calc(1)); '),
    'local_function': 'main(){func calc(a: Int64, b: Int64){println(a+b)}; calc(1)}',
    'two_files_would_be_required': 'main(){ println(calc()) }',
}

INVALID = {
    'empty': ['3 + 4', '3, 4', '007', '-0', 'true', '+42', '1_0', '9223372036854775808', ' 3'],
    'minimum_int8': ['128', '-129'],
    'max_uint16': ['-1', '65536'],
    'max_uint64': ['18446744073709551616'],
    'boolean': ['1', 'True', 'false '],
    'text_leaf': ['"text"', 'bad\\stuff', '$'+'{x}', 'a'*97, 'hi\tthere', 'a\u202eb'],
}
