package firstlook

import cjdiag.*

main() {
    let source = #"main() { let n: Int64 = "three"; println(n) }"#
    // 这是精简过的 cjc 1.0.5 诊断。下面的 1 是这次编译的退出码。
    let raw = #"{"Diags":[{
        "DiagKind":"sema_mismatched_types", "Severity":"error",
        "Message":"mismatched types",
        "Location":{"File":"input.cj","Line":1,"Column":25},
        "MainHint":{"Content":"expected 'Int64', found 'Struct-String'"}
    }],"Num":{"Errors":1}}"#
    let view = diagnose(source, "input.cj", raw, 1)
    println("cjdiag 已就绪。以下是样例 input.cj 的诊断。")
    println(view.toText())
}
