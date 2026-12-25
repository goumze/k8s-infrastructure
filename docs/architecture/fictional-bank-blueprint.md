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
| `pii-redaction` | Flask stub (blue) | `apps/blue/pii-redaction/app.py` | EKS Deployment and Service |
| `authorisation` | Flask stub (blue) | `apps/blue/authorisation/app.py` | EKS Deployment and Service |
| `coordinator` | LangGraph agent (green) | `apps/green/coordinator/agent.py` | AgentCore runtime `fictional_bank_coordinator` |
| `accounts-agent` | LangGraph agent (green) | `apps/green/accounts-agent/agent.py` | AgentCore runtime `fictional_bank_accounts` |
| `transaction-agent` | LangGraph agent (green) | `apps/green/transaction-agent/agent.py` | AgentCore runtime `fictional_bank_transactions` |
| `service-agent` | LangGraph agent (green) | `apps/green/service-agent/agent.py` | AgentCore runtime `fictional_bank_service` |
| Memory | AgentCore resource | KRO `AgentCoreMemory` | `fictional_bank_memory` |
| Browser | AgentCore resource | KRO `AgentCoreBrowser` | `fictional_bank_browser` |
| Gateway (MCP server) | AgentCore resource | KRO `AgentCoreGateway` | `fictional-bank-gateway` |

### 3.2 Agent Interaction

The coordinator receives the request and delegates to specialist runtimes. It finds their ARNs by runtime name through the `bedrock-agentcore-control` API.

```mermaid
sequenceDiagram
    autonumber
    actor C as Customer
    participant UI as ui (EKS)
    participant API as api (EKS)
    participant PII as pii-redaction (EKS)
    participant CO as Coordinator (AgentCore)
    participant AUTH as authorisation (EKS)
    participant SP as Specialist agent (AgentCore)
    participant GW as Gateway MCP (AgentCore)

    C->>UI: Chat message
    UI->>API: Forward message
    API->>PII: Redact PII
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
        end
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
```

Notes:
- Workload nodes are Spot only. Karpenter NodePool `spot` is the only workload pool. The `system` pool holds the cluster system components.
- Terraform state stays in the existing S3 backend, unchanged.

### 4.2 GitOps Flow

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

### 4.3 Image Build and Naming

One ECR repository holds every image. Tags are immutable, so every build needs a new tag.

| Image | Platform | Build context | Tag pattern |
|---|---|---|---|
| Green agents | linux/arm64 | `apps/green` with `--build-arg AGENT=<name>` | `green-<agent>-<tag>` |
| Blue apps | linux/amd64 | `apps/` with `--build-arg SERVICE=<name>` | `blue-<svc>-<tag>` |

Build with `apps/build-and-push.ps1 -Tag <tag>`. The script loads images locally by default. Add `-Push` to push to ECR.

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

## 6. Open Items

1. Verify the ACK field names and status fields for AgentRuntime, Memory, Browser, and Gateway against the installed CRDs.
2. Pass Memory and Gateway IDs to the agents. AgentRuntime environment variables cannot read Secrets.
3. Confirm `amazon.ergo-1.0` supports Converse tool use, which the coordinator and specialists depend on.
4. Narrow the ACK and KRO capability roles from ClusterAdmin to the minimum needed.
5. Confirm AgentCore runtimes require arm64 images.
6. Build the `session store` and `agent evaluation suite` shown in the reference diagram (planned).
