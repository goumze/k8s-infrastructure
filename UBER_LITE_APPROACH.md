# Uber-Lite: Feasibility Analysis and Implementation Approach

This document summarises the analysis, decisions, and planned approach for building the Uber-Lite geo-spatial matchmaking system on the existing AWS infrastructure (MSK, EKS with managed Argo CD, ECR, Terraform).

Status: **Infrastructure stage in progress. Simulator (S4) implemented. Matching engine and edge gateway not started.** See section 0 for the stage tracker.

---

## 0. Stage Tracker (Memory File)

This section is the working memory for the project. Update it whenever a stage changes state.

| Stage | Scope | Status |
|---|---|---|
| S0 | Analysis, feasibility, architecture (sections 1 to 9) | Done |
| S1 | Kafka topics as Terraform (`for_each` over `var.topics`) | Done (validated, not applied) |
| S2 | Pod-level MSK IAM: per-ServiceAccount EKS Pod Identity roles, namespace and ServiceAccounts, Pod Identity associations, `serviceAccountName` in Deployments | Done (validated, not applied) |
| S3 | Apply cluster, then topics, then IAM roles and ServiceAccounts (`terraform apply`) | Pending (user) |
| S4 | Simulator service: MSK IAM client config, H3-keyed producer to `driver-locations` | Done (unit tests pass, not run against MSK) |
| S5 | Matching engine: Kafka Streams (`application.id=uber-lite-matching`), H3, RocksDB, changelog, `enable.auto.commit=false` | Not started |
| S6 | Edge gateway: WebSocket/STOMP, consumer group `uber-lite-websocket-edge`, manual commits | Not started |
| S7 | Actuator Prometheus endpoint, Micrometer Kafka metrics | Not started |
| S8 | Observability: MSK open monitoring, kube-prometheus-stack, ServiceMonitors, Grafana | Not started |
| S9 | Validation: local docker-compose Kafka, Argo CD deploy, load test | Not started |

### Change log

