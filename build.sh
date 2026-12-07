#!/usr/bin/env bash
# Builds an embeddable, thread-safe PHP from craft.yml and packages it.
#
#   ./build.sh 8.5            # latest 8.5 release (or an exact one, such as 8.5.1)
#   EXTENSIONS=ctype,mbstring,opcache,pdo_pgsql ./build.sh 8.5   # quicker test build
#
# Output: dist/php-embed-<version>-linux-<arch>.tar.gz (+ .sha256). The archive
# holds lib/ (libphp.a and every static library it needs), include/,
# bin/php, bin/php-config, php-embed.env (compiler and linker flags),
# manifest.json and licenses/.
#
# It builds natively against the host's glibc, so run it on the OS you deploy to.
# It needs a C/C++ toolchain, autoconf, bison, re2c, cmake, pkg-config, git,
# curl and jq; `spc doctor` (run first) says what's missing.
set -euo pipefail

php_version=${1:?usage: ./build.sh <php-version, such as 8.5>}
root=$(cd "$(dirname "$0")" && pwd)
work=${WORK_DIR:-$root/work}
dist=$root/dist
mkdir -p "$work" "$dist"

# static-php-cli, pinned. Bump SPC_VERSION and both checksums together.
SPC_VERSION=3.0.0
declare -A SPC_SHA256=(
	[x86_64]=13f09880a269adc39a84ee1ebe5f547026004734dbd9535b602f6edcdd0945a1
	[aarch64]=4ef81247a24dc9292ca00573ab96b504c63c42b482157c1eeec87576974c3b7f
)
arch=$(uname -m)
spc=$work/spc
if [ ! -x "$spc" ]; then
	curl -fsSL --retry 5 -o "$work/spc.tar.gz" \
		"https://github.com/crazywhalecc/static-php-cli/releases/download/$SPC_VERSION/spc-linux-$arch.tar.gz"
	echo "${SPC_SHA256[$arch]}  $work/spc.tar.gz" | sha256sum -c -
	tar -xzf "$work/spc.tar.gz" -C "$work" spc
	rm "$work/spc.tar.gz"
fi

# Link everything but glibc statically, using the host's GCC.
export SPC_TARGET=""
export SPC_TOOLCHAIN='StaticPHP\Toolchain\GccNativeToolchain'
[ -n "${GITHUB_TOKEN:-}" ] && export GITHUB_TOKEN

# Render craft.yml with the requested version (and EXTENSIONS, if set).
craft=$work/craft.yml
sed -e "s/^php-version:.*/php-version: \"$php_version\"/" "$root/craft.yml" >"$craft"
if [ -n "${EXTENSIONS:-}" ]; then
	awk -v exts="$EXTENSIONS" '
		/^extensions:/ { print "extensions: \"" exts "\""; skip = 1; next }
		skip && /^  - / { next }
		{ skip = 0; print }
	' "$craft" >"$craft.tmp" && mv "$craft.tmp" "$craft"
fi
extensions=$(awk '
	/^extensions: "/ { gsub(/^extensions: "|"$/, ""); print; exit }
	/^extensions:/ { on = 1; next }
	on && /^  - / { sub(/^  - /, ""); list = list (list ? "," : "") $0; next }
	on { print list; exit }
' "$craft")

# A previous build of another PHP version leaves its sources behind.
(cd "$work" && "$spc" switch-php-version "$php_version" --no-interaction >/dev/null 2>&1 || true)
(cd "$work" && "$spc" craft "$craft" --no-interaction)

buildroot=$work/buildroot
version=$("$buildroot/bin/php-config" --version)
name=php-embed-$version-linux-$arch
stage=$work/$name
rm -rf "$stage" && mkdir -p "$stage/bin" "$stage/licenses"
cp -a "$buildroot/lib" "$buildroot/include" "$stage/"
cp "$buildroot/bin/php" "$buildroot/bin/php-config" "$stage/bin/"
rm -rf "$stage/lib/pkgconfig" "$stage/lib/cmake"

# Flags a cgo or Rust build needs, relative to wherever the archive is unpacked.
# spc-config reports absolute buildroot paths; rewrite them to $PHP_EMBED_ROOT.
cflags=$(cd "$work" && "$spc" spc-config "$extensions" --includes --no-motd 2>/dev/null)
ldflags=$(cd "$work" && "$spc" spc-config "$extensions" --libs --no-motd 2>/dev/null)
cat >"$stage/php-embed.env" <<EOF
# Source this after setting PHP_EMBED_ROOT to the unpacked archive.
PHP_EMBED_CFLAGS="${cflags//$buildroot/\$PHP_EMBED_ROOT}"
PHP_EMBED_LDFLAGS="${ldflags//$buildroot/\$PHP_EMBED_ROOT}"
EOF

(cd "$work" && "$spc" dump-license --for-extensions="$extensions" --dump-dir="$stage/licenses" --no-interaction >/dev/null 2>&1) ||
	echo "warning: spc dump-license failed; licenses/ is incomplete" >&2

jq -n \
	--arg version "$version" --arg arch "$arch" --arg spc "$SPC_VERSION" \
	--arg glibc "$(ldd --version | head -1 | awk '{print $NF}')" \
	--arg os "$(. /etc/os-release && echo "$PRETTY_NAME")" \
	--arg extensions "$extensions" \
	--arg inputs "$(cat "$root/craft.yml" "$root/build.sh" | sha256sum | cut -c1-16)" \
	--arg modules "$("$stage/bin/php" -m | grep -v '^\[' | grep . | awk '!seen[$0]++' | paste -sd, -)" \
	'{php: $version, arch: $arch, zts: true, sapis: ["embed", "cli"],
	  built_on: $os, glibc: $glibc, static_php_cli: $spc, inputs: $inputs,
	  extensions: ($extensions | split(",")), modules: ($modules | split(","))}' \
	>"$stage/manifest.json"

tar -C "$work" -czf "$dist/$name.tar.gz" "$name"
(cd "$dist" && sha256sum "$name.tar.gz" >"$name.tar.gz.sha256")
echo "$dist/$name.tar.gz"
