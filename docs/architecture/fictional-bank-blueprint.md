# Fictional Bank: Application Blueprint

This document describes the target architecture of the fictional bank agentic system, the current implementation, and how it is deployed.

Reference diagram: [reference-architecture.png](./reference-architecture.png)

## 1. Overview

The system has two kinds of application:

| Type | Colour in reference | Runtime | Examples |
|---|---|---|---|
| Blue (non-agentic) | Blue | Kubernetes Deployments on EKS Auto Mode | UI, API, PII redaction, Authorisation |
| Green (agentic) | Green | Bedrock AgentCore runtimes, one per agent | Coordinator, Accounts, Transaction, Service agents |

Agentic apps are LangGraph agents using the `amazon.ergo-1.0` model. Each agent is a Docker image in a shared ECR repository. AgentCore Memory, Browser, and Gateway (the MCP server) are shared AgentCore resources.

## 2. Target System Architecture

Derived from the reference diagram. Items marked *planned* are in the reference but not yet implemented.

```mermaid
flowchart LR
    user([Customer]) --> ui[UI chat]
    ui --> api[API]
    ui --> auth_idp[Bank identity provider]
    api --> pii[PII redaction]
    pii -. ApplyGuardrail .-> guardrail[(Bedrock Guardrail - PII filter)]
    api --> coord[Coordinator agent]
    coord --> authz[Authorisation]

    subgraph agents [Agentic layer - Bedrock AgentCore]
        coord --> accounts[Accounts agent]
        coord --> txn[Transaction agent]
        coord --> service[Service agent]
    end

    accounts --> gw_acc[Accounts MCP server]
    txn --> gw_txn[Transactions MCP server]
    service --> gw_svc[Service MCP server]

    gw_acc --> bal[Balance enquiry]
    gw_txn --> txn_det[Transaction details]
    gw_txn --> stmt[Statement request]
    gw_svc --> addr[Change of address]
    gw_svc --> cheque[Cheque book request]
    gw_svc --> kyc[KYC update]

    coord -. shared state .-> session[(Session store - planned)]
    coord -. conversation .-> memory[(AgentCore Memory)]
    agents -. model calls .-> llm[[amazon.ergo-1.0 via Bedrock]]
    eval[Agent evaluation suite - planned] -. evaluates .-> agents

    classDef blue fill:#dbeafe,stroke:#2563eb,color:#000
    classDef green fill:#dcfce7,stroke:#16a34a,color:#000
    classDef planned fill:#f3f4f6,stroke:#6b7280,color:#000
    class ui,api,pii,authz,auth_idp blue
    class coord,accounts,txn,service,gw_acc,gw_txn,gw_svc,memory green
    class session,eval planned
```

## 3. Current Implementation

### 3.1 Components

| Component | Kind | Location | Deployed as |
|---|---|---|---|
| `ui` | Flask stub (blue) | `apps/blue/ui/app.py` | EKS Deployment and Service |
| `api` | Flask stub (blue) | `apps/blue/api/app.py` | EKS Deployment and Service |
| `pii-redaction` | Flask stub (blue), no guardrail call yet | `apps/blue/pii-redaction/app.py` | EKS Deployment and Service |
| PII guardrail | AWS managed (Bedrock Guardrails, sensitive information filter) | Integration with `pii-redaction` deferred to the app phase (`ApplyGuardrail`) | Defined in `modules/pii_guardrail` (Terraform); the pod gets the IRSA role and guardrail ID. Regional availability is still open (Open Item 7) |
| `authorisation` | Flask stub (blue) | `apps/blue/authorisation/app.py` | EKS Deployment and Service |
| `coordinator` | LangGraph agent (green) | `apps/green/coordinator/agent.py` | AgentCore runtime `fictional_bank_coordinator` |
| `accounts-agent` | LangGraph agent (green) | `apps/green/accounts-agent/agent.py` | AgentCore runtime `fictional_bank_accounts` |
| `transaction-agent` | LangGraph agent (green) | `apps/green/transaction-agent/agent.py` | AgentCore runtime `fictional_bank_transactions` |
| `service-agent` | LangGraph agent (green) | `apps/green/service-agent/agent.py` | AgentCore runtime `fictional_bank_service` |
| Memory | AgentCore resource | KRO `AgentCoreMemory` | `fictional_bank_memory` |
| Browser | AgentCore resource | KRO `AgentCoreBrowser` | `fictional_bank_browser` |
| Gateway (MCP server) | AgentCore resource | KRO `AgentCoreGateway` | `fictional-bank-gateway` |
| Capability DB | RDS PostgreSQL 16 (Terraform) | `modules/capability_db`, `main/capability_db.tf` | Private RDS instance `fictional-bank-capability-db`; schema in `apps/capability/migrations` |

