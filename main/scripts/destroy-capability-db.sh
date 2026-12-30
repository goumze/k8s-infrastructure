#!/usr/bin/env bash
# Runs at terraform destroy before the Argo CD root Helm release is uninstalled, while Argo CD is still running.
# It deletes the capability database Applications, which deletes the CapabilityDatabase CR through their
# resources finalizer. KRO and ACK then delete the RDS instance. This script waits for that chain to finish
# so the DB subnet group and security group are not deleted while RDS still uses them.
set -euo pipefail

: "${CLUSTER_NAME:?CLUSTER_NAME is required}"
: "${AWS_REGION:?AWS_REGION is required}"
ARGO_NAMESPACE="${ARGO_NAMESPACE:-argocd-managed}"
APP_NAMESPACE="${APP_NAMESPACE:-fictional-bank}"
TIMEOUT_SECONDS="${TIMEOUT_SECONDS:-2400}"

if ! aws eks describe-cluster --name "$CLUSTER_NAME" --region "$AWS_REGION" >/dev/null 2>&1; then
  echo "Cluster $CLUSTER_NAME does not exist; no capability database to remove."
  exit 0
fi

export KUBECONFIG
KUBECONFIG="$(mktemp)"
ERR_FILE="$(mktemp)"
trap 'rm -f "$KUBECONFIG" "$ERR_FILE"' EXIT
aws eks update-kubeconfig --name "$CLUSTER_NAME" --region "$AWS_REGION" >/dev/null

# Prints the matching object names. Returns 0 with empty output when the
# resource type is not installed or nothing exists. Any other error fails.
list_objects() {
  local out
  if ! out=$(kubectl get "$@" --ignore-not-found -o name 2>"$ERR_FILE"); then
    if grep -qiE 'NotFound|doesn.t have a resource type' "$ERR_FILE"; then
      return 0
    fi
    cat "$ERR_FILE" >&2
    return 1
  fi
  printf '%s\n' "$out"
}

# On timeout, print the stuck objects' finalizers and status conditions so the blocker is visible in CI logs.
dump_stuck() {
  local -a kinds=("$@")
  for item in "${kinds[@]}"; do
    echo "--- $item" >&2
    kubectl get "$item" --all-namespaces --ignore-not-found \
      -o custom-columns='NAME:.metadata.name,NAMESPACE:.metadata.namespace,FINALIZERS:.metadata.finalizers' >&2 || true
    kubectl get "$item" --all-namespaces --ignore-not-found -o jsonpath='{range .items[*]}{.metadata.name}{": "}{.status.conditions}{"\n"}{end}' >&2 || true
  done
}

wait_until_gone() {
  local description="$1"
  local kind="$2"
  shift 2
  local deadline=$((SECONDS + TIMEOUT_SECONDS))
  while true; do
    local remaining
    remaining=$(list_objects "$kind" "$@")
    if [ -z "$remaining" ]; then
      echo "$description: gone."
      return 0
    fi
    if [ "$SECONDS" -ge "$deadline" ]; then
      echo "ERROR: $description still present after ${TIMEOUT_SECONDS}s:" >&2
      echo "$remaining" >&2
      dump_stuck "$kind"
      return 1
    fi
    echo "$description: waiting for deletion..."
    sleep 20
  done
}

# 1. Delete the capability database Applications while Argo CD is still running. Their resources finalizer prunes
#    the CapabilityDatabase CR and its child objects. Helm created these Applications directly, so nothing re-creates them.
kubectl delete application.argoproj.io capability-db-resources capability-db-rgds \
  -n "$ARGO_NAMESPACE" --ignore-not-found --wait=false
wait_until_gone "Argo CD Applications" application.argoproj.io \
  -n "$ARGO_NAMESPACE" capability-db-resources capability-db-rgds

# 2. KRO deletes the CapabilityDatabase CR, and ACK deletes the RDS DBInstance.
wait_until_gone "CapabilityDatabase" capabilitydatabases.capability.fictional-bank.io \
  -n "$APP_NAMESPACE"
wait_until_gone "ACK DBInstance (RDS)" dbinstances.rds.services.k8s.aws -n "$APP_NAMESPACE"
wait_until_gone "ACK DBSubnetGroup" dbsubnetgroups.rds.services.k8s.aws -n "$APP_NAMESPACE"

echo "Capability database removed. ACK drops the DBInstance only after RDS deletion completes."