| Date | Stage | Change |
|---|---|---|
| 2026-12-16 | S0 | Mermaid diagrams in sections 3 and 9 quoted so they render. |
| 2026-12-16 | S1 | Created `modules/kafka_topic` (single topic) and `modules/kafka_cluster/providers.tf` (Mongey `kafka` provider, MSK IAM). `modules/kafka_cluster/main.tf` calls `module "kafka_topic"` with `for_each = var.topics`. The `topics` variable is in `modules/kafka_cluster/variables.tf`. `topics.tf` is empty. |
| 2026-12-16 | S1 | Changelog topic renamed to `uber-lite-matching-driver-store-changelog`, following Kafka Streams `<application.id>-<store>-changelog`. |
| 2026-12-16 | S2 | Added `modules/kafka_cluster/iam.tf`: one IRSA role per `kafka_clients` entry, trusted only by `system:serviceaccount:uber-lite:<name>`. Outputs `kafka_client_role_arns`. |
| 2026-12-16 | S2 | Added `main/kafka_clients.tf`: creates the `uber-lite` namespace and ServiceAccounts. Wired OIDC inputs in `main/main.tf`. |
| 2026-12-16 | S2 | Switched pod IAM from IRSA to EKS Pod Identity. `iam.tf` trusts `pods.eks.amazonaws.com`. `kafka_clients.tf` adds `aws_eks_pod_identity_association` per client, and ServiceAccount annotations are removed. OIDC inputs and `namespace` removed from `kafka_cluster`. Auto Mode includes the agent. |
| 2026-12-16 | S2 | Added `serviceAccountName` to the three `modules/gitops/apps/*/deployment.yaml` files. |
| 2026-12-16 | S3 | Topic apply from GitHub Actions timed out on the private broker IPs (`10.0.13.201:9098`). Chose option 3a: MSK subnets moved to the public route table (`modules/network/msk_subnets.tf`, private route table removed). `modules/kafka_cluster/main.tf` adds `connectivity_info` public access, gated by `public_access_enabled` (default `false`, because AWS rejects public access at creation). Enable it in a second apply, which also creates the topics and a public ingress rule on 9198 (MSK public SASL/IAM port) from `0.0.0.0/0`. Port 9098 stays open to VPC clients only. The Kafka provider in `providers.tf` uses the public bootstrap string. `main/` validates. |
| 2026-12-16 | S3 | Security trade-off: brokers are reachable from the internet on 9198, protected only by IAM SASL/TLS. Revisit with a self-hosted runner inside the VPC (option 1) and remove the public access. |
| 2026-12-16 | S3 | Apply failed with `BadRequestException: only clusters with all public subnets support public access`. Cause: the cluster updated before the MSK subnets' route-table associations changed. Fix: `modules/network/outputs.tf` `msk_subnet_ids` now has `depends_on` on the three `aws_route_table_association.msk_*`. Next apply should pass without a targeted two-step. |
| 2026-12-16 | S3 | Superseded the "no two-step" expectation above. Public access is now `var.msk_public_access_enabled` (`main/variables.tf`, default `false`). Public 9198 ingress rule and `kafka_topic` resources are gated on it. Apply sequence: (1) `terraform apply` creates the cluster with no topics. (2) `terraform apply -var msk_public_access_enabled=true` enables public access, then creates topics. Kafka provider `timeout = 60` in `modules/kafka_cluster/providers.tf`. Not yet applied; first-apply provider behaviour with an empty bootstrap string needs a real `terraform plan` to confirm. |
| 2026-12-22 | S3 | Replaced topic creation through the Mongey Kafka provider (which needed public broker access and kept timing out) with `aws kafka create-topic`, a control-plane API that needs no broker connectivity. Removed `modules/kafka_topic`, `modules/kafka_cluster/providers.tf`, `msk_public_access_enabled`, the public 9198 ingress rule, and the `SERVICE_PROVIDED_EIPS` setting. MSK is private again. Topics are created by `terraform_data.topic` in `modules/kafka_cluster/topics.tf`, which runs after the cluster exists. A fallback `describe-topic` makes re-runs succeed. Config changes do not update existing topics. `--configs` is assumed to be base64 of a JSON map, and this is unverified against a real cluster. The CI runner needs an AWS CLI version that has `kafka create-topic`. `main/` validates. Not yet applied. |
 `terraform validate` passes for `modules/kafka_cluster` and `main/`. `terraform fmt -check` is clean. Removed `depends_on` from `module "kafka_cluster"` in `main/main.tf`. Terraform rejects `depends_on` on a module that declares providers. |
