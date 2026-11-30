#!/usr/bin/env bash
# Set up the "before" picture for Act 2: pin a service's runtime base image to
# an OLDER real Red Hat build, from before a fix shipped. Dependabot then opens
# a pull request to move it to the current build, and that pull request is the
# fix you merge on stage.
#
#   scripts/time-machine.sh list web [ubi|hardened]        recent builds, with dates
#   scripts/time-machine.sh pin web both 2026-11-01        newest builds made before that date
#   scripts/time-machine.sh pin web ubi 120                newest UBI build at least 120 days old
#   scripts/time-machine.sh pin web hardened <tag>         an exact tag from the list
#
# "both" pins Containerfile (UBI) and Containerfile.hardened, which keeps the two
# files one FROM line apart, as the pipeline requires.
#
# Nothing is invented: every candidate is a real tag in Red Hat's registry, and
# the pipeline's pull request comment shows exactly which CVEs the fix removes.
# Needs skopeo and jq. Runs rootless and changes only files in this repository.
set -euo pipefail

cd "$(dirname "$0")/.."
die() { echo "$*" >&2; exit 1; }
usage() { sed -n '2,13p' "$0"; exit 1; }
for t in skopeo jq; do command -v "$t" >/dev/null || die "$t is required"; done

cmd="${1:-}"; svc="${2:-}"
[[ "$cmd" == list || "$cmd" == pin ]] && [[ -n "$svc" ]] || usage
[[ -d "services/${svc}" ]] || die "no such service: ${svc}"

containerfile() {  # $1 ubi|hardened
  [[ "$1" == hardened ]] && echo "services/${svc}/Containerfile.hardened" || echo "services/${svc}/Containerfile"
}

# The runtime image is the last FROM line. Sets: lineno, image, repo.
read_from() {
  local line
  line=$(grep -nE '^FROM[[:space:]]' "$1" | tail -1)
  lineno=${line%%:*}
  image=$(awk '{print $2}' <<<"${line#*:}")
  repo=${image%%@*}
  [[ "${repo##*/}" == *:* ]] && repo=${repo%:*}
  return 0
}

# Tags that look like versions or builds (24, 24.11, 10.1-1763, 9.6-1747219013,
# 1-59.1726663413); take the most recent 40 by version, then ask the registry
# when each one was built. Prints created<TAB>tag<TAB>digest, oldest first.
builds() {
  local tag info
  skopeo list-tags "docker://${repo}" | jq -r '.Tags[]' \
    | grep -E '^[0-9][0-9.]*(-[0-9][0-9.]*)?$' | sort -V | tail -40 \
    | while IFS= read -r tag; do
        info=$(skopeo inspect --no-tags --format '{{.Created}}	{{.Digest}}' "docker://${repo}:${tag}" 2>/dev/null) || continue
        created="${info%%	*}"; created="${created:0:10}T${created:11:8}"   # Go or RFC 3339 -> RFC 3339
        printf '%s\t%s\t%s\n' "$created" "$tag" "${info#*	}"
      done | sort
}

cutoff_for() {  # days-old or YYYY-MM-DD -> ISO timestamp
  if [[ "$1" =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}$ ]]; then
    echo "${1}T00:00:00"
  else
    date -u -d "-$1 days" +%Y-%m-%dT%H:%M:%S 2>/dev/null || date -u -v-"$1"d +%Y-%m-%dT%H:%M:%S
  fi
}

pin_one() {  # $1 ubi|hardened, $2 days|date|tag
  local file; file=$(containerfile "$1")
  read_from "$file"
  local all pick created tag digest newest
  all=$(builds); [[ -n "$all" ]] || die "no build tags found for ${repo}"
  if [[ "$2" =~ ^[0-9]+$ || "$2" =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}$ ]]; then
    pick=$(awk -F'\t' -v c="$(cutoff_for "$2")" '$1 < c' <<<"$all" | tail -1)
    [[ -n "$pick" ]] || die "${repo}: no build older than $2 among the most recent 40; try a later date"
  else
    pick=$(awk -F'\t' -v t="$2" '$2 == t' <<<"$all")
    [[ -n "$pick" ]] || die "${repo}: tag $2 not found; run: $0 list ${svc} $1"
  fi
  IFS=$'\t' read -r created tag digest <<<"$pick"
  newest=$(tail -1 <<<"$all" | cut -f1)
  # Keep any "AS <stage>" suffix on the FROM line.
  sed -i.bak -E "${lineno}s|^(FROM[[:space:]]+)[^[:space:]]+|\1${repo}:${tag}@${digest}|" "$file"
  rm -f "${file}.bak"
  echo "${file}"
  echo "  pinned to ${repo}:${tag}, built ${created%%T*} (newest build: ${newest%%T*})"
}

case "$cmd" in
  list)
    variant="${3:-ubi}"
    read_from "$(containerfile "$variant")"
    echo "Recent builds of ${repo}"
    echo "(now in $(containerfile "$variant"): ${image})"
    builds | awk -F'\t' '{printf "  %s  %s\n", substr($1,1,10), $2}'
    ;;
  pin)
    variant="${3:-}"; target="${4:-}"
    [[ -n "$target" ]] || usage
    case "$variant" in
      ubi|hardened) pin_one "$variant" "$target" ;;
      both)
        [[ "$target" =~ ^[0-9]+$ || "$target" =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}$ ]] \
          || die "'both' needs a number of days or a date; pin each variant separately to use a tag"
        pin_one ubi "$target"; pin_one hardened "$target" ;;
      *) usage ;;
    esac
    echo
    echo "Next: git commit -am 'Demo: start from older base images' && git push"
    echo "The pipeline rebuilds on the old base, and the promote workflow ships it."
    echo "Then ask Dependabot for the fix: Insights > Dependency graph > Dependabot > Check for updates."
    ;;
esac
