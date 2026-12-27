# Potato Code

A terminal coding assistant written in Blood. It streams model output, reads and searches your project, previews edits, and asks before writing a file or running Bash.

```text
> Find where the port is configured. Change the default to 8080.
  > Grep  port  in .
  > EditFile  config.txt
  - port=3000
  + port=8080
  Allow EditFile? [y/n/always] (always = this tool for this session)
```

## Run on Windows

This checkout includes [potato-code.exe](potato-code.exe) for x86-64 Windows. Copy it to a folder on your PATH or run it by full path from the project you want to work on. The working directory determines which files the assistant can see.

You need a recent `curl.exe` on PATH for model requests and `bash.exe` for the Bash tool. [Git for Windows](https://gitforwindows.org/) supplies Bash. If Windows reports a missing `VCRUNTIME140.dll`, install the [Microsoft x64 C++ runtime](https://aka.ms/vs/17/release/vc_redist.x64.exe).

```powershell
.\potato-code.exe --version
.\potato-code.exe --help

# With Ollama running and a tool-capable model installed
.\potato-code.exe --provider ollama --model llama3.2

# Use one of these cloud providers with your own credentials
$env:ANTHROPIC_API_KEY = Read-Host 'Anthropic API key' -MaskInput
.\potato-code.exe --model claude-sonnet-4-6

$env:OPENAI_API_KEY = Read-Host 'OpenAI API key' -MaskInput
.\potato-code.exe --provider openai --model gpt-4.1-mini

# An OpenAI-compatible server on the same machine
.\potato-code.exe --provider openai --base-url http://127.0.0.1:8000/v1 --model my-model
```

The examples use PowerShell 7. Enter one task per line. Use `/help` for a reminder, `/clear` to forget the conversation and approvals, and `/quit` or `/exit` to leave. Use `--color` to force ANSI output or `--no-color` to disable it. Redirected output is plain by default.

| Provider | Default model | Default endpoint | Credential |
| --- | --- | --- | --- |
| `anthropic` (default) | `claude-sonnet-4-6` | `https://api.anthropic.com/v1/messages` | `ANTHROPIC_API_KEY` |
| `openai` | `gpt-4.1-mini` | `https://api.openai.com/v1/chat/completions` | `OPENAI_API_KEY`, optional on loopback |
| `ollama` | `llama3.2` | `http://127.0.0.1:11434/v1/chat/completions` | Neither cloud key is sent |

`--base-url` accepts a host root, a versioned API prefix, or the complete endpoint. Only loopback hosts may use plain HTTP. **A custom endpoint receives the selected provider’s key when set, including on loopback.** Use a trusted endpoint. For a keyless local OpenAI-compatible server, clear `$env:OPENAI_API_KEY` in that shell first. Model access and tool support depend on your provider.

## Tools and approvals

| Tool | Behavior |
| --- | --- |
| `ReadFile(path, start_line, end_line)` | Returns numbered UTF-8 lines. Bounds are inclusive, starting at 1. Omit the end or use 0 for EOF. |
| `Grep(pattern, path)` | Searches file or directory lines with a regular expression. Use `.` for the project. |
| `EditFile(path, old_str, new_str)` | Previews a red/green diff and replaces one unique match. An empty `old_str` creates a new file in an existing folder. LF snippets adapt to consistent CRLF files. |
| `Bash(command)` | Runs a noninteractive Bash command with a 60-second timeout and returns the exit status and combined output. |

For edits and commands, `y` approves once, `n` denies, and `always` approves that tool until `/clear` or exit. Unknown replies and EOF deny the request. In a pipe, the next input line also answers a pending permission prompt.

**Run only in a trusted working directory.** Reads and searches can send file contents to the provider without prompting. File tools reject absolute paths, parent traversal, symbolic links and common secret paths such as `.env` and `.ssh`. These checks cannot identify every secret or prevent all concurrent path changes. Bash runs with your account’s permissions and can access files outside the project. Review commands before approving them.

The assistant keeps conversation history in memory. It stops after 16 tool rounds per prompt and accepts at most 32 calls per round. File reads are capped at 2 MiB. Recursive searches stop after 4,096 entries, roughly 32 MB of text, or the output limit. Tool results are clipped at 32 KiB. Bash stops above 1 MiB of output.

## Build and test

The checked-in build uses [Blood 0.0.25](https://github.com/anomalyco/blood/releases/tag/v0.0.25), Clang and LLD 20.1.8, the x64 MSVC runtime libraries and the Windows SDK. Blood’s Windows support is experimental. For a fresh source build, follow the [Windows toolchain guide](https://github.com/anomalyco/blood/blob/dev/docs/windows-bootstrap.md) and run the official installer in PowerShell.

```powershell
# From the Potato Code source directory, if Blood is not installed
git clone --depth 1 --branch v0.0.25 https://github.com/anomalyco/blood ../blood-ref
pwsh -File ../blood-ref/tools/install/install.ps1 -Version 0.0.25
$env:Path = "$env:LOCALAPPDATA\Programs\Blood\bin;$env:Path"
blood --version

# Fetch packages once, then build and test from the lockfile
blood pkg fetch
blood --frozen check
blood --frozen test
blood --frozen lint
blood --frozen build --release -o potato-code.exe
pwsh -NoProfile -File .\tests\smoke.ps1
```

If `../blood-ref` is already present, skip the clone. The [lockfile](package.lock) pins the regex and HTTP packages and their dependencies. Blood’s HTTP package frames SSE events. Curl handles HTTPS and streams bytes through a pipe. Request bodies and key headers go through stdin.

The [Blood tests](tests) use `std.sys.MemFs`, captured terminal I/O and injected shell and model layers. The [CLI suite](tests/smoke.ps1) starts a loopback server, verifies that output arrives before the response ends, and runs real file edits and Bash commands in a temporary fixture. It covers all three provider modes, permission denial, HTTP failure, and truncated streams. No paid model or external provider account is required for either suite. Live cloud inference and a running Ollama model were not tested.

## Release measurements

Windows 11 26H2 x64, build 26300.10248, Intel Core i5-9300H. Measured with [bench.ps1](bench.ps1) on the checked-in 0.1.0 executable.

| Metric | Result |
| --- | ---: |
| Executable size | 2,046,464 bytes (1.95 MiB) |
| First launch in sample | 37.68 ms |
| Median fresh-process launch | 38.93 ms |
| p95 fresh-process launch | 46.93 ms |
| Highest peak working set | 4,935,680 bytes (4.71 MiB) |

Each of 51 samples launches a new `potato-code.exe --version` process with redirected output. Timing starts immediately before process creation and ends at exit. Windows filesystem caches were left intact. Memory is the maximum Windows `PeakWorkingSetSize` across those processes. Interactive sessions, child processes and model latency are outside this measurement.

```powershell
.\bench.ps1                 # print a fresh summary
.\bench.ps1 -Runs 51 -Save  # replace the raw report
```

[Raw samples and binary SHA-256](bench-results.json) · [Clean-room design notes](docs/behavior.md)
