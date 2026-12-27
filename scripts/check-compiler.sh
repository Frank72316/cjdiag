#!/usr/bin/env bash
# Linux CI: source the SDK's envsetup.sh first. Only inspect is executed.
set -euo pipefail
cd "$(dirname "$0")/.."
(cd examples/inspect && cjpm build)

python3 - <<'PY'
import json
from pathlib import Path
import subprocess
import tempfile

INSPECT = Path("examples/inspect/target/release/bin/main").absolute()
FIXTURES = Path("scripts/fixtures").resolve()


def require(condition, message):
    if not condition:
        raise SystemExit(message)


def inspect(source, raw, code, status):
    result = subprocess.run([INSPECT, raw, str(code), source, source.name],
                            capture_output=True, encoding="utf-8", timeout=30)
    lines = result.stdout.splitlines()
    expected = 2 if status == "tool_error" else 0
    require(result.returncode == expected and lines,
            f"{source.name} / inspect exit {result.returncode}: {result.stderr} {result.stdout}")
    report = json.loads(lines[0])
    require(report["status"] == status and report["exitCode"] == code,
            f"{source.name} / expected {status} with exit {code}: {report}")
    return report, lines[1:]


def check_case(work, name, code, kind=None, marker=None):
    source = FIXTURES / (name + ".cj")
    # Capture the exact stderr bytes, including zero bytes for a clean build.
    # cjc's return code is evidence separate from any diagnostic text.
    build = subprocess.run(["cjc", "--diagnostic-format", "json", source.name,
                            "-o", work / name], cwd=FIXTURES, capture_output=True, timeout=60)
    raw = work / (name + ".stderr.json")
    raw.write_bytes(build.stderr)
    require(build.returncode == code, f"{name}: cjc exit {build.returncode}: {build.stderr!r}")
    status = "compile_passed" if code == 0 else "compile_failed"
    report, output = inspect(source, raw, build.returncode, status)
    expected_state = "complete" if build.stderr.strip() else "empty"
    require(report["parseState"] == expected_state, f"{name}: incomplete output {report}")
    rows = report["diagnostics"]
    if not kind:
        require(rows == [], f"{name}: unexpected diagnostics {rows}")
    else:
        # Check against both our hand-written case and cjc's raw JSON.
        original = json.loads(build.stderr)["Diags"]
        require(len(original) == len(rows) == 1, f"{name}: expected one diagnostic: {rows}")
        first = original[0]
        location = first["Location"]
        row = rows[0]
        severity = "warning" if code == 0 else "error"
        require(row["code"] == first["DiagKind"] == kind and
                row["severity"] == first["Severity"] == severity and
                row["message"] == first["Message"] and
                row["hint"] == first["MainHint"]["Content"] and
                row["file"] == location["File"] and Path(row["file"]).name == source.name,
                f"{name}: fields differ from cjc: {row} / {first}")
        # Compute both offsets independently from the source. In error.cj
        # Chinese characters and a supplementary scalar precede the bad value.
        text = source.read_text(encoding="utf-8")
        prefix = text[:text.index(marker)]
        line = prefix.count("\n") + 1
        lead = prefix.rsplit("\n", 1)[-1]
        column = len(lead.encode("utf-8")) + 1
        utf16 = len(lead.encode("utf-16-le")) // 2
        require(row["line"] == location["Line"] == line and
                row["column"] == location["Column"] == column,
                f"{name}: expected {line}:{column}, got {row}")
        label = f"{row['file']}:{line}:{column}  UTF-16 [{line - 1}, {utf16}]"
        require(label in output and text.splitlines()[line - 1] in output,
                f"{name}: missing location {label} or source line in {output}")
    print(f"{source.name}: cjc exit {code}, {status}, {kind or 'clean'}")
    return source, raw


with tempfile.TemporaryDirectory(prefix="cjdiag-compiler-") as folder:
    work = Path(folder)
    clean = check_case(work, "pass", 0)
    check_case(work, "warn", 0, "chir_dce_unused_variable", "unusedLabel")
    error = check_case(work, "error", 1, "sema_mismatched_types", '"north"')
    check_case(work, "argument", 1, "sema_wrong_number_of_arguments", "(2)")

    # Deliberately inconsistent metadata. Reuse real stderr without changing it.
    inspect(*clean, 1, "tool_error")
    inspect(*error, 0, "tool_error")
    inspect(*error, 2, "tool_error")
    print("Exit-code conflict checks: 3 passed")
PY
