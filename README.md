# aws-sre-slo-lab

An SRE reference setup on AWS: a small Python payments service with SLOs, burn-rate alerts, an incident drill with a postmortem, infrastructure as code (Terraform and CloudFormation) and CI/CD (GitHub Actions and Jenkins).

[![ci](https://github.com/mini4141/aws-sre-slo-lab/actions/workflows/ci.yml/badge.svg)](https://github.com/mini4141/aws-sre-slo-lab/actions/workflows/ci.yml)

Proof of everything below is in [proof/README.md](proof/README.md). The write-up is [docs/PORTFOLIO.md](docs/PORTFOLIO.md).

## Architecture

```mermaid
flowchart LR
  U[Load script] --> S[FastAPI payments]
  S --> PG[(PostgreSQL / RDS)]
  S --> R[(Redis / ElastiCache)]
  S --> Q[RabbitMQ] --> W[Worker]
  S -->|OTLP| O[OTel collector]
  O --> PR[Prometheus]
  O --> L[Loki]
  PR --> AM[Alertmanager]
  AM --> WH[Webhook]
  PR --> G[Grafana]
  L --> G
  S --> SQ[SQS checks] --> LA[Lambda] --> S3[(S3 results)]
  LA --> CW[CloudWatch Logs]
```

## Quickstart (Docker Desktop, Git Bash)

```bash
scripts/dev-up.sh          # service, worker, PostgreSQL, Redis, RabbitMQ, collector, Prometheus, Alertmanager, Grafana, Loki
scripts/test-all.sh        # unit, promtool, Testcontainers, Helm lint, terraform validate, cfn-lint, chaos drill (about 15 minutes)
scripts/chaos.sh           # the incident drill alone (about 9 minutes), writes the postmortem
scripts/dev-down.sh        # stop and remove everything
```

Grafana: http://localhost:3000/d/payments-slo (anonymous viewer). Service: http://localhost:8000/docs.

## What is where

| Path | Content |
|---|---|
| `service/` | FastAPI payments service, RabbitMQ worker, OpenTelemetry setup |
| `slo/` | `slos.yaml` (two SLOs) and the generator for the Prometheus rules |
| `observability/` | collector, Prometheus, Alertmanager, Loki, Grafana configs, generated rules and their `promtool` test |
| `runbooks/` | burn-rate runbook and the postmortem template |
| `lambda/` | async check: the Lambda handler (SQS trigger, writes to S3) and the local runner for the same handler |
| `charts/payments/` | Helm chart (service, worker, RabbitMQ, observability stack) |
| `infra/` | Terraform (VPC, EKS, RDS, ElastiCache, ECR, S3, IAM/IRSA, CloudWatch Logs) and `cfn/async.yaml` (SQS and Lambda) |
| `ci/` | Jenkinsfile and a Jenkins image; `.github/workflows/ci.yml` is the GitHub Actions side |
| `tools/` | load generator, fault switch, error budget report, postmortem generator, alert webhook |

## Deploy to AWS and destroy

```bash
aws sts get-caller-identity --profile deployer   # the only profile the scripts use
scripts/deploy.sh           # Terraform + CloudFormation, push the image to ECR, helm install on EKS
scripts/capture-proof.sh phase2-cloud
scripts/destroy.sh && scripts/verify-destroyed.sh
```

Everything runs in `ap-southeast-2`, is tagged `Project=aws-sre-slo-lab` and is meant to exist for under two hours. One run costs well under a US dollar.
