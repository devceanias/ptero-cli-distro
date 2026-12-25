#!/bin/sh
# Install pterocli from the public distribution repository.
#
# Environment variables:
#   PTEROCLI_VERSION      Release version without the leading "v" (default: latest)
#   PTEROCLI_INSTALL_DIR  Installation directory (default: $HOME/.local/bin)
#   PTEROCLI_REPOSITORY   owner/repository (default: devceanias/ptero-cli-distro)
set -eu

REPOSITORY="${PTEROCLI_REPOSITORY:-devceanias/ptero-cli-distro}"
INSTALL_DIR="${PTEROCLI_INSTALL_DIR:-$HOME/.local/bin}"

fail() {
    printf 'error: %s\n' "$*" >&2
    exit 1
}

command -v curl >/dev/null 2>&1 || fail "curl is required"
command -v tar >/dev/null 2>&1 || fail "tar is required"

os="$(uname -s)"
case "$os" in
    Linux) os="linux" ;;
    Darwin) os="darwin" ;;
    *) fail "unsupported operating system: $os (use install.ps1 on Windows)" ;;
esac

machine="$(uname -m)"
case "$machine" in
    x86_64|amd64) arch="amd64" ;;
    aarch64|arm64) arch="arm64" ;;
    *) fail "unsupported architecture: $machine" ;;
esac

if [ -n "${PTEROCLI_VERSION:-}" ]; then
    version="${PTEROCLI_VERSION#v}"
else
    latest="$(curl -fsSL "https://api.github.com/repos/$REPOSITORY/releases/latest")" ||
        fail "could not determine the latest release"
    version="$(printf '%s\n' "$latest" | sed -n 's/.*"tag_name"[[:space:]]*:[[:space:]]*"v\{0,1\}\([^"]*\)".*/\1/p' | head -n 1)"
    [ -n "$version" ] || fail "could not parse the latest release version"
fi

asset="pterocli_${version}_${os}_${arch}.tar.gz"
base_url="https://github.com/$REPOSITORY/releases/download/v${version}"
checksum_file="SHA256SUMS"

tmp="$(mktemp -d)"
cleanup() { rm -rf "$tmp"; }
trap cleanup EXIT HUP INT TERM

printf 'Downloading pterocli %s (%s/%s)...\n' "$version" "$os" "$arch"
curl -fsSL "$base_url/$asset" -o "$tmp/$asset" || fail "failed to download $asset"
curl -fsSL "$base_url/$checksum_file" -o "$tmp/$checksum_file" || fail "failed to download $checksum_file"

expected="$(awk -v name="$asset" '$2 == name || $2 == "*" name { print $1; exit }' "$tmp/$checksum_file")"
[ -n "$expected" ] || fail "$asset is not listed in $checksum_file"

if command -v sha256sum >/dev/null 2>&1; then
    actual="$(sha256sum "$tmp/$asset" | awk '{ print $1 }')"
elif command -v shasum >/dev/null 2>&1; then
    actual="$(shasum -a 256 "$tmp/$asset" | awk '{ print $1 }')"
else
    fail "sha256sum or shasum is required to verify the download"
fi

[ "$(printf '%s' "$expected" | tr 'A-F' 'a-f')" = "$(printf '%s' "$actual" | tr 'A-F' 'a-f')" ] ||
    fail "checksum mismatch for $asset"

tar -xzf "$tmp/$asset" -C "$tmp" || fail "failed to extract $asset"
[ -f "$tmp/pterocli" ] || fail "the archive does not contain pterocli"

mkdir -p "$INSTALL_DIR"
install -m 0755 "$tmp/pterocli" "$INSTALL_DIR/pterocli" 2>/dev/null ||
    { cp "$tmp/pterocli" "$INSTALL_DIR/pterocli" && chmod 0755 "$INSTALL_DIR/pterocli"; } ||
    fail "could not install to $INSTALL_DIR"

printf 'Installed %s/pterocli\n' "$INSTALL_DIR"
case ":$PATH:" in
    *":$INSTALL_DIR:"*) ;;
    *) printf 'Note: add %s to your PATH to run pterocli directly.\n' "$INSTALL_DIR" ;;
esac
