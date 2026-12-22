output "bucket_name" {
  value = aws_s3_bucket.images.bucket
}

output "resize_queue_url" {
  description = "Point the resizer Lambda's SQS event source mapping here (Module 07)"
  value       = aws_sqs_queue.resize.url
}

output "large_uploads_queue_url" {
  value = aws_sqs_queue.large_uploads.url
}

output "test_command" {
  value = "aws s3 cp front.jpg s3://${aws_s3_bucket.images.bucket}/${var.upload_prefix}S-778/front.jpg && aws sqs receive-message --queue-url ${aws_sqs_queue.resize.url} --wait-time-seconds 10"
}
