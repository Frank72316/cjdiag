// The menu uses only these fixed, locally authored examples.
export const examples = [
  {label:'输出数字还是单词',detail:'想显示单词 three，先选输出文字。',source:`main() {
    println(three)
}`},
  {label:'多处报错 · 计数器',detail:'分两轮检查标点、可变声明和初始值。',source:`main() {
    let count： Int64 = three
    count += 1
    println（“你好，仓颉！”）
    println(count)
}`},
  {label:'判断正数还是非零',detail:'n 是 -2，两个条件会进入不同的分支。',source:`main() {
    let n = -2
    if (n) {
        println("进入分支")
    } else {
        println("跳过分支")
    }
}`},
  {label:'数组下标从 0 开始',detail:'选四个分数里的第二项，核对下标是不是 1。',source:`main() {
    let scores = [52, 81, 94, 66]
    println(scores[4])
}`},
  {label:'函数声明与实参',detail:'留意调用处的 three 与第一行的 n 有什么关系。',source:`func square(n: Int64): Int64 { n * n }
main() {
    println(square(three))
}`},
  {label:'缺少一个参数',detail:'要计算 2 + 3。确认 2 是第一个加数，再填入第二个加数。',source:`func add(a: Int64, b: Int64): Int64 { a + b }
main() {
    println(add(2))
}`}
];
