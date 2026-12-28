# Clean-room behavior notes

The public help surface of the temporary reference CLI (2.1.358) advertised interactive input, model selection, version and help, session and turn controls, tools and permissions, partial streaming output, and diff-related options. No account was connected and no prompts were submitted.

The REA process adapter declined Windows terminal capture. Its static adapter could not analyze the packaged launcher. The public help check ran locally. It establishes neither the internal loop nor the exact approval flow and visual styling.

## Decisions for Potato Code

- Accept one prompt per line and stream text as it arrives. Keep the active conversation in memory and checkpoint tool rounds and replies in a local SQLite database.
- Collect structured actions until the provider finishes its turn. Run them in order and return one correlated result per action before continuing.
- Display proposed edits, commands, memory entries and MCP operations before approval. A denial becomes a tool result. Remember a standing choice only for that tool in the current session.
- Discover instruction files and skill descriptions at startup. Load a skill body only on request, and refresh the catalog when compacting context.
- Display muted action headings and separate old and new lines by sign and color. Preserve a readable plain-text mode.

These are independent design decisions from the project brief. No third-party implementation, message templates, prompts or terminal captures are retained.
