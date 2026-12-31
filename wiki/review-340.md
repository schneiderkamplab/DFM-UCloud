---
type: Review
title: DFM UCloud 3.4.0 product and engineering review
description: Prioritized findings, fixture reproductions, acceptance criteria and effort for the next iteration.
---
# DFM UCloud 3.4.0 review

Reviewed 2026-12-31 against 3.4.0+35 at `8676190`. The quickest way to improve everyday use is to make background refresh predictable. A user who leaves a screen open should come back to the same selection, a trustworthy indication of freshness and a clear next action.

## How to read the priorities

P1 addresses misleading state, loss of work or substantial repeated cost. P2 addresses repeated friction and maintenance risk. P3 needs measurements or less frequent workflows. Estimates are engineering days for one developer familiar with the code, including fixture tests. Shared work overlaps. Native device validation, release processes and backend changes are excluded. Observed results come from synthetic Flutter runs on macOS. Design judgments and risks inferred from code are identified separately.

| Rank | Change | Impact | Days | Evidence |
|---|---|---|---|---|
| P1.1 | Reconcile workspace access on every successful directory update | Very high | 2–4 | Reproduced |
| P1.2 | Distinguish stale, unavailable and genuinely empty results | Very high | 3–5 | Reproduced |
| P1.3 | Preserve calculated folder sizes and scroll position | High | 2–4 | Reproduced |
| P1.4 | Recover uncertain job and grant submissions after a restart | Very high | 4–7 | Code risk |
| P1.5 | Bound refresh work for new jobs in large accounts | High | 3–5 | Measured |
| P2.1 | Repair small touch targets and narrow-screen control density | High | 1–3 | Measured and visual |
| P2.2 | Make location and workspace selection consistent | High | 3–5 | Visual |
| P2.3 | Separate opening a job from expanding it and acting on it | Medium–high | 2–3 | Visual |
| P2.4 | Separate live refresh from alert preferences and delivery | High | 2–3 | Code risk |
| P2.5 | Give refresh and navigation one owner each | High | 5–9 staged | Code structure |
| P2.6 | Show large folders progressively and defer metadata work | High for large drives | 4–7 | Code risk |
| P2.7 | Make multi-step edits reversible | Medium | 1–2 for catalog | Fixture journey |
| P2.8 | Test the full user journey and native boundaries | High | 3–6 initial | Coverage review |
| P2.9 | Make SSH and tmux exit messages match the session | Medium | 1–2 | Code path |
| P3.1 | Bound Assistant history work and clarify restored context | Medium | 3–5 | Code risk |
| P3.2 | Profile heavy telemetry before optimizing it | Medium | 1–2 profiling | Code risk |

## P1 · Correctness and continuity

### 1 · A workspace can disappear from the directory and remain selected

Open single-project Jobs in Language lab in the [research fixture](../test/research_fixture.dart). Remove its project from the next successful directory result while the activity endpoint still returns its previous data. Advance the clock two minutes. The project was absent from the directory but still selected with one running job. This demonstrates stale client state. The fixture establishes nothing about server permissions.

