# Clean-room behavior notes

The public help surface of the temporary reference CLI (2.1.358) advertised interactive input, model selection, version and help, session and turn controls, tools and permissions, partial streaming output, and diff-related options. No account was connected and no prompts were submitted.

The REA process adapter declined Windows terminal capture. Its static adapter could not analyze the packaged launcher. The public help check ran locally. It establishes neither the internal loop nor the exact approval flow and visual styling.

## Decisions for Potato Code

- Accept one prompt per line and stream text as it arrives. Checkpoint each tool round and reply to a per-session JSONL file. Keep a rebuildable index of session headers.
- Collect structured actions until the provider finishes its turn. Run them in order and return one correlated result per action before continuing.
- Display proposed edits, commands, memory entries and MCP operations before approval. A denial becomes a tool result. Remember a standing choice only for that tool in the current session.
- Discover instruction files and skill descriptions at startup. Load a skill body only on request, and refresh the catalog when compacting context.
- In an interactive terminal, show a welcome panel, an editable prompt with a context meter, a first-token indicator, tool outcomes and unified edit previews. Preserve plain text and line-based approvals for pipes and unstyled sessions.

These are independent design decisions from the project brief. No third-party implementation, message templates, prompts or terminal captures are retained.
