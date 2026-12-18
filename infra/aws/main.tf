data "aws_availability_zones" "available" {
  state = "available"
}

locals {
  tags = {
    Project     = "UPward"
    Environment = "production"
  }
}

resource "aws_vpc" "production" {
  cidr_block           = var.vpc_cidr
  enable_dns_support   = true
  enable_dns_hostnames = true

  tags = merge(local.tags, { Name = "${var.name}-vpc" })
}

resource "aws_internet_gateway" "production" {
  vpc_id = aws_vpc.production.id

  tags = merge(local.tags, { Name = "${var.name}-igw" })
}

resource "aws_subnet" "public" {
  count = 2

  vpc_id                  = aws_vpc.production.id
  cidr_block              = cidrsubnet(var.vpc_cidr, 8, count.index)
  availability_zone       = data.aws_availability_zones.available.names[count.index]
  map_public_ip_on_launch = true

  tags = merge(local.tags, { Name = "${var.name}-public-${count.index + 1}" })
}

resource "aws_subnet" "private" {
  count = 2

  vpc_id                  = aws_vpc.production.id
  cidr_block              = cidrsubnet(var.vpc_cidr, 8, count.index + 16)
  availability_zone       = data.aws_availability_zones.available.names[count.index]
  map_public_ip_on_launch = false

  tags = merge(local.tags, { Name = "${var.name}-private-${count.index + 1}" })
}

resource "aws_route_table" "public" {
  vpc_id = aws_vpc.production.id

  route {
    cidr_block = "0.0.0.0/0"
    gateway_id = aws_internet_gateway.production.id
  }

  tags = merge(local.tags, { Name = "${var.name}-public" })
}

resource "aws_route_table_association" "public" {
  count = 2

  subnet_id      = aws_subnet.public[count.index].id
  route_table_id = aws_route_table.public.id
}

resource "aws_eip" "nat" {
  domain = "vpc"

  tags = merge(local.tags, { Name = "${var.name}-nat" })
}

resource "aws_nat_gateway" "production" {
  allocation_id = aws_eip.nat.id
  subnet_id     = aws_subnet.public[0].id

  depends_on = [aws_internet_gateway.production]

  tags = merge(local.tags, { Name = "${var.name}-nat" })
}

resource "aws_route_table" "private" {
  vpc_id = aws_vpc.production.id

  route {
    cidr_block     = "0.0.0.0/0"
    nat_gateway_id = aws_nat_gateway.production.id
  }

  tags = merge(local.tags, { Name = "${var.name}-private" })
}

resource "aws_route_table_association" "private" {
  count = 2

  subnet_id      = aws_subnet.private[count.index].id
  route_table_id = aws_route_table.private.id
}

resource "aws_security_group" "database" {
  name        = "${var.name}-database"
  description = "Allow PostgreSQL only from the App Runner VPC connector."
  vpc_id      = aws_vpc.production.id

  ingress {
    description     = "PostgreSQL from App Runner"
    from_port       = 5432
    to_port         = 5432
    protocol        = "tcp"
    security_groups = [aws_security_group.apprunner_connector.id]
  }

  egress = []

  tags = merge(local.tags, { Name = "${var.name}-database" })
}

resource "aws_security_group" "apprunner_connector" {
  name        = "${var.name}-apprunner-connector"
  description = "App Runner outbound access to PostgreSQL and Google token verification."
  vpc_id      = aws_vpc.production.id

  egress {
    description = "PostgreSQL"
    from_port   = 5432
    to_port     = 5432
    protocol    = "tcp"
    cidr_blocks = [var.vpc_cidr]
  }

  egress {
    description = "HTTPS egress through NAT for Google token verification"
    from_port   = 443
    to_port     = 443
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = merge(local.tags, { Name = "${var.name}-apprunner-connector" })
}

resource "aws_kms_key" "database" {
  description             = "Encrypts UPward production PostgreSQL storage and its automated backups."
  enable_key_rotation     = true
  deletion_window_in_days = 30

  tags = merge(local.tags, { Name = "${var.name}-database" })
}

resource "aws_kms_alias" "database" {
  name          = "alias/${var.name}-database"
  target_key_id = aws_kms_key.database.key_id
}

resource "aws_db_subnet_group" "production" {
  name       = "${var.name}-database"
  subnet_ids = aws_subnet.private[*].id

  tags = merge(local.tags, { Name = "${var.name}-database" })
}

resource "aws_db_parameter_group" "production" {
  name   = "${var.name}-postgres16"
  family = "postgres16"

  parameter {
    name  = "rds.force_ssl"
    value = "1"
  }

  tags = merge(local.tags, { Name = "${var.name}-postgres16" })
}

resource "random_password" "database" {
  length  = 40
  special = false
}

resource "random_id" "final_snapshot" {
  byte_length = 4
}

resource "aws_db_instance" "production" {
  identifier                      = var.name
  engine                          = "postgres"
  engine_version                  = var.postgres_engine_version
  instance_class                  = var.db_instance_class
  allocated_storage               = var.db_allocated_storage_gib
  max_allocated_storage           = max(100, var.db_allocated_storage_gib)
  storage_type                    = "gp3"
  storage_encrypted               = true
  kms_key_id                      = aws_kms_key.database.arn
  db_name                         = var.db_name
  username                        = var.db_username
  password                        = random_password.database.result
  port                            = 5432
  db_subnet_group_name            = aws_db_subnet_group.production.name
  vpc_security_group_ids          = [aws_security_group.database.id]
  parameter_group_name            = aws_db_parameter_group.production.name
  publicly_accessible             = false
  multi_az                        = true
  backup_retention_period         = var.backup_retention_days
  backup_window                   = "03:00-03:30"
  maintenance_window              = "sun:04:00-sun:04:30"
  copy_tags_to_snapshot           = true
  auto_minor_version_upgrade      = true
  enabled_cloudwatch_logs_exports = ["postgresql"]
  deletion_protection             = true
  skip_final_snapshot             = false
  final_snapshot_identifier       = "${var.name}-final-${random_id.final_snapshot.hex}"
  apply_immediately               = false

  depends_on = [
    aws_route_table_association.private,
    aws_kms_alias.database,
  ]

  tags = merge(local.tags, { Name = "${var.name}-database" })
}

resource "aws_secretsmanager_secret" "database_password" {
  name                    = "${var.name}/database/password"
  recovery_window_in_days = 30

  tags = local.tags
}

resource "aws_secretsmanager_secret_version" "database_password" {
  secret_id     = aws_secretsmanager_secret.database_password.id
  secret_string = random_password.database.result
}

resource "aws_ecr_repository" "server" {
  name                 = "${var.name}-server"
  image_tag_mutability = "MUTABLE"

  image_scanning_configuration {
    scan_on_push = true
  }

  encryption_configuration {
    encryption_type = "AES256"
  }

  tags = merge(local.tags, { Name = "${var.name}-server" })
}

resource "aws_iam_role" "apprunner_ecr_access" {
  name = "${var.name}-apprunner-ecr-access"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect = "Allow"
      Principal = {
        Service = "build.apprunner.amazonaws.com"
      }
      Action = "sts:AssumeRole"
    }]
  })

  tags = local.tags
}