[Normal load](../lib/main.dart#L1149) replaces the project list. [Project events](../lib/workspace_refresh.dart#L85) and the [dashboard](../lib/dashboard.dart#L80) have separate reconciliation logic. Drives polling refreshes only the listing.

Use one validated directory result for all three paths. Invalidate affected responses and actions, preserve unsent edits separately, explain the change once and offer a workspace picker. A directory timeout should show uncertainty and allow retry. Never infer revocation from a failed read. Test periodic, manual, resumed and event updates, a delayed response for the old workspace, the personal workspace and accounts with access to one project only.

### 2 · An outage looks too much like losing all the jobs

Start with one running job and one queued job. Fail both browse calls on a timed refresh. Both collections become empty. Errors are present, but the prior useful view disappears. [Workspace loading](../lib/main.dart#L1183) clears specific lists on failure and updates a shared timestamp on full completion. A partial success can leave that timestamp unchanged. [Dashboard snapshots](../lib/workspace_snapshot.dart) separately track problems.

Represent each feed with data, last success, latest attempt and a typed failure. Show “Last checked 10:34 · Jobs unavailable · Retry” beside affected results. Retain clearly marked read-only rows on transient errors only. Clear them on sign-out, lost access or scope change. Show zero only for a successful empty response. Test independent Jobs, Queue, IP and wallet failures, recovery, partial successes and navigation during retry.

### 3 · Background refresh undoes a size calculation

Sort by largest, calculate missing sizes, then wait two minutes without interacting. In the [size fixture](../test/drive_sizes_test.dart), archive was 3 KiB ahead of big at 2 KiB. After only the parent was read again, the total disappeared, unknown sizes increased from one to two and archive moved below big. Remembering the sort preference alone does not preserve the view.

[Idle refresh](../lib/drives.dart#L247) clears [calculated sizes](../lib/drives.dart#L207). Keep recent estimates by account, workspace, drive, path and hidden-file policy. Prefer fresh provider totals. Invalidate changed ancestors on mutations and offer explicit recalculation for uncertain totals. Parent timestamps alone cannot establish recursive freshness. Verify stable row anchors across polls, hidden-file changes, moves, removals and partial scans. Avoid implicit recursive rescans.

### 4 · An uncertain submission needs to survive closing the editor

[Grant receipt handling](../lib/grant_application.dart#L523) warns about missing acknowledgement in memory. [Job recovery](../lib/launch.dart#L1224) depends on the words “Check Jobs” and an explicit save to preserve the unconfirmed flag. A lost response followed by closing the app could lead to a duplicate attempt. No duplicate was observed.

Record a minimal pending action before dispatch, scoped to account and workspace. Reconcile with returned IDs and sent applications or jobs. Keep ambiguous matches visible, offer a review link and require a fresh decision before another attempt. Do not retry writes automatically. Reopen after a simulated lost response and verify one outgoing attempt, including for Assistant-initiated submissions. Test a definite rejection separately.

### 5 · A single notification can trigger 50 reads

The 18-workspace fixture made 73 initial data calls plus a directory lookup. On the dashboard a known job cost three calls. An unknown ID cost 50, including 36 job-list reads and 14 address reads. In single-workspace Jobs a known job in a different workspace also triggered three reads. These are counts of fixture API calls, not production timings. [Batching](../lib/workspace_refresh.dart#L43) already handles bursts. [Snapshot patching](../lib/workspace_snapshot.dart#L181) broadens the search for unknown IDs.

Use a validated job-to-workspace index. If a scope cannot be resolved, coalesce discovery scans, prioritize visible spaces and delay IP reads until the running set changes or a connection needs them. Preserve eventual discovery and the manual refresh option. Measure requests and peak concurrency for 1, 18 and 100 workspaces. Repeated unknown events should share a scan. A confirmed unrelated event should cost zero on a single-workspace view. The new fixture verifies actual job placement even when the event hint names the wrong project.

## P2 · Interaction and maintainability

### 1 · Let the content lead on small screens

The Android semantics check at 375 × 800 measured the [All providers control](../lib/allocations.dart#L204) at 144 × 44 logical pixels. Raise the interactive height to at least 48. At 320 × 640 and 160% type the first job begins around y=340, both the search hint and Filters label truncate, and Resources shows no allocation card before scrolling. The grant tab is partially visible.

Keep the selected workspace and primary action visible. Combine search and filters into a compact row with an accessible label and active count. Collapse unchanged sorting and grouping into one summary. Move the role explanation next to Apply and keep it discoverable. Verify one meaningful record on the first screen at large type wherever possible, no clipped controls, full accessible names and keyboard traversal. Preserve readable type and adequate hit areas.

### 2 · Keep workspace scope visible without repeating it

At 1180 pixels the Overview repeats the workspace in the sidebar, title area and content strip. On mobile Jobs has a prominent switcher while other pages use a smaller header. On Drives the bottom selection says More, and two nearby overflow buttons belong to different sets of actions. Dashboard, Overview and Jobs can each answer “what is running?” for different scopes.

Keep the fixed [desktop Access and Settings entries](../lib/main.dart#L1705). Use one persistent scope control, distinctly labeled “All workspaces” or the project name. Use “Workspace overview” in navigation. Offer a pinned mobile destination such as Drives, with the current destination named when reached via More. Label overflow menus “More sections” and “File actions”. Verify switching between same-named projects and returning via Back restores filters, tab and scroll location without silently changing the project for a new job.

### 3 · Give every job row a predictable primary action

The [Jobs screen](../lib/jobs.dart) shows a right arrow next to the name and a down arrow at the right. Expert Overview gives the sample running job six actions including Details, SSH, Web and Addresses. The compact Beginner layout already does a good job of exposing connection actions.

Make the row body open Details, retain explicit SSH and Web buttons, and give the disclosure a single named purpose. Move Clone, Adjust time and other secondary actions to a consistent menu or expanded row. Preserve one-step access for frequent expert actions via keyboard or optional pinning. Test row activation, selection mode, tab order and connection settings separately, including queued jobs and jobs with no interface.

### 4 · Decouple live invalidation from OS notifications

[Alerts.start](../lib/alerts.dart#L98) fetches email preferences before connecting when delivery is enabled, then again for batches with notifications. An exception in preference lookup or delivery can end a healthy update stream. Polling provides recovery but increases time to visibility.

Keep one event listener. Forward invalidations independently and gate notification delivery on confirmed preferences. Retry preference failures independently without replaying alerts. Test failing settings, failed display, duplicate IDs, pause, sign-out and manual mode. A job card should update even when an alert cannot be delivered.

### 5 · Move coordination out of the home widget in stages

There are 64,397 Dart source lines under lib. [main.dart](../lib/main.dart) alone is 2,162 lines and declares 119 parts. Splitting files has improved navigation, but many extensions still share the state of one widget. Full and partial loads take different paths. The loader parses display text with `split(' •')` to decide which errors to clear. [Typed routes](../lib/workspace_routes.dart) coexist with numeric tab and section comparisons in refresh, navigation and view restoration.

First extract the typed feed state needed for P1.2. Give one coordinator responsibility for cancellation, invalidation, retry, scope and freshness. Then replace numeric routing at component boundaries with route identities. Move a feature into its own library only when its required inputs and outputs are explicit. Preserve serialized preferences. Test late completions and route transitions without mounting the entire shell, then keep a smaller number of end-to-end tap tests. Avoid a simultaneous state-management rewrite.

### 6 · Make large directories useful while loading

[Drive listing](../lib/drives.dart#L560) gathers all result pages before returning folder entries and starts root metadata reads even on a name sort. This can delay the first useful interaction. The lazy Jobs list is a useful precedent, though file sorting also needs correct global order.

Show a cached or first-page view with progress. Use server ordering only where it matches the selected sort. Otherwise clearly flag provisional order and stabilize selection by path. Prioritize visible root metadata and cancel stale work on navigation. Track first usable row, total calls, peak memory and selection integrity on a 10,000-entry fixture, a failed middle page and an interrupted size sort.

### 7 · Keep catalog edits together

Creating a [group or category](../lib/catalog_management.dart) asks for title, then description, then confirmation in separate dialogs. Correcting a title at the final review means starting over. Existing-version management also lives under New private version → Placement and version.

Use one editable form with inline review, retain values on Back, and offer “Manage existing version” alongside creating a new one. Keep the existing permission and source rechecks. Verify a correction, cancel, role loss and changed source without unintended fixture writes.

### 8 · Expand what the coverage result promises

The [feature report](../tool/coverage_report.py) is a useful regression signal. It maps representative files and some rows share the same file. Newer cross-cutting features also need explicit scenarios. Track entry, completion, cancellation, failure, restoration and scope changes for each critical journey. Include native adapters separately. A widget variant does not verify system dialogs, real device unlock, SSH negotiation, local model execution or platform file pickers.

Keep the six-screen render matrix and add targeted visual comparisons with pinned fonts. Check semantics and focus order on dialogs as well as root pages. Introduce release checks for stale data, interrupted submissions and refresh request counts once the corresponding fixes land. See [fixture evidence](testing.md).

### 9 · Explain what happens when leaving an embedded terminal

[The exit dialog](../lib/ssh/shell.dart#L937) uses the presence of a control object to choose between “Disconnect SSH?” and “Detach tmux?”. [Only integrated mode creates that object](../lib/ssh/connection.dart#L197). Ordinary app-launched tmux therefore gets the generic warning about foreground programs exiting, despite [requesting a tmux session](../lib/ssh_target.dart#L68).

Choose guidance from the requested mode and evidence of successful attachment. For ordinary tmux, explain that disconnecting normally leaves the session available and offer the last attached session on return. Reserve a definite detach message for known attachments. Keep generic SSH wording for a user who may have started an arbitrary command. Test exit, cancellation, connection loss and resume for plain SSH, tmux and integrated tmux using a synthetic terminal.

## P3 · Measure before changing architecture

1. **Assistant history.** [History persistence](../lib/chat_history.dart#L33) retains up to 100 eligible lines per conversation, uses a 30-day retention policy and serializes the set together when enabled. The existing new-context marker is helpful. [Continue a previous task](../lib/chat.dart#L969) seeds “Edit summary” with up to 800 characters each from the previous user and Assistant messages. Label them “Previous excerpts”, mark truncation and let the user choose a different turn before sending. A multi-turn resource draft may depend on constraints established earlier. Measure save and restore with 100 long conversations. If slow, split the index from per-thread data and save only changed conversations. Explain what history is visible to the model after reopening and keep the active MCP scope visible. Verify deletion, retention, storage failure and account separation.
2. **Live telemetry.** [Job updates](../lib/job.dart#L245) can rebuild the view for each packet. [Metrics](../lib/cloud.dart#L718) caps samples but removes entries from the start of a list. Profile eight GPUs, a long session and fast logs while switching tabs. If frame timings deteriorate, isolate plot repainting, batch visible updates and use a bounded queue. Verify peak values and timestamps survive sampling and reconnect.

## Suggested delivery order

Start with access reconciliation, typed failure states and calculated sizes. Include the small touch-target fix. Give the next increment to submission recovery and event traffic. Follow with navigation and job actions using the same scope model. Schedule larger refactors behind tests for the behavior they protect. Preserve the existing review-before-write flows, separate connection setup, remembered workspace settings and compact mode.
