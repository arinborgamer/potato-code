# Changelog

## 1.0.1

[Watch the live Windows Terminal demo](https://github.com/arinborgamer/potato-code/releases/download/v1.0.1/potato-code-demo.mp4) with Granite running locally in Ollama.

- Fix misleading missing-newline markers in edit previews and clarify how models should copy exact matches.
- Explain how to select any compatible model your provider offers at launch or mid-session.
- Answer standalone greetings locally in agent mode. Keep direct provider chat available with `--no-tools`.
- Support explicit `--model auto` for local Ollama, check smaller candidates first and preserve the selected model if saving fails.
- Explain incorrect command arguments and keep the default provider consistent when starting with `--no-color`.
- Correct the MIT license header and refresh the Windows comparison with Qwen Code and Claude Code.

## 1.0.0

First public release, licensed under the [MIT License](https://github.com/arinborgamer/potato-code/blob/v1.0.0/LICENSE). A pixel potato joins the welcome panel in wide color terminals. The commands, provider settings and JSONL session format carry over from 0.3.3 without migration.

- Run local Ollama models or connect to Anthropic, OpenAI, NVIDIA NIM, Groq, OpenRouter and custom APIs.
- Review proposed file edits, approve shell commands and revoke standing approvals with `/permissions reset`.
- Resume a conversation with `/resume`. Refresh project instructions, skills and memory with `/reload`.
- Use `/stop` to unload a local Ollama model between turns. Windows also requests an unload when the terminal closes unexpectedly.

### Before you start

Use a trusted working directory. Files read by the agent can be sent to your chosen provider. Approved shell commands run with your user permissions. Session files contain plain text.

The Windows close helper depends on curl and a reachable local Ollama server. Killing the entire process tree can bypass cleanup. Linux and macOS use normal exit cleanup.

See the [quickstart](https://github.com/arinborgamer/potato-code#quickstart) and [tool permissions](https://github.com/arinborgamer/potato-code#tools-and-privacy).
