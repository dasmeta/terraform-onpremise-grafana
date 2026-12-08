# Feature Specification: Preserve existing alert identity and ownership

**Status**: Approved preparation scope; no production execution.

## User Scenarios & Testing
### User Story 1 - Preserve existing alerts (Priority: P1)
An operator can update monitoring without replacing owned folders/groups, remapping existing rule identities, or silently activating paused rules.
**Independent Test**: Mocked plans preserve owned-folder references and explicit name-to-UID/pause associations across rule reordering.
**Acceptance Scenarios**:
1. An internally owned dashboard folder is passed directly to its alert module without an additional title lookup.
2. An explicit existing rule identity takes precedence over generated identity while legacy defaults remain unchanged.
3. Per-alert pause decisions reach the generated alert.

## Requirements
- FR-001: Keep existing resource addresses and folder ownership.
- FR-002: Add optional identity and pause fields without changing defaults or requiredness.
- FR-003: Preserve hashed identity and legacy generated identity when explicit identity is omitted.
- FR-004: Provide focused regression tests and independently expressed usage documentation.
- FR-005: Do not change provider bounds, unrelated alerts, or production resources.

## Success Criteria
- All retained alerts keep their selected identity and paused state across reordering.
- Existing callers retain their former behavior when new options are omitted.
- Tests demonstrate folder ownership and identity preservation with no cloud or Grafana writes.

## Assumptions
This is backward-compatible source preparation. Consumer pin moves require a released dependency and a fresh plan; no release or deployment is implied.
