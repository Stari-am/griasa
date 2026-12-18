import Foundation

// Sends a one-word prompt through the real Claude Code and Codex CLIs with
// exactly the flags Griasa uses (CLIFlags.swift) and fails if the input grew
// past the ceiling or a CLI rejected a lean flag. Run after updating a CLI:
// Support/cli-canary.sh [claude|codex]

struct Outcome { let ok: Bool; let line: String }

func run(_ binary: String, _ args: [String], stdin: String) -> (Int32, String, String) {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: binary)
    p.arguments = args
    p.currentDirectoryURL = FileManager.default.temporaryDirectory
    var env = ProcessInfo.processInfo.environment
    env.removeValue(forKey: "ANTHROPIC_API_KEY")
    p.environment = env
    let i = Pipe(), o = Pipe(), e = Pipe()
    p.standardInput = i; p.standardOutput = o; p.standardError = e
    do { try p.run() } catch { return (-1, "", "\(error)") }
    i.fileHandleForWriting.write(stdin.data(using: .utf8)!)
    try? i.fileHandleForWriting.close()
    let out = o.fileHandleForReading.readDataToEndOfFile()
    let err = e.fileHandleForReading.readDataToEndOfFile()
    p.waitUntilExit()
    return (p.terminationStatus, String(decoding: out, as: UTF8.self), String(decoding: err, as: UTF8.self))
}

func locate(_ name: String) -> String? {
    let home = NSHomeDirectory()
    return ["\(home)/.local/bin/\(name)", "/opt/homebrew/bin/\(name)", "/usr/local/bin/\(name)",
            "\(home)/bin/\(name)", "\(home)/.bun/bin/\(name)", "\(home)/.npm-global/bin/\(name)",
            "\(home)/.volta/bin/\(name)"].first { FileManager.default.isExecutableFile(atPath: $0) }
}

let prompt = "Reply with the single word: ok"

func claude(_ bin: String) -> Outcome {
    let args = CLIFlags.claudeBase(system: "Answer briefly.", format: "json") + CLIFlags.claudeLean
    let (code, out, err) = run(bin, args, stdin: prompt)
    if code != 0, CLIFlags.isFlagRejection(stderr: err) {
        return Outcome(ok: false, line: "rejected a lean flag: \(CLIFlags.rejectionLine(stderr: err))")
    }
    guard code == 0, let n = CLIFlags.claudeInputTokens(json: Data(out.utf8)) else {
        return Outcome(ok: false, line: "no usage in output (exit \(code)): \(CLIFlags.rejectionLine(stderr: err))")
    }
    return Outcome(ok: n <= CLIFlags.claudeInputCeiling,
                   line: "\(n) input tokens (ceiling \(CLIFlags.claudeInputCeiling))")
}

func codex(_ bin: String) -> Outcome {
    let args = CLIFlags.codexHead(model: "") + ["--json"] + CLIFlags.codexLean + ["-"]
    let (code, out, err) = run(bin, args, stdin: prompt)
    if code != 0, CLIFlags.isFlagRejection(stderr: err) {
        return Outcome(ok: false, line: "rejected a lean flag: \(CLIFlags.rejectionLine(stderr: err))")
    }
    guard code == 0, let n = CLIFlags.codexInputTokens(jsonl: out) else {
        return Outcome(ok: false, line: "no usage in output (exit \(code)): \(CLIFlags.rejectionLine(stderr: err))")
    }
    return Outcome(ok: n <= CLIFlags.codexInputCeiling,
                   line: "\(n) input tokens (ceiling \(CLIFlags.codexInputCeiling))")
}

let only = CommandLine.arguments.dropFirst().first
var failed = false
var ran = 0
for (name, check) in [("claude", claude), ("codex", codex)] where only == nil || only == name {
    guard let bin = locate(name) else { print("\(name): not installed, skipped"); continue }
    ran += 1
    let r = check(bin)
    print("\(name): \(r.ok ? "ok" : "FAIL") — \(r.line)")
    if !r.ok { failed = true }
}
if ran == 0 { print("No CLI found."); exit(2) }
exit(failed ? 1 : 0)
