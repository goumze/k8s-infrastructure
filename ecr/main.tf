# Applied after the main stack and before images are pushed. Kept in its own state
# so the image registry is created last without a -target or -exclude apply.
module "ecr" {
  source = "../modules/ecr"

  repository_names = [
    "fictional-bank",
  ]
  force_delete = true
}
