// Render as plain text, never as Markdown, HTML or executable commands.
// Include only diagnostic excerpts and edits. A user chooses whether to save.
const visible=value=>String(value??'').replace(/[\u0000-\u001F\u007F\u202A-\u202E\u2066-\u2069]/gu,' ').trim();
const fragment=value=>value===''?'（插入）':JSON.stringify(value.length<=128?value:value.slice(0,127)+'…')
  .replace(/[\u202A-\u202E\u2066-\u2069]/gu,'?');

export function explain(text,result,version){
  const {issues,preview,menu,selected}=result;
  const heading=preview?'修改副本已通过编译':result.state==='already_passed'?'原文已通过编译':
    menu?'等待你选择原意':'需要手动核对原文';
  const lines=['cjdiag '+version+'  ·  仓颉 SDK 1.0.5','',heading,
    '单文件编译检查，未执行程序。编译通过仍需核对运行输出。'];
  if(result.rounds)lines.push('临时副本共复编 '+result.rounds+' 轮，试改 '+result.count+' 处。');
  if(issues.length)lines.push('','原文件中的提示');
  for(const d of issues.slice(0,32)){
    const at=Number.isSafeInteger(d.line)&&d.line>0?'第 '+d.line+' 行':'位置待确认';
    lines.push('',at+'  '+visible(d.title)+'  '+visible(d.code));
    if(d.reason)lines.push('  '+visible(d.reason));
    if(d.action)lines.push('  '+visible(d.action));
    for(const c of (d.clues??[]).slice(0,6))lines.push('  相关位置　行 '+c.line+'  '+visible(c.detail));
  }
  if(issues.length>32)lines.push('其余提示见编辑器问题面板。');
  if(menu?.argument){
    lines.push('','缺少一个参数',visible(menu.argument.question),visible(menu.argument.hint));
  }else if(menu){
    lines.push('','可选的改法');
    for(const c of menu.choices)lines.push('  '+visible(c.title)+'　'+fragment(c.before)+' → '+fragment(c.after));
    lines.push('  未选择改法，原文没有改变。');
  }
  if(preview){
    lines.push('','每一轮的改动','行号对应该轮修改前的副本。引号用于标出源码片段。');
    let current=text;
    for(const [index,plan] of preview.rounds.entries()){
      lines.push('','第 '+(index+1)+' 轮  '+(index===preview.rounds.length-1?'复编通过':'仍有报错'));
      for(const c of plan.changes){
        const line=current.slice(0,c.start).split('\n').length;
        const manual=selected && index===preview.rounds.length-1?
          (selected==='supply_argument'?'（用户填写）':'（用户选择）'):'';
        lines.push('  行 '+line+'  '+fragment(c.before)+' → '+fragment(c.after)+manual);
      }
      current=plan.changed;
    }
  }else if(result.last && result.rounds)lines.push('','最后一轮仍需核对',visible(result.last.title),visible(result.last.action));
  lines.push('','这是本次检查时的记录。若已修改代码，请重新检查。','内容可能包含代码片段，分享前请核对。');
  return lines.join('\n');
}
