# TEMPORARY: adopt the access entries EKS auto-created for the ACK and KRO
# capability roles. Remove this file once the first apply after this change succeeds.
import {
  to = module.eks_capabilities.aws_eks_access_entry.ack
  id = "fictional-bank-k8s:arn:aws:iam::251850081286:role/fictional-bank-k8s-ack-capability"
}

import {
  to = module.eks_capabilities.aws_eks_access_entry.kro
  id = "fictional-bank-k8s:arn:aws:iam::251850081286:role/fictional-bank-k8s-kro-capability"
}

import {
  to = module.eks_capabilities.aws_eks_access_policy_association.ack["arn:aws:eks::aws:cluster-access-policy/AmazonEKSACKPolicy"]
  id = "fictional-bank-k8s#arn:aws:iam::251850081286:role/fictional-bank-k8s-ack-capability#arn:aws:eks::aws:cluster-access-policy/AmazonEKSACKPolicy"
}

import {
  to = module.eks_capabilities.aws_eks_access_policy_association.kro["arn:aws:eks::aws:cluster-access-policy/AmazonEKSKROPolicy"]
  id = "fictional-bank-k8s#arn:aws:iam::251850081286:role/fictional-bank-k8s-kro-capability#arn:aws:eks::aws:cluster-access-policy/AmazonEKSKROPolicy"
}
