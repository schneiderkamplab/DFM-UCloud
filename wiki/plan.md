---
type: Development plan
title: Development plan
description: Scope, milestones and platform strategy.
---
# Development plan

Use one Flutter codebase for macOS, iOS, Linux, Windows and Android. Keep API and telemetry logic in Dart. Use platform integrations for login and external navigation. Follow the multi-runner layout of the DFM Mimir reference in `../HRM-Text-mps/native/app`. The unqualified HRM-Text path was absent.

1. Establish an interactive macOS session. Match the user identity with UCloud before presenting private data.
2. Aggregate explicitly scoped reads in [Dashboard](dashboard.md). Keep each job, project view and action bound to its own workspace. Ignore delayed responses after switching. Show permission and network failures separately from empty results.
3. Validate administration with PI, ADMIN and USER roles. Require explicit review of target user, action and project. The server decides permissions.
4. Search the catalog, select a version and compute product, configure inputs, review charges and submit once. Verify the queued job appears in the intended project.
5. Follow the job through execution. Render native charts, logs and per-rank controls. Hand off a fresh authorized HTTPS web session to the browser.
6. Verify real end-to-end flows on Mac before expanding platform-specific authentication and packaging. Track exit criteria in [TODOs](todo.md).
7. Support [local agent access](agents.md) through opt-in MCP with configurable duration, explicit workspace selection, per-client project choice and GPU availability queries. Keep credentials private and require local confirmation for writes by default. Allow an explicit warning and opt-out per action for [chat and other MCP clients](chat.md).

## 2.1.2 · Job runtime changes

Implemented locally — [runtime adjustments](../TODO.md#212--job-runtime-changes) for all five clients. Offer +1, +8 and +24 hours and custom hours and minutes. Accept negative hours to shorten a running job only on backends with verified support. Preview expiry and resource impact, recheck before submission and prevent immediate expiry. Use the same checks for the Assistant and MCP with confirmation enabled by default for both directions and separate warned waivers. Verify with synthetic fixtures only. No live UCloud or workload changes.
