# Multi-Agent FSI Platform on EKS: Architecture

This document covers the high-level design (HLD), low-level design (LLD), request workflow, observability, the split between Terraform-managed and KRO-managed resources, how AWS Resource Graph Definitions (RGDs) and KRO work, how Argo CD reconciles the application, sample test results, the role of Jaeger in tracing, and alternatives and trade-offs (including managed AWS options).

- Cluster: `k8s-agentic-ai-cluster` (EKS, `ap-south-1`)
- Infrastructure code: `main/` (root module) and `modules/` (child modules)
- GitOps code: `modules/multi-agent-fsi-blog/gitops/` (Argo CD root chart) and `modules/multi-agent-fsi-blog/apps/financial-services/` (application)

---

## 1. High-Level Design (HLD)

### 1.1 Purpose

A multi-agent financial advisory service. A client submits a task to `POST /api/v1/advise`. The `financial-api` forwards it to a `financial-advisor` agent. The advisor calls specialist sub-agents (risk, portfolio, market data) that use LLM calls through LiteLLM and tools through an MCP server. Amazon Bedrock AgentCore provides memory, a browser, and a code interpreter.

### 1.2 Context diagram

```mermaid
flowchart LR
    Client[Client / curl / UI] -->|HTTPS :8080| ALB[AWS ALB<br/>idle timeout 300s]
    ALB --> AGW[agentgateway proxy<br/>agentgateway-system]
    AGW -->|JWT authn/authz policies| API[financial-api<br/>financial-services]
    API --> ADV[financial-advisor agent]
    ADV --> SUB[Sub-agents<br/>risk / portfolio / market-data]
    SUB --> LLM[LiteLLM proxy<br/>litellm ns] --> BEDROCK[Amazon Bedrock models]
    SUB --> MCP[financial-tools-mcp]
    SUB --> AC[AgentCore Memory / Browser / Code Interpreter]
    API & ADV & SUB -. OTLP traces .-> JAEGER[Jaeger]
    PODS[Pods stdout] -. Fluent Bit .-> CWL[CloudWatch Logs<br/>/aws/containerinsights/...]
    PODS -. CloudWatch agent .-> CWM[CloudWatch Container Insights metrics]
```

### 1.3 Platform layers

| Layer | What it provides | Managed by |
|---|---|---|
| Network | VPC, public subnets, security groups | Terraform (`modules/network`) |
| Cluster | EKS control plane, managed node pool (Auto Mode defaults), Pod Identity agent, OIDC provider, control-plane log group | Terraform (`modules/cluster`, `modules/iam`) |
| Platform capabilities | ACK and kro EKS Capabilities, CI access entry, per-agent IAM roles and Pod Identity associations | Terraform (`modules/eks_capabilities`) |
| Observability | `amazon-cloudwatch-observability` add-on (Container Insights, Fluent Bit), four container log groups | Terraform (`modules/cloudwatch_observability`) |
| Registry | ECR repository for the financial API image | Terraform (`modules/ecr`) |
| Argo CD | Self-managed Helm install (`modules/argocd`) or AWS-managed Argo CD capability (`main/managed_argocd.tf`) | Terraform |
| Platform add-ons and app | Gateway API CRDs, agentgateway, LiteLLM, Prometheus, AgentCore RGDs, financial services stack | Argo CD (app-of-apps from `gitops/root`) |
| AgentCore resources | Memory, Browser, Code Interpreter per agent | KRO claims rendered by Argo CD, realized by ACK (see section 4) |

### 1.4 Non-functional requirements and decisions

- **Long-running requests.** An advisory call chains sub-agents sequentially. Typical end-to-end time is 90 to 140 seconds. The ALB idle timeout is 300 seconds (set via the `load-balancer-attributes` annotation in `alb-ingress.yaml`). The API timeout is 180 seconds (`TIMEOUT_SECONDS` in `app.py`, `--timeout 200` in the Dockerfile).
- **Logs retained.** Application logs go to CloudWatch with 30-day retention. The control-plane log group has no retention set.
- **Teardown.** `terraform destroy` removes all CloudWatch log groups. Deletion protection is disabled on each group.

---

### 1.5 Repository layout

