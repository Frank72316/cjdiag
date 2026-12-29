"""Hand-written regression inputs. Each expected value is a complete, exact snapshot."""
from typing import NamedTuple


class Case(NamedTuple):
    name: str
    source: str
    state: str
    # Each pair is the exact text *after* one round and its number of independent edits.
    steps: tuple


CASES = []


def check(name, source, *steps, state='verified'):
    CASES.append(Case(name, source, state, steps))


def verify(name, source, expected, count=1):
    check(name, source, (expected, count))


def stop(name, source, state='needs_input'):
    check(name, source, state=state)


a = 'main() {\n    let count： Int64 = three\n    count += 1\n    println（“中文，标点！”）\n    println(count)\n}\n'
b = 'main() {\n    let count: Int64 = three\n    count += 1\n    println("中文，标点！")\n    println(count)\n}\n'
c = 'main() {\n    var count: Int64 = 3\n    count += 1\n    println("中文，标点！")\n    println(count)\n}\n'
check('two_stages', a, (b, 4), (c, 2))
check('local_then_mutation', 'main() {\n    let count Int64 = 1\n    count += 2\n    println(count)\n}',
      ('main() {\n    let count: Int64 = 1\n    count += 2\n    println(count)\n}', 1),
      ('main() {\n    var count: Int64 = 1\n    count += 2\n    println(count)\n}', 1))
check('array_then_property', 'main() { let scores = [81， 94]; println（scores.size()） }',
      ('main() { let scores = [81, 94]; println(scores.size()) }', 3),
      ('main() { let scores = [81, 94]; println(scores.size) }', 1))
check('identifier_offsets', 'main() { let 数量： Int64 = three; println("📦 数量：" + 数量) }',
      ('main() { let 数量: Int64 = three; println("📦 数量：" + 数量) }', 1),
      ('main() { let 数量: Int64 = 3; println("📦 数量：" + 数量.toString()) }', 2))
bad = 'func add(x Int64, y: Int64): Int64 { x + y }\n'
good = 'func add(x: Int64, y: Int64): Int64 { x + y }\n'
check('three_stages', bad + 'main() { println（add(three, 2)） }',
      (bad + 'main() { println(add(three, 2)) }', 2),
      (good + 'main() { println(add(three, 2)) }', 1),
      (good + 'main() { println(add(3, 2)) }', 1))
check('fourth_not_attempted', bad + 'main() { let n = add(three, 2); println（"总计" + n） }',
      (bad + 'main() { let n = add(three, 2); println("总计" + n) }', 2),
      (good + 'main() { let n = add(three, 2); println("总计" + n) }', 1),
      (good + 'main() { let n = add(3, 2); println("总计" + n) }', 1), state='round_limit')
check('ninth_not_attempted', 'main（） ｛\n    let 张数： Int64 ＝ three\n    println（张数）\n｝',
      ('main() {\n    let 张数: Int64 = three\n    println(张数)\n}', 8), state='limit_exceeded')
check('ambiguous_after_round', 'main() { println（three） }', ('main() { println(three) }', 2), state='needs_input')

verify('array_comma', 'main() { let xs = [81， 94]; println(xs) }', 'main() { let xs = [81, 94]; println(xs) }')
verify('colon', 'main() { let n： Int64 = 3; println(n) }', 'main() { let n: Int64 = 3; println(n) }')
verify('narrow_quotes', 'main() { println(“你好，世界！”) }', 'main() { println("你好，世界！") }')
verify('symmetric_quotes', 'main() { println(＂文字＂) }', 'main() { println("文字") }')
verify('empty_quotes', 'main() { println(“”) }', 'main() { println("") }')
verify('inner_brackets', 'main() { println(“x(9)，值是：3”) }', 'main() { println("x(9)，值是：3") }')
verify('punctuation_in_comment', 'main() { /* （ */ println（"保留）"） }', 'main() { /* （ */ println("保留）") }', 2)
verify('different_parens', 'main() { println（42) }', 'main() { println(42) }')
verify('declaration', 'main() { let n：Int64＝2；println（n） }', 'main() { let n:Int64=2;println(n) }', 5)
verify('member_dot', 'main() { let a = [1,2]; println(a。size) }', 'main() { let a = [1,2]; println(a.size) }')
verify('brackets', 'main() { let a = ［1， 2］; println(a[0]) }', 'main() { let a = [1, 2]; println(a[0]) }', 3)
verify('indent', 'main() {\n　　println(3)\n}', 'main() {\n  println(3)\n}', 2)
verify('bom_crlf', '\ufeffmain() {\r\n\tprintln("🐇"); println（2） // 不改（注释）\r\n}\r\n',
       '\ufeffmain() {\r\n\tprintln("🐇"); println(2) // 不改（注释）\r\n}\r\n', 2)
