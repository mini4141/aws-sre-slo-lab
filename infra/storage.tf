resource "aws_ecr_repository" "payments" {
  name                 = "${var.project}/payments"
  image_tag_mutability = "MUTABLE"
  force_delete         = true
  image_scanning_configuration {
    scan_on_push = true
  }
}

resource "random_id" "bucket" {
  byte_length = 3
}

# Lambda code package and the check results the Lambda writes (checks/<payment_id>.json).
resource "aws_s3_bucket" "results" {
  bucket        = "${var.project}-results-${random_id.bucket.hex}"
  force_destroy = true
}

resource "aws_s3_bucket_public_access_block" "results" {
  bucket                  = aws_s3_bucket.results.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_lifecycle_configuration" "results" {
  bucket = aws_s3_bucket.results.id
  rule {
    id     = "expire"
    status = "Enabled"
    filter {}
    expiration {
      days = 1
    }
  }
}
