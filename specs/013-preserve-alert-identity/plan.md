# Implementation Plan: 013-preserve-alert-identity

**Branch**: work-monitoring-module-identity | **Spec**: [spec.md](spec.md)

## Summary
Prepare generic onpremise module compatibility fix. Execute source edits and local validation only; no production mutations, merge or release is authorized by this plan.

## Technical Context
Terraform existing provider bounds, YAML DSL for private consumer configuration, Python 3 standard library for isolated typed-input verification. Verification uses native Terraform mocked plan/apply tests and isolated command fixtures. Preserve existing module resource addresses and defaults.

## Constitution Check
The copied constitution file is an unratified template; operator AGENTS instructions and the shared constitution module/review guidance govern. CloudBrowser catalog maintenance is separate from source preparation; no CB write is authorized. Existing caller requiredness/provider versions remain unchanged. Public module artifacts contain generic names only. This existing-module improvement preserves the narrow wrapper; optional uid/is_paused expose existing resource behavior, not an arbitrary pass-through. No competing workflow/automation is changed. No breaking or requiredness change is proposed. Spec Kit specify, plan, tasks and implement are used in each affected repository before source edits. Post-design gates: pass.

## Research Decisions
- Use the owned folder UID directly rather than looking it up again, preserving its resource address.
- Explicit UID wins over uid_key hashing; omitted UID preserves old behavior. Forward optional pause decisions through typed boundaries.
- Prepare consumer adoption as an explicitly pending overlay until a fixed dependency is released; do not pin an invented version.
- Keep production collector set to Prometheus and current scaling endpoints unchanged.

## Project Structure
Onpremise: existing modules/dashboard and modules/alerts schemas/resources, focused tests and examples.
AWS wrapper: existing variables.tf custom-alert schema, focused schema test and adoption notes. Both upstream dependency pins need release adoption later.

## Validation
Run relevant native mocked Terraform tests, fmt and validate for module fixtures. Run actual root input casting checks and inspect git diff --check. Review public metadata and changed artifacts before push. Final remote saved-plan preservation and real recovery proof remain explicit execution gates.

## Release and Rollback
Release the fixed onpremise module first, then update both wrapper dependency pins and release the wrapper. Consumer adoption requires a fresh saved plan that preserves folder and alert identities. Revert unreleased source through normal review; runtime rollback requires its separately approved execution plan.

## CI and repository verification scope
Docs, examples, tests, pre-commit, validation and release configuration already exist. Add required preservation checks to the existing test workflow; no duplicate workflow or release publisher is added. Preserve existing directory layout; CI explicitly invokes the self-contained native fixture. Use CI Terraform 1.9.8 without raising consumer minimum versions. Existing unrelated failures remain documented separately.
