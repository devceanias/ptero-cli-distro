# pterocli

Public distribution for **pterocli**, a standalone command-line client for
managing [Pterodactyl](https://pterodactyl.io/) panels and servers.

The source lives in a private repository. This repository publishes the
cross-compiled release binaries, their SHA-256 checksums and the installers so
that anyone can install and update the CLI without access to the source.

- Releases: <https://github.com/devceanias/ptero-cli-distro/releases>
- CLI documentation: [`+docs/cli-reference.md`](+docs/cli-reference.md)

## Install

### Linux and macOS

```sh
curl -fsSL https://raw.githubusercontent.com/devceanias/ptero-cli-distro/main/install.sh | sh
```

The installer detects the operating system and architecture, downloads the
matching release archive, verifies it against `SHA256SUMS`, and installs
`pterocli` to `~/.local/bin` (or `$PTEROCLI_INSTALL_DIR`). Set
`PTEROCLI_VERSION=0.1.1` to pin a version.

### Windows

```powershell
irm https://raw.githubusercontent.com/devceanias/ptero-cli-distro/main/install.ps1 | iex
```

The installer detects the architecture, verifies the archive against
`SHA256SUMS`, and installs `pterocli.exe` to
`%LOCALAPPDATA%\Programs\pterocli`, adding that directory to your user `PATH`
when needed. Set `$env:PTEROCLI_VERSION = '0.1.1'` to pin a version, or
`$env:PTEROCLI_INSTALL_DIR` to choose another directory.

### Manual download

Each release publishes:

| Platform | Asset |
|---|---|
| Linux x64 / ARM64 | `pterocli_<version>_linux_<amd64\|arm64>.tar.gz` |
| macOS x64 / ARM64 | `pterocli_<version>_darwin_<amd64\|arm64>.tar.gz` |
| Windows x64 / ARM64 | `pterocli_<version>_windows_<amd64\|arm64>.zip` |
| Checksums | `SHA256SUMS` |

Verify a downloaded archive before extracting it:

```sh
sha256sum --check --ignore-missing SHA256SUMS
```

or on Windows PowerShell:

```powershell
$version = '0.1.1'
Get-FileHash ".\pterocli_${version}_windows_amd64.zip" -Algorithm SHA256
```

## Quick start

```sh
pterocli --help
pterocli config init
pterocli servers list
pterocli servers status --server <name-or-identifier>
pterocli console send --server <name> "list"
pterocli files list --server <name> /
```

Ordinary server management uses a **Client API key** created at
`<panel>/account/api`. Administrator operations are explicitly separated under
`pterocli admin` and require a **Application API key** created at
`<panel>/admin/api`.

See [`+docs/cli-reference.md`](+docs/cli-reference.md) for the full command reference, configuration
profiles, JSON output, console capture semantics and production authorisation
rules.

## Security

- Release assets contain only the compiled executable and its checksum; no
  source, credentials or repository configuration are published.
- Credentials are read from the environment or a restricted configuration
  profile and are redacted from output.
- Production mutations require explicit authorisation in addition to normal
  destructive-operation confirmation.
