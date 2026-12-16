#!/usr/bin/env bash
# test-check-mapt-version.sh — exercises scripts/check-mapt-version.sh against
# a temporary git repository with controlled YAML fixtures.
#
# Each test case sets up a fresh git repo, populates it with YAML files, and
# asserts that the guardrail script exits with the expected code.
#
# Usage:  bash tests/test-check-mapt-version.sh
# Exit 0 if all tests pass; exit 1 on the first failure.
set -o errexit -o nounset -o pipefail

REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SCRIPT_UNDER_TEST="${REPO_ROOT}/scripts/check-mapt-version.sh"

# Scratch area — cleaned up on exit.
WORK_DIR="$(mktemp -d)"
trap 'rm -rf "${WORK_DIR}"' EXIT

pass_count=0
fail_count=0

# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------

# init_fixture DIR — creates a minimal git repo rooted at DIR with the
# guardrail script in place so that it can resolve its own REPO_ROOT.
init_fixture() {
  local dir="$1"
  rm -rf "${dir}"
  mkdir -p "${dir}/scripts"
  cp "${SCRIPT_UNDER_TEST}" "${dir}/scripts/check-mapt-version.sh"
  (cd "${dir}" && git init -q && git add -A && git commit -q -m "init")
}

# add_yaml FIXTURE_DIR RELPATH CONTENT — writes CONTENT to RELPATH inside the
# fixture repo, then stages and commits.
add_yaml() {
  local dir="$1" relpath="$2" content="$3"
  mkdir -p "${dir}/$(dirname "${relpath}")"
  printf '%s\n' "${content}" > "${dir}/${relpath}"
  (cd "${dir}" && git add "${relpath}" && git commit -q -m "add ${relpath}")
}

# run_test NAME EXPECTED_EXIT FIXTURE_DIR — runs the script and checks exit.
run_test() {
  local name="$1" expected="$2" fixture="$3"
  local actual=0
  (cd "${fixture}" && bash scripts/check-mapt-version.sh) >/dev/null 2>&1 || actual=$?
  if [[ "${actual}" -eq "${expected}" ]]; then
    echo "PASS: ${name}"
    pass_count=$((pass_count + 1))
  else
    echo "FAIL: ${name} — expected exit ${expected}, got ${actual}"
    fail_count=$((fail_count + 1))
  fi
}

# ---------------------------------------------------------------------------
# Test cases
# ---------------------------------------------------------------------------

echo "=== test-check-mapt-version.sh ==="

# 1. Consistent versions — should pass
FIXTURE="${WORK_DIR}/consistent"
init_fixture "${FIXTURE}"
add_yaml "${FIXTURE}" "stepactions/kind-aws-provisioner/0.2/kind-aws-provisioner.yaml" \
"apiVersion: tekton.dev/v1alpha1
kind: StepAction
metadata:
  name: kind-aws-provisioner
  annotations:
    mapt/version: \"0.14.8\"
spec:
  image: quay.io/redhat-developer/mapt:v0.14.8@sha256:abcd1234abcd1234abcd1234abcd1234abcd1234abcd1234abcd1234abcd1234"
add_yaml "${FIXTURE}" "stepactions/kind-ibm-provisioner/0.3/kind-ibm-provisioner.yaml" \
"apiVersion: tekton.dev/v1alpha1
kind: StepAction
metadata:
  name: kind-ibm-provisioner
  annotations:
    mapt/version: \"0.14.8\"
spec:
  image: quay.io/redhat-developer/mapt:v0.14.8@sha256:abcd1234abcd1234abcd1234abcd1234abcd1234abcd1234abcd1234abcd1234"
run_test "consistent versions pass" 0 "${FIXTURE}"

# 2. Mismatched image versions — should fail
FIXTURE="${WORK_DIR}/mismatch-image"
init_fixture "${FIXTURE}"
add_yaml "${FIXTURE}" "stepactions/kind-aws-provisioner/0.2/kind-aws-provisioner.yaml" \
"apiVersion: tekton.dev/v1alpha1
kind: StepAction
metadata:
  name: kind-aws-provisioner
  annotations:
    mapt/version: \"0.14.8\"
spec:
  image: quay.io/redhat-developer/mapt:v0.14.8@sha256:abcd1234abcd1234abcd1234abcd1234abcd1234abcd1234abcd1234abcd1234"
add_yaml "${FIXTURE}" "stepactions/kind-ibm-provisioner/0.3/kind-ibm-provisioner.yaml" \
"apiVersion: tekton.dev/v1alpha1
kind: StepAction
metadata:
  name: kind-ibm-provisioner
  annotations:
    mapt/version: \"0.14.7\"
spec:
  image: quay.io/redhat-developer/mapt:v0.14.7@sha256:ffff1234ffff1234ffff1234ffff1234ffff1234ffff1234ffff1234ffff1234"
run_test "mismatched image versions fail" 1 "${FIXTURE}"

# 3. Annotation does not match image tag — should fail
FIXTURE="${WORK_DIR}/ann-mismatch"
init_fixture "${FIXTURE}"
add_yaml "${FIXTURE}" "stepactions/kind-aws-provisioner/0.2/kind-aws-provisioner.yaml" \
"apiVersion: tekton.dev/v1alpha1
kind: StepAction
metadata:
  name: kind-aws-provisioner
  annotations:
    mapt/version: \"0.14.7\"
spec:
  image: quay.io/redhat-developer/mapt:v0.14.8@sha256:abcd1234abcd1234abcd1234abcd1234abcd1234abcd1234abcd1234abcd1234"
run_test "annotation/image mismatch fails" 1 "${FIXTURE}"

