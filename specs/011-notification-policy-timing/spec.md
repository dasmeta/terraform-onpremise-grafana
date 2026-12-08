# Feature Specification: Notification Policy Timing

**Feature Branch**: `011-notification-policy-timing`
**Created**: 2026-12-08
**Status**: Approved scope; implementation requested

## User Scenarios & Testing

### User Story 1 - Preserve selected notification delays (Priority: P1)

Operators can wait ten minutes for datasource-error notifications in selected non-production and shared monitoring routes without delaying production application alerts.

**Independent test**: A notification policy with a ten-minute child route retains that timing after configuration validation and plan generation; omitted timing retains previous behavior.

**Acceptance scenarios**:
1. Given explicit root and child timing, applying the supported interface retains those values at both nested policy levels.
2. Given omitted or null optional timing, existing root defaults and child inheritance remain unchanged.
3. Given existing receivers, matchers, continuation and grouping, changing timing preserves those settings.

## Requirements

- FR-001: Expose optional initial and nested notification timing without changing existing defaults.
- FR-002: Initial wait, group interval and repeat interval remain independently configurable; optional values do not become required.
- FR-003: Existing module/provider requirements, resource addresses, contact points and alert rule thresholds remain unchanged.
- FR-004: Shared module artifacts and public examples contain only generic names and no credentials or customer identifiers.

## Edge Cases

Explicit null follows provider defaults or parent timing inheritance. Nested policy timings must not be silently discarded. Production and ordinary alerts must not be captured by datasource-only matching.

## Success Criteria

- Explicit ten-minute notification waits survive the supported configuration interfaces at each supported policy depth.
- Omitted timing produces no additional mandatory configuration or changed default behavior.

## Assumptions and scope

This package is scoped to `.`. Shared-module packages cover only timing support; collector behavior applies only in the consumer package. The live change was authorized separately; this work prepares reviewable source changes, without merging or deploying additional infrastructure.
