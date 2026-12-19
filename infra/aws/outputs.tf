output "service_url" {
  description = "Public App Runner HTTPS service hostname."
  value       = aws_apprunner_service.server.service_url
}

output "ecr_repository_url" {
  description = "ECR repository URI for the backend image."
  value       = aws_ecr_repository.server.repository_url
}

output "database_endpoint" {
  description = "Private PostgreSQL endpoint; reachable only from the App Runner VPC connector."
  value       = aws_db_instance.production.address
}

output "database_kms_key_arn" {
  description = "Customer-managed KMS key encrypting RDS storage and automated backups."
  value       = aws_kms_key.database.arn
}

output "database_password_secret_arn" {
  description = "Secrets Manager ARN holding the generated database password."
  value       = aws_secretsmanager_secret.database_password.arn
}
