#!/usr/bin/env bash
# Capture proof from the running system, never by hand.
#   scripts/capture-proof.sh phase1-local   needs the stack (dev-up.sh); runs the chaos drill
#   scripts/capture-proof.sh phase2-cloud   needs deploy.sh to have run; runs the same drill on EKS
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
PHASE="${1:?phase1-local or phase2-cloud}"
P="proof/$PHASE"
mkdir -p "$P/logs" "$P/screenshots" "$P/tests"
cleanup() { [ "${MODE:-}" = cloud ] && bash scripts/pf.sh stop || true; }
trap cleanup EXIT

if [ "$PHASE" = phase2-cloud ]; then
  MODE=cloud; source scripts/cloud-lib.sh; aws_check; source .local/cloud-names.env
  run() { kubectl -n payments exec -i deploy/payments -- "$@"; }
  NET=bridge; GRAFANA=http://host.docker.internal:13000; ALERTM=http://host.docker.internal:19093; PROM=http://host.docker.internal:19090
  PREFIX=cloud-
else
  MODE=local
  run() { docker compose exec -T payments "$@"; }
  NET=slo_default; GRAFANA=http://grafana:3000; ALERTM=http://alertmanager:9093; PROM=http://prometheus:9090
  PREFIX=""
fi
DASH="/d/payments-slo/payments-slo?orgId=1&from=now-15m&to=now&kiosk"
PF=":"; [ "$MODE" = cloud ] && PF="bash scripts/pf.sh start"   # fresh port-forwards right before every screenshot batch
shots() { $PF; bash scripts/playwright.sh "$NET" "$ROOT/$P/screenshots" "$1"; }

run python -m tools.fault 0 >/dev/null   # a drill that was interrupted earlier must not leave the fault on
echo "== one payment through PostgreSQL, Redis and RabbitMQ"
run python -m tools.flow_check 2>&1 | redact | tee "$P/logs/${PREFIX}payment-flow.txt"

if [ "$MODE" = local ]; then
  set +o pipefail   # head closes the pipe early on purpose
  echo "== worker, function handler, trace and Loki lines"
  { echo "--- worker"; docker compose logs worker --no-log-prefix 2>&1 | grep 'check processed' | tail -3
    echo "--- Lambda handler (the same lambda/checks.py AWS Lambda runs; RabbitMQ stand-in for SQS)"
    docker compose logs checks-function --no-log-prefix 2>&1 | grep 'check handled' | tail -3
    echo "--- one trace as the collector received it (spans of POST /payments)"
    docker compose logs otel-collector --no-log-prefix 2>&1 | grep -B2 -A12 'Name           : POST payments' | head -45
    echo "--- Loki: structured request logs for the service"
    curl -sG localhost:3100/loki/api/v1/query_range --data-urlencode 'query={service_name="payments"} |= "request"' --data-urlencode 'limit=3' |
      python -c "import json,sys; [print(v[1]) for s in json.load(sys.stdin)['data']['result'] for v in s['values'][:3]]"
  } > "$P/logs/observability-flow.txt"
  docker compose logs checks-function --no-log-prefix 2>&1 | grep 'check handled' | tail -8 > "$P/logs/lambda-invoke.txt"
  cp -f "$P/tests/promtool-test.txt" "$P/logs/promtool-test.txt" 2>/dev/null || true
  cat "$P/tests/pytest-unit.txt" "$P/tests/pytest-integration.txt" > "$P/logs/tests-python.txt" 2>/dev/null || true
  cp -f "$P/tests/helm-lint.txt" "$P/logs/helm-lint.txt" 2>/dev/null || true
  set -o pipefail
  cp -f "$P/tests/cfn-lint.txt" "$P/logs/cfn-lint.txt" 2>/dev/null || true
fi

if [ "$MODE" = cloud ]; then
  echo "== cloud side: worker logs, Loki, cluster log agent"
  { echo "--- worker (EKS)"; kubectl -n payments logs deploy/worker --tail 500 | grep 'check processed' | tail -3
    echo "--- Loki in the cluster: structured request logs"
    run python -c "
import json, urllib.parse as p, urllib.request as u
q = p.urlencode({'query': '{service_name=\"payments\"} |= \"request\"', 'limit': 3})
for s in json.load(u.urlopen('http://loki:3100/loki/api/v1/query_range?' + q))['data']['result']:
    print(s['values'][0][1])"
    echo "--- EKS control plane logs in CloudWatch Logs (api and audit, 1 day retention): newest streams"
    aws logs describe-log-streams --log-group-name "/aws/eks/$PROJECT/cluster" --order-by LastEventTime --descending --max-items 4 --query 'logStreams[].logStreamName' --output text
  } 2>&1 | redact > "$P/logs/observability-flow.txt"
