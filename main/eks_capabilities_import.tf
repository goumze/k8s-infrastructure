# One-time import: the ACK and KRO capabilities were created by a previous run whose state was not saved.
# Remove this file after the first successful apply.
import {
  to = module.eks_capabilities.aws_eks_capability.ack
  id = "${module.eks_cluster.cluster_name},ack"
}

import {
  to = module.eks_capabilities.aws_eks_capability.kro
  id = "${module.eks_cluster.cluster_name},kro"
}
