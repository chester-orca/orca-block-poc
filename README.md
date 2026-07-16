# Orca Container Image Vulnerabilities Policy: Block Mode PoC

This repo shows how Orca's **Container Image Vulnerabilities Policy** behaves in **Block** mode in a CI/CD pipeline, and clarifies what it does and doesn't enforce.

## Goal

Common question about this policy:

> "If the policy is in Block mode, does that mean only images that pass security checks can be deployed to our cloud environment?"

**Direct answer: no.** Block mode gates the CI/CD pipeline (build/PR stage), not the deployment step. To approximate "only passing images get deployed," pair it with a branch protection rule (blocks the merge) or, for Kubernetes targets, Orca's Admission Controller (blocks the deploy). This PoC demonstrates that distinction concretely.

## What's being tested

1. **CI/CD-stage gating**: does a scan fail the pipeline/PR when an image exceeds the vulnerability threshold?
2. **Merge-stage enforcement**: does a failed scan stop code from merging, or just mark the check failed?
3. **Deploy-stage enforcement**: out of scope for Block mode on this policy. Blocking a non-compliant image from being deployed into a running Kubernetes cluster requires Orca's **Admission Controller**, a separate capability.

## Orca platform setup steps

Configured directly in the Orca platform UI before the GitHub side:

**1. Set the policy to Block mode**
1. Navigate to **AppSec Management → Policies**.
2. Select *Orca Built-in - Container Image Vulnerabilities Policy*.
3. Change **Mode** from *Warn* to **Block**.
4. Click **Save**.

**2. Create a project**
1. Navigate to **AppSec → Management → Projects**.
2. Select **Create New**.
3. Create the project. A **project key** is generated here, used to correlate scan results from the pipeline back to this project so the right policy gets enforced.

**3. Generate a Shift Left API token**
1. Navigate to **Settings → Users & Permissions → API**.
2. Click **Create API Token**.
3. Set:
   - **Name**: a unique, identifiable name for the token.
   - **Never Expire**: checked, or set an expiration date.
   - **Role**: *Shift Left User*.
   - **Scope**: restrict to *Shift Left Projects* to limit it to this use case.
4. Click **Add**, then copy the token immediately. It can't be retrieved again once the window closes.
5. Store it as a GitHub Actions secret (`ORCA_SECURITY_API_TOKEN`), never in the repo itself.

## Setup

> This PoC uses GitHub Actions as the demo vehicle. The same Block-mode enforcement applies on any CI/CD platform, including Jenkins, GitLab CI, CircleCI, AWS CodeBuild, and Azure DevOps, since enforcement runs against the scan result, not the CI tool.

- Workflow: [`.github/workflows/scan.yml`](.github/workflows/scan.yml). Builds a Docker image and runs `orca-cli image scan` against it using a Shift Left API token and project key.
- Policy: *Orca Built-in - Container Image Vulnerabilities Policy*, set to **Block** mode under AppSec Management → Policies. The threshold that triggers a block (severity level, vulnerability count) is configurable per policy, not fixed.

## Test cases

| # | Scenario | Base image | Branch protection? | Action | Result |
|---|----------|------------|---------------------|--------|--------|
| 1 | Failing scan | `node:14.0.0` (known CVEs) | No | Direct push to `main` | Scan step fails (❌) in Actions; commit still lands on `main` since no branch protection is configured |
| 2 | Passing PR | Current patched base (e.g. `node:22-slim`) | No | Pull request into `main` | Scan step passes (✅); PR shows a passing check and can be merged |
| 3 | Failing PR | `node:14.0.0` (known CVEs) | No | Pull request into `main` | Scan step fails (❌); PR shows a failing check, but merge button is still clickable |
| 4 | Blocked merge | `node:14.0.0` (known CVEs) | Yes, required check = `build-and-scan` | Pull request into `main` | Scan step fails (❌); merge button is disabled, cannot merge until fixed |

Cases 1 to 3 have no branch protection rule, to show the difference between the pipeline flagging an image and the pipeline blocking the merge. These are not the same thing by default. Case 4 adds branch protection to show an actual hard block on merge.

