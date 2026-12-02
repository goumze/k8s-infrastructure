terraform {
  required_providers {
    aws = {
      source = "hashicorp/aws"
    }
  }
}

resource "aws_ecr_repository" "this" {
  name                 = var.repository_name
  image_tag_mutability = "MUTABLE"
  force_delete         = true

  image_scanning_configuration {
    scan_on_push = true
  }
}

locals {
  source_hash = sha256(join("", [for f in sort(tolist(fileset(var.source_dir, "**"))) : filesha256("${var.source_dir}/${f}")]))
  image_uri   = "${aws_ecr_repository.this.repository_url}:${var.image_tag}"
}

# Builds and pushes the image on every change to the source directory. Runs on the machine
# or CI runner that applies Terraform, which needs Docker and AWS credentials.
resource "terraform_data" "push_image" {
  triggers_replace = {
    image_uri   = local.image_uri
    source_hash = local.source_hash
  }

  provisioner "local-exec" {
    interpreter = ["bash", "-c"]
    environment = {
      REGION     = var.region
      REGISTRY   = split("/", aws_ecr_repository.this.repository_url)[0]
      IMAGE      = local.image_uri
      SOURCE_DIR = var.source_dir
    }
    command = <<-EOT
      set -euo pipefail
      aws ecr get-login-password --region "$REGION" | docker login --username AWS --password-stdin "$REGISTRY"
      docker build -t "$IMAGE" "$SOURCE_DIR"
      docker push "$IMAGE"
    EOT
  }
}