### 3.2 Agent Interaction

The coordinator receives the request and delegates to specialist runtimes. It finds their ARNs by runtime name through the `bedrock-agentcore-control` API.

```mermaid
sequenceDiagram
    autonumber
    actor C as Customer
    participant UI as ui (EKS)
    participant API as api (EKS)
    participant PII as pii-redaction (EKS)
    participant GR as Bedrock Guardrail (PII)
    participant CO as Coordinator (AgentCore)
    participant AUTH as authorisation (EKS)
    participant SP as Specialist agent (AgentCore)
    participant GW as Gateway MCP (AgentCore)

    C->>UI: Chat message
    UI->>API: Forward message
    API->>PII: Redact PII
    PII->>GR: ApplyGuardrail (input text)
    GR-->>PII: Masked text and action taken
    PII-->>API: Redacted text
    API->>CO: Invoke runtime
    CO->>AUTH: Check permissions
    AUTH-->>CO: Allowed or denied
    CO->>SP: Delegate by runtime name
    SP->>GW: Call MCP tool
    GW-->>SP: Tool result
    SP-->>CO: Answer
    CO-->>API: Response
    API-->>UI: Response
    UI-->>C: Reply
```

## 4. Infrastructure

### 4.1 AWS Layout

```mermaid
flowchart TB
    subgraph aws [AWS account - ap-south-1]
        subgraph vpc [VPC - fictional-bank]
            subgraph eks [EKS Auto Mode - fictional-bank-k8s]
                ns[[namespace fictional-bank]]
                kar[Karpenter NodePool spot]
                argo[Managed Argo CD capability]
                ack[ACK capability]
                kro[KRO capability]
            end
            subgraph dbsn [DB subnets - private, no internet route]
                rds[(RDS PostgreSQL 16 - capability DB)]
            end
        end
        sm[(Secrets Manager - RDS master password)]
        ecr[(ECR repo fictional-bank)]
        bedrock[Bedrock AgentCore]
        roles[[AgentCore IAM roles - runtime memory browser gateway]]
        s3[(S3 Terraform state - unchanged)]
    end

    argo -->|syncs GitOps| ns
    kro -->|RGDs and instances| bedrock
    ack -->|AgentRuntime CRs| bedrock
    roles -.-> bedrock
    bedrock -->|pull images| ecr
    kar -->|Spot nodes| ns
    ns -. "TCP 5432, planned" .-> rds
    rds -.->|managed master secret| sm
```

Notes:
- Workload nodes are Spot only. Karpenter NodePool `spot` is the only workload pool. The `system` pool holds the cluster system components.
- The capability DB is a single-AZ RDS instance in the private DB subnets. It is provisioned by Terraform, not by Argo CD or ACK/KRO.
- Terraform state stays in the existing S3 backend, unchanged.

### 4.2 GitOps Flow with ARGO

Argo CD syncs the root chart in `modules/gitops/root`. Each addon is one Application, ordered by sync wave.

```mermaid
flowchart LR
    repo[(GitHub repo branch feature/fictional_bank)] --> root[Root chart modules/gitops/root]
    root -->|wave 0| autom[auto-mode-defaults]
    root -->|wave 1| rgds[agentcore-rgds: KRO RGDs]
    root -->|wave 2| res[agentcore-resources: memory, browser, gateway, AgentRuntimes]
    root -->|wave 2| apps[fictional-bank-apps: blue Deployments]
    rgds --> res
```

Each child Application has the `resources-finalizer.argocd.argoproj.io` finalizer. On `terraform destroy`, Helm removes the root Application, and Argo deletes the children and the resources they manage, including the ACK/KRO AgentCore resources. The destroy waits for that cascade. The capability DB is not in this chart, so Terraform removes it directly.

### 4.3 Image Build and Naming

One ECR repository holds every image. Tags are immutable, so every build needs a new tag.

