package cjdiag

import std.unittest.*
import std.unittest.testmacro.*

@Test
func guideKnownErrors(): Unit {
    let codes = [
        "lex_illegal_unicode", "lex_unknown_start_of_token", "lex_expected_digit",
        "sema_undeclared_identifier",
        "sema_undeclared_type_name",
        "sema_redefinition",
        "parse_expected_one_of_identifier_or_pattern",
        "parse_expected_one_of_type_or_initializer",
        "sema_used_before_initialization",
        "sema_cannot_assign_to_immutable",
        "sema_mismatched_types",
        "sema_cannot_convert_literal",
        "sema_exceed_num_value_range",
        "sema_inconsistency_elemType",
        "sema_invalid_binary_expr",
        "chir_divisor_is_zero",
        "chir_idx_out_of_bounds",
        "sema_wrong_number_of_arguments",
        "sema_parameters_and_arguments_mismatch",
        "sema_need_named_argument",
        "sema_invalid_named_arguments",
        "sema_generic_argument_no_match",
        "sema_unable_to_infer_generic_func",
        "sema_no_match_operator_function_call",
        "sema_not_member_of",
        "sema_invalid_access_control",
        "sema_invalid_loop_control",
        "lex_unterminated_single_line_string",
        "parse_expected_expr_or_decl_in",
        "parse_expected_character",
        "parse_expected_pattern",
        "parse_missing_body",
        "parse_expected_expression",
        "parse_expected_right_delimiter",
        "parse_expected_left_paren_after",
        "sema_missing_entry", "sema_redefinition_entry", "sema_overload_conflicts",
        "package_multiple_package_declarations"
    ]
    for (code in codes) {
        let item = guidance(Diagnostic(code, "error", "original", "", "sample.cj", 1, 1))
        @Expect(item.matched)
        @Expect(!item.title.isEmpty())
        @Expect(!item.reason.isEmpty())
        @Expect(!item.action.isEmpty())
        @Expect(item.example.contains("main()"))
    }
}

@Test
func guideTypeAndValueParameters(): Unit {
    let hint = "expected 1 argument, found 2"
    let args = guidance(Diagnostic("sema_wrong_number_of_arguments", "error", "", hint, "", 0, 0))
    @Expect(args.reason.contains(hint))
    @Expect(args.action.contains("参数个数"))
    let types = guidance(Diagnostic("sema_generic_argument_no_match", "error", "", "", "", 0, 0))
    @Expect(types.action.contains("类型实参"))
    @Expect(types.example.contains("<Int64>"))
    let named = guidance(Diagnostic("sema_need_named_argument", "error", "", "", "", 0, 0))
    @Expect(named.action.contains("冒号"))
}

@Test
func guideParsedDiagnostic(): Unit {
    let raw = "{\"Diags\":[{\"Severity\":\"error\",\"DiagKind\":\"sema_mismatched_types\"," +
        "\"Message\":\"mismatched types\",\"MainHint\":{\"Content\":\"expected 'Bool', found 'Int64'\"}}]," +
        "\"Num\":{\"Errors\":1}}"
    let d = parseDiagnostics(raw, 1).diagnostics[0]
    let item = guidance(d)
    @Expect(item.matched)
    @Expect(item.reason.contains("expected 'Bool', found 'Int64'"))
    @Expect(item.action.contains("类型"))
    @Expect(d.message, "mismatched types")
}

@Test
func guideWarningsAndUnknowns(): Unit {
    let unused = guidance(Diagnostic("chir_dce_unused_variable", "warning", "", "", "", 0, 0))
    @Expect(unused.matched)
    @Expect(unused.reason.contains("警告"))
    let note = guidance(Diagnostic("sema_mismatched_types", "note", "detail", "", "", 0, 0))
    @Expect(!note.matched)
    @Expect(note.action, "detail")
    let unknown = guidance(Diagnostic("future", "error", "mismatched types", "original hint", "", 0, 0))
    @Expect(!unknown.matched)
    @Expect(unknown.action, "original hint")
    @Expect(unknown.example.isEmpty())
    let empty = guidance(Diagnostic("", "error", " ", "\t", "", 0, 0))
    @Expect(!empty.matched)
    @Expect(!empty.action.isEmpty())
}
