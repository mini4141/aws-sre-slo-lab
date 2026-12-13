#!/usr/bin/env bash
# Phase 3: remove what would block the destroy (Helm release and any LoadBalancer, k8s security groups),
# delete the CloudFormation stack, then terraform destroy (ECR and S3 are force-deletable). Safe to re-run.
source "$(dirname "${BASH_SOURCE[0]}")/cloud-lib.sh"
aws_check
if [ -f "$(cygpath -u "$KUBECONFIG" 2>/dev/null || echo "$KUBECONFIG")" ] && kubectl get nodes --request-timeout=15s >/dev/null 2>&1; then
  log "helm release and namespace"
  helm -n payments uninstall payments --wait --timeout 5m 2>/dev/null || true
  kubectl delete namespace payments --wait=true --ignore-not-found --timeout=5m || true
fi
VPC="$(aws ec2 describe-vpcs --filters "Name=tag:Project,Values=$PROJECT" --query 'Vpcs[0].VpcId' --output text 2>/dev/null | tr -d '\r' || echo None)"
if [ "$VPC" != None ] && [ -n "$VPC" ]; then
  log "load balancers and k8s security groups in the VPC"
  for _ in $(seq 1 30); do
    n="$(aws elb describe-load-balancers --query "length(LoadBalancerDescriptions[?VPCId=='$VPC'])" --output text | tr -d '\r')"
    [ "$n" = 0 ] && break; sleep 10
  done
  for sg in $(aws ec2 describe-security-groups --filters "Name=vpc-id,Values=$VPC" "Name=group-name,Values=k8s-elb-*" --query 'SecurityGroups[].GroupId' --output text | tr -d '\r'); do
    aws ec2 delete-security-group --group-id "$sg" || true
  done
fi
log "CloudFormation stack $STACK (SQS, Lambda, its role and log group)"
if aws cloudformation describe-stacks --stack-name "$STACK" >/dev/null 2>&1; then
  aws cloudformation delete-stack --stack-name "$STACK"
  aws cloudformation wait stack-delete-complete --stack-name "$STACK"
fi
log "terraform destroy"
tfx init -input=false >/dev/null
tfx destroy -auto-approve -input=false -state="$TF_STATE"
ECR_HOST="$(grep '^ECR=' .local/cloud-names.env 2>/dev/null | cut -d= -f2 | cut -d/ -f1)"
[ -n "$ECR_HOST" ] && docker logout "$ECR_HOST" >/dev/null 2>&1 || true
docker images --format '{{.Repository}}:{{.Tag}}' | grep -E "\.dkr\.ecr\..*/$PROJECT/" | xargs -r docker image rm >/dev/null 2>&1 || true
rm -f "$(cygpath -u "$KUBECONFIG" 2>/dev/null || echo "$KUBECONFIG")"
date -u +%FT%TZ > .local/cloud-end.txt
log "destroy finished"
