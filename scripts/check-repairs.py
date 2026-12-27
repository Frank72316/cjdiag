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


EXPECTED = {}
MULTIPLE = {
    'assign_quoted': ['sema_mismatched_types', 'sema_type_incompatible'],
    'assign_narrow': ['sema_mismatched_types', 'sema_type_incompatible'],
    'unit_call': ['sema_mismatched_types', 'sema_no_match_function_declaration_for_call'],
    'keyword_escape': ['parse_expected_one_of_identifier_or_pattern', 'parse_expected_right_delimiter'],
    'keyword_reused': ['parse_expected_one_of_identifier_or_pattern', 'parse_expected_right_delimiter'],
    'collection_twice': ['sema_undeclared_type_name', 'sema_undeclared_identifier'],
    'incomplete_expression': ['parse_expected_right_delimiter', 'parse_expected_expression'],
}


def exact(name, marked, kind, after, clues=()):
    """The expected site, including a zero-width insertion, is fixed before running cjc."""
    prefix, rest = marked.split('«')
    before, suffix = rest.split('»')
    EXPECTED[name] = prefix + after + suffix + '\n'
    case(name, prefix + before + suffix, kind, before, after, clues)


exact('member_array', 'main() { let a = [9,8]; println(a.«szie») }', 'similar_member', 'size')
exact('member_property_call', 'main() { let s = "hi"; println(s.«szie()») }', 'similar_member', 'size')
exact('member_slice', 'main() { let a = [5, 8, 6]; println(a.«slcie»(1,2)) }', 'similar_member', 'slice')
exact('member_string', 'main() { let 数据="数据"; println(数据.«contians»("数")) }', 'similar_member', 'contains')
exact('member_short', 'main() { let a = [9, 5]; println(a.«siz») }', 'similar_member', 'size')
exact('delimiter_multibyte', 'main() {\n    println("你好🐰"«»\n}', 'close_delimiter', ')', ['opening_delimiter'])
exact('delimiter_subscript', 'main(){let x=[1,2];println(x[0«»)}', 'close_delimiter', ']', ['opening_delimiter'])
exact('delimiter_eof', 'main() { println(1)«»', 'close_delimiter', ' }', ['opening_delimiter'])
exact('delimiter_string', 'main() { println("((🐰"«» }', 'close_delimiter', ')', ['opening_delimiter'])
exact('delimiter_expression', 'main() { println((3 + 4)«» }', 'close_delimiter', ')', ['opening_delimiter'])
exact('keyword_escape', 'main(){ let «prop» = 1; println("done") }', 'escaped_keyword', '`prop`')
exact('named_cost', 'func shipping(weight!: Int64): Int64 { weight * 2 }\nmain() { println(shipping(«3»)) }',
      'named_argument', 'weight: 3')
exact('named_user', 'func greet(name!: String): Unit { println(name) }\nmain() { greet(«"Amy"») }',
      'named_argument', 'name: "Amy"')
exact('if_flag', 'main() { let ok=true; if «ok» {println(4)} }', 'condition_parentheses', '(ok)')
exact('if_true', 'main() { if «true» {println(4)} }', 'condition_parentheses', '(true)')
exact('collection_list', '«»main() { let a = ArrayList<Int64>(); a.add(3); println(a.size) }',
      'collection_import', 'import std.collection.ArrayList\n')
exact('collection_package', 'package exercise\n«»main() { let a = HashMap<String,Int64>(); println(a.size) }',
      'collection_import', 'import std.collection.HashMap\n')
exact('collection_twice', '«»main() { let a: HashSet<Int64> = HashSet<Int64>(); println(a.size) }',
      'collection_import', 'import std.collection.HashSet\n')
