#!/usr/bin/env bash
# Runs at terraform destroy before the Argo CD root Helm release is uninstalled, while Argo CD is still running.
# It deletes the capability database Applications, which deletes the CapabilityDatabase CR through their
# resources finalizer. KRO and ACK then delete the RDS instance. This script waits for that chain to finish
# so the DB subnet group and security group are not deleted while RDS still uses them.
# If an object is stuck and no RDS instance exists, its finalizers are removed so the destroy can finish.
set -euo pipefail

: "${CLUSTER_NAME:?CLUSTER_NAME is required}"
: "${AWS_REGION:?AWS_REGION is required}"
ARGO_NAMESPACE="${ARGO_NAMESPACE:-argocd-managed}"
APP_NAMESPACE="${APP_NAMESPACE:-fictional-bank}"
TIMEOUT_SECONDS="${TIMEOUT_SECONDS:-2400}"
# Wait used for stuck objects when no RDS instance exists, before their finalizers are removed.
STALE_WAIT_SECONDS="${STALE_WAIT_SECONDS:-300}"
# Name of the CapabilityDatabase CR. The RDS identifier and the DB subnet group name derive from it.
DB_NAME="${DB_NAME:-fictional-bank-capability-db}"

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
  local timeout="$1"
  local description="$2"
  local kind="$3"
  shift 3
  local deadline=$((SECONDS + timeout))
  while true; do
    local remaining
    remaining=$(list_objects "$kind" "$@")
    if [ -z "$remaining" ]; then
      echo "$description: gone."
      return 0
    fi
    if [ "$SECONDS" -ge "$deadline" ]; then
      echo "ERROR: $description still present after ${timeout}s:" >&2
      echo "$remaining" >&2
      dump_stuck "$kind"
      return 1
    fi
    echo "$description: waiting for deletion..."
    sleep 20
  done
}

# Returns 0 if the RDS instance exists in AWS, 1 if it does not. Other AWS errors stop the script.
rds_exists() {
  if aws rds describe-db-instances --db-instance-identifier "$DB_NAME" --region "$AWS_REGION" >/dev/null 2>"$ERR_FILE"; then
    return 0
  fi
  if grep -q 'DBInstanceNotFound' "$ERR_FILE"; then
    return 1
  fi
  echo "ERROR: could not check RDS instance $DB_NAME:" >&2
  cat "$ERR_FILE" >&2
  exit 1
}

# Waits for one object to be deleted. If it is stuck and no RDS instance exists, the object's finalizers are
# removed so the deletion can finish. If RDS exists, the object is never force-cleared, because that would
# orphan a live database.
wait_or_force() {
  local description="$1"
  local kind="$2"
  local name="$3"
  local ns="$4"
  local timeout="$TIMEOUT_SECONDS"
  if ! rds_exists; then
    timeout="$STALE_WAIT_SECONDS"
  fi
  if wait_until_gone "$timeout" "$description" "$kind" -n "$ns" "$name"; then
    return 0
  fi
  if rds_exists; then
    echo "ERROR: RDS instance $DB_NAME still exists; not removing finalizers from $kind/$name." >&2
    return 1
  fi
  echo "RDS instance $DB_NAME does not exist. Removing finalizers from $kind/$name." >&2
  kubectl patch "$kind" "$name" -n "$ns" --type=merge -p '{"metadata":{"finalizers":null}}' >&2 || true
  wait_until_gone "$STALE_WAIT_SECONDS" "$description (after finalizer removal)" "$kind" -n "$ns" "$name"
}

# 1. Delete the capability database Applications while Argo CD is still running. Their resources finalizer prunes
#    the CapabilityDatabase CR and its child objects. Helm created these Applications directly, so nothing re-creates them.
kubectl delete application.argoproj.io capability-db-resources capability-db-rgds \
  -n "$ARGO_NAMESPACE" --ignore-not-found --wait=false
wait_or_force "Argo CD Application capability-db-resources" application.argoproj.io \
  capability-db-resources "$ARGO_NAMESPACE"
wait_or_force "Argo CD Application capability-db-rgds" application.argoproj.io \
  capability-db-rgds "$ARGO_NAMESPACE"

# 2. KRO deletes the CapabilityDatabase CR, and ACK deletes the RDS DBInstance.
wait_or_force "CapabilityDatabase" capabilitydatabases.capability.fictional-bank.io \
  "$DB_NAME" "$APP_NAMESPACE"
wait_or_force "ACK DBInstance (RDS)" dbinstances.rds.services.k8s.aws "$DB_NAME" "$APP_NAMESPACE"
wait_or_force "ACK DBSubnetGroup" dbsubnetgroups.rds.services.k8s.aws "${DB_NAME}-subnets" "$APP_NAMESPACE"

echo "Capability database removed. ACK drops the DBInstance only after RDS deletion completes."
