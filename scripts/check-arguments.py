"""Check prompted values with the release CLI and a second compiler invocation.
Only trusted, fixed development samples. Never execute a checked program.
"""
import argparse
import json
from pathlib import Path
import subprocess
import sys
from tempfile import TemporaryDirectory

sys.dont_write_bytecode = True
from argument_cases import CASES, BLOCKED, INVALID
from repair_checks import command, ROOT


def ask(cli, folder, source, *, answer=None, code=1):
    path = folder/'prompt.cj'
    path.write_bytes(source.encode())
    args = ['--json'] if answer is None else ['--ask', '--diff']
    p = subprocess.run([cli,'--review',*args,'prompt.cj'], cwd=folder,
                       input=b'' if answer is None else answer, timeout=90, capture_output=True)
    assert p.returncode==code and not p.stderr, (p.returncode,p.stdout[-360:].decode('utf8','replace'),p.stderr[:100])
    assert path.read_bytes()==source.encode()
    return json.loads(p.stdout) if answer is None else p.stdout.decode().replace('\r\n','\n')


def snapshot(folder, text, expected):
    source = folder/'input.cj'
    source.write_bytes(text.encode())
    p = command(['cjc','--diagnostic-format=json','--error-count-limit','8',
                 'input.cj','-o','checked'],folder)
    assert p.returncode == expected, (p.returncode, p.stderr[:200])
    assert source.read_bytes()==text.encode()
    return dict(source=text,exitCode=p.returncode,stderr=(p.stderr+p.stdout).decode('utf8'))


def inspect(cli,folder,case):
    report = ask(cli,folder,case.source)
    assert not report['executed'] and report['state']=='needs_input'
    assert len(report['rounds'])==int(case.shown!=case.source)
    view = report['rounds'][-1]['verification'] if report['rounds'] else report['original']
    issue,=view['issues']
    assert issue['suggestion'] is None and 'choices' not in issue
    prompt = issue.get('argument')
    assert prompt, str(issue)[:400]
    assert (prompt['functionName'],prompt['parameter'],prompt['typeName'],prompt['ordinal'])==(
        case.function,case.parameter,case.type,case.ordinal)
    def offset(line,sub):
        text=case.shown.splitlines()[line]
        return {'line':line,'character':len(text[:text.index(sub)].encode('utf-16-le'))//2}
    assert prompt['declaration']==offset(0,case.parameter+':')
    assert prompt['insertion']==offset(1,')) }')
    assert 'argument' not in report and 'home' not in prompt
    output = ask(cli,folder,case.source,answer=(case.answer+'\r\n').encode())
    assert '按你填写的参数复编' in output and '建议副本已重新编译通过' in output, output[-420:]
    assert '+ '+case.expected.splitlines()[1] in output, output[-420:]
    assert '原文件未改写，程序未运行' in output
    raw = snapshot(folder,case.shown,1)
    after = snapshot(folder,case.expected,0)
    return dict(case=case.name,source=case.source,paused=report,answer=case.answer,
                expected=case.expected,snapshot=raw,after=after)


def save(file, obj):
    if file:
        with file.open('x',encoding='utf8',newline='\n') as f:
            json.dump(obj,f,ensure_ascii=False,indent=2)
            f.write('\n')


def main():
    ap=argparse.ArgumentParser()
    ap.add_argument('--cli',type=Path)
    ap.add_argument('--interop',type=Path)
    ap.add_argument('--report',type=Path)
    args=ap.parse_args()
    index={case.name:case for case in CASES}
    assert len(index)==len(CASES) and not set(index)&set(BLOCKED)
    with TemporaryDirectory(prefix='cjdiag-arguments-') as tmp:
        folder=Path(tmp)
        if args.cli:cli=args.cli.resolve()
        else:
            subprocess.run([sys.executable,'-B',ROOT/'scripts/build-cli.py','--out',folder/'bin'],
                cwd=ROOT,check=True,timeout=180)
            cli=folder/'bin'/('cjdiag.exe' if sys.platform=='win32' else 'cjdiag')
        version=command([cli,'--version'], folder).stdout.decode().strip()
        compiler=command(['cjc','--version'],folder).stdout.decode().splitlines()
        rows,blocked,failed=[],[],[]
        for case in CASES:
            try:
                rows.append(inspect(cli,folder,case))
            except (AssertionError,KeyError,ValueError) as e:
                failed.append(case.name)
                print('FAIL',case.name,str(e)[:360],flush=True)
        for name,source in BLOCKED.items():
            try:
                report=ask(cli,folder,source,code=0 if name=='complete' else 1)
            except AssertionError as e:
                failed.append(name)
                print('BAD RESULT',name,str(e)[:300],flush=True)
                continue
            if any('argument' in issue for issue in report['original']['issues']):
                failed.append(name)
                print('UNEXPECTED PROMPT',name,flush=True)
            blocked.append(dict(case=name,source=source,paused=report))
        bad=0
        for name,answers in INVALID.items():
            for value in answers:
                text=ask(cli,folder,index[name].source,answer=(value+'\n').encode(),code=2)
                assert '复编通过' not in text
                bad+=1
        for value in [b'\n',b'\r\n',b'',b'2']:
            assert '未填写' in ask(cli,folder,index['empty'].source,answer=value)
        assert not failed,failed
        save(args.interop,dict(version=version,compiler=compiler,rows=rows,blocked=blocked))
        save(args.report,dict(library=version,compiler=compiler,scope='developer regression, no program executed',
             verified=[c.name for c in CASES],withheld=list(BLOCKED),invalid=bad,cancelled=4))
        print(f'PASS arguments: {len(rows)} entered and independently recompiled, {len(blocked)} withheld, '
              f'{bad} invalid values, 4 blank/EOF cancellations. Checked programs were not executed.')


if __name__=='__main__':
    main()
