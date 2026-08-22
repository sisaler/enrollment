# floci is a control-plane learning target, not a runtime for the cluster

The repository grows three deployment paths and they are not interchangeable. `deploy/cloudformation/` describes the system to floci, which speaks real AWS wire protocols — that path exists to exercise CloudFormation, IAM, Secrets Manager and SSM against something that really provisions. `deploy/compose/` is the daily loop. `deploy/k8s/` is for kind or k3d, and is the only place anything Kubernetes-shaped is proven.

The BEAM cluster is never run on floci.

## Consequences

A reader finding an AWS emulator in the repository will reasonably assume it is where the system runs locally. It is not, and the reason is structural rather than a matter of polish: floci's EKS is a single k3s node with no managed node groups, and its data services sit on the Docker network with no DNS bridge to the pod network, so a broker advertising itself by its Docker name is unreachable from inside the cluster. Multi-AZ, drain, and partition behaviour cannot be observed there at all.

Two traps come with the CloudFormation path and both are silent. Resource types floci does not implement are accepted, given a stub ARN and reach `CREATE_COMPLETE` having created nothing; and there is no MSK provisioner at all, so a stack containing a broker goes green without one. Templates therefore assert against the resources themselves, never against stack status, and the broker is not described in CloudFormation.

The full evidence is in `docs/research/floci-as-local-aws-deployment.md`, traced to the upstream source.
