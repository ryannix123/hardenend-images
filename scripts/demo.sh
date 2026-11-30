#!/usr/bin/env bash
# Act 1 helper. Works from any directory, against whatever project you are
# logged in to.
#
#   scripts/demo.sh                 what is running now (UBI or Hardened Images)
#   scripts/demo.sh hardened        switch both services to Hardened Images
#   scripts/demo.sh ubi             switch both services back to UBI
#   scripts/demo.sh deploy          deploy the whole app (UBI), or update it in place
#   scripts/demo.sh deploy hardened ...starting on Hardened Images
#   scripts/demo.sh remove          delete everything the demo created
#
# "deploy" is safe to run again: it keeps the existing database password.
# Not for the GitOps path (Act 2): there, Git is the only way in.
# Run with bash even if started as "sh demo.sh".
if [ -z "${BASH_VERSION:-}" ]; then exec bash "$0" "$@"; fi
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TEMPLATE="${ROOT}/deploy/acme-insurance.yaml"
REPO="${IMAGE_REPO:-quay.io/ryan_nix/acme-insurance}"
SERVICES=(web quote-api)

die() { echo "$*" >&2; exit 1; }
usage() { sed -n '2,13p' "$0" | sed 's/^# \{0,1\}//'; exit "${1:-1}"; }
command -v oc >/dev/null || die "oc is required"
oc whoami >/dev/null 2>&1 || die "not logged in: run oc login first"

valid_base() { [[ "$1" == ubi || "$1" == hardened ]] || die "say ubi or hardened, not '$1'"; }

wait_for_rollout() {
  for s in "${SERVICES[@]}"; do oc rollout status "deployment/$s" --timeout=180s; done
}

# An earlier version of this demo made each Deployment follow an ImageStream.
# If that is still on the cluster it would undo a switch, so clear it first.
clear_old_triggers() {
  for s in "${SERVICES[@]}"; do
    oc annotate "deployment/$s" image.openshift.io/triggers- >/dev/null 2>&1 || true
  done
  oc delete imagestream acme-insurance --ignore-not-found >/dev/null
}

status() {
  oc get deployment/web >/dev/null 2>&1 || { echo "Not deployed in $(oc project -q). Run: $0 deploy"; return; }
  host=$(oc get route acme-insurance -o jsonpath='{.spec.host}' 2>/dev/null || true)
  if [[ -n "$host" ]] && command -v curl >/dev/null && command -v jq >/dev/null \
     && info=$(curl -fsS --max-time 10 "https://${host}/api/info" 2>/dev/null); then
    jq -r '.web, .api | "\(.service | . + "          " | .[0:10]) \(.baseImage) · \(.runtime) · base image built \((.baseCreated // "unknown") | .[0:10])"' <<<"$info"
  else
    for s in "${SERVICES[@]}"; do
      printf '%-10s %s\n' "$s" "$(oc get "deployment/$s" -o jsonpath='{.spec.template.spec.containers[0].image}')"
    done
  fi
  [[ -n "$host" ]] && echo "https://${host}"
  return 0
}

case "${1:-status}" in
  status)
    status ;;
  ubi|hardened|switch)
    base="$1"; [[ "$base" == switch ]] && base="${2:-}"   # "switch hardened" still works
    valid_base "$base"
    oc get deployment/web >/dev/null 2>&1 || die "Not deployed yet. Run: $0 deploy $base"
    clear_old_triggers
    for s in "${SERVICES[@]}"; do
      oc set image "deployment/$s" "$s=${REPO}:${s}-${base}-latest" >/dev/null
    done
    echo "Switching to ${base}..."
    wait_for_rollout
    echo; status ;;
  deploy)
    base="${2:-ubi}"; valid_base "$base"
    args=(-p "BASE=${base}" -p "IMAGE_REPO=${REPO}")
    if pw=$(oc extract secret/acme-db --keys=POSTGRESQL_PASSWORD --to=- 2>/dev/null) && [[ -n "$pw" ]]; then
      args+=(-p "DB_PASSWORD=${pw}")   # already deployed: keep the password the database has
    fi
    oc process -f "$TEMPLATE" "${args[@]}" | oc apply -f - >/dev/null
    clear_old_triggers
    echo "Deployed (${base}) to project $(oc project -q). Waiting for it to start..."
    oc rollout status deployment/acme-db --timeout=300s
    wait_for_rollout
    echo; status ;;
  remove)
    oc delete all,secret,pvc,networkpolicy -l app.kubernetes.io/part-of=acme-insurance ;;
  -h|--help|help)
    usage 0 ;;
  *)
    echo "Unknown option: $1"; echo; usage ;;
esac
