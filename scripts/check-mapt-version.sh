#!/usr/bin/env bash
# check-mapt-version.sh — verify that all quay.io/redhat-developer/mapt:
# image references share one version tag and that each file's mapt/version
# annotation matches its image tag.
#
# Exit codes:
#   0 — all references are consistent
#   1 — version drift or annotation mismatch detected
#
# Files in the allowlist are excluded from both the single-version check
# and the annotation consistency check (they may carry pre-existing
# mismatches that are out of scope).
set -o errexit -o nounset -o pipefail

REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"

# Files excluded from the "one version everywhere" rule.
# These are either superseded task versions or tasks with separate coverage
# timelines. Each entry is a path relative to the repo root.
ALLOWED_EXCEPTIONS=(
  # Superseded task versions — left on their historical pins.
  tasks/mapt-oci/kind-aws-spot/provision/0.1/kind-aws-provision.yaml
  tasks/mapt-oci/kind-aws-spot/provision/0.2/kind-aws-provision.yaml
  tasks/mapt-oci/kind-aws-spot/provision/0.3/kind-aws-provision.yaml
  tasks/mapt-oci/kind-aws-spot/deprovision/0.1/kind-aws-deprovision.yaml
  tasks/mapt-oci/kind-aws-spot/deprovision/0.2/kind-aws-deprovision.yaml
  tasks/mapt-oci/kind-ibm-provision/0.1/kind-ibm-provision.yaml
  tasks/mapt-oci/kind-ibm-provision/0.2/kind-ibm-provision.yaml
  tasks/mapt-oci/kind-ibm-provision/0.3/kind-ibm-provision.yaml
  # fedora-virtual-machine tasks — deferred to KFLUXDP-1502.
  tasks/mapt-oci/fedora-virtual-machine/provision/0.1/fedora-vm-provision.yaml
  tasks/mapt-oci/fedora-virtual-machine/provision/0.2/fedora-vm-provision.yaml
  tasks/mapt-oci/fedora-virtual-machine/deprovision/0.1/fedora-vm-deprovision.yaml
)

is_allowed() {
  local rel="$1"
  for allowed in "${ALLOWED_EXCEPTIONS[@]+"${ALLOWED_EXCEPTIONS[@]}"}"; do
    [[ "$rel" == "$allowed" ]] && return 0
  done
  return 1
}

errors=0
declare -A version_map  # file → image version tag (non-exception files only)

# Scan all YAML files for mapt image references.
while IFS= read -r file; do
  rel="${file#"${REPO_ROOT}/"}"

  # Extract the image tag from quay.io/redhat-developer/mapt:<tag>
  # The tag may be followed by @sha256:... or nothing.
  image_line="$(grep -n 'quay\.io/redhat-developer/mapt:' "$file" 2>/dev/null || true)"
  [[ -z "$image_line" ]] && continue

  image_tag="$(echo "$image_line" \
    | grep -oP 'quay\.io/redhat-developer/mapt:\Kv[0-9]+\.[0-9]+\.[0-9]+' \
    | head -1)"
  if [[ -z "$image_tag" ]]; then
    echo "WARNING: ${rel}: could not parse image tag"
    continue
  fi

  # Strip leading 'v' for comparison with annotation.
  image_version="${image_tag#v}"

  # Collect non-exception image versions for the single-version check.
  # Exception files (superseded versions, deferred tasks) are excluded from
  # both the single-version check and the annotation consistency check since
  # they may carry pre-existing mismatches that are out of scope.
  if ! is_allowed "$rel"; then
    # Check mapt/version annotation consistency.
    anno_version="$(grep -oP 'mapt/version:\s*"\K[^"]+' "$file" 2>/dev/null || true)"
    if [[ -n "$anno_version" ]]; then
      # Normalize: strip leading v from annotation too.
      anno_normalized="${anno_version#v}"
      if [[ "$anno_normalized" != "$image_version" ]]; then
        echo "ERROR: ${rel}: mapt/version annotation '${anno_version}' does not match image tag '${image_tag}'"
        errors=$((errors + 1))
      fi
    fi
    version_map["$rel"]="$image_tag"
  fi
done < <(find "${REPO_ROOT}/stepactions" "${REPO_ROOT}/tasks" \
  -name '*.yaml' -type f 2>/dev/null)

# Check that all non-exception files share one version.
if [[ -n "${version_map[*]+x}" ]]; then
  declare -A unique_versions
  for file in "${!version_map[@]}"; do
    unique_versions["${version_map[$file]}"]=1
  done

  if [[ ${#unique_versions[@]} -gt 1 ]]; then
    echo ""
    echo "ERROR: multiple mapt versions found across current task/stepaction files:"
    for file in $(echo "${!version_map[@]}" | tr ' ' '\n' | sort); do
      echo "  ${file}: ${version_map[$file]}"
    done
    errors=$((errors + 1))
  fi
fi

if [[ "$errors" -gt 0 ]]; then
  echo ""
  echo "FAIL: ${errors} mapt version inconsistency(ies) found."
  echo "Ensure all current tasks/stepactions use the same mapt image version"
  echo "and that mapt/version annotations match the image tag."
  exit 1
fi

echo "OK: all mapt image references are consistent."
