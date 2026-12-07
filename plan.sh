#!/usr/bin/env bash
# Decides what CI builds: for each PHP version line in versions.txt, the latest
# release from php.net, and the release tag it would get. A build is needed
# when no release has that PHP version built from these exact inputs
# (craft.yml, build.sh, and the line's -extension exclusions). Prints a JSON
# matrix for GitHub Actions.
#
#   ./plan.sh            # only what's missing from the releases
#   ./plan.sh --all      # everything (pull requests, manual runs)
set -euo pipefail
cd "$(dirname "$0")"
all=${1:-}

base=$(cat craft.yml build.sh | sha256sum | cut -c1-16)
releases=$(gh release list --limit 200 --json tagName --jq '.[].tagName' 2>/dev/null || true)
# Tags too: a fork can inherit this repository's tags without its releases,
# and a new release must not reuse one of those names.
releases=$( (echo "$releases"; git ls-remote --tags --refs origin 2>/dev/null | sed 's|.*refs/tags/||') | sort -u)
extensions=$(awk '/^extensions:/ { on = 1; next } on && /^  - / { print $2; next } on { exit }' craft.yml)

matrix=()
while read -r minor rest; do
	[ -z "$minor" ] || [[ $minor == \#* ]] && continue
	version=$(curl -fsSL "https://www.php.net/releases/?json&version=$minor" | jq -r .version)
	[[ $version == "$minor".* ]] || { echo "php.net has no $minor release" >&2; exit 1; }

	# "8.6 -apcu" builds 8.6 without apcu, for an extension with no release
	# that compiles against that PHP yet. The exclusions are part of its inputs.
	exclude=$(grep -o -- '-[a-z0-9_]*' <<<"${rest%%#*}" | cut -c2- | paste -sd, - || true)
	inputs=$base exts=""
	if [ -n "$exclude" ]; then
		inputs=$base-no-${exclude//,/-}
		exts=$(grep -vxF -f <(tr , '\n' <<<"$exclude") <<<"$extensions" | paste -sd, -)
	fi

	# Earlier builds of this version are php-X.Y.Z, php-X.Y.Z-r2, ...
	tags=$(grep -E "^php-$version(-r[0-9]+)?$" <<<"$releases" || true)
	built=false
	for tag in $tags; do
		gh release view "$tag" --json body --jq .body 2>/dev/null | grep -qx "Inputs: $inputs" && built=true
	done
	n=$(grep -c . <<<"$tags" || true)
	tag=php-$version
	[ "$n" -gt 0 ] && tag=$tag-r$((n + 1))

	if [ "$built" = false ] || [ "$all" = --all ]; then
		matrix+=("$(jq -cn --arg minor "$minor" --arg version "$version" --arg tag "$tag" \
			--arg inputs "$inputs" --arg extensions "$exts" \
			'{minor: $minor, version: $version, tag: $tag, inputs: $inputs, extensions: $extensions}')")
	fi
done <versions.txt

printf '%s\n' "${matrix[@]}" | jq -cs '{include: .}'
