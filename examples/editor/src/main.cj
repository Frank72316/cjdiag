package editor_sample

import cjdiag.*

main() {
    // An editor supplies the exact text and version it compiled.
    let document = "main() { let n: Int64 = three; println(n) }"
    let error = #"{"Diags":[{
        "DiagKind":"sema_undeclared_identifier","Severity":"error",
        "Message":"undeclared identifier 'three'",
        "Location":{"File":"input.cj","Line":1,"Column":25}
    }],"Num":{"Errors":1}}"#
    let view = diagnose(document, "input.cj", error, 1)
    let uri = "file:///project/main.cj"
    println(editorCodeActions(document, view, uri, 7))
    // An intervening keystroke invalidates this diagnostic's edit.
    println(editorCodeActions(document + " ", view, uri, 8))
}
