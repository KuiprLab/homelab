#!/usr/bin/env bash
# kubenix hashes the unpacked chart directory, so a version bump invalidates the pin.
set -euo pipefail

cd "$(git rev-parse --show-toplevel)"

work=$(mktemp -d "${TMPDIR:-/tmp}/chart-hashes.XXXXXX")
trap 'rm -rf "$work"' EXIT

hash_of() { # url chart version
  local url=$1 chart=$2 version=$3 dir
  dir=$(mktemp -d "$work/chart.XXXXXX")
  if [[ $url == oci://* ]]; then
    helm fetch -d "$dir" --untar --version "$version" "$url" >/dev/null
  elif [[ $url == *.tgz ]]; then
    helm fetch -d "$dir" --untar "$url" >/dev/null
  else
    # kubenix adds the repo as "repository" and fetches repository/<chart>.
    helm repo add repository "$url" --force-update >/dev/null
    helm fetch -d "$dir" --untar --version "$version" "repository/$chart" >/dev/null
  fi
  nix hash path --base64 "$dir/$chart"
}

# file, line of sha256, url, chart, version, sha256
blocks=$(git grep -l 'kubenix\.lib\.helm\.fetch' -- 'cluster' | xargs awk '
  /kubenix\.lib\.helm\.fetch \{/ { url = chart = version = sha = ""; inside = 1; next }
  inside && /^[[:space:]]*\};/ {
    if (sha != "") {
      if (version == "" && chart != "") {
        v = url
        sub(/^.*\//, "", v)
        sub(/\.tgz$/, "", v)
        p = chart "-"
        if (index(v, p) == 1) version = substr(v, length(p) + 1)
      }
      printf "%s\t%d\t%s\t%s\t%s\t%s\n", FILENAME, shaLine, url, chart, version, sha
    }
    inside = 0; next
  }
  inside && /^[[:space:]]*(repo|chartUrl) = "/ { split($0, a, "\""); url = a[2]; next }
  inside && /^[[:space:]]*chart = "/ { split($0, a, "\""); chart = a[2]; next }
  inside && /^[[:space:]]*version = "/ { split($0, a, "\""); version = a[2]; next }
  inside && /^[[:space:]]*sha256 = "/ { split($0, a, "\""); sha = a[2]; shaLine = FNR; next }
')

while IFS=$'\t' read -r file line url chart version sha; do
  [ -n "$file" ] || continue
  current=$(hash_of "$url" "$chart" "$version")
  if [ "$current" = "$sha" ]; then
    echo "ok   $file $chart $version"
    continue
  fi
  echo "fix  $file $chart $version"
  sed -i.bak "${line}s|sha256 = \"[^\"]*\"|sha256 = \"$current\"|" "$file"
  rm -f "$file.bak"
done <<<"$blocks"
