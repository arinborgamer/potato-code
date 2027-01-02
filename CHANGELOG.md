# Changelog

## 1.0.4

- Use the native Windows file dialog to select a folder, create a folder with **New folder**, or open a file's parent as the project.

- Keep the startup menu and its mascot out of chat scrollback after choosing a project.
- Choose a project before loading its instructions. Browse from home, switch Windows drives, paste a path or create a nested project anywhere you have write access. Use `--here` to start in the current directory.

- See the active folder, branch, model and context at a glance. Browse highlighted commands and use two-column help on wide terminals.
- Install the optional **Potato Glass** Windows Terminal profile with `glass.ps1`. Use `-Remove` to uninstall it.
- Complete partial commands before running them. Move through previous slash commands with the arrow keys.
- Resume a conversation with a unique ID prefix of at least six characters. Check message counts in `/sessions`.
- Stay in the folder picker after a missing path. Catch ambiguous Windows paths and keep the chat usable when another project's MCP configuration is malformed.

## 1.0.3

Type `/` to find a command, then try `/repo` to open a folder or start a new project.

- Browse with the arrow keys, filter by name, paste a path, or select **New folder**. Tab completes commands and Esc cancels.
- Use `/cd <path>`, `/mkdir <path>`, `/pwd` and `/cd -` directly at the prompt. Paths can include spaces and Unicode.
- Reset approvals and chat history on folder changes. Reload project instructions, Git status, skills and MCP settings. Use `/resume` to return to a saved chat.
- Keep terminal scrollback available and group commands in `/help`. Handle common questions about changing folders locally.
- Fix misleading empty results for `Glob(.)` and show the working folder in `/status` when it differs from the repository root.

The attached video demonstrates the v1.0.2 approval workflow. The folder picker is new in this release.

## 1.0.2

[Watch the 32-second terminal replay](https://github.com/arinborgamer/potato-code/releases/download/v1.0.2/potato-code-demo.mp4) of an approved edit with Granite running locally.

- Show actual tool activity after a reply so a suggested patch is easier to distinguish from an applied edit.
- Keep the same interactive provider default with `--resume`, `--session` and display flags. Explicit provider and URL settings still take precedence.
- Accept tabs and extra spaces between slash commands and their arguments, including when switching the model tracked for cleanup.
- Accept a 256 KiB input line with either Windows or Unix line endings, including when a read splits the Windows newline.
- Declare terminal and UI token dependencies directly. Pin the libraries to one revision and frame streamed data locally so Blood 0.0.25 and 0.0.26 can share the lockfile.
- Separate piped approvals from their results and escape control characters in plain tool names.
- Show tool mode, standing approvals and a context meter. Keep the caret visible in short terminals and compact the approval choices on narrow screens.
- Distribute Windows executables through release archives. Document PowerShell 7.2 and custom Clang paths.

## 1.0.1

[Watch the live Windows Terminal demo](https://github.com/arinborgamer/potato-code/releases/download/v1.0.1/potato-code-demo.mp4) with Granite running locally in Ollama.

- Fix misleading missing-newline markers in edit previews and clarify how models should copy exact matches.
- Explain how to select any compatible model your provider offers at launch or mid-session.
- Answer standalone greetings locally in agent mode. Keep direct provider chat available with `--no-tools`.
- Support explicit `--model auto` for local Ollama, check smaller candidates first and preserve the selected model if saving fails.
- Explain incorrect command arguments and keep the default provider consistent when starting with `--no-color`.
- Correct the MIT license header and refresh the Windows comparison with Qwen Code and Claude Code.

## 1.0.0

First public release, licensed under the [MIT License](https://github.com/arinborgamer/potato-code/blob/v1.0.0/LICENSE). A pixel potato joins the welcome panel in wide color terminals. Existing JSONL sessions carry over without migration.

- Run local Ollama models or connect to Anthropic, OpenAI, NVIDIA NIM, Groq, OpenRouter and custom APIs.
- Review proposed file edits, approve shell commands and revoke standing approvals with `/permissions reset`.
- Resume a conversation with `/resume`. Refresh project instructions, skills and memory with `/reload`.
- Use `/stop` to unload a local Ollama model between turns. Windows also requests an unload when the terminal closes unexpectedly.

### Before you start

Use a trusted working directory. Files read by the agent can be sent to your chosen provider. Approved shell commands run with your user permissions. Session files contain plain text.

The Windows close helper depends on curl and a reachable local Ollama server. Killing the entire process tree can bypass cleanup. Linux and macOS use normal exit cleanup.

See the [quickstart](https://github.com/arinborgamer/potato-code#quickstart) and [tool permissions](https://github.com/arinborgamer/potato-code#tools-and-privacy).