verify('join_right', 'main() { let price = 36; println("价格：" + price) }',
       'main() { let price = 36; println("价格：" + price.toString()) }')
verify('join_left', 'main() { let n = 3; println(n + "人") }', 'main() { let n = 3; println(n.toString() + "人") }')
verify('join_bool', 'main() { let ok = true; println("通过 " + ok) }',
       'main() { let ok = true; println("通过 " + ok.toString()) }')
verify('join_two_names', 'main() { let total = 42; let title = "人数"; println(title + total) }',
       'main() { let total = 42; let title = "人数"; println(title + total.toString()) }')

for form, name in [('len(a)', 'len_builtin'), ('length(a)', 'length_builtin'), ('a.len', 'len_field'),
                   ('a.len()', 'len_method')]:
    verify(name, 'main() { let a = [1,2,3]; println(' + form + ') }',
           'main() { let a = [1,2,3]; println(a.size) }')
stop('string_has_other_units', 'main() { let s = "中文"; println(s.len()) }')
stop('len_extra_argument', 'main() { let a = [1,2,3]; println(a.len(1)) }')
stop('len_comment', 'main() { let a = [1,2,3]; println(a.len /*keep*/ ()) }')
stop('len_custom', 'class Box { private let len: Int64 = 4 }\nmain() { let a = Box(); println(a.len) }')
stop('len_mutable', 'main() { var a = [1,2,3]; println(len(a)) }')
stop('bounds', 'main() { let a = [1,2,3]; println(a[3]) }')
stop('empty_array', 'main() { let a = Array<Int64>(); println(a[0]) }')
stop('negative_index', 'main() { let a = [1,2,3]; println(a[-1]) }')
stop('too_large', 'main() { let n: Int8 = 128; println(n) }')
stop('negative_unsigned', 'main() { let n: UInt8 = -1; println(n) }')
stop('ambiguous_print', 'main() { println(three) }')
stop('ambiguous_equal', 'main() { var x = 0; if (x ＝ 2) { println(x) } }')
stop('decimal_comma', 'main() { let cost = 2，5; println(cost) }')
stop('decimal_dot', 'main() { let cost = 2。5; println(cost) }')
stop('ambiguous_bracket', 'main() { let a = 【1，2】; println(a[0]) }')
stop('unpaired', 'main() { println(“你好) }')
stop('interpolation', 'main() { let who = "小明"; println(“你好，${who}”) }')
stop('ambiguous_escape', 'main() { println(“a\\nb”) }')
stop('compound', 'main() { let n = 4; println("值=" + n + 1) }')
stop('calculation', 'main() { let n = 3; println("ok" + (n + 1)) }')
stop('arithmetic', 'main() { let n = 3－1; println(n) }')
stop('overlap_imports', 'main() { let s = HashSet<Int64>(); let a = ArrayList<Int64>(); println(s); println(a) }', 'overlap')
stop('compiler_limit', 'main（） ｛\n    let 张数： Int64 ＝ three；\n    println（张数）\n｝', 'incomplete')
stop('literal', 'main() { println("小明说：“作业完成！”") }', 'already_passed')
stop('comment', 'main() { println(3) /* 这里使用（全角标点） */ }', 'already_passed')
