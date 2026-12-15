#!/usr/bin/env bash
# check-pipeline-refs.sh — verify that every pathInRepo value in .tekton/
# PipelineRun files resolves to an existing file and points at the newest
# version directory.
#
# Exit codes:
#   0 — all references are valid
#   1 — at least one reference is stale or missing
#
# An allowlist (ALLOWED_STALE_REFS) lets intentional pins survive. Add entries
# as exact pathInRepo values, one per line.
set -o errexit -o nounset -o pipefail

REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"

# Intentional pins that should not be flagged as stale.
# Format: one pathInRepo value per entry, exactly as it appears in the YAML.
ALLOWED_STALE_REFS=(
  # (none currently)
)

errors=0

is_allowed() {
  local ref="$1"
  for allowed in "${ALLOWED_STALE_REFS[@]+"${ALLOWED_STALE_REFS[@]}"}"; do
    [[ "$ref" == "$allowed" ]] && return 0
  done
  return 1
}

# newest_version DIR
# Given a directory like stepactions/foo, return the highest semver-style
# subdirectory name (e.g. "0.4").
newest_version() {
  local dir="$1"
  # List version directories, sort by version number, pick the last one.
  find "${dir}" -mindepth 1 -maxdepth 1 -type d -printf '%f\n' 2>/dev/null \
    | sort -t. -k1,1n -k2,2n \
    | tail -n1
}

while IFS= read -r tekton_file; do
  # Extract pathInRepo values from the YAML.
  # They appear as either:
  #   - name: pathInRepo
  #     value: <path>
  # or in flow style:
  #   {name: pathInRepo, value: <path>}
  grep -n 'pathInRepo' "$tekton_file" | while IFS= read -r match; do
    lineno="${match%%:*}"
    line="${match#*:}"

    # Extract the path value.
    path=""
    if echo "$line" | grep -q 'value:'; then
      # Flow style: {name: pathInRepo, value: some/path.yaml}
      path="$(echo "$line" | grep -oP 'value:\s*\K[^}]+' | xargs)"
    else
      # Block style: the value is on the next line.
      path="$(sed -n "$((lineno + 1))p" "$tekton_file" \
        | grep -oP 'value:\s*\K.*' | xargs)"
    fi

    if [[ -z "$path" ]]; then
      continue
    fi

    # 1. Check the file exists.
    if [[ ! -f "${REPO_ROOT}/${path}" ]]; then
      echo "ERROR: ${tekton_file}:${lineno}: pathInRepo '${path}' does not exist"
      errors=$((errors + 1))
      continue
    fi

    # 2. Check it points at the newest version directory.
    # Extract the versioned parent: e.g. stepactions/foo/0.1/foo.yaml → stepactions/foo
    # Pattern: <category>/<name>/<version>/<file> where version is N.N
    parent_dir=""
    version_in_path=""
    if [[ "$path" =~ ^(.+)/([0-9]+\.[0-9]+)/ ]]; then
      parent_dir="${BASH_REMATCH[1]}"
      version_in_path="${BASH_REMATCH[2]}"
    else
      continue  # not a versioned path
    fi

    newest="$(newest_version "${REPO_ROOT}/${parent_dir}")"
    if [[ -z "$newest" ]]; then
      continue  # could not determine newest
    fi

    if [[ "$version_in_path" != "$newest" ]]; then
      if is_allowed "$path"; then
        echo "INFO: ${tekton_file}:${lineno}: pathInRepo '${path}' is pinned to ${version_in_path} (newest: ${newest}) — allowed"
      else
        echo "ERROR: ${tekton_file}:${lineno}: pathInRepo '${path}' uses version ${version_in_path} but newest is ${newest}"
        errors=$((errors + 1))
      fi
    fi
  done || true
done < <(find "${REPO_ROOT}/.tekton" -name '*.yaml' -type f 2>/dev/null)

if [[ "$errors" -gt 0 ]]; then
  echo ""
  echo "FAIL: ${errors} stale or missing pathInRepo reference(s) found."
  echo "Update the references or add them to the ALLOWED_STALE_REFS allowlist."
  exit 1
fi

echo "OK: all pathInRepo references are valid and point at the newest version."
