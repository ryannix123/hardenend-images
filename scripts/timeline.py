#!/usr/bin/env python3
"""How long did the fix take? Prints the timeline for one pull request.

    scripts/timeline.py 42              # pull request number
    scripts/timeline.py 42 -n acme-insurance

    Pull request opened   09:02   Dependabot: Bump the base-images group...
    Merged                09:14   +12 min
    Promotion committed   09:19   +17 min   Promote web-hardened-latest sha256:...
    New build started     09:21   +19 min   web ReplicaSet web-7c9d...
    Live now              09:24   +22 min   Rollout web: Healthy

Run it right after you promote. Needs gh (logged in), git and oc. Read-only.
"""
import argparse
import json
import subprocess
from datetime import datetime, timezone


def run(*cmd):
    return subprocess.run(cmd, check=True, capture_output=True, text=True).stdout.strip()


def ts(s):
    return datetime.fromisoformat(s.replace("Z", "+00:00"))


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("pr", type=int)
    ap.add_argument("-n", "--namespace", default="acme-insurance")
    a = ap.parse_args()

    pr = json.loads(run("gh", "pr", "view", str(a.pr), "--json", "title,createdAt,mergedAt"))
    rows = [("Pull request opened", ts(pr["createdAt"]), pr["title"][:60])]
    if not pr.get("mergedAt"):
        rows.append(("Merged", None, "not merged yet"))
    else:
        merged = ts(pr["mergedAt"])
        rows.append(("Merged", merged, ""))
        run("git", "fetch", "-q", "origin", "main")
        log = run("git", "log", "origin/main", "--format=%cI%x09%s", "--grep=^Promote",
                  f"--since={merged.isoformat()}", "--reverse")
        first = next((l for l in log.splitlines() if l), "")
        if first:
            when, subject = first.split("\t", 1)
            rows.append(("Promotion committed", ts(when), subject[:60]))
        else:
            rows.append(("Promotion committed", None, "none yet"))

        rs = json.loads(run("oc", "get", "rs", "-n", a.namespace, "-l", "app=web", "-o", "json"))["items"]
        rs.sort(key=lambda r: r["metadata"]["creationTimestamp"])
        if rs and ts(rs[-1]["metadata"]["creationTimestamp"]) >= merged:
            rows.append(("New build started", ts(rs[-1]["metadata"]["creationTimestamp"]),
                         f"web ReplicaSet {rs[-1]['metadata']['name']}"))
        phase = run("oc", "get", "rollout", "web", "-n", a.namespace, "-o", "jsonpath={.status.phase}")
        rows.append(("Live now", datetime.now(timezone.utc), f"Rollout web: {phase or 'unknown'}"))

    start = rows[0][1]
    for label, when, note in rows:
        clock = when.astimezone().strftime("%H:%M") if when else "  -  "
        delta = f"+{int((when - start).total_seconds() // 60)} min" if when and when is not start else ""
        print(f"{label:<21} {clock}   {delta:<9} {note}")


if __name__ == "__main__":
    main()
