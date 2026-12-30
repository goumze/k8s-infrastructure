#!/usr/bin/env bash
# Runs at terraform destroy, before the EKS cluster is deleted. Deleting the
# NodeClaims lets Karpenter terminate their EC2 instances through finalizers.
# Once the cluster is gone, Karpenter can no longer clean them up.
set -euo pipefail

: "${CLUSTER_NAME:?CLUSTER_NAME is required}"
: "${AWS_REGION:?AWS_REGION is required}"

if ! aws eks describe-cluster --name "$CLUSTER_NAME" --region "$AWS_REGION" >/dev/null 2>&1; then
  echo "Cluster $CLUSTER_NAME does not exist; no Karpenter nodes to drain."
  exit 0
fi

export KUBECONFIG
KUBECONFIG="$(mktemp)"
trap 'rm -f "$KUBECONFIG"' EXIT
aws eks update-kubeconfig --name "$CLUSTER_NAME" --region "$AWS_REGION" >/dev/null

count=$(kubectl get nodeclaims.karpenter.sh -o name | wc -l)
echo "Deleting $count Karpenter NodeClaim(s) and waiting for their EC2 instances to terminate."
kubectl delete nodeclaims.karpenter.sh --all --wait=true --timeout=20m

remaining=$(kubectl get nodeclaims.karpenter.sh -o name | wc -l)
if [ "$remaining" -ne 0 ]; then
  echo "ERROR: $remaining NodeClaim(s) still exist; EC2 instances may still be running." >&2
  exit 1
fi
echo "All Karpenter EC2 instances are terminated."
