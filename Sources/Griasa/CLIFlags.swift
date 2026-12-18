import Foundation

/// The command lines Griasa sends to the Claude Code and Codex CLIs. Kept
/// Foundation-only so the checks and Support/cli-canary.sh use exactly the
/// flags the app uses — a canary with its own copy would test the wrong thing.
enum CLIFlags {
    /// Claude Code. --system-prompt replaces the coding-assistant persona;
    /// --tools "" and --max-turns 1 make it a pure completion;
    /// --exclude-dynamic-system-prompt-sections drops the environment/repo
    /// context. `format` is "text" in the app; the canary asks for "json"
    /// to read the token usage.
    static func claudeBase(system: String, format: String = "text") -> [String] {
        ["-p", "--output-format", format, "--max-turns", "1",
         "--tools", "", "--exclude-dynamic-system-prompt-sections",
         "--system-prompt", system]
    }

    /// --tools "" only removes the built-in tools. The user's MCP servers,
    /// plugins, skills and hooks still load into every call (measured: ~300k
    /// tokens of setup for a one-word reply, vs ~850 without). So:
    /// --strict-mcp-config + an empty config = no MCP servers,
    /// --disable-slash-commands = no skills, --setting-sources "" = no user
    /// plugins or hooks (login is unaffected), and --no-session-persistence =
    /// no transcript file per call.
    static let claudeLean = ["--strict-mcp-config", "--mcp-config", "{\"mcpServers\":{}}",
                             "--disable-slash-commands", "--setting-sources", "",
                             "--no-session-persistence"]

    static func claudeModel(_ model: String) -> [String] {
        model.isEmpty ? [] : ["--model", model]
    }

    /// Codex. `exec` with stdin as the prompt.
    static func codexHead(model: String) -> [String] {
        var head = ["exec", "--skip-git-repo-check"]
        if !model.isEmpty { head += ["-m", model] }
        return head
    }

    /// Measured with codex 0.166: the user's plugins and MCP servers cost
    /// extra tokens and startup errors on every call. --ignore-user-config
    /// skips config.toml (login still works), --ephemeral skips saving a
    /// session, and the rest drops tools a text completion never uses
    /// (~20.5k -> ~11–13k input tokens for a one-word reply).
    static let codexLean = ["--ephemeral", "--ignore-user-config", "--ignore-rules",
                            "-s", "read-only", "-c", "web_search=\"disabled\"",
                            "--disable", "apps", "--disable", "browser_use",
                            "--disable", "computer_use"]

    /// True when a CLI refused one of the lean flags (an older or newer CLI
    /// that doesn't know it). The app then retries with the plain flags —
    /// which brings the user's whole setup back into the call, so it is
    /// logged, and the canary treats it as a failure.
    static func isFlagRejection(stderr: String) -> Bool {
        let err = stderr.lowercased()
        return err.contains("unexpected argument") || err.contains("unknown option")
            || err.contains("unknown argument") || err.contains("unrecognized")
    }

    /// The first stderr line that names the problem, for the log.
    static func rejectionLine(stderr: String) -> String {
        let lines = stderr.split(whereSeparator: \.isNewline).map(String.init)
        let hit = lines.first { isFlagRejection(stderr: $0) } ?? lines.first ?? ""
        return String(hit.prefix(200))
    }

    /// Ceilings for the canary: total input tokens (fresh + cached) of a
    /// one-word reply with the lean flags. Measured 2026-12-17: Claude Code
    /// ~850, Codex ~11.3k. Plain flags on a loaded setup: ~300k / ~20.5k.
    static let claudeInputCeiling = 5_000
    static let codexInputCeiling = 16_000

    /// Total input tokens from `claude -p --output-format json` output.
    static func claudeInputTokens(json: Data) -> Int? {
        guard let obj = try? JSONSerialization.jsonObject(with: json) as? [String: Any],
              let usage = obj["usage"] as? [String: Any] else { return nil }
        let keys = ["input_tokens", "cache_read_input_tokens", "cache_creation_input_tokens"]
        let values = keys.compactMap { (usage[$0] as? NSNumber)?.intValue }
        return values.isEmpty ? nil : values.reduce(0, +)
    }

    /// Input tokens from `codex exec --json` (JSONL; the turn.completed
    /// event carries usage, and its input_tokens already include cached).
    static func codexInputTokens(jsonl: String) -> Int? {
        for line in jsonl.split(whereSeparator: \.isNewline).reversed() {
            guard let data = line.data(using: .utf8),
                  let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  obj["type"] as? String == "turn.completed",
                  let usage = obj["usage"] as? [String: Any],
                  let input = (usage["input_tokens"] as? NSNumber)?.intValue else { continue }
            return input
        }
        return nil
    }
}
