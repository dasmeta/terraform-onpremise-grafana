# Tasks: 013-preserve-alert-identity

- [x] T001 Establish Spec Kit and compatibility scope in specs/013-preserve-alert-identity/
- [x] T002 [US1] Add failing native regressions under tests/alert-identity/
- [x] T003 [US1] Preserve owned folder map in modules/dashboard/alerts.tf
- [x] T004 [US1] Forward explicit uid/is_paused through custom-rule schemas and rules/main.tf
- [x] T005 [US1] Forward Karpenter per-alert pause state in block-karpenter variables/output
- [x] T006 [US1] Document optional fields and generic example; run focused native tests
- [x] T007 Review and publish source preparation; release/adoption remain pending

## Dependencies
Setup precedes implementation. Verification precedes publication. Source changes and backup procedures can be reviewed independently; no production command is part of preparation.

## Implementation strategy
Implement preservation first, then recovery preparation and review. Tests use isolated mocks; production/recovery acceptance gates remain in the runbook, not checked off as executed work.