```mermaid
flowchart TD
    REPO["k8s-infrastructure repo"] --> MAIN["main/ root Terraform<br/>main.tf, managed_argocd.tf"]
    REPO --> MODS["modules/ Terraform child modules"]
    REPO --> MA["modules/multi-agent-fsi-blog"]
    MODS --> TFM["network, iam, cluster, cloudwatch_observability<br/>eks_capabilities, argocd, ecr, identity_center"]
    MA --> ROOT["gitops/root<br/>Argo CD app-of-apps"]
    MA --> ADDONS["gitops/addons<br/>agent-gateway-config, litellm, agentcore-rgds"]
    MA --> APP["apps/financial-services<br/>API, agents, MCP, Terraform"]
    ROOT -. renders Applications .-> ADDONS
    ROOT -. renders Applications .-> APP
```

---

## 2. Low-Level Design (LLD)

### 2.1 Kubernetes namespaces and workloads

| Namespace | Workloads | Source |
|---|---|---|
| `kube-system` | Gateway API CRDs (Application `gateway-api-crds`) | Argo CD wave -1 |
| `agentgateway-system` | agentgateway CRDs, proxy, gateway config (ALB Ingress, routes, backends) | Argo CD waves -1, 2 |
| `default` | Auto Mode defaults | Argo CD wave 0 |
| `agentcore-rgds` | Three kro `ResourceGraphDefinition`s | Argo CD wave 1 |
| `litellm` | LiteLLM proxy | Argo CD wave 3 |
| `prometheus` | Prometheus | Argo CD wave 3 |
| `financial-services` | `financial-api`, `financial-advisor` agents, `financial-tools-mcp`, Gateway policies and routes, AgentCore claims, LiteLLM key secret | Argo CD wave 5 |
| `argocd` / `argocd-managed` | Argo CD (self-managed or managed capability) | Terraform |
| `kro` / ACK | Controllers installed by EKS Capabilities | AWS-managed (Terraform creates the capability) |

### 2.2 Financial-services stack (`apps/financial-services/gitops/financial-services-stack/templates/`)

| Template | Kind(s) | Purpose |
|---|---|---|
| `financial-api.yaml` | ServiceAccount, Service, Deployment, Ingress | HTTP API (`/healthz`, `/api/v1/advise`) |
| `agents-deployment.yaml` | ServiceAccount, Service, Deployment | Per-agent deployments (advisor and sub-agents). Reads `MEMORY_ID` etc. from the claim Secrets. |
| `financial-tools-mcp.yaml` | ServiceAccount, Service, Deployment | MCP tools server (60 s tool timeout) |
| `gateway-routes.yaml` | AgentgatewayBackend, HTTPRoute (x3) | Routes from the agentgateway to the API and sub-agents |
| `gateway-policies.yaml` | AgentgatewayPolicy (x6) | JWT authn/authz (rendered only when the OIDC issuer is set) |
| `agentcore-resources.yaml` | AgentCoreMemory, AgentCoreBrowser, AgentCoreCodeInterpreter | KRO claims (one per enabled agent capability), rendered at sync wave 0 |
| `litellm-api-key.yaml` | Secret | LiteLLM virtual key for the agents |

### 2.3 Key data and identity flows

