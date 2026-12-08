locals {
  cluster_name  = "aurora-${var.environment}-${var.api_key}"
  db_name       = replace(var.api_key, "_", "") # e.g. api1
  engine_family = var.engine == "aurora-mysql" ? "MYSQL" : "POSTGRESQL"
}

# -----------------------------------------------------------------------------
# Random Password & Secret
# -----------------------------------------------------------------------------
resource "random_password" "db_password" {
  length  = 24
  special = false
}

resource "aws_secretsmanager_secret" "db_credentials" {
  name_prefix = "${local.cluster_name}-credentials-"
  kms_key_id  = var.kms_key_arn
}

resource "aws_secretsmanager_secret_version" "db_credentials" {
  secret_id = aws_secretsmanager_secret.db_credentials.id
  secret_string = jsonencode({
    username = "admin"
    password = random_password.db_password.result
    engine   = var.engine == "aurora-mysql" ? "mysql" : "postgres"
    host     = aws_rds_cluster.primary.endpoint
    port     = aws_rds_cluster.primary.port
  })
}

# -----------------------------------------------------------------------------
# Global Cluster
# -----------------------------------------------------------------------------
resource "aws_rds_global_cluster" "global" {
  global_cluster_identifier = "${local.cluster_name}-global"
  engine                    = var.engine
  engine_version            = var.engine_version
  storage_encrypted         = true
}

# -----------------------------------------------------------------------------
# Security Groups & Subnet Groups (Primary)
# -----------------------------------------------------------------------------
resource "aws_db_subnet_group" "primary" {
  name       = "${local.cluster_name}-subnet-group-primary"
  subnet_ids = var.primary_subnet_ids
}

resource "aws_security_group" "primary_db" {
  name_prefix = "${local.cluster_name}-sg-primary-"
  vpc_id      = data.aws_subnet.primary_first.vpc_id

  ingress {
    from_port   = var.engine == "aurora-mysql" ? 3306 : 5432
    to_port     = var.engine == "aurora-mysql" ? 3306 : 5432
    protocol    = "tcp"
    cidr_blocks = ["10.0.0.0/8"] # Allow within VPC and peering
  }
}

data "aws_subnet" "primary_first" {
  id = var.primary_subnet_ids[0]
}

# -----------------------------------------------------------------------------
# Primary Cluster
# -----------------------------------------------------------------------------
resource "aws_rds_cluster" "primary" {
  cluster_identifier        = "${local.cluster_name}-primary"
  engine                    = var.engine
  engine_version            = var.engine_version
  database_name             = local.db_name
  master_username           = "admin"
  master_password           = random_password.db_password.result
  global_cluster_identifier = aws_rds_global_cluster.global.id
  db_subnet_group_name      = aws_db_subnet_group.primary.name
  vpc_security_group_ids    = [aws_security_group.primary_db.id]
  storage_encrypted         = true
  kms_key_id                = var.kms_key_arn
  storage_type              = "aurora-iopt1" # I/O-Optimized
  skip_final_snapshot       = true
  apply_immediately         = true

  # Requirement: RPO < 5s logic is managed by Global Database, but we should make sure we're backed up
  backup_retention_period = 7
}

resource "aws_rds_cluster_instance" "primary_writer" {
  identifier           = "${local.cluster_name}-primary-writer"
  cluster_identifier   = aws_rds_cluster.primary.id
  instance_class       = var.primary_instance_class
  engine               = aws_rds_cluster.primary.engine
  engine_version       = aws_rds_cluster.primary.engine_version
  db_subnet_group_name = aws_db_subnet_group.primary.name
}

resource "aws_rds_cluster_instance" "primary_readers" {
  count                = var.reader_count
  identifier           = "${local.cluster_name}-primary-reader-${count.index + 1}"
  cluster_identifier   = aws_rds_cluster.primary.id
  instance_class       = var.reader_instance_class
  engine               = aws_rds_cluster.primary.engine
  engine_version       = aws_rds_cluster.primary.engine_version
  db_subnet_group_name = aws_db_subnet_group.primary.name
}

# -----------------------------------------------------------------------------
# Security Groups & Subnet Groups (DR)
# -----------------------------------------------------------------------------


data "aws_subnet" "dr_first" {
  provider = aws.dr
  id       = var.dr_subnet_ids[0]
}

resource "aws_db_subnet_group" "dr" {
  provider   = aws.dr
  name       = "${local.cluster_name}-subnet-group-dr"
  subnet_ids = var.dr_subnet_ids
}

resource "aws_security_group" "dr_db" {
  provider    = aws.dr
  name_prefix = "${local.cluster_name}-sg-dr-"
  vpc_id      = data.aws_subnet.dr_first.vpc_id

  ingress {
    from_port   = var.engine == "aurora-mysql" ? 3306 : 5432
    to_port     = var.engine == "aurora-mysql" ? 3306 : 5432
    protocol    = "tcp"
    cidr_blocks = ["10.0.0.0/8"]
  }
}

# -----------------------------------------------------------------------------
# DR Cluster
# -----------------------------------------------------------------------------
resource "aws_rds_cluster" "dr" {
  provider                  = aws.dr
  cluster_identifier        = "${local.cluster_name}-dr"
  engine                    = var.engine
  engine_version            = var.engine_version
  global_cluster_identifier = aws_rds_global_cluster.global.id
  db_subnet_group_name      = aws_db_subnet_group.dr.name
  vpc_security_group_ids    = [aws_security_group.dr_db.id]
  storage_encrypted         = true
  kms_key_id                = var.kms_key_arn
  storage_type              = "aurora-iopt1" # I/O-Optimized
  skip_final_snapshot       = true
  apply_immediately         = true

  depends_on = [aws_rds_cluster_instance.primary_writer]
}

