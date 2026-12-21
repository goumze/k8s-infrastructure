# App-of-apps root
# ArgoCD applies every *.yaml here (directory source, recurse=true). Each file
# is one Application pointing at an addon chart or manifest path.
# Sync waves drive ordering:
#   -1  CRDs (Gateway API, agentgateway CRDs)
#    0  auto-mode-defaults (default StorageClass + IngressClass)
#    1  agentcore-rgds (kro ResourceGraphDefinitions for the AgentCore composite
#        kinds; the ACK + kro controllers are installed by the EKS Capabilities
#        created in terraform/cluster)
#    2  Agent Gateway + agent-gateway-config (needs CRDs)
#    3  LiteLLM (independent)
#    4  financial-services stack (needs Agent Gateway + AgentCore RGDs + LiteLLM)

## Managed Argo CD migration

The Terraform configuration in `main` can create an account-level Identity
Center instance and an EKS-managed Argo CD capability. Both are disabled by
default. The account must not already own an Identity Center instance in
another region; AWS does not allow creating this instance in an Organizations
management account. The instance, user, capability, and managed root release
are protected from accidental Terraform destruction.

1. Store administrator details as a JSON object in the GitHub Actions secret
   `ARGOCD_IDENTITY_ADMIN`, with `user_name`, `display_name`, `given_name`,
   `family_name`, and `email` fields. These details are also stored in
   Terraform state; restrict access to the state bucket. Set the repository
   variable `ENABLE_ARGOCD_IDENTITY` to `true` and review the plan before
   applying. The workflow currently applies every push automatically.
2. Identity Center users created through the API do not receive a password
   automatically. In the Identity Center console, arrange password setup or
   enable self-service verification before relying on this user to sign in.
3. Before cutover, pause the existing self-managed application and
   ApplicationSet controllers, per the
   [AWS migration guidance](https://docs.aws.amazon.com/eks/latest/userguide/argocd-comparison.html#migration-path):

   ```powershell
   kubectl scale statefulset argocd-application-controller -n argocd --replicas=0
   kubectl scale deployment argocd-applicationset-controller -n argocd --replicas=0
   ```

   Check that both controllers have stopped. Keep the existing Helm releases,
   Applications, and CRDs in place for rollback; do not uninstall them during
   cutover. Helm upgrades can restore the old replica counts, so ensure the
   old controllers remain paused until migration is complete.
4. Set `SELF_MANAGED_ARGOCD_PAUSED` and `ENABLE_MANAGED_ARGOCD` repository
   variables to `true`, then review and apply the plan. The confirmation flag
   is an operator assertion, not an automatic check of controller replicas.
   The managed capability uses namespace `argocd-managed`, registers this
   EKS cluster by ARN, and creates a separate root Helm release. Its
   Applications automatically sync. The capability role receives the
   `AmazonEKSClusterAdminPolicy`, which grants full cluster administration;
   replace it with reviewed least-privilege RBAC before production use.
5. Verify the capability, admin login, cluster registration, and every managed
   Application before decommissioning the old installation. Review the
   gateway chart compatibility and unhealthy Applications separately. Do not
   delete the old Applications with their resource finalizers intact: that
   can delete their workloads. Treat rollback and retirement as an explicit
   follow-up, not a Terraform destroy.

For local Terraform runs, supply the corresponding `TF_VAR_` environment
variables or a private tfvars file; never commit administrator details. Keep
the flags and secret configured in CI after activation, or subsequent plans
will attempt to remove protected resources.

## Agent Gateway ALB cutover

Terraform enables EKS Auto Mode compute, block storage, and load balancing
together, as required by AWS. No Auto Mode node pools are configured; existing
managed node groups continue to run workloads and need their existing CoreDNS
deployment. For a new cluster, set Terraform variable
`bootstrap_self_managed_addons` to `false` before creation. Keep it `true` for
the current cluster: changing this immutable setting replaces the cluster.

The `agentgateway-alb` IngressClass and its EKS Auto Mode parameters provision
an internet-facing Application Load Balancer for the gateway. The gateway's
generated Service changes to `ClusterIP`, removing its Classic Load Balancer.
This is a direct cutover: traffic can be interrupted while the ALB is created,
and its DNS name will change. The ALB accepts HTTP on port 8080 without TLS and
checks `/healthz/ready` on port 15021. The financial-services direct public
Ingress is disabled; clients must use the gateway and its authentication.

The CI workflow applies on push. Review a refreshed Terraform plan before
deployment, including any unrelated changes, and confirm the cluster is not
replaced. Argo CD tracks the same branch and can start the cutover before
Terraform finishes enabling Auto Mode. After deployment, check the gateway,
Ingress, and Argo CD applications:

```powershell
kubectl get applications.argoproj.io -n argocd
kubectl get service agent-gateway-proxy -n agentgateway-system
kubectl get ingress agent-gateway-alb -n agentgateway-system
kubectl describe ingress agent-gateway-alb -n agentgateway-system
```

Confirm the Service is `ClusterIP`, the old Classic Load Balancer has been
removed, the ALB targets are healthy, and authenticated application requests
succeed. Update clients or DNS to use the new ALB hostname. The Auto Mode CRD
may appear after Argo CD begins syncing; the gateway configuration Application
retries failed syncs, but requires operator attention if retries are exhausted.

## KRO AgentCore permissions

The EKS capability's default access policy does not allow KRO to manage the
ACK resources composed by the AgentCore graphs. Terraform grants its KRO
identity cluster-wide list/watch on Browser, Memory, and CodeInterpreter
resources, and write access to those resources only in `financial-services`.
After applying, check the AgentCore instances and their conditions:

```powershell
kubectl get agentcorebrowsers,agentcorememories,agentcorecodeinterpreters -n financial-services
kubectl describe agentcorebrowsers -n financial-services
```

The graphs also produce `fs-<agent>-<kind>-outputs` Secrets. Terraform grants
KRO get/list/watch/create/update/patch/delete on Secrets in `financial-services`
only; no cluster-wide Secret access is granted.

The AgentCore RGD Application retains its definitions on deletion or prune.
Terraform owns the same definitions and removes them after the Argo CD
Applications, so KRO can clean up their instances first. This protection must
be synced to the cluster before starting a destroy; it cannot repair an RGD
already deleted by an earlier destroy attempt.
