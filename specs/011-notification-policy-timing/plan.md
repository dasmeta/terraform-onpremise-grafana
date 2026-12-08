# Implementation Plan: notification-policy-timing

## Technical context and current state

Terraform >= 1.3 with existing Grafana provider constraints. Notification objects currently omit initial wait and nested timing fields. Optional object fields are discarded at typed wrapper boundaries. The resource module supports two child policy levels.

## Constitution and standards check

Follow operator instructions and the shared constitution Terraform module standards. The local constitution template is unfilled and supplies no additional active principles. Keep grouped optional inputs, existing provider/version layout, resource addresses and default behavior. Existing wrappers remain opinionated; this adds three timing attributes only. No new module or provider collection selection is needed. Timing support is supported by the existing provider boundary; existing notification resource capabilities are retained without a provider upgrade.

## Spec Kit evidence

`spec.md`, this `plan.md`, and `tasks.md` were created before module edits. Requirements are resolved from the approved ten-minute, non-production/shared scope. No speculative permission or access changes. CloudBrowser lookup in this investigation failed, so catalog facts are not assumed or written.

## Changes and dependencies

Expose optional initial and nested notification timing without changing existing defaults. Extend initial wait at the root and initial wait/group interval/repeat interval at each policy depth. Root initial wait remains the existing provider default when omitted; child null timing inherits its parent. Add generic examples and native plan tests to the resource module. Wrapper changes require a subsequent release/adoption of the resource module; do not invent unpublished versions or silently change pins. The consumer change also includes the already-validated ADOT template adjustment.

## Validation

Initialize before validation. Run fmt, validate and focused native tests for explicit, omitted and null timing. Check wrapper type conversion preserves each field. Render collector values for selected and unselected clusters, preserving limits and the full remaining configuration. Review all outgoing diffs and public metadata before pushing.

## Rollout, rollback and boundaries

Open linked PRs/MRs. Merge and release dependency modules before adopting their versions and enabling source-configured timing. Keep current pins in these PRs rather than introducing an unresolved release reference. Live notification policies and the collector were separately backed up and verified. Roll back source changes by reverting these commits; live rollback uses saved policy trees and the previous Helm release. No infrastructure apply or merge is authorized by this publication step.

## Risks

Until dependency releases are adopted, existing module pins can discard new timing fields. Document this dependency in each PR and do not claim the complete configuration is already persistent. Public examples and specifications stay generic. Existing unrelated dirty files are excluded using clean worktrees.

## Verification evidence

Focused input-boundary checks passed for explicit, omitted and null values. The notification resource validates and all three native plan tests pass on Terraform 1.9.8 (the CI runtime). The pre-existing Grafana mute-timing deprecation warning remains. Modern-capability classification: `out_of_scope_provider_bound` for replacing the existing notification API resource; the minimum Grafana provider boundary is unchanged and the established API is not migrated in this timing-only change.
