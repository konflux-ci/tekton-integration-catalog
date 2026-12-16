#!/usr/bin/env bash
# check-pipeline-refs.sh — verify that every pathInRepo in .tekton/ resolves
# to an existing file and points at the newest version directory, unless
# explicitly allowlisted.
#
# Exit 0 if all references are valid; exit 1 on any violation.
set -o errexit -o nounset -o pipefail

REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"

# Allowlist: pathInRepo values that intentionally pin an older version.
# Format: one path per line, anchored to the repo root.
ALLOWLIST=(
  # Intentional pins — add entries here with a comment explaining why.
  # .tekton test pipelines pin to provision 0.4 / deprovision 0.3 until the
  # reviewer wires new task versions into CI (KFLUXDP-1501).
  "tasks/mapt-oci/kind-aws-spot/provision/0.4/kind-aws-provision.yaml"
  "tasks/mapt-oci/kind-aws-spot/deprovision/0.3/kind-aws-deprovision.yaml"
  "tasks/mapt-oci/kind-ibm-provision/0.4/kind-ibm-provision.yaml"
  "tasks/mapt-oci/kind-ibm-deprovision/0.1/kind-ibm-deprovision.yaml"
)

errors=0

is_allowlisted() {
  local path="$1"
  for entry in "${ALLOWLIST[@]+"${ALLOWLIST[@]}"}"; do
    [[ "$path" == "$entry" ]] && return 0
  done
  return 1
}

# newest_version DIR — prints the highest version directory name under DIR.
# Version directories are expected to match the pattern N.N (e.g. 0.1, 0.4).
newest_version() {
  local base="$1"
  # List version directories, sort numerically by major then minor, take last.
  find "$base" -mindepth 1 -maxdepth 1 -type d -printf '%f\n' \
    | grep -E '^[0-9]+\.[0-9]+$' \
    | sort -t. -k1,1n -k2,2n \
    | tail -1
}

echo "Checking pathInRepo references in .tekton/ ..."

# Extract all pathInRepo values from .tekton/ YAML files.
while IFS= read -r tekton_file; do
  # yq is not guaranteed; use grep + awk to extract pathInRepo values.
  # pathInRepo values appear as:  value: <path>
  # We look for lines after "name: pathInRepo" to grab the value line.
  while IFS= read -r path_value; do
    # Strip leading/trailing whitespace
    path_value="$(echo "$path_value" | xargs)"

    # 1. Check the file exists
    if [[ ! -f "${REPO_ROOT}/${path_value}" ]]; then
      echo "ERROR: ${tekton_file}: pathInRepo '${path_value}' does not resolve to an existing file"
      errors=$((errors + 1))
      continue
    fi

    # 2. Check it points at the newest version
    # Extract the version directory from the path (e.g. tasks/foo/bar/0.4/file.yaml -> 0.4)
    # The version is expected to be a directory component matching N.N
    version_in_path=""
    parent_of_version=""
    IFS='/' read -ra parts <<< "$path_value"
    for i in "${!parts[@]}"; do
      if [[ "${parts[$i]}" =~ ^[0-9]+\.[0-9]+$ ]]; then
        version_in_path="${parts[$i]}"
        # Reconstruct parent path (everything before the version component)
        parent_of_version=""
        for j in $(seq 0 $((i - 1))); do
          if [[ -z "$parent_of_version" ]]; then
            parent_of_version="${parts[$j]}"
          else
            parent_of_version="${parent_of_version}/${parts[$j]}"
          fi
        done
        break
      fi
    done

    if [[ -z "$version_in_path" || -z "$parent_of_version" ]]; then
      # No version component found — not a versioned path, skip the check
      continue
    fi

    newest="$(newest_version "${REPO_ROOT}/${parent_of_version}")"
    if [[ -z "$newest" ]]; then
      continue
    fi

    if [[ "$version_in_path" != "$newest" ]]; then
      if is_allowlisted "$path_value"; then
        echo "INFO: ${tekton_file}: pathInRepo '${path_value}' pins ${version_in_path} (newest: ${newest}) — allowlisted"
      else
        echo "ERROR: ${tekton_file}: pathInRepo '${path_value}' uses ${version_in_path} but newest is ${newest}"
        errors=$((errors + 1))
      fi
    fi
  done < <(grep -A1 'name: pathInRepo' "$tekton_file" | grep 'value:' | sed 's/.*value: *//' | sed "s/['\"]//g" | sed 's/[{}]//g' | sed 's/^ *//;s/ *$//')
done < <(find "${REPO_ROOT}/.tekton" -name '*.yaml' -o -name '*.yml' | sort)

if [[ "$errors" -gt 0 ]]; then
  echo ""
  echo "FAILED: ${errors} pathInRepo violation(s) found."
  echo "If a pin is intentional, add the path to the ALLOWLIST in this script."
  exit 1
fi

echo "OK: all pathInRepo references resolve and point at the newest version."
