# kind-ibm-provisioner StepAction

Runs `mapt ibmcloud kind create` directly from the pinned mapt image. It
requires IBM API and COS HMAC credentials in a parent-provided Secret volume,
and writes `host`, `username`, `id_rsa`, and `kubeconfig` to the cluster-info
volume.

The `compute-sizes` parameter is passed to mapt as `--compute-sizes` and
defaults to IBM Flex profile `cxf-24x48`. If it is empty, the StepAction passes
`cpus` and `memory` instead.

## Changes from 0.2

- mapt image bumped from v0.14.6 to v0.14.8 (fixes kubeconfig path regression, adds bounded readiness wait)
- Kubernetes version default changed from v1.34 to v1.37
