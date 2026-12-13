# Progress

> Cloud window started 2026-12-13T15:57:09Z (terraform apply in `scripts/deploy.sh`); hard limit 2 h.

## Baseline (before the project was built, 2026-12-13T15:09Z)

- Free space on C: 41 GB (`df -BG`); Docker WSL disk `docker_data.vhdx` 8.16 GB (8,160,018,432 bytes)
- `docker system df`: 3 images (2.842 GB), 3 containers, 10 volumes, build cache 0
- Containers: roblox-trend-analytics-postgres-1, casebook-embeddings, casebook-vector-db
- Networks: bridge, casebook_default, host, kind, none, roblox-trend-analytics_default
- kind clusters: none. Caches: npm 2.1 GB, pip 147 MB, Terraform plugin cache 1.8 GB: aws 5.100.0 and 6.74.0, random 3.9.1 (used as is)
- Toolchain: Terraform 1.17.2, Helm 4.3.2, kind 0.33.0, kubectl 1.36.1, AWS CLI 2.42.1, Docker 29.10.1. Python 3.12 runs in containers.

## Coverage matrix (SPECS section 2)

- [ ] Terraform for AWS infrastructure: `infra/`, `phase2-cloud/resources.txt`
- [ ] CloudFormation: `infra/cfn/async.yaml`, `logs/cfn-deploy.txt`
- [x] EKS and Kubernetes, Helm: `charts/`, `logs/helm-lint.txt`
- [x] SLOs and error budgets: `slo/`, `screenshots/01-slo.png`
- [x] Burn-rate alerting: `observability/rules`, `logs/promtool-test.txt`
- [x] Prometheus, Grafana, OpenTelemetry: `observability/`, `screenshots/02-grafana.png`
- [x] Incident response drill, runbooks, postmortem: `runbooks/`, `scripts/chaos.sh`, `logs/postmortem.md`
- [x] CI/CD with GitHub Actions and Jenkins: `.github/workflows`, `ci/Jenkinsfile`, `screenshots/03-ci.png`
- [ ] Lambda and serverless pieces: `lambda/`, `logs/lambda-invoke.txt`
- [x] PostgreSQL, Redis, RabbitMQ operations: `service/`, `charts/`, `logs/tests-python.txt`
- [x] Python automation: `tools/`, `logs/budget-report.txt`
- [ ] IAM and tagging basics: `infra/iam.tf`, `phase2-cloud/resources.txt`

## Phase 0: scaffold

- [x] Layout, README, PROGRESS, DECISIONS, `.gitignore`, `.gitattributes`, `.env.example`, CI workflow

## Phase 1: local (SPECS section 9)

- [x] `tests/`: pytest, promtool, integration reports
- [x] `logs/`: webhook alert, budget report, postmortem, Jenkins run
- [x] `screenshots/01-slo.png`, `02-grafana.png`, `03-ci.png`
- [x] `scripts/test-all.sh` green, CI green on `main`, `proof/README.md` complete

## Phase 2: cloud (SPECS section 10)

- [ ] `screenshots/01-cloud-slo.png`, `02-cloud-alert.png`
- [ ] `logs/cloud-drill.txt`, `resources.txt`

## Phase 3: destroy (SPECS section 11)

- [ ] `scripts/destroy.sh` and `scripts/verify-destroyed.sh` exit 0; output in `proof/phase3-destroy/`

## Phase 4: write-up

- [ ] `docs/PORTFOLIO.md`, README current, everything pushed
