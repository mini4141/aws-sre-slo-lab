#!/usr/bin/env bash
# Shared cloud helpers (AWS, profile deployer, ap-southeast-2). Source after lib.sh.
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
PROJECT=aws-sre-slo-lab
STACK=aws-sre-slo-lab-async
mkdir -p "$ROOT/.local"
export AWS_PROFILE=deployer AWS_REGION=ap-southeast-2 AWS_DEFAULT_REGION=ap-southeast-2 AWS_PAGER=""
TF_DATA_DIR="$(winpath "$ROOT/.local/tfdata")"
TF_STATE="$(winpath "$ROOT/.local/terraform.tfstate")"
KUBECONFIG="$(winpath "$ROOT/.local/kubeconfig")"
export TF_DATA_DIR KUBECONFIG
aws_check() {
  aws sts get-caller-identity --profile deployer --query Arn --output text >/dev/null 2>&1 || {
    echo "aws sts get-caller-identity --profile deployer failed: profile missing or expired" >&2; return 1; }
  ACCOUNT_ID="$(aws sts get-caller-identity --profile deployer --query Account --output text | tr -d '\r')"
  MY_IP="$(curl -s -m 5 https://checkip.amazonaws.com 2>/dev/null | tr -d '\r\n' || true)"
  export ACCOUNT_ID MY_IP
}
tfx() { (cd "$ROOT/infra" && terraform "$@"); }
out() { (cd "$ROOT/infra" && terraform output -state="$TF_STATE" -raw "$1" | tr -d '\r'); }
# Removes the account id, the deployer's IP, passwords, keys and tokens before CLI output is saved as proof.
redact() {
  sed -E -e "s/${ACCOUNT_ID:-NOACCOUNT}/<account-id>/g" -e "s/${MY_IP:-0.0.0.0.0}/<deployer-ip>/g" \
    -e 's#(postgresql://[^:]+:)[^@]+@#\1<password>@#g' -e 's/(password=|Password":? ?"?)[^ ",;&]+/\1<REDACTED>/Ig' \
    -e 's/(AKIA|ASIA)[A-Z0-9]{16}/<access-key>/g' -e 's/(eyJ[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+)/<token>/g'
}
