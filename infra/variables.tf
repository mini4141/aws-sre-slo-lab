variable "project" {
  type    = string
  default = "aws-sre-slo-lab"
}
variable "owner" {
  type    = string
  default = "alvieirvansyah"
}
variable "region" {
  type    = string
  default = "ap-southeast-2"
}
variable "aws_profile" {
  type    = string
  default = "deployer"
}
variable "cluster_version" {
  type    = string
  default = "1.35"
}
variable "node_instance_type" {
  description = "One small node for the service, RabbitMQ and the observability stack"
  type        = string
  default     = "t3.medium"
}
variable "db_instance_class" {
  type    = string
  default = "db.t4g.micro"
}
variable "redis_node_type" {
  type    = string
  default = "cache.t4g.micro"
}
variable "checks_queue_name" {
  description = "SQS queue created by the CloudFormation stack (infra/cfn/async.yaml); the service may send to it"
  type        = string
  default     = "aws-sre-slo-lab-checks"
}
