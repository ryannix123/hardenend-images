# Act 1: Smaller target (ten-minute talk track)

Runs anywhere the one-command deploy runs, including the Developer Sandbox.
Act 2, the remediation, is in `remediation-demo.md`.

The headline to land: **same app, one line changed, smaller target.**

## 1. Set the scene (1 minute)

"This is Acme Insurance. It is a small but real application: a Node.js front end,
a .NET pricing service and a PostgreSQL database, running on OpenShift."

Open the site. Point at the "Under the hood" panel: both services say UBI, and both
have a shell and an OS package manager (`microdnf`, `rpm`) in the image.

## 2. Buy a policy (2 minutes)

Walk through vehicle, driver, coverage. Get the quote. Buy it. Read the policy number.

"That is the customer's view. Nothing about it is going to change."

## 3. Show the one line (2 minutes)

```bash
diff services/quote-api/Containerfile services/quote-api/Containerfile.hardened
```

"Two files, one line apart: the base image. The pipeline refuses to build if they
drift any further than that."

Be straight about why it is that easy: exec-form entrypoint, no start-up script,
numeric non-root user, nothing installed at run time.

## 4. Switch live (2 minutes)

```bash
scripts/demo.sh hardened
```

Refresh. The panel now says Red Hat Hardened Images. The OS package manager is gone
from both services, and the .NET service has no shell at all. Buy another policy to
show the application behaves the same.

Say the Node.js part before someone else does: "The hardened Node.js image keeps bash
and npm, for compatibility with the standard Node.js image. What's gone is the OS
package manager, and most of the packages around the runtime. The scan numbers show
how much that matters."

Optional: `oc rsh deployment/quote-api` fails because there is no shell. That is the
point, and it is also the cost. Show `oc debug` or an ephemeral debug container as the
answer.

## 5. Show the numbers (2 minutes)

Open the latest pipeline run and scroll to the comparison table. Read the High and
Critical columns, then the package counts.

Say the caveat out loud: a scanner counts what it can read, so check more than one
signal before quoting a percentage.

## 6. Close (1 minute)

"Hardened images do not prevent a flaw in the runtime itself. They shrink what is
around it: less to patch, less to triage, less for an attacker to use. The way to find
out what that is worth for you is to try it on one of your own services for a sprint."

## Where this connects

- **Act 2.** A real critical CVE fixed through Dependabot, Argo CD and Argo Rollouts:
  `remediation-demo.md`.
- **Patch on build.** The nightly rebuild in the pipeline is that pattern.
- **Advanced Cluster Security.** Point ACS at the `acme-insurance` namespace to show
  both variants side by side, and use the network policies as the "fence" example.
- **Event-Driven Ansible.** A security event can trigger the same pipeline in place
  of the nightly schedule.