case('member_wrong_arity', 'main(){let a=[1,2]; println(a.slcie(1..2))}')
case('member_wrong_argument', 'main(){let s="hello"; println(s.contians(3))}')
case('member_unrelated_type', 'main(){let a=[9]; println(a.contians("hi"))}')
case('member_call_comment', 'main(){let a=[1,2]; println(a.szie(/*keep*/))}')
case('member_unknown', 'main(){let a=[1,2]; println(a.height)}')
case('member_property_args', 'main(){let a=[1,2]; println(a.szie(2))}')
case('unresolved_brackets', 'main() { let x=[1,2]; println(x[1 }', clues=['opening_delimiter'])
case('after_comment', 'main() { println("ok" /* note */ }', clues=['opening_delimiter'])
case('incomplete_expression', 'main() { let x = 3; println(x + }', clues=['opening_delimiter'])
case('keyword_reused', 'main(){ let prop = 1; println(prop) }')
case('complex_condition', 'main(){ let x=2; if x > 1 { println(x) } }')
case('complex_named_arg', 'func price(total!: Int64): Int64 { total - 1 }\nmain(){ println(price(1 + 3)) }')
case('redefined_variable', 'main(){let n = 1; let n = 2; println(n)}', clues=['previous_definition'])
case('import_elsewhere', 'import std.collection.HashSet\nmain() { let a = ArrayList<Int64>(); println(a.size) }')


# Same token, different expected value contracts. Check the type clue as
# well as the exact replacement, including a second argument on another line.
exact('assign_again', 'main(){var result: Int64 = 0; result = «three»; println(result)}',
      'number_word', '3', ['assignment_type'])
exact('assign_quoted', 'main(){\n    var 张数: Int16 = 0\n    张数 = «"七"»\n    println(张数)\n}',
      'integer_text', '7', ['assignment_type'])
exact('assign_bool', 'main(){var ok: Bool = false; ok = «True»; println(ok)}',
      'boolean_case', 'true', ['assignment_type'])
exact('return_word', 'func answer(): Int64 {return «three»}\nmain(){println(answer())}',
      'number_word', '3', ['return_type'])
exact('return_string', 'func whole(): UInt8 {«"35"»}\nmain(){println(whole())}',
      'integer_text', '35', ['return_type'])
exact('return_bool', 'func done(): Bool {return «"true"»}\nmain(){println(done())}',
      'boolean_text', 'true', ['return_type'])
exact('argument_word', 'func square(n: Int64): Int64 {n * n}\nmain(){println(square(«three»))}',
      'number_word', '3', ['parameter_type'])
exact('argument_text', 'func twice(n: Int16): Int16 {n + n}\nmain(){println(twice(«"5"»))}',
      'integer_text', '5', ['parameter_type'])
exact('argument_second', 'func show(name: String, ready: Bool): Unit {println(name);println(ready)}\n'
      'main(){show("🐰", «False»)}', 'boolean_case', 'false', ['parameter_type'])
exact('argument_nested', 'func plus(a:Int64,b:Int64):Int64 {a+b}\nmain(){println(plus(plus(1,2),«四»))}',
      'number_word', '4', ['parameter_type'])
exact('small_case', 'main(){let n = 3; println(«N»)}', 'similar_local', 'n', ['similar_local'])
exact('ascii_caps', 'main(){let total = 3; println(«TOTAL»)}', 'similar_local', 'total', ['similar_local'])
exact('typography_bool', 'main(){let ready: «bool» = true;println(ready)}', 'builtin_type', 'Bool')
exact('spelling_boolean', 'main(){let ready: «Boolean» = false;println(ready)}', 'builtin_type', 'Bool')
exact('typography_string', 'main(){let 名字: «string» = "仓颉";println(名字)}', 'builtin_type', 'String')
exact('typography_int', 'main(){let n: «int64» = 30;println(n)}', 'builtin_type', 'Int64')
exact('typography_uint', 'main(){let n: «Uint16» = 65535;println(n)}', 'builtin_type', 'UInt16')
exact('print_case', 'main(){let count = 3; «Println»(count)}', 'output_name', 'println')
exact('print_swap', 'main(){«prinltn»(1)}', 'output_name', 'println')
exact('print_plain', 'main(){«PRINT»("hi")}', 'output_name', 'print')

