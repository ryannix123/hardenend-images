# Act 2: Faster fix

**Objective:** show a real, critical CVE leave production quickly and safely, using
only tools the customer already owns: GitHub with Dependabot, and OpenShift GitOps
(Argo CD and Argo Rollouts), which comes with OpenShift.

**The CVE:** CVE-2026-111497 ("node2shell"), a critical flaw in the Brotli code built
into Node.js. It is the front end (`web`) that is exposed, not the .NET service.

**The honest framing,** and the bridge from Act 1:

> Hardened Images would not have stopped this one. It is in Node.js itself, and the
> hardened image still has Node.js. What they change is how easy it is to see: one
> finding among a handful, not one among dozens. **Smaller target, so you can find
> it. Faster fix, so you can pull it.**

Runs on a cluster where you can install OpenShift GitOps (setup:
[gitops-rollouts.md](gitops-rollouts.md)). Act 1 runs anywhere, including the
Developer Sandbox ([demo-script.md](demo-script.md)).

## The day before

**1. Turn back the clock** to builds from before Red Hat shipped the Node.js fix. Look
up the fix date on the CVE page at access.redhat.com and pick a date a few days before it.

```bash
scripts/time-machine.sh list web ubi          # real builds, with dates
scripts/time-machine.sh list web hardened
scripts/time-machine.sh pin web both <YYYY-MM-DD>
git commit -am "Demo: start from base images before the node2shell fix" && git push
```

The pipeline builds the old images, and the promote workflow writes their digests to
`deploy/live`. Argo CD rolls them out. Promote the front end once
(`oc argo rollouts promote web -n acme-insurance`) so the vulnerable build is live.

**2. Check the "before" picture.** In the site's "Under the hood" panel, note the
Node.js version. In the latest pipeline run, the comparison table shows the findings
for both builds.

**Check that CVE-2026-111497 appears in the scan.** If Grype does not report it on the
hardened image, it cannot read that image's package data fully. Say so on stage rather
than skip it; it is the "scanner counts what it can read" caveat, live.

**3. Get the fix waiting.** In GitHub: **Insights > Dependency graph > Dependabot**,
**Check for updates** on the Docker entry. Dependabot opens **one** pull request that
moves both builds of `web` to current base images. Do not merge it.

**4. Check the pull request comment.** It must list **CVE-2026-111497** under
"Critical and high findings this pull request removes". If not, the "before" date is
after the fix: go back to step 1 with an earlier date.

**5. Safety.** You are now running a known-vulnerable runtime on purpose. If your
cluster's routes are reachable from the internet, restrict both routes to your own
address with the router's IP allow-list annotation, and take the demo down afterwards.

## On the day (10 minutes)

Have open: the site (live URL), the Dependabot pull request, Argo CD, and a terminal
running `oc argo rollouts get rollout web -n acme-insurance --watch`.

### 1. See it (2 minutes)

Open the site. Read the Node.js version from "Under the hood".

> "This is running a version of Node.js with a critical, published vulnerability. It
> works fine. That's exactly why things like this stay in production."

Open the comparison table from the last pipeline run. Point at the two rows for `web`.

> "On UBI, node2shell is one finding among [N]. On Hardened Images, one among [M].
> Hardened Images didn't stop it, because it's in Node.js itself. But which list would
> you rather triage at 2 a.m.?"

### 2. Fix it (2 minutes)

Open the Dependabot pull request.

> "Nobody went looking for this. Red Hat published fixed images, and a bot opened a
> pull request. Dependabot doesn't know about the CVE. It knows a newer build exists.
> You don't track the CVE; you track the fix."

Scroll to the pipeline's comment. Read the line for CVE-2026-111497.

> "The pipeline already built it and compared it with what's running. This is what
> merging does to production, by CVE ID."

**Merge.** That is human decision one.

### 3. Ship it (3 minutes)

The build takes a few minutes. Talk over it, then show the promotion commit when it
lands: *Promote web-hardened-latest sha256:...*

> "That commit is the change record: what changed, when, and which build. Nobody
> filed a ticket or logged into the cluster."

In Argo CD, click **Refresh** on the application. In the terminal, watch the new
`web` build start beside the old one and the smoke test run. The pricing service
promotes itself once its test passes.

> "Customers are still on the old build. The new one is running in production, tested,
> and waiting."

Open the **preview** URL. "Under the hood" shows the fixed Node.js version.

### 4. Promote (1 minute)

```bash
oc argo rollouts promote web -n acme-insurance
```

> "Human decision two. One command. And if I'm wrong, going back is a `git revert`
> and a traffic switch, because the old build is still running."

### 5. Prove it (2 minutes)

Refresh the live site: the patched Node.js version. Buy a policy to show nothing else
changed. Then:

```bash
scripts/timeline.py <pull request number>
```

> "From the pull request opening to the fix serving customers: [N] minutes. Two
> decisions, both recorded in Git. No change window."

Close: **Smaller target. Faster fix.**

## Reset for the next run

```bash
scripts/time-machine.sh pin web both <the same date>
git commit -am "Demo: reset to old base images" && git push
```

Promote the old build, then ask Dependabot to check for updates again.

## Things to know

- **Not run end to end yet.** Do a full dry run, including the reset.
- **Dependabot sees fixes, not CVEs,** for container images. The CVE link comes from
  the scan in the pull request comment. Dependabot does name CVEs for application
  packages (NuGet, npm), which is a separate feature.
- **The clock in `timeline.py` starts when the pull request opens.** In real life,
  Dependabot checks daily, so add up to a day between Red Hat shipping the image and
  the pull request appearing. Say that if someone asks about end-to-end time.
- **Both builds of `web` are turned back,** so the comparison is fair. The .NET service
  stays current; it still rolls out after the merge because every merge rebuilds both
  services.