| 2026-12-16 | Infra | Spot capacity: added `main/spot_node_pool.tf`, a `karpenter.sh/v1` NodePool `spot` (weight 100, `capacity-type: spot`, `eks.amazonaws.com/default` NodeClass). The built-in on-demand pool stays as fallback. Kept in `main/` because the kubectl provider depends on the cluster outputs (a module-level placement would create a provider cycle). Not yet applied. |
| 2026-12-16 | Infra | Renamed module references from `module.cluster` to `module.eks_cluster` (matches `main/main.tf`) in `providers.tf`, `kafka_clients.tf`, `managed_argocd.tf`, and `spot_node_pool.tf`. |
| 2026-12-16 | S4 | `pom.xml`: added `software.amazon.msk:aws-msk-iam-auth` 2.4.1 and `com.uber:h3` 4.6.0 (versions as properties). |
| 2026-12-16 | S4 | `application.yml`: MSK IAM SASL settings (`SASL_SSL`, `AWS_MSK_IAM`, IAM login module). `KAFKA_SECURITY_PROTOCOL` env var overrides the protocol. Producer: `acks=all`, `compression-type=lz4`, `linger.ms=10`, `max.in.flight.requests.per.connection=1`, JSON values. Added a `simulator.*` block (topic, driver count, H3 resolution, step, tick, bounds). |
| 2026-12-16 | S4 | Simulator uses LLD packages. `model/`: `DriverLocationEvent`, `DriverPosition`, `GeoBounds`. `config/`: `SimulatorProperties`, `SimulatorConfig` (H3Core and path generator beans). `simulation/`: `DriverPathGenerator` (drivers move in straight segments toward random targets inside a bounding box). `geo/`: `H3CellIndexer` facade over H3. `kafka/`: `LocationEventProducer` facade over `KafkaTemplate` (H3 cell is the key). `service/`: `DriverLocationPublisher` (scheduled tick). `util/`: `GeoMath`, `RandomUtils`. |
| 2026-12-16 | S4 | Tests sit in the same packages as their classes: `simulation/DriverPathGeneratorTest` (bounds and step size), `service/DriverLocationPublisherTest` (key equals H3 cell at resolution 7; one event instance per driver is reused across ticks), `kafka/LocationEventProducerTest` (topic and key passed to `KafkaTemplate`), and `kafka/H3PartitionerTest` (same cell gives same partition; partition is unsigned index modulo partition count). `mvn test` passes 6 of 6. |
| 2026-12-16 | S4 | H3 partitioning: `simulator.h3-resolution` set to 7 (lesson value). New `kafka/H3Partitioner` replaces Kafka's default key hash. Producer key remains the H3 address string. |
| 2026-12-22 | S4 | `DriverLocationEvent` is now a mutable class (JSON field names unchanged). `DriverLocationPublisher` keeps one instance per driver in a pool and calls `update()` each tick, avoiding per-tick allocation. Safe because Kafka serializes inside `send`. The publisher is not thread-safe, which is fine for a single `@Scheduled` thread. |
| 2026-12-16 | S4 | Deployment `KAFKA_BOOTSTRAP_SERVERS` not yet wired in `modules/gitops/apps/driver-simulator-service/deployment.yaml`. The MSK bootstrap string is output by Terraform and must be set after apply. Open item. |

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
| Ingestion | Simulator and/or edge gateway produce to `driver-locations` and `rider-requests` via `KafkaTemplate`. A custom Kafka `Partitioner` (`H3Partitioner`) maps the H3 cell (res 7) to a partition. |
| Processing (matching) | Kafka Streams topology in the matching engine. Driver state in a RocksDB store backed by `uber-lite-matching-driver-store-changelog`. Punctuation handles stale-driver purge and match timeouts. |
| Query | Interactive queries against the state store for "nearby drivers" lookups. |
| Delivery | Edge gateway consumes `match-results` with `@KafkaListener`, pushes via STOMP/WebSocket. Pause and resume are used for slow consumers. |
| Observability | Actuator and Micrometer endpoints per service, scraped by Prometheus. See section 8. |

### Spatial indexing

