output "cluster_name" { value = aws_eks_cluster.main.name }
output "region" { value = var.region }
output "ecr_repository" { value = aws_ecr_repository.payments.repository_url }
output "results_bucket" { value = aws_s3_bucket.results.bucket }
output "app_role_arn" { value = aws_iam_role.app.arn }
output "postgres_endpoint" { value = aws_db_instance.postgres.address }
output "redis_endpoint" { value = aws_elasticache_cluster.redis.cache_nodes[0].address }
output "checks_queue_name" { value = var.checks_queue_name }
output "postgres_password" {
  value     = random_password.db.result
  sensitive = true
}
