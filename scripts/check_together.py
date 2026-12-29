"""Real cjc, known examples. Never execute any of the submitted programs."""
import json


def check_together(root, run, version):
    def expect(condition, detail):
        if not condition:
            raise SystemExit("Combined source contract: " + detail)

    def result(rc, *files):
        data = json.loads(run(rc, '--json', '--together', *files))
        expect(data['mode'] == 'together' and data['executed'] is False and
               data['schemaVersion'] == 1, 'mode')
        if rc == 2:
            return data['error']
        expect(data['libraryVersion'] == version and data['exitCode'] == rc and
               data['status'] == ('compile_failed' if rc else 'compile_passed'), 'one status')
        expect('items' not in data and 'passed' not in data and
               set(data) == {'libraryVersion', 'schemaVersion', 'exitCode', 'status', 'mode',
                             'executed', 'parseState', 'issues', 'parts', 'truncated'}, 'top-level keys')
        if files != ('--demo',):
            expect(data['parts'] == len(files), 'one source list')
        for note in data['issues']:
            expect(set(note) == {'severity', 'location', 'references'}, 'anonymous issues')
            for point in [note['location'], *note['references']]:
                expect(set(point) == {'part', 'line', 'column', 'utf16Column', 'role'}, 'anonymous location')
        expect(not any(x in json.dumps(data) for x in ['.cj', 'Int64', 'add', 'secret_id_738', 'main()']),
               'no names, code or compiler messages in JSON')
        return data

    missing = 'main() {\n    println(add(2))\n}\n'
    fixed = missing.replace('add(2)', 'add(2, 3)')
    helper = 'func add(a: Int64, b: Int64): Int64 {\n    a + b\n}\n'
    sources = {
        '入口 甲.cj': missing, 'math.cj': helper, 'fixed.cj': fixed, 'other/math.cj': missing,
        'twice.cj': 'main() { println(1) }\n', 'other.cj': 'package other\n' + helper,
        'multi.cj': 'main() { println(unknownName) }\n',
        'bad-helper.cj': helper.replace('a + b', 'a + missingValue'),
        'warn.cj': fixed.replace('    println', '    let secret_id_738 = 1\n    println'),
        'zh.cj': '\ufeff' + missing.replace('    println', '    /* 茶🪁 */ println').replace('\n','\r\n'),
        'note.cj': '// 同一个包，含有中文和 CRLF\r\n' + helper.replace('\n','\r\n'),
        'same.cj': 'package calc\n' + fixed,
        'samefunc.cj': 'package calc\n' + helper,
    }
    more = {f'func{i}.cj': f'func f{i}(): Int64 {{ {i} }}\n' for i in range(6)}
    sources.update(more)
    for name, source in sources.items():
        expect(not (root/name).exists(), 'fixture collides with another case')
        (root/name).parent.mkdir(exist_ok=True)
        (root/name).write_bytes(source.encode('utf-8'))

    main = '入口 甲.cj'
    expect(result(1, main, 'math.cj') == result(1, '--demo'), 'demo parity')
    expect('候选声明  [2] 第 1 行' in run(1, '--together', main, 'math.cj'), 'human reference')
    expect('func add(a: Int64' in run(1, '--together', '--demo'), 'show related declaration')
    same = result(1, 'math.cj', 'other/math.cj')['issues']
    expect(len(same)==1 and same[0]['location']['part']==2 and
           same[0]['references']==[dict(part=1,line=1,column=6,utf16Column=5,role='candidate')],
           'reverse order and same base name')
    [zh] = result(1, 'zh.cj', 'note.cj')['issues']
    prefix = '    /* 茶🪁 */ println(add'
    expect(zh['location'] == dict(part=1, line=2, column=len(prefix.encode())+1,
           utf16Column=len(prefix.encode('utf-16le'))//2,role='primary') and
           zh['references'][0]['line']==2,'BOM, Chinese, surrogate and CRLF')
    independent = json.loads(run(1, '--json', 'fixed.cj', 'math.cj'))
    expect(independent['failed']==2 and independent['passed']==0, 'two false leads in separate builds')
    expect(result(0,'fixed.cj','math.cj')['issues']==[], 'shared entry')
    expect(result(0,'same.cj','samefunc.cj')['issues']==[], 'matching explicit package')
    expect(result(0,'fixed.cj','math.cj',*more)['parts']==8,'upper bound')
    many = 'main() {\n' + ''.join(f'    let extra{i} = {i}\n' for i in range(70))+'    println(add(1, 3))\n}\n'
    (root/'many.cj').write_bytes(many.encode('utf8'))
    notices = result(0,'many.cj','math.cj')
    expect(notices['truncated'] and len(notices['issues'])==64, 'trim large warning view')
    [warning] = result(0,'warn.cj','math.cj')['issues']
    expect(warning['severity']=='warning' and warning['location']['part']==1,'warning on success')
    expect('同一程序有多个 main' in run(1,'--together','正常.cj','twice.cj'), 'multiple entries')
    expect('包名不一致' in run(1,'--together','fixed.cj','other.cj'), 'package mismatch')
    expect('可执行程序缺少入口' in run(1,'--together','math.cj','func1.cj'),'no entry')
    errors = result(1,'multi.cj','bad-helper.cj')['issues']
    expect({i['location']['part'] for i in errors}=={1,2} and not any(i['references'] for i in errors),
           'errors in both files and no invented relationship')
    expect(result(2,main)=='file_count' and result(2,*([main]*9))=='file_count', 'input limits')
    expect(result(2,main,'./'+main)=='duplicate', 'same path twice')
    for bad in ('empty.cj','bad.cj','absent.cj','too-big.cj','ignored.txt','directory.cj'):
        expect(result(2,main,bad)=='input_error','reject incomplete source group')
    for name, source in sources.items():
        expect((root/name).read_bytes()==source.encode('utf-8'), 'source snapshot changed')
    print('PASS  together: shared cjc invocation, cross-file notes, reversed files, Unicode, 8 parts, controls and privacy')
