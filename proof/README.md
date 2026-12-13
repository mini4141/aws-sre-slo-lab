# Proof index

Every artifact is captured by `scripts/capture-proof.sh` (and the test, kind and Jenkins scripts) from the running system. The account id, the deployer's IP, passwords and tokens are redacted in cloud output.

## Phase 1: local (Docker Compose, plus kind and Jenkins)

| Artifact | What it proves |
|---|---|
| `phase1-local/screenshots/01-slo.png` | Grafana SLO dashboard while the page alert fires: burn rate 36.2x on the 5m window, 5 percent of the 30 day budget used in the last hour, 1 firing alert, the error ratio crossing the 7.2 percent threshold |
| `phase1-local/screenshots/02-grafana.png` | The same dashboard after the fault is reverted: error ratio falls back, 503s stop, Loki shows the request logs |
| `phase1-local/screenshots/03-ci.png` | GitHub Actions runs for `main` (the first run failed on a cfn-lint warning, fixed in the next) |
| `phase1-local/screenshots/04-jenkins.png`, `04b-jenkins-pipeline.png` | The Jenkins `payments-ci` pipeline: same image build, unit tests, rule tests; run 1 successful |
| `phase1-local/screenshots/05-alertmanager-firing.png`, `06-prometheus-alerts.png` | The burn-rate alert firing in Alertmanager and in Prometheus |
| `phase1-local/screenshots/07-alertmanager-resolved.png` | Alertmanager after recovery |
| `phase1-local/logs/payment-flow.txt` | One payment through the API: PostgreSQL row (status `checked` by the worker), Redis key with TTL, RabbitMQ queues drained |
| `phase1-local/logs/observability-flow.txt` | Worker and Lambda-handler log lines, a trace as the collector received it, request logs read back from Loki |
| `phase1-local/logs/lambda-invoke.txt` | The Lambda handler (`lambda/checks.py`, local runner on the RabbitMQ stand-in for SQS) producing verdicts |
| `phase1-local/logs/promtool-test.txt` | `promtool check rules` and `promtool test rules` for the generated burn-rate alerts |
| `phase1-local/logs/tests-python.txt` | pytest unit tests (incl. the Lambda SQS handler) and the Testcontainers integration test (PostgreSQL, Redis, RabbitMQ) |
| `phase1-local/logs/helm-lint.txt` | `helm lint` and `helm template` for both value sets |
| `phase1-local/logs/kind-helm.txt` | The chart installed on a kind cluster: pods running, traffic, metrics in Prometheus, budget report |
| `phase1-local/logs/cfn-lint.txt`, `tests/terraform-validate.txt` | The CloudFormation template passes cfn-lint; Terraform is formatted and validates |
| `phase1-local/logs/jenkins-run.txt` | Console of the Jenkins pipeline run |
| `phase1-local/logs/drill-transcript.txt`, `webhook-alerts.json` | The chaos drill: 30 percent errors, page received 1.6 minutes later, fault off, alert resolved 4.1 minutes after the revert |
| `phase1-local/logs/budget-report.txt` | Error budget report from `tools/budget_report.py` (availability burn rate 48.6x over the drill lookback) |
| `phase1-local/logs/postmortem.md` | Postmortem generated from the drill facts and the template |
| `phase1-local/logs/drill/` | Raw drill files (facts, budget JSON, load generator result) |
| `phase1-local/tests/` | JUnit XML and plain logs for every test layer, plus the drill run by `scripts/test-all.sh` |

## Phase 2: cloud (AWS ap-southeast-2, window 15:57Z to 16:44Z)

| Artifact | What it proves |
|---|---|
| `phase2-cloud/resources.txt` | Deployed resources: EKS 1.35 with one t3.medium node and api/audit logging, RDS PostgreSQL (private, single AZ), ElastiCache Redis, ECR image, CloudFormation stack and its tags, Lambda, SQS with DLQ, S3, CloudWatch log groups with 1 day retention, the IRSA role (account id redacted) |
| `phase2-cloud/screenshots/01-cloud-slo.png` (same as `cloud-01-slo.png`) | Grafana SLO dashboard on EKS while the page alert fires: burn rate 42.4x, 1 firing alert |
| `phase2-cloud/screenshots/02-cloud-alert.png` (same as `cloud-05-alertmanager-firing.png`) | The burn-rate alert firing in Alertmanager on EKS |
| `phase2-cloud/screenshots/cloud-06-prometheus-alerts.png`, `cloud-02-grafana.png`, `cloud-07-alertmanager-resolved.png` | Prometheus alerts, the dashboard after recovery, Alertmanager resolved |
| `phase2-cloud/logs/cloud-drill.txt` (and `cloud-drill-transcript.txt`) | The drill on EKS: fault on, page after 1.6 minutes, fault off, resolved 3.9 minutes later |
| `phase2-cloud/logs/cloud-budget-report.txt`, `cloud-postmortem.md`, `cloud-webhook-alerts.json` | Budget report (57x burn rate), generated postmortem and webhook records from the cloud drill |
| `phase2-cloud/logs/cloud-payment-flow.txt` | A payment through RDS PostgreSQL, ElastiCache Redis, RabbitMQ on EKS and SQS (queue drained by the Lambda) |
| `phase2-cloud/logs/lambda-invoke.txt` | SQS empty, 2,668 verdicts written to S3 by the Lambda, three shown, Lambda log lines from CloudWatch Logs, 881 invocations |
| `phase2-cloud/logs/cfn-deploy.txt` | `aws cloudformation deploy` of `infra/cfn/async.yaml`: stack resources and outputs |
| `phase2-cloud/logs/pods.txt`, `terraform-init.txt`, `observability-flow.txt` | Pods on EKS, Terraform init, worker and Loki lines, EKS control plane log streams in CloudWatch Logs |

## Phase 3: destroy

| Artifact | What it proves |
|---|---|
| `phase3-destroy/verify-destroyed.txt` | `scripts/verify-destroyed.sh` exit 0 after `terraform destroy` (34 resources) and the stack delete: no EKS, EC2, EBS, load balancers, RDS, ElastiCache, Lambda, SQS, stack, NAT, EIP, ECR, S3, VPC or log groups left; the two tagging-API hits are index lag, confirmed gone by the direct describe calls |
