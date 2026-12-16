# Migration from 0.4 to 0.5

Update the Task resolver path from
`tasks/mapt-oci/kind-aws-spot/provision/0.4/kind-aws-provision.yaml` to
`tasks/mapt-oci/kind-aws-spot/provision/0.5/kind-aws-provision.yaml`.

Version 0.5 bumps the mapt image from v0.14.6 to v0.14.8 and changes the
default Kubernetes version from `v1.32` to `v1.37`. The `version` parameter
remains available for callers that need a different Kubernetes version.

Task 0.5 references kind-aws-provisioner StepAction 0.2 (mapt v0.14.8).
Task 0.4 remains available on mapt v0.14.6 / Kubernetes v1.32 for callers
that are not yet ready to upgrade.