| Image | Platform | Build context | Tag pattern |
|---|---|---|---|
| Green agents | linux/arm64 | `apps/green` with `--build-arg AGENT=<name>` | `green-<agent>-<tag>` |
| Blue apps | linux/amd64 | `apps/` with `--build-arg SERVICE=<name>` | `blue-<svc>-<tag>` |
| Capability apps | linux/amd64 | `apps/` with `--build-arg SERVICE=<name>` and `apps/capability/Dockerfile` | `cap-<svc>-<tag>` |

Build with `apps/build-and-push.ps1 -Tag <tag>`. The script loads images locally by default. Add `-Push` to push to ECR.

In CI (`.github/workflows/terraform.yml`), core infrastructure (`main/`) and the ECR repository (`ecr/`, its own state) run in parallel. The blue and green image builds start once ECR exists. Argo CD syncs the infrastructure ARNs (guardrail ID, IRSA role) when `main/` finishes, so pods may briefly wait on image pulls until the builds push. Builds skip tags that already exist.

### 4.4 Capability Database

The grey capability apps (Balance Enquiry, Transaction Details, Statement Request, Change of Address, Cheque Book Request, KYC Update) are Flask services connected to the MCP servers. They share one relational store: RDS PostgreSQL 16.

- Provisioning: Terraform. The `modules/capability_db` module (called from `main/capability_db.tf`) creates a single-AZ `aws_db_instance` (PostgreSQL 16, `db.t4g.micro`, gp3, encrypted, not publicly accessible, `rds.force_ssl=1`). It also creates the DB subnet group and the security group. The DB is not managed through ACK or KRO. The ACK and KRO capabilities remain for the AgentCore resources only.

```mermaid
flowchart LR
    tf[Terraform main/capability_db.tf] -->|creates| rds[(RDS PostgreSQL 16 - db.t4g.micro, single-AZ)]
    tf -->|creates| sg[Security group - TCP 5432 from EKS and node SGs]
    rds -->|manage_master_user_password| sm[(Secrets Manager)]
    apps[Capability apps, EKS, Argo CD managed] -. TLS 5432 .-> rds
    op[Operator inside VPC] -->|psql 0001 migration| rds
```

#### Capability apps

Six plain Flask REST services (no AI or agent logic) that the future MCP servers call. Source is in `apps/capability/`. Each service is one `app.py`, and they share the `common/` package (DB pool, validation, audit, lookups).

| Service | Endpoints (under `/api/v1`) |
|---|---|
| balance-enquiry | `GET /accounts/<account_number>/balance` |
| transaction-details | `GET /transactions` (filters: `from`, `to`, `limit`), `GET /transactions/<id>` |
| statement-request | `POST /statement-requests`, `GET /statement-requests/<id>` |
| change-of-address | `GET /customers/<id>/addresses`, `POST /customers/<id>/addresses` |
| cheque-book-request | `POST /cheque-book-requests`, `GET /cheque-book-requests/<id>` |
| kyc-update | `GET /customers/<id>/kyc`, `POST /customers/<id>/kyc` |

Every service exposes `GET /healthz`. Writes run in one transaction with an `audit_log` row. Each Deployment runs one image (`cap-<svc>-<tag>`) under the shared `capability` ServiceAccount. That account uses IRSA (`modules/capability_apps`) and can read the RDS master secret. The Helm template is `modules/gitops/addons/fictional-bank-apps/templates/capability.yaml`. Tests run against an embedded Postgres (pgserver): `pytest apps/capability/tests`.
- Instance: deletion protection off, so `terraform destroy` removes RDS. `skip_final_snapshot` is false, so destroy takes a final snapshot named `fictional-bank-capability-db-final`. Set `skip_final_snapshot = true` in `main/capability_db.tf` if you want no snapshot.
- Network access: the security group allows port 5432 only from the EKS managed cluster, custom cluster, and node security groups.
- Master user and password: RDS generates and stores the master password in Secrets Manager (`manage_master_user_password = true`). The password never appears in Terraform state or Git. Terraform outputs `master_user_secret_arn`. Retrieve it with `aws secretsmanager get-secret-value --secret-id <arn>`. The secret JSON holds `username` and `password`.
- Database access: for now the capability apps connect as the master user `capability_admin` to database `capability` on port 5432. A lower-privilege role is a later change.
- PII: the schema stores no raw Aadhaar or PAN values, only last-4 digits and tokens.
- Spot: RDS and Aurora do not support EC2 Spot. Decision: managed RDS, single-AZ. Cost is controlled by instance size and gp3 storage.
- Schema: `apps/capability/migrations/0001_initial_schema.sql`. It holds `customers`, `kyc_records`, `accounts`, `addresses`, `transactions`, `statement_requests`, `cheque_book_requests`, and `audit_log`. It contains no seed data. It is applied manually with `psql` after the instance is available. It is not applied by Terraform or Argo CD.