case('print_or_variable', 'main(){println(three)}')
case('implicit_type', 'main(){let total = three; println(total)}')
case('assign_compound_value', 'main(){var n:Int64=0;n = three + 1;println(n)}')
case('assign_inferred_type', 'main(){var n=0;n = three;println(n)}')
case('assign_outside_block', 'main(){var n:Int64=0;if(true){n = three};println(n)}')
case('assign_narrow', 'main(){var n:UInt8=0;n = "-2";println(n)}', clues=['assignment_type'])
case('return_compound', 'func step():Int64 {return three + 1}\nmain(){println(step())}')
case('return_outside_body', 'func step():Int64 {if(true){return three};return 4}\nmain(){println(step())}')
case('return_inferred', 'func step() {return three}\nmain(){println(step())}')
case('argument_overloaded', 'func show(n: Int64):Unit{println(n)}\nfunc show(s:String):Unit{println(s)}\nmain(){show(three)}')
case('argument_compound', 'func square(n:Int64):Int64 {n*n}\nmain(){println(square(three+3))}')
case('argument_too_large', 'func square(n:Int8):Int8 {n*n}\nmain(){println(square("128"))}', clues=['parameter_type'])
case('argument_bool_and_number', 'func done(x:Bool):Bool{x}\nmain(){println(done(three))}', clues=['parameter_type'])
case('small_unrelated', 'main(){let a=5; println(a);println(b)}')
case('spelling_conflict', 'main(){let team=1;let Team=2;println(team+Team);println(TEAM)}')
case('type_literal_conflict', 'main(){let n:int64="4";println(n)}')
case('type_capacity', 'main(){let n:uint8=256;println(n)}')
case('print_ambiguous', 'main(){printl(3)}')
case('print_wrong_arity', 'main(){Println(2, 3)}')
case('print_in_expression', 'main(){let x = Println(1);println(x)}')


exact('newline_case', 'main(){let count=2\nlet x=«COUNT»\nprintln(x)}', 'similar_local', 'count', ['similar_local'])
exact('newline_spelling', 'main(){let total=1\nprintln(«totla»)}', 'similar_local', 'total', ['similar_local'])
case('self_init', 'main(){let tree:Int64=three;println(tree)}')
case('self_inferred', 'main(){let tree=three;println(tree)}')
case('self_nested', 'main(){let total = Int64(totla);println(total)}')
case('self_assignment', 'main(){var n=2;n=N;println(n)}')
case('word_or_local', 'main(){let tree=2;println(tree);let n:Int64=three;println(n)}', clues=['similar_local'])
case('print_or_local', 'main(){let tree=1;println(tree);println(three)}', clues=['similar_local'])


# Punctuation recovery and typed arrays. Keep the complete set of compiler
# errors for each cascade, including every declined ambiguous counterpart.
for name in ('colon_param', 'colon_param_str', 'colon_param_cn', 'param_unknown',):
    MULTIPLE[name] = ['parse_expected_right_delimiter', 'parse_expected_character']
for name in ('colon_amount', 'colon_label', 'colon_range', 'colon_expr', 'colon_wrong',):
    MULTIPLE[name] = ['parse_expected_one_of_type_or_initializer', 'parse_expected_character']
for name in ('colon_value',):
    MULTIPLE[name] = ['parse_expected_one_of_type_or_initializer', 'parse_expected_character', 'parse_expected_expr_or_decl_in']
for name in ('colon_ret', 'colon_ret_string', 'return_unknown',):
    MULTIPLE[name] = ['parse_missing_body', 'parse_expected_character']
for name in ('comma_call', 'comma_three', 'comma_bool', 'comma_text', 'comma_subscript', 'comma_overload', 'comma_unrelated', 'comma_not_arity', 'comma_bad_type', 'comma_expr',):
    MULTIPLE[name] = ['parse_expected_right_delimiter', 'parse_expected_character', 'parse_expected_expr_or_decl_in']
exact('typed_array', 'main(){let n:Array<Int16> = [1, «"3"», 2];println(n)}',
      'integer_text', '3', ['array_element_type'])
exact('bool_array', 'main(){let status: Array<Bool> = [«True», false];println(status)}',
      'boolean_case', 'true', ['array_element_type'])
exact('word_array', 'main(){let counts: Array<UInt8> = [1, «three»];println(counts)}',
      'number_word', '3', ['array_element_type'])
exact('string_array', 'main(){let extra:Array<Int64> = [1, 2, «"三"»];println(extra)}',
      'integer_text', '3', ['array_element_type'])
exact('quote_print', 'main(){\n    println("今天🐇«»)\n}',
      'close_quote', '"', ['opening_quote'])
exact('quote_single', 'main(){\n    println(\'Cangjie!«»)\n}',
      'close_quote', '\'', ['opening_quote'])
