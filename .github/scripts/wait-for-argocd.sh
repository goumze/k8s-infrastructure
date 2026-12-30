#!/usr/bin/env bash
# Waits until every Argo CD Application is Synced and Healthy. Each poll prints the
# applications and every resource they manage. Exits non-zero on timeout.
set -uo pipefail

NAMESPACE="${ARGOCD_NAMESPACE:-argocd-managed}"
TIMEOUT="${ARGOCD_WAIT_TIMEOUT:-2400}"
INTERVAL="${ARGOCD_POLL_INTERVAL:-30}"
DB_NAMESPACE="${CAPABILITY_DB_NAMESPACE:-fictional-bank}"
DB_JOB="capability-db-migrate"
start=$(date +%s)

print_apps() {
  printf '%-45s %-12s %-12s %s\n' APP SYNC HEALTH OPERATION
  jq -r '.items[] | [.metadata.name, (.status.sync.status // "Unknown"), (.status.health.status // "Unknown"), (.status.operationState.phase // "-")] | @tsv' <<<"$1" |
    while IFS=$'\t' read -r name sync health op; do
      printf '%-45s %-12s %-12s %s\n' "$name" "$sync" "$health" "$op"
    done
}

print_resources() {
  printf '%-34s %-28s %-24s %-10s %-12s %s\n' APP KIND NAMESPACE SYNC HEALTH NAME
  jq -r '.items[] | .metadata.name as $app | (.status.resources // [])[] |
    [$app, .kind, (.namespace // "-"), (.status // "-"), (.health.status // "-"), .name] | @tsv' <<<"$1" |
    while IFS=$'\t' read -r app kind ns sync health name; do
      printf '%-34s %-28s %-24s %-10s %-12s %s\n' "$app" "$kind" "$ns" "$sync" "$health" "$name"
    done
}

# Prints the failure messages Argo CD holds for apps that are not Synced and Healthy.
print_problems() {
  jq -r '.items[] | select(.status.sync.status != "Synced" or .status.health.status != "Healthy") |
    "APP \(.metadata.name): sync=\(.status.sync.status // "Unknown") health=\(.status.health.status // "Unknown") health-message=\(.status.health.message // "-")",
    (if .status.operationState.phase == "Failed" or .status.operationState.phase == "Error" then "  operation \(.status.operationState.phase): \(.status.operationState.message // "-")" else empty end),
    (.status.conditions // [] | .[] | "  condition \(.type): \(.message)"),
    ((.status.resources // [])[] | select((.health.status // "Healthy") != "Healthy" or (.status // "Synced") != "Synced") |
      "  resource \(.kind)/\(.name) sync=\(.status // "-") health=\(.health.status // "-") message=\(.health.message // "-")")' <<<"$1"
}

write_summary() {
  [[ -n "${GITHUB_STEP_SUMMARY:-}" ]] || return 0
  {
    echo "## Argo CD applications"
    echo
    echo "| App | Sync | Health |"
    echo "|---|---|---|"
    jq -r '.items[] | "| \(.metadata.name) | \(.status.sync.status // "Unknown") | \(.status.health.status // "Unknown") |"' <<<"$1"
    echo
    echo "## Managed resources"
    echo
    echo "| App | Kind | Namespace | Name | Sync | Health |"
    echo "|---|---|---|---|---|---|"
    jq -r '.items[] | .metadata.name as $app | (.status.resources // [])[] |
      "| \($app) | \(.kind) | \(.namespace // "-") | \(.name) | \(.status // "-") | \(.health.status // "-") |"' <<<"$1"
  } >>"$GITHUB_STEP_SUMMARY"
}

while true; do
  elapsed=$(( $(date +%s) - start ))
  if ! json=$(kubectl get applications.argoproj.io -n "$NAMESPACE" -o json 2>/dev/null); then
    echo "Could not list Argo CD Applications in $NAMESPACE yet (${elapsed}s); retrying."
    json='{"items":[]}'
  fi

  total=$(jq '.items | length' <<<"$json")
  healthy=$(jq '[.items[] | select(.status.sync.status == "Synced" and .status.health.status == "Healthy")] | length' <<<"$json")

  echo "::group::Argo CD state at ${elapsed}s: ${healthy}/${total} applications Synced and Healthy"
  print_apps "$json"
  echo
  print_resources "$json"
  echo
  print_problems "$json"
  echo "::endgroup::"

  if (( total > 0 && healthy == total )); then
    echo "All $total Argo CD applications are Synced and Healthy."
    break
  fi
  if (( elapsed >= TIMEOUT )); then
    echo "::error::Argo CD applications not Synced and Healthy after ${TIMEOUT}s."
    echo "::group::Argo CD failure details"
    print_problems "$json"
    echo "::endgroup::"
    write_summary "$json"
    exit 1
  fi
  sleep "$INTERVAL"
done

write_summary "$json"

if kubectl get job "$DB_JOB" -n "$DB_NAMESPACE" >/dev/null 2>&1; then
  echo "::group::Schema migration job logs ($DB_JOB)"
  kubectl logs "job/$DB_JOB" -n "$DB_NAMESPACE" --tail=200 || true
  echo "::endgroup::"
fi