Why RDS and not Aurora Serverless v2 or DynamoDB: RDS has the lowest idle cost, and the data is relational with constraints. The migration was applied to a `postgres:16` container and verified (one current address per type, verified-at and last-4 checks).

## 5. Key Settings

| Setting | Value |
|---|---|
| Region | `ap-south-1` |
| EKS cluster | `fictional-bank-k8s` |
| Kubernetes namespace | `fictional-bank` |
| ECR repository | `fictional-bank` |
| Git branch for GitOps | `feature/fictional_bank` |
| Model | `amazon.ergo-1.0` |
| Stack name prefix | `fictional-bank` |
| Capability DB | RDS PostgreSQL 16, `db.t4g.micro`, single-AZ, private, database `capability` |

## 6. Open Items

1. Verify the ACK field names and status fields for AgentRuntime, Memory, Browser, and Gateway against the installed CRDs.
2. Pass Memory and Gateway IDs to the agents. AgentRuntime environment variables cannot read Secrets.
3. Confirm `amazon.ergo-1.0` supports Converse tool use, which the coordinator and specialists depend on.
4. Narrow the ACK and KRO capability roles from ClusterAdmin to the minimum needed.
5. Confirm AgentCore runtimes require arm64 images.
6. Build the `session store` and `agent evaluation suite` shown in the reference diagram (planned).
7. Confirm Bedrock Guardrails `ApplyGuardrail` and the sensitive information filter are available in `ap-south-1`, so customer PII does not leave the region. The guardrail and its numbered version are defined in `modules/pii_guardrail` (Terraform), and the `pii-redaction` pod receives its IRSA role and guardrail ID. Wiring the app to call `ApplyGuardrail` is deferred to the app phase. Still open: confirm the PII entity types apply in `ap-south-1` with a real `terraform apply`, add custom regex for Indian identifiers (Aadhaar, PAN), and confirm the BLOCK vs ANONYMIZE policy per entity. Do not log the guardrail response, because its trace contains the original PII value.
8. Create a lower-privilege Postgres role for the capability apps. Deferred: the apps use the master user for now.
9. Production settings: `multiAZ` stays off (decided for now). Deletion protection is off, per the stack-destroy requirement.
10. Spot: decided. Managed RDS only.
11. Schema apply and access: the capability DB is private, so the `0001` migration cannot be run from a laptop or a GitHub-hosted runner. Decide how to reach it (public access restricted to a specific CIDR, or a bastion or port-forward from inside the VPC). Public access also needs the DB moved to public subnets with an internet route, because `publicly_accessible = true` alone does not make a private subnet reachable.
12. Capability API authentication: the apps trust the `X-Actor-Id` header for the audit actor, and no endpoint is authenticated yet. Before the MCP servers call them, decide how callers are authenticated (for example, a service token or mesh identity) and how the actor is derived from it.
13. Capability schema migration is not automated: `0001_initial_schema.sql` must be applied by hand, and the apps fail until it runs (see item 11 for access).

## 7. Roadmap

### 7.1 LLM Gateway (LiteLLM Proxy)

LiteLLM is the single entry point for model calls. It provides provider switching, fallback, and rate limiting. Agents call it with an OpenAI-compatible client, so switching providers is a `config.yaml` change, not an agent change.

```mermaid
flowchart LR
    agents[AgentCore runtimes] -->|OpenAI format, virtual key| litellm[LiteLLM proxy]
    litellm --> bedrock[Bedrock models]
    litellm --> other[Other providers - optional]
    litellm --> pg[(Postgres - keys, spend)]
    litellm --> redis[(Redis - shared rate-limit state)]
```

Design decisions:

