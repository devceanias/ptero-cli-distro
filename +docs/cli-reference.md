# CLI Reference

`pterocli` is a standalone command-line client for Pterodactyl panels. It is built for people and automation that need predictable commands, structured output, and explicit safety boundaries around mutating server operations.

- **Pterodactyl 2.0 aware.** Routes, payload shapes, includes, signed URLs, and Wings WebSocket events follow the Pterodactyl 2.0 panel and Wings source. Legacy compatibility is noted where it exists (`admin nests`, `admin eggs --nest`).
- **Two APIs, never mixed.** Normal commands use only the Client API (`/api/client`, `ptlc_...` keys). Administrator commands live under `admin` and use only the Application API (`/api/application`, `ptla_...` keys). A Client key is never sent to `/api/application`, and an Application key never silently escalates a Client command.
- **Fail-closed production safety.** The environment defaults to `production`, and a stored production classification is a floor: `--environment development` or `PTEROCLI_ENVIRONMENT=development` cannot lower it. Mutating and executing operations refuse to run there unless the operator passes `--authorize-production` for that invocation; destructive operations additionally require `--yes` or interactive confirmation. A flag is not authorization. Verified development servers on a production profile can be explicitly allowed with profile `development_servers` patterns and selected with `--server`.
- **Honest console capture.** `console send` captures best-effort output observed after a command is sent. It never claims to correlate output to a command, never retries the command automatically, and exits with code `4` when a requested `--match` pattern is not seen.
- **No heavy dependencies.** The module depends only on `github.com/spf13/cobra` and `github.com/gorilla/websocket`.

The CLI version is recorded in `VERSION` (`0.1.3`). It is independent of any panel extension version.

---

## Annotated Contents

