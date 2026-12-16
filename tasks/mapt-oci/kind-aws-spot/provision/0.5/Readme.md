
# Tekton Task: `kind-aws-provision`

**Version:** 0.5

Create a Kind (Kubernetes in Docker) cluster on AWS using the [Mapt CLI](https://github.com/redhat-developer/mapt).
This task is ideal for managing **ephemeral clusters** in Tekton-based CI/CD workflows.

---

## Requirements

- Tekton Pipelines v0.44.x or newer
- Valid AWS credentials stored as a Kubernetes Secret named "konflux-test-infra"

---

## Overview

This task provisions a single-node Kubernetes cluster on AWS using Mapt. It outputs a `kubeconfig` as a Kubernetes Secret for use in later pipeline steps. Optionally, it can also create a Secret with SSH credentials (host, username, id_rsa) for the provisioned VM.

### Changes from 0.4

- mapt image bumped from v0.14.6 to v0.14.8 (fixes AWS Kind provisioning regression, adds bounded kubeconfig wait)
- Kubernetes version default changed from v1.32 to v1.37
- References kind-aws-provisioner StepAction 0.2

### Supported Features

- Spot instance provisioning for cost savings
- Nested virtualization support
- Customizable CPU, memory, and architecture
- Optional timeout for auto-destroy
- Owner-referenced Secret creation for lifecycle management
- Optional SSH credentials Secret (host, username, id_rsa) for VM access

---

## Parameters

| Name                          | Description                                                                 | Default     | Required |
|-------------------------------|-----------------------------------------------------------------------------|-------------|----------|
| `secret-aws-credentials`      | Kubernetes Secret with AWS credentials (`access-key`, `secret-key`, etc.)  | —           | Yes      |
| `id`                          | Unique identifier for the Kind cluster environment                         | —           | Yes      |
| `catalog-url`                 | Git repository URL used to resolve nested StepActions                     | `https://github.com/konflux-ci/tekton-integration-catalog.git` | No |
| `catalog-revision`            | Git revision used to resolve nested StepActions                            | `main`      | No       |
| `cluster-access-secret-name` | Optional: name for the output kubeconfig Secret                             | `''`        | No       |
| `ssh-credentials-secret-name`| Optional: name for the Secret that will store SSH credentials (host, username, id_rsa) for the created VM. If empty, no SSH credentials secret is created. | `''`        | No       |
| `ownerKind`                   | Type of resource owning the Secret (`PipelineRun`, `TaskRun`)               | `PipelineRun`| No       |
| `ownerName`                   | Name of the owning resource                                                 | —           | Yes      |
| `ownerUid`                    | UID of the owning resource                                                  | —           | Yes      |
| `arch`                        | Instance architecture (`x86_64`, `arm64`)                                   | `x86_64`    | No       |
| `cpus`                        | Number of vCPUs to provision                                                | `16`        | No       |
| `memory`                      | Memory in GiB                                                               | `64`        | No       |
| `compute-sizes`               | Comma-separated list of compute sizes, e.g.: `m5a.large,m6a.large` (takes precedence over `arch`, `cpus` and `memory`) | —           | No       |
| `nested-virt`                 | Enable nested virtualization                                                | `false`     | No       |
| `spot`                        | Use spot instances                                                          | `true`      | No       |
| `spot-increase-rate`         | % increase on spot price to improve instance allocation                     | `20`        | No       |
| `spot-eviction-tolerance`    | Minimum spot eviction tolerance (`lowest`, `low`, `medium`, `high`, `highest`) | `lowest` | No       |
| `version`                     | Kubernetes version                                                          | `v1.37`     | No       |
| `tags`                        | AWS resource tags. Tags iac=mapt, k8s-type=kind and cluster-name=$(params.id) are added automatically. | `''`        | No       |
| `debug`                       | Enable verbose output (prints credentials; use with caution)               | `false`     | No       |
| `timeout`                     | Auto-destroy timeout (`1h`, `30m`, etc.)                                    | `''`        | No       |
| `oci-ref`                     | Full OCI artifact reference used for storing logs from the Task's Steps    | —        | Yes       |
| `oci-credentials`             | The secret name containing credentials for container registry where the artifacts will be stored. | —    | Yes       |
| `extra-port-mappings`         | Additional port mappings for the Kind cluster as a JSON array.              | `''`    | No       |
| `harden-control-plane`       | Enable control-plane hardening (increased resource limits). | `false` | No       |
| `apiserver-cpu` | kube-apiserver CPU quantity applied to existing resource fields. | `2000m` | No |
| `apiserver-memory` | kube-apiserver memory quantity. | `4Gi` | No |
| `apiserver-max-inflight` | Maximum concurrent non-mutating API requests. | `800` | No |
| `apiserver-max-mutating-inflight` | Maximum concurrent mutating API requests. | `400` | No |
| `controller-manager-cpu` | kube-controller-manager CPU quantity. | `2000m` | No |
| `controller-manager-memory` | kube-controller-manager memory quantity. | `4Gi` | No |
| `scheduler-cpu` | kube-scheduler CPU quantity. | `2000m` | No |
| `scheduler-memory` | kube-scheduler memory quantity. | `4Gi` | No |
| `etcd-cpu` | etcd CPU quantity. | `3000m` | No |
| `etcd-memory` | etcd memory quantity. | `8Gi` | No |
| `containerd-memory-min` | containerd systemd memory reservation. | `8G` | No |
| `containerd-gomaxprocs` | containerd Go runtime parallelism. | `8` | No |
| `containerd-gomemlimit` | containerd Go runtime memory limit. | `12GiB` | No |
| `containerd-max-concurrent-downloads` | Maximum concurrent image downloads. | `50` | No |
| `max-pods` | Maximum pods allowed on the node. | `350` | No |
| `max-parallel-image-pulls` | Maximum concurrent kubelet image pulls. | `15` | No |
| `coredns-replicas` | Number of CoreDNS replicas. | `3` | No |

---

## Results

| Result                    | Description                                                                 |
|---------------------------|-----------------------------------------------------------------------------|
| `cluster-access-secret`   | Name of the generated Kubernetes Secret containing kubeconfig               |
| `ssh-credentials-secret`  | Name of the Secret containing SSH credentials (host, username, id_rsa). Empty if not requested. |

---

## Permissions Note

The **ServiceAccount** (used to run the Konflux PipelineRun) must have RBAC permissions to manage Secrets in the namespace where the `cluster-access-secret` will be created.

### Suitable for upstream communities

Version 0.5 bumps mapt to v0.14.8 and defaults Kubernetes to v1.37.
See [MIGRATION.md](MIGRATION.md) when upgrading from 0.4.