# 4. Allowlisted path is skipped — should pass even with old version
FIXTURE="${WORK_DIR}/allowlisted"
init_fixture "${FIXTURE}"
add_yaml "${FIXTURE}" "stepactions/kind-aws-provisioner/0.2/kind-aws-provisioner.yaml" \
"apiVersion: tekton.dev/v1alpha1
kind: StepAction
metadata:
  name: kind-aws-provisioner
  annotations:
    mapt/version: \"0.14.8\"
spec:
  image: quay.io/redhat-developer/mapt:v0.14.8@sha256:abcd1234abcd1234abcd1234abcd1234abcd1234abcd1234abcd1234abcd1234"
add_yaml "${FIXTURE}" "stepactions/kind-aws-provisioner/0.1/kind-aws-provisioner.yaml" \
"apiVersion: tekton.dev/v1alpha1
kind: StepAction
metadata:
  name: kind-aws-provisioner
  annotations:
    mapt/version: \"0.14.6\"
spec:
  image: quay.io/redhat-developer/mapt:v0.14.6@sha256:0000000000000000000000000000000000000000000000000000000000000000"
run_test "allowlisted path skipped" 0 "${FIXTURE}"

# 5. Tag-only image reference (no digest) — should fail
FIXTURE="${WORK_DIR}/tag-only"
init_fixture "${FIXTURE}"
add_yaml "${FIXTURE}" "stepactions/kind-aws-provisioner/0.2/kind-aws-provisioner.yaml" \
"apiVersion: tekton.dev/v1alpha1
kind: StepAction
metadata:
  name: kind-aws-provisioner
  annotations:
    mapt/version: \"0.14.8\"
spec:
  image: quay.io/redhat-developer/mapt:v0.14.8"
run_test "tag-only image reference (no digest) fails" 1 "${FIXTURE}"

# 6. No mapt references at all — should pass (nothing to check)
FIXTURE="${WORK_DIR}/no-mapt"
init_fixture "${FIXTURE}"
add_yaml "${FIXTURE}" "stepactions/other-action/0.1/other.yaml" \
"apiVersion: tekton.dev/v1alpha1
kind: StepAction
metadata:
  name: other-action
spec:
  image: quay.io/example/other:v1.0"
run_test "no mapt references passes" 0 "${FIXTURE}"

# 7. Suffixed tag (prerelease) — should fail
FIXTURE="${WORK_DIR}/suffixed-tag"
init_fixture "${FIXTURE}"
add_yaml "${FIXTURE}" "stepactions/kind-aws-provisioner/0.2/kind-aws-provisioner.yaml" \
"apiVersion: tekton.dev/v1alpha1
kind: StepAction
metadata:
  name: kind-aws-provisioner
  annotations:
    mapt/version: \"0.14.8\"
spec:
  image: quay.io/redhat-developer/mapt:v0.14.8-rc.1@sha256:0000000000000000000000000000000000000000000000000000000000000000"
run_test "suffixed tag (prerelease) fails" 1 "${FIXTURE}"

# 8. Same tag, different digest — should fail
FIXTURE="${WORK_DIR}/wrong-digest"
init_fixture "${FIXTURE}"
add_yaml "${FIXTURE}" "stepactions/kind-aws-provisioner/0.2/kind-aws-provisioner.yaml" \
"apiVersion: tekton.dev/v1alpha1
kind: StepAction
metadata:
  name: kind-aws-provisioner
  annotations:
    mapt/version: \"0.14.8\"
spec:
  image: quay.io/redhat-developer/mapt:v0.14.8@sha256:abcd1234abcd1234abcd1234abcd1234abcd1234abcd1234abcd1234abcd1234"
add_yaml "${FIXTURE}" "stepactions/kind-ibm-provisioner/0.3/kind-ibm-provisioner.yaml" \
"apiVersion: tekton.dev/v1alpha1
kind: StepAction
metadata:
  name: kind-ibm-provisioner
  annotations:
    mapt/version: \"0.14.8\"
spec:
  image: quay.io/redhat-developer/mapt:v0.14.8@sha256:0000000000000000000000000000000000000000000000000000000000000000"
run_test "same tag wrong digest fails" 1 "${FIXTURE}"

# 9. Annotation-only file with stale version — should fail
#    A file has mapt/version 0.14.6 but no image line; canonical is v0.14.8.
FIXTURE="${WORK_DIR}/ann-only-stale"
init_fixture "${FIXTURE}"
add_yaml "${FIXTURE}" "stepactions/kind-aws-provisioner/0.2/kind-aws-provisioner.yaml" \
"apiVersion: tekton.dev/v1alpha1
kind: StepAction
metadata:
  name: kind-aws-provisioner
  annotations:
    mapt/version: \"0.14.8\"
spec:
  image: quay.io/redhat-developer/mapt:v0.14.8@sha256:abcd1234abcd1234abcd1234abcd1234abcd1234abcd1234abcd1234abcd1234"
add_yaml "${FIXTURE}" "tasks/mapt-oci/kind-ibm-deprovision/0.1/kind-ibm-deprovision.yaml" \
"apiVersion: tekton.dev/v1
kind: Task
metadata:
  name: kind-ibm-deprovision
  annotations:
    mapt/version: \"0.14.6\"
spec:
  steps:
    - name: deprovision
      image: registry.redhat.io/openshift4/ose-cli:4.13"
run_test "annotation-only stale version fails" 1 "${FIXTURE}"

# ---------------------------------------------------------------------------
# Summary
# ---------------------------------------------------------------------------

echo ""
echo "Results: ${pass_count} passed, ${fail_count} failed"
if [[ "${fail_count}" -gt 0 ]]; then
  exit 1
fi
