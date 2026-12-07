#!/usr/bin/env bash
# Decides what CI builds: for each PHP version line in versions.txt, the latest
# release from php.net, and the release tag it would get. A build is needed
# when no release has that PHP version built from these exact inputs
# (craft.yml and build.sh). Prints a JSON matrix for GitHub Actions.
#
#   ./plan.sh            # only what's missing from the releases
#   ./plan.sh --all      # everything (pull requests, manual runs)
set -euo pipefail
cd "$(dirname "$0")"
all=${1:-}

inputs=$(cat craft.yml build.sh | sha256sum | cut -c1-16)
releases=$(gh release list --limit 200 --json tagName --jq '.[].tagName' 2>/dev/null || true)

matrix=()
while read -r minor; do
	[ -z "$minor" ] || [[ $minor == \#* ]] && continue
	version=$(curl -fsSL "https://www.php.net/releases/?json&version=$minor" | jq -r .version)
	[[ $version == "$minor".* ]] || { echo "php.net has no $minor release" >&2; exit 1; }

	# Earlier builds of this version are php-X.Y.Z, php-X.Y.Z-r2, ...
	tags=$(grep -E "^php-$version(-r[0-9]+)?$" <<<"$releases" || true)
	built=false
	for tag in $tags; do
		gh release view "$tag" --json body --jq .body | grep -q "Inputs: $inputs" && built=true
	done
	n=$(grep -c . <<<"$tags" || true)
	tag=php-$version
	[ "$n" -gt 0 ] && tag=$tag-r$((n + 1))

	if [ "$built" = false ] || [ "$all" = --all ]; then
		matrix+=("$(jq -cn --arg minor "$minor" --arg version "$version" --arg tag "$tag" \
			'{minor: $minor, version: $version, tag: $tag}')")
	fi
done <versions.txt

printf '%s\n' "${matrix[@]}" | jq -cs '{include: .}'