exact('quote_semicolon', 'main(){\n    println("hello«»);\n}',
      'close_quote', '"', ['opening_quote'])
exact('quote_decl', 'main(){\nlet label: String = "小白兔«»\nprintln(label)\n}',
      'close_quote', '"', ['opening_quote'])
exact('quote_oneline', 'main(){ print("Cangjie!«») }',
      'close_quote', '"', ['opening_quote'])
exact('colon_param', 'func twice(n«» Int64):Int64 {n*2}\nmain(){println(twice(3))}',
      'parameter_colon', ':', ['separator_after'])
exact('colon_param_str', 'func say(s«» String):Unit {println(s)}\nmain(){say("hi")}',
      'parameter_colon', ':', ['separator_after'])
exact('colon_param_cn', 'func 加法(甲: Int64, 乙«» Int64):Int64 {甲+乙}\nmain(){println(加法(2,5))}',
      'parameter_colon', ':', ['separator_after'])
exact('colon_amount', 'main(){\n  let 金额«» Int64 = 44\n println(金额)\n}',
      'local_colon', ':', ['separator_after'])
exact('colon_value', 'main(){let count«» Int64 = 3;println(count)}',
      'local_colon', ':', ['separator_after'])
exact('colon_label', 'main(){\n  let s«» String = "test"\n  println(s)\n}',
      'local_colon', ':', ['separator_after'])
exact('colon_ret', 'func a(x:Int64)«» Int64 {x+1}\nmain(){println(a(1))}',
      'return_colon', ':', ['separator_after'])
exact('colon_ret_string', 'func label()«» String {"hi"}\nmain(){println(label())}',
      'return_colon', ':', ['separator_after'])
exact('comma_call', 'func add(x:Int64,y:Int64):Int64{x+y}\nmain(){println(add(12«» 3))}',
      'argument_comma', ',', ['separator_after'])
exact('comma_three', 'func a(x:Int64,y:Int64,z:Int64):Int64{x+y+z}\nmain(){println(a(1,2«» 3))}',
      'argument_comma', ',', ['separator_after'])
exact('comma_bool', 'func mix(a:Int64, b:Bool):Int64{if(b){a}else{1}}\nmain(){\n    println(mix(42«» true))\n}',
      'argument_comma', ',', ['separator_after'])
exact('comma_text', 'func greet(a:String,b:String):String{a+b}\nmain(){\n println(greet("小"«» "兔"))\n}',
      'argument_comma', ',', ['separator_after'])
exact('comma_list', 'main(){let values=[1«» 2,3];println(values)}',
      'array_comma', ',', ['separator_after'])
exact('comma_typed', 'main(){\n  let a: Array<Int64> = [1, 2«» 3]\n  println(a)\n}',
      'array_comma', ',', ['separator_after'])
exact('comma_words', 'main(){let labels=["abc"«» "hello", "world"]; println(labels)}',
      'array_comma', ',', ['separator_after'])
case('quote_escape', 'main(){\n    println("name\\"?)\n}')
case('quote_open', 'main() {\nprintln("test\n}')
case('quote_unknown', 'main(){\n    label("text)\n}')
case('quote_comment', 'main(){\n    println("say // maybe)\n}')
case('quote_inner', 'main(){\n    println("a (test))\n}')
case('quote_complex', 'main(){\n    println("a) + 1)\n}')
case('quote_nontxt', 'main(){\n    let n: Int64 = "3\n    println(n)\n}')
case('param_unknown', 'func t(n Double):Double {n}\nmain(){println(t(3.0))}')
case('colon_range', 'main(){\nlet n UInt8 = 300\nprintln(n)\n}')
case('colon_expr', 'main(){\nlet n Int64 = 1+2\nprintln(n)\n}')
case('colon_wrong', 'main(){\nlet n Bool = 3\nprintln(n)\n}')
case('return_unknown', 'func f() NotAType {3}\nmain(){println(f())}')
case('comma_no_other', 'main(){let a = [1 2];println(a)}')
case('comma_mixed', 'main(){let a = [1 2, "3"];println(a)}')
case('comma_subscript', 'main(){let a = [1,2,3];println(a[1 2])}')
case('comma_overload', 'func f(x:Int64,y:Int64):Int64{x+y}\nfunc f(x:Bool,y:Bool):Bool{x||y}\nmain(){println(f(2 3))}')
case('comma_unrelated', 'main(){\n println(2 3)\n}')
case('comma_not_arity', 'func f(x:Int64):Int64{x}\nmain(){println(f(2 3))}')
case('comma_bad_type', 'func f(x:Int64,y:Bool):Int64{if(y){x}else{0}}\nmain(){println(f(2 3))}')
case('comma_expr', 'func f(x:Int64,y:Int64):Int64{x+y}\nmain(){println(f(1+2 3))}')
case('array_untyped', 'main(){let ns=[1,"2",3];println(ns)}')
case('array_wrong', 'main(){let ns:Array<UInt8> = [0,"256"];println(ns)}')
case('array_math', 'main(){let ns:Array<Int64> = [1,three+1,2];println(ns)}')
case('isolated_else', 'main(){\n    let x = 3\n    else {println(x)}\n}')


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
    assert a <= b and source[a:b] == edit['before'], (source, edit)
    if a == b:
        assert edit['kind'] in {'close_delimiter', 'collection_import', 'close_quote', 'parameter_colon',
                                'local_colon', 'return_colon', 'argument_comma', 'array_comma'} and edit['after'], edit
    return source[:a] + edit['after'] + source[b:]


