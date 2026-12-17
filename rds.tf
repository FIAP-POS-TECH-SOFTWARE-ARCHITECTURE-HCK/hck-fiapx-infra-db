# Um RDS para auth e video, com um banco lógico por serviço e ambiente
# (bootstrap.tf). Privado: só os nodes do EKS alcançam a porta 5432.

resource "aws_db_subnet_group" "main" {
  name       = "hck-fiapx-db"
  subnet_ids = local.k8s.public_subnet_ids
}

resource "aws_security_group" "rds" {
  name        = "hck-fiapx-db"
  description = "PostgreSQL do FIAP X: 5432 so a partir dos nodes do EKS"
  vpc_id      = local.k8s.vpc_id
}

resource "aws_vpc_security_group_ingress_rule" "rds_nodes" {
  security_group_id            = aws_security_group.rds.id
  description                  = "PostgreSQL a partir dos nodes do EKS"
  ip_protocol                  = "tcp"
  from_port                    = 5432
  to_port                      = 5432
  referenced_security_group_id = local.k8s.cluster_security_group_id
}

# Só - e _ como especiais: a senha entra crua na DATABASE_URL.
resource "random_password" "master" {
  length           = 32
  special          = true
  override_special = "-_"
}

resource "random_password" "usuario" {
  for_each = local.bancos

  length           = 32
  special          = true
  override_special = "-_"
}

resource "aws_db_instance" "main" {
  identifier     = "hck-fiapx-db"
  engine         = "postgres"
  engine_version = "17"
  instance_class = var.rds_instance_class

  allocated_storage = 20
  storage_type      = "gp3"
  storage_encrypted = true

  # O banco "postgres" padrão é o de administração; os dos serviços vêm do bootstrap.
  username = "fiapx_admin"
  password = random_password.master.result

  db_subnet_group_name   = aws_db_subnet_group.main.name
  vpc_security_group_ids = [aws_security_group.rds.id]
  publicly_accessible    = false
  multi_az               = false

  # Lab descartável: sem snapshot final nem backup automático, e o destroy não trava.
  backup_retention_period    = 0
  skip_final_snapshot        = true
  deletion_protection        = false
  auto_minor_version_upgrade = true
  apply_immediately          = true
}
