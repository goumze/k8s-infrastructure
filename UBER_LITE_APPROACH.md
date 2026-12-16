# Uber-Lite: Feasibility Analysis and Implementation Approach

This document summarises the analysis, decisions, and planned approach for building the Uber-Lite geo-spatial matchmaking system on the existing AWS infrastructure (MSK, EKS with managed Argo CD, ECR, Terraform).

Status: **analysis only. No application code, infrastructure, or CI has been changed.**

---

## 1. Goal

Build the Uber-Lite system from the sysdr Substack course and reference repo (`sysdr/uber-lite`), using **our own Spring Boot implementation** rather than the course code.

- The course's GitHub code has limited support, so the course material is used as a reference only.
- The infrastructure already exists in this repo. Only application logic and observability remain.
- Kafka is AWS MSK (IAM auth, Kafka 3.9.x KRaft, 3 brokers, TLS, port 9098).
- Runtime is EKS with managed Argo CD.
- Language: Java 25. Framework: Spring Boot 3.5.x.

---

## 2. Feasibility Verdict

| Area | Verdict | Notes |
|---|---|---|
| Overall build | **Feasible** | Spring Boot + spring-kafka + Kafka Streams covers every layer of the diagram. |
| Matching engine | **Hardest part** | Kafka Streams state store, punctuation, interactive queries, and H3 partitioning all need care. |
| Infrastructure | **Mostly ready** | MSK, EKS, Argo CD, and ECR exist. Gaps are listed in section 5. |
| Reference code reuse | **Low** | Reference lessons are plain Java/Maven demos with shell scripts, not Spring Boot. |
| Observability | **Feasible** | Micrometer, Prometheus, and Grafana. Choice of managed vs self-hosted is in section 8. |

---

## 3. Architecture Overview

Reference architecture from the Substack course (four layers), mapped to our three services.

```mermaid
flowchart LR
    subgraph Clients
        D["Driver apps / simulator"]
        R["Rider apps"]
    end

    subgraph EKS["EKS (namespace uber-lite, Argo CD managed)"]
        SIM["Service 1: Simulator<br/>(Spring Boot, Kafka producer)"]
        ME["Service 2: Matching engine<br/>(Spring Boot, Kafka Streams)"]
        EDGE["Service 3: Edge gateway<br/>(Spring Boot, WebSocket/STOMP)"]
    end

    subgraph MSK["Amazon MSK (IAM SASL, TLS)"]
        T1[["driver-locations<br/>H3 res-3 partitioning"]]
        T2[["rider-requests"]]
        T3[["match-results"]]
        CL[["uber-lite-matching-driver-store-changelog"]]
    end

    D -->|location updates| EDGE
    R -->|ride requests over WebSocket| EDGE
    SIM -->|produce| T1
    EDGE -->|produce| T1
    EDGE -->|produce| T2
    T1 --> ME
    T2 --> ME
    ME <-->|state changelog| CL
    ME -->|produce| T3
    T3 --> EDGE
    EDGE -->|push matches| R
    EDGE -->|push matches| D
```

### Layer mapping

| Substack layer | Our implementation |
|---|---|
| Ingestion | Simulator and/or edge gateway produce to `driver-locations` and `rider-requests` via `KafkaTemplate`. A custom partitioner or `StreamPartitioner` keys by H3 cell (res 3). |
| Processing (matching) | Kafka Streams topology in the matching engine. Driver state in a RocksDB store backed by `uber-lite-matching-driver-store-changelog`. Punctuation handles stale-driver purge and match timeouts. |
| Query | Interactive queries against the state store for "nearby drivers" lookups. |
| Delivery | Edge gateway consumes `match-results` with `@KafkaListener`, pushes via STOMP/WebSocket. Pause and resume are used for slow consumers. |
| Observability | Actuator and Micrometer endpoints per service, scraped by Prometheus. See section 8. |

### Spatial indexing