- [Install and build](#install-and-build) - **Reference:** build, cross-compile and install instructions.
- [Quick start](#quick-start) - **Reference:** first commands for discovery, console, files and configuration.
- [Configuration and credentials](#configuration-and-credentials) - **Mandatory:** profile, environment and credential handling rules.
- [Production safety](#production-safety) - **Mandatory:** production authorisation and destructive confirmation requirements.
- [Output formats, JSON, and exit codes](#output-formats-json-and-exit-codes) - **Reference:** compact, table and JSON output and stable exit codes.
- [Server selection, caching, and pagination](#server-selection-caching-and-pagination) - **Contextual:** server name, identifier and UUID resolution, ambiguity handling, cache and bounds.
- [Console semantics](#console-semantics) - **Mandatory:** best-effort capture contract, matching, bounded waits and output limits.
- [Command reference](#command-reference) - **Reference:** command groups and flags across the Client and Application APIs.
- [Examples](#examples) - **Reference:** worked command examples and common workflows.
- [Troubleshooting](#troubleshooting) - **Contextual:** diagnostics and common failure explanations.
- [Development and testing](#development-and-testing) - **Reference:** local test and build workflow.

---

## Install and build

Requirements:

- Go 1.24 or newer to build (developed and tested with Go 1.27).
- A Pterodactyl panel URL and the appropriate API key. No panel is contacted during build or tests.

Build from the `cli/` directory:

```sh
cd cli
v="$(tr -d '\r\n' < VERSION)"
go build -trimpath -ldflags "-s -w -X main.version=$v" -o pterocli ./cmd/pterocli
./pterocli version
```

Windows PowerShell:

```powershell
Set-Location cli
$v = (Get-Content VERSION -Raw).Trim()
go build -trimpath -ldflags "-s -w -X main.version=$v" -o pterocli.exe ./cmd/pterocli
.\pterocli.exe version
```

Without `-ldflags`, the binary reports `dev`. `cli/VERSION` is the single source for release version strings; CI/release builds should inject it with `-X main.version=<version>`, exactly as above.

Cross-compile examples (Bash):

```sh
v="$(tr -d '\r\n' < VERSION)"
for target in linux/amd64 linux/arm64 darwin/amd64 darwin/arm64 windows/amd64 windows/arm64; do
  os="${target%/*}"; arch="${target#*/}"; ext=""
  [ "$os" = "windows" ] && ext=".exe"
  GOOS="$os" GOARCH="$arch" CGO_ENABLED=0 \
    go build -trimpath -ldflags "-s -w -X main.version=$v" \
    -o "dist/pterocli-${os}-${arch}${ext}" ./cmd/pterocli
done
```

Install by placing the binary on `PATH`, for example:

```sh
install -m 0755 pterocli /usr/local/bin/pterocli
```

Shell completion is available through Cobra's standard command, for example `pterocli completion bash`, `zsh`, `fish`, or `powershell`.

The build output directory `bin/`, `dist/`, and local `pterocli` executables are ignored by Git inside `cli/`.

---

## Quick start

```sh
# 1. Create a profile. Environment defaults to production unless set here.
pterocli config init --panel-url https://panel.example.com --environment production

# 2. Supply the Client API key without putting it in shell history or argv.
#    Create the key at https://panel.example.com/account/api first.
printf '%s\n' "$CLIENT_API_KEY" | pterocli config set --client-token-stdin

# 3. Validate configuration and authentication.
pterocli doctor
pterocli auth whoami

# 4. Inspect servers.
pterocli servers list
pterocli --server survival servers status

# 5. Structured output for automation.
pterocli --server survival console logs --lines 50 -o json
```

For a local development panel, classify it explicitly so ordinary mutating calls do not need production authorization for every step:

```sh
pterocli config init \
  --panel-url http://127.0.0.1:8080 \
  --environment development \
  --allow-http
```

A profile that is not classified with `development` or `staging` is treated as `production`.

---

## Configuration and credentials

### The two API keys

| Key | Prefix | Created at | Used by | Environment variable | Legacy variable |
| --- | --- | --- | --- | --- | --- |
| Client API key | `ptlc_...` | `<panel>/account/api` | All top-level commands (`servers`, `power`, `console`, `files`, `backups`, `startup`, `schedules`, `databases`, `network`, `subusers`, `account`, `api`) and `auth`/`doctor` | `PTEROCLI_CLIENT_TOKEN` | `PTERO_TOKEN` |
| Application API key | `ptla_...` | `<panel>/admin/api` | Only `pterocli admin ...` and `admin api` | `PTEROCLI_APP_TOKEN` | `PTERO_API_KEY` |

Rules enforced by the CLI:

- An Application key never authenticates a Client API request. A Client key never authenticates an Application API request.
- Missing-key errors are specific (`missing_client_token`, `missing_app_token`), exit with code `2`, and tell you which panel page issues the key.
- `auth` and `doctor` never use the Application token. `doctor` only reports whether one is configured.
- `pterocli api` is Client-only; `pterocli admin api` is Application-only. Supplying a path from the other namespace is rejected before any HTTP request.
- Ordinary server management never needs an Application key.

### Config file and profiles

Default config path: `os.UserConfigDir()/pterocli/config.json`, normally:

| OS | Typical path |
| --- | --- |
| Linux | `$XDG_CONFIG_HOME/pterocli/config.json` or `~/.config/pterocli/config.json` |
| macOS | `~/Library/Application Support/pterocli/config.json` |
| Windows | `%AppData%\pterocli\config.json` |

Override it with `--config PATH` or `PTEROCLI_CONFIG`.

A config file contains named profiles:

```json
{
  "default_profile": "production",
  "profiles": {
    "production": {
      "panel_url": "https://panel.example.com",
      "client_token": "ptlc_...",
      "app_token": "ptla_...",
      "default_server": "survival",
      "environment": "production",
      "allow_http": false
    },
    "development": {
      "panel_url": "http://127.0.0.1:8080",
      "default_server": "abc12345",
      "environment": "development",
      "allow_http": true
    }
  }
}
```

Profile fields:

| Field | Meaning |
| --- | --- |
| `panel_url` | Panel base URL, for example `https://panel.example.com`. |
| `client_token` | Optional Client API token. Environment variables are safer for shared machines. |
| `app_token` | Optional Application API token. Used only by `admin` commands. |
| `default_server` | Optional selector used when no `--server` or positional selector is given. |
| `environment` | `development`, `staging`, or `production`. Missing means `production` (fail closed). An explicit `production` value is a floor that overrides cannot lower. |
| `development_servers` | Optional glob patterns matched case-insensitively against the explicit `--server` selector. Matching server-scoped operations may use an explicit `--environment development` override on a production profile. Panel-wide admin/account operations never use this exception. |
| `allow_http` | Permit plain HTTP to a non-loopback host in `development`/`staging`. Never allowed for non-loopback hosts in `production`. |

On Unix, the config is written atomically with mode `0600` (directory `0700`). Do not commit config files containing tokens.

### Environment variables

| Variable | Legacy variable | Purpose |
| --- | --- | --- |
| `PTEROCLI_PANEL_URL` | `PTERO_SERVER` | Panel base URL. |
| `PTEROCLI_CLIENT_TOKEN` | `PTERO_TOKEN` | Client API key (`ptlc_...`). |
| `PTEROCLI_APP_TOKEN` | `PTERO_API_KEY` | Application API key (`ptla_...`). |
| `PTEROCLI_DEFAULT_SERVER` | `PTERO_DEFAULT_SERVER` | Default server selector. |
| `PTEROCLI_PROFILE` | — | Profile name to use for this invocation. |
| `PTEROCLI_ENVIRONMENT` | - | Environment classification override; cannot lower a stored production profile. |
| `PTEROCLI_DEVELOPMENT_SERVERS` | - | Comma-separated development-server selector patterns overriding the profile list. |
| `PTEROCLI_CONFIG` | - | Config file path. |
| `PTEROCLI_CACHE_DIR` | — | Cache directory (short-lived server list cache). |
| `PTEROCLI_ALLOW_HTTP` | — | Boolean override for `allow_http` for trusted development panels. |

Native `PTEROCLI_*` variables take precedence over the legacy `PTERO_*` names when both are set.

**Precedence**, highest first:

1. Invocation flags (`--profile`, `--environment`, `--server`, `--config`).
2. Environment variables.
3. Selected profile in the config file.
4. Built-in defaults (`environment=production`, no tokens, no server).

**Profile selection:** `--profile` > `PTEROCLI_PROFILE` > file `default_profile` > `"default"`. An explicitly requested profile that does not exist is an error, not a silent fallback.

**Environment classification:** requested value is `--environment` > `PTEROCLI_ENVIRONMENT` > profile `environment` > `production`, but it is clamped to the stored profile `environment` floor. A production profile stays production unless the explicit `--server` selector matches `development_servers` and the command is server-scoped; server-scoped `--environment development` on a nonmatching or positional-only selector is refused. Panel-wide admin/account mutations never use the development-server exception.

Accepted environment values:

- `development`, `develop`, `dev` → `development`
- `staging`, `stage`, `stg` → `staging`
- `production`, `prod` → `production`

Anything else is a configuration error with exit code `2`.

### HTTPS and plain HTTP

- HTTPS is required by default.
- Loopback hosts (`localhost`, `127.0.0.1`, `::1`) may use HTTP, including in production, for local testing.
- A non-loopback HTTP URL requires `environment` to be `development` or `staging` **and** `allow_http=true` (or `PTEROCLI_ALLOW_HTTP=true`).
- Non-loopback HTTP is refused when the environment is `production`, even if `allow_http` is set.
- Signed Wings URLs are also checked: a plain HTTP signed URL is refused in production or without `allow_http`.
- Panel URLs containing credentials (`user:pass@host`), query strings, or fragments are rejected.

### Managing config

```sh
# Create a fresh config (requires --panel-url; environment defaults to production).
pterocli config init --panel-url https://panel.example.com --environment production

# Read tokens from stdin, one line each, avoiding argv/history exposure.
printf '%s\n' "$CLIENT_API_KEY" | pterocli config init \
  --panel-url https://panel.example.com --environment production --client-token-stdin

# Show the effective profile; tokens are redacted by default.
pterocli config show
pterocli config show -o json
pterocli config show --show-secrets   # explicit reveal

# Change the selected profile. Global flags may appear with 'config set'.
pterocli config set --panel-url https://panel.example.com --environment production
pterocli config set --default-server survival --allow-http=false
printf '%s\n' "$CLIENT_API_KEY" | pterocli config set --client-token-stdin
pterocli config set --clear-app-token

# Other profiles.
pterocli config set --profile development --panel-url http://127.0.0.1:8080 --environment development --allow-http
pterocli config profiles list
pterocli config profiles use production
```

`config init` refuses to overwrite an existing file unless `--force` is passed. It stores `--environment` (or `PTEROCLI_ENVIRONMENT` when the flag is omitted), defaulting to production if neither is set. `--client-token` and `--app-token` flags exist for convenience, but stdin (`--client-token-stdin`, `--app-token-stdin`) or environment variables avoid exposing tokens in process lists and shell history.

`config show` redacts tokens as `[REDACTED]` in both human and JSON output unless `--show-secrets` is passed. `config profiles list` never displays tokens.

### Redaction

- Known credentials (configured Client/Application tokens, plus environment variables whose names look secret) are replaced with `[REDACTED]` in error messages, hints, and structured error JSON.
- Token-shaped `ptlc_...`, `ptla_...`, Bearer values, and `token=` query values are also scrubbed from error output.
- `config show`, `startup list/get/set`, and `admin nodes configuration` redact secrets by default; `--show-secrets` reveals them for that invocation only.
- Startup variables whose names look secret have both server and default values redacted, and the resolved `startup_command` is replaced with `[REDACTED]` unless `--show-secrets` is passed. The raw template (`raw_startup_command`, for example `...{{RCON_PASSWORD}}`) remains visible because it contains placeholders, not values.
- Secret-looking names include segments/keywords such as `PASSWORD`, `PASSWD`, `SECRET`, `TOKEN`, `API_KEY`, `PRIVATE_KEY`, `ACCESS_KEY`, `AUTH_KEY`, `CREDENTIAL`, `KEY`, `AUTH`, and `RCON`. Names ending in non-secret suffixes such as `_PORT`, `_HOST`, `_USER`, `_USERNAME`, `_NAME`, `_FILE`, `_PATH`, `_URL`, `_ID`, and `_TYPE` are not treated as secrets on their own.
- Two outputs intentionally reveal a secret once: `account api-keys create` prints the newly created Client token returned by the panel (it is not recoverable later), and `--show-secrets` explicitly reveals values as described above. Raw `api`/`admin api` responses are printed unmodified.
- Passwords for `account email` and `account password` are never accepted as flags; they are read from stdin.

### Cache

`servers list` and server resolution use a short-lived (5 minute) on-disk cache of the accessible server list under the cache directory (`PTEROCLI_CACHE_DIR`, otherwise `os.UserCacheDir()/pterocli`). The cache filename is a hash of the panel URL and Client token, so changing either starts a fresh cache; no token is stored in the cache. The cache contains only server metadata (identifiers, UUIDs, names, limits, status).

- `pterocli servers list --refresh` bypasses the cache and refetches.
- The administrator listing (`servers list --all`, and the resolution fallback below) is cached in a separate entry with the same lifetime and refresh rules.
- If resolution fails against cached data, the CLI refreshes once before reporting not found or ambiguous.
- Cache read/write failures are ignored for normal commands and reported as a warning by `doctor`.

---

## Production safety

### Fail-closed default

If no environment is configured, `pterocli` treats the profile as **production**. Development panels must be classified explicitly, for example:

```sh
pterocli config init --panel-url http://127.0.0.1:8080 --environment development
```

Classification is about the consequence of an action, not whether the hostname looks like production. A production-classified panel can still be inspected freely; every mutation is gated. `--environment development` and `PTEROCLI_ENVIRONMENT=development` cannot lower a stored production classification. A mixed panel that hosts verified development servers can explicitly allow them:

```sh
pterocli config set --development-server 'dev.*'
pterocli --environment development --server dev.practice-helm power restart --wait
```

The pattern matches only the explicit `--server` selector, and only server-scoped operations use the exception. A production server, an unmatched selector, a positional-only selector, and every `admin`/account mutation remain gated.

### Gate 1: production authorization

On a production-classified panel, every **mutating or executing** operation is refused before any HTTP request unless `--authorize-production` is passed for that invocation.

```sh
# Refused with exit code 5 and code production_authorization_required:
pterocli --server survival power restart

# Allowed only after the operator has obtained real authorization:
pterocli --server survival power restart --authorize-production --reason "INC-1234 approved by owner"
```

The refusal message explains the requirement explicitly:

> Obtain explicit user authorization for this specific action first, then re-run with `--authorize-production` (and `--yes` for destructive operations). A flag alone is not authorization.

`--authorize-production` is an explicit per-invocation assertion by the operator. It is not a stored setting, not a bypass, and not permission by itself. `--reason` is an optional free-form annotation accepted alongside it; it is not sent to the panel or stored by pterocli.

Read-only commands remain available on production without `--authorize-production`.

### Gate 2: destructive confirmation

Operations that delete data or may overwrite/restart/stop abruptly also require confirmation:

- Interactive terminal: the CLI prompts `Continue? [y/N]` on stderr; only `y` or `yes` proceeds.
- Non-interactive stdin (pipes, CI, agents): `--yes`/`-y` is required. Without it, the command fails before any HTTP request with `confirmation_required` (exit code `1`).
- In production, both gates apply for destructive operations: `--authorize-production` **and** confirmation/`--yes`.
- `--yes` never bypasses the production authorization gate.
- When content itself is piped to `files write` on stdin, pass `--yes` together with `--authorize-production` if needed. Without `--yes`, stdin is not consumed by a prompt; the write is refused with a clear hint.

Examples:

```sh
# Development: destructive confirmation still applies.
pterocli --environment development --yes --server survival power stop

# Production: both gates.
pterocli --environment production --authorize-production --yes --server survival power stop

# Production: production authorization alone is insufficient for a destructive action.
pterocli --environment production --authorize-production --server survival backups delete <uuid>
# -> confirmation_required, exit 1, no HTTP request
```

### Classification of operations

Read-only operations are allowed in every environment with no extra flags:

- `version`, `config *`, `auth *`, `doctor`
- `servers list/show/status/permissions`
- `console logs` (including `--follow`) and `console watch`/`tail`
- `files list/stat/cat/download`
- `backups list/show/download`
- `startup list/get`
- `schedules list/show` and `schedules tasks list`
- `databases list`, `network list`, `subusers list/show`
- `account show/activity/api-keys list/ssh-keys list`
- `admin` list/get/configuration/deployable commands
- raw `api` / `admin api` with `GET`, `HEAD`, or `OPTIONS`

Mutating or executing operations require `--authorize-production` on production (stars mark operations that also require destructive confirmation):

| Area | Mutating / executing operations | Destructive (also requires `--yes` or prompt) |
| --- | --- | --- |
| Power | `power start`, `power stop`, `power restart`, `power kill` | `power stop`, `power kill` |
| Servers | `servers rename`, `servers docker-image` | `servers reinstall` |
| Console | `console send` | — |
| Files | `write`, `edit`, `mkdir`, `rename`/`move`, `copy`, `delete`, `chmod`, `compress`, `decompress`, `pull`, `upload` | `write`, `edit`, `delete`, `decompress`, `pull`, `upload` |
| Backups | `create`, `toggle-lock`, `restore`, `delete` | `restore`, `delete` |
| Startup | `set` | — |
| Schedules | `create`, `update`, `delete`, `execute`, `tasks add/update/delete` | `delete`, `execute`, `tasks delete` |
| Databases | `create`, `rotate-password`, `delete` | `delete` |
| Network | `add`, `update`, `primary`, `delete` | `delete` |
| Subusers | `add`, `update`, `delete` | `delete` |
| Account | `api-keys create`, `api-keys delete`, `ssh-keys add`, `ssh-keys remove`, `email`, `password` | `api-keys delete`, `ssh-keys remove` |
| Raw API | non-`GET`/`HEAD`/`OPTIONS` methods | `DELETE` |
| Admin servers | `create`, `update`, `build`, `startup`, `suspend`, `unsuspend`, `reinstall`, `delete`, `databases create/reset-password/delete` | `reinstall`, `delete`, `databases delete` |
| Admin users | `create`, `update`, `delete` | `delete` |
| Admin nodes | `create`, `update`, `delete`, `allocations add/delete` | `delete`, `allocations delete` |
| Admin locations | `create`, `update`, `delete` | `delete` |

Notes:

- `files write` and `files edit` replace the whole file and are therefore treated as destructive (overwrite) even if the new content happens to match.
- `files rename`/`copy`/`compress` create or move entries without an overwrite behavior in Wings; they are gated by production authorization but not by `--yes`.
- `backups toggle-lock` toggles the lock using the panel endpoint; it is not destructive itself. Deleting a locked backup is refused with `backup_locked`; unlock it first.
- Console observation (`logs`, `watch`) is read-only and allowed on production. `console send` executes on the server and is treated as mutating/executing.

---

## Output formats, JSON, and exit codes

### Global flags

| Flag | Description |
| --- | --- |
| `--profile NAME` | Select profile (`PTEROCLI_PROFILE` fallback). |
| `--config PATH` | Config file path (`PTEROCLI_CONFIG` fallback). |
| `-s, --server SELECTOR` | Server identifier, UUID, or name. Also accepted positionally by commands documented with `[SERVER]`. |
| `--environment ENV` | Override classification: `development`/`dev`, `staging`, `production`/`prod`. |
| `-o, --output FORMAT` | `compact` (default human), `table` (human tables, same layout), or `json`. |
| `--json` | Shortcut for `-o json`. Conflicts with an explicit non-JSON `-o`. |
| `--show-secrets` | Reveal values normally redacted by `config show`, `startup *`, and `admin nodes configuration`. |
| `--authorize-production` | Explicit authorization assertion for mutating/executing operations on a production-classified panel. |
| `--reason TEXT` | Optional free-form annotation with `--authorize-production`; not sent to the panel or stored. |
| `-y, --yes` | Skip the destructive-operation confirmation prompt. Not a substitute for `--authorize-production`. |
| `-v, --version` | Print `pterocli version <version>`. |
| `-h, --help` | Help for any command; major commands include examples. |

### Human output

- Default `compact` output is concise: key/value lines for one object, aligned tables for lists and console output lines for logs.
- `-o table` uses the same aligned table renderer for human consumption.
- Resources nested as JSON (for example `admin nodes configuration` in human mode) are pretty-printed JSON.
- Binary downloads (`files download`, `backups download`) stream raw bytes to stdout by default (`--out -`). Use `--out FILE` to write locally. With `-o json`, `--out FILE` is required and a summary JSON object is printed after the download.
- `api`/`admin api` print the panel response body unmodified in human mode (empty 2xx responses print nothing).

### JSON output

`-o json` (or `--json`) writes one JSON value to **stdout** on success. Stderr is reserved for errors, human progress notes, and explicit warnings.

Common shapes:

- **Lists:** `{"items":[...],"count":N,"total":N,"truncated":false}`. `total` comes from panel pagination metadata when present. `truncated` is `true` when a limit or the bounded page maximum prevented fetching every available item.
- **Single resources:** the resource attributes, flattened into the CLI model. Examples: `servers show` returns server fields plus `is_server_owner` and `user_permissions`; `databases create`/`rotate-password` flatten the included password into `password`; `schedules show/list` flatten tasks into `"tasks":[...]`.
- **`files list`:** `{"directory":"/plugins","items":[...],"count":N}`.
- **`files cat`:** `{"path":"...","content":"...","bytes":N}` unless `--out` writes a local file.
- **`config show`:** effective profile fields with `client_token`/`app_token` set to `[REDACTED]` unless `--show-secrets`.
- **`auth status`:** `authenticated`, `panel_url`, `profile`, `environment`, token-configured booleans, and `account`.
- **`doctor`:** `healthy`, `version`, resolved configuration fields, and `checks:[{name,status,detail}]` with status `ok`, `warn`, or `fail`.
- **`startup list`:** `{"variables":[...],"startup_command":"[REDACTED]","raw_startup_command":"...","docker_images":{...}}` with secret-looking values masked unless `--show-secrets`.
- **`console send`:** see [Console semantics](#console-semantics) for the full result, including `lines`, `line_count`, `matched`, `matched_by`, `matched_lines`, `truncated`, `timed_out`, `best_effort`, `note`, `window`, `timeout`, `elapsed_ms`.
- **`console logs --follow` / `console watch`:** `{"server":"...","lines":[...],"count":N,"follow":true,"replay":bool,"duration":"30s","limit_reached":bool,"note":"..."}`.
- **Raw API with `-o json`:** valid JSON responses are printed unmodified; empty 2xx responses become `{"status":<code>}`; non-JSON bodies become `{"status":<code>,"body":"..."}`.

Example:

```sh
pterocli --server survival servers status -o json
```

```json
{"current_state":"running","is_suspended":false,"resources":{"memory_bytes":536870912,"cpu_absolute":12.5,"disk_bytes":2147483648,"network_rx_bytes":1024,"network_tx_bytes":2048,"uptime":3600000}}
```

### JSON errors

Errors are written to **stderr**. With `-o json`/`--json` they are one JSON object:

```json
{"error":{"code":"api_error","type":"api","message":"panel refused the request (HTTP 403): ...","status":403,"exit_code":1,"hint":"The key is valid but lacks permission for this action, or its IP allowlist rejected this address.","details":{"errors":[{"code":"...","status":"403","detail":"..."}]}}}
```

Fields:

| Field | Meaning |
| --- | --- |
| `code` | Stable machine code, for example `production_authorization_required`, `confirmation_required`, `missing_client_token`, `missing_app_token`, `server_ambiguous`, `server_not_found`, `api_error`, `usage_error`, `console_match_timeout`, `backup_locked`, `variable_read_only`, `doctor_failed`, `interrupted`. |
| `type` | Broad category: `usage`, `configuration`, `authorization`, `confirmation`, `ambiguous`, `not_found`, `api`, `console`, `capture`, `timeout`, `error`, `diagnostic`, `network`, `cancelled`. |
| `message` | Human-readable explanation. |
| `status` | Present for HTTP failures from the panel or Wings (for example 401, 403, 404, 409, 422, 429, 500, 502). |
| `exit_code` | Process exit code. |
| `hint` | Actionable guidance when available. |
| `details` | Code-specific structured data, for example `candidates:[{identifier,uuid,name}]` for ambiguity or panel `errors[]` for API failures. |

For `console send --match` failures, the captured result is still written to stdout (JSON when `-o json`), and the structured error is written to stderr; `details` contains the same result.

In human mode errors are concise:

```text
error: <message>
hint: <hint>
```

### Exit codes

| Code | Meaning |
| --- | --- |
| `0` | Success. Includes bounded `console watch`/`logs --follow` reaching their duration cleanly, and `console send` without `--match` finishing by timeout/window with captured output. |
| `1` | General or API failure: panel/Wings HTTP errors other than 404, network failures, `doctor` failures, `backup_locked`, `confirmation_required`/declined, wait timeouts, `backup_failed`, and other runtime errors. |
| `2` | Usage or configuration error: unknown command/flag, wrong argument count, invalid flag values, invalid environment, bad panel URL, missing Client/Application token, config parse/read/write errors, wrong raw API namespace. |
| `3` | Not found or ambiguous: server not found, ambiguous server selector, other missing resources resolved locally, and HTTP 404 responses from the panel/Wings (including unsupported legacy `admin nests` endpoints). |
| `4` | `console send --match` completed without any captured line matching the requested pattern(s). The result is still emitted; no automatic resend occurs. |
| `5` | Production authorization required: a mutating/executing operation was refused because the environment is `production` and `--authorize-production` was not passed. No HTTP request was made. |
| `130` | Interrupted by Ctrl-C/SIGINT. |

`--version` and `--help` exit `0`.

---

## Server selection, caching, and pagination

### Selecting a server

Commands documented as `[SERVER]` accept the server as a positional argument; `--server`/`-s` also works everywhere. If both are given and disagree, the command fails with exit code `2` before any HTTP request.

For `console send`, the server is selected only with `--server`, the profile's `default_server`, or the sole accessible server. Command text is never interpreted as a server selector.

Resolution order (case-insensitive):

1. Exact server `identifier` (including the panel's `server_identifier` when it differs).
2. Exact server UUID.
3. Exact server name.
4. Unique substring match across identifier, name, and UUID.

If multiple servers match at the winning tier, the command fails with `server_ambiguous` (exit `3`) and lists every candidate as `{identifier, uuid, name}` in both the message and JSON `details.candidates`. It never guesses.

If no selector is supplied, the CLI uses the profile's `default_server`; otherwise:

- exactly one accessible server → use it;
- no accessible servers → `server_not_found` (exit `3`);
- multiple accessible servers → `server_ambiguous` (exit `3`) listing the choices.

Administrator fallback: the default listing only contains servers the key's account owns or is a subuser of. When an explicit selector matches nothing there, the CLI retries against the administrator listing (`GET /api/client?type=admin-all`) and resolves in it with the same matching order. Member servers always win, and an ambiguous match (in either listing) is never retried or guessed. A non-administrator key gets an empty or rejected (HTTP 400/403/404/422) administrator listing and keeps the original `server_not_found` error; network, authentication and server failures are reported as such. Environment classification and production authorization apply to servers found this way exactly as to any other.

Client API paths use the resolved server's `identifier` (falling back to UUID). Admin commands use internal numeric IDs and never resolve server names automatically.

### Pagination

List endpoints that the panel paginates are fetched automatically with `per_page=100` and increasing `page`, up to a hard bound of 100 pages (10,000 items). Non-paginated endpoints (for example file listings, schedules, databases, allocations, account API keys) are fetched with a single request.

- If a `--limit` is applied (for example `account activity --limit 25`, or admin `--limit`), `truncated` is `true` when more items exist.
- If the page bound is reached before the last page, `truncated` is `true` and `total` still reflects the panel's total when provided.
- `account activity` defaults to `--limit 25`; use `--limit 0` to fetch all pages up to the bound.
- Admin list commands default to `--limit 0` (all pages up to the bound).

---

## Console semantics

### `console send COMMAND...`

`console send` (alias `exec`) opens a **fresh** Wings WebSocket, waits for `auth success`, sends exactly one `send command` event, and captures `console output` events observed after that send on that connection. It deliberately does not replay history; use `console logs` for context before sending if needed.

Capture ends at the earliest of:

1. A captured line matches any `--match` regex (patterns are repeatable; any-of).
2. `--window` (default `2s`) of silence after console output. The quiet timer starts when the first output line arrives and resets on each subsequent line.
3. `--max-lines` (default `200`) captured lines (`truncated:true`).
4. The overall `--timeout` (default `15s`, covering credential fetch, connect, auth, send and capture). If no output ever arrives, the command waits until this timeout; `timed_out:true`.

ANSI escape sequences are stripped by default; `--raw-ansi` preserves them.

Important caveats, also included in every result:

> Best-effort: Minecraft or other game console output cannot be correlated precisely to a command. Lines are only those observed on this WebSocket after the command was sent; unrelated output may be included and expected output may be missed. The command is never retried automatically.

- Lines that do not match are still captured and reported. Captured lines are not a guaranteed command response.
- The command is sent **once**. On timeout or WebSocket failure nothing is resent automatically.
- If `--match` is supplied and matching occurs, capture stops immediately at the first matching line. `matched:true`, `matched_by` is the first pattern that matched, and `matched_lines` contains the matching line(s) captured before stopping.
- If `--match` is supplied and no line matches before capture ends, the CLI still emits the full result (stdout in human mode lines plus note, or the JSON result), then returns `console_match_timeout` with exit code `4`. The error details include the result; the hint warns not to resend blindly.
- If `--match` is not supplied, `matched` is `null`; timeout/window completion is a successful capture (`exit 0`) with `timed_out` indicating whether the overall timeout was reached.
- If the WebSocket closes or auth/renewal fails before capture ends, the command exits `1`; the command may already have been sent, so inspect `console logs` before retrying. The connection is not re-established for `send` (to avoid ambiguous duplicate sends).

JSON result shape:

```json
{
  "server": "abc12345",
  "command": "list",
  "lines": ["Starting", "players online: 2"],
  "line_count": 2,
  "matched": true,
  "matched_by": "players online:\\s+\\d+",
  "matched_lines": ["players online: 2"],
  "truncated": false,
  "timed_out": false,
  "best_effort": true,
  "note": "Best-effort: ...",
  "window": "2s",
  "timeout": "15s",
  "elapsed_ms": 412
}
```

### `console logs` / `console history`

- `--lines N` fetches recent console lines from the panel's REST endpoint `GET /api/client/servers/{id}/logs?lines=N` (`N` is 1–100; 100 is the panel limit).
- `--filter REGEX` keeps only matching lines (applied to history and live lines).
- `--follow` additionally streams live console output until `--duration` (default `30s`) or `--max-lines` matching lines (0 = no line cap). History is fetched once over REST; the WebSocket is then opened without requesting replay. If the socket reconnects, live output resumes with bounded exponential backoff; output produced while disconnected may be missed (stated in the result `note`).
- `--raw-ansi` preserves escape sequences; otherwise they are stripped.
- Default human mode prints matching lines. With `-o json`, lines are collected and emitted once when the bounded follow ends.

### `console watch` / `console tail`

- Streams live output for `--duration` (default `30s`, must be positive).
- On each connection, by default sends `send logs` so Wings replays its recent console buffer; use `--no-replay` to disable. Replay can duplicate lines across reconnects.
- `--max-lines N` stops after N matching lines (0 = unlimited until duration).
- `--filter REGEX` filters output; ANSI is stripped unless `--raw-ansi`.
- The WebSocket client:
  - sends `Origin` equal to the panel origin (`scheme://host`);
  - authenticates with `{"event":"auth","args":["<token>"]}` and waits for `auth success` (bounded auth timeout);
  - serialises concurrent writes, bounds message size, and strips signed URLs/secrets from errors;
  - renews the token on `token expiring`, `token expired`, or `jwt error` by fetching fresh credentials from `GET /api/client/servers/{id}/websocket` and re-sending `auth` on the same socket, and also proactively every 8 minutes before the ~10-minute token lifetime;
  - reconnects after unexpected closes using bounded exponential backoff (250ms up to 5s), calling the replay hook again;
  - shuts down goroutines and the socket cleanly when the bounded duration or context ends.
- The first connection fails fast (auth errors, unreachable Wings); after a successful connection, reconnects continue until the duration ends.

Error and protocol events (`jwt error`, `daemon error`, `throttled`, `install output`, `status`, `stats`) are consumed safely. Output commands only treat `console output` as console lines.

---

## Command reference

Use `pterocli <command> --help` for the authoritative flag list. Safety labels: **R** = read-only (allowed everywhere), **M** = mutating/executing (needs `--authorize-production` on production), **D** = destructive (also needs `--yes` or prompt; M applies too).

### Top-level utilities

| Command | Purpose | Safety |
| --- | --- | --- |
| `version` | Print the CLI version (`-o json` gives `{"version":"..."}`). | R |
| `auth status` / `auth whoami` | Validate the Client token via `GET /account` and show the account. Never uses the Application token. | R |
| `doctor` | Diagnose config file, profile, environment, HTTPS, Client authentication, Application token presence, cache writability. Exit `1` if any check fails. | R |
| `api METHOD PATH` | Raw Client API request, relative to `/api/client` or prefixed with `/api/client`. Flags: `--data/-d JSON|@file|@-`, `--query/-q key=value` (repeatable). | R for GET/HEAD/OPTIONS; M otherwise; D for DELETE |
| `completion [shell]` | Standard Cobra shell completion generation. | R |

### `config`

| Command | Purpose |
| --- | --- |
| `config init` | Create the config file and a profile. Requires `--panel-url`. Flags: `--panel-url`, `--environment` (global), `--profile` (global), `--client-token[-stdin]`, `--app-token[-stdin]`, `--default-server`, `--development-server PATTERN` (repeatable), `--allow-http`, `--force`. |
| `config show` | Show the effective profile. Tokens show `[REDACTED]` unless `--show-secrets`. |
| `config set` | Modify the selected profile. Flags: `--panel-url`, `--client-token[-stdin]`, `--clear-client-token`, `--app-token[-stdin]`, `--clear-app-token`, `--default-server`, `--development-server PATTERN` (repeatable, replaces the list), `--clear-development-servers`, `--allow-http`, plus global `--profile`/`--environment`. At least one change is required. |
| `config profiles list` | List profiles with default marker, panel URL, environment, and token-configured flags. Never shows tokens. Alias: `config profile list`. |
| `config profiles use NAME` | Set `default_profile`. |

### Servers and power

| Command | Purpose | Safety |
| --- | --- | --- |
| `servers list [--refresh] [--all]` | List accessible servers. `--all` lists every panel server (`GET /api/client?type=admin-all`, administrator keys only). Alias: `ls`. | R |
| `servers show [SERVER]` | Server details, limits, SFTP details, ownership, effective `user_permissions`. | R |
| `servers status [SERVER]` | Live state and resource usage (`current_state`, memory, CPU, disk, network, uptime). Aliases: `resources`, `stats`. | R |
| `servers permissions` | List the panel's subuser permission catalog from `/api/client/permissions`. | R |
| `servers rename NAME [SERVER]` | Rename a server (`POST /settings/rename`). | M |
| `servers docker-image IMAGE [SERVER]` | Change the allowed Docker image (`PUT /settings/docker-image`). | M |
| `servers reinstall [SERVER]` | Queue an egg reinstall (`POST /settings/reinstall`). | D |
| `power start [SERVER]` | Start (`POST /power {"signal":"start"}`). | M |
| `power stop [SERVER]` | Graceful stop. | D |
| `power restart [SERVER]` | Restart. | M |
| `power kill [SERVER]` | Immediate kill. | D |

Power flags: `--wait` waits for the expected state via resources polling; `--timeout` defaults to `5m`. Expected states: `start`/`restart` → `running`; `stop`/`kill` → `offline`. Restart waits until a non-running state is observed and then `running`; as with any polling, an extremely fast transition could be missed and end in `wait_timeout` even though the signal was accepted. The error hint says to inspect status rather than blindly resend.

### Console

| Command | Purpose | Safety |
| --- | --- | --- |
| `console send COMMAND... [flags]` | Send one command on a fresh WebSocket and capture best-effort output. Aliases: `exec`. Flags: `--window` (2s), `--timeout` (15s), `--max-lines` (200), `--match REGEX` (repeatable), `--raw-ansi`. Server via `--server`, `default_server`, or sole server only. | M |
| `console logs [SERVER]` | Recent output from REST; `--lines/-n` (default 100, max 100), `--filter REGEX`, `--follow`, `--duration` (30s), `--max-lines` (0 = unlimited), `--raw-ansi`. Alias: `history`. | R |
| `console watch [SERVER]` | Live output with reconnect/renewal; `--duration` (30s), `--max-lines` (0 = unlimited), `--filter REGEX`, `--no-replay`, `--raw-ansi`. Alias: `tail`. | R |

See [Console semantics](#console-semantics) for exact behavior, exit code `4`, and caveats.

### Files

All remote paths must be absolute (`/...`). Mutating file commands require production authorization; overwrite/extract/upload/pull/delete operations also require `--yes`/prompt. Complex commands (multi-path or remote-path flags) select the server with `--server`/profile default/sole server rather than a positional `[SERVER]`.

| Command | Purpose | Safety |
| --- | --- | --- |
| `files list [PATH]` | List a remote directory (default `/`). Alias: `ls`. | R |
| `files stat PATH [SERVER]` | Metadata for one remote entry (uses a directory listing). | R |
| `files cat PATH [SERVER]` | Read text contents via the panel (`--out FILE` writes locally). Aliases: `read`. Raw text by default; structured when `-o json`. | R |
| `files download PATH [SERVER] --out FILE` | Stream binary data from a short-lived signed Wings URL. `--out -` (default) is stdout; `--out FILE` writes atomically. `--timeout` (30m). With `-o json`, `--out FILE` is required and a summary prints. | R |
| `files write PATH [SERVER]` | Replace the entire file with raw body from `--content`, `--from FILE` (`-` = stdin), or stdin when neither is given. No append mode. | D |
| `files edit PATH [SERVER]` | Read-modify-write text using repeated paired `--replace OLD --with NEW` literal replacements (all occurrences, in order). Not atomic against concurrent writers. | D |
| `files mkdir PATH [SERVER]` | Create a directory (Wings creates missing parents). | M |
| `files rename OLD NEW` | Rename or move; aliases `mv`, `move`. Server via `--server`. | M |
| `files copy PATH [SERVER]` | Ask Wings to copy a regular file next to itself. Wings picks the name: `file.txt` → `file copy.txt`, then `file copy 2.txt`, etc. Directories are not supported by this endpoint. | M |
| `files delete PATH...` | Delete files/directories; alias `rm`. Server via `--server`. | D |
| `files chmod MODE PATH...` | Set octal POSIX mode (`644`, `0644`, `755`, …). Server via `--server`. | M |
| `files compress PATH...` | Create a tar.gz archive (Wings chooses the archive name). Server via `--server`. Prints the returned archive object. | M |
| `files decompress ARCHIVE [SERVER]` | Extract an archive into its directory; may overwrite existing files. Alias: `extract`. | D |
| `files pull URL [PATH]` | Ask Wings to download an HTTP(S) URL. Without `PATH`, destination is `/`; with `PATH`, destination is that absolute file path (`directory` + `filename`). `--foreground` asks Wings to finish before responding, but the panel endpoint still returns no content. Server via `--server`. | D |
| `files upload LOCAL... --remote REMOTE` | One multipart request to a signed Wings URL. Field name is `files`; `directory` is added to the signed URL query while preserving its token. With one local file, `--remote` is the destination file path unless it ends in `/`; with multiple files it is the destination directory and each file keeps its local basename. `--timeout` (30m). | D |

Upload details:

- Local files are opened and streamed; only regular files are accepted.
- Local file names are sent as the multipart filenames, so destination names are determined as described above.
- The panel `Authorization` header is never sent to the signed Wings URL.
- Signed URL scheme is validated (HTTPS, loopback HTTP, or `allow_http` in a non-production environment).

### Backups

| Command | Purpose | Safety |
| --- | --- | --- |
| `backups list [SERVER]` | Auto-paginated backup list. Alias: `ls`. | R |
| `backups show UUID [SERVER]` | One backup. Aliases: `view`, `get`. | R |
| `backups create [SERVER]` | Start a backup. `--name NAME`, `--ignore PATH` (repeatable; sent newline-separated in the 2.0 `ignored` field), `--locked`, `--wait`, `--timeout` (default 30m with `--wait`). | M |
| `backups toggle-lock UUID [SERVER]` | Toggle lock via `POST /backups/{uuid}/lock`; aliases `lock`, `unlock` (both toggle). | M |
| `backups restore UUID [SERVER]` | Restore a completed backup (`{"truncate":bool}`). `--truncate` warns that all current server files are deleted first. | D |
| `backups delete UUID [SERVER]` | Delete backup record and archive. Refuses locally with `backup_locked` if the backup is locked. | D |
| `backups download UUID [SERVER] --out FILE` | Download archive from a signed storage URL. `--out -` default; `--timeout` (30m). With `-o json`, `--out FILE` is required. | R |

`backups create --wait` polls the backup resource until `completed_at` is set. Success returns the completed backup; a completed-but-unsuccessful backup returns `backup_failed`; exceeding `--timeout` returns `backup_wait_timeout` with a hint that the backup may still finish.

### Startup

| Command | Purpose | Safety |
| --- | --- | --- |
| `startup list [SERVER]` | Startup variables, resolved startup command, raw template, Docker images. Aliases: `ls`, `variables`. | R |
| `startup get ENV_KEY [SERVER]` | One variable by ENV key (or display name if unique). Alias: `show`. | R |
| `startup set ENV_KEY VALUE [SERVER]` | Update an editable variable (`PUT /startup/variable` with `{"key": ENV_KEY, "value": VALUE}`). Fetches current variables first to resolve the canonical ENV key and refuse read-only variables locally. | M |

Redaction: secret-looking variables and the resolved `startup_command` are `[REDACTED]` unless `--show-secrets` is passed. The raw template remains visible.

### Schedules

| Command | Purpose | Safety |
| --- | --- | --- |
| `schedules list [SERVER]` | Schedules with tasks and next-run time. Alias: `ls`. | R |
| `schedules show ID [SERVER]` | One schedule and tasks. Aliases: `view`, `get`. | R |
| `schedules create [SERVER]` | `--name NAME --cron "min hour day-of-month month day-of-week"` required; `--active`, `--only-when-online` optional. Schedules default inactive, matching the panel. | M |
| `schedules update ID [SERVER]` | Overlay changed `--name`, `--cron`, `--active`, `--only-when-online` on the current schedule and send the full update. At least one change required. | M |
| `schedules delete ID [SERVER]` | Delete a schedule and its tasks. Alias: `rm`. | D |
| `schedules execute ID [SERVER]` | Run immediately regardless of active state; aliases `run`, `trigger`. | D |
| `schedules tasks list SCHEDULE [SERVER]` | List tasks. | R |
| `schedules tasks add SCHEDULE [SERVER]` | `--action power|command|backup` (required), `--payload` (power action or command; required for power/command), `--time-offset` seconds 0–900 (default 0), `--sequence-id` (positive, optional), `--continue-on-failure`. | M |
| `schedules tasks update SCHEDULE TASK [SERVER]` | Overlay changed task flags on the current task and send the full task payload. | M |
| `schedules tasks delete SCHEDULE TASK [SERVER]` | Delete one task; alias `rm`. | D |

### Databases, network, subusers

| Command | Purpose | Safety |
| --- | --- | --- |
| `databases list [SERVER]` | List server databases. `--passwords` requests and displays passwords. Alias: `ls`; parent alias `db`. | R |
| `databases create NAME [SERVER]` | Create database (`--remote` default `%`) and print returned credentials. The panel adds its `s<server>_` prefix. | M |
| `databases rotate-password ID [SERVER]` | Rotate and print new credentials. Alias: `rotate`. | M |
| `databases delete ID [SERVER]` | Delete database and data. Alias: `rm`. | D |
| `network list [SERVER]` | List allocations. Alias: `ls`; parent alias `allocations`. | R |
| `network add [SERVER]` | Assign the next available allocation. Alias: `assign`. | M |
| `network update ID [SERVER] --notes TEXT` | Update notes (`--notes ""` clears). | M |
| `network primary ID [SERVER]` | Set primary allocation. Alias: `set-primary`. | M |
| `network delete ID [SERVER]` | Remove a non-primary allocation. Alias: `rm`. | D |
| `subusers list [SERVER]` | List subusers. Alias: `ls`. | R |
| `subusers show TARGET [SERVER]` | Show by email, username, or numeric user ID. Aliases: `view`, `get`. | R |
| `subusers add EMAIL [SERVER] --permissions LIST` | Add subuser. `--permissions` accepts comma-separated and/or repeated values. | M |
| `subusers update TARGET [SERVER] --permissions LIST` | Replace permissions (`--permissions ""` removes all). | M |
| `subusers delete TARGET [SERVER]` | Remove subuser and revoke SFTP access. Alias: `rm`. | D |

### Account

| Command | Purpose | Safety |
| --- | --- | --- |
| `account show` | Authenticated account. Aliases: `whoami`, `info`. | R |
| `account activity` | Paginated account activity. `--limit` (default 25; 0 = all bounded pages), `--event`, `--user-id`, `--sort` (default `-timestamp`). | R |
| `account api-keys list` | List Client API keys; never returns secret tokens. Aliases parent: `apikeys`, `keys`; command alias `ls`. | R |
| `account api-keys create DESCRIPTION` | Create an account API key. `--allowed-ip IP|CIDR` repeatable. The secret token is returned once in the output; in human mode it is printed to stdout with a warning on stderr. | M |
| `account api-keys delete IDENTIFIER` | Delete a key; alias `rm`. | D |
| `account ssh-keys list` | List SSH public keys. Parent alias: `sshkeys`; command alias `ls`. | R |
| `account ssh-keys add NAME` | Add a key from `--key-file PATH`, `--public-key TEXT`, or stdin. | M |
| `account ssh-keys remove FINGERPRINT` | Remove a key; aliases `rm`, `delete`. | D |
| `account email NEW_EMAIL --password-stdin` | Change email; reads the current password as one stdin line. | M |
| `account password --password-stdin` | Change password; reads three stdin lines: current, new, confirmation. | M |

### Admin (Application API)

Every command in this section uses only `PTEROCLI_APP_TOKEN`/`PTERO_API_KEY` or the profile's `app_token`. Missing Application keys are refused with `missing_app_token` before any HTTP call. Numeric IDs are internal panel IDs. List commands auto-paginate and accept `--filter key=value` (repeatable), `--include`, and `--limit`.

#### Admin servers

| Command | Purpose | Safety |
| --- | --- | --- |
| `admin servers list` | List all servers. Alias: `ls`. | R |
| `admin servers get ID` | Get one server. Alias: `show`. | R |
| `admin servers create` | Create a server. Required flags: `--name --user --egg --docker-image --startup --memory --swap --disk --io --cpu`, plus either `--allocation` (with optional `--add-allocation`) or deployment flags (`--deploy-location`, `--deploy-port`, `--deploy-dedicated-ip`, `--deploy-tag`). Optional: `--env KEY=VALUE` (repeatable), `--threads`, `--description`, `--external-id`, `--skip-scripts`, `--oom-disabled`, `--start-on-completion`, `--feature-databases`, `--feature-allocations`, `--feature-backups`. | M |
| `admin servers update ID` | Overlay changed `--name`, `--user`, `--description`, `--external-id` on current details and send the full details update. | M |
| `admin servers build ID` | Overlay changed build flags on current build and send the complete payload. Flags: `--allocation`, `--oom-disabled`, `--memory`, `--swap`, `--disk`, `--io`, `--cpu`, `--threads`, `--add-allocation`, `--remove-allocation`, `--feature-databases`, `--feature-allocations`, `--feature-backups`. | M |
| `admin servers startup ID` | Overlay changed `--startup`, `--image`, `--egg`, `--env KEY=VALUE` (repeatable, merges into current environment), `--skip-scripts` on current startup and send the complete payload. | M |
| `admin servers suspend ID` | Suspend server. | M |
| `admin servers unsuspend ID` | Unsuspend server. | M |
| `admin servers reinstall ID` | Queue reinstall. | D |
| `admin servers delete ID [--force]` | Delete server. `--force` calls `/servers/{id}/force`, bypassing recoverable Wings/database-host deletion failures. Alias: `rm`. | D |
| `admin servers databases list SERVER_ID [--include password,host]` | List server databases. Alias: `ls`. | R |
| `admin servers databases get SERVER_ID DATABASE_ID [--include ...]` | Show a server database. | R |
| `admin servers databases create SERVER_ID --database NAME --remote PATTERN --host HOST_ID` | Create database (`--remote` default `%`). | M |
| `admin servers databases reset-password SERVER_ID DATABASE_ID` | Reset database password. Aliases: `rotate-password`, `rotate`. | M |
| `admin servers databases delete SERVER_ID DATABASE_ID` | Delete database. Alias: `rm`. | D |

#### Admin users

| Command | Purpose | Safety |
| --- | --- | --- |
| `admin users list` | List users. Alias: `ls`. | R |
| `admin users get ID` | Show user. Alias: `show`. | R |
| `admin users external EXTERNAL_ID` | Look up user by external ID. | R |
| `admin users create` | Create user. Required: `--email --username --first-name --last-name`. Optional: `--password-stdin` (one line; otherwise panel generates a password), `--root-admin`, `--language`, `--external-id`. | M |
| `admin users update ID` | Overlay changed flags on current user. Flags: `--email`, `--username`, `--first-name`, `--last-name`, `--password-stdin`, `--root-admin`, `--language`, `--external-id`. | M |
| `admin users delete ID` | Delete user. Alias: `rm`. | D |

#### Admin nodes and allocations

| Command | Purpose | Safety |
| --- | --- | --- |
| `admin nodes list` | List nodes. Alias: `ls`. | R |
| `admin nodes get ID` | Show node. Alias: `show`. | R |
| `admin nodes create` | Create node. Required: `--name --location-id --fqdn --scheme --memory --memory-overallocate --disk --disk-overallocate --daemon-listen --daemon-sftp`. Optional: `--description`, `--daemon-base`, `--upload-size`, `--public`, `--behind-proxy`, `--maintenance-mode`. | M |
| `admin nodes update ID` | Overlay changed node flags on current settings and send the full update. Extra: `--reset-secret` rotates the daemon secret. | M |
| `admin nodes delete ID` | Delete node. Alias: `rm`. | D |
| `admin nodes configuration ID` | Print the Wings configuration payload. `token` is `[REDACTED]` unless `--show-secrets`. | R |
| `admin nodes deployable --memory N --disk N [--location-id ID...] [--tag TAG...] [--egg ID]` | List nodes satisfying deployment constraints (memory/disk zero allowed). | R |
| `admin nodes allocations list NODE_ID` | List node allocations (filters include `ip`, `port`, `ip_alias`, `server_id`; empty `server_id` selects unassigned). Alias: `ls`. | R |
| `admin nodes allocations add NODE_ID --ip IP --port PORT... [--alias NAME]` | Create allocation port(s)/ranges/mappings. | M |
| `admin nodes allocations delete NODE_ID ALLOCATION_ID` | Delete an allocation. Alias: `rm`. | D |

#### Admin locations

| Command | Purpose | Safety |
| --- | --- | --- |
| `admin locations list` | List locations. Alias: `ls`. | R |
| `admin locations get ID` | Show a location. Alias: `show`. | R |
| `admin locations create --short SHORT [--long TEXT]` | Create location. | M |
| `admin locations update ID [--short SHORT] [--long TEXT]` | Overlay changed fields on current location. | M |
| `admin locations delete ID` | Delete location. Alias: `rm`. | D |

#### Admin tags, eggs, and legacy nests

| Command | Purpose | Safety |
| --- | --- | --- |
| `admin tags list` | List tags (Pterodactyl 2.0 replacement for nests). Alias: `ls`. | R |
| `admin tags get ID` | Show a tag (`--include eggs,nodes` optional). Alias: `show`. | R |
| `admin eggs list [--tag SLUG] [--nest ID]` | List eggs. `--tag` uses the 2.0 `filter[tag]` filter. `--nest` calls legacy `/nests/{id}/eggs`; on a 404 the hint explains that Pterodactyl 2.0 removed nests and suggests `admin tags`/`--tag`. Alias: `ls`. | R |
| `admin eggs get ID` | Show an egg (`--include variables,config,script,tags,servers`). Alias: `show`. | R |
| `admin nests list` | Compatibility call to `/api/application/nests`. A 404 includes a hint that the panel may not support legacy nests and points to `admin tags`. Alias: `ls`. | R |
| `admin nests get ID` | Compatibility call to `/api/application/nests/{id}` with the same 404 hint. Alias: `show`. | R |

#### Admin raw API

`pterocli admin api METHOD PATH [--data/-d ...] [--query/-q ...]` is the Application-only raw escape hatch. PATH is relative to `/api/application` or begins with `/api/application`; Client paths are refused with `wrong_api_namespace`. Same safety rules as `pterocli api`: read methods are read-only, non-read methods require production authorization on production, and `DELETE` also requires destructive confirmation.

---

## Examples

All examples use `panel.example.com` and placeholder server names.

### Profiles for production and development

```sh
# Production profile with both keys (both read from stdin, never argv).
pterocli config init --panel-url https://panel.example.com --environment production --profile production
printf '%s\n%s\n' "$CLIENT_KEY" "$APP_KEY" | \
  pterocli config set --profile production --client-token-stdin --app-token-stdin

# Local development profile.
pterocli config set --profile development \
  --panel-url http://127.0.0.1:8080 --environment development --allow-http

pterocli config profiles list
pterocli config profiles use development
```

Or use environment variables without any config file:

```sh
export PTEROCLI_PANEL_URL="https://panel.example.com"
export PTEROCLI_CLIENT_TOKEN="ptlc_..."
export PTEROCLI_ENVIRONMENT="production"
pterocli servers list
```

### Inspect and resolve servers

```sh
pterocli servers list
pterocli servers list -o json
pterocli servers list --all   # every panel server (administrator Client keys)
pterocli --server survival servers show
pterocli servers show abc12345 -o json
pterocli servers status survival
```

Ambiguous selector (exits `3`, no request to a server endpoint):

```sh
pterocli --server surv servers show -o json
# stderr error.code = server_ambiguous
# stderr error.details.candidates = [{identifier, uuid, name}, ...]
```

### Console

```sh
# Recent output, filtered and bounded.
pterocli --server survival console logs --lines 100 --filter 'ERROR|WARN'

# Follow live output for 60 seconds.
pterocli --server survival console logs --follow --duration 60s

# Watch with reconnect, no replay, stop after 20 matching lines.
pterocli --server survival console watch --duration 5m --max-lines 20 --no-replay --filter 'joined|left'

# Send a command and wait for a matching line.
pterocli --server survival console send list --match 'players online' --timeout 10s -o json

# Exit code 4 if nothing matches; stdout still contains the captured result.
pterocli --server survival console send list --match 'never appears' --window 2s --timeout 10s -o json
```

In production, sending a command needs explicit authorization:

```sh
pterocli --server survival --authorize-production console send say "Backup starting"
```

### Files

```sh
# Browse and read.
pterocli --server survival files list /plugins
pterocli --server survival files cat /server.properties

# Read-modify-write a text file (all occurrences), with confirmation.
pterocli --server survival files edit /server.properties \
  --replace 'difficulty=normal' --with 'difficulty=hard' --yes

# Write raw content (replaces the whole file).
pterocli --server survival files write /motd.txt --content 'Welcome!' --yes
printf 'line one\nline two\n' | pterocli --server survival files write /notes.txt --yes

# Binary-safe download/upload.
pterocli --server survival files download /world/region/r.0.0.mca --out ./r.0.0.mca
pterocli --server survival files upload ./config.yml --remote /plugins/MyPlugin/config.yml --yes
pterocli --server survival files upload ./a.jar ./b.jar --remote /plugins --yes

# Archives and remote pulls.
pterocli --server survival files compress /plugins /server.properties
pterocli --server survival files decompress /plugins.tar.gz --yes
pterocli --server survival files pull https://downloads.example.com/paper.jar /paper.jar --yes

# Create, rename, copy, chmod, delete.
pterocli --server survival files mkdir /plugins/NewPlugin
pterocli --server survival files copy /server.properties
pterocli --server survival files chmod 644 /server.properties
pterocli --server survival files delete /old-archive.tar.gz --yes
```

### Backups

```sh
pterocli --server survival backups list -o json
pterocli --server survival backups create --name "Before upgrade" --ignore logs/ --ignore cache/ --locked --wait --timeout 20m
pterocli --server survival backups show <uuid>
pterocli --server survival backups download <uuid> --out ./backup.tar.gz
pterocli --server survival backups toggle-lock <uuid>
pterocli --server survival backups restore <uuid> --truncate --yes
pterocli --server survival backups toggle-lock <uuid>   # unlock first
pterocli --server survival backups delete <uuid> --yes
```

### Startup variables

```sh
pterocli --server survival startup list
pterocli --server survival startup get SERVER_JARFILE -o json
pterocli --server survival startup set SERVER_JARFILE paper.jar
pterocli --server survival startup list --show-secrets -o json
```

### Schedules

```sh
pterocli --server survival schedules list
pterocli --server survival schedules create --name "Daily restart" --cron "0 4 * * *" --active
pterocli --server survival schedules tasks add 5 --action command --payload "say Restarting soon" --time-offset 30
pterocli --server survival schedules tasks add 5 --action power --payload restart --time-offset 60
pterocli --server survival schedules show 5
pterocli --server survival schedules execute 5 --yes
pterocli --server survival schedules update 5 --active=false
```

### Databases, network, subusers

```sh
pterocli --server survival databases list
pterocli --server survival databases create mydb --remote % -o json
pterocli --server survival databases rotate-password <id> -o json
pterocli --server survival databases delete <id> --yes

pterocli --server survival network list
pterocli --server survival network add
pterocli --server survival network update 42 --notes "Primary game port"
pterocli --server survival network primary 42
pterocli --server survival network delete 43 --yes

pterocli --server survival subusers list
pterocli --server survival subusers add friend@example.com --permissions control.console,file.read,file.write
pterocli --server survival subusers update friend@example.com --permissions websocket.connect,control.console
pterocli --server survival subusers delete friend@example.com --yes
```

### Account

```sh
pterocli account show
pterocli account activity --limit 25 --event server:power
pterocli account api-keys list
pterocli account api-keys create "Automation" --allowed-ip 203.0.113.10 -o json
pterocli account api-keys delete <identifier> --yes

pterocli account ssh-keys list
pterocli account ssh-keys add laptop --key-file ~/.ssh/id_ed25519.pub
pterocli account ssh-keys remove SHA256:...
```

### Raw API escape hatches

```sh
# Client API endpoint not wrapped by a command.
pterocli api GET /servers/abc12345
pterocli api GET '/servers?filter[name]=survival&per_page=10' -o json
pterocli api POST /servers/abc12345/command --data '{"command":"say hi"}' --authorize-production

# Application API endpoint.
pterocli admin api GET /servers --query 'filter[name]=survival' -o json
pterocli admin api GET /nodes/1/configuration -o json
```

`--data @file.json` reads the JSON body from a local file; `--data @-` reads it from stdin. Bodies are validated as JSON before sending.

### Administration

```sh
pterocli admin servers list
pterocli admin servers get 10 --include user,node,allocations
pterocli admin servers build 10 --memory 8192 --add-allocation 5
pterocli admin servers startup 10 --env SERVER_JARFILE=paper.jar --image ghcr.io/pterodactyl/yolks:java_21
pterocli admin servers suspend 10
pterocli admin servers unsuspend 10
pterocli admin servers delete 10 --yes

pterocli admin users list --filter 'email=friend@example.com'
pterocli admin users create --email friend@example.com --username friend \
  --first-name Friend --last-name User --password-stdin < password.txt
pterocli admin users update 12 --root-admin=false

pterocli admin nodes list
pterocli admin nodes configuration 1 -o json
pterocli admin nodes deployable --memory 4096 --disk 20480 --location-id 1
pterocli admin nodes allocations list 1 --filter 'server_id='

pterocli admin locations list
pterocli admin tags list
pterocli admin eggs list --tag minecraft
pterocli admin eggs list --nest 1   # legacy panels; 2.0 returns a hint to use tags
```

Production administration requires the same gates:

```sh
pterocli admin servers suspend 10 --authorize-production --reason "Owner requested suspension; ticket 123"
pterocli admin servers delete 10 --authorize-production --yes
```

---

## Troubleshooting

| Symptom / error code | What to check |
| --- | --- |
| `missing_client_token` (exit 2) | Create a Client API key at `<panel>/account/api`; set `PTEROCLI_CLIENT_TOKEN`/`PTERO_TOKEN` or save it with `pterocli config set --client-token-stdin`. |
| `missing_app_token` (exit 2) | Admin commands need a separate Application API key from `<panel>/admin/api`; set `PTEROCLI_APP_TOKEN`/`PTERO_API_KEY`. Do not put the Client key here. |
| `profile_not_found` (exit 2) | The requested profile does not exist. Run `pterocli config profiles list`. |
| `production_authorization_required` (exit 5) | The panel is classified as production. Confirm real user authorization, then pass `--authorize-production` for this invocation. For destructive commands also pass `--yes` or confirm interactively. |
| `insecure_panel_url` / `insecure_signed_url` (exit 2) | Use HTTPS. For trusted non-loopback development HTTP, classify the environment as `development`/`staging` and set `allow_http`; production non-loopback HTTP is always refused. |
| `server_ambiguous` (exit 3) | Use the exact identifier, UUID, or full name from `details.candidates`, or `pterocli servers list`. |
| `api_error` with status 401 | The key was rejected. Confirm it is the right API's key, has not been revoked, and has not expired. Client keys: `/account/api`; Application keys: `/admin/api`. |
| `api_error` with status 403 | The key lacks permission, the server is not accessible to that user, or the key's IP allowlist rejected this machine. |
| `api_error` with status 404 | The resource does not exist, the key cannot see it, or the endpoint is not supported by this panel. For `admin nests`, use `admin tags` on Pterodactyl 2.0. |
| `api_error` with status 409 | The resource is in a conflicting state (for example a transfer in progress or no disk space). Check the current state before retrying. |
| `api_error` with status 429 | Rate limited. Wait before retrying and avoid blind retries of mutations. |
| `api_error` with status 5xx | Panel or Wings failure. Check the panel logs and server state; the operation may or may not have completed. |
| `console_match_timeout` (exit 4) | The command was sent once but no captured line matched `--match`. Read the captured lines/result or `console logs`; do not blindly resend. Adjust `--window`, `--timeout`, or the regex. |
| `backup_locked` (exit 1) | Unlock the backup with `pterocli backups toggle-lock UUID` before deleting. |
| `confirmation_required` (exit 1) | Non-interactive destructive operation without `--yes`. Review the action and pass `--yes`; on production also obtain authorization and pass `--authorize-production`. |
| `websocket_auth_failed` / `websocket_error` | Check that the server is running/accessible through Wings, that the Client key has `websocket.connect` (and console permissions), and that Wings' panel URL matches the panel origin. |

Run `pterocli doctor` first when something is misconfigured; it validates the selected profile, environment, HTTPS, Client authentication, Application token presence, and cache path without exposing secrets.

---

## Development and testing

Layout:

```text
cli/
├── VERSION                    # single CLI version source
├── cmd/pterocli/main.go       # var version = "dev"; injected with -ldflags -X main.version=...
├── internal/
│   ├── api/                   # REST client, models, pagination, signed file/backup helpers, API errors
│   ├── cli/                   # Cobra tree, config/auth/doctor, command groups, admin namespace, safety gates
│   ├── config/                # profiles, env precedence, URL/environment validation, 0600 atomic save
│   ├── console/               # Wings WebSocket session, token renewal, reconnect watcher
│   └── output/                # structured errors, exit codes, JSON/human renderer, redaction
└── README.md
```

Checks:

```sh
cd cli
gofmt -l .          # should print nothing
go vet ./...
go test ./...
go build ./cmd/pterocli
```

Tests are fully offline: they use `httptest` servers and local WebSocket test servers. No panel, Wings node, or external network is contacted. Coverage includes config/env precedence, redaction, error mapping/exit codes, API request paths/bodies/pagination, multipart upload contract, signed downloads, WebSocket auth/token renewal/replay/reconnect, console capture semantics, production gating before HTTP, confirmation requirements, server resolution/ambiguity/cache, startup redaction, raw API namespace checks, and admin safety.
