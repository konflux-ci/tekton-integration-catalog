# Migration from 0.4 to 0.5

Update the Task resolver path from
`tasks/mapt-oci/kind-ibm-provision/0.4/kind-ibm-provision.yaml` to
`tasks/mapt-oci/kind-ibm-provision/0.5/kind-ibm-provision.yaml`.

Version 0.5 bumps the mapt image from v0.14.6 to v0.14.8. The Kubernetes
default remains `v1.37` (same as 0.4). The `version` parameter remains
available: `v1.36` and `v1.37` are accepted when `harden-control-plane=true`.

Task 0.5 references kind-ibm-provisioner StepAction 0.3 (mapt v0.14.8).
Task 0.4 remains available on mapt v0.14.6 for callers that are not yet
ready to upgrade.
