# Migration from 0.2 to 0.3

Two optional parameters have been added to allow callers to override the
Git repository and revision used when resolving nested StepActions.

## What changed

| Parameter | Default | Purpose |
|---|---|---|
| `catalog-revision` | `main` | Git revision for StepAction resolution |
| `catalog-url` | `https://github.com/konflux-ci/tekton-integration-catalog.git` | Git repository URL for StepAction resolution |

The defaults preserve existing behavior — no changes are required for
callers that do not need to override StepAction sources.

## Action from users

Update the `pathInRepo` reference from `deprovision/0.2/kind-aws-deprovision.yaml` to
`deprovision/0.3/kind-aws-deprovision.yaml`. No other parameter changes are required
unless you want to override the StepAction resolution source.
