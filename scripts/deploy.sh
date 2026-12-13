#!/usr/bin/env bash
# Phase 2: Terraform (VPC, EKS, RDS, ElastiCache, ECR, S3, IAM, CloudWatch Logs), CloudFormation (SQS + Lambda),
# push the image, helm install on EKS. Secrets go from Terraform outputs into a Kubernetes secret, never into git.
source "$(dirname "${BASH_SOURCE[0]}")/cloud-lib.sh"
aws_check || { mkdir -p proof/phase2-cloud; exit 1; }
P=proof/phase2-cloud; mkdir -p "$P/logs" "$P/screenshots" "$P/tests" .local
[ -f .local/cloud-start.txt ] || date -u +%Y-%m-%dT%H:%M:%SZ > .local/cloud-start.txt
log "cloud window starts $(cat .local/cloud-start.txt)"

log "terraform apply (EKS and RDS take 10 to 15 minutes)"
tfx init -input=false >"$P/logs/terraform-init.txt" 2>&1
tfx apply -auto-approve -input=false -state="$TF_STATE" > .local/tf-apply.log 2>&1 || {
  tail -40 .local/tf-apply.log >&2; echo "terraform apply failed, see .local/tf-apply.log" >&2; exit 1; }
tail -3 .local/tf-apply.log
ECR="$(out ecr_repository)"; BUCKET="$(out results_bucket)"; CLUSTER="$(out cluster_name)"
PG="$(out postgres_endpoint)"; PG_PASS="$(out postgres_password)"; REDIS="$(out redis_endpoint)"
ROLE="$(out app_role_arn)"; QUEUE="$(out checks_queue_name)"

log "CloudFormation: SQS queue and Lambda (code package to S3 first)"
CODE_KEY="code/checks-$(git rev-parse --short HEAD)-$(sha1sum lambda/checks.py | cut -c1-8).zip"
(cd lambda && python -m zipfile -c "$(winpath "$ROOT/.local/checks.zip")" checks.py)
aws s3 cp .local/checks.zip "s3://$BUCKET/$CODE_KEY" --only-show-errors
aws cloudformation deploy --stack-name "$STACK" --template-file "$(winpath "$ROOT/infra/cfn/async.yaml")" \
  --capabilities CAPABILITY_NAMED_IAM --no-fail-on-empty-changeset \
  --parameter-overrides "QueueName=$QUEUE" "ResultsBucket=$BUCKET" "CodeKey=$CODE_KEY" \
  --tags "Project=$PROJECT" Ephemeral=true ManagedBy=cloudformation Owner=alvieirvansyah 2>&1 | tee .local/cfn-deploy.txt
QUEUE_URL="$(aws cloudformation describe-stacks --stack-name "$STACK" --query "Stacks[0].Outputs[?OutputKey=='QueueUrl'].OutputValue" --output text | tr -d '\r')"
{ echo "# aws cloudformation deploy --stack-name $STACK --template-file infra/cfn/async.yaml"; cat .local/cfn-deploy.txt
  echo; echo "# stack resources"
  aws cloudformation describe-stack-resources --stack-name "$STACK" --query 'StackResources[].[LogicalResourceId,ResourceType,ResourceStatus]' --output table
  echo; echo "# outputs"
  aws cloudformation describe-stacks --stack-name "$STACK" --query 'Stacks[0].Outputs' --output table
} 2>&1 | redact > "$P/logs/cfn-deploy.txt"

log "push the image to ECR"
aws ecr get-login-password | docker login --username AWS --password-stdin "${ECR%%/*}" >/dev/null
TAG="$(git rev-parse --short HEAD)"
docker build -q --target runtime -t "$ECR:$TAG" . >/dev/null
docker push "$ECR:$TAG" 2>&1 | tail -1

log "kubeconfig, namespace and the connection secret"
aws eks update-kubeconfig --name "$CLUSTER" --kubeconfig "$KUBECONFIG" >/dev/null
kubectl wait --for=condition=Ready nodes --all --timeout=300s
kubectl create namespace payments --dry-run=client -o yaml | kubectl apply -f - >/dev/null
kubectl -n payments create secret generic payments-env \
  --from-literal=DATABASE_URL="postgresql://payments:${PG_PASS}@${PG}:5432/payments?sslmode=require" \
  --from-literal=REDIS_URL="redis://${REDIS}:6379/0" \
  --from-literal=RABBITMQ_URL="amqp://guest:guest@rabbitmq:5672/%2F" \
  --from-literal=SQS_QUEUE_URL="$QUEUE_URL" --from-literal=AWS_REGION="$AWS_REGION" --from-literal=AWS_DEFAULT_REGION="$AWS_REGION" \
  --dry-run=client -o yaml | kubectl apply -f - >/dev/null

log "helm install"
helm upgrade --install payments charts/payments -n payments --wait --timeout 12m \
  --set "image.repository=$ECR" --set "image.tag=$TAG" --set image.pullPolicy=Always \
  --set datastores.enabled=false --set secrets.create=false --set "serviceAccount.roleArn=$ROLE"
kubectl -n payments get pods -o wide | cut -c1-110 | tee "$P/logs/pods.txt"
printf 'ECR=%s\nBUCKET=%s\nCLUSTER=%s\nQUEUE_URL=%s\n' "$ECR" "$BUCKET" "$CLUSTER" "$QUEUE_URL" > .local/cloud-names.env
bash scripts/cloud-resources.sh
log "deploy finished; cloud window started $(cat .local/cloud-start.txt)"
