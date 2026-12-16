#!/usr/bin/env bash
# test-check-mapt-version.sh — functional tests for check-mapt-version.sh
#
# Creates temporary directory fixtures with YAML files containing mapt image
# references, runs check-mapt-version.sh against them, and asserts the
# expected exit code and output.
#
# Usage: bash scripts/tests/test-check-mapt-version.sh
set -o errexit -o nounset -o pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
CHECK_SCRIPT="${SCRIPT_DIR}/../check-mapt-version.sh"
PASS=0
FAIL=0
OUTPUT=""
LAST_RC=0

# ── helpers ──────────────────────────────────────────────────────────────

setup_fixture() {
  local tmpdir
  tmpdir="$(mktemp -d)"
  mkdir -p "${tmpdir}/scripts" "${tmpdir}/stepactions" "${tmpdir}/tasks"
  # Symlink so the script's dirname-based REPO_ROOT resolves to the fixture.
  ln -sf "${CHECK_SCRIPT}" "${tmpdir}/scripts/check-mapt-version.sh"
  echo "${tmpdir}"
}

teardown_fixture() {
  rm -rf "$1"
}

# run_check FIXTURE_DIR
# Sets OUTPUT and LAST_RC in the caller's scope.
run_check() {
  local fixture="$1"
  LAST_RC=0
  OUTPUT="$(bash "${fixture}/scripts/check-mapt-version.sh" 2>&1)" || LAST_RC=$?
}

assert_pass() {
  local test_name="$1"
  if [[ "$LAST_RC" -eq 0 ]]; then
    echo "PASS: ${test_name}"
    PASS=$((PASS + 1))
  else
    echo "FAIL: ${test_name} (expected exit 0, got ${LAST_RC})"
    echo "  output: ${OUTPUT}"
    FAIL=$((FAIL + 1))
  fi
}

assert_fail() {
  local test_name="$1"
  if [[ "$LAST_RC" -ne 0 ]]; then
    echo "PASS: ${test_name}"
    PASS=$((PASS + 1))
  else
    echo "FAIL: ${test_name} (expected nonzero exit, got 0)"
    echo "  output: ${OUTPUT}"
    FAIL=$((FAIL + 1))
  fi
}

assert_output_contains() {
  local test_name="$1" pattern="$2"
  if echo "${OUTPUT}" | grep -qF "${pattern}"; then
    echo "PASS: ${test_name}"
    PASS=$((PASS + 1))
  else
    echo "FAIL: ${test_name} (output missing '${pattern}')"
    echo "  output: ${OUTPUT}"
    FAIL=$((FAIL + 1))
  fi
}

# ── helpers for creating fixture YAML ────────────────────────────────────

# create_mapt_yaml FILE IMAGE_TAG [ANNOTATION_VERSION]
# Creates a minimal YAML file with a mapt image reference and optional annotation.
create_mapt_yaml() {
  local file="$1" image_tag="$2" anno_version="${3:-}"
  mkdir -p "$(dirname "$file")"
  if [[ -n "$anno_version" ]]; then
    cat > "$file" <<YAML
apiVersion: tekton.dev/v1
kind: StepAction
metadata:
  annotations:
    mapt/version: "${anno_version}"
spec:
  image: quay.io/redhat-developer/mapt:${image_tag}
YAML
  else
    cat > "$file" <<YAML
apiVersion: tekton.dev/v1
kind: StepAction
metadata:
  annotations: {}
spec:
  image: quay.io/redhat-developer/mapt:${image_tag}
YAML
  fi
}

# ── test cases ───────────────────────────────────────────────────────────

test_no_mapt_files() {
  local fixture
  fixture="$(setup_fixture)"
  # No YAML files with mapt references — should pass.
  run_check "$fixture"
  assert_pass "no mapt files → pass"
  teardown_fixture "$fixture"
}

test_consistent_versions() {
  local fixture
  fixture="$(setup_fixture)"
  create_mapt_yaml "${fixture}/stepactions/foo/0.1/foo.yaml" "v0.14.8" "0.14.8"
  create_mapt_yaml "${fixture}/stepactions/bar/0.1/bar.yaml" "v0.14.8" "0.14.8"
  run_check "$fixture"
  assert_pass "all same version → pass"
  assert_output_contains "success message" "OK: all mapt image references are consistent"
  teardown_fixture "$fixture"
}

test_version_drift() {
  local fixture
  fixture="$(setup_fixture)"
  create_mapt_yaml "${fixture}/stepactions/foo/0.1/foo.yaml" "v0.14.8" "0.14.8"
  create_mapt_yaml "${fixture}/stepactions/bar/0.1/bar.yaml" "v0.14.6" "0.14.6"
  run_check "$fixture"
  assert_fail "version drift → fail"
  assert_output_contains "drift error message" "multiple mapt versions found"
  teardown_fixture "$fixture"
}

test_annotation_mismatch() {
  local fixture
  fixture="$(setup_fixture)"
  create_mapt_yaml "${fixture}/stepactions/foo/0.1/foo.yaml" "v0.14.8" "0.14.6"
  run_check "$fixture"
  assert_fail "annotation mismatch → fail"
  assert_output_contains "annotation error message" "does not match image tag"
  teardown_fixture "$fixture"
}

test_no_annotation_ok() {
  local fixture
  fixture="$(setup_fixture)"
  # File with mapt image but no mapt/version annotation — should not error.
  create_mapt_yaml "${fixture}/stepactions/foo/0.1/foo.yaml" "v0.14.8"
  run_check "$fixture"
  assert_pass "no annotation → pass"
  teardown_fixture "$fixture"
}

test_allowlist_exclusion() {
  local fixture
  fixture="$(setup_fixture)"
  # Create a non-exception file at the current version.
  create_mapt_yaml "${fixture}/stepactions/foo/0.1/foo.yaml" "v0.14.8" "0.14.8"
  # Create a file at an ALLOWED_EXCEPTIONS path with a different version.
  # This path is in the hardcoded allowlist and should be skipped.
  create_mapt_yaml \
    "${fixture}/tasks/mapt-oci/kind-aws-spot/provision/0.1/kind-aws-provision.yaml" \
    "v0.14.6" "0.14.6"
  run_check "$fixture"
  assert_pass "allowlisted file with different version → pass (excluded)"
  teardown_fixture "$fixture"
}

test_allowlist_annotation_mismatch_excluded() {
  local fixture
  fixture="$(setup_fixture)"
  # Create a non-exception file that is consistent.
  create_mapt_yaml "${fixture}/stepactions/foo/0.1/foo.yaml" "v0.14.8" "0.14.8"
  # Create an allowlisted file with a mismatched annotation — should be excluded
  # from the annotation check too.
  create_mapt_yaml \
    "${fixture}/tasks/mapt-oci/kind-aws-spot/deprovision/0.2/kind-aws-deprovision.yaml" \
    "v0.14.6" "0.14.8"
  run_check "$fixture"
  assert_pass "allowlisted file with annotation mismatch → pass (excluded)"
  teardown_fixture "$fixture"
}

# ── run all tests ────────────────────────────────────────────────────────

echo "=== check-mapt-version.sh tests ==="
test_no_mapt_files
test_consistent_versions
test_version_drift
test_annotation_mismatch
test_no_annotation_ok
test_allowlist_exclusion
test_allowlist_annotation_mismatch_excluded
echo ""
echo "Results: ${PASS} passed, ${FAIL} failed"

if [[ "$FAIL" -gt 0 ]]; then
  exit 1
fi
