![Potato Code — a sprouting pixel potato wearing sunglasses and coding on a laptop](docs/banner.png)

# Potato Code

**A native terminal coding agent written in [Blood](https://github.com/anomalyco/blood) for Windows and Linux.**

Choose **Ollama, Anthropic, OpenAI, NVIDIA NIM, Groq, OpenRouter or a custom API**. Review proposed edits, approve commands and resume your conversation later.

The Windows x64 client is **1.90 MiB**, excluding model weights and external tools. The [application source](src) is entirely Blood. GitHub’s language chart currently omits `.blood` files. PowerShell runs benchmarks and integration tests, Python handles an optional legacy session import, and the batch file launches the Windows client.

[Download v1.0.0](https://github.com/arinborgamer/potato-code/releases/tag/v1.0.0) · [Quickstart](#quickstart) · [Commands](#commands) · [Providers](#providers) · [Build from source](#build-from-source) · [MIT license](LICENSE)

![Potato Code shows a port change from 3000 to 8080 and waits for approval](docs/approval.png)

*Terminal capture with a scripted local provider, restyled for readability. The project path is shortened. The file stays unchanged until approval.* [Watch the recorded demo](https://github.com/arinborgamer/potato-code/releases/download/v1.0.0/potato-code-demo.mp4)

## What’s in v1.0.0

- **Local Ollama memory** is released on normal exit and when you close Windows Terminal with **X**. Enter `/stop` between prompts to unload the selected model and keep your chat open. The next message reloads it.
- **Session controls** let you inspect the project, resume a conversation, refresh instructions and revoke approvals without restarting.
- **Windows launcher** opens Ollama in a new Windows Terminal window, even when the executable and project paths contain spaces.
- **Provider selection** includes Ollama, Anthropic, OpenAI, NVIDIA NIM, Groq, OpenRouter and custom endpoints. Use `--no-stream` for JSON-only servers and `--no-tools` for chat-only models.
- **Interactive shell** shows the active model and provider, repository path, Git branch and loaded instructions, memory lines and skills. A live status line tracks the context budget.
- **Tool cards** show arguments, red and green unified diff hunks, and a ✓ or ✗ outcome. A small activity indicator clears when the first text arrives.
- **Repository context** picks up `POTATO.md`, `AGENTS.md` and `CLAUDE.md`, then adds the current branch, short status and an ignore-aware directory listing.
- **Native memory** saves approved preferences in a per-repository `MEMORY.md`.
- **Auto-compact** summarizes older turns at 85% of the context budget. Use `/compact` to steer the summary.
- **JSONL sessions** save conversations, tool results and recent edit paths in plain text. Use `--resume` to continue. [Import sessions from v0.2.0](#upgrading-from-v020) once if needed.
- **Agent skills** expose `SKILL.md` descriptions at startup and load the full instructions on demand.
- **Stdio MCP** adds tools from local servers with separate approval for discovery and execution.

## Quickstart

**Choose a model first.** For a small local setup, start with `granite4:3b`, tested on Windows. For hosted inference, skip the Ollama setup and choose a [provider](#providers) with a model you can access. Use a model that supports tool calls for editing. For plain chat, add `--no-tools`.

For a local chat, install [Ollama](https://ollama.com/download), start it and run `ollama list`. If you have no local models, `ollama pull granite4:3b` downloads one example. Check available RAM before downloading large models.

Use the Windows executable and launcher in this checkout or download the Windows ZIP from the repository’s Releases page when available. Run `Get-FileHash .\potato-code-*-windows-x86_64.zip -Algorithm SHA256` in PowerShell and compare the result with the release’s `SHA256SUMS.txt` before extracting.

Use a trusted working directory. Install `curl` for model requests, Git for branch and status information, and Bash for the shell tool. On Windows, [Git for Windows](https://gitforwindows.org/) supplies `git.exe` and `bash.exe`. Put the preferred Bash on `PATH`. If Windows reports a missing `VCRUNTIME140.dll`, install the [Microsoft x64 C++ runtime](https://aka.ms/vs/17/release/vc_redist.x64.exe).

On Windows, extract the ZIP and keep **Potato Code.cmd** next to [potato-code.exe](potato-code.exe). Start Ollama, then double-click **Potato Code.cmd**. The launcher opens a new Windows Terminal window in its own folder, including when the path contains spaces. If Windows Terminal is unavailable, it runs in the current console.

To work in a different project, put the executable on `PATH` or run it by path from that project. From this checkout, run the following in PowerShell.

```powershell
.\potato-code.exe --version
.\potato-code.exe --provider ollama --model granite4:3b
```

With no arguments at a terminal, Potato Code defaults to Ollama if `ANTHROPIC_API_KEY` is empty and Anthropic otherwise. Specify `--provider ollama` to keep inference local regardless of your environment.

Try these commands at the Potato Code prompt.

```text
/status
/models
Summarize this repository using the README. Do not change files.
/stop
/sessions
/quit
```

On a fresh interactive Ollama launch the client checks the local [model list](https://docs.ollama.com/api/tags) and inspects up to 12 candidates for tool support. It tries `llama3.2:latest` first, then smaller local models. It skips cloud tags and never downloads a model. If discovery fails, the prompt stays open with **no model selected** and blocks model requests. Start Ollama and enter `/model auto` to retry, or use `/models` followed by `/model <name>`. For a model without tools, pass `--no-tools`.

Piped input, an explicit URL or model, and resumed sessions skip startup discovery. Include `--model` in scripts and when using a proxy. Otherwise a new session that skips discovery uses the `llama3.2` default.

On Linux x86-64 and macOS arm64, [build the executable](#build-from-source) or extract the matching archive from a tagged release when available. Run `./potato-code --help` to check the installation. Once `potato-code` is on your path, the commands below work from any project.

```sh
# With ANTHROPIC_API_KEY already set
potato-code --provider anthropic --model claude-sonnet-4-6

# With OPENAI_API_KEY already set
potato-code --provider openai --model gpt-4.1-mini

# With NVIDIA_API_KEY already set
potato-code --provider nvidia

# With a compatible local server
potato-code --provider custom --base-url http://127.0.0.1:8000/v1 --model local-model --auth none
```

### Interactive shell

The shell keeps the conversation in your terminal’s scrollback. The welcome panel counts `AGENTS.md` files, saved memory lines and skill descriptions. Below the latest response, the bordered prompt shows the model, branch, context percentage and `/help`. A one-line change looks like this while waiting for approval.

```text
> Change the default port to 8080.

  ● EditFile(config.txt)
    --- a/config.txt
    +++ b/config.txt
    @@ -1,1 +1,1 @@
    - port=3000
    + port=8080
  [y] Allow  [n] Deny  [a] Always allow
```

- Press `y` to allow once, `n` to deny, or `a` to allow that action until `/clear` or exit. Enter and Esc deny. Edits, Bash, memory saves, MCP discovery and MCP tool calls have separate approvals.
- Use ↑ and ↓ to recall prompts, ← and → to edit, and Enter to send. Esc clears the line. Ctrl+D on an empty line exits. `/clear` also resets the 64-entry input history.
- For a plain prompt, use `--no-color` or set `NO_COLOR`. Redirected input or output uses line mode with no live redraws. Respond to each approval on its own line with `y`, `n` or `always`. `--color` can force ANSI styling in a pipe.

### Providers

Select a provider at launch. For hosted APIs, set the key in the process environment before starting Potato Code. Avoid putting credentials in the URL, command line or conversation.

| `--provider` | Model on a fresh start | Default API | Key variable |
| --- | --- | --- | --- |
| `anthropic` (default) | `claude-sonnet-4-6` | `https://api.anthropic.com/v1/messages` | `ANTHROPIC_API_KEY` |
| `openai` | `gpt-4.1-mini` | `https://api.openai.com/v1/chat/completions` | `OPENAI_API_KEY`, optional on loopback |
| [`ollama`](https://docs.ollama.com/api/openai-compatibility) | Local discovery in the interactive shell, otherwise `llama3.2` | `http://127.0.0.1:11434/v1/chat/completions` | None |
| [`nvidia`](https://docs.nvidia.com/nim/large-language-models/reference/api-reference) | `qwen/qwen4-35b-a3b` | `https://integrate.api.nvidia.com/v1/chat/completions` | `NVIDIA_API_KEY` or `NIM_API_KEY`, optional on loopback |
| [`groq`](https://console.groq.com/docs/openai) | Supply `--model` | `https://api.groq.com/openai/v1/chat/completions` | `GROQ_API_KEY` |
| [`openrouter`](https://openrouter.ai/docs/quickstart) | Supply `--model` | `https://openrouter.ai/api/v1/chat/completions` | `OPENROUTER_API_KEY` |
| `custom` | `--model` or `CUSTOM_MODEL` | `--base-url`, `CUSTOM_BASE_URL` or `--endpoint` | Optional `CUSTOM_API_KEY` |

#### NVIDIA NIM

```powershell
# With NVIDIA_API_KEY already set
.\potato-code.exe --provider nvidia
.\potato-code.exe --provider nim --model qwen/qwen4-35b-a3b
```

`nvidia`, `nim` and `nvidia-nim` select the same provider. Check [NVIDIA’s live model catalog](https://integrate.api.nvidia.com/v1/models) for available IDs and tool support. An account may have access to a subset. For a self-hosted NIM, override the base URL and use the model ID served by that instance.

#### Custom APIs

```powershell
# OpenAI Chat Completions on localhost, with no credentials
.\potato-code.exe --provider custom --model local-model --base-url http://127.0.0.1:8000/v1 --auth none

# Exact gateway route, with the key in an api-key header and a single JSON reply
.\potato-code.exe --provider custom --model team-model --endpoint https://gateway.example.org/chat --auth api-key --no-stream

# Anthropic Messages format, with the default x-api-key header
.\potato-code.exe --provider custom --api-format anthropic --base-url https://gateway.example.org/v1 --model team-model
```

- `--api-format openai` uses Chat Completions with bearer authentication. `--api-format anthropic` uses Messages with the Anthropic version header. Only these two request and response formats are supported.
- `--base-url` accepts a host root, a versioned prefix or the complete standard route. For custom providers, `--endpoint` uses the exact path, including any trailing slash. Choose one of these flags. Use HTTPS, or HTTP on loopback. Credentials, queries and fragments in URLs are rejected.
- `--auth bearer|x-api-key|api-key|none` controls the custom header. The custom provider reads only `CUSTOM_API_KEY`. **Overriding a named provider’s base URL sends that provider’s key to the selected host**, including loopback. Use `custom --auth none` for an unauthenticated service.
- `--no-stream` requests a complete JSON document. `--no-tools` omits tool definitions, skips MCP and blocks model tool calls. The initial repository context and conversation still go to the provider. Both switches work with all providers and can be combined.
- Resume with the same provider, endpoint and API format. Reapply transport and authentication options on launch. `--resume` and `--session` reuse the saved model unless you pass `--model`.

## Commands

Enter one prompt or command per line.

| Command | Effect |
| --- | --- |
| `/help` | List the commands and permission rules. |
| `/status` | Inspect project, branch, provider, model, session ID, approvals and context use. |
| `/permissions` · `/permissions reset` | Inspect or revoke standing tool approvals without clearing the chat. |
| `/reload` | Refresh instructions, Git status, skills and memory from disk without summarizing. |
| `/resume` · `/resume <id>` | Restore the latest matching chat or a specific one, including its model. Reset approvals and prompt recall. |
| `/providers` | Show the provider names, credential variables and custom API options. |
| `/memory` · `/memory clear` | View or erase saved repository preferences. |
| `/context` | Show estimated tokens and percentage of the configured window. |
| `/autocompact 12000` · `/autocompact off` | Set the automatic threshold in tokens or disable automatic summaries. |
| `/compact` · `/compact keep the failing tests` | Summarize the conversation, optionally focusing on a specific topic. |
| `/sessions` | List the latest 30 saved IDs for this repository, provider and endpoint. |
| `/model` · `/model <name>` | Show the active model or change it for subsequent requests. |
| `/models` · `/model auto` | List up to 100 installed local tags or retry selection on the built-in Ollama endpoint. |
| `/skills` · `/qa check src` | List available skills or invoke one with an optional request. |
| `/mcp` | List approved MCP tools. |
| `/clear` · `/new` | Start a fresh conversation and revoke standing approvals. Previously saved sessions remain available. |
| `/stop` | Ask local Ollama to unload the selected model. Keep the chat, model selection and saved history. |
| `/quit` · `/exit` | Leave the REPL and unload local Ollama models used by this process, including earlier selections. |

The unload request uses [Ollama’s keep_alive setting](https://docs.ollama.com/faq#how-do-i-keep-a-model-loaded-in-memory-or-make-it-unload-immediately) on the loopback Ollama provider. Ollama stays running and the model stays installed. Other applications sharing the same model may need to reload it.

On Windows, a detached `curl` process waits on a pipe while the selected model is in use. Closing the window, switching models or resuming a chat releases the pipe and requests an unload. The helper exits after the request. Linux and macOS use normal exit cleanup. Killing the entire process tree, an unavailable server or a busy shared model can prevent immediate release. Check `ollama ps` and, if necessary, run `ollama stop <model>` in your shell.

### Repository context and native memory

Potato Code reads `~/.potato-code/POTATO.md`, then `POTATO.md`, `AGENTS.md`, `CLAUDE.md` and `POTATO.local.md` at the repository root. When started in a subdirectory it also reads the instruction files there. Each instruction file contributes up to 16 KiB. A short Git summary and a top-level tree respecting `.gitignore` complete the startup snapshot.

`SaveMemory(entry)` proposes a preference or correction for approval. Up to 200 of the most recent whole lines, capped at 25 KiB, live in `~/.potato-code/memory/<repo-hash>/MEMORY.md`. The hash is derived from the resolved worktree path. Each new session includes that repository’s memory, including when you switch providers. Moving a checkout changes its identity.

### Sessions and auto-compaction

Potato Code saves each completed tool round and reply in `~/.potato-code/sessions/<id>.jsonl`. The first line records session metadata, the second records recent edit paths and each subsequent line holds one message. Saves use atomic file replacement. The lightweight `index.jsonl` contains session headers and can be rebuilt from the conversation files.

Resume from the same repository, provider and endpoint. The saved model is restored unless you supply `--model`. When another process changes the same session, Potato Code asks you to reopen it to avoid overwriting the newer conversation.

```sh
potato-code --provider ollama --resume
potato-code --provider ollama --session "$SESSION_ID"  # copy the ID from /sessions
```

The estimate uses approximately four UTF-8 bytes per token, counting the system prompt, tool schemas and serialized history. Auto-compaction starts at **85%** of the local budget. The defaults for the shipped model names are 1,000,000 for [Claude Sonnet 4.6](https://platform.claude.com/docs/en/models/sonnet-4-6/overview), 1,047,576 for [GPT-4.1 mini](https://developers.openai.com/api/docs/models/gpt-4.1-mini), 1,048,576 for the default [NVIDIA model](https://integrate.api.nvidia.com/v1/models) and a conservative 4,096 for [Ollama](https://docs.ollama.com/context-length). Groq, OpenRouter, custom APIs and other NVIDIA models start with a local budget of 32,768. Use `--context-window <tokens>` with a value from 1,024 to 2,000,000 to match the deployment. These are estimates, and the server’s limit can differ.

The active model summarizes older messages in a separate request with tools disabled. Automatic summaries preserve the current task and keep calls paired with their results. Potato Code reloads instructions, memory, skill descriptions and up to five recently edited paths from disk. Results larger than half the window are clipped with a notice. If two summaries in a row save no space, automatic retries pause and large tool outputs shrink. A group of smaller results can also be trimmed to fit.

### Upgrading from v0.2.0

The new executable reads JSONL. If you have an old `~/.potato-code/sessions.db`, close Potato Code and run the optional [one-time importer](tools/import_v02.py) from the source directory. Only this conversion needs Python 3.9+ with its standard library.

```sh
python -I tools/import_v02.py
```

The importer reads the database in read-only mode, preserves session IDs and skips existing JSONL files. It needs a filesystem supporting hard links. Keep the database until you’ve confirmed the imported conversations with `/sessions` and `--resume`. New installations can skip this step.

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

Read operations and skill loading can share workspace text with the active provider without another prompt. File tools reject absolute paths, parent traversal, links and common secret paths such as `.env` and `.ssh`. They cannot detect every secret or prevent every concurrent path change. Directory listings, Glob and recursive Grep honor `.gitignore`. Explicit file paths in ReadFile and Grep can access ignored files. Bash and MCP run with your account’s permissions and can reach outside the workspace. The client removes all seven recognized provider key variables from child processes. Other environment variables may still be inherited.

**Session history and memory are local plaintext.** Messages can include code, tool output and secrets supplied in a prompt. Avoid sensitive inputs. Clearing memory leaves previous conversations intact. The client excludes its configured API key and standing approvals from session files.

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

Run `pwsh -NoProfile -File ./tests/smoke.ps1 -Binary ./potato-code.exe` on Windows or substitute `./potato-code` on Unix. The [test suite](tests) uses `std.sys.MemFs`, captured I/O and injected layers. CLI checks use loopback SSE and JSON fixtures, a disposable Git worktree and a local MCP subprocess. They need no provider account. Run `pwsh -NoProfile -File ./tests/launcher.ps1` on Windows to check argument boundaries in a directory with spaces.

The v1.0.0 Windows executable is **1.90 MiB**. Both builds passed **97/97** tests. The extracted Windows release passed **47/47** CLI checks, including forced process termination. The launcher also passed its separate path quoting test.

The v0.3.2 Windows build passed **95/95** tests in both development and release modes. Live Ollama checks confirmed that `/stop` freed the model, the next prompt reloaded it, and `/quit` unloaded it again.

On Windows x86-64, v0.3.1 passed **93/93** tests in each build mode and **41/41** CLI checks on both the optimized executable and the extracted ZIP. Additional checks covered 38 flag combinations, paths with spaces, Unicode editing, window resizing, missing models, approvals and session upgrades from v0.2.0 and v0.3.0.

Live tests used `granite4:3b` on local Ollama. Both custom formats completed a ReadFile tool call and saved the response with streaming enabled and disabled. Tests for hosted providers used local HTTP fixtures. Authenticated inference against those providers remains unverified.

The [release workflow](.github/workflows/release.yml) builds on Linux x86-64, macOS arm64 and Windows x86-64 for pull requests, pushes to `master` or `main` and `v*` tags. It strips debug symbols where supported and enforces the 2.5 MiB Windows limit. Only matching version tags publish archives and checksums after all targets pass. See [Contributing](CONTRIBUTING.md).

## Potato Code vs. Node.js coding agents (v0.3.1 benchmark)

The new providers and fixes added **36 KiB** to the Windows executable. We timed both releases in the same run alongside one installed Node.js agent, [Qwen Code 0.24.4](https://github.com/QwenLM/qwen-code/releases/tag/v0.24.4).

| Windows x86-64 | Potato Code 0.3.1 | Potato Code 0.3.0 | Qwen Code 0.24.4 |
| --- | ---: | ---: | ---: |
| Runtime | Native Blood | Native Blood | Bundled Node.js v22.23.2 |
| On disk | **1.88 MiB** | 1.85 MiB | 213.60 MiB |
| First launch in sample | **40.23 ms** | 39.99 ms | 3,003.31 ms |
| Fresh process, median | **57.54 ms** | 56.92 ms | 260.42 ms |
| Fresh process, p95 | **136.07 ms** | 118.01 ms | 703.02 ms |
| Highest peak working set | **4.93 MiB** | 4.93 MiB | 33.28 MiB |

The timing and RAM figures cover `--version` only. Disk size counts each native executable or the entire Qwen Code bundle, including Node.js. External tools and user data are excluded. See the [measurement method](#measurements) and [raw results](bench-results.json).

## Measurements

Windows 11 26H2 x64 (build 26300.10248), Intel Core i5-9300H, Blood 0.0.25, Clang and LLD 20.1.8. The benchmarked v0.3.1 `potato-code.exe` is **1,971,712 bytes** with `--opt z --lto full`. Neither `llvm-strip` nor `strip` was installed locally. `llvm-readobj` reported zero COFF symbols and only a reproducible-build marker in the debug directory. No executable packer was used.

[bench.ps1](bench.ps1) launched 51 fresh processes per client, rotating the launch order and leaving Windows filesystem caches intact. The first sample measures the first launch of that run. Timing spans process creation to exit. Peak RAM is the highest Windows `PeakWorkingSetSize` for the measured process. Qwen Code ran via its bundled Node executable and CLI entry, excluding the command wrapper. The results exclude interactive sessions, subprocesses and inference.

The v0.3.0 executable matched the SHA-256 hash in its [original report](.ecc/benchmarks/potato-code-0.3.0.json). The [paired measurements](bench-results.json) include all 153 samples.

```powershell
.\bench.ps1 -Runs 51
.\bench.ps1 -Runs 51 -Save -BaselineBinary .\previous\potato-code.exe -QwenRoot "$env:LOCALAPPDATA\qwen-code\qwen-code"
```

Both comparisons are optional. Point `-BaselineBinary` at a previous executable and `-QwenRoot` at a Qwen Code distribution containing `node/node.exe` and `lib/cli-entry.js`. `-Save` updates the raw report.

[Clean-room behavior notes](docs/behavior.md)