resource "aws_rds_cluster_instance" "dr_reader" {
  provider             = aws.dr
  identifier           = "${local.cluster_name}-dr-reader-1"
  cluster_identifier   = aws_rds_cluster.dr.id
  instance_class       = var.dr_instance_class
  engine               = aws_rds_cluster.dr.engine
  engine_version       = aws_rds_cluster.dr.engine_version
  db_subnet_group_name = aws_db_subnet_group.dr.name
}

# -----------------------------------------------------------------------------
# IAM Role for RDS Proxy
# -----------------------------------------------------------------------------
resource "aws_iam_role" "rds_proxy" {
  name_prefix = "${local.cluster_name}-rds-proxy-role-"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Action = "sts:AssumeRole"
        Effect = "Allow"
        Principal = {
          Service = "rds.amazonaws.com"
        }
      }
    ]
  })
}

resource "aws_iam_role_policy" "rds_proxy_secrets" {
  name = "secrets-access"
  role = aws_iam_role.rds_proxy.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Action = [
          "secretsmanager:GetSecretValue",
          "kms:Decrypt"
        ]
        Resource = [
          aws_secretsmanager_secret.db_credentials.arn,
          var.kms_key_arn
        ]
      }
    ]
  })
}

# -----------------------------------------------------------------------------
# RDS Proxy (Primary)
# -----------------------------------------------------------------------------
resource "aws_db_proxy" "primary" {
  name                   = "${local.cluster_name}-proxy-primary"
  debug_logging          = false
  engine_family          = local.engine_family
  idle_client_timeout    = 1800
  require_tls            = true
  role_arn               = aws_iam_role.rds_proxy.arn
  vpc_security_group_ids = [aws_security_group.primary_db.id]
  vpc_subnet_ids         = var.primary_subnet_ids

  auth {
    auth_scheme = "SECRETS"
    description = "Use the secret for proxy auth"
    iam_auth    = "DISABLED"
    secret_arn  = aws_secretsmanager_secret.db_credentials.arn
  }
}

resource "aws_db_proxy_default_target_group" "primary" {
  db_proxy_name = aws_db_proxy.primary.name
  connection_pool_config {
    connection_borrow_timeout    = 120
    max_connections_percent      = 100
    max_idle_connections_percent = 50
  }
}

resource "aws_db_proxy_target" "primary_cluster" {
  db_cluster_identifier = aws_rds_cluster.primary.id
  db_proxy_name         = aws_db_proxy.primary.name
  target_group_name     = aws_db_proxy_default_target_group.primary.name
}

resource "aws_db_proxy_endpoint" "primary_ro" {
  db_proxy_name          = aws_db_proxy.primary.name
  db_proxy_endpoint_name = "${aws_db_proxy.primary.name}-ro"
  vpc_subnet_ids         = var.primary_subnet_ids
  vpc_security_group_ids = [aws_security_group.primary_db.id]
  target_role            = "READ_ONLY"
}

# -----------------------------------------------------------------------------
# IAM Role for RDS Proxy (DR)
# -----------------------------------------------------------------------------
resource "aws_iam_role" "rds_proxy_dr" {
  provider    = aws.dr
  name_prefix = "${local.cluster_name}-rds-proxy-dr-role-"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Action = "sts:AssumeRole"
        Effect = "Allow"
        Principal = {
          Service = "rds.amazonaws.com"
        }
      }
    ]
  })
}

resource "aws_iam_role_policy" "rds_proxy_secrets_dr" {
  provider = aws.dr
  name     = "secrets-access"
  role     = aws_iam_role.rds_proxy_dr.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Action = [
          "secretsmanager:GetSecretValue",
          "kms:Decrypt"
        ]
        Resource = [
          aws_secretsmanager_secret.db_credentials.arn,
          var.kms_key_arn
        ]
      }
    ]
  })
}

# -----------------------------------------------------------------------------
# RDS Proxy (DR)
# -----------------------------------------------------------------------------
resource "aws_db_proxy" "dr" {
  provider               = aws.dr
  name                   = "${local.cluster_name}-proxy-dr"
  debug_logging          = false
  engine_family          = local.engine_family
  idle_client_timeout    = 1800
  require_tls            = true
  role_arn               = aws_iam_role.rds_proxy_dr.arn
  vpc_security_group_ids = [aws_security_group.dr_db.id]
  vpc_subnet_ids         = var.dr_subnet_ids

  auth {
    auth_scheme = "SECRETS"
    description = "Use the secret for proxy auth"
    iam_auth    = "DISABLED"
    secret_arn  = aws_secretsmanager_secret.db_credentials.arn
  }
}

resource "aws_db_proxy_default_target_group" "dr" {
  provider      = aws.dr
  db_proxy_name = aws_db_proxy.dr.name
  connection_pool_config {
    connection_borrow_timeout    = 120
    max_connections_percent      = 100
    max_idle_connections_percent = 50
  }
}

resource "aws_db_proxy_target" "dr_cluster" {
  provider              = aws.dr
  db_cluster_identifier = aws_rds_cluster.dr.id
  db_proxy_name         = aws_db_proxy.dr.name
  target_group_name     = aws_db_proxy_default_target_group.dr.name
}

resource "aws_db_proxy_endpoint" "dr_ro" {
  provider               = aws.dr
  db_proxy_name          = aws_db_proxy.dr.name
  db_proxy_endpoint_name = "${aws_db_proxy.dr.name}-ro"
  vpc_subnet_ids         = var.dr_subnet_ids
  vpc_security_group_ids = [aws_security_group.dr_db.id]
  target_role            = "READ_ONLY"
}
