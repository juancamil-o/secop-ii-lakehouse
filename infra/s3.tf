# One private bucket for the lake:
#   bronze/  raw pages as returned by Socrata (after the allowlist and masking), gzip
#   silver/  Parquet, one folder per dataset and run date (fecha_corte=YYYY-MM-DD)
#   gold/    tables written by dbt
#   meta/    one small JSON per extraction task (rows, pages, seconds)
#   lambda/  deployment packages
resource "aws_s3_bucket" "lago" {
  bucket = local.bucket
}

resource "aws_s3_bucket_public_access_block" "lago" {
  bucket                  = aws_s3_bucket.lago.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_ownership_controls" "lago" {
  bucket = aws_s3_bucket.lago.id
  rule {
    object_ownership = "BucketOwnerEnforced"
  }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "lago" {
  bucket = aws_s3_bucket.lago.id
  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

resource "aws_s3_bucket_lifecycle_configuration" "lago" {
  bucket = aws_s3_bucket.lago.id

  rule {
    id     = "resultados-athena"
    status = "Enabled"
    filter {
      prefix = "athena-results/"
    }
    expiration {
      days = 7
    }
  }

  rule {
    id     = "subidas-incompletas"
    status = "Enabled"
    filter {}
    abort_incomplete_multipart_upload {
      days_after_initiation = 7
    }
  }
}
