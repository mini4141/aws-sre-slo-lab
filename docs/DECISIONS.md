# Decisions

One line each: date, decision, reason.

- 2026-12-13 The service, SLO tooling, observability configs, chart and drill start from the sibling Azure lab of the same author (same spec, other cloud); the cloud side (Terraform, CloudFormation, deploy/destroy/verify scripts, Lambda, SQS) is written for AWS.
- 2026-12-13 Python 3.12 is not installed on the PC (3.14 is), so every Python step (service, tests, tools, generator, cfn-lint) runs in `python:3.12.8-slim` containers. Nothing is installed on the host.
- 2026-12-13 Tool versions on the PC (already present, nothing installed): Terraform 1.17.2, Helm 4.3.2, kind 0.33.0, kubectl 1.36.1, AWS CLI v2, Docker 29.10.1. Terraform providers pinned to the cached aws 6.74.0 and random 3.9.1.
- 2026-12-13 Datadog is not used. OpenTelemetry (SDK in the service, collector in front), Prometheus, Alertmanager, Grafana and Loki cover metrics, traces, alerts, dashboards and logs, as the project rules say.
- 2026-12-13 Grafana, Loki, Prometheus, Alertmanager, the collector and RabbitMQ are installed from one own Helm chart (`charts/payments`) with official upstream images, not community charts: Compose and the chart mount the same config files (`scripts/gen-slo.sh --check` fails when they drift), and no Bitnami chart or image is involved.
- 2026-12-13 Traces end at the collector's `debug` exporter (sampled), because the stack list has no trace backend. Logs go collector to Loki over OTLP.
- 2026-12-13 The latency SLO is written as a ratio, "95 percent of requests finish within 0.3 s", which is what "p95 under 300 ms" means and what burn-rate math needs. 0.3 is a histogram bucket boundary.
- 2026-12-13 Demo timing: scrape and rule evaluation every 5 s, page alert `for: 1m`, ticket alert `for: 5m`. The burn-rate thresholds (14.4x on 5m and 1h, 6x on 30m and 6h) are the standard ones.
- 2026-12-13 Async path: the service sends each check to RabbitMQ `checks` (worker marks the payment `checked`) and to SQS `aws-sre-slo-lab-checks`, whose Lambda logs the verdict to CloudWatch Logs and writes `checks/<id>.json` to S3. Locally the second path is RabbitMQ `checks-async`, consumed by `lambda/local_runner.py`, which calls the same `handle` function.
- 2026-12-13 The service reaches SQS through IRSA (role `aws-sre-slo-lab-app`, only `sqs:SendMessage` on the queue); no AWS keys in the cluster. The role names the queue ARN by name, so Terraform does not depend on the CloudFormation stack.
- 2026-12-13 CloudFormation owns SQS (with a dead-letter queue), the Lambda, its role and its log group; Terraform owns the rest. The Lambda code is a zip of `lambda/checks.py` uploaded to the results bucket by `deploy.sh`.
- 2026-12-13 CloudWatch Logs: EKS control plane `api` and `audit` logs and the Lambda logs, both log groups created by IaC with 1 day retention. Node and pod logs stay in Loki in the cluster: a CloudWatch agent DaemonSet would not fit next to the stack on one t3.medium. Recorded as the reading of "node logs go to CloudWatch Logs".
- 2026-12-13 ElastiCache Redis is a single cache.t4g.micro node without TLS, reachable only from the VPC (security group); RDS PostgreSQL db.t4g.micro is private (`publicly_accessible=false`), TLS required by the client (`sslmode=require`), backups off, no final snapshot.
- 2026-12-13 Local IaC checks need no cloud: `terraform validate` with `-backend=false` and `cfn-lint` in a container. The real CloudFormation deploy output is the Phase 2 proof (`logs/cfn-deploy.txt`).
- 2026-12-13 Jenkins runs in a container with the repo mounted read-only at `/repo` and the host Docker socket; the pipeline job is created by an init script and runs the same build, unit tests and promtool tests as GitHub Actions.
- 2026-12-13 Testcontainers runs from inside the test container with the Docker socket and `TESTCONTAINERS_HOST_OVERRIDE=host.docker.internal`; Ryuk is disabled because the tests clean up with context managers.
- 2026-12-13 RabbitMQ in the chart runs as the image's own user and with service links off; the publisher retries the connection because the broker reports healthy a moment before it accepts AMQP.
- 2026-12-13 Cloud screenshots reach Grafana, Alertmanager and Prometheus through `kubectl port-forward` (`scripts/pf.sh`), started right before each batch. No public endpoint exists, so no LoadBalancer is created.
