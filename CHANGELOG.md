# Changelog

## 1.0.0

First public release candidate. The version change from 0.3.3 keeps the same commands, provider settings and JSONL session format. No migration is needed from 0.3.3.

- Run local Ollama models or connect to Anthropic, OpenAI, NVIDIA NIM, Groq, OpenRouter and custom APIs.
- Review proposed file edits, approve shell commands and revoke standing approvals with `/permissions reset`.
- Resume a conversation with `/resume`. Refresh project instructions, skills and memory with `/reload`.
- Use `/stop` to unload a local Ollama model between turns. Windows also requests an unload when the terminal closes unexpectedly.

### Before you start

Use a trusted working directory. Files read by the agent can be sent to your chosen provider. Approved shell commands run with your user permissions. Session files contain plain text.

The Windows close helper depends on curl and a reachable local Ollama server. Killing the entire process tree can bypass cleanup. Linux and macOS use normal exit cleanup.

See the [quickstart](README.md#quickstart) and [tool permissions](README.md#tools-and-privacy).
