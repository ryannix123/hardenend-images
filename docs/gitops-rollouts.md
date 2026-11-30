# Act 2 setup: OpenShift GitOps on your own cluster

One-time setup for the GitOps path (Argo CD and Argo Rollouts), which Act 2 of the
demo runs on. You need cluster administrator rights, so this is for a cluster you
control, not the Developer Sandbox. The talk track is in
[remediation-demo.md](remediation-demo.md).

## Who does what

| Tool | Job | Customer already owns it? |
|---|---|---|
| Dependabot | Notices Red Hat published a newer base image and opens a pull request | Yes, with GitHub |
| GitHub Actions | Builds, scans, comments on the pull request, and writes the new image digest to Git | Yes, with GitHub |
| Argo CD | Makes the cluster match Git | Yes: OpenShift GitOps is included with OpenShift |
| Argo Rollouts | Runs the new build beside the old one, smoke-tests it, switches traffic only when allowed | Yes: part of OpenShift GitOps |

## How a change reaches production

```
merge ──> build ──> promote workflow ──> commit to deploy/live ──> Argo CD sync ──> Argo Rollouts
          (push       (looks up the        (exact image           (cluster          (start beside live,
          to Quay)    newest digest)       digests)               matches Git)      smoke test, preview,
                                                                                    promote)
```

- `deploy/live/kustomization.yaml` names the **exact image digest** each service
  runs. Nobody edits those lines by hand: `.github/workflows/promote.yml` writes them
  after every merge to main, as a commit you can read.
- `deploy/live/BASE` says which build gets promoted: `hardened` or `ubi`. Change it and
  push to move production to the other build. That is Act 1's switch, done the GitOps way.
- Nightly rebuilds are not promoted automatically. Production changes when someone
  merges something. To promote a nightly build, run the promote workflow by hand.

## Two gates

| Gate | Where | What it is |
|---|---|---|
| **Machine** | both services | A smoke test calls the new build from inside the project. If it fails, the rollout aborts and customers never see it. |
| **Human** | `web` only | After the smoke test passes, the front end waits at a preview URL until a person promotes it. |

The pricing service promotes itself once its test passes; the front end waits. That
shows both styles side by side. In real use you choose per service.

## One-time setup

```bash
# 1. Install the Red Hat OpenShift GitOps operator from OperatorHub, then turn on
#    Argo Rollouts:
oc apply -f gitops/rolloutmanager.yaml

# 2. Create the project, let Argo CD manage it, and generate the database password
#    (it is never stored in Git):
oc new-project acme-insurance
oc label namespace acme-insurance argocd.argoproj.io/managed-by=openshift-gitops
oc create secret generic acme-db -n acme-insurance \
  --from-literal=POSTGRESQL_USER=acme \
  --from-literal=POSTGRESQL_DATABASE=acme \
  --from-literal=POSTGRESQL_PASSWORD="$(openssl rand -hex 16)"

# 3. Point Argo CD at the repository (edit repoURL in the file first if you forked it):
oc apply -f gitops/application.yaml

# 4. Find the two URLs, live and preview:
oc get route -n acme-insurance -o custom-columns=NAME:.metadata.name,HOST:.spec.host
```

In GitHub, the promote workflow needs to push to `main`. If `main` is protected, allow
GitHub Actions to push, or have the workflow open a pull request instead (ask me).

The CLI plugin makes rollouts easy to watch. Keep this in a second terminal:

```bash
brew install argoproj/tap/kubectl-argo-rollouts
oc argo rollouts get rollout web -n acme-insurance --watch
```

## Promote, abort, roll back

```bash
oc argo rollouts promote web -n acme-insurance   # the human gate: go
oc argo rollouts abort web -n acme-insurance     # before promoting: no, keep the old build
git revert --no-edit <promote commit> && git push   # after promoting: go back
```

Without the plugin, use the **Resume** and **Abort** actions on the `web` Rollout in
the Argo CD UI.

A revert to one of the last three builds skips the smoke test and the pause
(`rollbackWindow`), and the old pods are kept for ten minutes after a promotion, so
going back is a traffic switch, not a rebuild.

## Things to know

- **Not tested on a cluster yet.** Run the whole sequence once before presenting.
- **Argo CD polls Git about every three minutes.** Click **Refresh** on the
  Application to skip the wait on stage.
- **The first sync is not a rollout.** With nothing to compare against, the first
  build goes straight to live, with no smoke test and no pause.
- **Rollouts scope.** `gitops/rolloutmanager.yaml` creates the default cluster-wide
  instance in `openshift-gitops`. If the `web` Rollout sits with no status after a sync,
  the instance is not watching the project: check the operator's
  `CLUSTER_SCOPED_ARGO_ROLLOUTS_NAMESPACES` setting for your version.
- **Argo CD permissions.** The `managed-by` label gives the default Argo CD instance
  admin rights in the project. If the sync fails on the Rollout or AnalysisTemplate
  kinds, that instance needs rights to the `argoproj.io` resources there.
- **The two services roll out independently.** For a short time the live front end can
  call the new pricing service. Both behave the same, so it is harmless, and worth
  saying if asked.
- **Do not use `oc set image` or `scripts/demo.sh` here.** Argo CD puts it back. Git
  is the only way in, which is the point.
- **Secrets.** The database Secret is created by hand to keep the demo simple. A real
  setup would use Sealed Secrets or the External Secrets Operator.