**To enable branch protection for case 4:**
1. Repo → **Settings → Branches → Add branch protection rule**
2. Branch name pattern: `main`
3. Enable **Require status checks to pass before merging**
4. Select the scan job (`build-and-scan`) as a required check
5. Save

> Note: branch protection isn't absolute either. A repo admin can typically force-merge or force-push past a required check unless "Include administrators" (or the equivalent org-level enforcement) is also enabled.

## What this shows, and what it doesn't

**Shows:**
- Block mode fails the CI/CD scan when an image doesn't meet the policy's vulnerability threshold.
- This gives developers visible, actionable feedback before an image would normally be pushed to a registry.

**Doesn't show (out of scope for this policy):**
- Prevention of deployment to a live AWS or Azure environment. CI/CD Block mode affects the pipeline/PR/build stage only. It doesn't intercept a `kubectl apply`, an ECS task deployment, or an ARM/Terraform deploy.
- A hard block on merging, unless branch protection rules are separately configured to require the scan check to pass first.

## FAQ

**Can a vulnerable image still end up in our environment after this?**
Yes, unless it's paired with a branch protection rule requiring the scan check to pass before merge, and/or Orca's Admission Controller, which enforces policy at Kubernetes admission time by blocking non-compliant images from being admitted into a cluster on creation or update.

**We deploy to ECS/Fargate/Azure Container Instances, not Kubernetes. Is there deploy-time blocking for us?**
Admission Controller is Kubernetes/Gatekeeper-based and doesn't apply outside Kubernetes. For non-Kubernetes targets, CI/CD Block mode is currently the primary enforcement point in the pipeline.

**Does this retroactively catch images already in our registry?**
No. This PoC only covers new builds passing through the pipeline. Existing registry images aren't affected by this policy.

**How do we make this a hard block on merge, not just a failed check?**
Add a GitHub branch protection rule (or the equivalent in your CI/CD platform) that requires the Orca scan job as a required status check before a merge is allowed.

**Can someone bypass the branch protection rule?**
Yes, by default. A repo admin can typically force-merge or force-push past a required status check unless the rule is also configured to apply to administrators. This is a repo/org configuration choice, not something Orca controls.

**Does this apply only to GitHub Actions, or other CI/CD tools too?**
The policy enforcement is the same regardless of pipeline. Orca supports Block mode via Jenkins, GitLab CI, CircleCI, AWS CodeBuild, and Azure DevOps as well. This PoC uses GitHub Actions purely as the demo vehicle.

**Does turning on Block mode enforce this everywhere automatically?**
No. It only applies to pipelines that have the Orca scan step integrated. An image built or pushed outside that pipeline isn't scanned or blocked.

**Does Orca also catch issues after deployment?**
Yes, via continuous [registry scanning](https://docs.orcasecurity.io/sidescanning-technology) and [runtime sensors](https://docs.orcasecurity.io/dynamic-reachability-analysis), but that's detection, not blocking. It alerts on drift; it doesn't stop anything already running.

**Could an exception or risk acceptance rule let a vulnerable image pass anyway?**
Yes. If an exception is configured for a given finding, it can suppress the block even if the vulnerability would otherwise trigger it.

**Does this policy apply to one project or the whole tenant?**
Policies can be scoped per-project or tenant-wide. Worth confirming which applies here before assuming coverage extends beyond this repo.

## Sources

- [AppSec: Policies](https://docs.orcasecurity.io/shift-left-security-policies)
- [Admission Controller](https://docs.orcasecurity.io/admission-controller)
- [Admission Controller Architecture](https://docs.orcasecurity.io/admission-controller-architecture)
- [Container Image Security - GitHub Actions](https://docs.orcasecurity.io/container-image-scanning-integrating-orca-cli-with-github-actions)
- [Container Image Scanning via Orca CLI](https://docs.orcasecurity.io/container-image-scanning-via-orca-cli)
- [SideScanning Technology Overview](https://docs.orcasecurity.io/sidescanning-technology)
- [Dynamic Reachability Analysis](https://docs.orcasecurity.io/dynamic-reachability-analysis)
- [Phase 3: Incorporate Security into the SDLC](https://docs.orcasecurity.io/phase-3-incorporate-security-into-the-sdlc)