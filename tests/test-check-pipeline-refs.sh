#!/usr/bin/env bash
# test-check-pipeline-refs.sh — exercises scripts/check-pipeline-refs.sh
# against a temporary git repository with controlled YAML fixtures.
#
# Each test case sets up a fresh repo with .tekton/ YAML and versioned
# task/stepaction directories, then asserts the expected exit code.
#
# Usage:  bash tests/test-check-pipeline-refs.sh
# Exit 0 if all tests pass; exit 1 on the first failure.
set -o errexit -o nounset -o pipefail

REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SCRIPT_UNDER_TEST="${REPO_ROOT}/scripts/check-pipeline-refs.sh"

# Scratch area — cleaned up on exit.
WORK_DIR="$(mktemp -d)"
trap 'rm -rf "${WORK_DIR}"' EXIT

pass_count=0
fail_count=0

# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------

# init_fixture DIR — creates a minimal git repo with the guardrail script.
init_fixture() {
  local dir="$1"
  rm -rf "${dir}"
  mkdir -p "${dir}/scripts"
  cp "${SCRIPT_UNDER_TEST}" "${dir}/scripts/check-pipeline-refs.sh"
  (cd "${dir}" && git init -q && git add -A && git commit -q -m "init")
}

# add_file FIXTURE_DIR RELPATH CONTENT — writes, stages, and commits.
add_file() {
  local dir="$1" relpath="$2" content="$3"
  mkdir -p "${dir}/$(dirname "${relpath}")"
  printf '%s\n' "${content}" > "${dir}/${relpath}"
  (cd "${dir}" && git add "${relpath}" && git commit -q -m "add ${relpath}")
}

# run_test NAME EXPECTED_EXIT FIXTURE_DIR — runs the script and checks exit.
run_test() {
  local name="$1" expected="$2" fixture="$3"
  local actual=0
  (cd "${fixture}" && bash scripts/check-pipeline-refs.sh) >/dev/null 2>&1 || actual=$?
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

echo "=== test-check-pipeline-refs.sh ==="

# 1. pathInRepo points at an existing file at the newest version — should pass
FIXTURE="${WORK_DIR}/valid-ref"
init_fixture "${FIXTURE}"
add_file "${FIXTURE}" "tasks/linters/yamllint/0.1/yamllint.yaml" "apiVersion: tekton.dev/v1"
add_file "${FIXTURE}" ".tekton/test.yaml" \
"apiVersion: tekton.dev/v1
kind: PipelineRun
spec:
  pipelineSpec:
    tasks:
      - name: yamllint
        taskRef:
          resolver: git
          params:
            - name: pathInRepo
              value: tasks/linters/yamllint/0.1/yamllint.yaml"
run_test "valid pathInRepo at newest version passes" 0 "${FIXTURE}"

# 2. pathInRepo points at a file that does not exist — should fail
FIXTURE="${WORK_DIR}/missing-file"
init_fixture "${FIXTURE}"
add_file "${FIXTURE}" "tasks/linters/yamllint/0.1/yamllint.yaml" "apiVersion: tekton.dev/v1"
add_file "${FIXTURE}" ".tekton/test.yaml" \
"apiVersion: tekton.dev/v1
kind: PipelineRun
spec:
  pipelineSpec:
    tasks:
      - name: yamllint
        taskRef:
          resolver: git
          params:
            - name: pathInRepo
              value: tasks/linters/yamllint/0.1/nonexistent.yaml"
run_test "pathInRepo to missing file fails" 1 "${FIXTURE}"

# 3. pathInRepo uses an older version when a newer one exists — should fail
FIXTURE="${WORK_DIR}/stale-version"
init_fixture "${FIXTURE}"
add_file "${FIXTURE}" "tasks/linters/yamllint/0.1/yamllint.yaml" "apiVersion: tekton.dev/v1"
add_file "${FIXTURE}" "tasks/linters/yamllint/0.2/yamllint.yaml" "apiVersion: tekton.dev/v1"
add_file "${FIXTURE}" ".tekton/test.yaml" \
"apiVersion: tekton.dev/v1
kind: PipelineRun
spec:
  pipelineSpec:
    tasks:
      - name: yamllint
        taskRef:
          resolver: git
          params:
            - name: pathInRepo
              value: tasks/linters/yamllint/0.1/yamllint.yaml"
run_test "stale version reference fails" 1 "${FIXTURE}"

# 4. pathInRepo uses the newest of multiple versions — should pass
FIXTURE="${WORK_DIR}/newest-version"
init_fixture "${FIXTURE}"
add_file "${FIXTURE}" "tasks/linters/yamllint/0.1/yamllint.yaml" "apiVersion: tekton.dev/v1"
add_file "${FIXTURE}" "tasks/linters/yamllint/0.2/yamllint.yaml" "apiVersion: tekton.dev/v1"
add_file "${FIXTURE}" ".tekton/test.yaml" \
"apiVersion: tekton.dev/v1
kind: PipelineRun
spec:
  pipelineSpec:
    tasks:
      - name: yamllint
        taskRef:
          resolver: git
          params:
            - name: pathInRepo
              value: tasks/linters/yamllint/0.2/yamllint.yaml"
run_test "newest version reference passes" 0 "${FIXTURE}"

# 5. No pathInRepo references in .tekton/ — should pass (nothing to check)
FIXTURE="${WORK_DIR}/no-refs"
init_fixture "${FIXTURE}"
add_file "${FIXTURE}" ".tekton/test.yaml" \
"apiVersion: tekton.dev/v1
kind: PipelineRun
spec:
  pipelineSpec:
    tasks:
      - name: simple-task
        taskSpec:
          steps:
            - image: alpine
              script: echo hello"
run_test "no pathInRepo references passes" 0 "${FIXTURE}"

# 6. No .tekton/ directory at all — should pass
FIXTURE="${WORK_DIR}/no-tekton"
init_fixture "${FIXTURE}"
run_test "no .tekton directory passes" 0 "${FIXTURE}"

# ---------------------------------------------------------------------------
# Summary
# ---------------------------------------------------------------------------

echo ""
echo "Results: ${pass_count} passed, ${fail_count} failed"
if [[ "${fail_count}" -gt 0 ]]; then
  exit 1
fi