- Use `com.uber:h3` (Uber's H3 Java library) rather than the lesson's geohash code.
- Partition `driver-locations` by H3 resolution-3 cell so each Streams task owns a geographic area.

---

## 4. Application Logic Plan

Per service, the minimum scope to deliver:

| Service | Responsibilities | Key Spring/Kafka pieces |
|---|---|---|
| Simulator | Generates synthetic driver location and rider request traffic at a configurable rate. | `KafkaTemplate`, scheduled tasks, custom partitioner |
| Matching engine | Maintains driver state per H3 cell, matches riders to nearby drivers, purges stale drivers, emits results. | Kafka Streams topology, `Processor` API with punctuation, RocksDB store, interactive queries, changelog topic |
| Edge gateway | Accepts driver and rider connections, forwards location and requests to Kafka, pushes match results to clients. | `spring-boot-starter-websocket`, STOMP, `@KafkaListener` with pause/resume, consumer backpressure handling |

Every service also needs:

- Spring Boot Actuator with `health`, `info`, and `prometheus` exposed.
- Kafka clients configured for MSK IAM auth (see section 5).
- Health probes that match the Deployment manifests (currently TCP probes on 8081–8083).

---

## 5. Gaps to Close (Intentional, Provisioned After Logic Is Built)

The user confirmed these gaps are intentional and will be provisioned after the application logic is built.

| Gap | Where it is needed |
|---|---|
| MSK IAM client library `software.amazon.msk:aws-msk-iam-auth` | All three `pom.xml` files |
| `com.uber:h3` library | Matching engine, simulator (if it computes cells) |
| Client config: `security.protocol=SASL_SSL`, `sasl.mechanism=AWS_MSK_IAM` | Spring `application.yml` in each service |
| `KAFKA_BOOTSTRAP_SERVERS` env var (value from `bootstrap_brokers_sasl_iam` output in `modules/kafka_cluster/outputs.tf`) | Deployment manifests under `modules/gitops/apps/*` |
| IAM permissions (`kafka-cluster:*`) for node role or per-service IRSA roles | Terraform (IRSA needs `modules/cluster/eks_oidc_provider.tf`, which exists) |
| Topics `driver-locations`, `rider-requests`, `match-results`, `uber-lite-matching-driver-store-changelog` | Terraform: `modules/kafka_cluster/topics.tf` (topic data) and `modules/kafka_topic` (resource), created by `kafka_cluster/main.tf` with `for_each`. EKS pods reach MSK on port 9098 directly. Apply the MSK cluster before the topics. |
| Actuator Prometheus endpoint exposure | `application.yml` in each service (currently only `health,info`) |

### Notes on existing state

- All three services are skeletons with empty `main` methods and TODO comments.
- Deployments use `replicas: 1` and TCP probes on ports 8081, 8082, and 8083.
- Argo CD creates one Application per service from `modules/gitops/root/templates/uber-lite-apps.yaml`, with automated prune and self-heal, into namespace `uber-lite`.
- ECR repos exist for the three services. CI rewrites `newName` and `newTag` in each `kustomization.yaml`.
- MSK broker security group allows traffic from the node security group. It is not yet confirmed that EKS Auto Mode pods use that group.

### Observation on `terraform.yml` (owned by the user, not to be edited by us)

- The destroy step runs unconditionally on push to `feature/uber_lite_kafka_k8s`.
- The apply step is commented out.
- The user said they will manage this file manually. It is recorded here for awareness only.

---

## 6. Reference Material Used

| Source | Use |
|---|---|
| Substack course diagram (4 layers, Module 7 observability) | Architecture and metrics requirements |
| `github.com/sysdr/uber-lite` (lessons 1 to 5 checked) | Reference only. Plain Java/Maven demos and shell scripts. `lesson4` has a `docker-compose.yml` for local Kafka. Fetched content was truncated, so full contents are unverified. |
| Local `k8s-infrastructure\uber_lite\` | Three Spring Boot skeletons (`pom.xml`, `application.yml`, Dockerfile, empty `main`) |

---

## 7. Kafka Metrics Required by the Course

The Substack observability module calls for these signals. Each one needs a source and a dashboard panel.

| Signal | Source | Notes |
|---|---|---|
| Broker health and throughput | MSK open monitoring (JMX Exporter, Node Exporter) or CloudWatch | Needs open monitoring enabled on the cluster. Cluster-level change. |
| Consumer lag per group | MSK built-in: `OffsetLag`, `MaxOffsetLag`, `SumOffsetLag`, `EstimatedTimeLag`, `EstimatedMaxTimeLag` | Only emitted while the group is `STABLE` or `EMPTY`. Use ASCII group IDs for CloudWatch. |
| Producer and consumer client metrics | Spring Boot Micrometer Kafka binder, exposed on `/actuator/prometheus` | Record send rate, batch size, fetch latency, and similar. |
| Kafka Streams and RocksDB state | Streams Micrometer binding (spring-kafka), exposed on `/actuator/prometheus` | Exact class names to be confirmed during implementation. |
| Application business metrics | Custom Micrometer counters and gauges | Examples: drivers purged, matches per second, WebSocket buffer depth, rider wait time. |

---

## 8. Observability Options

### Option A (chosen direction): Self-hosted Prometheus

Matches the course's in-cluster approach and the user's stated preference.

- **Prometheus** via `kube-prometheus-stack` (Helm chart), managed as an Argo CD Application in `modules/gitops`.
- **Grafana** deployed with the same chart, with dashboards provisioned as code.
- **ServiceMonitor / PodMonitor** resources for the three services and for the MSK open-monitoring endpoints.
- **Alertmanager** for lag and broker alerts, optional at first.
- **Kafka lag**: either the MSK consumer-lag metrics scraped from open monitoring, or `kafka-exporter` / JMX exporter running in-cluster.
- Trade-off: no per-sample cost, but we operate and upgrade Prometheus and Grafana ourselves. Storage needs a PersistentVolume (EBS CSI) with a retention policy.

### Option B: AWS managed stack

- **Amazon Managed Service for Prometheus (AMP)** with the agentless managed scraper for EKS (Terraform `aws_prometheus_scraper`, requires EKS access entries).
- **Amazon Managed Grafana (AMG)** with AMP and CloudWatch data sources.
- **CloudWatch** for MSK consumer-lag metrics and alarms.
- Trade-off: least operations work, but costs per ingested sample and per Grafana user.

### Common to both options

- Micrometer and `/actuator/prometheus` in the Spring apps. This work is the same either way.
- MSK consumer-lag metrics are available through CloudWatch regardless of the choice.

---

## 9. Full Approach Diagram

```mermaid
flowchart TB
    subgraph Phase0["Phase 0: Infra gaps (user-managed Terraform)"]
        G1["Enable MSK open monitoring"]
        G2["IAM policy kafka-cluster:* for node or IRSA roles"]
        G3["Provision topics"]
    end

    subgraph Phase1["Phase 1: Application logic"]
        P1A["Simulator service"]
        P1B["Matching engine: Kafka Streams + H3 + RocksDB"]
        P1C["Edge gateway: WebSocket/STOMP + consumers"]
        P1D["MSK IAM client config in each service"]
    end

    subgraph Phase2["Phase 2: Deployment wiring"]
        D1["KAFKA_BOOTSTRAP_SERVERS in Deployments"]
        D2["Actuator Prometheus endpoint"]
        D3["ServiceMonitor / PodMonitor"]
    end

    subgraph Phase3["Phase 3: Observability"]
        O1["Self-hosted Prometheus via kube-prometheus-stack"]
        O2["Grafana dashboards: broker, consumer lag, Streams, business"]
        O3["Alerts: lag, broker, Streams state"]
    end

    subgraph Phase4["Phase 4: Validation"]
        V1["Local run with docker-compose Kafka"]
        V2["Deploy via Argo CD and CI"]
        V3["Load test with simulator"]
        V4["Verify metrics and lag under load"]
    end

    Phase0 --> Phase1
    Phase1 --> Phase2
    Phase2 --> Phase3
    Phase3 --> Phase4
    P1A --> P1B
    P1C --> P1B
    P1D --> P1A
    P1D --> P1B
    P1D --> P1C
```

---

## 10. Decisions Log

| # | Decision | Status |
|---|---|---|
| 1 | Build with our own Spring Boot logic; the course code is reference only. | Decided |
| 2 | Use Java 25 and Spring Boot 3.5.x. | Decided |
| 3 | Use `com.uber:h3` for spatial indexing, not the lesson's geohash code. | Recommended, pending user confirmation |
| 4 | Infrastructure gaps are provisioned after application logic is built. | Decided |
| 5 | Leave `terraform.yml` to the user. | Decided |
| 6 | Observability: self-hosted Prometheus. | Decided by user, with Grafana choice to confirm |
| 7 | Build order: simulator first, then matching engine, then edge gateway. | Recommended, pending confirmation |

---

## 11. Open Questions

1. Grafana: self-hosted alongside Prometheus, or AMG?
2. Topic creation: Terraform-managed (decided; see section 5).
3. Confirm the exact service names and folder names under `uber_lite\`.
4. Will the simulator run in-cluster as a service or as a local tool?
5. Should MSK open monitoring be enabled now, or once Prometheus is deployed?

---

## 12. Items Still Unverified

- MSK open-monitoring setup details (JMX and Node Exporter ports, enabling on the cluster).
- Whether EKS Auto Mode pods use the node security group to reach MSK.
- Whether MSK auto-creates topics.
- Full contents of the reference repo lessons (fetched output was truncated).
- Exact Micrometer class names for Kafka Streams binding in spring-kafka.
- Maven image tag `maven:3.9-eclipse-temurin-25` in the Dockerfiles.

These should be checked against current documentation before implementation.