fi

echo "== incident drill with screenshots while the alert fires"
DRILL="$ROOT/$P/logs/drill"
FIRING_SHOTS="[{\"url\":\"$GRAFANA$DASH\",\"out\":\"${PREFIX}01-slo.png\",\"wait\":8000},{\"url\":\"$ALERTM/#/alerts\",\"out\":\"${PREFIX}05-alertmanager-firing.png\"},{\"url\":\"$PROM/alerts\",\"out\":\"${PREFIX}06-prometheus-alerts.png\"}]"
export ON_FIRING="$PF && bash scripts/playwright.sh '$NET' '$ROOT/$P/screenshots' '$FIRING_SHOTS'"   # chaos.sh evals this when the page arrives
OUT="$DRILL" bash scripts/chaos.sh "$MODE" 2>&1 | tee "$P/logs/${PREFIX}drill-transcript.txt"
cp "$DRILL/budget-report.txt" "$P/logs/${PREFIX}budget-report.txt"
cp "$DRILL/postmortem.md" "$P/logs/${PREFIX}postmortem.md"
cp "$DRILL/webhook-alerts.json" "$P/logs/${PREFIX}webhook-alerts.json"
[ "$MODE" = cloud ] && cp "$P/logs/cloud-drill-transcript.txt" "$P/logs/cloud-drill.txt"

if [ "$MODE" = cloud ]; then
  echo "== Lambda output: SQS queue, the Lambda's CloudWatch log lines and the results it wrote to S3"
  { echo "# payments send each check to SQS '$(basename "$QUEUE_URL")'; the Lambda (SQS trigger) logs it and writes s3://<bucket>/checks/<id>.json"
    aws sqs get-queue-attributes --queue-url "$QUEUE_URL" --attribute-names ApproximateNumberOfMessages ApproximateNumberOfMessagesNotVisible --output json
    echo; echo "results in S3:"; aws s3 ls "s3://$BUCKET/checks/" | wc -l
    echo; echo "three of them:"
    for k in $(aws s3 ls "s3://$BUCKET/checks/" | awk 'NR<=3 {print $4}'); do
      aws s3 cp "s3://$BUCKET/checks/$k" "$(winpath "$ROOT/.local/result.json")" --only-show-errors; cat .local/result.json; echo; done
    echo; echo "Lambda log lines (CloudWatch Logs /aws/lambda/aws-sre-slo-lab-checks):"
    aws logs filter-log-events --log-group-name /aws/lambda/aws-sre-slo-lab-checks --filter-pattern '"check handled"' --max-items 5 --query 'events[].message' --output json
    echo; echo "invocations in the last hour (CloudWatch metric):"
    aws cloudwatch get-metric-statistics --namespace AWS/Lambda --metric-name Invocations --dimensions Name=FunctionName,Value=aws-sre-slo-lab-checks \
      --start-time "$(date -u -d '-60 min' +%FT%TZ)" --end-time "$(date -u +%FT%TZ)" --period 3600 --statistics Sum --query 'Datapoints[0].Sum' --output text
  } 2>&1 | redact > "$P/logs/lambda-invoke.txt"
  cp "$P/screenshots/cloud-01-slo.png" "$P/screenshots/01-cloud-slo.png"
  cp "$P/screenshots/cloud-05-alertmanager-firing.png" "$P/screenshots/02-cloud-alert.png"
fi

if [ "$MODE" = local ]; then
  echo "== GitHub Actions runs on main (public page)"
  bash scripts/playwright.sh bridge "$ROOT/$P/screenshots" \
    '[{"url":"https://github.com/mini4141/aws-sre-slo-lab/actions/workflows/ci.yml?query=branch%3Amain","out":"03-ci.png","wait":4000}]'
fi

echo "== dashboard after recovery"
shots "[{\"url\":\"$GRAFANA$DASH\",\"out\":\"${PREFIX}02-grafana.png\",\"wait\":8000},{\"url\":\"$ALERTM/#/alerts?silenced=false&inhibited=false&active=true\",\"out\":\"${PREFIX}07-alertmanager-resolved.png\"}]"
echo "proof captured in $P"
