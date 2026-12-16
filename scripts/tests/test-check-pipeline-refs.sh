#!/usr/bin/env bash
# test-check-pipeline-refs.sh — functional tests for check-pipeline-refs.sh
#
# Creates temporary directory fixtures that mimic the repo layout, runs
# check-pipeline-refs.sh against them, and asserts the expected exit code
# and output.
#
# Usage: bash scripts/tests/test-check-pipeline-refs.sh
set -o errexit -o nounset -o pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
CHECK_SCRIPT="${SCRIPT_DIR}/../check-pipeline-refs.sh"
PASS=0
FAIL=0
OUTPUT=""
LAST_RC=0

# ── helpers ──────────────────────────────────────────────────────────────

setup_fixture() {
  local tmpdir
  tmpdir="$(mktemp -d)"
  mkdir -p "${tmpdir}/scripts" "${tmpdir}/.tekton"
  # Place a symlink so the script's dirname-based REPO_ROOT resolves to tmpdir.
  ln -sf "${CHECK_SCRIPT}" "${tmpdir}/scripts/check-pipeline-refs.sh"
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
  OUTPUT="$(bash "${fixture}/scripts/check-pipeline-refs.sh" 2>&1)" || LAST_RC=$?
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

# ── test cases ───────────────────────────────────────────────────────────

test_no_tekton_files() {
  local fixture
  fixture="$(setup_fixture)"
  # No .tekton/*.yaml files at all — should pass cleanly.
  run_check "$fixture"
  assert_pass "no .tekton files → pass"
  teardown_fixture "$fixture"
}

test_valid_newest_version() {
  local fixture
  fixture="$(setup_fixture)"
  # Create stepaction versions 0.1 and 0.2.
  mkdir -p "${fixture}/stepactions/my-action/0.1"
  mkdir -p "${fixture}/stepactions/my-action/0.2"
  echo "placeholder" > "${fixture}/stepactions/my-action/0.2/my-action.yaml"
  # .tekton file referencing the newest version.
  cat > "${fixture}/.tekton/pr.yaml" <<'YAML'
apiVersion: tekton.dev/v1
kind: PipelineRun
spec:
  pipelineSpec:
    tasks:
      - name: my-task
        taskRef:
          resolver: bundles
          params:
            - name: pathInRepo
              value: stepactions/my-action/0.2/my-action.yaml
YAML
  run_check "$fixture"
  assert_pass "valid newest version ref → pass"
  teardown_fixture "$fixture"
}

test_stale_version_reference() {
  local fixture
  fixture="$(setup_fixture)"
  # Create stepaction versions 0.1 and 0.2.
  mkdir -p "${fixture}/stepactions/my-action/0.1"
  mkdir -p "${fixture}/stepactions/my-action/0.2"
  echo "placeholder" > "${fixture}/stepactions/my-action/0.1/my-action.yaml"
  echo "placeholder" > "${fixture}/stepactions/my-action/0.2/my-action.yaml"
  # .tekton file referencing stale version 0.1.
  cat > "${fixture}/.tekton/pr.yaml" <<'YAML'
apiVersion: tekton.dev/v1
kind: PipelineRun
spec:
  pipelineSpec:
    tasks:
      - name: my-task
        taskRef:
          resolver: bundles
          params:
            - name: pathInRepo
              value: stepactions/my-action/0.1/my-action.yaml
YAML
  run_check "$fixture"
  assert_fail "stale version ref → fail"
  assert_output_contains "stale version error message" "uses version 0.1 but newest is 0.2"
  teardown_fixture "$fixture"
}

test_missing_file_reference() {
  local fixture
  fixture="$(setup_fixture)"
  # .tekton file referencing a file that does not exist.
  cat > "${fixture}/.tekton/pr.yaml" <<'YAML'
apiVersion: tekton.dev/v1
kind: PipelineRun
spec:
  pipelineSpec:
    tasks:
      - name: my-task
        taskRef:
          resolver: bundles
          params:
            - name: pathInRepo
              value: stepactions/nonexistent/0.1/foo.yaml
YAML
  run_check "$fixture"
  assert_fail "missing file ref → fail"
  assert_output_contains "missing file error message" "does not exist"
  teardown_fixture "$fixture"
}

test_non_versioned_path_skipped() {
  local fixture
  fixture="$(setup_fixture)"
  # pathInRepo without a version directory (e.g. a plain file).
  mkdir -p "${fixture}/configs"
  echo "placeholder" > "${fixture}/configs/something.yaml"
  cat > "${fixture}/.tekton/pr.yaml" <<'YAML'
apiVersion: tekton.dev/v1
kind: PipelineRun
spec:
  pipelineSpec:
    tasks:
      - name: my-task
        taskRef:
          resolver: bundles
          params:
            - name: pathInRepo
              value: configs/something.yaml
YAML
  run_check "$fixture"
  assert_pass "non-versioned path skipped → pass"
  teardown_fixture "$fixture"
}

test_flow_style_valid_reference() {
  local fixture
  fixture="$(setup_fixture)"
  # Create a versioned task with version 0.4 as the newest.
  mkdir -p "${fixture}/tasks/mapt-oci/kind-ibm-provision/0.3"
  mkdir -p "${fixture}/tasks/mapt-oci/kind-ibm-provision/0.4"
  echo "placeholder" > "${fixture}/tasks/mapt-oci/kind-ibm-provision/0.4/kind-ibm-provision.yaml"
  # .tekton file using flow-style syntax pointing at the newest version.
  cat > "${fixture}/.tekton/pr.yaml" <<'YAML'
apiVersion: tekton.dev/v1
kind: PipelineRun
spec:
  pipelineSpec:
    tasks:
      - name: provision
        taskRef:
          resolver: git
          params:
            - {name: pathInRepo, value: tasks/mapt-oci/kind-ibm-provision/0.4/kind-ibm-provision.yaml}
YAML
  run_check "$fixture"
  assert_pass "flow-style valid ref → pass"
  teardown_fixture "$fixture"
}

test_flow_style_stale_reference() {
  local fixture
  fixture="$(setup_fixture)"
  # Create versioned tasks 0.3 and 0.4 — reference points at stale 0.3.
  mkdir -p "${fixture}/tasks/mapt-oci/kind-ibm-provision/0.3"
  mkdir -p "${fixture}/tasks/mapt-oci/kind-ibm-provision/0.4"
  echo "placeholder" > "${fixture}/tasks/mapt-oci/kind-ibm-provision/0.3/kind-ibm-provision.yaml"
  echo "placeholder" > "${fixture}/tasks/mapt-oci/kind-ibm-provision/0.4/kind-ibm-provision.yaml"
  # .tekton file using flow-style syntax pointing at stale version.
  cat > "${fixture}/.tekton/pr.yaml" <<'YAML'
apiVersion: tekton.dev/v1
kind: PipelineRun
spec:
  pipelineSpec:
    tasks:
      - name: provision
        taskRef:
          resolver: git
          params:
            - {name: pathInRepo, value: tasks/mapt-oci/kind-ibm-provision/0.3/kind-ibm-provision.yaml}
YAML
  run_check "$fixture"
  assert_fail "flow-style stale ref → fail"
  assert_output_contains "flow-style stale error message" "uses version 0.3 but newest is 0.4"
  teardown_fixture "$fixture"
}

# ── helpers for allowlist testing ──────────────────────────────────────────

# setup_fixture_with_allowlist ENTRY...
# Like setup_fixture, but creates a real copy of check-pipeline-refs.sh with
# the given pathInRepo values added to the ALLOWED_STALE_REFS array.
setup_fixture_with_allowlist() {
  local tmpdir
  tmpdir="$(mktemp -d)"
  mkdir -p "${tmpdir}/scripts" "${tmpdir}/.tekton"
  # Copy (not symlink) so we can patch the allowlist.
  cp "${CHECK_SCRIPT}" "${tmpdir}/scripts/check-pipeline-refs.sh"
  # Build the replacement block with the requested entries.
  local entries=""
  for entry in "$@"; do
    entries="${entries}  ${entry}"$'\n'
  done
  # Replace the placeholder comment with real entries.
  local patched
  patched="$(awk -v entries="${entries}" '
    /# \(none currently\)/ { printf "%s", entries; next }
    { print }
  ' "${tmpdir}/scripts/check-pipeline-refs.sh")"
  printf '%s\n' "${patched}" > "${tmpdir}/scripts/check-pipeline-refs.sh"
  echo "${tmpdir}"
}

# ── allowlist test cases ──────────────────────────────────────────────────

test_allowed_stale_ref_passes() {
  local fixture
  fixture="$(setup_fixture_with_allowlist "stepactions/my-action/0.1/my-action.yaml")"
  # Create versions 0.1 and 0.2; reference points at stale 0.1.
  mkdir -p "${fixture}/stepactions/my-action/0.1"
  mkdir -p "${fixture}/stepactions/my-action/0.2"
  echo "placeholder" > "${fixture}/stepactions/my-action/0.1/my-action.yaml"
  echo "placeholder" > "${fixture}/stepactions/my-action/0.2/my-action.yaml"
  cat > "${fixture}/.tekton/pr.yaml" <<'YAML'
apiVersion: tekton.dev/v1
kind: PipelineRun
spec:
  pipelineSpec:
    tasks:
      - name: my-task
        taskRef:
          resolver: bundles
          params:
            - name: pathInRepo
              value: stepactions/my-action/0.1/my-action.yaml
YAML
  run_check "$fixture"
  assert_pass "allowlisted stale ref → pass (not flagged as error)"
  assert_output_contains "allowlist info message" "allowed"
  teardown_fixture "$fixture"
}

test_allowed_stale_ref_does_not_suppress_other_errors() {
  local fixture
  fixture="$(setup_fixture_with_allowlist "stepactions/pinned/0.1/pinned.yaml")"
  # Allowlisted stale ref → should pass.
  mkdir -p "${fixture}/stepactions/pinned/0.1"
  mkdir -p "${fixture}/stepactions/pinned/0.2"
  echo "placeholder" > "${fixture}/stepactions/pinned/0.1/pinned.yaml"
  echo "placeholder" > "${fixture}/stepactions/pinned/0.2/pinned.yaml"
  # Non-allowlisted stale ref → should still fail.
  mkdir -p "${fixture}/stepactions/other/0.1"
  mkdir -p "${fixture}/stepactions/other/0.2"
  echo "placeholder" > "${fixture}/stepactions/other/0.1/other.yaml"
  echo "placeholder" > "${fixture}/stepactions/other/0.2/other.yaml"
  cat > "${fixture}/.tekton/pr.yaml" <<'YAML'
apiVersion: tekton.dev/v1
kind: PipelineRun
spec:
  pipelineSpec:
    tasks:
      - name: pinned-task
        taskRef:
          resolver: bundles
          params:
            - name: pathInRepo
              value: stepactions/pinned/0.1/pinned.yaml
      - name: other-task
        taskRef:
          resolver: bundles
          params:
            - name: pathInRepo
              value: stepactions/other/0.1/other.yaml
YAML
  run_check "$fixture"
  assert_fail "allowlist does not suppress non-allowlisted errors → fail"
  assert_output_contains "allowlisted ref shows INFO" "allowed"
  assert_output_contains "non-allowlisted ref shows ERROR" "uses version 0.1 but newest is 0.2"
  teardown_fixture "$fixture"
}

# ── run all tests ────────────────────────────────────────────────────────

echo "=== check-pipeline-refs.sh tests ==="
test_no_tekton_files
test_valid_newest_version
test_stale_version_reference
test_missing_file_reference
test_non_versioned_path_skipped
test_flow_style_valid_reference
test_flow_style_stale_reference
test_allowed_stale_ref_passes
test_allowed_stale_ref_does_not_suppress_other_errors
echo ""
echo "Results: ${PASS} passed, ${FAIL} failed"

if [[ "$FAIL" -gt 0 ]]; then
  exit 1
fi
