"""Explicit intentions only. Every expected source is independent of the library."""
from dataclasses import dataclass


@dataclass(frozen=True)
class Fixture:
    name: str
    source: str
    shown: str
    outcomes: dict


def offer(name, expr, values, starter=None):
    assert expr.count('@') == 2
    prefix, _, postfix = expr.split('@')
    shown = expr.replace('@', '')
    return Fixture(name, starter or shown, shown, {k: prefix + v + postfix for k, v in values.items()})


def number(name, word, value, template='main() { println(WORD) }', starter=None):
    return offer(name, template.replace('WORD', '@' + word + '@'),
                 dict(print_number=str(value), print_text='"' + word + '"'), starter)


def condition(name, word, expr):
    return offer(name, expr, {k: word + suffix for k, suffix in
                              [('if_positive', ' > 0'), ('if_nonzero', ' != 0'),
                               ('if_zero', ' == 0'), ('if_negative', ' < 0')]})


def indices(name, expr, size):
    return offer(name, expr, {'index_' + str(j): str(j) for j in range(size)})


CASES = [
    number('number_or_word', 'three', 3),
    number('zero', 'zero', 0, 'main(){ print(WORD) }'),
    number('two_digits', 'twenty', 20, 'main(){ println( WORD ) }'),
    number('chinese', '三', 3, 'main(){ print(WORD) }'),
    number('emoji_crlf', '十', 10, 'main() {\r\n    println("🙂"); println(WORD)\r\n}'),
    number('bom', 'seven', 7, '\ufeffmain(){ println(WORD) }'),
    number('after_punctuation', 'three', 3, starter='main() { println（three） }'),
    offer('bool', 'main(){println(@True@)}', dict(print_bool='true', print_text='"True"')),
    offer('upper_false', 'main(){print(@FALSE@)}', dict(print_bool='false', print_text='"FALSE"')),
    offer('plain_name', 'main(){println(@apple@)}', dict(print_text='"apple"')),
    offer('ordinary_chinese', 'main(){println(@你好@)}', dict(print_text='"你好"')),
    condition('if_integer', 'n', 'main(){let n = -2; if (@n@) { println(1) }}'),
    condition('if_chinese', '分数', 'main() {\n    let 分数 = 5\n    if (@分数@) { println(1) }\n}'),
    indices('off_by_one', 'main(){ let scores = [52,81,94,66]; println(scores[@4@]) }', 4),
    indices('negative', 'main(){ let a = [1,2,3]; println(a[@-1@]) }', 3),
    indices('single', 'main(){ let ids = [7]; println(ids[@1@]) }', 1),
    indices('chinese_array', 'main(){let 成绩 = [81,94]; println(成绩[@8@])}', 2),
    indices('six_indices', 'main(){let a = [1,2,3,4,5,6]; println(a[ @9@ ])}', 6),
]

# Only the explicit menu is evaluated here. Separate single-edit rules may
# still solve clear, non-ambiguous cases (e.g. the typed assignment).
BLOCKED = {
    'nearby_binding': 'main(){ let thre = 2; println(three) }',
    'closed_scope': 'main(){ if(true){let three=2; println(three)}; println(three) }',
    'later_declaration': 'main(){println(three); let three=3; println(three)}',
    'custom_print': 'func print(x: Int64) {println(x)}\nmain(){ print(three) }',
    'imported': 'import std.collection.*\nmain(){println(three)}',
    'unrelated_function': 'func echo(x:Int64){println(x)}\nmain(){echo(three)}',
    'several_errors': 'main(){println(three); println(two)}',
    'typed': 'main() { let n: Int64 = three; println(n) }',
    'expression': 'main(){println(three + 1)}',
    'loop': 'main(){ let n = 1; while(n) {println(n)} }',
    'nested_condition': 'main(){let n = 1; if(n + 1){println(n)}}',
    'non_integer': 'main(){let s = "yes"; if(s){println(s)}}',
    'index_variable': 'main(){let a=[1,2]; let n=2; println(a[n])}',
    'index_math': 'main(){let a=[1,2]; println(a[1+1])}',
    'index_large_set': 'main(){let a=[1,2,3,4,5,6,7]; println(a[7])}',
    'index_strings': 'main(){let a=["a","b"]; println(a[2])}',
    'index_split_minus': 'main(){let a=[1,2]; println(a[- /*offset*/ 1])}',
    'index_different_scope': 'main(){let a=[1,2]; if(true){println(a[2])}}',
    'index_empty': 'main(){let a: Array<Int64> = []; println(a[0])}',
}
