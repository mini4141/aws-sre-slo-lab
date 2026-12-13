#!/usr/bin/env bash
# Writes proof/phase2-cloud/resources.txt: what is deployed, from IaC outputs and describe calls (ids redacted).
source "$(dirname "${BASH_SOURCE[0]}")/cloud-lib.sh"
aws_check
source .local/cloud-names.env
P=proof/phase2-cloud; mkdir -p "$P"
{ echo "# $(date -u +%FT%TZ) region $AWS_REGION, everything tagged Project=$PROJECT"
  echo; echo "# terraform output (state local, not in git)"
  (cd infra && terraform output -state="$TF_STATE") | grep -v password
  echo; echo "# EKS"
  aws eks describe-cluster --name "$CLUSTER" --query 'cluster.{name:name,version:version,status:status,logging:logging.clusterLogging[0].types}' --output json
  aws eks list-nodegroups --cluster-name "$CLUSTER" --output text
  kubectl get nodes -o custom-columns=NAME:.metadata.name,TYPE:.metadata.labels.node\\.kubernetes\\.io/instance-type,VERSION:.status.nodeInfo.kubeletVersion,ZONE:.metadata.labels.topology\\.kubernetes\\.io/zone
  echo; echo "# RDS PostgreSQL"
  aws rds describe-db-instances --db-instance-identifier "$PROJECT" --query 'DBInstances[0].{class:DBInstanceClass,engine:Engine,version:EngineVersion,multiAZ:MultiAZ,public:PubliclyAccessible,status:DBInstanceStatus,deletionProtection:DeletionProtection}' --output table
  echo; echo "# ElastiCache Redis"
  aws elasticache describe-cache-clusters --cache-cluster-id "$PROJECT" --query 'CacheClusters[0].{node:CacheNodeType,engine:Engine,version:EngineVersion,nodes:NumCacheNodes,status:CacheClusterStatus}' --output table
  echo; echo "# ECR"
  aws ecr describe-images --repository-name "$PROJECT/payments" --query 'imageDetails[].{tags:join(`,`,imageTags),pushed:imagePushedAt,sizeMB:imageSizeInBytes}' --output table
  echo; echo "# SQS, Lambda (CloudFormation stack $STACK)"
  aws cloudformation describe-stacks --stack-name "$STACK" --query 'Stacks[0].{status:StackStatus,tags:Tags}' --output json
  aws lambda get-function-configuration --function-name aws-sre-slo-lab-checks --query '{runtime:Runtime,memoryMB:MemorySize,handler:Handler,logGroup:LoggingConfig.LogGroup}' --output table
  aws sqs get-queue-attributes --queue-url "$QUEUE_URL" --attribute-names ApproximateNumberOfMessages RedrivePolicy --output json
  echo; echo "# S3"
  aws s3 ls "s3://$BUCKET" --recursive --summarize | tail -2
  echo; echo "# CloudWatch log groups"
  aws logs describe-log-groups --log-group-name-prefix "/aws/eks/$PROJECT" --query 'logGroups[].[logGroupName,retentionInDays]' --output text
  aws logs describe-log-groups --log-group-name-prefix "/aws/lambda/$PROJECT" --query 'logGroups[].[logGroupName,retentionInDays]' --output text
  echo; echo "# IAM (IRSA role for the payments service account)"
  aws iam get-role --role-name "$PROJECT-app" --query 'Role.{name:RoleName,tags:Tags}' --output json
  kubectl -n payments get sa payments -o jsonpath='{.metadata.annotations}'; echo
  echo; echo "# tagging API: everything tagged Project=$PROJECT"
  aws resourcegroupstaggingapi get-resources --tag-filters "Key=Project,Values=$PROJECT" --query 'ResourceTagMappingList[].ResourceARN' --output text | tr '\t' '\n'
} 2>&1 | redact > "$P/resources.txt"
echo "wrote $P/resources.txt"
