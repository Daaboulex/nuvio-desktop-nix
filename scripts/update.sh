#!/usr/bin/env bash
set -euo pipefail

output() {
  if [ -n "${GITHUB_OUTPUT:-}" ]; then
    echo "$1=$2" >>"$GITHUB_OUTPUT"
  else
    echo "$1=$2"
  fi
}
refresh_hash() {
  local attribute=$1 file=$2 old=$3 output new
  local placeholder="sha256-AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA="
  sed -i "s|$old|$placeholder|" "$file"
  if output=$(nix build ".#unconfined.$attribute" --no-link 2>&1); then
    fail "hash-extraction" "$attribute was accepted with a placeholder hash"
  fi
  new=$(sed -n "s/^ *got: *\(sha256-.*\)\$/\1/p" <<<"$output")
  if [ -z "$new" ]; then
    printf "%s\n" "$output" >&2
    fail "hash-extraction" "$attribute gave no hash; the output is above"
  fi
  sed -i "s|$placeholder|$new|" "$file"
}
fail() {
  echo "::error::$2" >&2
  output "updated" "false"
  output "error_type" "$1"
  exit 1
}
retry_later() {
  echo "::warning::$1" >&2
  output "updated" "false"
  exit 2
}

config=.github/update.json
package_file=$(jq -r '.packageFile' "$config")
owner=$(sed -n 's/^ *owner = "\(.*\)";$/\1/p' "$package_file")
repo=$(sed -n 's/^ *repo = "\(.*\)";$/\1/p' "$package_file")
current=$(sed -n 's/^  version = "\(.*\)";$/\1/p' "$package_file")
release_hash=$(sed -n '/^  release = fetchurl/,/^  };$/s/^ *hash = "\(.*\)";$/\1/p' "$package_file")
source_hash=$(sed -n '/^  src = fetchFromGitHub/,/^  };$/s/^ *hash = "\(.*\)";$/\1/p' "$package_file")
for value in "$owner" "$repo" "$current" "$release_hash" "$source_hash"; do
  if [ -z "$value" ] || [ "$(wc -l <<<"$value")" -ne 1 ]; then
    fail "version-read" "$package_file must state one owner, repo, version, release hash and source hash"
  fi
done
output "package_name" "$(jq -r '.package' "$config")"
output "upstream_url" "https://github.com/$owner/$repo"
output "old_version" "$current"

if ! releases=$(curl -fsSL --retry 3 --retry-all-errors ${GITHUB_TOKEN:+-H "Authorization: Bearer $GITHUB_TOKEN"} \
  "https://api.github.com/repos/$owner/$repo/releases?per_page=20"); then
  retry_later "GitHub did not list the releases of $owner/$repo"
fi
latest=$(jq -r 'map(select(.draft | not)) | max_by(.published_at) | .tag_name // empty' <<<"$releases")
if [ -z "$latest" ]; then
  fail "no-matching-tag" "$owner/$repo lists no release"
fi
if [ "$latest" = "$current" ]; then
  echo "==> $current is the newest release" >&2
  output "updated" "false"
  exit 0
fi
if [ "$(printf '%s\n' "$current" "$latest" | sort -V | tail -n 1)" != "$latest" ]; then
  fail "version-read" "the newest release is $latest, older than the pinned $current"
fi
output "new_version" "$latest"

asset="Nuvio-Linux-x86_64-$latest.deb"
if ! jq -e --arg tag "$latest" --arg asset "$asset" \
  'any(.[]; .tag_name == $tag and any(.assets[]; .name == $asset))' <<<"$releases" >/dev/null; then
  retry_later "$latest has no $asset yet, which the build constants are read from"
fi
echo "==> $current -> $latest" >&2
new_release_hash=$(nix store prefetch-file --json "https://github.com/$owner/$repo/releases/download/$latest/$asset" | jq -r '.hash')
sed -i "s|^  version = \"$current\";\$|  version = \"$latest\";|; s|$release_hash|$new_release_hash|" "$package_file"
refresh_hash src "$package_file" "$source_hash"

engine_file=usenet-engine.nix
engine=$(sed -n 's/^  version = "\(.*\)";$/\1/p' "$engine_file")
source=$(nix build .#unconfined.src --no-link --print-out-paths)
new_engine=$(sed -n 's/^val usenetEngineRelease = "usenet-desktop-\(.*\)"$/\1/p' "$source/composeApp/build.gradle.kts")
if [ -z "$new_engine" ]; then
  fail "version-read" "the source of $latest names no Usenet engine release where this script reads it"
fi
if [ "$new_engine" != "$engine" ]; then
  echo "==> Usenet engine $engine -> $new_engine" >&2
  engine_source_hash=$(sed -n 's/^    hash = "\(.*\)";$/\1/p' "$engine_file")
  engine_vendor_hash=$(sed -n 's/^  vendorHash = "\(.*\)";$/\1/p' "$engine_file")
  sed -i "s|^  version = \"$engine\";\$|  version = \"$new_engine\";|" "$engine_file"
  refresh_hash usenetEngine.src "$engine_file" "$engine_source_hash"
  refresh_hash usenetEngine.goModules "$engine_file" "$engine_vendor_hash"
fi

lock_updater=$(nix build .#unconfined.mitmCache.updateScript --no-link --print-out-paths)
if ! "$lock_updater"; then
  fail "hash-extraction" "Gradle could not record the dependencies of $latest"
fi

if ! nix flake check --no-eval-cache --print-build-logs; then
  fail "build-error" "the checks fail at $latest"
fi
if ! nix build .#default --no-link; then
  fail "build-error" "the app does not build at $latest"
fi
output "updated" "true"
