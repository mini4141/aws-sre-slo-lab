# SRE SLO Lab on AWS

## The problem

Reliability work needs measurable targets and a rehearsed response. This project runs a small payments API like a production service: two SLOs, burn-rate alerts generated from them, an incident drill that burns the error budget on purpose, a runbook, a generated postmortem, and infrastructure and delivery as code. It runs locally in Docker Compose and kind, and on AWS (EKS) for a short, scripted window that ends with everything destroyed and verified.

## Architecture

```mermaid
flowchart LR
  U[Load script] --> S[FastAPI payments]
  S --> PG[(RDS PostgreSQL)]
  S --> R[(ElastiCache Redis)]
  S --> Q[RabbitMQ] --> W[Worker]
  S -->|OTLP| O[OTel collector]
  O --> PR[Prometheus]
  O --> L[Loki]
  PR --> AM[Alertmanager]
  AM --> WH[Webhook]
  PR --> G[Grafana]
  L --> G
  S -->|IRSA| SQ[SQS checks] --> LA[Lambda] --> S3[(S3 results)]
  LA --> CW[CloudWatch Logs]
```

The service sends metrics, traces and logs to an OpenTelemetry collector. Prometheus scrapes the collector. Rules generated from `slo/slos.yaml` record error ratios over 5m, 30m, 1h and 6h and raise multi-window burn-rate alerts: 14.4x on 5m and 1h pages, 6x on 30m and 6h opens a ticket. Alertmanager posts to a webhook.

Each payment queues two async checks. One goes to RabbitMQ for the in-cluster worker. The other goes to SQS, where a Lambda logs the verdict to CloudWatch Logs and writes it to S3. The service sends to SQS through an IRSA role that may only send to that one queue, so the cluster holds no AWS keys.

Terraform builds the VPC (public subnets, no NAT), EKS with one t3.medium node, RDS, ElastiCache, ECR, S3, IAM and the EKS control-plane log group. One CloudFormation stack holds SQS (with a dead-letter queue), the Lambda, its role and its log group.

## Stack against requirements

| Requirement | Used here | Proof |
|---|---|---|
| Terraform for AWS | VPC, EKS, RDS PostgreSQL db.t4g.micro (private), ElastiCache cache.t4g.micro, ECR, S3, IAM/IRSA, CloudWatch log group (`infra/`) | `proof/phase2-cloud/resources.txt` |
| CloudFormation | SQS + DLQ, Lambda, role, log group (`infra/cfn/async.yaml`), linted locally with cfn-lint | `proof/phase2-cloud/logs/cfn-deploy.txt`, `proof/phase1-local/logs/cfn-lint.txt` |
| EKS, Kubernetes, Helm | one chart for the service, worker, RabbitMQ and the observability stack; kind locally, EKS 1.35 in the cloud | `proof/phase1-local/logs/kind-helm.txt`, `proof/phase2-cloud/logs/pods.txt` |
| SLOs and error budgets | `slo/slos.yaml`, generator, `tools/budget_report.py` | `proof/phase1-local/screenshots/01-slo.png` |
| Burn-rate alerting | generated rules, tested with `promtool` on synthetic series | `proof/phase1-local/logs/promtool-test.txt` |
| Prometheus, Grafana, OpenTelemetry, Loki | `observability/`, SDK in the service | `proof/phase1-local/screenshots/02-grafana.png` |
| Incident response | `scripts/chaos.sh`, runbook, `tools/postmortem.py` | `proof/phase1-local/logs/postmortem.md`, `proof/phase2-cloud/logs/cloud-postmortem.md` |
| CI/CD | GitHub Actions and a Jenkins pipeline in a container, same image and tests | `proof/phase1-local/screenshots/03-ci.png`, `04-jenkins.png` |
| Lambda, serverless | SQS-triggered Lambda (Python 3.12, 128 MB) writing verdicts to S3; the same handler runs locally | `proof/phase2-cloud/logs/lambda-invoke.txt` |
| PostgreSQL, Redis, RabbitMQ | the service, the worker, Testcontainers tests, RDS and ElastiCache in the cloud | `proof/phase1-local/logs/tests-python.txt`, `proof/phase2-cloud/logs/cloud-payment-flow.txt` |
| IAM and tagging | IRSA role limited to one queue, Lambda role limited to its queue, log group and S3 prefix, `Project`/`Ephemeral`/`ManagedBy`/`Owner` tags on everything | `proof/phase2-cloud/resources.txt` |

## What the drill shows

Steady traffic, then 30 percent injected errors:

| | Local | EKS |
|---|---|---|
| Fault on to page received | 1.6 min | 1.6 min |
| Burn rate during the fault | 47.6x | 57.4x |
| 30 day budget used | 0.33 percent | 0.53 percent |
| Fault reverted to alert resolved | 4.1 min | 3.9 min |

Screenshots: [dashboard while the page fires (local)](../proof/phase1-local/screenshots/01-slo.png), [the same on EKS](../proof/phase2-cloud/screenshots/01-cloud-slo.png), [Alertmanager on EKS](../proof/phase2-cloud/screenshots/02-cloud-alert.png), [after recovery](../proof/phase1-local/screenshots/02-grafana.png), [GitHub Actions](../proof/phase1-local/screenshots/03-ci.png), [Jenkins](../proof/phase1-local/screenshots/04-jenkins.png). The postmortem is generated from the drill facts, not written by hand.

During the cloud run the Lambda ran 881 times and wrote 2,668 verdicts to S3. The SQS queue stayed empty, with nothing in flight and nothing in the dead-letter queue.

## What was hard

- **Two clouds, one service.** The async path had to change from a broker-specific SDK to SQS without touching the service's contract. The publisher picks SQS when a queue URL is set and a local RabbitMQ stand-in otherwise. The Lambda handler is the same function the local runner calls.
- **Terraform and CloudFormation side by side.** The IRSA role in Terraform must allow sending to a queue that CloudFormation creates later. The role names the queue ARN by its fixed name, so neither tool depends on the other's state.
- **Proof scripts on the cloud.** The local flow check expected a second RabbitMQ queue that does not exist on EKS. It now reads the SQS depth through the same IRSA role (`sqs:GetQueueAttributes` added).
- **Alert timing.** A real 30 day window cannot be queried with a day of retention. The report shows the burn rate and the budget share of a short lookback, which is how burn-rate alerting reads it anyway. The demo timings (5 s scrape, `for: 1m`) are listed in `docs/DECISIONS.md`.

## Cost

47 minutes of cloud time (15:57Z to 16:44Z, destroyed and verified): EKS control plane, one t3.medium node, RDS db.t4g.micro, ElastiCache cache.t4g.micro, plus a few cents of Lambda, SQS, S3, ECR and CloudWatch Logs. Roughly 0.20 to 0.40 USD.

## Reproduce

```bash
scripts/test-all.sh                       # every local layer, including the drill
scripts/kind-test.sh && scripts/jenkins-run.sh
scripts/capture-proof.sh phase1-local
scripts/deploy.sh                         # Terraform + CloudFormation + image + Helm on EKS (about 20 minutes)
scripts/capture-proof.sh phase2-cloud
scripts/destroy.sh && scripts/verify-destroyed.sh
```
