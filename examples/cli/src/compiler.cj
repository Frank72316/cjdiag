package cjdiag_tool

import cjdiag.*
import std.collection.*
import std.env.*
import std.fs.*
import std.io.*
import std.process.*
import std.random.*

func boundedUtf8(input: InputStream, limit: Int64): String {
    let buffer = Array<UInt8>(limit + 1, repeat: 0)
    var at: Int64 = 0
    while (at < buffer.size) {
        let count = input.read(buffer[at..buffer.size])
        if (count == 0) { break }
        at += count
    }
    if (at > limit) { throw Exception("Size limit") }
    return String.fromUtf8(buffer[0..at])
}

func limitedText(path: Path, limit: Int64): String {
    try (file = File(path, OpenMode.Read)) {
        if (file.length > limit) { throw Exception("Size limit") }
        return boundedUtf8(file, limit)
    }
    throw Exception("Read failed")
}

private class Compiler {
    private let environment = HashMap<String, String>()
    private let executable: String
    private let directory: Path

    init(work: Path) {
        directory = work
        let sdk = getVariable("CANGJIE_HOME") ?? throw Exception("SDK is not configured")
        if (sdk.isEmpty()) { throw Exception("Missing SDK path") }
        let bin = canonicalize(sdk).join("bin")
        executable = if (exists(bin.join("cjc.exe"))) {
            bin.join("cjc.exe").toString()
        } else { bin.join("cjc").toString() }
        for (key in ["CANGJIE_HOME", "CANGJIE_PATH", "PATH", "LD_LIBRARY_PATH", "DYLD_LIBRARY_PATH",
            "SystemRoot", "WINDIR", "PATHEXT", "TEMP", "TMP", "TMPDIR", "LANG", "LC_ALL"]) {
            if (let Some(value) <- getVariable(key)) { environment[key] = value }
        }
    }

    private func capture(args: Array<String>, name: String): (Int64, String, String) {
        let outPath = directory.join(name + ".out")
        let errPath = directory.join(name + ".err")
        var code: Int64 = -1
        try (out = File.create(outPath), err = File.create(errPath)) {
            let child = launch(executable, args, workingDirectory: directory, environment: environment,
                stdIn: ProcessRedirect.Discard, stdOut: ProcessRedirect.FromFile(out), stdErr: ProcessRedirect.FromFile(err))
            try { code = child.wait(timeout: 45 * Duration.second) }
            catch (_: TimeoutException) {
                child.terminate(force: true)
                child.wait(timeout: 5 * Duration.second)
                throw Exception("Compiler timed out")
            }
        }
        (code, limitedText(outPath, 1048576), limitedText(errPath, 1048576))
    }

    func checkVersion(): Bool {
        let (code, out, err) = capture(["--version"], "version")
        code == 0 && (out + err).trimAscii().startsWith("Cangjie Compiler: 1.0.5 (")
    }

    func analyze(source: String, name: String): Analysis {
        // All file names and flags are fixed. Nothing is launched except the
        // configured SDK's compiler. A successful build must leave an artifact.
        let path = directory.join("input.cj")
        let output = name + ".exe"
        File.writeTo(path, source.toArray())
        let (code, out, err) = capture(["--diagnostic-format=json", "--error-count-limit", "8",
            "input.cj", "-o", output], name)
        if (limitedText(path, 65536) != source || (!out.trimAscii().isEmpty() && !err.trimAscii().isEmpty()) ||
            (code == 0 && !exists(directory.join(output)))) { throw Exception("Inconsistent capture") }
        diagnose(source, "input.cj", err + out, code)
    }
}

// Recompilation is opt-in. Preserve the original status and never chain edits.
class Check {
    Check(let original: Analysis, let verified: ?Analysis, let applied: Int64, let planState: String) {}
}

func checkSource(source: String, verify: Bool, batch: Bool): Check {
    let parent = canonicalize(getTempDirectory())
    let name = "cjdiag-check-" + Random().nextUInt64().toString()
    let directory = parent.join(name)
    Directory.create(directory)
    try {
        if (canonicalize(directory) != directory) { throw Exception("Unexpected workspace") }
        let compiler = Compiler(directory)
        if (!compiler.checkVersion()) { throw Exception("Unsupported SDK") }
        let first = compiler.analyze(source, "original")
        if (batch) {
            let plan = planRepairs(first, source)
            if (let Some(copy) <- plan.applyTo(source)) {
                return Check(first, compiler.analyze(copy, "proposal"), plan.edits.size, plan.state)
            }
            return Check(first, None, 0, plan.state)
        }
        if (verify && first.result.status == "compile_failed" && first.result.parseState == "complete") {
            if (let Some(item) <- first.primary) {
                if (let Some(change) <- item.suggestion) {
                    if (let Some(copy) <- change.applyTo(source)) {
                        return Check(first, compiler.analyze(copy, "proposal"), 1, "first")
                    }
                }
            }
        }
        Check(first, None, 0, if (verify) { "none" } else { "not_requested" })
    } finally {
        if (directory.parent == parent && directory.fileName == name && canonicalize(directory) == directory) {
            remove(directory, recursive: true)
        }
    }
}
