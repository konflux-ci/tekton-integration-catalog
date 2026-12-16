#!/usr/bin/env bash
# check-mapt-version.sh — verify that all quay.io/redhat-developer/mapt:
# image references share one version (tag+digest) and that the version
# matches the mapt/version annotation on each file.
#
# Superseded StepAction versions and fedora-virtual-machine tasks are
# allowlisted because they intentionally stay on older pins.
#
# Exit 0 if consistent; exit 1 on any violation.
set -o errexit -o nounset -o pipefail

REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$REPO_ROOT"

# Allowlist: paths that intentionally pin an older mapt version.
# Each entry is a grep -F pattern matched against the file path.
# Keep this list sorted and annotated.
ALLOWLIST=(
  # Superseded StepActions stay on v0.14.6 (see KFLUXDP-1501)
  "stepactions/kind-aws-provisioner/0.1/"
  "stepactions/kind-aws-destroy/0.1/"
  "stepactions/kind-ibm-provisioner/0.1/"
  "stepactions/kind-ibm-provisioner/0.2/"
  "stepactions/kind-ibm-destroy/0.1/"
  # Superseded task versions stay on their existing pins
  "tasks/mapt-oci/kind-aws-spot/provision/0.1/"
  "tasks/mapt-oci/kind-aws-spot/provision/0.2/"
  "tasks/mapt-oci/kind-aws-spot/provision/0.3/"
  "tasks/mapt-oci/kind-aws-spot/provision/0.4/"
  "tasks/mapt-oci/kind-aws-spot/deprovision/0.1/"
  "tasks/mapt-oci/kind-aws-spot/deprovision/0.2/"
  "tasks/mapt-oci/kind-ibm-deprovision/0.1/"
  "tasks/mapt-oci/kind-ibm-provision/0.1/"
  "tasks/mapt-oci/kind-ibm-provision/0.2/"
  "tasks/mapt-oci/kind-ibm-provision/0.3/"
  "tasks/mapt-oci/kind-ibm-provision/0.4/"
  # fedora-virtual-machine stays at v0.14.5 — deferred to KFLUXDP-1502
  "tasks/mapt-oci/fedora-virtual-machine/"
)

is_allowlisted() {
  local filepath="$1"
  for pattern in "${ALLOWLIST[@]}"; do
    if [[ "$filepath" == *"$pattern"* ]]; then
      return 0
    fi
  done
  return 1
}

errors=0
canonical_version=""

# --- Check 1: all non-allowlisted mapt image refs share one tag+digest ---

echo "Checking mapt image version consistency ..."

# Enumerate tracked YAML files via git ls-files to avoid .worktrees / gitignored dirs.
declare -A version_files
while IFS= read -r filepath; do
  if is_allowlisted "$filepath"; then
    continue
  fi
  while IFS= read -r line_content; do
    # Extract the full image reference: tag@digest
    # Anchor the tag so v0.14.8-rc.1 is not read as v0.14.8
    img_ref="$(echo "$line_content" | grep -oP 'mapt:v[0-9]+\.[0-9]+\.[0-9]+@sha256:[0-9a-f]+' || true)"
    if [[ -z "$img_ref" ]]; then
      # Has a mapt image ref but no tag+digest — flag it
      tag_only="$(echo "$line_content" | grep -oP 'mapt:v[0-9]+\.[0-9]+\.[0-9]+(?=[\s"'"'"']|$)' || true)"
      if [[ -n "$tag_only" ]]; then
        echo "ERROR: ${filepath}: mapt image uses tag-only '${tag_only}' — digest is required"
        errors=$((errors + 1))
      fi
      continue
    fi
    version_files["$img_ref"]+="${filepath} "
  done < <(grep 'quay\.io/redhat-developer/mapt:' "$filepath" 2>/dev/null || true)
done < <(git ls-files -- 'stepactions/**/*.yaml' 'stepactions/**/*.yml' \
                         'tasks/**/*.yaml' 'tasks/**/*.yml')

unique_versions=("${!version_files[@]}")
if [[ "${#unique_versions[@]}" -gt 1 ]]; then
  echo "ERROR: multiple mapt image references found across non-allowlisted files:"
  for v in "${unique_versions[@]}"; do
    echo "  ${v}:"
    for f in ${version_files[$v]}; do
      echo "    - ${f}"
    done
  done
  errors=$((errors + 1))
elif [[ "${#unique_versions[@]}" -eq 1 ]]; then
  canonical_version="${unique_versions[0]}"
  echo "  Canonical mapt image reference: ${canonical_version}"
else
  echo "  No non-allowlisted mapt image references found."
fi

# --- Check 2: mapt/version annotations match the image version ---

echo "Checking mapt/version annotations ..."

# Extract the bare version from the canonical reference (e.g. 0.14.8 from mapt:v0.14.8@sha256:...)
canonical_bare=""
if [[ -n "$canonical_version" ]]; then
  canonical_bare="$(echo "$canonical_version" | grep -oP 'mapt:v\K[0-9]+\.[0-9]+\.[0-9]+' || true)"
fi

while IFS= read -r filepath; do
  if is_allowlisted "$filepath"; then
    continue
  fi
  while IFS= read -r line_content; do
    # Extract the annotation value
    ann_version="$(echo "$line_content" | grep -oP 'mapt/version:\s*"?\K[0-9]+\.[0-9]+\.[0-9]+' || true)"
    if [[ -z "$ann_version" ]]; then
      continue
    fi

    # For files with an image reference, check the annotation matches the image tag.
    # Use head -1 to get only the first match (the YAML image: field, not echoed strings).
    img_version="$(grep -oP 'mapt:v\K[0-9]+\.[0-9]+\.[0-9]+' "$filepath" 2>/dev/null | head -1 || true)"
    if [[ -n "$img_version" && "$ann_version" != "$img_version" ]]; then
      echo "ERROR: ${filepath}: mapt/version annotation '${ann_version}' does not match image version '${img_version}'"
      errors=$((errors + 1))
    fi

    # Check annotation matches the canonical version
    if [[ -n "$canonical_bare" && "$ann_version" != "$canonical_bare" ]]; then
      echo "ERROR: ${filepath}: mapt/version annotation '${ann_version}' does not match canonical version '${canonical_bare}'"
      errors=$((errors + 1))
    fi
  done < <(grep 'mapt/version:' "$filepath" 2>/dev/null || true)
done < <(git ls-files -- 'stepactions/**/*.yaml' 'stepactions/**/*.yml' \
                         'tasks/**/*.yaml' 'tasks/**/*.yml')

if [[ "$errors" -gt 0 ]]; then
  echo ""
  echo "FAILED: ${errors} mapt version violation(s) found."
  echo "If a file intentionally uses an older version, add it to the ALLOWLIST in this script."
  exit 1
fi

echo "OK: all mapt image references and annotations are consistent."