def inspect_one(inspector, folder, spec, captures):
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
    if name in MULTIPLE:
        assert sorted(x['code'] for x in errors) == sorted(MULTIPLE[name]), errors
        if name == 'collection_twice':
            assert errors[0]['suggestion'] == errors[1]['suggestion']
        else:
            assert all(x['suggestion'] is None for x in errors[1:]), errors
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
        assert revised == EXPECTED.get(name, expected), 'Unexpected edit'
        (folder / 'input.cj').write_bytes(revised.encode())
        second = command(compiler, folder)
        assert second.returncode == 0, second.stderr[:260]
    if captures is not None:
        # Only the hand-written fixture, compiler bytes and independently checked
        # expectation. Do not give another consumer the library's output.
        captures.append(dict(case=name, source=source, stderr=initial.stderr.decode('utf-8'),
                             exitCode=initial.returncode, proposal=kind,
                             expected=EXPECTED.get(name, expected) if kind else None))
    return dict(case=name, code=error['code'], codes=[x['code'] for x in errors], proposal=kind, before=before if kind else None,
                after=after if kind else None, clues=[x['kind'] for x in error['clues']],
                originalExit=initial.returncode, recompiledExit=0 if kind else None)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--report', type=Path, help='Optional new JSON report, outside the package')
    parser.add_argument('--interop', type=Path, help='New JSON file of fixed compiler inputs for an external consumer')
    args = parser.parse_args()
    captures = [] if args.interop else None
    if not __debug__:
        raise SystemExit('Run without -O so all checks are active')
    with TemporaryDirectory(prefix='cjdiag-repairs-') as workspace:
        base = Path(workspace)
        inspector = build(base)
        version = command(['cjc', '--version'], base).stdout.decode().splitlines()
        rows, failures = [], []
        for spec in CASES:
            try:
                rows.append(inspect_one(inspector, base, spec, captures))
            except (AssertionError, ValueError, KeyError) as exc:
                failures.append(spec[0])
                print('FAIL', spec[0], str(exc)[:370], flush=True)
        if failures:
            raise SystemExit('Failed ' + str(len(failures)) + ' of ' + str(len(CASES)) + ': ' + ', '.join(failures))
        counts = Counter(r['proposal'] or 'withheld' for r in rows)
        print('PASS', len(rows), 'programs with real cjc errors.', len(rows) - counts['withheld'],
              'expected one-span edits recompiled,', counts['withheld'], 'negative controls withheld.')
        print(dict(counts))
        if args.interop:
            with args.interop.open('x', encoding='utf-8', newline='\n') as f:
                json.dump(dict(kind='cjdiag-interop-v1', compiler=version, cases=captures), f, ensure_ascii=False)
        if args.report:
            with args.report.open('x', encoding='utf-8') as f:
                json.dump(dict(compiler=version, scope='developer regression; no example executed', rows=rows),
                          f, indent=2, ensure_ascii=False)


if __name__ == '__main__':
    main()
