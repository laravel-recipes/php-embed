#!/usr/bin/env bash
# Unpacks a php-embed archive and checks it from the CLI, from Go (FrankenPHP)
# and from Rust (the raw embed API). Every extension in manifest.json must load.
#
#   smoke/run.sh dist/php-embed-8.5.1-linux-aarch64.tar.gz
set -euo pipefail
archive=$(realpath "${1:?usage: smoke/run.sh <archive.tar.gz>}")
here=$(cd "$(dirname "$0")" && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

tar -xzf "$archive" -C "$tmp"
export PHP_EMBED_ROOT=$(echo "$tmp"/php-embed-*)
# shellcheck disable=SC1091
. "$PHP_EMBED_ROOT/php-embed.env"
export PHP_EMBED_CFLAGS PHP_EMBED_LDFLAGS

echo -n "cli:     " && "$PHP_EMBED_ROOT/bin/php" "$here/check.php"

export CGO_ENABLED=1
export CGO_CFLAGS=$(eval echo "$PHP_EMBED_CFLAGS")
export CGO_LDFLAGS=$(eval echo "$PHP_EMBED_LDFLAGS")
(cd "$here/go" && go build -tags nowatcher,nomercure -o "$tmp/go-smoke" .)
"$tmp/go-smoke" "$here/check.php"

(cd "$here/rust" && CARGO_TARGET_DIR="$tmp/rust" cargo build --quiet --release)
"$tmp/rust/release/php-embed-smoke" "$here/check.php"

echo "shared libraries (expect only glibc, libgcc and libstdc++):"
ldd "$tmp/go-smoke" | sed 's/^/  /'