- **Pod identity.** Pods get AWS credentials through EKS Pod Identity associations. Terraform creates the roles and associations for agents, LiteLLM, and CloudWatch (`eks_capabilities/agents.tf`, `eks_capabilities/litellm.tf`, `cloudwatch_observability/main.tf`).
- **Gateway auth.** agentgateway validates the JWT against the EKS OIDC issuer and JWKS. The JWKS is passed in from Terraform (`eks.jwksJson`).
- **AgentCore IDs.** Each claim writes a Secret (`fs-<agent>-memory-outputs`, etc.) with key `id`. Agent pods read the ID from that Secret (the RGD's `idSecret` resource).

Identity flow for an agent pod (Pod Identity):

```mermaid
sequenceDiagram
    autonumber
    participant Pod as Agent pod
    participant PI as EKS Pod Identity agent
    participant STS as AWS STS
    participant AWS as AWS service (Bedrock, AgentCore)
    Pod->>PI: Request credentials for ServiceAccount
    PI->>STS: Assume role from pod identity association
    STS-->>PI: Temporary credentials
    PI-->>Pod: Credentials
    Pod->>AWS: API call signed with the role
```

Gateway authentication for a client request:

```mermaid
sequenceDiagram
    autonumber
    participant C as Client
    participant G as agentgateway
    participant API as financial-api
    C->>G: Request with bearer token
    G->>G: Validate token against inline JWKS and issuer
    alt token invalid or not authorized
        G-->>C: 401 or 403
    else token valid
        G->>API: Forward request
    end
```

### 2.4 Observability

| Signal | Path | Destination |
|---|---|---|
| Container stdout/stderr | Fluent Bit (add-on) | `/aws/containerinsights/k8s-agentic-ai-cluster/application` |
| Node/dataplane logs | Fluent Bit | `.../dataplane`, `.../host` |
| Performance metrics | CloudWatch agent | `.../performance` log group and CloudWatch metrics (`ContainerInsights` namespace) |
| Control-plane logs | EKS | `/aws/eks/k8s-agentic-ai-cluster/cluster` |
| Traces | OpenTelemetry SDK (OTLP gRPC `:4317`) | Jaeger |

```mermaid
flowchart LR
    subgraph PODS["financial-services pods"]
        API2["financial-api"]
        SA["advisor and sub-agents"]
    end
    API2 -- "stdout JSON logs" --> FB["Fluent Bit"]
    SA -- "stdout JSON logs" --> FB
    API2 -- "OTLP traces" --> JG["Jaeger :4317"]
    SA -- "OTLP traces" --> JG
    FB --> G1["/aws/containerinsights/cluster/application"]
    FB --> G2["/aws/containerinsights/cluster/dataplane"]
    FB --> G3["/aws/containerinsights/cluster/host"]
    CWA["CloudWatch agent"] --> G4["/aws/containerinsights/cluster/performance"]
    CWA --> MET["CloudWatch metrics<br/>ContainerInsights namespace"]
    EKS["EKS control plane"] --> G5["/aws/eks/cluster/cluster"]
```

Log stream naming in the application group: `<instance-id>-application.var.log.containers.<pod>_<namespace>_<container>-<id>.log`. Each record is a JSON envelope with `log`, `time`, and `kubernetes.*` fields. Filter with `{ $.kubernetes.namespace_name = "financial-services" }`.

Known issue: the API also exports logs over OTLP to `jaeger:4317`. Jaeger does not accept OTLP logs, so the API logs `StatusCode.UNIMPLEMENTED`. This is noise. Traces are not affected.

### 2.5 Distributed tracing with Jaeger

**Role.** Jaeger is the trace backend. It receives spans over OTLP, groups them by trace ID, and shows them in the UI as one call tree. One advisory request crosses agentgateway, `financial-api`, the advisor, three sub-agents, the MCP server, and LiteLLM. Logs show what each component did. Traces show where the 90 to 140 seconds went, and which hop failed or stalled. Metrics (Prometheus) show trends but not per-request paths.

**Deployment (as built).**

| Item | Value | Source |
|---|---|---|
| Image | `jaegertracing/all-in-one:1.62.0` (collector, query, and UI in one process) | `gitops/addons/agent-gateway-config/jaeger.yaml` |
| Namespace | `agentgateway-system` | `jaeger.yaml` |
| Ingest | OTLP gRPC on `:4317` (`COLLECTOR_OTLP_ENABLED=true`) | `jaeger.yaml` |
| UI | Port `16686` on the ClusterIP Service. No route in the repo exposes it. | `jaeger.yaml` |
| Storage | All-in-one default, in memory. No `SPAN_STORAGE_TYPE` is set, so traces are lost when the pod restarts. | `jaeger.yaml` |
| Replicas and scheduling | 1 replica, `karpenter.sh/do-not-disrupt` annotation, requests 500m CPU and 1 Gi memory | `jaeger.yaml` |
| Endpoint config | `telemetry.otlpEndpoint: http://jaeger.agentgateway-system.svc.cluster.local:4317` | `apps/financial-services/gitops/financial-services-stack/values.yaml` |

**Span producers.**

| Producer | How it emits spans | Source |
|---|---|---|
| agentgateway proxy | Frontend tracing policy, service name `agent-gateway`, adds `agent.identity` from the `x-agent-identity` header | `gitops/addons/agent-gateway-config/tracing-policy.yaml` |
| `financial-api` | `opentelemetry-instrument` with Flask and requests instrumentation | `apps/financial-services/api/requirements.txt`, `Dockerfile` |
| Advisor and sub-agents | `opentelemetry-instrument` with FastAPI, httpx, and botocore instrumentation | `apps/financial-services/agents/*/requirements.txt`, `Dockerfile` |
| MCP server | `opentelemetry-instrument` with FastAPI instrumentation | `apps/financial-services/mcp-server/requirements.txt`, `Dockerfile` |

The shared `fs.otelEnv` helper sets `OTEL_TRACES_EXPORTER=otlp` and `OTEL_EXPORTER_OTLP_ENDPOINT` from one Helm value. Changing the trace backend therefore needs a values change, not a code change. Metrics go through Prometheus, not OTLP. The API sets `metrics="none"` because multi-worker gunicorn would bind port 9464 once per worker.

---

## 3. Workflow

### 3.1 Infrastructure provisioning (Terraform)

```mermaid
flowchart TD
    A[network] --> B[iam] --> C[cluster + control-plane log group]
    C --> D[cloudwatch_observability<br/>add-on + 4 container log groups]
    C --> E[eks_capabilities<br/>ACK + kro capabilities, CI access]
    C --> F{enable_managed_argocd?}
    F -- no --> G[argocd self-managed Helm<br/>root_apps]
    F -- yes --> H[managed Argo CD capability<br/>+ helm platform-root-managed]
    I[ecr] --> J[push financial API image]
```

Order is driven by `depends_on` in `main/main.tf` and `main/managed_argocd.tf`.

### 3.2 Application delivery (GitOps)

1. Terraform creates the root app (`platform-root`, self-managed) or `platform-root-managed` (managed Argo CD). It passes `basePath`, `destinationServer`, the Git repo and branch, and the ECR URI, EKS OIDC issuer, JWKS, cluster name, and region as values.
2. The root chart renders one Argo CD `Application` per component (see section 5).
3. Each child Application syncs from Git in sync-wave order.
4. Changes to the app go through Git. Argo CD applies them and, with `selfHeal`, reverts manual drift.

### 3.3 Request flow (`POST /api/v1/advise`)

```mermaid
sequenceDiagram
    autonumber
    actor Client
    participant ALB
    participant AGW as agentgateway
    participant API as financial-api
    participant ADV as financial-advisor
    participant SUB as sub-agents
    participant LLM as LiteLLM
    participant MCP as financial-tools-mcp
    participant AC as AgentCore
    Client->>ALB: POST /api/v1/advise with task JSON
    ALB->>AGW: Forward (idle timeout 300 s)
    AGW->>AGW: JWT authn and authz policies
    AGW->>API: Route request
    alt task missing
        API-->>Client: 400
    else task present
        API->>ADV: Start advisory
        loop risk, portfolio, market-data in sequence
            ADV->>SUB: Call sub-agent
            SUB->>LLM: Model calls (2 retries, 120 s timeout)
            SUB->>MCP: Tool calls (60 s timeout)
            SUB->>AC: Memory, browser, code interpreter
            SUB-->>ADV: Result
        end
        ADV-->>API: Combined advisory
        API-->>AGW: 200
        AGW-->>ALB: 200
        ALB-->>Client: 200 after 90 to 140 s
    end
```


1. The client sends a JSON body with a non-empty `task`. The API returns 400 if `task` is missing.
2. The ALB forwards to agentgateway. The gateway checks the JWT and policy, then routes to `financial-api`.
3. `financial-api` calls the advisor. The advisor calls risk, portfolio, and market-data sub-agents one after another.
4. Sub-agents call LiteLLM (120 s timeout, 2 retries) for model calls, call MCP tools (60 s), and use AgentCore Browser for web pages.
5. The API returns the advisory result. Logs go to Fluent Bit and then to CloudWatch. Spans go to Jaeger.

### 3.4 Teardown

```mermaid
flowchart TD
    D["terraform destroy"] --> P1["Argo CD root prunes child Applications"]
    P1 --> P2["financial-services and platform add-ons removed"]
    P2 --> P3["agentcore-rgds kept: Prune=false, Delete=false"]
    D --> L1["Log groups: deletion protection off"]
    L1 --> L2["Log groups and their streams deleted"]
    D --> K1["kro and ACK capabilities kept until root is removed"]
```


`terraform destroy` is designed to remove the CloudWatch log groups (deletion protection is off, so they are deleted with their streams). This takes effect once the change is applied; it is not yet applied to the live state. The `argocd` root app prunes its children. kro and ACK remain until the Argo CD root is removed, to avoid stuck finalizers.

---

## 4. Terraform vs. KRO/RGD-managed resources

### 4.1 Created explicitly by Terraform

| Scope | Resources | Location |
|---|---|---|
| Network | VPC, 3 public subnets, route table and associations, IGW, cluster and node security groups | `modules/network` |
| IAM | Cluster role, node role, policy attachments | `modules/iam` |
| Cluster | `aws_eks_cluster`, control-plane log group, Pod Identity agent add-on, OIDC provider | `modules/cluster` |
| CloudWatch | `amazon-cloudwatch-observability` add-on, CloudWatch agent and Fluent Bit roles and Pod Identity associations, 4 container log groups | `modules/cloudwatch_observability` |
| Platform capabilities | ACK and kro `aws_eks_capability`, their IAM roles, kro RBAC (`kubectl_manifest`), CI access entry | `modules/eks_capabilities/main.tf` |
| Agents | Namespace, ServiceAccount, IAM role and policy, Pod Identity association per agent | `modules/eks_capabilities/agents.tf` |
| LiteLLM | IAM role, policy, Pod Identity association | `modules/eks_capabilities/litellm.tf` |
| AgentCore (raw) | `aws_bedrockagentcore_memory`, `_browser`, `_code_interpreter` (module-based) | `apps/financial-services/terraform/` |
| Agent app IAM | Financial agent role, policy, Pod Identity association | `apps/financial-services/terraform/financial-services-components/main.tf` |
| Argo CD | Self-managed Helm release, `root_apps` Helm release; or managed capability, access policy, cluster secret, platform root | `modules/argocd`, `main/managed_argocd.tf` |
| Registry | ECR repositories (`financial-services-api`, `agents`) | `modules/ecr` |
| Identity Center (optional) | Admin user, group, membership, bootstrap | `modules/identity_center` (gated by `enable_argocd_identity`) |

### 4.2 Created by KRO (via RGDs) and ACK

| Claim (kro kind) | Emitted by RGD | Created resources | Source |
|---|---|---|---|
| `AgentCoreMemory` | `agentcorememory.fsi.aws.example.com` | ACK `Memory` (`bedrockagentcorecontrol.services.k8s.aws`), Secret with key `id` | `gitops/addons/agentcore-rgds/00-rgd-agentcore-memory.yaml` |
| `AgentCoreBrowser` | `agentcorebrowser.fsi.aws.example.com` | ACK `Browser`, Secret with key `id` | `01-rgd-agentcore-browser.yaml` |
| `AgentCoreCodeInterpreter` | `agentcorecodeinterpreter.fsi.aws.example.com` | ACK `CodeInterpreter`, Secret with key `id` | `02-rgd-agentcore-code-interpreter.yaml` |

Claims are rendered by `apps/financial-services/gitops/financial-services-stack/templates/agentcore-resources.yaml`. One claim is created per enabled `agentcore.*` flag for each agent.

Note: the comment in `agentcore-resources.yaml` says the RGD publishes through an ACK `FieldExport`. The RGD files actually emit the Secret directly from kro. The RGD comment says the same thing: the shared `FieldExport` CRD is not available in this environment. Treat the RGD as the source of truth.

### 4.3 Ownership rule

```mermaid
flowchart LR
    subgraph TF["Terraform"]
        T1["VPC, subnets, security groups"]
        T2["EKS cluster, OIDC, control-plane logs"]
        T3["IAM roles and Pod Identity"]
        T4["ACK and kro capabilities"]
        T5["CloudWatch add-on and log groups"]
        T6["ECR repository"]
    end
    subgraph ARGO["Argo CD (from Git)"]
        A1["Platform add-ons"]
        A2["financial-services workloads"]
        A3["KRO claims"]
    end
    subgraph KRO["kro and ACK (reconciled)"]
        K1["ACK Memory, Browser, CodeInterpreter"]
        K2["Secrets holding status id"]
    end
    TF --> ARGO
    ARGO --> KRO
```


- Terraform owns anything with AWS account-level lifecycle, IAM, or the cluster itself.
- KRO owns per-agent AgentCore instances. Their lifecycle follows the claim in Git, and kro/ACK reconcile them.
- Argo CD owns everything inside Kubernetes that is declared in Git.

The two layers overlap in one place. Terraform defines the raw `aws_bedrockagentcore_*` resources for the financial-services components. The GitOps stack also creates ACK-backed AgentCore resources through KRO. Confirm which set is in use before adding more.

---

## 5. How AWS RGDs and KRO work

### 5.1 kro

kro (Kube Resource Orchestrator) lets you define a new Kubernetes API. You write a `ResourceGraphDefinition` (RGD). kro then:

1. Registers a new CRD for the composite kind named in `spec.schema` (here, `AgentCoreMemory` in group `fsi.aws.example.com/v1alpha1`).
2. Builds a dependency graph from `spec.resources`. Each `${...}` expression creates an edge.
3. When a user creates an instance (a claim), kro renders the templates with the claim's `spec` values and applies them in graph order.
4. Waits on `readyWhen` conditions and copies status values back to the instance `status`.

In this repo, the Memory RGD builds this graph:

```mermaid
flowchart LR
    CLAIM[AgentCoreMemory claim<br/>spec: region, name, writeConnectionSecretName] --> MEM[ACK Memory<br/>bedrockagentcorecontrol.services.k8s.aws]
    MEM -- status.id --> SEC[Secret: writeConnectionSecretName<br/>key: id]
    MEM -- readyWhen: ACK.ResourceSynced=True --> SEC
    SEC --> POD[Agent pod env MEMORY_ID]
```

The Secret depends on `memory.status.id`, so kro creates it only after ACK reports the ID.

### 5.2 AWS ACK and the EKS Capability

ACK (AWS Controllers for Kubernetes) turns AWS resources into Kubernetes objects. Its `services.k8s.aws` controllers reconcile these objects against AWS APIs. This environment uses the AWS-managed ACK and kro EKS Capabilities (`modules/eks_capabilities/main.tf`), so Terraform installs the controllers and AWS runs them.

### 5.3 RGD lifecycle in this repo

```mermaid
sequenceDiagram
    autonumber
    participant Argo as Argo CD
    participant K8s as Kubernetes API
    participant KRO as kro controller
    participant ACK as ACK controller
    participant AWS as AWS AgentCore
    participant Pod as Agent pod
    Argo->>K8s: Apply RGDs (wave 1, agentcore-rgds)
    K8s->>KRO: RGD created
    KRO->>K8s: Register CRD AgentCoreMemory
    Argo->>K8s: Apply AgentCoreMemory claim (financial-services)
    K8s->>KRO: Claim created
    KRO->>K8s: Create ACK Memory
    K8s->>ACK: Memory reconciled
    ACK->>AWS: CreateMemory
    AWS-->>ACK: Memory id
    ACK-->>K8s: status id, ACK.ResourceSynced True
    KRO->>K8s: Create Secret with key id
    Pod->>K8s: Read Secret, set MEMORY_ID
```


1. Argo CD syncs `agentcore-rgds` at wave 1. It applies the three RGDs to `agentcore-rgds` namespace with `Prune=false` and `Delete=false`, so claims keep working if this Application is removed.
2. kro serves the composite kinds. `SkipDryRunOnMissingResource=true` lets the sync wait until the kro CRD exists.
3. Argo CD syncs `financial-services` at wave 5. Its `agentcore-resources.yaml` (wave 0 claims) instantiates the kinds.
4. The agents read the `id` key from the Secrets.

---

## 6. Argo CD: setup and reconciliation

### 6.1 Setup

Two modes:

- **Self-managed** (`enable_managed_argocd = false`, default). Terraform installs Argo CD with Helm (`modules/argocd/main.tf`) and creates a `root_apps` Helm release from `gitops/root`.
- **Managed** (`enable_managed_argocd = true`). Terraform creates the AWS Argo CD capability (`main/managed_argocd.tf`) with IAM Identity Center as the identity source. The root chart is installed as `platform-root-managed` into `argocd-managed`. This mode requires Identity Center and pausing the self-managed controllers first.

### 6.2 App-of-apps

Sync order (lower waves first):

```mermaid
flowchart LR
    W0["Wave -1<br/>gateway-api-crds<br/>agentgateway-crds"] --> W1["Wave 0<br/>auto-mode-defaults"]
    W1 --> W2["Wave 1<br/>agentcore-rgds"]
    W2 --> W3["Wave 2<br/>agent-gateway<br/>agent-gateway-config"]
    W3 --> W4["Wave 3<br/>litellm<br/>prometheus"]
    W4 --> W5["Wave 5<br/>financial-services"]
```


The root chart (`gitops/root/templates/`) renders one `Application` per component. Sync waves order them:

| Wave | Application | Path (in Git) | Namespace |
|---|---|---|---|
| -1 | `gateway-api-crds` | `config/crd/standard` | `kube-system` |
| -1 | `agentgateway-crds` | agentgateway chart | `agentgateway-system` |
| 0 | `auto-mode-defaults` | `gitops/addons/auto-mode-defaults` | `default` |
| 1 | `agentcore-rgds` | `gitops/addons/agentcore-rgds` | `agentcore-rgds` |
| 2 | `agent-gateway` | agentgateway | `agentgateway-system` |
| 2 | `agent-gateway-config` | `gitops/addons/agent-gateway-config` | `agentgateway-system` |
| 3 | `litellm` | `gitops/addons/litellm/chart` | `litellm` |
| 3 | `prometheus` | Prometheus | `prometheus` |
| 5 | `financial-services` | `apps/financial-services/gitops/financial-services-stack` | `financial-services` |

### 6.3 Sync policy

Every app uses:

```yaml
syncPolicy:
  automated:
    prune: true      # delete resources removed from Git
    selfHeal: true   # revert live changes to match Git
  syncOptions:
    - CreateNamespace=true
    - ServerSideApply=true
    - RespectIgnoreDifferences=true
```

`agentcore-rgds` also sets `Prune=false` and `Delete=false`, plus retries (10 attempts, 15 s base, 3 min max). The RGDs stay in place while claims reference them.

### 6.4 How reconciliation works

```mermaid
flowchart TD
    G["Git repo, branch feature/aws_eks_cluster_acks_kro"] --> R["Argo CD renders chart with root values"]
    R --> C{"Live state matches rendered manifests?"}
    C -- yes --> OK["Synced and Healthy"]
    C -- no --> S["Automated sync in wave order<br/>prune removes objects deleted from Git"]
    S --> H{"Wave healthy?"}
    H -- no --> W["Wait and retry with backoff"]
    W --> H
    H -- yes --> N["Start next wave"]
    N --> C
    OK --> DR{"Manual kubectl change?"}
    DR -- yes --> SH["selfHeal reverts to Git state"]
    SH --> C
    DR -- no --> OK
```


1. Argo CD polls the Git repo (`https://github.com/goumze/k8s-infrastructure`, branch `feature/aws_eks_cluster_acks_kro`) and renders each chart with the values from the root app.
2. It compares the rendered manifests with live cluster state.
3. If they differ, `automated` sync applies the change. Waves run in order. An Application waits for its wave's resources to be healthy before the next wave starts.
4. With `selfHeal`, a manual `kubectl` change to a managed object is reverted on the next reconcile.
5. With `prune`, objects removed from Git are deleted from the cluster.
6. Argo CD reports health from the resource status. The `financial-services` Application includes the KRO claims, so its health depends on the kro-reconciled AgentCore resources.

### 6.5 Caveat for this environment

The ALB idle timeout change (`alb-ingress.yaml` in `agent-gateway-config`) was applied with `kubectl apply`. It is not committed. Because `agent-gateway-config` is an automated, self-healing Application, the next sync will revert it to the value in Git. To keep the 300-second timeout, commit the change to the tracked branch.

---

## 7. Sample test results

Recorded on the `k8s-agentic-ai-cluster` cluster during the end-to-end run. Timings are wall-clock from the client.

### 7.1 Cluster and workloads

| Check | Result |
|---|---|
| Nodes | 4 nodes Ready |
| `financial-services` pods | Running |
| CloudWatch add-on `amazon-cloudwatch-observability` | ACTIVE |
| Container log groups (`/aws/containerinsights/k8s-agentic-ai-cluster/{application,dataplane,host,performance}`) | Present, retention 30 days |
| Control-plane log group (`/aws/eks/k8s-agentic-ai-cluster/cluster`) | Present, retention none |
| Deletion protection on all five log groups | False |

### 7.2 API tests (via port-forward, bypasses ALB)

| Request | Expected | Result |
|---|---|---|
| `GET /healthz` | 200 | 200 |
| `POST /api/v1/advise` with no `task` | 400 | 400 |

### 7.3 API tests (via ALB)

| Run | Outcome | Latency |
|---|---|---|
| Run 1 (during rollout to image tag `7d6f4b0`) | 200 | 87 s |
| Run 2 (request `c1638000b23f48a18b79aa0871bd6359`, after rollout) | 200 | 135 s |
| Earlier run (ALB idle timeout 300 s) | 200 | 140.1 s, then 118.5 s |
| Before the ALB timeout change (60 s idle timeout) | 504 at 60.09 s | 60.09 s |

Validation through the ALB returned 400.

### 7.4 CloudWatch log verification

- Run 2 (request `c1638000b23f48a18b79aa0871bd6359`): 71 log lines matched the request ID. They include browser-use sub-agent tasks.
- A `go_to_url` timeout to Yahoo Finance was logged as a warning. The run still returned 200.
- Not confirmed: the `gateway responded HTTP 200` log line was missing from runs 1 and 2. Earlier runs had it.
- Container Insights metric `pod_cpu_utilization` has datapoints.
- Jaeger log export errors (`StatusCode.UNIMPLEMENTED` on `jaeger:4317`) are present in the API logs.

### 7.5 Open items

- The 502 seen by the user is not reproduced from the ALB. The 504 at 60 s matched the old timeout. The 300 s setting resolves the timeout path.
- The 118.5 s run had no matching log lines at first. The later 131.5 s run was fully logged.
- Identity Center admin resources are destroyed in Terraform state. They still exist in AWS.
- The ALB timeout change is not committed and will be reverted by Argo CD sync until it is committed.

---

## 8. Alternatives and trade-offs

### 8.1 Tracing backend options

Jaeger is the backend in this build. The alternatives below all accept OTLP, so the apps would not change.

| Option | What it is | Fit for this app | Trade-off |
|---|---|---|---|
| **Jaeger all-in-one, in-cluster, in-memory** (current) | OSS collector, query, and UI in one pod | Simple to run. No AWS cost beyond node resources. Traces stay in the cluster. | Traces are lost on restart. One replica, no HA, no retention policy. The team patches and upgrades it. |
| **Jaeger with durable storage** (Amazon OpenSearch Service or Cassandra as span store) | Production Jaeger topology | Keeps the same UI and OTLP endpoint and adds durability and retention. | Extra managed service cost and IAM or Pod Identity wiring. Index sizing and tuning. |
| **AWS X-Ray** (through the ADOT collector or the X-Ray OTLP endpoint) | Managed trace store with a service map and console | Removes the Jaeger pod. Uses IAM, no storage to run. Matches the CloudWatch-centric logging already in place. | Different UI and query model. Billed per trace recorded and retrieved. Sampling rules move to X-Ray. Changes the OTLP endpoint, and possibly adds an ADOT collector. |
| **CloudWatch Application Signals** | Auto-instrumented service and SLO metrics built on X-Ray traces | The `amazon-cloudwatch-observability` add-on already in `modules/cloudwatch_observability` can be extended to it. | Relies on ADOT auto-instrumentation, so less control over span attributes. Adds metric and trace cost. |
| **Grafana Tempo** (S3 storage) with Grafana, or Amazon Managed Grafana | Trace store with Grafana UI | Pairs with Prometheus for one Grafana view of traces and metrics. | Tempo is self-managed (Amazon Managed Grafana does not run Tempo). Another stateful component, plus S3 lifecycle and IAM. |
| **SaaS APM** (Datadog, Honeycomb) | Hosted backend | Fastest to set up, with strong analysis tooling. | Trace data leaves the AWS account. Per-host or per-event pricing. Needs an approved vendor review. |

### 8.2 Why this build made these choices

| Decision | Choice | Accepted trade-off |
|---|---|---|
| Trace backend | Jaeger in-cluster, on the standard OTLP protocol | No AWS-managed durability. The team operates it. Swapping backends later needs only the `telemetry.otlpEndpoint` value. |
| Trace storage | In-memory (all-in-one default) | Traces are for debugging recent requests, not for audit. A restart clears them. |
| Sampling | agentgateway `randomSampling: "true"` (every request sampled) | Fine at demo volume. Needs a sampling rate before production traffic. |
| Metrics path | Prometheus scrape on `:9464`. The API sets `metrics="none"`. | Metrics are not exported over OTLP, which avoids the per-worker port clash. Two telemetry paths to run. |
| Logs path | stdout to Fluent Bit and CloudWatch. OTLP log export is still configured. | The OTLP log export to Jaeger fails with `UNIMPLEMENTED` and adds noise (section 2.4). It should be disabled. |
| Request model | Sub-agents called sequentially | Simple, and traces read in order. Latency is 90 to 140 s, which needs the 300 s ALB idle timeout and 180 s API timeout. |
| Gateway | agentgateway for JWT authn and authz, per-agent authorization, and tracing | Extra proxy hop and CRDs to operate. Gives one policy and trace point for agent traffic. |
| Model access | LiteLLM proxy in front of Bedrock | Shared keys, usage tracking, and one model endpoint. Adds a stateful component to run. |
| Argo CD | Self-managed by default. AWS-managed capability optional (`enable_managed_argocd`). | Self-managed avoids a hard IAM Identity Center dependency. The team patches Argo CD itself. |
| Agent resources | KRO and ACK claims for AgentCore (Memory, Browser, Code Interpreter) | Per-agent resources in Git. Overlaps with raw Terraform resources (section 4.3), so one set must be retired. |
| Managed AWS services used | EKS (Auto Mode defaults), Pod Identity, Bedrock and AgentCore, CloudWatch Container Insights, ECR | Less to run. Costs are tied to usage. Some services are regional and newer, so availability needs checking per region. |
| Self-hosted in cluster | Jaeger, Prometheus, LiteLLM, agentgateway, Argo CD (optional) | Full control and no per-service AWS charge. Each needs upgrades, backups, and capacity. Managed equivalents (AMP, Managed Grafana, X-Ray) would cut this work. |

Swapping Jaeger for X-Ray is mostly an endpoint change. Swapping in-cluster Prometheus for Amazon Managed Service for Prometheus also needs a remote-write agent or collector. Either way, check cost, retention, and the query and UI tooling the team uses first.

