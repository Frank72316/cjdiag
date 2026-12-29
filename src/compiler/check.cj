package cjdiag.compiler

import cjdiag.*
import std.collection.*
import std.env.*
import std.fs.*
import std.io.*
import std.process.*
import std.random.*

private func boundedUtf8(input: InputStream, limit: Int64): String {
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

private func limitedText(path: Path, limit: Int64): String {
    try (file = File(path, OpenMode.Read)) {
        if (file.length > limit) { throw Exception("Size limit") }
        return boundedUtf8(file, limit)
    }
    throw Exception("Read failed")
}

private class LocalCompiler {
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

    func together(parts: Array<String>): TogetherReport {
        let units = Array<SourceUnit>(parts.size, { i => SourceUnit("part${i + 1}.cj", parts[i]) })
        let args = ArrayList<String>()
        for (arg in ["--diagnostic-format=json", "--error-count-limit", "16"]) { args.add(arg) }
        for (item in units) {
            File.writeTo(directory.join(item.name), item.source.toArray())
            args.add(item.name)
        }
        args.add("-o")
        args.add("combined.exe")
        let (code, out, err) = capture(args.toArray(), "combined")
        if ((!out.trimAscii().isEmpty() && !err.trimAscii().isEmpty()) ||
            (code == 0 && !exists(directory.join("combined.exe")))) { throw Exception("Inconsistent capture") }
        for (item in units) {
            if (limitedText(directory.join(item.name), 65536) != item.source) { throw Exception("Source changed") }
        }
        diagnoseTogether(units, err + out, code)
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

/** Only the proposed text is kept, never a path to an executable. */
public class CompilerReport {
    CompilerReport(public let original: Analysis, public let verified: ?Analysis, public let proposedSource: ?String,
        public let applied: Int64, public let planState: String) {}
}

private func requireSource(source: String): Unit {
    if (source.size > 65536 || source.trimAscii().isEmpty() || source.contains("\u{0000}")) {
        throw IllegalArgumentException("Expected nonblank UTF-8 source of at most 64 KiB without NUL")
    }
}

private func withCompiler<T>(run: (LocalCompiler) -> T): T {
    let parent = canonicalize(getTempDirectory())
    let name = "cjdiag-check-" + Random().nextUInt64().toString()
    let directory = parent.join(name)
    if (exists(directory)) { throw Exception("Workspace already exists") }
    Directory.create(directory)
    try {
        if (canonicalize(directory) != directory) { throw Exception("Unexpected workspace") }
        let compiler = LocalCompiler(directory)
        if (!compiler.checkVersion()) { throw Exception("Unsupported SDK") }
        return run(compiler)
    } finally {
        if (directory.parent == parent && directory.fileName == name && canonicalize(directory) == directory) {
            remove(directory, recursive: true)
        }
    }
}

/** Compile 2 to 8 trusted files as ONE executable package. Files are not run or overwritten. */
public func checkTogether(sources: Array<String>): TogetherReport {
    if (sources.size < 2 || sources.size > 8) { throw IllegalArgumentException("Expected 2 to 8 source files") }
    let parts = sources.clone()
    for (source in parts) { requireSource(source) }
    withCompiler({ compiler: LocalCompiler => compiler.together(parts) })
}

/** Compile a trusted UTF-8 single file. Recompilation is opt-in, once. */
public func checkSource(source: String, verify!: Bool = false, firstOnly!: Bool = false): CompilerReport {
    if (firstOnly && !verify) { throw IllegalArgumentException("firstOnly requires verify: true") }
    requireSource(source)
    withCompiler({ compiler: LocalCompiler =>
        let first = compiler.analyze(source, "original")
        if (verify && !firstOnly) {
            let plan = planRepairs(first, source)
            if (let Some(copy) <- plan.applyTo(source)) {
                return CompilerReport(first, compiler.analyze(copy, "proposal"), copy, plan.edits.size, plan.state)
            }
            return CompilerReport(first, None, None, 0, plan.state)
        }
        if (verify && first.result.status == "compile_failed" && first.result.parseState == "complete") {
            if (let Some(item) <- first.primary) {
                if (let Some(change) <- item.suggestion) {
                    if (let Some(copy) <- change.applyTo(source)) {
                        return CompilerReport(first, compiler.analyze(copy, "proposal"), copy, 1, "first")
                    }
                }
            }
        }
        CompilerReport(first, None, None, 0, if (verify) { "none" } else { "not_requested" })
    })
}

/**
 * Try at most three rounds of local edits on private copies, eight edits
 * total. Each round uses a fresh cjc analysis of the preceding copy. The
 * returned verified copy is opt-in and never saved or executed.
 */
public func reviewSource(source: String, maxRounds!: Int64 = 3): RepairReview {
    if (maxRounds < 1 || maxRounds > 3) { throw IllegalArgumentException("Expected 1 to 3 review rounds") }
    requireSource(source)
    withCompiler({ compiler: LocalCompiler =>
        traceRepairs(source, maxRounds, { text: String, index: Int64 =>
            compiler.analyze(text, "review" + index.toString())
        })
    })
}