resource "aws_iam_role_policy_attachment" "apprunner_ecr_access" {
  role       = aws_iam_role.apprunner_ecr_access.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AWSAppRunnerServicePolicyForECRAccess"
}

resource "aws_iam_role" "apprunner_instance" {
  name = "${var.name}-apprunner-instance"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect = "Allow"
      Principal = {
        Service = "tasks.apprunner.amazonaws.com"
      }
      Action = "sts:AssumeRole"
    }]
  })

  tags = local.tags
}

resource "aws_iam_role_policy" "apprunner_secret_access" {
  name = "${var.name}-database-password"
  role = aws_iam_role.apprunner_instance.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect   = "Allow"
      Action   = ["secretsmanager:GetSecretValue"]
      Resource = aws_secretsmanager_secret.database_password.arn
    }]
  })
}

resource "aws_apprunner_vpc_connector" "production" {
  vpc_connector_name = "${var.name}-database"
  subnets            = aws_subnet.private[*].id
  security_groups    = [aws_security_group.apprunner_connector.id]

  tags = local.tags
}

resource "aws_apprunner_auto_scaling_configuration_version" "production" {
  auto_scaling_configuration_name = "${var.name}-single-instance"
  max_concurrency                 = 50
  max_size                        = 1
  min_size                        = 1

  tags = local.tags
}

resource "aws_apprunner_service" "server" {
  service_name                   = var.name
  auto_scaling_configuration_arn = aws_apprunner_auto_scaling_configuration_version.production.arn

  source_configuration {
    auto_deployments_enabled = true

    authentication_configuration {
      access_role_arn = aws_iam_role.apprunner_ecr_access.arn
    }

    image_repository {
      image_identifier      = var.container_image
      image_repository_type = "ECR"

      image_configuration {
        port = "8080"

        runtime_environment_variables = {
          DB_URL                                  = "jdbc:postgresql://${aws_db_instance.production.address}:5432/${var.db_name}?sslmode=verify-full"
          DB_USERNAME                             = var.db_username
          GOOGLE_OAUTH_CLIENT_ID                  = var.google_oauth_client_id
          GOOGLE_SIGNIN_RATE_LIMIT_MAX_REQUESTS   = "5"
          GOOGLE_SIGNIN_RATE_LIMIT_WINDOW_SECONDS = "60"
          SERVER_PORT                             = "8080"
        }

        runtime_environment_secrets = {
          DB_PASSWORD = aws_secretsmanager_secret.database_password.arn
        }
      }
    }
  }

  instance_configuration {
    cpu               = "1 vCPU"
    memory            = "2 GB"
    instance_role_arn = aws_iam_role.apprunner_instance.arn
  }

  health_check_configuration {
    protocol            = "HTTP"
    path                = "/actuator/health/readiness"
    interval            = 10
    timeout             = 5
    healthy_threshold   = 1
    unhealthy_threshold = 5
  }

  network_configuration {
    ingress_configuration {
      is_publicly_accessible = true
    }

    egress_configuration {
      egress_type       = "VPC"
      vpc_connector_arn = aws_apprunner_vpc_connector.production.arn
    }
  }

  depends_on = [
    aws_iam_role_policy_attachment.apprunner_ecr_access,
    aws_iam_role_policy.apprunner_secret_access,
    aws_secretsmanager_secret_version.database_password,
  ]

  tags = local.tags
}
