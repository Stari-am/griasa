import Foundation

// Checks for the flags Griasa passes to the Claude Code and Codex CLIs. A
// missing lean flag costs nothing visible — the summary still comes back — so
// the only place it can fail loudly is here.

/// Returns the number of failed checks, so the entry point decides the exit code.
func runCLIFlagsChecks() -> Int {
var failures = 0

func check(_ passed: Bool, rule: String, meaning: String, saw: String) {
    if passed { return }
    failures += 1
    print("""

    ✗ \(rule)
      why it matters: \(meaning)
      what happened:  \(saw)
    """)
}

func pair(_ args: [String], _ flag: String) -> String? {
    guard let i = args.firstIndex(of: flag), i + 1 < args.count else { return nil }
    return args[i + 1]
}

let claude = CLIFlags.claudeBase(system: "S") + CLIFlags.claudeLean
check(pair(claude, "--mcp-config") == "{\"mcpServers\":{}}" && claude.contains("--strict-mcp-config"),
      rule: "Claude Code calls load no MCP servers",
      meaning: "the user's connectors were ~300k tokens of every one-word call",
      saw: "\(claude)")
check(pair(claude, "--setting-sources") == "",
      rule: "Claude Code calls load no user settings, plugins or hooks",
      meaning: "a user's Stop hook can replace the answer, and plugins add tokens",
      saw: "--setting-sources \(pair(claude, "--setting-sources") ?? "missing")")
check(claude.contains("--disable-slash-commands") && claude.contains("--no-session-persistence"),
      rule: "Claude Code calls load no skills and save no session",
      meaning: "skills add tokens; sessions leave a transcript file per call",
      saw: "\(claude)")
check(pair(claude, "--tools") == "" && pair(claude, "--max-turns") == "1",
      rule: "Claude Code calls are a single turn with no tools",
      meaning: "a summary must never run tools or loop",
      saw: "\(claude)")
check(pair(CLIFlags.claudeBase(system: "S"), "--output-format") == "text"
      && pair(CLIFlags.claudeBase(system: "S", format: "json"), "--output-format") == "json",
      rule: "the app reads text; the canary can ask for json",
      meaning: "the app parses stdout as the answer itself",
      saw: "\(CLIFlags.claudeBase(system: "S"))")

let codex = CLIFlags.codexLean
for flag in ["--ephemeral", "--ignore-user-config", "--ignore-rules"] {
    check(codex.contains(flag), rule: "Codex calls pass \(flag)",
          meaning: "without it the user's config, plugins or session files come along",
          saw: "\(codex)")
}
check(pair(codex, "-s") == "read-only",
      rule: "Codex calls run read-only",
      meaning: "a summary must never write to disk",
      saw: "\(codex)")

check(CLIFlags.isFlagRejection(stderr: "error: unexpected argument '--strict-mcp-config' found")
      && CLIFlags.isFlagRejection(stderr: "error: unknown option '--setting-sources'")
      && !CLIFlags.isFlagRejection(stderr: "Not logged in. Please run /login"),
      rule: "only a flag rejection triggers the plain-flags retry",
      meaning: "a login error retried with plain flags would load the full setup for nothing",
      saw: "rejection detection")
check(CLIFlags.rejectionLine(stderr: "warning: x\nerror: unknown option '--foo'\nhelp") == "error: unknown option '--foo'",
      rule: "the log names the rejected flag",
      meaning: "the log line is how a silent fallback gets noticed",
      saw: CLIFlags.rejectionLine(stderr: "warning: x\nerror: unknown option '--foo'\nhelp"))

let claudeJSON = #"{"result":"ok","usage":{"input_tokens":2,"cache_creation_input_tokens":828,"cache_read_input_tokens":10,"output_tokens":4}}"#
check(CLIFlags.claudeInputTokens(json: Data(claudeJSON.utf8)) == 840,
      rule: "Claude input counts fresh, cache-write and cache-read tokens",
      meaning: "a cached 300k prefix is still 300k of setup",
      saw: "\(String(describing: CLIFlags.claudeInputTokens(json: Data(claudeJSON.utf8))))")
let codexJSONL = """
{"type":"turn.started"}
{"type":"item.completed","item":{"id":"item_0","type":"agent_message","text":"ok"}}
{"type":"turn.completed","usage":{"input_tokens":11286,"cached_input_tokens":9216,"output_tokens":5}}
"""
check(CLIFlags.codexInputTokens(jsonl: codexJSONL) == 11286,
      rule: "Codex input is read from turn.completed",
      meaning: "that is the only event with usage",
      saw: "\(String(describing: CLIFlags.codexInputTokens(jsonl: codexJSONL)))")
check(CLIFlags.claudeInputTokens(json: Data("not json".utf8)) == nil
      && CLIFlags.codexInputTokens(jsonl: "{\"type\":\"turn.started\"}") == nil,
      rule: "missing usage is nil, not zero",
      meaning: "zero would pass the canary when nothing was measured",
      saw: "parse of output without usage")

return failures
}
