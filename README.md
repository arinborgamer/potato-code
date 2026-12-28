# Potato Code

**A native terminal coding agent written in Blood.** Start in a repository, ask for a change, review the diff, and resume the conversation tomorrow. Potato Code streams responses from Anthropic, OpenAI-compatible APIs and Ollama. It needs no Node.js runtime of its own.

[Windows x86-64 executable](potato-code.exe) · [Quickstart](#quickstart) · [Commands](#commands) · [Build from source](#build-from-source)

## Potato Code vs. Node.js coding agents

We measured one installed Node.js agent, [Qwen Code 0.24.4](https://github.com/QwenLM/qwen-code/releases/tag/v0.24.4), alongside Potato Code on the same Windows machine. These numbers describe the two tested distributions and the `--version` path. They do not measure model speed or coding quality.

| Windows x86-64 | Potato Code 0.2.0 | Qwen Code 0.24.4 |
| --- | ---: | ---: |
| Runtime | Native Blood | Bundled Node.js v22.23.2 |
| On disk | **5.04 MiB** | 213.60 MiB |
| First launch in sample | 54.02 ms | 264.31 ms |
| Fresh process, median | **61.79 ms** | 239.57 ms |
| Fresh process, p95 | 93.29 ms | 385.54 ms |
| Highest peak working set | **4.95 MiB** | 33.29 MiB |

Disk size counts the Potato Code executable and the full Qwen Code bundle including its runtime. The measurements exclude external tools and user data. See the [measurement method](#measurements) and [raw results](bench-results.json).

## What’s in v0.2.0

- **Repository context** picks up `POTATO.md`, `AGENTS.md` and `CLAUDE.md`, then adds the current branch, short status and an ignore-aware directory listing.
- **Native memory** saves approved preferences in a per-repository `MEMORY.md`.
- **Auto-compact** summarizes older turns at 85% of the context budget. Use `/compact` to steer the summary.
- **SQLite sessions** keep tool results and recent edits across restarts. Use `--resume` to continue.
- **Agent skills** expose `SKILL.md` descriptions at startup and load the full instructions on demand.
- **Stdio MCP** adds tools from local servers with separate approval for discovery and execution.

## Quickstart

Use a trusted working directory. Install `curl` for model requests, Git for branch and status information, and Bash for the shell tool. On Windows, [Git for Windows](https://gitforwindows.org/) supplies `git.exe` and `bash.exe`. Put the preferred Bash on `PATH`. If Windows reports a missing `VCRUNTIME140.dll`, install the [Microsoft x64 C++ runtime](https://aka.ms/vs/17/release/vc_redist.x64.exe).

On Windows, copy [potato-code.exe](potato-code.exe) to a directory on `PATH`, or run it directly from this checkout. For a local session, start Ollama and make sure a model with tool support is available. The example uses `llama3.2`.

```powershell
.\potato-code.exe --version
.\potato-code.exe --provider ollama --model llama3.2
```

On Linux x86-64 and macOS arm64, [build the executable](#build-from-source) or extract the matching archive from a tagged release when available. Run `./potato-code --help` to check the installation. Once `potato-code` is on your path, the commands below work from any project.

```sh
# With ANTHROPIC_API_KEY already set
potato-code --provider anthropic --model claude-sonnet-4-6

# With OPENAI_API_KEY already set
potato-code --provider openai --model gpt-4.1-mini

# With a compatible local server and OPENAI_API_KEY unset
potato-code --provider openai --base-url http://127.0.0.1:8000/v1 --model local-model --context-window 32768
```

Try a short task. The approval prompt shows the proposed change first.

```text
> Find the default port and change it to 8080. Run the relevant tests.
  > EditFile  config.txt
  - port=3000
  + port=8080
  Allow EditFile? [y/n/always] (always = this tool for this session) y
```

| Provider | Default model | API endpoint | Credential |
| --- | --- | --- | --- |
| `anthropic` (default) | `claude-sonnet-4-6` | `https://api.anthropic.com/v1/messages` | `ANTHROPIC_API_KEY` |
| `openai` | `gpt-4.1-mini` | `https://api.openai.com/v1/chat/completions` | `OPENAI_API_KEY`, optional on loopback |
| `ollama` | `llama3.2` | `http://127.0.0.1:11434/v1/chat/completions` | Neither cloud key is sent |

`--base-url` takes a host root, a versioned API prefix or a complete endpoint. Only loopback hosts may use plain HTTP. **A custom endpoint receives the selected provider’s key if set, even on loopback.** Choose a trusted endpoint. Use `--no-color` for plain text or `--color` to force ANSI styling.

## Commands

Enter one prompt or command per line.

| Command | Effect |
| --- | --- |
| `/help` | List the commands and permission rules. |
| `/memory` · `/memory clear` | View or erase saved repository preferences. |
| `/context` | Show estimated tokens and percentage of the configured window. |
| `/autocompact 12000` · `/autocompact off` | Set the automatic threshold in tokens or disable automatic summaries. |
| `/compact` · `/compact keep the failing tests` | Summarize the conversation, optionally focusing on a specific topic. |
| `/sessions` | List the latest 30 saved IDs for this repository, provider and endpoint. |
| `/model <name>` | Change the active model for subsequent requests. |
| `/skills` · `/qa check src` | List available skills or invoke one with an optional request. |
| `/mcp` | List approved MCP tools. |
| `/clear` | Start a fresh conversation and revoke standing approvals. Previously saved sessions remain available. |
| `/quit` · `/exit` | Leave the REPL. |

### Repository context and native memory

Potato Code reads `~/.potato-code/POTATO.md`, then `POTATO.md`, `AGENTS.md`, `CLAUDE.md` and `POTATO.local.md` at the repository root. When started in a subdirectory it also reads the instruction files there. Each instruction file contributes up to 16 KiB. A short Git summary and a top-level tree respecting `.gitignore` complete the startup snapshot.

`SaveMemory(entry)` proposes a preference or correction for approval. Up to 200 of the most recent whole lines, capped at 25 KiB, live in `~/.potato-code/memory/<repo-hash>/MEMORY.md`. The hash is derived from the resolved worktree path. Each new session includes that repository’s memory, including when you switch providers. Moving a checkout changes its identity.

### Sessions and auto-compaction

`bsqlite` checkpoints completed tool rounds and replies in `~/.potato-code/sessions.db`. Use the same repository, provider and endpoint when resuming. The saved model is restored unless you supply `--model`.

```sh
potato-code --provider ollama --resume
potato-code --provider ollama --session "$SESSION_ID"  # copy the ID from /sessions
```

The estimate uses approximately four UTF-8 bytes per token, counting the system prompt, tool schemas and serialized history. Auto-compaction starts at **85%** of the local budget. The defaults for the shipped model names are 1,000,000 for [Claude Sonnet 4.6](https://platform.claude.com/docs/en/models/sonnet-4-6/overview), 1,047,576 for [GPT-4.1 mini](https://developers.openai.com/api/docs/models/gpt-4.1-mini) and a conservative 4,096 for [Ollama](https://docs.ollama.com/context-length). Use `--context-window <tokens>` with a value from 1,024 to 2,000,000 to match the deployment. These are estimates, and the server’s limit can differ.

The active model summarizes older messages in a separate request with tools disabled. Automatic summaries preserve the current task and keep calls paired with their results. Potato Code reloads instructions, memory, skill descriptions and up to five recently edited paths from disk. Results larger than half the window are clipped with a notice. If two summaries in a row save no space, automatic retries pause and large tool outputs shrink. A group of smaller results can also be trimmed to fit.

### Skills

Place `SKILL.md` one folder below any of these paths. Duplicate names use the first match, with the launch directory before the repository root and personal skills last.

- `.potato/skills/`
- `.agents/skills/`
- `.claude/skills/`
- `~/.potato-code/skills/`

For example, create `.potato/skills/qa/SKILL.md`.

```markdown
---
name: qa
description: Check the affected tests and report failures.
---
Find the smallest test suite that covers the requested change.
Explain failures with file paths and a reproducible command.
```

Use a short name starting with a letter or digit, followed by letters, digits, periods, underscores or hyphens. Only the YAML name and description enter the startup prompt. `/qa check the parser` sends the full body and your request. The model can also request the body via `LoadSkill(name)`.

### Stdio MCP

Create `potato.mcp.json` in the working directory or repository root. Substitute an installed stdio server executable and its arguments.

```json
{
  "mcpServers": {
    "docs": {
      "command": "my-docs-server",
      "args": ["--stdio"]
    }
  }
}
```

Approve the displayed process launch to discover tools. Calling a discovered tool needs separate approval. `always` applies only to that server and tool until `/clear` or exit. The client uses newline-delimited [JSON-RPC over stdio](https://modelcontextprotocol.io/specification/2025-11-25/basic/transports), negotiates [initialize](https://modelcontextprotocol.io/specification/2025-11-25/basic/lifecycle), sends `notifications/initialized`, and supports paginated `tools/list` and `tools/call`.

Each discovery or invocation opens a fresh process with a 60-second overall timeout. Server-side state held only in process memory does not persist across calls. HTTP transport and inline `env` blocks are unsupported. Set the server’s environment in the launching shell. For script-based servers, set `command` to the interpreter and put the script path in `args`.

## Tools and privacy

| Tool | Behavior |
| --- | --- |
| `ReadFile(path, start_line, end_line)` | Read numbered UTF-8 lines with inclusive one-based bounds. Omit the end or use zero for EOF. |
| `Glob(pattern, path)` | Find files with patterns such as `**/*.blood`, applying parent and nested `.gitignore` rules. |
| `Grep(pattern, path)` | Search lines using a regular expression. |
| `EditFile(path, old_str, new_str)` | Preview a red/green diff. Replace one unique match after approval. An empty `old_str` creates a new file. |
| `Bash(command)` | Run after approval, returning combined output and the exit status. |
| `SaveMemory(entry)` | Preview and approve a correction or preference to save for future sessions. |
| `LoadSkill(name)` | Load the body of a discovered skill. |
| MCP tools | Call a tool advertised by an approved server after reviewing its arguments. |

Read operations and skill loading can share workspace text with the active provider without another prompt. File tools reject absolute paths, parent traversal, links and common secret paths such as `.env` and `.ssh`. They cannot detect every secret or prevent every concurrent path change. Ignore rules apply to the directory listing and Glob. ReadFile and Grep can still access ignored files. Bash and MCP run with your account’s permissions, can reach outside the workspace and inherit most environment variables. The client removes the two provider key variables from Bash and MCP environments.

**Session history and memory are local plaintext.** Messages can include code, tool output and secrets supplied in a prompt. Avoid sensitive inputs. Clearing memory does not erase previous conversations. The client does not store its configured API key or standing approvals in the session database.

The agent stops after 16 tool rounds per prompt, with at most 32 calls per round. Text files are limited to 2 MiB. Grep scans up to 4,096 entries or about 32 MB of text. Glob visits at most 24,000 entries and returns up to 1,024 paths. Normal file, search, shell and MCP results are limited to roughly 32 KiB. Bash stops after 60 seconds or 1 MiB of generated output.

## Build from source

Use [Blood 0.0.25](https://github.com/anomalyco/blood/releases/tag/v0.0.25), Git, Clang 16+ and a compatible linker. Windows also needs the x64 MSVC libraries and Windows SDK. See the [Windows toolchain guide](https://github.com/anomalyco/blood/blob/v0.0.25/docs/windows-bootstrap.md).

```powershell
# Windows, from the source directory
git clone --depth 1 --branch v0.0.25 https://github.com/anomalyco/blood ../blood-ref
pwsh -File ../blood-ref/tools/install/install.ps1 -Version 0.0.25
$env:Path = "$env:LOCALAPPDATA\Programs\Blood\bin;$env:Path"
blood --version
```

```sh
# Linux or macOS
curl -fsSL https://raw.githubusercontent.com/anomalyco/blood/v0.0.25/tools/install/install.sh -o install.sh
sh install.sh --version 0.0.25
export PATH="$HOME/.blood/bin:$PATH"
blood --version
```

If the reference checkout already exists, skip the clone. Fetch the [locked packages](package.lock), then build and verify. Use `potato-code.exe` for the Windows output path and `potato-code` on Unix.

```sh
blood pkg fetch
blood --frozen check
blood --frozen lint
blood --frozen test --dev
blood --frozen test --release
blood --frozen build --release --opt z --lto full -o potato-code
```

Run `pwsh -NoProfile -File ./tests/smoke.ps1 -Binary ./potato-code.exe` on Windows or substitute `./potato-code` on Unix. The [test suite](tests) uses `std.sys.MemFs`, captured I/O and injected layers. CLI tests run against loopback SSE fixtures, a disposable Git worktree and a local MCP subprocess. They need no provider account. The Windows verification run passed 59 tests in each build mode and 21 CLI checks on the optimized executable, including a repeat after ZIP extraction. The suite uses local provider fixtures. It does not measure live inference.

The [release workflow](.github/workflows/release.yml) builds on native Linux x86-64, macOS arm64 and Windows x86-64 runners when a `v*` tag is pushed. It checks that the binary version matches the tag and publishes archives and SHA-256 checksums only after every target succeeds.

## Measurements

Windows 11 26H2 x64 (build 26300.10248), Intel Core i5-9300H, Blood 0.0.25, Clang and LLD 20.1.8. The checked-in `potato-code.exe` is **5,282,816 bytes** with `--opt z --lto full`. The standard release build from the same source was 7,584,768 bytes (7.23 MiB). Size optimization and full link-time optimization reduced that by 30.35%. The [v0.1.0 baseline](.ecc/benchmarks/potato-code-0.1.0.json) records 1.95 MiB, 38.93 ms median launch and 4.71 MiB peak working set on this machine.

[bench.ps1](bench.ps1) starts 51 fresh processes per client, alternating order and leaving Windows filesystem caches intact. Timing spans process creation to exit. Peak RAM is the highest Windows `PeakWorkingSetSize` of the measured process. We invoked the Qwen bundle’s Node executable and its CLI entry directly, excluding the command wrapper. These measurements exclude interactive sessions, subprocesses and inference. [Full samples and hashes](bench-results.json).

```powershell
.\bench.ps1 -Runs 51
.\bench.ps1 -Runs 51 -Save -QwenRoot "$env:LOCALAPPDATA\qwen-code\qwen-code"
```

The comparison flag is optional and requires a Qwen Code distribution containing `node/node.exe` and `lib/cli-entry.js`. `-Save` updates the raw report.

[Clean-room behavior notes](docs/behavior.md)