- **Deployment:** LiteLLM runs in the EKS cluster as a Deployment, or on ECS Fargate. Choose one and record it here. Expose it only on an internal load balancer.
- **Networking:** AgentCore runtimes use VPC network mode to reach the proxy. Keep the proxy in private subnets.
- **Auth:** Each agent has its own LiteLLM virtual key, stored in AWS Secrets Manager. The proxy uses its IAM role for Bedrock. Agents must not call Bedrock directly.
- **Model aliases:** Agents request logical aliases (for example `chat-premium`, `chat-standard`), never raw model IDs. Confirm `amazon.ergo-1.0` against the Converse tool-use requirement (Open Item 3) before building the alias list.
- **Fallback:** Retry, then cool down the failing deployment, then fall back to the next alias. Use `routing_strategy` and `fallbacks` in `router_settings`.
- **Rate limits:** Set `rpm`/`tpm` per deployment under the Bedrock Service Quotas for each model and region. Set `rpm_limit`/`tpm_limit`/`max_budget` per virtual key. Use Redis once there is more than one proxy replica.
- **Timeouts:** AgentCore request timeout must exceed the LiteLLM total timeout, including retries and fallbacks.
- **Logging:** Do not log request or response content by default, because the data is customer banking data. Redact or disable content logging.

Test plan:

- Force throttling with a low `rpm` on the primary deployment and confirm traffic moves to the fallback.
- Point one deployment at an invalid region and confirm failover.
- Load test with realistic token sizes, since `tpm` limits are usually hit first.
- Check answer quality on fallback models against an evaluation set.

### 7.2 Session Store and Memory

The reference diagram's Session Store covers conversation history and inter-agent shared state. Episodic memory is not shown in the diagram. This roadmap adds it through AgentCore Memory.

Decision: use **AgentCore Memory** for all three memory types.

| Memory type | Implementation | Scope |
|---|---|---|
| Turn-by-turn conversation (short-term) | AgentCore Memory short-term events | One session |
| Inter-agent shared state | AgentCore Memory events | One session or request |
| Long-term / episodic | AgentCore Memory long-term strategies | Per customer, across sessions |

Implemented in `modules/gitops/addons/agentcore-rgds/memory-rgd.yaml`:

- Short-term: `eventExpiryDuration` (default 30 days) keeps raw events for the session.
- Long-term: semantic facts (`/actors/{actorId}/facts`), session summaries (`/actors/{actorId}/sessions/{sessionId}`), and user preferences (`/actors/{actorId}/preferences`).
- Observability (CloudWatch Omni, "enable and use omni"): each AgentRuntime sets `AWS_GENAI_CONTENT_EXTRACTION_OPT_OUT=true` and `OTEL_RESOURCE_ATTRIBUTES=deployment.environment.name=<observabilityStage>`, set in `agentcore-resources/values.yaml`. Tracing uses the account X-Ray trace destination `CloudWatchLogs` (Transaction Search), which is already ACTIVE in ap-south-1.

Requirements and checks before build:

- **Shared state fit:** Confirm event size limits, retention, and how to read specific keys. If shared state needs frequent small updates or exact lookups, move it to DynamoDB and keep AgentCore Memory for conversation and long-term memory.
- **Isolation:** Map namespaces or actor IDs to the customer and session. Test that one customer's memory cannot be retrieved by another.
- **Asynchronous extraction:** Long-term records are generated after events are written. Agents must use short-term events for the current conversation.
- **PII:** Run PII redaction (Bedrock Guardrail `ApplyGuardrail`) before any event is written. Review what the long-term extraction strategies store.
- **Retention and encryption:** Set event expiry and long-term retention to match the data policy. Confirm KMS encryption options.
- **Quotas and region:** Check events per session, records per namespace, and request rates against expected volume. Confirm the region matches the runtimes (`ap-south-1`).

Test plan:

- A short-term event written in a session is readable in the same session immediately.
- A long-term memory written in one session is retrieved in a later session for the same customer.
- A read with another customer's identifier returns nothing.

### 7.3 Build Order

1. Stand up LiteLLM locally with Postgres and Redis (`docker-compose.yml`), and add the `config.yaml` with aliases, fallbacks, and rate limits.
2. Add the virtual-key flow and point one green agent at the proxy.
3. Add the PII redaction step to the write path for memory.
4. Create the AgentCore Memory resource and wire the namespace scheme.
5. Add the test suites from 7.1 and 7.2.
6. Deploy LiteLLM to the chosen target and move remaining agents to the proxy.

### 7.4 Open Questions

1. Which Bedrock models, regions, and fallback chain each agent uses.
2. Expected requests and tokens per minute per agent.
3. ECS Fargate or EKS for the LiteLLM deployment.
4. Whether request and response content may be logged.