- Use `com.uber:h3` (Uber's H3 Java library) rather than the lesson's geohash code.
- Partition `driver-locations` by H3 resolution-7 cell (via `H3Partitioner`) so each Streams task owns a geographic area.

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
| ~~Pod IAM access (`kafka-cluster:*`) per service~~ | **Done in S2 (Terraform, not applied).** App-side config pending in S4 to S6. Terraform: `modules/kafka_cluster/iam.tf` creates one Pod Identity role per ServiceAccount from the `kafka_clients` variable. `main/kafka_clients.tf` creates the `uber-lite` namespace, the ServiceAccounts, and an `aws_eks_pod_identity_association` per client. Each deployment sets `serviceAccountName`. Produce and consume topics and consumer groups are granted per client. `AlterGroup` allows offset commits. Apps must set `enable.auto.commit=false` and commit manually. Group IDs must match `kafka_clients` (`uber-lite-matching`, `uber-lite-websocket-edge`). |

| ~~Topics~~ **Done in S1, creation moved to AWS CLI in S3.** `driver-locations`, `rider-requests`, `match-results`, `uber-lite-matching-driver-store-changelog`. Data lives in `var.topics` in `modules/kafka_cluster/variables.tf`. Created by `terraform_data.topic` in `modules/kafka_cluster/topics.tf`, which runs `aws kafka create-topic` after the MSK cluster exists. EKS pods reach MSK on port 9098 directly. |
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
        G2["Per-service Pod Identity roles with MSK IAM policy (done in S2, not applied)"]
        G3["Provision topics (done in S1, not applied)"]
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
| 8 | Topics are created by Terraform with `for_each` over `var.topics`, which lives in `modules/kafka_cluster/variables.tf`. | Decided (user) |
| 9 | Changelog topic name is `uber-lite-matching-driver-store-changelog`, per Kafka Streams naming. | Decided |
| 10 | Pod access uses one EKS Pod Identity role per ServiceAccount, not the node role. Replaces the earlier IRSA choice. | Decided (user) |
| 11 | Topic apply runs on GitHub Actions, outside the VPC. Brokers have public access (`SERVICE_PROVIDED_EIPS`) and the Kafka provider uses `bootstrap_brokers_public_sasl_iam`. MSK subnets route to the internet gateway. Pods keep the private bootstrap string. Apply the cluster before the topics and IAM. | Decided (user) |
| 12 | Consumer group IDs are `uber-lite-matching` (Streams `application.id`) and `uber-lite-websocket-edge`. Apps must use these exact values. | Decided (user) |
| 13 | Manual offset commits: `enable.auto.commit=false` in each consuming app. IAM grants `AlterGroup` for commits. | Decided |
| 14 | Terraform creates the `uber-lite` namespace and ServiceAccounts, and the Pod Identity associations, before Argo CD syncs. Argo keeps `CreateNamespace=true`. | Decided |
| 15 | The Terraform identity keeps its existing admin-level access. It needs `eks:CreatePodIdentityAssociation`, `iam:PassRole`, and MSK topic admin rights. No scoped policy is written for now. Pod roles stay limited to produce, consume, and commit. | Decided (user) |
| 16 | Pod Identity over IRSA: the role trusts the service principal `pods.eks.amazonaws.com`, so roles are reusable across clusters, need no OIDC trust edits, and support session tags. Auto Mode includes the Pod Identity agent, so no add-on is needed. Not usable on Fargate. | Decided (user) |
| 17 | H3 resolution for `driver-locations` is 7, per the Substack lesson. Configurable via `simulator.h3-resolution`. | Decided (user request) |
| 18 | Partitioning uses a custom Kafka `Partitioner` (`kafka/H3Partitioner`, wired via `spring.kafka.producer.properties.partitioner.class`). It converts the H3 string key to a long and computes `Long.remainderUnsigned(index, partitionCount)`. Unsigned modulo replaces the lesson's signed `%`, which can go negative for large H3 indexes. | Decided (user request) |
| 19 | Spot: a custom NodePool `spot` (weight 100) with the built-in on-demand pool as fallback. Auto Mode built-in pools cannot use Spot. | Decided (user request) |

---

## 11. Open Questions

1. Grafana: self-hosted alongside Prometheus, or AMG?
2. Topic creation: Terraform-managed (decided; see section 5).
3. Confirm the exact service names and folder names under `uber_lite\`.
4. (Resolved) The simulator runs in-cluster.
5. Should MSK open monitoring be enabled now, or once Prometheus is deployed?

---

## 12. Items Still Unverified

- MSK open-monitoring setup details (JMX and Node Exporter ports, enabling on the cluster).
- Whether EKS Auto Mode pods use the node security group to reach MSK.
- Whether MSK auto-creates topics.
- Full contents of the reference repo lessons (fetched output was truncated).
- Exact Micrometer class names for Kafka Streams binding in spring-kafka.
- Maven image tag `maven:3.9-eclipse-temurin-25` in the Dockerfiles.
- Full `terraform plan` and `apply` for the new topic and IAM resources. Only `validate` and `fmt` were run.
- The IDE error at `modules/kafka_cluster/main.tf` line 71 (`for_each = var.topics`) is still unconfirmed. Validation passes.
- Whether the Mongey `kafka` provider needs the cluster to exist at plan time (it reads bootstrap brokers from the MSK resource).

These should be checked against current documentation before implementation.
