#!/usr/bin/env bash
# check-mapt-version.sh — verify that all quay.io/redhat-developer/mapt:
# image references share one version and that the version matches the
# mapt/version annotation on each file.
#
# Superseded StepAction versions and fedora-virtual-machine tasks are
# allowlisted because they intentionally stay on older pins.
#
# Exit 0 if consistent; exit 1 on any violation.
set -o errexit -o nounset -o pipefail

REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"

# Allowlist: paths that intentionally pin an older mapt version.
# Each entry is a grep -F pattern matched against the file path.
# Keep this list sorted and annotated.
ALLOWLIST=(
  # Superseded provisioner StepActions stay on v0.14.6 (see KFLUXDP-1501)
  "stepactions/kind-aws-provisioner/0.1/"
  "stepactions/kind-ibm-provisioner/0.1/"
  "stepactions/kind-ibm-provisioner/0.2/"
  # Superseded task versions stay on their existing pins
  "tasks/mapt-oci/kind-aws-spot/provision/0.1/"
  "tasks/mapt-oci/kind-aws-spot/provision/0.2/"
  "tasks/mapt-oci/kind-aws-spot/provision/0.3/"
  "tasks/mapt-oci/kind-aws-spot/provision/0.4/"
  "tasks/mapt-oci/kind-aws-spot/deprovision/0.1/"
  "tasks/mapt-oci/kind-aws-spot/deprovision/0.2/"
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

# --- Check 1: all non-allowlisted mapt image refs share one version ---

echo "Checking mapt image version consistency ..."

# Collect image versions from non-allowlisted files.
declare -A version_files
while IFS=: read -r filepath line_content; do
  if is_allowlisted "$filepath"; then
    continue
  fi
  # Extract the version tag (e.g. v0.14.8) from the image reference
  img_version="$(echo "$line_content" | grep -oP 'mapt:v[0-9]+\.[0-9]+\.[0-9]+' | sed 's/mapt://')"
  if [[ -n "$img_version" ]]; then
    version_files["$img_version"]+="${filepath} "
  fi
done < <(grep -rn 'quay\.io/redhat-developer/mapt:' "$REPO_ROOT" \
           --include='*.yaml' --include='*.yml' \
         | grep -v '\.git/')

unique_versions=("${!version_files[@]}")
if [[ "${#unique_versions[@]}" -gt 1 ]]; then
  echo "ERROR: multiple mapt versions found across non-allowlisted files:"
  for v in "${unique_versions[@]}"; do
    echo "  ${v}:"
    for f in ${version_files[$v]}; do
      echo "    - ${f}"
    done
  done
  errors=$((errors + 1))
elif [[ "${#unique_versions[@]}" -eq 1 ]]; then
  canonical_version="${unique_versions[0]}"
  echo "  Canonical mapt image version: ${canonical_version}"
else
  echo "  No non-allowlisted mapt image references found."
  canonical_version=""
fi

# --- Check 2: mapt/version annotations match the image version ---

echo "Checking mapt/version annotations ..."

while IFS=: read -r filepath line_content; do
  if is_allowlisted "$filepath"; then
    continue
  fi
  # Extract the annotation value
  ann_version="$(echo "$line_content" | sed 's/.*mapt\/version: *//' | tr -d '"' | tr -d "'" | xargs)"
  if [[ -z "$ann_version" ]]; then
    continue
  fi

  # For files with an image reference, check the annotation matches the image tag
  img_line="$(grep 'quay\.io/redhat-developer/mapt:' "$filepath" 2>/dev/null || true)"
  if [[ -n "$img_line" ]]; then
    img_version="$(echo "$img_line" | grep -oP 'mapt:v[0-9]+\.[0-9]+\.[0-9]+' | sed 's/mapt:v//')"
    if [[ -n "$img_version" && "$ann_version" != "$img_version" ]]; then
      echo "ERROR: ${filepath}: mapt/version annotation '${ann_version}' does not match image version '${img_version}'"
      errors=$((errors + 1))
    fi
  fi

  # Check annotation matches the canonical version (without the 'v' prefix)
  if [[ -n "$canonical_version" ]]; then
    canonical_bare="${canonical_version#v}"
    if [[ "$ann_version" != "$canonical_bare" ]]; then
      echo "ERROR: ${filepath}: mapt/version annotation '${ann_version}' does not match canonical version '${canonical_bare}'"
      errors=$((errors + 1))
    fi
  fi
done < <(grep -rn 'mapt/version:' "$REPO_ROOT" \
           --include='*.yaml' --include='*.yml' \
         | grep -v '\.git/')

if [[ "$errors" -gt 0 ]]; then
  echo ""
  echo "FAILED: ${errors} mapt version violation(s) found."
  echo "If a file intentionally uses an older version, add it to the ALLOWLIST in this script."
  exit 1
fi

echo "OK: all mapt image references and annotations are consistent."
