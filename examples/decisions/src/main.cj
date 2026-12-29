package decisions

import cjdiag.compiler.*

main() {
    let source = "main() { println（three） }"
    let report = reviewSource(source)
    for (item in report.choices) {
        println(item.kind + "  " + item.title + "  →  " + item.after)
    }
    // Our example explicitly asks for the word, not the number.
    // In an editor, get this key from the user's actual selection.
    if (let Some(checked) <- report.choose(source, "print_text")) {
        if (let Some(copy) <- checked.verifiedCopy(source)) {
            println(copy)
        }
    }
    let stale = report.choose(source + " ", "print_text").isNone()
    println("stale=${stale}")
}
