# Contributing to Potato Code

Follow the [source build instructions](README.md#build-from-source) with Blood 0.0.25. Run these commands from the directory containing `package.blood`.

```sh
blood pkg fetch
blood --frozen check
blood --frozen lint
blood --frozen test --dev
blood --frozen test --release
```

Build the executable and run [the CLI smoke tests](README.md#build-from-source) with PowerShell 7.2 or newer. On Windows also run `pwsh -File tests/launcher.ps1`. Tests should work offline after package fetch. Use a disposable directory, fake credentials and a loopback server for new provider tests.

Include a regression test for fixes. Explain what changed, what you tested and which platforms you used. Keep personal instructions, session files, credentials and machine-specific MCP configuration out of commits. Do not include executable updates in ordinary pull requests.

For a security issue, use the repository’s private vulnerability reporting option if enabled, or contact the maintainer privately before posting details. Avoid attaching raw chat logs or environment dumps.

## Release checklist

1. Update the package, CLI, UI, MCP client version and version assertions together.
2. Verify the optimized Windows executable and launcher from a clean archive. Check the README against the shipped commands.
3. Review the staged files for local data. Confirm Windows and Linux x64 pass before tagging. Use a manual workflow run to test experimental macOS ARM64 builds separately.
4. A pushed `vX.Y.Z` tag matching the executable triggers release publication. Verify the archive checksums and confirm that both archives contain `LICENSE`.
