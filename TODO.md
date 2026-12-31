# UCloud app roadmap

## 3.5.0 · Local implementation and acceptance plan

All five clients use the shared Flutter implementation. Fixture verification only. The 3.5.0 release includes background rescans for a drive, project or all connected workspaces. Extract typed refresh, scope, navigation, presentation and submission recovery out of the home widget. Preserve existing workspace preferences and account isolation.

### How to read the priorities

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

### Local implementation record · 3.5.0+36

The detailed findings below describe the **3.4.0 baseline**. The project keeps [the original review](wiki/review-340.md), [the current Dart file map](wiki/architecture.md) and [fixture results and gaps](wiki/testing.md) separately. Each row has an implementation in shared Flutter code. Native acceptance remains separate from the host suite.

| Item | Change in this build | What to check in review |
|---|---|---|
| P1.1 | One directory reconciliation path in home_data.dart prunes stale selections, clipboard paths and navigation. It redirects a removed workspace and keeps failed lookups distinct. | Switch during delayed reads. Compare unavailability with removal. |
| P1.2 | WorkspaceController and WorkspaceLoader track typed feed failures and last successful times. Temporary single-workspace failures can show up to 20 past job, queue or allocation labels. | Expand read-only details and retry. Cross-workspace summaries use their own partial-result indicators. |
| P1.3 | Drives keeps quick estimates through idle polls. Manual scans retain every folder until a newer measurement, including across restart. See [scan scope and progress](wiki/dashboard.md#folder-sizes). | Recalculate after remote edits. Scroll restoration uses a pixel offset and cannot follow a row if it moves. |
| P1.4 | DeliveryJournal saves an attempt marker before dispatch and blocks duplicate job or grant sends until resolved. A fresh editor can show recent results and request explicit acknowledgement. | An ambiguous send requires user review. The client cannot prove acceptance after a lost response. |
| P1.5 | DashboardSnapshot checks known IDs first, defers repeated discovery for ten seconds and avoids IP reads for unchanged active sets. | Initial discovery remains linear. See scale_341_test.dart. |
| P2.1 | Resources uses a collapsible filter summary and accessible provider choices. Jobs compacts search and filtering. List tiles inherit the platform font. | Check large type, narrow layouts and visibility of the first job. |
| P2.2 | Desktop uses a single workspace selector for the active view. Appearance has an optional narrow-screen Drives shortcut when space permits. | Check return navigation with multiple projects and text enlargement. |
| P2.3 | Job bodies open details. Connection buttons and disclosure have distinct targets. Management controls on Overview can be pinned in Appearance. | Check compact, expanded and read-only views. |
| P2.4 | Stream events reach refresh independently of alert settings. OS delivery needs a successful settings read and retries preferences on the next batch without replaying past alerts. | Fail preferences and recover while the stream stays connected. |
| P2.5 | Extracted request coordination and reads into libraries and Home adapters into five named parts. | Numeric route adapters and extension coupling remain. See the architecture map. |
| P2.6 | A folder offers a read-only preview of up to 50 entries while pages load. Name-sorted drive metadata begins with 12 roots, then follows demand. | Ordering by metadata still needs all relevant values. Check navigation during pagination. |
| P2.7 | A single editable catalog form retains title and description through validation. Existing versions have a management entry point. | Correct invalid fields before review and cancel without writing. |
| P2.8 | Added recovery, alert, pagination, scale and telemetry fixtures to the existing journeys. Enforced tap targets without the old provider exception. | Font-pinned screenshots, geometry assertions and native fixture checks supplement coverage. Device acceptance is pending. |
| P2.9 | Disconnect wording follows plain SSH, tmux and integrated tmux. | Check the selected session and the effect on foreground programs. |
| P3.1 | TranscriptStore writes changed records before committing the history index. Previous excerpts are selectable and truncation is identified. | Check migration, reopening and clearing. Restoration still reads all retained threads. |
| P3.2 | Bounded sample windows, incremental observation processing and batched log redraws reduce repeated work. | Validate peak retention and collect frame timings on physical devices before drawing conclusions about rendering. |

### P1 · Correctness and continuity

#### 1 · A workspace can disappear from the directory and remain selected

Open single-project Jobs in Language lab in the [research fixture](test/research_fixture.dart). Remove its project from the next successful directory result while the activity endpoint still returns its previous data. Advance the clock two minutes. The project was absent from the directory but still selected with one running job. This demonstrates stale client state. The fixture establishes nothing about server permissions.

[Normal load](lib/home_data.dart) replaces the project list. [Project events](lib/workspace_refresh.dart) and the [dashboard](lib/dashboard.dart) have separate reconciliation logic. Drives polling refreshes only the listing.

Use one validated directory result for all three paths. Invalidate affected responses and actions, preserve unsent edits separately, explain the change once and offer a workspace picker. A directory timeout should show uncertainty and allow retry. Never infer revocation from a failed read. Test periodic, manual, resumed and event updates, a delayed response for the old workspace, the personal workspace and accounts with access to one project only.

#### 2 · An outage looks too much like losing all the jobs

Start with one running job and one queued job. Fail both browse calls on a timed refresh. Both collections become empty. Errors are present, but the prior useful view disappears. [Workspace loading](lib/home_data.dart) clears specific lists on failure and updates a shared timestamp on full completion. A partial success can leave that timestamp unchanged. [Dashboard snapshots](lib/workspace_snapshot.dart) separately track problems.

Represent each feed with data, last success, latest attempt and a typed failure. Show “Last checked 10:34 · Jobs unavailable · Retry” beside affected results. Retain clearly marked read-only rows on transient errors only. Clear them on sign-out, lost access or scope change. Show zero only for a successful empty response. Test independent Jobs, Queue, IP and wallet failures, recovery, partial successes and navigation during retry.

#### 3 · Background refresh undoes a size calculation

Sort by largest, calculate missing sizes, then wait two minutes without interacting. In the [size fixture](test/drive_sizes_test.dart), archive was 3 KiB ahead of big at 2 KiB. After only the parent was read again, the total disappeared, unknown sizes increased from one to two and archive moved below big. Remembering the sort preference alone does not preserve the view.

[Idle refresh](lib/drives.dart) clears [calculated sizes](lib/drives.dart). Keep recent estimates by account, workspace, drive, path and hidden-file policy. Prefer fresh provider totals. Invalidate changed ancestors on mutations and offer explicit recalculation for uncertain totals. Parent timestamps alone cannot establish recursive freshness. Verify stable row anchors across polls, hidden-file changes, moves, removals and partial scans. Avoid implicit recursive rescans.

#### 4 · An uncertain submission needs to survive closing the editor

[Grant receipt handling](lib/grant_application.dart) warns about missing acknowledgement in memory. [Job recovery](lib/launch.dart) depends on the words “Check Jobs” and an explicit save to preserve the unconfirmed flag. A lost response followed by closing the app could lead to a duplicate attempt. No duplicate was observed.

Record a minimal pending action before dispatch, scoped to account and workspace. Reconcile with returned IDs and sent applications or jobs. Keep ambiguous matches visible, offer a review link and require a fresh decision before another attempt. Do not retry writes automatically. Reopen after a simulated lost response and verify one outgoing attempt, including for Assistant-initiated submissions. Test a definite rejection separately.

#### 5 · A single notification can trigger 50 reads

The 18-workspace fixture made 73 initial data calls plus a directory lookup. On the dashboard a known job cost three calls. An unknown ID cost 50, including 36 job-list reads and 14 address reads. In single-workspace Jobs a known job in a different workspace also triggered three reads. These are counts of fixture API calls, not production timings. [Batching](lib/workspace_refresh.dart) already handles bursts. [Snapshot patching](lib/workspace_snapshot.dart) broadens the search for unknown IDs.

Use a validated job-to-workspace index. If a scope cannot be resolved, coalesce discovery scans, prioritize visible spaces and delay IP reads until the running set changes or a connection needs them. Preserve eventual discovery and the manual refresh option. Measure requests and peak concurrency for 1, 18 and 100 workspaces. Repeated unknown events should share a scan. A confirmed unrelated event should cost zero on a single-workspace view. The new fixture verifies actual job placement even when the event hint names the wrong project.

### P2 · Interaction and maintainability

#### 1 · Let the content lead on small screens

The Android semantics check at 375 × 800 measured the [All providers control](lib/allocations.dart) at 144 × 44 logical pixels. Raise the interactive height to at least 48. At 320 × 640 and 160% type the first job begins around y=340, both the search hint and Filters label truncate, and Resources shows no allocation card before scrolling. The grant tab is partially visible.

Keep the selected workspace and primary action visible. Combine search and filters into a compact row with an accessible label and active count. Collapse unchanged sorting and grouping into one summary. Move the role explanation next to Apply and keep it discoverable. Verify one meaningful record on the first screen at large type wherever possible, no clipped controls, full accessible names and keyboard traversal. Preserve readable type and adequate hit areas.

#### 2 · Keep workspace scope visible without repeating it

At 1180 pixels the Overview repeats the workspace in the sidebar, title area and content strip. On mobile Jobs has a prominent switcher while other pages use a smaller header. On Drives the bottom selection says More, and two nearby overflow buttons belong to different sets of actions. Dashboard, Overview and Jobs can each answer “what is running?” for different scopes.

Keep the fixed [desktop Access and Settings entries](lib/home_layout.dart). Use one persistent scope control, distinctly labeled “All workspaces” or the project name. Use “Workspace overview” in navigation. Offer a pinned mobile destination such as Drives, with the current destination named when reached via More. Label overflow menus “More sections” and “File actions”. Verify switching between same-named projects and returning via Back restores filters, tab and scroll location without silently changing the project for a new job.

#### 3 · Give every job row a predictable primary action

The [Jobs screen](lib/jobs.dart) shows a right arrow next to the name and a down arrow at the right. Expert Overview gives the sample running job six actions including Details, SSH, Web and Addresses. The compact Beginner layout already does a good job of exposing connection actions.

Make the row body open Details, retain explicit SSH and Web buttons, and give the disclosure a single named purpose. Move Clone, Adjust time and other secondary actions to a consistent menu or expanded row. Preserve one-step access for frequent expert actions via keyboard or optional pinning. Test row activation, selection mode, tab order and connection settings separately, including queued jobs and jobs with no interface.

#### 4 · Decouple live invalidation from OS notifications

[Alerts.start](lib/alerts.dart) fetches email preferences before connecting when delivery is enabled, then again for batches with notifications. An exception in preference lookup or delivery can end a healthy update stream. Polling provides recovery but increases time to visibility.

Keep one event listener. Forward invalidations independently and gate notification delivery on confirmed preferences. Retry preference failures independently without replaying alerts. Test failing settings, failed display, duplicate IDs, pause, sign-out and manual mode. A job card should update even when an alert cannot be delivered.

#### 5 · Move coordination out of the home widget in stages

There are 64,397 Dart source lines under lib. [main.dart](lib/main.dart) alone is 2,162 lines and declares 119 parts. Splitting files has improved navigation, but many extensions still share the state of one widget. Full and partial loads take different paths. The loader parses display text with `split(' •')` to decide which errors to clear. [Typed routes](lib/workspace_routes.dart) coexist with numeric tab and section comparisons in refresh, navigation and view restoration.

First extract the typed feed state needed for P1.2. Give one coordinator responsibility for cancellation, invalidation, retry, scope and freshness. Then replace numeric routing at component boundaries with route identities. Move a feature into its own library only when its required inputs and outputs are explicit. Preserve serialized preferences. Test late completions and route transitions without mounting the entire shell, then keep a smaller number of end-to-end tap tests. Avoid a simultaneous state-management rewrite.

#### 6 · Make large directories useful while loading

[Drive listing](lib/drives.dart) gathers all result pages before returning folder entries and starts root metadata reads even on a name sort. This can delay the first useful interaction. The lazy Jobs list is a useful precedent, though file sorting also needs correct global order.

Show a cached or first-page view with progress. Use server ordering only where it matches the selected sort. Otherwise clearly flag provisional order and stabilize selection by path. Prioritize visible root metadata and cancel stale work on navigation. Track first usable row, total calls, peak memory and selection integrity on a 10,000-entry fixture, a failed middle page and an interrupted size sort.

#### 7 · Keep catalog edits together

Creating a [group or category](lib/catalog_management.dart) asks for title, then description, then confirmation in separate dialogs. Correcting a title at the final review means starting over. Existing-version management also lives under New private version → Placement and version.

Use one editable form with inline review, retain values on Back, and offer “Manage existing version” alongside creating a new one. Keep the existing permission and source rechecks. Verify a correction, cancel, role loss and changed source without unintended fixture writes.

#### 8 · Expand what the coverage result promises

The [feature report](tool/coverage_report.py) is a useful regression signal. It maps representative files and some rows share the same file. Newer cross-cutting features also need explicit scenarios. Track entry, completion, cancellation, failure, restoration and scope changes for each critical journey. Include native adapters separately. A widget variant does not verify system dialogs, real device unlock, SSH negotiation, local model execution or platform file pickers.

Keep the six-screen render matrix and add targeted visual comparisons with pinned fonts. Check semantics and focus order on dialogs as well as root pages. Introduce release checks for stale data, interrupted submissions and refresh request counts once the corresponding fixes land. See [fixture evidence](wiki/testing.md).

#### 9 · Explain what happens when leaving an embedded terminal

[The exit dialog](lib/ssh/shell.dart) uses the presence of a control object to choose between “Disconnect SSH?” and “Detach tmux?”. [Only integrated mode creates that object](lib/ssh/connection.dart). Ordinary app-launched tmux therefore gets the generic warning about foreground programs exiting, despite [requesting a tmux session](lib/ssh_target.dart).

Choose guidance from the requested mode and evidence of successful attachment. For ordinary tmux, explain that disconnecting normally leaves the session available and offer the last attached session on return. Reserve a definite detach message for known attachments. Keep generic SSH wording for a user who may have started an arbitrary command. Test exit, cancellation, connection loss and resume for plain SSH, tmux and integrated tmux using a synthetic terminal.

### P3 · Measure before changing architecture

1. **Assistant history.** [History persistence](lib/chat_history.dart) retains up to 100 eligible lines per conversation, uses a 30-day retention policy and serializes the set together when enabled. The existing new-context marker is helpful. [Continue a previous task](lib/chat.dart) seeds “Edit summary” with up to 800 characters each from the previous user and Assistant messages. Label them “Previous excerpts”, mark truncation and let the user choose a different turn before sending. A multi-turn resource draft may depend on constraints established earlier. Measure save and restore with 100 long conversations. If slow, split the index from per-thread data and save only changed conversations. Explain what history is visible to the model after reopening and keep the active MCP scope visible. Verify deletion, retention, storage failure and account separation.
2. **Live telemetry.** [Job updates](lib/job.dart) can rebuild the view for each packet. [Metrics](lib/cloud.dart) caps samples but removes entries from the start of a list. Profile eight GPUs, a long session and fast logs while switching tabs. If frame timings deteriorate, isolate plot repainting, batch visible updates and use a bounded queue. Verify peak values and timestamps survive sampling and reconnect.

### Suggested delivery order

Start with access reconciliation, typed failure states and calculated sizes. Include the small touch-target fix. Give the next increment to submission recovery and event traffic. Follow with navigation and job actions using the same scope model. Schedule larger refactors behind tests for the behavior they protect. Preserve the existing review-before-write flows, separate connection setup, remembered workspace settings and compact mode.


## 3.4.0 · Reliability, interaction and architecture

The full review below is consolidated into **3.4.0+35**. The earlier 3.3.1+34 installation was a local checkpoint. All 15 items target the shared client on macOS, iOS, Android, Windows and Linux. The original impact and effort estimates below describe individual improvements and overlap. Administrator and provider features remain separate. [Current build evidence](wiki/state.md) · [Test procedures and remaining physical checks](wiki/testing.md).

| Review | Implementation in the local build | Verification |
|---|---|---|
| 01 | Preserve scope and query during directory outages. Gate stale rows and remove revoked scopes. | Full and token-only synthetic sessions, retry and removal |
| 02 | Load activity before balances, skip wallets in all-workspace Jobs, request addresses for running jobs, coalesce refreshes and route Drives refresh to the listing. | Delayed wallets, failed reads, overlapping loads and storage request counts |
| 03 | Give the workspace title a labeled hit area and qualify duplicate names. | Five platform variants and same-name projects |
| 04 | Combine search and sorting, condense status counts, show applied filters and provide Clear all filters. | Small and scaled screens, real taps, split pane and history |
| 05 | Surface draft status and retry next to the editor. | Save failure, latest edited text and reopening |
| 06 | Give launch and application receipts explicit outcomes and read-only checks in the original workspace. | Accepted write followed by lost reply, inspect result with exactly one submission |
| 07 | List hidden destinations by tier. Keep section options separate from remembered card density. | Beginner opens Applications and returns to compact Active, saved card preference survives recreation |
| 08 | Keep SSH and Web prominent. Put job management in Actions on narrow screens. | Running, queued, completed and read-only at 160% |
| 09 | Put breadcrumbs on their own line, label sort direction and group occasional actions in File tools. | Drive and file sort journeys, selection across refresh and long paths |
| 10 | Show Assistant scope and review policy at the composer. Identify excluded history and offer an editable summary. | Restored history, model and access changes, automatic actions and expiry |
| 11 | Register workspace routes with stable identifiers, aliases, parent and visibility. Read legacy numeric locations. | Route round trips, invalid identifiers and Quick find |
| 12 | Extract dashboard data, refresh policy, navigation history and view memory into separate libraries. | Widget-free fixture checks for late results, directory outage, account change and partial data |
| 13 | Build active and past jobs and conversation messages lazily. Reuse filtered and sorted job results during selection. | 1,000 jobs, a long chat, position retention and local profile comparison |
| 14 | Separate endpoint fingerprint, saved identity and job login recovery. | Mock storage, independent deletion and a new trust prompt |
| 15 | Add named journeys, light and dark captures, touch target checks and a native checklist. | See [testing](wiki/testing.md) |

- [x] Add hybrid updates to 3.4.0. Use the existing task stream independently of notification permission. Merge bursts, target job and balance reads, recheck project access, and retain foreground polling for missed changes. Respect Manual only.
- [x] Verify and [publish the hybrid build](https://github.com/schneiderkamplab/DFM-UCloud/releases/tag/v3.4.0) on GitHub for all five platforms.
- [x] Upload the signed iOS build to TestFlight, complete compliance, verify internal testing and submit both external groups.
- [ ] Confirm 3.4.0 is installable through the public link and invitations after Apple review.

### Automatic refresh

**First local build · 3.3.1+34.** Implemented directory recovery and removal handling (01), workspace controls and duplicate names (03), draft save feedback and retry (05), and focused fixture coverage (15). Drives listing refresh now avoids unrelated workspace reads. The 3.4.0 build extends this to the other workspace views. See [verification](wiki/state.md) and [refresh behavior](wiki/dashboard.md#automatic-refresh-and-recovery).

- [x] Settings → Appearance → Automatic refresh. Default to two minutes, balancing freshness against the 73-call multi-workspace fixture. Offer manual only, 30 seconds, 1, 2, 5 and 10 minutes. Budget 1–2 additional days.
- [x] Remember the interval across restarts. Apply changes immediately, cancel the previous timer and keep manual refresh available. Never overlap polls, interrupt editing, run a refresh behind a dialog or continue polling after disposal.
- [x] Explain which data refreshes. Keep notification delivery and live telemetry independent. Check preference failures, manual-only mode, slow loads and restart using synthetic data.
- [ ] Verify first-install and upgrade paths on physical phones, keyboard focus on desktop, large text, light/dark mode and screen-reader labels before publication.

### Baseline reproductions on 3.3.0

**1. An outage changes the scope.** Load the 18-workspace research fixture. Select Language lab on Dashboard. Fail the next project directory request during a quiet refresh. The app reports an error, drops to the personal workspace and clears the selection. Restore the directory and refresh again. All 18 workspaces reappear, with the filter still cleared. The header can label a partial result “Updated”. No access was revoked in this test.

**2. Refresh has three meanings on Drives.** The same paginated fixture produced the following counts at the Cloud.request boundary. These are synthetic request counts, not network timings. The harness invoked the same refresh handlers as the app and tapped the folder refresh control.

| Action | Project directory | Jobs | Wallets | IPs | Members | Storage | Total |
|:--|--:|--:|--:|--:|--:|--:|--:|
| Initial Dashboard | 4 | 36 | 19 | 14 | 0 | 0 | **73** |
| Drives, quiet refresh | 4 | 2 | 2 | 1 | 1 | 0 | **10** |
| Drives, header refresh | 4 | 2 | 2 | 1 | 1 | 3 | **13** |
| Drives, folder refresh | 0 | 0 | 0 | 0 | 0 | 3 | **3** |

**3. The controls crowd out the job.** At 375 × 800 the first Jobs card began around y=424. At 320 × 640 with 160% text it began around y=513. Queued required horizontal scrolling. Flutter reported no layout overflow. On simulated Android the workspace subtitle on Overview, Drives, Project and Resources measured about 75 × 17 logical pixels. The Dashboard count control was 42 high. Both miss Flutter’s 48 × 48 Android guideline. The Jobs workspace button is already a useful alternative.

### Prioritized changes

Estimates are working days for one engineer familiar with Flutter, including focused fixture tests. Each estimate covers the bounded first improvement described, with release work and physical-device verification separate. Priorities weigh reach, consequence, confidence and cost. The first three observations above are measured. Other findings are design judgments or risks inferred from the source.

#### 01 · Preserve the dashboard filter through failures
**High impact · 2–3 days · reproduced**

Treat directory unavailable, empty directory and access revoked as distinct states. Keep the chosen ID through transient failure. Display the last successful time, a partial-data banner and Retry. Withhold actions until access is current. Evict data on confirmed removal, sign-out or account change. Never fall back silently to All workspaces. Keep a previous snapshot only in the same authenticated session where appropriate.

**Pass when** a failed refresh followed by success restores the same project and query, while confirmed membership removal clears its data and explains the change. Test both a full session and a token-only account. [Dashboard gathering](https://github.com/schneiderkamplab/DFM-UCloud/blob/489937fab63f2306e796701668a9f1ddb8bea119/lib/dashboard.dart#L131) · [Header](https://github.com/schneiderkamplab/DFM-UCloud/blob/489937fab63f2306e796701668a9f1ddb8bea119/lib/dashboard.dart#L443)

#### 02 · Refresh what the user is looking at
**High impact · 4–7 days · reproduced**

Give Drives one obvious Refresh command and route the keyboard shortcut to it. Scope refresh by feature and workspace, combine concurrent requests and stop reloading unrelated sections on the 45-second timer. Keep alert delivery independent. On Dashboard prioritize jobs, stream in balances separately and load IPs only where needed. Keep the existing concurrency limit and generation checks.

**Pass when** refreshing the same drive fixture requests only its three storage reads and retains selection, path and sort. A failed wallet request must not block a job list. A stale response must never replace a newly selected workspace. [Timer](https://github.com/schneiderkamplab/DFM-UCloud/blob/489937fab63f2306e796701668a9f1ddb8bea119/lib/main.dart#L1096) · [Data loading](https://github.com/schneiderkamplab/DFM-UCloud/blob/489937fab63f2306e796701668a9f1ddb8bea119/lib/main.dart#L1170) · [Drives](https://github.com/schneiderkamplab/DFM-UCloud/blob/489937fab63f2306e796701668a9f1ddb8bea119/lib/drives.dart#L925)

#### 03 · Make the workspace a consistent, accessible control
**High impact · 1–2 days · measured**

Use one labeled workspace picker across screens. Make the whole title area interactive with a chevron, visible focus, screen-reader label and mobile hit area. Keep the full name discoverable. Show a short ID or parent for same-name projects in both the picker and the selected state. Reserve All workspaces for screens that support it.

**Pass when** both Imaging projects in the fixture remain distinguishable after selection, through a confirmation and after Back. Test 48 logical pixels on Android and 44 on iOS. [Small subtitle](https://github.com/schneiderkamplab/DFM-UCloud/blob/489937fab63f2306e796701668a9f1ddb8bea119/lib/main.dart#L1901) · [Jobs picker](https://github.com/schneiderkamplab/DFM-UCloud/blob/489937fab63f2306e796701668a9f1ddb8bea119/lib/jobs.dart#L16) · [Picker rows](https://github.com/schneiderkamplab/DFM-UCloud/blob/489937fab63f2306e796701668a9f1ddb8bea119/lib/navigation.dart#L114)

#### 04 · Put jobs above the fold
**High impact · 2–4 days · measured**

On phones retain the workspace picker, Active/Past and a short status filter with counts. Put search and sort in one row. Show active filter chips with a single Clear action. Remove the permanent explanatory strip and redundant count line. On wide screens put workspace, search and filter controls on the same row where they fit. Keep direct SSH and Web. Preserve Expert shortcuts and split view.

**Pass when** the first card starts within roughly 300 logical pixels at 375 × 800 with default text. At 160% text every status is reachable without an unexplained cut-off label. Compare against Overview, where the same fixtures start much higher. [Jobs](https://github.com/schneiderkamplab/DFM-UCloud/blob/489937fab63f2306e796701668a9f1ddb8bea119/lib/jobs.dart#L103) · [Subtabs](https://github.com/schneiderkamplab/DFM-UCloud/blob/489937fab63f2306e796701668a9f1ddb8bea119/lib/sections.dart#L118) · [Overview](https://github.com/schneiderkamplab/DFM-UCloud/blob/489937fab63f2306e796701668a9f1ddb8bea119/lib/overview.dart)

#### 05 · Make saving failures persistent
**High impact · 1–3 days · source review**

The draft writer reports a failure through a temporary notice. The grant footer can still say drafts save automatically. Distinguish Editing, Saving, Saved at time, and Could not save. Keep Retry and the reason next to the editor. Distinguish loss of local persistence from rejection by UCloud. Retain the existing leave guard and sensitive-content checks.

**Pass when** a forced write failure remains visible after a second notification, and a successful retry saves the most recent text and survives reopening. [Draft writer](https://github.com/schneiderkamplab/DFM-UCloud/blob/489937fab63f2306e796701668a9f1ddb8bea119/lib/editor_drafts.dart#L113) · [Grant footer](https://github.com/schneiderkamplab/DFM-UCloud/blob/489937fab63f2306e796701668a9f1ddb8bea119/lib/grant_application.dart#L686) · [Notice replacement](https://github.com/schneiderkamplab/DFM-UCloud/blob/489937fab63f2306e796701668a9f1ddb8bea119/lib/main.dart#L221)

#### 06 · Give uncertain submissions a direct recovery path
**High impact · 3–5 days · source review**

Launch already has Check Jobs. A grant with a lost reply instead asks the user to go and check applications. Provide a common result panel for confirmed, rejected and unconfirmed submissions. Link directly to the correct workspace’s sent applications or job. Preserve the request summary and draft. Keep domain-specific duplicate checks, confirmation rules and access revalidation. Never resend automatically.

**Pass when** a fixture accepts a write but drops its response. The user can reconcile it from the receipt, and exactly one write is recorded. Do not infer success from a similar name alone. [Launch](https://github.com/schneiderkamplab/DFM-UCloud/blob/489937fab63f2306e796701668a9f1ddb8bea119/lib/launch.dart#L895) · [Grants](https://github.com/schneiderkamplab/DFM-UCloud/blob/489937fab63f2306e796701668a9f1ddb8bea119/lib/grant_application.dart#L520) · [Runtime](https://github.com/schneiderkamplab/DFM-UCloud/blob/489937fab63f2306e796701668a9f1ddb8bea119/lib/runtime.dart#L317) · [Stop](https://github.com/schneiderkamplab/DFM-UCloud/blob/489937fab63f2306e796701668a9f1ddb8bea119/lib/stop_job.dart#L120)

#### 07 · Replace the global Show more effect with a choice
**High impact · 2–4 days · reproduced**

The More tools and Expert tools headings describe one toggle. In Beginner, revealing Applications simultaneously expands job cards and adds expert tabs. Offer a small section menu listing the actual destinations grouped by level. Selecting Applications should open just that destination. Make Expanded cards an independent, remembered display choice. Keep Quick find and access checks.

**Pass when** a Beginner can reach Applications, return to Active and see unchanged compact rows. Expert retains all destinations. Always show the selected destination, even when entered through a deep link. [Expansion state](https://github.com/schneiderkamplab/DFM-UCloud/blob/489937fab63f2306e796701668a9f1ddb8bea119/lib/interface_detail.dart#L294) · [Tab grouping](https://github.com/schneiderkamplab/DFM-UCloud/blob/489937fab63f2306e796701668a9f1ddb8bea119/lib/workspace.dart#L108)

#### 08 · Separate connection actions from job management
**High impact · 1–2 days · fixture layout**

Job details puts SSH, Web, Ask Assistant, Adjust time and other actions in a horizontally scrolling strip. On a phone a key operation can be just beyond the edge. Keep SSH and Web up front. Add a visible Actions menu with Adjust time, Clone, Assistant and a separately styled Stop or Cancel. Keep direct actions on wider displays.

**Pass when** a phone user can find Adjust time in two taps without swiping sideways. Verify queued, running, completed and read-only states. [Actions](https://github.com/schneiderkamplab/DFM-UCloud/blob/489937fab63f2306e796701668a9f1ddb8bea119/lib/job.dart#L372) · [Scrolling strip](https://github.com/schneiderkamplab/DFM-UCloud/blob/489937fab63f2306e796701668a9f1ddb8bea119/lib/job.dart#L599)

#### 09 · Group the Drives toolbar by task
**Medium–high impact · 2–3 days · fixture layout**

Breadcrumbs, transfer status, size comparison, path entry and sorting share one wrapping row. Sort landed alone on a second row at 375 pixels. Give the path a line of its own. Show “Size ↓” or “Modified ↓” as a labeled control. Keep the member-files toggle near the drive list. Put occasional tools in a menu and show active transfers as a status item.

**Pass when** sort order is readable before opening a menu, long folders do not push actions down several rows, and changing workspace restores each sort preference. [Toolbar](https://github.com/schneiderkamplab/DFM-UCloud/blob/489937fab63f2306e796701668a9f1ddb8bea119/lib/drives.dart#L902) · [Folder sizes](https://github.com/schneiderkamplab/DFM-UCloud/blob/489937fab63f2306e796701668a9f1ddb8bea119/lib/drive_sizes.dart#L71)

#### 10 · Make Assistant scope and memory explicit
**Medium–high impact · 2–4 days · source review**

The setup copy explains local history, but a returning user can read earlier messages that the model cannot see. Show a compact persistent summary such as “On device · 3 workspaces · Review required”. Show automatic actions if any are waived. Mark restored context boundaries directly above the composer when relevant. Offer an explicit, editable summary for continuing a previous task. Do not silently resend history or restore expired permissions.

**Pass when** changing models, expiring MCP access, switching chats and restarting make it clear which workspaces, actions and messages the next turn can use. Test a read-only model and an account with automatic actions. [History](https://github.com/schneiderkamplab/DFM-UCloud/blob/489937fab63f2306e796701668a9f1ddb8bea119/lib/chat.dart#L242) · [Context reset](https://github.com/schneiderkamplab/DFM-UCloud/blob/489937fab63f2306e796701668a9f1ddb8bea119/lib/chat.dart#L594) · [Storage](https://github.com/schneiderkamplab/DFM-UCloud/blob/489937fab63f2306e796701668a9f1ddb8bea119/lib/chat_history.dart#L27)

#### 11 · Replace label-driven navigation with typed destinations
**High engineering impact · 4–7 days for Jobs and Drives · source review**

Page numbers select sections. English strings determine which widget is rendered and its minimum interface level. An unknown label defaults to Beginner. A copy edit can change visibility. Define stable destination IDs with title, parent, minimum level and search aliases. Derive navigation and Quick find from these definitions. Keep authorization independent and migrate the saved numeric locations explicitly.

**Pass when** changing a label leaves navigation, restored locations, keyboard shortcuts, role filters and mode visibility unchanged. Test a 3.3.0 saved location and unknown IDs. [Section dispatch](https://github.com/schneiderkamplab/DFM-UCloud/blob/489937fab63f2306e796701668a9f1ddb8bea119/lib/workspace.dart#L3) · [Tool levels](https://github.com/schneiderkamplab/DFM-UCloud/blob/489937fab63f2306e796701668a9f1ddb8bea119/lib/interface_detail.dart#L22) · [Stored location](https://github.com/schneiderkamplab/DFM-UCloud/blob/489937fab63f2306e796701668a9f1ddb8bea119/lib/view_memory.dart#L46) · [Quick find](https://github.com/schneiderkamplab/DFM-UCloud/blob/489937fab63f2306e796701668a9f1ddb8bea119/lib/quick_find.dart#L4)

#### 12 · Split the shared Home state along ownership boundaries
**High engineering impact · 5–8 days for the first extraction · source review**

Across 203 Dart files, main.dart has 117 part directives. There are 45 extensions on the same private Home state across 41 files. Moving code into more part files leaves shared mutable state accessible everywhere. First extract the dashboard snapshot and refresh policy behind a small interface that accepts a workspace ID and returns explicit results. Then move navigation and view memory into their own library. Leave screen rendering and dialog context in Flutter widgets.

**Pass when** directory outage, account change, late results and partial refresh run as deterministic unit tests without a widget tree. New features should need no additional Home extension. This overlaps item 02. [Home](https://github.com/schneiderkamplab/DFM-UCloud/blob/489937fab63f2306e796701668a9f1ddb8bea119/lib/main.dart#L836) · [Dashboard](https://github.com/schneiderkamplab/DFM-UCloud/blob/489937fab63f2306e796701668a9f1ddb8bea119/lib/dashboard.dart#L131) · [View memory](https://github.com/schneiderkamplab/DFM-UCloud/blob/489937fab63f2306e796701668a9f1ddb8bea119/lib/view_memory.dart#L18)

#### 13 · Build long lists lazily and measure the result
**Medium impact · 2–4 days · performance risk**

Jobs constructs a widget for every matching job. Chat constructs the full message widget list on rebuild. Dashboard already uses sliver builders. Reuse that approach, preserve stable keys and avoid recomputing search and sort when only selection changes. Separate API paging from UI virtualization.

**Pass when** 1,000 synthetic jobs and a long conversation retain scroll position and selection after updates. Compare widget construction counts and frame times in profile mode before extending this change. No device performance regression was measured in this review. [Jobs](https://github.com/schneiderkamplab/DFM-UCloud/blob/489937fab63f2306e796701668a9f1ddb8bea119/lib/jobs.dart#L245) · [Chat](https://github.com/schneiderkamplab/DFM-UCloud/blob/489937fab63f2306e796701668a9f1ddb8bea119/lib/chat.dart#L1129) · [Dashboard precedent](https://github.com/schneiderkamplab/DFM-UCloud/blob/489937fab63f2306e796701668a9f1ddb8bea119/lib/dashboard.dart#L632)

#### 14 · Separate SSH host trust from the saved identity
**Medium impact · 2–3 days · source review**

The Host trust command combines forgetting a server fingerprint, clearing the saved key for that address and resetting job login preferences. These are distinct recovery tasks. Provide separate actions with precise wording about host-specific state, the device key library and UCloud registration. Keep the existing confirmation and fingerprint verification.

**Pass when** clearing only host trust triggers a fresh fingerprint prompt and preserves the login preference and device key. Removing the host-specific identity must leave registered public keys untouched. [Combined action](https://github.com/schneiderkamplab/DFM-UCloud/blob/489937fab63f2306e796701668a9f1ddb8bea119/lib/ssh/shell.dart#L268) · [Host storage](https://github.com/schneiderkamplab/DFM-UCloud/blob/489937fab63f2306e796701668a9f1ddb8bea119/lib/ssh/identities.dart#L173)

#### 15 · Add interaction and failure checks alongside line coverage
**High leverage · 2–4 days for an initial suite · test review**

The existing feature estimate maps lines in representative files to features. Keep it as a breadth indicator. Add a separate set of named journeys with explicit success conditions. Start with interrupted refresh, failed draft save, duplicate workspace titles, lost write responses and large-text navigation. Use real taps for the entry path, asserting the resulting workspace and action, alongside direct state tests.

**Pass when** shrinking the workspace control, dropping the current project on a timeout or losing a required action at 160% text fails CI. Add light and dark screenshots for key states and a short physical-device checklist for native authentication, terminal input and assistive technology. [Coverage method](https://github.com/schneiderkamplab/DFM-UCloud/blob/489937fab63f2306e796701668a9f1ddb8bea119/wiki/testing.md) · [Fixture setup](https://github.com/schneiderkamplab/DFM-UCloud/blob/489937fab63f2306e796701668a9f1ddb8bea119/test/journey_fixtures.dart#L6) · [Interaction tests](https://github.com/schneiderkamplab/DFM-UCloud/blob/489937fab63f2306e796701668a9f1ddb8bea119/test/interface_detail_test.dart#L39)

## 3.1.0 · Ordinary-user feature superiority

[Scope](#scope-310) · [Access](#access-310) · [Drives](#drives-310) · [Jobs and resources](#jobs-310) · [Spending and grants](#usage-310) · [AI comparison](#ai-310) · [Acceptance](#acceptance-310) · [Elevated roles](#roles-310)

**[3.1.0 released](https://github.com/schneiderkamplab/DFM-UCloud/releases/tag/v3.1.0).** Both internal TestFlight groups are testing. Both external groups are awaiting Apple review. See [the implementation review](#implementation-310) for remaining coverage gaps.

**Verdict as of 2026-12-29.** 3.0.0 has useful advantages for multi-workspace jobs, SSH, alerts and assisted work. It still sends ordinary users back to the web for common tasks such as editing a file, importing a job setup, configuring a firewall or replying to a grant reviewer. The local fork misses major upstream accounting and AI changes.

| Area | Where 3.0.0 stands | What still requires the web or further verification |
|---|---|---|
| Account and access · A01–A10 | Browser and workspace credentials, local SSH identities and device handoff | Server preferences, sessions, provider onboarding and narrower token permissions |
| Drives · D01–D10 | Browse and organize files, compare sizes, share folders and manage devices | Content editing, resumable transfer, link management and folder synchronization |
| Jobs and resources · J01–J17 | Strong cross-workspace search, cloning, monitoring and embedded tmux | Specialized launch widgets, firewall and network options, VNC, VM and stack operations |
| Spend and projects · R01–R08 | Balances, usage summaries, application forms and assisted renewal | Detailed reports, new-project applications and post-submission changes |
| AI · AI01–AI15 | Portable personal Assistant with MCP plus a narrower workspace chat | Provider attachments, media, sandbox results and developer diagnostics |

<a id="scope-310"></a>

### Baseline and release criteria

- Compare [official SDU-eScience/UCloud at 490faeb63f](https://github.com/SDU-eScience/UCloud/tree/490faeb63faaa2da519df168fa3206895dc00d12/frontend-web/webclient/app) (remote HEAD checked December 29) with [DFM UCloud v3.0.0 at ad684db](https://github.com/schneiderkamplab/DFM-UCloud/tree/ad684db0fb4d2ebe4a4427805f78ab94a32010c2/lib). The local fork at 74a8a8aab2 differs in 191 web app files. Use the official tree for web behavior and the matching backend for contracts. Do not copy deployment assumptions from the fork.
- This is a source review of routes, menus, forms, actions and native handlers. It does not establish which flags SDU enables, provider support, production permissions or successful live operation. See [3.0.0 verification](wiki/state.md), [integration notes](wiki/contracts.md) and [fixture tests](test). Prior tests establish a baseline, not acceptance of these rows.
- **Ordinary user** means a signed-in person acting for themselves, a project member, an applicant or an owner of a resource with delegated permissions. Include project creation applications, private app authorship, invitation acceptance and permitted management of one's own resources. Split off actions requiring PI, project administrator, grant giver, curator, platform staff or provider authority. A person with several roles should see only the actions allowed in the current scope.
- **Core** means the principal action exists. **Partial** means the native outcome is narrower. **Gap** means no equivalent user workflow was found. **Check** means availability, semantics or end-to-end equivalence needs evidence. **Extra** means an advantage identified in this comparison. Each line separates today's evidence from proposed work. All unchecked rows need verification, including Core. No percentage score until the denominator is known.
- [ ] **Inventory gate.** [98 mapped route declarations and 60 review IDs](REVIEW-3.1.md#route-inventory) checked locally. Pin the upstream revision again at review. Diff [Core](https://github.com/SDU-eScience/UCloud/blob/490faeb63faaa2da519df168fa3206895dc00d12/frontend-web/webclient/app/Core.tsx), [route builders](https://github.com/SDU-eScience/UCloud/blob/490faeb63faaa2da519df168fa3206895dc00d12/frontend-web/webclient/app/Routes.ts), nested routers, [feature definitions](https://github.com/SDU-eScience/UCloud/blob/490faeb63faaa2da519df168fa3206895dc00d12/frontend-web/webclient/app/Features/index.ts), sidebar, context menus, command palette, notification destinations and provider-supplied views. For each action below record web control, role, flag, product support, API capability, native path, fixture ID and platform result. Split a row if its actions have different results. Record a reason for every exclusion. Count each outcome once, including aliases. Exclude development demos. Check CLI downloads and external login flags separately.
- [ ] **Parity gate.** Every applicable ordinary action must be completable with equivalent inputs, outputs, permissions, errors and recovery. No unresolved Partial, Gap or Check for enabled actions. An external identity or provider consent step may return through a trusted browser. A link to the web app, a raw JSON workaround or asking a model to perform an otherwise absent action does not count. Provider-disabled features must be tested enabled and disabled using fixtures.
- [ ] **Superiority gate.** Preserve proven extras and demonstrate a measurable improvement in each of Jobs, Drives, costs, applications and AI. Compare the same synthetic personas, data and success conditions on web and native. Record steps, time, errors, lost state and forced workspace changes. Use the journeys below. Document any missed target before changing the scope or the claim.

<a id="implementation-310"></a>
### Local implementation review · 2026-12-29

The detailed checklists below compare against 3.0.0. The current review checks 56 upstream provider component names, firewall presets and attached jobs, lost-upload verification and terminal key input. It covers the upstream UCX codec in both directions, recovery of interrupted prompts, model-specific cost attribution and the scripted Assistant matrix with one and eighteen workspaces. Applicants can review removal of their own comments. The table records the 3.1.0+30 working tree and the gaps that still block sign-off. An unchecked item can contain working parts. Keep the original acceptance criteria until the whole workflow passes. See [test evidence](wiki/state.md) and the [AI comparison](AI-COMPARISON.md).

[Review ledger by action](REVIEW-3.1.md) · [AI comparison](AI-COMPARISON.md) · [Local verification](wiki/state.md)

| Plan | Working tree | Still to finish or prove |
|---|---|---|
| A01–04 | Quick find searches destinations, loaded jobs, recent folders and workspace names. Dashboard routes to invitations, grants, tasks and gifts. Account includes provider status, connection entry points and news. Agreement review with stale-version protection, provider retry and launch return, dashboard count recovery on refresh, scoped link handling and catalog and folder search. | Check browser return, signing and OS link delivery. |
| A05–06 | Browser account contact and research editors check for concurrent changes. Sessions show reported details. Revoke all asks before signing out. Account avatar changes require review. Appearance includes accent and decimal separator. Security links to the owning website. Illustrated preview and security state refresh on return. | Check identity-specific restrictions and current-session evidence. |
| A07–10 | Select several services sharing provider and permission context, date expiry and transient credential display. Recheck service options before requesting access and verify the returned permissions. Inbox read controls, device snooze, email preferences, notification targets, server job notifications and job report sampling. Grant comment links confirm the project, preserve the current page and discard stale replies. Streamed task controls recheck ownership and connection state. Completed tasks can point to their job or application. Retain limited scoped task metadata across reconnects. | Native cameras, secure storage, session changes and notification delivery. |
| D01–03 | Drive deletion checks capability and ID. Provider index search, bounded recursive fallback, favorites, cross-drive storage map, drill-down and partial results. The drive list and folder contents remember their sort field and direction separately for each workspace and account on this device. Display workspace quota separately from observed bytes. Open folders in separate in-app tabs and extend a selection with Shift. | Check inherited policies, stale results and indexing failures. |
| D04–05 | Session clipboard with source and destination revalidation for individual and batch operations, workspace-switching destination browser, per-item collision choices and receipts, separate provider folder transfers, desktop folder upload and drag/drop, streamed temporary downloads, desktop save and mobile share. File uploads have a pending list and pause after acknowledged chunks. Restart requires reselecting checksum-matching files. Reselect a folder and verify pending entries before continuing. Show advisory storage headroom in the matching wallet units and review uncertain entries before resuming. | Verify destination compares streamed content and stable metadata after a lost receipt. Exercise OS termination and native file selection. |
| D06–07 | Text editor with keyboard navigation, forward and reverse search, wrap, Markdown preview, JSON/YAML checks, save a copy, unsaved draft guard, external-change comparison. Bounded image preview. Edit launch inputs, open with compatible apps, compress and extract through job review. Show expected archive destinations and browse the parent from active and past jobs. Rebase independent changes before explicit save and preview bounded CSV and TSV. | Archive launch rechecks write access and output names before and after review. The extraction app controls names inside an archive. Atomic editor save depends on provider support. Check interrupted archive completion. |
| D08–10 | Folder invitation links, expiry, permission changes and revocation. Paste a folder or project invitation under Account. Leave an incoming share, source links, provider-specific sensitivity, Syncthing folder selection, verified server ID, live device and folder status, reviewed rescan and restart, reset with configuration version check. Selected trash items are rechecked before permanent removal. Single and bulk restores use the same collision review. | Sync conflicts after restart and missing parents. |
| J01–04 | Create, fork or derive a private version from a catalog application with eligibility, YAML and provider validation. Private authoring checks the server flag on entry and after confirmation. Registry instructions and layer details. Provider discovery filters, group and category tools, flavor/source preview and preflight checks of price and eligibility. | Verify custom app permissions and provider placement. Source edits create new versions. |
| J05–08 | Import JobParameters v1–3, map renamed settings, export restricted settings, store personal presets, pick bindings and edit a file in place. Module dependencies, workflow selection and script inputs. Interactive forms support native fields, machine and provider choices, handoff and confirmed actions. Standard submission blocks UCX-only apps. Reconnect supports reviewed recovery of compatible edits without repeating actions. Added live tables, filters, route-bound tabs, navigation, modal forms, guided steps with tutorial actions, paged list actions, sidebar and field groups, collapsible sections with validation, reviewed keyboard actions, container logs and stack permission controls. | Provider-specific widgets outside the supported set fail closed. Verify end-to-end reruns. |
| J09–11 | Separate resource receipts kept in the current draft and launch review after cancellation. Creation with unit rate, product and support recheck after confirmation, optional group permissions at creation with post-create ownership checks, binding recheck, inline TCP/UDP port and range review, SSH and web presets, attached job and address revalidation on existing IPs, subnet validation and private address reservation controls. | Variable charges, resource-specific ACLs, reservation conflicts, lifecycle and recovery. |
| J12–15 | Active job sorting and filters, multi-select with per-target reviews, rename, status history, Assistant handoff, provider shell, folder terminal and embedded VNC. Browse job outputs and inspect observed historical samples by rank. | Older telemetry depends on available samples. Check protocol and native input variants. |
| J16–17 | VM launch entry, inventory, suspension checks before restart and typed deletion review. Stack launch entry and per-machine initialization events. Stack machine details, guarded recovery and typed deletion with a separate state-drive decision. Reconnect to a verified replacement controller with scoped stack resources. Manage use by project group after refreshing permissions and group identity. | Check asynchronous VM transitions and interrupted stack recovery. |
| R01–04 | Usage v2 overview and detail, period selection, application, hardware, queue and model breakdowns, unpriced indicators, scoped CSV, prices from balances and allocation details from products. Local versus total spend and usable quotas with filtered CSV export. Funding periods, feature-aware fallback to independent legacy reports, paired legacy and V2 GPU balance checks, multiple product filters, prior-period comparisons, daily breakdowns, projected unused quota and guarded renewal from an expiring category. | Verified per-second and capacity quotes with fixtures. The [daily-rate difference](wiki/contracts.md#local-310-review) follows the upstream provider’s 86,400-second interval. Variable billing still needs independent reconciliation. |
| R05–08 | Project invitation links, new project applications, revisions, comments, withdrawal, editable structured resubmission, direct renewal comparison with funder and date selection, and Assistant handoff. Check an application against credited allocations, split renewal quantities and review project departure. Return to an accessible workspace and keep independent connections. Compare historical answers, review revision receipts and revise pending new projects from personal applications. | Overlapping active expirations and already scheduled periods now have renewal fixtures. Verify roles and changing terms during review. |
| AI01–05 | Provider model and workspace context, side-by-side benchmark and price comparison, personal Assistant entry, explicit local prompt storage, attachment reminders and reconnect without replay. Compare across providers and recover scoped conversation references after checking allowance. Switch workspace without leaving AI, retry an unavailable allocation and open provider connections from an unavailable entry. | Host, Android emulator and iOS simulator fixtures cover background return, a locked wallet and a changed account. Verify native background termination and cross-device provider behavior. |
| AI06–08 | Device, Drives and desktop drop, MIME checks, chunked uploads, scoped cleanup receipts, expiry checks, conversion with temporary source cleanup, cancellation, image and transcription commands, gallery, editing from an image, transcript and media export to device or Drives. Clipboard image preview, mobile camera and library, interrupted upload cleanup. Review transcript text, request supported timestamps and speaker labels and reuse the image shown in the gallery. | Verify native permissions, expiry and restart recovery. |
| AI09–11 | Bounded command and web traces. Thread-specific internet decisions stay separate from MCP. Handoff shows model, permissions and editable excerpt. Expired and malformed internet requests cannot be approved. | Thread-level block, cancellation, repeated requests and unsupported reply parts have fixtures. Provider enforcement after disconnect and full model runs need verification. |
| AI12–15 | Request controls with collapsed advanced settings and stale-state checks, usage display with last text cost, filtered setup examples and reviewed transfers from jobs, reports, grants, device files, Drives and provider text. Unsent handoffs stay editable without a model. Ten request settings tested through simulated reconnect, including system prompt removal. | Cache and media charge components tested at report level. Mixed-model totals are withheld without itemized evidence. Extend the model-quality matrix. LFM still guesses workspace IDs. Invalid aggregate scopes now get corrective guidance and a repeated rejection ends the turn. [Offline scenarios](wiki/assistant-scenarios.md) reveal LFM limitations with scope selection, missing GPU evidence and alerts. |


### What to build first

Start with three ordinary workflows that cannot be completed conveniently today. Each has a real counterpart in the official client and a clear test of improvement.

1. **D02, D04–06 and J08.** Edit a startup script, choose files in another project and return to the same draft. Keep the payer visible throughout.
2. **J05, J06 and J09–11.** Import parameters, resolve unavailable resources and configure a replacement in place. Require zero manual copying of IDs or JSON.
3. **AI03–06, AI09 and AI11.** Resume an existing Playground thread, attach a file and recover a disconnected response. Keep provider actions distinct from Assistant permissions.

These are priorities within the full plan. Completing them alone does not establish parity.

### Delivery sequence

| Order | Work | Exit condition |
|---|---|---|
| 1 | Identity, capability checks, routes and task tracking | Switch identity or workspace mid-task without exposing stale data or replaying writes |
| 2 | Files, editor, transfer and sharing | Select, inspect, edit, transfer and reuse a folder with recoverable failures |
| 3 | Network and license selectors, job editor, connections, VM and stack lifecycle | Launch, inspect, recover and rerun supported workloads with no manual JSON edits |
| 4 | Usage and pricing, project participation, grant revision and account workflows | Explain spend, resolve a notice and respond to a reviewer in context |
| 5 | Workspace Playground parity and deliberate Assistant handoffs | Reopen a web thread with tools and attachments, then request help without implicit data sharing |
| 6 | Cross-platform comparison and owner review | Attach evidence for every ordinary action. Keep privileged coverage in its own report |

Start the model capability and accounting contract fixtures in step 1. Run each slice on macOS first, then iOS, Android, Windows and Linux. Preserve the five workspace destinations and pinned Access and Settings. Use a subtab for mutually exclusive views, a filter for a subset of the same list, and a review page for changes. Preserve the return path, selection, query, scroll offset and draft per account and workspace.

<a id="access-310"></a>

### 1 · Find work, sign in and manage personal access

Web evidence · [Dashboard](https://github.com/SDU-eScience/UCloud/blob/490faeb63faaa2da519df168fa3206895dc00d12/frontend-web/webclient/app/Dashboard/Dashboard.tsx), [commands](https://github.com/SDU-eScience/UCloud/blob/490faeb63faaa2da519df168fa3206895dc00d12/frontend-web/webclient/app/CommandPalette/CommandPalette.tsx), [provider connection](https://github.com/SDU-eScience/UCloud/blob/490faeb63faaa2da519df168fa3206895dc00d12/frontend-web/webclient/app/Providers/Connection.tsx), [user settings](https://github.com/SDU-eScience/UCloud/blob/490faeb63faaa2da519df168fa3206895dc00d12/frontend-web/webclient/app/UserSettings/UserSettings.tsx), [tokens](https://github.com/SDU-eScience/UCloud/blob/490faeb63faaa2da519df168fa3206895dc00d12/frontend-web/webclient/app/Applications/ApiTokens/Add.tsx), [notifications](https://github.com/SDU-eScience/UCloud/blob/490faeb63faaa2da519df168fa3206895dc00d12/frontend-web/webclient/app/Notifications/index.tsx), [tasks](https://github.com/SDU-eScience/UCloud/blob/490faeb63faaa2da519df168fa3206895dc00d12/frontend-web/webclient/app/Services/BackgroundTasks/BackgroundTask.tsx). Native evidence · [navigation](lib/navigation.dart), [dashboard](lib/dashboard.dart), [access](lib/access_pages.dart), [tokens](lib/workspace_tools.dart), [settings](lib/preferences.dart), [alerts](lib/alerts.dart).

- [ ] **A01 · Partial · Sign-in.** Retain browser, Edge where supported, saved workspace tokens, manual entry and device pairing. Cover registration, verification result, service agreement and required security setup. Resume the intended page after consent. Test expired callback, cancellation and token-only users who must authenticate in a browser.
- [ ] **A02 · Gap · Provider onboarding.** List providers, capabilities, website and connection state. Complete or retry an authorized connection and refresh available products without losing the originating draft. Distinguish missing connection from inadequate allocation or permission.
- [ ] **A03 · Partial · Dashboard.** Keep cross-workspace activity, Mine, failures, deadlines, service incidents and balance warnings. Add actionable project invitations, grant updates, relevant gifts and provider prompts. Confirm workspace changes before following a notice and return to the exact original view.
- [ ] **A04 · Partial · Navigation.** Add a permission-aware command palette and mobile search for pages, jobs, files, apps and recent targets. Support copying safe links, opening known web routes, back/forward, keyboard selection and a clear fallback for expired or inaccessible targets. Never include a session URL in history.
- [ ] **A05 · Partial · Profile.** Account currently shows identity and sign-in state. Add editable permitted details, affiliation, research information, avatar, number formatting, theme customization and available personal feature preferences. Preview formatting on quota and cost examples. Keep Automatic, Light and Dark.
- [ ] **A06 · Gap · Personal security.** Provide session list, current-session distinction and confirmed revocation where allowed. Route password and two-factor setup to the owning service. Test local sign-out versus server revocation and failure returning from the identity provider.
- [ ] **A07 · Partial · API tokens.** Native issuance currently offers full workspace access with relative lifetimes. Add service and provider selection, permissions, description, exact expiry, server URL copy and one-time receipt. Preserve the 30-day default where valid. Never broaden a requested scope silently. Distinguish removal on this device from revocation.
- [ ] **A08 · Core + Extra · SSH and devices.** Verify public-key browse, registration and revocation against the web. Keep local private keys, fingerprints, encrypted SSH key pairing and workspace token transfer distinct. Test duplicate public keys, account mismatch, revoked access, interrupted scans and cancellation. Never imply that a transferred token is a browser session.
- [ ] **A09 · Partial · Notifications.** Support read state, snooze, target navigation and editable server job, project, grant, balance and verification email preferences. Add job report enablement and sampling interval. Separate server events from device permissions, local thresholds and delivery while connected. Test denied permission, duplicate events and stale rule targets.
- [ ] **A10 · Gap · Activity and information.** Add running and finished tasks, progress, speed, output, safe cancellation, news filters and detail, and permitted gift discovery or claim status. Surface download instructions only where supported. Restore in-progress task references after restart. Never resubmit the operation to reconstruct progress.

<a id="drives-310"></a>

### 2 · Drives, files and collaboration

Web evidence · [operations](https://github.com/SDU-eScience/UCloud/blob/490faeb63faaa2da519df168fa3206895dc00d12/frontend-web/webclient/app/UCloud/FilesApi.tsx), [file browser](https://github.com/SDU-eScience/UCloud/blob/490faeb63faaa2da519df168fa3206895dc00d12/frontend-web/webclient/app/Files/FileBrowse.tsx), [uploads](https://github.com/SDU-eScience/UCloud/blob/490faeb63faaa2da519df168fa3206895dc00d12/frontend-web/webclient/app/Files/Uploader.tsx), [storage map](https://github.com/SDU-eScience/UCloud/blob/490faeb63faaa2da519df168fa3206895dc00d12/frontend-web/webclient/app/Files/Visualization.tsx), [editor](https://github.com/SDU-eScience/UCloud/blob/490faeb63faaa2da519df168fa3206895dc00d12/frontend-web/webclient/app/Editor/Editor.tsx), [share links](https://github.com/SDU-eScience/UCloud/blob/490faeb63faaa2da519df168fa3206895dc00d12/frontend-web/webclient/app/Files/SharesAcceptLink.tsx), [synchronization](https://github.com/SDU-eScience/UCloud/blob/490faeb63faaa2da519df168fa3206895dc00d12/frontend-web/webclient/app/Syncthing/Overview.tsx). Native evidence · [Drives](lib/drives.dart), [sharing and sync](lib/drive_services.dart), [sizes](lib/drive_sizes.dart), [source selection](lib/storage_sources.dart).

- [ ] **D01 · Partial · Drive lifecycle.** Browse, create, rename, inspect and filter member drives already exist. Add explicit application-drive handling, creation-time access, supported permanent removal with fresh dependency and contents checks, and reasons for protected drives. Clearly separate deleting a drive from emptying its trash.
- [ ] **D02 · Partial · Discovery.** Keep path entry, recent folders, hidden files, sorting, multi-select and path copy. Add recursive provider search, result breadcrumbs, jump to parent, keyboard range selection, new-window behavior and favorite add/remove. Favorites currently read metadata. Test pagination, missing targets and stale search results.
- [ ] **D03 · Partial + Extra · Capacity.** Web already has recursive size fields and a treemap. Preserve native drive and folder size sorting, cancellable scans and member filtering. Add drill-down by share of total, accessible table equivalent, timestamps and refresh. Never mix partial scans, unknown values and zero bytes. Invalidate affected ancestors after writes.
- [ ] **D04 · Partial · File operations.** Extend create, rename, move and copy with cut/copy/paste, dual source and destination selectors across permitted workspaces, per-item conflicts, skip/rename/replace choices where supported and a review of permissions. Treat cross-provider transfer as a separate task. Keep source intact after a failed copy.
- [ ] **D05 · Partial · Upload and download.** Current uploads process selected files and downloads hand off to a browser. Add folder trees, drag/drop, native save and share, per-item progress, cancellation, pause/resume where supported, durable recovery, quota checks and checksum verification where offered. Cover empty directories, large files, changed local files and partial failures.
- [ ] **D06 · Gap · Preview and edit.** Support web preview types, text/code/Markdown editing, schema-aware YAML where available, find, unsaved edits, save as and conflict comparison. Fall back safely for binary, unsupported, oversized or read-only content. Never execute embedded active content as trusted UI.
- [ ] **D07 · Partial · Open with.** Start job from a selection exists. Add compatible app selection, editor, folder terminal, compression and extraction with destination, conflict and cost review. Track archive jobs in Activity. Preserve file paths exactly and avoid automatic launches.
- [ ] **D08 · Partial · Sharing.** Keep direct folder sharing, incoming approval/rejection and outgoing permission changes. Add invitation links, expiry and revoke, accept-link routing, leave share, linked source navigation, per-item permissions and sensitivity controls where permitted. Test revoked links and recipients without destination access.
- [ ] **D09 · Partial · Synchronization.** Device management and folder listing exist. Add provider status, server ID visibility, setup guidance, choose/stop folders, device associations and recovery. Separate stop-sync from deleting data. Only offer reset to an authorized owner after explaining affected devices, folders and possible charges.
- [ ] **D10 · Partial · Trash.** Verify move, restore and empty per drive. Add supported permanent selection deletion, choose a new destination when the parent is missing, handle name collisions and give itemized results. Never infer provider-wide scope from the current folder.

<a id="jobs-310"></a>

### 3 · Applications, resources and compute

Web evidence · [catalog](https://github.com/SDU-eScience/UCloud/blob/490faeb63faaa2da519df168fa3206895dc00d12/frontend-web/webclient/app/Applications/Landing.tsx), [creator](https://github.com/SDU-eScience/UCloud/tree/490faeb63faaa2da519df168fa3206895dc00d12/frontend-web/webclient/app/Applications/Creator), [launch widgets](https://github.com/SDU-eScience/UCloud/tree/490faeb63faaa2da519df168fa3206895dc00d12/frontend-web/webclient/app/Applications/Jobs/Widgets), [UCX launch](https://github.com/SDU-eScience/UCloud/blob/490faeb63faaa2da519df168fa3206895dc00d12/frontend-web/webclient/app/Applications/Jobs/CreateUcx.tsx), [job operations](https://github.com/SDU-eScience/UCloud/blob/490faeb63faaa2da519df168fa3206895dc00d12/frontend-web/webclient/app/UCloud/JobsApi.tsx), [job view](https://github.com/SDU-eScience/UCloud/blob/490faeb63faaa2da519df168fa3206895dc00d12/frontend-web/webclient/app/Applications/Jobs/View.tsx), [VMs](https://github.com/SDU-eScience/UCloud/blob/490faeb63faaa2da519df168fa3206895dc00d12/frontend-web/webclient/app/Applications/Jobs/VirtualMachines.tsx), [stacks](https://github.com/SDU-eScience/UCloud/blob/490faeb63faaa2da519df168fa3206895dc00d12/frontend-web/webclient/app/Stacks/StackView.tsx), [repositories](https://github.com/SDU-eScience/UCloud/blob/490faeb63faaa2da519df168fa3206895dc00d12/frontend-web/webclient/app/ContainerRepositories/Browse.tsx), [firewall](https://github.com/SDU-eScience/UCloud/blob/490faeb63faaa2da519df168fa3206895dc00d12/frontend-web/webclient/app/Applications/NetworkIP/FirewallEditor.tsx), [networks](https://github.com/SDU-eScience/UCloud/tree/490faeb63faaa2da519df168fa3206895dc00d12/frontend-web/webclient/app/Applications/PrivateNetwork). Native evidence · [catalog](lib/catalog.dart), [resources](lib/resources.dart), [configuration](lib/configuration.dart), [launch](lib/launch.dart), [Jobs](lib/jobs.dart), [Past](lib/past_jobs.dart), [details](lib/job.dart), [connections](lib/connections.dart).

- [ ] **J01 · Partial · Find an app.** Verify category, search, group and version selection, favorites and My apps. Add missing provider/discovery scope, recommendations, descriptions, documentation, variants, compatibility and price context. Keep unsupported entries discoverable with a reason and a route to access.
- [ ] **J02 · Gap · Private authoring.** Where custom applications are enabled, support create, fork, edit, validate and preview, including metadata, image or native software, invocation, parameters, defaults, storage, ports, logo, version and YAML. Preserve unknown fields across visual and text edits. Distinguish private versions from editorial publishing.
- [ ] **J03 · Partial · Container repositories.** Verify product and name, image list, tags, digest, layers and tag deletion. Add registry setup and copyable non-secret client instructions, visibility and group access at creation, owner lifecycle and dependency warnings. Never expose registry credentials in receipts.
- [ ] **J04 · Partial · Placement.** Match provider, machine, product, replicas, reservation, duration, usable balance and SSH constraints. Compare eligible machines with projected charge and earliest quota expiry. Keep unavailable choices visible with reasons. Recheck availability and prices at review.
- [ ] **J05 · Partial · Parameters.** Preserve basic text, numeric, boolean, enumeration and file widgets. Add typed editors for module dependencies, workflow scripts, peers, public links, licenses, network IPs, private networks and reserved addresses. Match mandatory/optional behavior, conditional fields, bounds, defaults and unsupported types. Protect unknown values when switching version.
- [ ] **J06 · Gap · Import and reuse.** Import JobParameters.json from device or Drives with schema validation, conflict diff, explicit mapping of obsolete fields and secret redaction. Support save as flavor, update, choose and remove personal flavors, plus workflow selection and editing. Verify export and re-import wherever exposed. Never submit while importing.
- [ ] **J07 · Check · Provider forms.** Treat UCX-backed application creation as a distinct launch flow. The native Playground protocol subset does not establish support for arbitrary provider forms. Inventory reachable form components, validation, actions, permissions and cancellation. Reject unknown required controls visibly. Test a provider form changing after review.
- [ ] **J08 · Core + Extra · Storage handoff.** Keep compute payer independent of source workspace for file and folder selection. Show owner, provider, access and mount path per item. Default new folders to read/write when allowed, preserve existing modes and warn on incompatibility. Test mixed projects, duplicate paths, restricted folders and loss of permission. Never grant access or copy data as a side effect.
- [ ] **J09 · Partial · Provision during launch.** Reuse the same pickers for existing or new IP, link, license and network resources. Quote any independent cost and confirm the correct workspace before creating. Return the new ID to the draft, preserve the draft if creation fails and list resources left behind if launch is cancelled. Never auto-release them.
- [ ] **J10 · Partial · Inventory.** Extend product-based creation, attached jobs, addresses, ACL and reviewed release with creation-time access, domain validation, license-specific fields, lifecycle, reclaim notices, compatibility and cost. Verify permissions at confirmation. Disallow removal after a new job binds the resource.
- [ ] **J11 · Gap · Connectivity options.** Add public IP firewall protocols and port ranges, SSH presets, available and unavailable network ranges, subnet validation, reservations, last use, connected jobs and permitted attach/detach operations. Show the effective before/after exposure and restart needs. Test occupied IP, invalid ranges, overlap and partial updates.
- [ ] **J12 · Core + Extra · Job discovery.** Keep All workspaces, Active/Past shared search, outcome filters, counts and workspace-scoped paging. Match owner, state, time, sort and status filters including suspended, transitional and terminal jobs. Make partial results explicit. Test repeated IDs, inaccessible projects, mixed pagination and owner changes.
- [ ] **J13 · Partial · Job lifecycle.** Keep clone, review and rerun, stop/cancel and supported duration changes. Add rename, eligible bulk actions and missing provider-specific transitions. Preserve name, hostname, SSH, folders, resources and scripts across rerun. Identify exclusive or missing bindings. Review every target, show per-job failures and reconcile uncertain responses before retry.
- [ ] **J14 · Partial · Monitor.** Keep pinned actions, Overview, Telemetry and Output, rank selection, GPU summaries, individual traces, queue context and reconnect. Match update timeline, finished-job information, output locations, reports, historical metrics and sample settings where available. Distinguish provider history from locally retained samples.
- [ ] **J15 · Partial + Extra · Connect.** Web and SSH targets exist. VNC port discovery is not a VNC viewer. Match provider shell, VNC, rank and named interface selection, including jobs without SSH. Retain native SSH, tmux control mode, session selection, last choices, keyboard modifiers, zoom and safe diagnostics. Verify expired links, wrong rank and device rotation.
- [ ] **J16 · Gap · Virtual machines.** Surface OS, kernel, machine state, folders, SSH, automatic and reserved IPs and links. Match start/resume, suspend/power off, restart and permanent deletion when provided. Explain persistence, restart and billing. Require explicit review and verify asynchronous transitions with fixtures.
- [ ] **J17 · Partial · Stacks.** Preserve list and resource inspection. Add machine drill-down, initialization progress, supported launch, per-machine actions, disaster recovery and deletion with dependency review. Test stalled initialization and partial recovery. Do not equate deleting a stack with stopping one job.

<a id="usage-310"></a>

### 4 · Spending, projects and grant applications

Web evidence · [usage router](https://github.com/SDU-eScience/UCloud/blob/490faeb63faaa2da519df168fa3206895dc00d12/frontend-web/webclient/app/Accounting/UsageRouter.tsx), [usage V2](https://github.com/SDU-eScience/UCloud/tree/490faeb63faaa2da519df168fa3206895dc00d12/frontend-web/webclient/app/Accounting/UsageV2), [allocations router](https://github.com/SDU-eScience/UCloud/blob/490faeb63faaa2da519df168fa3206895dc00d12/frontend-web/webclient/app/Accounting/AllocationsRouter.tsx), [received allocations](https://github.com/SDU-eScience/UCloud/blob/490faeb63faaa2da519df168fa3206895dc00d12/frontend-web/webclient/app/Accounting/Allocations/Received.tsx), [products](https://github.com/SDU-eScience/UCloud/tree/490faeb63faaa2da519df168fa3206895dc00d12/frontend-web/webclient/app/Products), [members](https://github.com/SDU-eScience/UCloud/blob/490faeb63faaa2da519df168fa3206895dc00d12/frontend-web/webclient/app/Project/MembersUI.tsx), [project settings](https://github.com/SDU-eScience/UCloud/blob/490faeb63faaa2da519df168fa3206895dc00d12/frontend-web/webclient/app/Project/ProjectSettings.tsx), [grant editor](https://github.com/SDU-eScience/UCloud/blob/490faeb63faaa2da519df168fa3206895dc00d12/frontend-web/webclient/app/Grants/Editor.tsx). Native evidence · [allocations](lib/allocations.dart), [usage and grant history](lib/resources.dart), [members](lib/members.dart), [project](lib/project.dart), [forms](lib/grant_application.dart), [renewals](lib/grant_renewal.dart).

- [ ] **R01 · Partial · Received resources.** Verify legacy and allocations-v2 views independently. Show grant source, allocation period, current and future quota, local versus total spend, reservations, next drop, expiring unused capacity and unit semantics. Support filters, expandable rows and permitted export. Link to the relevant grant or renewal.
- [ ] **R02 · Partial · Usage reports.** Current period presets and samples are a starting point. Match legacy and usage-v2 ranges, calendar boundaries, scope, accounting groups, portfolio trends, daily activity, rate, period peak, expiry and resource utilization. Offer accessible table and downloadable report with exact filter and unit provenance.
- [ ] **R03 · Gap · Job and inference breakdowns.** Group jobs by app, machine and authorized scope. Show requested time, failures, expiry, average/median/p90 wait and contributing jobs. Group inference by model and modality with cached and uncached input, output, images, audio, video, estimated charges and unpriced rows. Reconcile totals with provider rounding and legitimate missing values.
- [ ] **R04 · Partial · Products and pricing.** Add a searchable product and price catalog independent of launch. Include provider, category, charging frequency, free or unpriced status, specs and capabilities. Link from a balance to matching resources and from an estimate back to its assumptions. Never sum unlike units.
- [ ] **R05 · Partial · Project participation.** Keep membership, role, groups and authorized project details. Add direct and link invitation acceptance, expiry, decline, already-member handling and confirmed leave for eligible members. Explain blocked departures and return to an accessible workspace. Remove stale caches and actions on membership loss.
- [ ] **R06 · Partial · Apply.** Verify personal and authorized existing-project requests and add new-project applications. Match eligible grant givers, purpose-specific forms, distinct answers by provider, required fields, limits, dates, terms and amounts. Preserve a local draft through interruption. Show the exact submitted revision and receipt.
- [ ] **R07 · Partial · Follow up.** Extend outgoing list and current answers/comments to full history, revision diff, add comment, edit/resubmit, withdraw and status timeline where allowed. Resolve concurrent edits without overwriting a reviewer. Link notifications to the correct application and distinguish draft, submitted, decision and credited balance.
- [ ] **R08 · Extra · Renewal.** Keep direct and Assistant-assisted routes through one editor. Compare the last approved terms, actual usage and remaining balance. Highlight changed questions, stale rates and missing evidence. Ask for unknown facts. Allow draft-only work and require a distinct review for submission.

<a id="ai-310"></a>

### 5 · AI Playground versus Workspace chat versus Assistant

[Open the standalone AI comparison](AI-COMPARISON.md)

**Keep two clear entry points.** Choose **Resources → AI → Workspace chat** to continue a provider conversation, use its files and charge the selected allowance. Choose **Assistant** for help with UCloud operations or a personally configured model. Using the same model name in both places does not imply the same thread, payer, storage, tools or authorization. The personal Assistant leads in permissioned UCloud operations and model portability. The web Playground leads in provider-native media, sandbox interaction and inference diagnostics. Native Workspace chat is the natural place to close those gaps.

Evidence from upstream [model browser](https://github.com/SDU-eScience/UCloud/blob/490faeb63faaa2da519df168fa3206895dc00d12/frontend-web/webclient/app/Inference/Models.tsx), [model detail](https://github.com/SDU-eScience/UCloud/blob/490faeb63faaa2da519df168fa3206895dc00d12/frontend-web/webclient/app/Inference/ModelPage.tsx), [Playground](https://github.com/SDU-eScience/UCloud/blob/490faeb63faaa2da519df168fa3206895dc00d12/frontend-web/webclient/app/Inference/Playground.tsx), [thread store](https://github.com/SDU-eScience/UCloud/blob/490faeb63faaa2da519df168fa3206895dc00d12/frontend-web/webclient/app/Inference/ThreadStore.ts), [client setup guides](https://github.com/SDU-eScience/UCloud/blob/490faeb63faaa2da519df168fa3206895dc00d12/frontend-web/webclient/app/Inference/ConfiguringTools.tsx) and [UCX](https://github.com/SDU-eScience/UCloud/tree/490faeb63faaa2da519df168fa3206895dc00d12/frontend-web/webclient/app/UCX). Native [model and thread browser](lib/workspace_ai.dart), [Workspace chat](lib/playground.dart), [UCX subset](lib/ucx.dart), [Assistant](lib/chat.dart), [history](lib/chat_history.dart), [model settings](lib/chat_settings.dart), [results](lib/chat_results.dart), [tool contracts](lib/agent_schemas.dart) and [permissions](wiki/chat.md). A dash means no equivalent user control found in the reviewed client. Check the provider contract before enabling optional functionality.

| ID and action | Official web Playground and adjacent AI pages | Native Workspace AI 3.0.0 | Personal Assistant 3.0.0 | 3.1.0 decision |
|---|---|---|---|---|
| AI01 · Choose where inference runs | UCloud provider models | Provider chosen from AI wallets | UCloud AI, OpenAI-compatible URI including local servers, downloaded GGUF, supported Apple models | Preserve Assistant choice. Always show the actual destination |
| AI02 · Find a model | Search, capabilities, documentation, context, benchmarks and modality prices | Model list, provider, capabilities, context, input/output pricing and example | Endpoint model list or ID, presets and custom Hugging Face ID | Share model facts and show effective availability, including missing permissions |
| AI03 · Pay and store | Project AI and file storage requirements, access application | Wallet selection and storage notice, limited failure guidance | Inference allowance or supplied key, external billing or device inference. MCP workspace is independent | Show payer, storage and action scope before sending. Never infer one from another |
| AI04 · Conversations | Provider threads, open, new, rename, delete | Corresponding UCX events and thread listing | Separate local history, drafts, rename and delete | Resume the same authorized web thread from another device. No silent merging |
| AI05 · Compose and recover | Text, streaming, stop, regenerate and state rehydration | Text, live updates, stop and retry. Disconnect directs the user to reopen | Text, stop, Markdown, examples, desktop keyboard and context feedback | Share composer behavior. Reconcile partial and final responses before offering retry |
| AI06 · Add inputs | Picker, paste, drop, text, convertible documents, images, audio and video subject to capability | Composer sends an empty attachments list | Text composer without a general attachment pipeline | Close workspace gap first. Add explicit selection from Drives and device for both where supported |
| AI07 · Media tools | /image, generated and edited images, gallery and downloads | No equivalent media controls | No dedicated image workflow | Support provider generation and edit results with source and revised prompts, download and save to Drives |
| AI08 · Speech | /transcribe, optional speaker labels, timestamps, transcript and JSON download | — | — | Add audio and transcript cards, supported follow-ups and export |
| AI09 · Provider tools | Command and web-fetch traces, internet approval, output and error details | Tool name/status and current-thread Allow/Deny prompt | Different MCP tool family with expandable receipts | Render provider events separately. Never translate a provider command into a local shell action |
| AI10 · Operate UCloud | No equivalent first-party workspace MCP control surface found | No personal MCP grant | Scoped job reads and actions, reports, allocation comparisons, alerts and grant drafting | Preserve the Assistant advantage. Keep mutations in reviewed native flows |
| AI11 · Inspect results | Structured provider parts, tool progress, partial content and media | AssistantReply for model text, limited part handling | Markdown, native job and allocation cards, tool results and receipts | Reuse rendering primitives with source-specific adapters, safe links and accessible text |
| AI12 · Tune requests | System prompt, output limit, temperature, top P, penalties, streaming toggle, reasoning effort, logprobs and top logprobs where supported | First six settings via UCX, limited validation | Provider and model configuration, adjustable local context and adaptive prompt budgets | Match supported controls in Workspace AI. Keep advanced controls collapsed |
| AI13 · Explain usage | Context, session and last-query input, cached input, output and reported token counts | Context shown on model details, no equivalent usage inspector | Prompt/context indicator and reply reserve | Distinguish context occupancy, provider counts and estimated cost. Show unknown when unavailable |
| AI14 · Connect another client | Generated curl and guides for compatible clients, VS Code, OpenCode and Codex CLI | Example request and server details | Configure or test an endpoint for this app | Add a scrubbed example matching the chosen settings, provider-specific setup and explicit token management |
| AI15 · Work offline | Provider-backed session | Provider-backed session | Local inference with installed models, subject to device support. Live tools still require access | Test model-only use without network. Do not equate local inference with offline authentication or cached authority |

#### AI implementation and evidence

- [ ] **AI01–03 · Entry and entitlement.** Show two persistent labels, “Workspace chat” and “Assistant”, with concise storage and billing summaries. Link both from AI balances. Retain the current thread when switching views. Offer Switch workspace, Apply for resources or Configure provider according to the actual failure. Test personal, multiple projects, no storage, no AI credit, unavailable model and token-only access.
- [ ] **AI04–05 · Conversation reliability.** Scope by account, project, provider and thread. Build a synthetic UCX provider covering create, list, rename, delete, reconnect, out-of-order frames, app backgrounding, provider restart, partial stream, regenerate and stop. Rehydrate settings and in-flight output. Ignore late responses from another conversation. Preserve unsent drafts. Never replay a send or tool call after ambiguity.
- [ ] **AI06–08 · Attachments.** Validate capability, MIME type, size and model changes before upload. Match text truncation warnings and conversion failures. Show per-file progress, cancel, remove and cleanup, including partial uploads. Support authenticated previews, expired downloads and missing files. For Drives selections show source, destination and whether a copy is created. Never send attachments or contents to a different endpoint by default.
- [ ] **AI09–11 · Tool trust.** Separate provider sandbox, internet permission and UCloud MCP approval. Show which service requested what, pending/running/completed/failed status, safe previews and truncation. Denial, revocation, expired grants, changed targets and duplicate proposals must fail safely. A URL allowance is not a grant to an MCP tool. Treat file contents, tool output and model suggestions as untrusted data.
- [ ] **AI12–14 · Developer view.** Validate ranges and token budget against selected model metadata. Round-trip through thread reload. Match latest and session usage to fixtures including cache hits, non-text billing and missing prices. Show whether counts are measured or estimated. Redact examples, logs, copied commands and diagnostics by default. Keep provider setup guides separate from enabling tools.
- [ ] **AI15 + Extra · Handoff.** Offer “Ask Assistant about this” from a job, usage report, grant or selected message. Preview exactly what moves, to which endpoint and under which workspace permissions. Start a new draft and wait for Send. Test cancellation, changed identity, insufficient scope and a local model too small for the excerpt. Never transfer an entire thread, credential, tool grant or file by implication.
- [ ] **Assistant regression suite.** Replay running-job comparison, queue explanation, GPU summary, threshold edit, launch review, duration adjustment, clone and renewal draft with 1 and 18 synthetic workspaces. Use a deterministic tool server and model doubles on every target, then representative installed local models where available. Score correct tool and project, complete evidence, missing-data disclosure, confirmation, no duplicate execution and graceful context recovery. Test natural paraphrases without hard-coded prompt routing. Record model-specific failures separately from UI parity.

<a id="acceptance-310"></a>

### 6 · Proof before claiming superiority

#### Existing evidence and missing tests

| IDs | Reuse from 3.0.0 | New fixture needed |
|---|---|---|
| A01–A10 | [Sign-in](test/session_recovery_test.dart), [device keys](test/device_key_test.dart), [preferences](test/preferences_test.dart), [thresholds](test/thresholds_test.dart) | Consent return, server preferences, command destination, delayed notice and interrupted task across two accounts |
| D01–D10 | [Drive sizes](test/drive_sizes_test.dart), [workspace isolation](test/workspace_300_test.dart), [mount sources](test/storage_sources_test.dart) | Two providers with conflicting paths, interrupted transfers, concurrent edits, expired sharing links and changing sync state |
| J01–J17 | [Editor](test/launch_editor_test.dart), [clone](test/clone_test.dart), [job access](test/job_access_test.dart), [terminal](test/embedded_terminal_test.dart), [runtime](test/runtime_test.dart) | Provider widget matrix, VM lifecycle, VNC, stack initialization, network reservations and concurrent resource attachment |
| R01–R08 | [Balances](test/allocations_test.dart), [members](test/members_test.dart), [grant renewal](test/grant_renewal_test.dart) | Paired legacy and V2 responses, time-zone boundaries, missing rates, new project, revision conflict and applicant permissions |
| AI01–AI15 | [UCX frames and thread isolation](test/workspace_300_test.dart), [context budgets](test/context_window_test.dart), [tool results](test/chat_results_test.dart), [history](test/chat_navigation_test.dart) | Synthetic provider, media and conversion lifecycle, restored cross-device web thread, output provenance, tool denial and cost attribution |

#### Paired acceptance journeys

[Current results and outstanding comparisons](REVIEW-3.1.md#seven-acceptance-journeys) include the timed synthetic checks, cancellation outcomes, retained state and the limits of the web comparison.

| Journey with fixed fixtures | Required parity result | Native advantage to demonstrate |
|---|---|---|
| Find a failed run in 18 workspaces and rerun with a folder from another project | Preserve settings, billing scope and mount mode through review | One search and no global workspace switching. Show changes against source |
| Find the largest folder, preview a file and recover an interrupted transfer | Correct bytes, partial coverage and destination with no duplicate files | Rank folders across drives, hide member drives and resume at the failed item |
| Explain a quota drop and prepare a renewal | Reconcile source allocations, dates, usage and provider form answers | Jump from chart to prefilled draft without retyping known amounts. No submission on draft request |
| Configure an app with a new IP then cancel launch | Preserve application inputs, price and explicit resource ownership | Return to exactly the same draft and identify independently created resources |
| Connect to an existing tmux session and monitor GPUs | Correct rank, terminal input, session and individual utilization | Remember job-specific choices and switch between summary and individual traces without reconnecting |
| Continue a provider chat and ask about a job | Restore thread, attachment and cost data. Deny an internet request without losing the chat | Create a reviewed, minimal Assistant draft with no automatic transfer or mutation |
| Open a grant comment from a notification after switching account | Resolve the intended authorized recipient or block access | Restore the previous navigation state without leaking the previous account's content |

- [ ] Keep an evidence table per ID with upstream SHA and source file and UI control, role and flag state, native implementation, fixture name, expected versus actual outcome, test date, platform, remaining gaps and owner sign-off. Start from [workspace](test/workspace_300_test.dart), [history](test/past_jobs_test.dart), [sizes](test/drive_sizes_test.dart), [launch](test/launch_editor_test.dart), [allocations](test/allocations_test.dart), [renewal](test/grant_renewal_test.dart), [Assistant](test/chat_test.dart) and [results](test/chat_results_test.dart). A passing suite is not evidence for untested actions.
- [ ] For each slice run happy path, missing permission, partial response, expired credential, workspace switch in flight, cancellation, stale revision, uncertain write and restart recovery as applicable. Include small screens, large text, narrow split panes, desktop keyboard navigation, screen readers and light/dark/automatic appearance. Verify synthetic file pickers, save dialogs, notifications and secure storage on native targets. Record simulator versus hardware gaps.
- [ ] Run formatting, analysis, host suites and native fixture builds from one revision. Use only disposable accounts, local doubles and synthetic provider responses. No real workload, grant, transfer, token issuance, provider configuration or live permission changes. Present the comparison, before/after journeys, remaining exclusions and platform results to the owner before any release.

<a id="roles-310"></a>

## Separate backlog · Elevated roles

These actions do not block ordinary-member parity unless upstream also permits them to a regular owner or delegated member. Check the actual server permission on every action. Never require an administrative role just to read one's own data. Keep test personas, coverage totals, release decisions and audit evidence separate.

### Project administrators, PIs and grant givers

Sources · [members](https://github.com/SDU-eScience/UCloud/blob/490faeb63faaa2da519df168fa3206895dc00d12/frontend-web/webclient/app/Project/MembersUI.tsx), [settings](https://github.com/SDU-eScience/UCloud/blob/490faeb63faaa2da519df168fa3206895dc00d12/frontend-web/webclient/app/Project/ProjectSettings.tsx), [grants](https://github.com/SDU-eScience/UCloud/blob/490faeb63faaa2da519df168fa3206895dc00d12/frontend-web/webclient/app/Grants/Editor.tsx), [allocations](https://github.com/SDU-eScience/UCloud/tree/490faeb63faaa2da519df168fa3206895dc00d12/frontend-web/webclient/app/Accounting/Allocations). Native starting points · [members](lib/members.dart), [groups](lib/project.dart), [resource permissions](lib/resource_access.dart).

- [ ] **P01 · Partial · Membership.** Verify direct invitations, withdrawal, role changes and removal. Add invite links with expiry, default roles and group assignment, revocation, duplicate groups, membership search and PI transfer with recipient and self-lockout checks.
- [ ] **P02 · Partial · Project lifecycle.** Verify group maintenance, subproject browsing and image-cache settings. Inventory rename, hierarchy creation, archiving, project policy, inherited rights and group ACL management. Require an effective-access preview and refresh after role changes.
- [ ] **P03 · Gap · Grant administration.** Add eligibility sources, exclusions, form templates and constraints. Implement incoming requests, revision comparison, comments, changes requested, approve/reject, transfer and grant-giver-initiated offers where supported. Separate applicant and reviewer state and show the recipient and financial effect.
- [ ] **P04 · Gap · Suballocations.** Match recipient hierarchy, granted allocations, allocation periods, edits, bulk splits, drawdown, expiry, export and budget checks under both accounting versions. Test over-allocation, concurrent edits, partial bulk failure and cross-project isolation.

### Platform administrators, support and application curators

Sources · [administration](https://github.com/SDU-eScience/UCloud/tree/490faeb63faaa2da519df168fa3206895dc00d12/frontend-web/webclient/app/Admin), [support](https://github.com/SDU-eScience/UCloud/blob/490faeb63faaa2da519df168fa3206895dc00d12/frontend-web/webclient/app/Admin/SupportPage.tsx), [Studio](https://github.com/SDU-eScience/UCloud/tree/490faeb63faaa2da519df168fa3206895dc00d12/frontend-web/webclient/app/Applications/Studio), [model management](https://github.com/SDU-eScience/UCloud/blob/490faeb63faaa2da519df168fa3206895dc00d12/frontend-web/webclient/app/Inference/ModelPage.tsx).

- [ ] **S01 · Gap · Platform operations.** Inventory user creation, managed projects, feature rollout, news publishing and provider registration/editing. Keep administrative navigation out of ordinary sessions. Test role removal while a dialog is open.
- [ ] **S02 · Gap · Support.** Separate user, project, job and allocation lookups. Show acting identity and target, require authorized support context and keep sensitive content out of history and Assistant context.
- [ ] **S03 · Gap · Curation.** Track application upload, versions, groups, logos, ordering, categories, spotlights, hero content and top picks. Separate private authoring from changes visible to other users. Verify preview versus publication.

### Providers and resource operators

Sources · [provider tools](https://github.com/SDU-eScience/UCloud/blob/490faeb63faaa2da519df168fa3206895dc00d12/frontend-web/webclient/app/Accounting/Allocations/ProviderTools.tsx), [provider administration](https://github.com/SDU-eScience/UCloud/tree/490faeb63faaa2da519df168fa3206895dc00d12/frontend-web/webclient/app/Admin/Providers), [products](https://github.com/SDU-eScience/UCloud/blob/490faeb63faaa2da519df168fa3206895dc00d12/frontend-web/webclient/app/Products/CreateProduct.tsx), [model catalog](https://github.com/SDU-eScience/UCloud/blob/490faeb63faaa2da519df168fa3206895dc00d12/frontend-web/webclient/app/Inference/ModelPage.tsx).

- [ ] **V01 · Gap · Provider and product operations.** Inventory provider configuration, branding, connection onboarding, product creation, pricing, availability and maintenance where delegated. Separate public provider information and user connection from operator controls.
- [ ] **V02 · Gap · Root allocations and gifts.** Track provider-scoped funding, root allocation creation, criteria, exclusions, recurring gifts, revocation and exports. Verify period boundaries, unit conversion, idempotency and audit records with synthetic financial data.
- [ ] **V03 · Gap · Inference operations.** Track model registration and editing, visibility, eligible projects, capabilities, pricing by modality, benchmark data, reasoning defaults and tool policy. Verify tenant isolation and revisions without changing a real provider.

---

## Historical baseline 3.0.0 · Drives, Resources, AI and web feature coverage

This release followed 2.1.8 on macOS, iOS, Windows, Linux and Android. The older 2.2.0 heading below was an implementation checkpoint shipped in 2.1.0. The public version was changed from 2.2.0 to 3.0.0. The table below describes the implemented navigation. Unchecked items include partial workflows and unverified acceptance criteria. Compare the available actions and outcomes for each role, including secondary menus and detail pages. Preserve what already works.

### Implementation status · 2026-12-29

- [x] Keep all-workspace Active and Past inside Jobs. Share the search and separate status filters. Group job details under Overview, Telemetry and Output. Add subviews for Applications, Shared, Synchronization, Members, Networking, AI and Assistant settings.
- [x] Add the shared workspace layout, horizontal content tabs and pinned Access and Settings destinations above the account identity. Preserve the existing phone navigation and the standalone Jobs destination.
- [x] Keep drive paths, recently visited folders, sorting, catalog queries, activity filters and usage periods separate per workspace during a session. Ignore stale folder responses. Keep token sign-in management separate from cloud token administration.
- [x] Add native file browsing, multi-selection, reviewed file actions, existing favorite lookup, incoming and outgoing shares, Syncthing device management and folder-to-job handoff. Reuse the job picker's scoped reader and upload protocol.
- [x] Add resource inventories and creation, reviewed release with a dependency recheck, project group access, historical usage, grant history, application categories, repositories and stacks.
- [x] Add workspace model discovery, a separate UCX conversation client, model controls and an Assistant shortcut. Keep local history and MCP permissions separate from the workspace chat service.
- [x] Exercise navigation, pagination, review cancellation, late responses, usage, AI and resource release with [synthetic fixtures](test/workspace_300_test.dart). See [verification](wiki/state.md) for what was built.

### Outstanding coverage at 3.0.0

| Area | Remaining work |
|---|---|
| Drives | Destination picker across workspaces, permanent drive removal, full preview and editing, favorite changes, resumable and directory uploads, share links and sync folder configuration |
| Resources | Inline creation from a launch draft, attachments and detachments, provider-specific configuration, charge estimates, incoming grant reviews and allocation administration |
| Workspace AI | File attachments, sandbox and configured tool management, complete provider and context validation, device recovery and end-to-end testing against a synthetic provider |
| Catalog and projects | Custom app authoring, publishing, stack management, invitation links and full project settings |
| Account | Complete the route inventory for account, provider, administration and support screens. Retain the identity provider's security boundaries. |

### Navigation and continuity

Keep **Dashboard** and **Assistant** above the workspace switcher. Exactly five workspace destinations, with second-level tabs in the content area. Pin Access and Settings above the account identity. Retain Dashboard, Jobs, Assistant and More on phones.

| Destination | Content |
|---|---|
| Overview | Workspace summary |
| Jobs | Active (Running and Queued filters), Past, Applications (including container repositories), Stacks |
| Drives | Files, Favorites, Shared, Synchronization, Trash |
| Project | Members (including pending invitations), Groups, Subprojects, Settings |
| Resources | Allocations, Usage, Networking, Licenses, AI, Grant applications |
| Access | SSH keys (UCloud / device), API tokens (issued / device), Connect devices (send / receive), Agent access (Connection / Permissions / Activity) |
| Settings | Account, Appearance, Notifications (Inbox, Rules, Preferences), Assistant, About |

- [ ] Keep workspace selection large, searchable and visible. Hide project-only options in personal workspaces.
- [ ] Show the active workspace and provider in context. Keep filters, selection, scroll position and last folder or thread per account and workspace. Back returns to the originating task with its draft intact. Discard stale responses after a switch.
- [ ] Use compact grouped rows, clear action buttons, details on demand, keyboard shortcuts and touch-friendly menus. Put frequent actions first. Show why an action is unavailable and offer the relevant next step. Distinguish missing access, missing allocation, unavailable provider, empty results and connection failure.

### Drives

- [x] Sort whole drives by total size, including manual calculation for missing totals. Remember the Show member files switch per account and project.
- [x] Display recursive folder sizes and sort files and folders by byte count in either direction. Offer an explicit cancellable metadata scan when providers omit totals. Leave inaccessible or incomplete totals unknown.

- [ ] Turn the existing job folder picker into a shared file browser with browse, attach and destination modes. Show drives, personal or member files where permitted, shared items, favorites, recent paths, usage and free space. Support drive creation, renaming, permissions and removal where available.
- [ ] Provide breadcrumbs, path entry and copy, search, sort, hidden files, multi-select, metadata, previews, visualization and supported editing. Offer open with an application, download, upload files or folders, create folder, rename, copy, move, trash, restore and permanent deletion where supported.
- [ ] Show transfer progress outside the current folder. Support conflict resolution, cancel and retry, resumable transfers where supported and item-level results for partial failures. Show source and destination together before cross-workspace operations.
- [ ] Cover shared with me, shared by me, invitations, links, access changes and revocation. Include supported file synchronization, device management and container repositories. Respect feature flags and provider restrictions.
- [ ] **Acceptance** — From a job draft in A, select a permitted folder in B with read/write by default, return to A with all inputs intact and show both scopes at review. From Drives, start the same workflow with the folder preselected. Exercise denied access, interrupted upload, duplicate filenames and restore.

### Resources · Allocations and usage

- [ ] Open with a compact workspace summary of remaining balances, usage and expiry. Keep **Apply for resources** visible. Give each category a direct action, such as **Start job** for compute, **Open Drives** for storage, **Manage IPs** for networking and **Choose model** or **Resume chat** for AI. Preselect the matching workspace and provider.
- [ ] Show what is available and what is already in use together. Expand a category to inspect usage, attached resources, costs and permissions. Keep Networking and Licenses searchable without requiring an allocation category. Keep keys, tokens and other items without a quota accessible even when there are no active allocations.
- [ ] **Acceptance** — Open a storage warning, find the relevant drive and return to the same balance. From an AI allowance, resume a workspace thread without reselecting the project. Verify that exhausted balances still allow inspection and lead directly to an application for the right resource.

#### Manage resources

- [ ] List public links, IP addresses, private networks and licenses. Manage registered SSH public keys and API tokens in Access. Reuse existing key and token flows. Distinguish local credentials from server registrations.
- [ ] Show provider, state, ownership, expiry, usage or cost, permissions and attached jobs. Support creation, configuration, access management, attachment, detachment, release and revocation as applicable to each type. Copy addresses directly. Never redisplay secret values from history.
- [ ] Link both ways between job details and resources. Filter compatible resources in the launch editor and offer inline creation without losing the draft. Show affected jobs and charges before a change. Recheck dependencies before release.
- [ ] **Acceptance** — Identify an IP's job, return to the same filtered list, select an eligible resource in a draft and handle a resource becoming busy. Test insufficient quota, token expiry, revoked access, cancellation and uncertain outcomes without duplicate writes.

#### Use UCloud AI

- [ ] Open Models and Chat from the AI balance. Also offer a direct **Workspace chat** shortcut in Assistant that opens the same threads and model picker. Keep existing Assistant conversations and model choices intact. Search and compare eligible models by provider, capabilities, context, price and allowance. Open model details, copy supported API examples with placeholders and start a chat with that model. Show the billed project and storage destination before sending.
- [ ] Support the web service's workspace threads, attachments, sandbox and configured tools where available. Provide new, resume, rename, delete, streaming Markdown, stop and retry. Put model-specific controls under Settings, including output limit, sampling, system prompt and penalties.
- [ ] Reuse Assistant rendering and input components. Clearly distinguish workspace-stored AI chats from existing Assistant history, local models and custom endpoints. Never silently upload history or inherit MCP permissions into another service. Offer a deliberate model choice for Assistant.
- [ ] **Acceptance** — Resume a fixture web thread, attach a file from Drives, interrupt streaming and recover without sending twice. Distinguish missing AI allowance from missing storage and offer Switch workspace or Apply for resources. Verify thread isolation, model changes and context limits.

### Remaining web workflows

- [ ] Track each production route and action as covered, partial, missing or unavailable for the current role, provider or deployment. Record the native entry point, missing behavior and fixture evidence. Check the web source again before release. A browser shortcut alone does not count as native coverage.
- [ ] **Applications and compute** — catalog discovery, favorites, categories, versions, custom app creation, editing and forks, imports, stacks and permissions, rank selection, shell, web and VNC access. Preserve launch, clone, rerun and connection preferences.
- [ ] **Projects and accounting** — settings, invitations, membership and groups, subprojects, usage breakdowns, product and price information, allocation management, incoming and outgoing grants, revisions, comments and decisions. Connect each notice to its relevant detail or action.
- [ ] **Account and platform** — profile, avatar, appearance, number formatting, notification and job report preferences, news, activity and background tasks, provider connections, gifts, CLI downloads, registration, verification, sessions, two-factor settings and service agreements. Keep identity-provider steps in the appropriate secure system flow.
- [ ] **Privileged workflows** — separately inventory provider management, administration, support assistance and application studio publishing and curation. Expose only authorized actions with explicit target and role context. Track deployment-specific gaps individually.

### Verification

- [ ] Start with macOS fixtures and run shared workflow tests across all five platform variants. Cover browser and token access, personal and project contexts, role restrictions, pagination, stale responses, offline recovery, light/dark/automatic appearance, enlarged text, keyboard and screen readers.
- [ ] Verify native file picking, transfers, sharing and app suspension on each platform. Require a clear review for changes and cost, preserve drafts on failure and reconcile uncertain responses before retry. Use synthetic data only. Track unverified device behavior separately in [the wiki](wiki/state.md).

Historical 3.0.0 source inventory only. Use the official upstream pin above for 3.1.0. The earlier reference was the sibling UCloud checkout `74a8a8aab2`, under `frontend-web/webclient/app`. Start with `Core.tsx`, `Routes.ts`, `ui-components/Sidebar.tsx` and each feature router. This is a source comparison, not confirmation of the deployed feature flags.

## 2.0.0 usability review and follow-up

**Public release 2.1.0** combines all five checkpoints below. The numbers in the table identify implementation stages only.

Local implementation checkpoints through 2.3.0. Checked items track implementation and fixture work. The original findings and design targets are preserved below. Unchecked items include further acceptance checks. See [test evidence](wiki/state.md) for what ran on macOS and what still needs device verification. Keep the visual identity, dense job cards, clearly grouped settings and explicit reviews. Prioritize continuity, recovery and readable mobile controls. The completed work below this backlog describes the 2.0 baseline.

| Checkpoint | Priority | Outcome |
| --- | --- | --- |
| 2.1.0 | High | Protect submissions and drafts, keep conversations safe, improve touch targets and headers |
| 2.1.0 | Medium | Preserve filters and make search consistent |
| 2.1.1 | Medium | Unify navigation, job cards, connections and resource discovery |
| 2.1.1 | Polish | Consolidate shared styles and terminology |
| 2.1.2 | Medium | Extend running jobs and shorten runtime on supported backends, with reviewed MCP actions |
| 2.2.0 | Medium | Guide Assistant setup, preserve context boundaries, make results actionable |
| 2.3.0 | Polish | Add split views, richer telemetry, dark mode and broader accessibility checks |

### 2.1.0 · Protect pending work

> Local checkpoint — Added guarded submission, receipt and uncertain-outcome checks, local draft recovery, isolated Assistant context changes, mobile sizing and workspace search memory. Still verify native gestures, device storage, screen readers and suspension on devices.

- [x] **Keep submission outcomes visible.** A delayed clone fixture reproduced Back leaving the editor while a request was outstanding. The eventual failure lost its warning. Guard system Back, swipe, keyboard dismissal and the app bar during submission, as in Stop. Allow leaving an ordinary review before submission. Cover new jobs, clones, reruns and MCP requests.
  - [x] Show **Submitting** with progress, job name and destination workspace. Prevent repeat taps and duplicate requests.
  - [x] Show **Submitted** with a copyable job ID, **View job** and **Return to jobs**. Refresh the correct workspace.
  - [x] Show **Outcome unknown** with **Check jobs**, a duplicate-risk warning and enough information to identify the request. Never retry automatically. Distinguish a definitive rejection from a lost reply. Retain the separate duplicate-job confirmation.
  - [ ] Test delayed success, timeout, malformed response, access loss, app suspension, repeated submission and navigation away. Verify one synthetic request and a visible result.
- [x] **Preserve unsent work.** Match the advanced JSON editor's discard protection in the launch and grant editors. Ask only when there are unsaved changes. Offer **Keep editing**, **Save draft** and **Discard changes** where appropriate.
  - [x] Autosave long grant applications locally. Preserve new job, clone and rerun drafts including app version, machine, duration, parameters, scripts, folders, mount permissions and access settings.
  - [x] Offer **Resume draft** with workspace, title and last edit. Isolate by signed-in account and workspace. Protect sensitive parameters, exclude credentials and explain retention and deletion at sign-out. Revalidate permissions, provider templates, versions and resource availability before review. Never resume by submitting.
- [x] **Protect Assistant continuity now.** Changing the model, granting, expiring or stopping MCP access previously reset the transcript and composer. Keep prior messages visible to the same user and preserve unsent input. Mark where access or provider changed, cancel outstanding calls and start an isolated model context. Never forward prior project data or tool results automatically. Require an explicit send of any retained draft to a new destination. Test expiry mid-response, endpoint changes, sign-out and revoked scopes.

### 2.1.0 · Mobile layout and state

- [x] Replace globally compact density with platform-aware hit areas while keeping the visible controls compact. Measure the interactive bounds, including padding. Target at least 44 logical pixels on iOS and 48 on Android with no overlapping hit areas.

| Control | Observed height in iOS-targeted widget fixture |
| --- | ---: |
| Past filter | 30 |
| Job details | 34 |
| SSH | 40 |
| Clone | 40 |
| Start app | 40 |
| Addresses | 40 |

- [x] At 320 logical pixels and 160% text, headings and **Start app** were truncated. Give title and workspace priority. Wrap important labels, collapse the launch button to a plus with tooltip and accessible name, and retain the full label where space permits. Make the workspace name tappable. Check long names and distinguish projects with similar prefixes.
- [ ] Keep selected filters identifiable without color alone. Verify focus order, keyboard shortcuts, screen reader announcements, contrast and large text with the keyboard open.

```text
☰  Jobs                           ↻    ＋
   Medical imaging ▾
```

- [x] **Unify search.** The fixture found job 41 on Dashboard with 41 but missed #41. Jobs accepted #41. Use shared normalization on Dashboard, Jobs and Past. Cover pasted IDs, app name and version, owner, workspace, machine, GPU, hostname, SSH address and IP wherever those data are available.
- [x] Give each search field a clear icon, show active filters and offer **Clear all filters** for empty results. Distinguish no matches, unavailable data, partial refresh and no jobs. Clarify loaded-page search and offer optional older-history search with progress, cancellation and retry.
- [x] Preserve the current tab, search, filters, scroll position, expanded rows and loaded Past pages per account and workspace. Keep Dashboard scope independent. Reproduced Running plus a query being cleared by Jobs → Allocations → Jobs. Test returning from details, switching projects, refresh and a removed workspace. Avoid stale or unauthorized data.

### 2.1.1 · Navigation and job cards

> Local checkpoint — Added shared job cards, a phone navigation bar, workspace picker, SSH disconnect guards and zoom reset, application section links, allocation grouping and expiry, outgoing invitations and workspace-aware folder selection. Storage writes require separate confirmation. Provider-specific upload and mount behavior remain unverified. Favorites, member shortcuts and device usability checks remain open.

- [x] Make the scope of Dashboard versus Overview explicit. Retain the desktop grouping below. Use the same searchable workspace picker in the header, navigation and **Start app** destination dialog. Clearly identify the destination even when Dashboard is filtered to another project.
- [x] Remember the last visited screen and authorized workspace. Always provide a direct route back to Dashboard. Make Assistant reachable without repeatedly opening the drawer.
- [x] Prototype persistent phone navigation with **Dashboard**, **Jobs**, **Assistant** and **More**. Put workspace switching, Overview, Allocations, Members, SSH keys, device transfer and account settings within easy reach. Retain platform-specific availability. Compare against the drawer before deciding.

```text
UCloud
ACROSS WORKSPACES
  Dashboard
  Assistant
WORKSPACE
  [ Medical imaging                 ▾ ]
  Overview · Jobs · Allocations · Members
TOOLS & ACCESS
  SSH keys · Connect another device · Agent access
  Account & settings                  ›
```

- [x] Share one compact card across Dashboard, Overview and Jobs. Show workspace in cross-workspace lists. Make the header and **Details ›** open details, with a separate labelled expander for **Addresses** or **Queue info**. Dashboard's current detail chevron expands content while tapping the row opens another screen.
- [x] Keep SSH and Web separate. Open their settings using the last choices for that job. Keep **Clone** available consistently for eligible queued and running jobs, including queued job details. Show remaining time, hardware, state and ID when known. Preserve a small visible gap between cards.

```text
arbiter                                  Details ›
● Running · Ubuntu · #12524269
DFM HRM · 8 × H100 · 14h left
[ SSH ] [ Web ] [ Clone ]              Addresses ▾

Data preparation                         Details ›
● Queued · Ubuntu · #12524723
DFM HRM · 2 × A100
[ Clone ]                             Queue info ▾
```

### 2.1.1 · SSH, terminal and keys

- [x] Aim for two taps from a returning user's job to connecting. Summarize the last successful setup, allow changes and offer **Reconnect**. Preserve host verification and identity checks. Separate recent tmux sessions ranked by activity from creating a named session.

```text
SSH connection
arbiter · #12524269
gateway.example.org:22441                         ⧉
Terminal      Embedded terminal                   ▾
Session       tmux · Control mode                 ▾
              research · Last used                ▾
Identity      Research key · RSA 4096             ▾
Advanced settings                                 ▾
[ Copy command ]                        [ Connect ]
```

- [x] Distinguish disconnecting SSH, detaching tmux, killing a session and stopping a job. Guard accidental Back during plain SSH. Keep failure diagnostics and sanitized SSH logs reachable from the error state.
- [ ] Keep modifier keys usable in landscape with the keyboard visible. Show zoom and a reset action. Test pinch, horizontal and vertical scroll, configured minimum dimensions, Enter, Shift, Ctrl and Meta with plain SSH, manual tmux and control mode.
- [x] Group key management into **Saved keys** (use, register, transfer, copy public key, delete locally), **Add a key** (generate, import file, paste) and **Transfer between devices** (send saved key or file, receive). Keep pairing confirmation, encryption, progress and recovery for missing frames.

### 2.1.1 · Allocations, applications and members

- [x] Separate allocation expiry from quantity remaining. Offer optional grouping by provider and resource type. Link low-balance warnings to the affected allocation. Explain application eligibility when **Apply for resources** is unavailable, including member versus administrator access and missing role information.
- [x] Organize long applications into navigable sections. Preserve provider-specific multi-textbox forms, show progress, take the user to the first invalid answer and retain local drafts. Review project, providers, quantities, units, dates and answers together before submission.

```text
Apply for resources
1 Providers    2 Resources    3 Questions    4 Review
Project       DFM HRM
Provider      SDU
Period        1 Jan – 31 Dec
Questions                             3 of 7 complete
Research purpose                                    ✓
Scientific justification                            ✓
Technical requirements                              ✓
Expected results                                    ›
Draft saved locally                          [ Next ]
```

- [x] In Members, separate pending invitations where supported, explain roles and use consistent, specific confirmations for removal and role changes. Keep the affected person and project visible.

### 2.1.1 · Shared design system

- [x] Consolidate general panels, settings sections and launch cards. Reuse component styles and theme tokens for padding, borders, text hierarchy, actions, notices, loading, empty and retry states. Keep groups visually distinct.

| Element | Convention |
| --- | --- |
| Background and cards | Light grey page, white cards, subtle border, 12 px radius |
| Spacing | 8 px compact gaps, 12–16 px normal |
| Primary and connection actions | Filled blue primary button, consistent outlined SSH and Web controls |
| Destructive actions | Red and separated from ordinary actions |
| Success and warning | Green with icon or label, amber with explanation and recovery |
| Secondary text | Consistent muted style with adequate contrast |
| Expansion and copy | Labelled chevron, standard copy icon with immediate success or failure feedback |

- [x] Use **Start app** for the catalogue, **Start job** for submission, **Clone job** for current jobs and **Review & rerun** for past jobs. Distinguish **Disconnect** from **Stop job**, **Remove from device** from **Revoke**, and **Cancel** for unfinished operations from **Close** for information. Prefer action-specific confirmation labels.

### 2.1.2 · Job runtime changes

> Local checkpoint — Added Adjust time, signed presets and custom durations, preflight and expiry reconciliation, and independent extension and shortening permissions for automatic actions. Only the fixture explicitly advertises shortening. No production reduction support was assumed.

- [x] On macOS, iOS, Android, Windows and Linux, offer **Adjust time** beside remaining time in job details and in running job actions on Dashboard, Overview and Jobs. Use the same review flow for every entry point. Check workspace, edit access, running state, known expiry and backend capabilities. Explain unavailable actions.
- [x] Match the web shortcuts **+1 h**, **+8 h**, **+24 h** and add **Custom…** for hours and minutes. Accept signed hours such as `-2` to shorten by two hours on supported backends. Provide a visible plus/minus control on mobile keyboards. Apply one sign to the entire duration, so minus 1 h 30 min removes 90 minutes. Reject zero, malformed, conflicting or out-of-range values and enforce provider limits.
- [x] **Determine support separately for each direction.** A provider accepting extensions or using signed integers is insufficient evidence of shortening support. Enable negative hours only for a verified backend capability. For extension-only or unknown shortening support, explain the restriction and reject reductions in both UI and MCP. Never probe a live job, schedule a local stop or substitute termination.

```text
Time remaining                       2 h 37 min
Expires today at 18:42
[ +1 h ]  [ +8 h ]  [ +24 h ]  [ Custom… ]
Change by                    [ −2 ] h  [ 00 ] min
New expiry                      Today at 16:42
Remaining after change                  37 min
[ Cancel ]                   [ Review shortening ]
```

- [x] Show the job name, ID, workspace, signed change, current and proposed expiry with date and time zone, remaining time and estimated change in resource consumption across all nodes. Indicate unavailable estimates. Warn that work may be interrupted at an earlier expiry. Use **Extend job** or **Shorten job** for confirmation.
- [x] Recheck permissions, support, running state and expiry immediately before sending. If the expiry changed, refresh the preview and require fresh approval. Reject a proposed expiry at or before the current time, including when time elapsed during review.
- [x] Use UCloud's jobs extend operation for positive increments. For reductions use the verified backend's supported signed adjustment contract. Guard repeat taps and duplicate requests. Refresh the authoritative expiry after submission. On an uncertain outcome offer **Check job** and never retry automatically. Handle delayed updates, insufficient allocation, provider rejection and jobs finishing during review.
- [x] **MCP and Assistant:** expose signed runtime adjustments for authorized jobs and workspaces. Require MCP confirmation by default for both extension and shortening, including presets and custom durations. Apply the same preview and validation as for manual changes. Make waivers explicit, individually configurable and warned. An extension waiver must never authorize shortening. Never inherit waivers for starting or stopping jobs. Deduplicate by request ID and report the resulting expiry or uncertain outcome.
- [x] **Fixtures only.** Test presets, +90 minutes, −2 hours, −90 minutes, a mobile sign toggle, zero, expiry at or before now, midnight and daylight-saving transitions, multiple nodes, missing permissions, both directions supported, extension only, unsupported and unknown capabilities. Cover stale expiry, concurrent changes, cancellation, lost replies, MCP default confirmation, independent waivers and replay. Assert no request on rejected input. No live UCloud or workload changes.

### 2.2.0 · Assistant and MCP

> Local checkpoint — Added provider guidance, an explicit model check, storage information, tool progress, verified MCP links, warnings near the composer and optional account-scoped history. System availability, free-space reporting and inference still require device verification.

- [x] Guide first use with provider choices before credentials or tool permissions. Default to UCloud AI where available. Explain local versus remote processing, eligibility, availability, download size and billing before selection.

```text
Choose how to run your assistant
UCloud AI             Use a project allowance            ›
On this device        Download a local model             ›
Apple Intelligence    Use the supported system model     ›
Custom endpoint       OpenAI-compatible local or remote  ›
```

- [x] Offer **Test connection** with a non-sensitive test prompt and explicit destination. Separate inference billing from the workspaces accessible through MCP. Show model download size, progress, cancellation, available storage, retry and deletion. Keep supported system models discoverable.
- [x] After configuration collapse setup panels into an actionable status area. Provide suggested questions relevant to the enabled tools and a clear way to change the model or permissions.

```text
Assistant                                         ⚙
LFM 2.5 · On device
3 workspaces · Read only                          ▾

[ Which jobs are running?                         ]
[ How much GPU time do I have left?               ]
[ Find my last Ubuntu job                         ]
[ Summarize allocation usage                      ]

[ Ask about UCloud…                              ↑ ]
```

- [x] Link verified job and workspace references to the correct app screen. Expand tool calls to show pending, completed, failed and uncertain actions. Keep a prominent warning visible near the composer for automatic writes even after scrolling. Let the model interpret requests and MCP enforce permissions and confirmations.
- [x] Add optional conversation history with explicit privacy, retention and deletion controls. Keep transcripts separate from the active model context and respect the isolation rules in 2.1.0.

### 2.3.0 · Monitoring, desktop and accessibility

> Local checkpoint — Added synchronized chart inspection, time windows, saved metric filters, sample age, copy actions, a keyboard-dismissible split Jobs view at 1200 px and system light and dark colors. Fixtures cover 320 px at 160% text on both mobile targets, desktop selection and contrast. Real hardware and native assistive technology remain unverified.

- [x] Keep side-by-side GPU compute and memory panels where space allows, aggregate ranges, individual trajectories and per-GPU selection highlighting both charts. Show reporting counts, missing samples versus zero, connection state and sample age.
- [x] Offer 1, 5 and 15 minute windows when samples permit, touch or hover inspection and accessible numeric summaries. Remember metric filters and expanded GPU preferences. Keep connection details, job IDs and hostnames directly copyable and Stop visually separated.

```text
arbiter                                    Running
DFM HRM · #12524269                       14h left
[ SSH ] [ Web ]               Connection details ▾
Telemetry                            Live · 3s ago
[ All ] [ CPU ] [ Memory ] [ GPU ]
GPU compute 98–100%       GPU memory 467 / 640 GiB
8 GPUs reporting                      [ Per GPU ▾ ]
CPU 37%                   System memory 128 / 512 GiB
Job configuration                                 ▾
Logs                                              ▾
[ Clone job ]                            [ Stop job ]
```

- [x] Prototype an optional desktop job list and adjacent detail pane. Preserve selection and scroll on refresh. Close obsolete streams when changing jobs and keep the active action target clear. Support keyboard navigation and a single-pane fallback.
- [ ] Add a full dark theme including transitions to and from SSH, charts, dialogs, status colors and focus indicators. Check platform text scaling, keyboard-only navigation, screen readers and light/dark contrast on all five clients.

### Select folders from any accessible workspace

> Implemented with 2.1.1 and refined in 2.3.0. Storage selection stays separate from billing. The picker offers favorites, authorized member files and separately confirmed writes. Uploads require HTTPS and the CHUNKED protocol. File creation and upload still need native and provider verification. A read-only request is blocked when editable drive permissions could make the resulting mount writable.

**Match capabilities, design the interaction for the native app.** All five clients should let users select at least the same files and folders as the UCloud web job editor, including across workspaces. Use the web UI to check what is possible. Design the steps, layout and labels around the task. Avoid requiring users to understand provider hierarchies, switch the whole app to a different project or type a path.

**Target experience:** From a job in Project A, tap **Add folder**, find a recent or favorite folder or choose Project B in the picker, then tap **Use folder**. Return directly to the unchanged job draft with **Project B › Research data › Inputs** visible on the new row. Keep **Run in Project A** visible throughout. For a folder in the current workspace, skip workspace selection entirely.

Web reference inspected at UCloud `74a8a8aab2`, under `frontend-web/webclient/app/`: `Applications/Jobs/Resources/Folders.tsx`, `Applications/Jobs/Widgets/GenericFiles.tsx`, `Files/FileBrowse.tsx`, `Files/FileTree.tsx` and `Files/FileSelectorSidebar.tsx`.

- [x] Make favorites, personal storage, accessible projects, drives and authorized member files easy to find. Show provider grouping where useful and skip redundant levels when only one choice applies. Support nested browsing, keyboard navigation on desktop and a touch-friendly equivalent on phones. Reopen at the last relevant location when adding another input. Keep listings and cached results isolated by workspace.
- [x] Support **View drives**, **Use this folder**, drive roots and individual file selection for file inputs. Respect file versus directory restrictions. Where the web picker and permissions allow, offer **New folder**, **New file** and **Upload files** in the picker. Confirm writes in the displayed storage workspace separately from job submission.
- [x] Honor the application's additional-mount rules. Filter by the selected compute provider, explain incompatible choices and recheck all inputs after machine changes. Warn about duplicate folders, show the resulting location under `/work` where applicable and preserve explicit mount paths.
- [ ] Compare supported outcomes with the current web editor, including multiple projects on one provider, denied access and provider mismatch. Test that users can find a folder without instructions, identify which project pays and which owns the data, change their mind and return without losing work. Distinguish account or provider restrictions from missing client features. Use fixtures only for writes.

#### Native workflow and safeguards

- [x] **Make cross-workspace folder selection a first-class part of Add folder and Edit folder on all five platforms.** Start in the job workspace for the first new mount and at the existing source for edits. Put a searchable workspace switcher above the drive list with **My workspace**, recent selections and all other accessible workspaces. Allow browsing by name without typing paths or looking up drive IDs.
- [x] Show a breadcrumb such as **Project B › Research data › Inputs** and a clear **Use folder** action. Switching the browser workspace must leave the job destination, compute allocation, other mounts and unfinished edits unchanged. Allow folders from several workspaces in one job. Back or Cancel must preserve the previous selection.
- [x] Show the source workspace beside every selected folder in configuration and review. For unavailable workspaces, distinguish missing sign-in, insufficient permissions and incompatible storage. Offer the relevant connection or recovery action without discarding the draft.

- [x] Separate **Run and charge to** from **Browse folders in** for each mount. Keep one compute workspace. Offer authorized project and personal drives with source names, drive IDs, provider compatibility, mount path and requested access in review. Preserve read & write as the default for new mounts where permitted.
- [x] The 2.0 picker and folder browser used the launch project. An absolute path on an unlisted drive can reach manual review. A nonempty drive list triggers a warning for missing IDs. Distinguish loading, empty, unavailable and unauthorized lists. Never infer permission from a typed path. Validate using the submitting identity and provider. Never combine credentials or extend MCP scope implicitly.
- [x] Investigate effective mount access before promising read-only protection. The referenced UCloud core derives read-only from drive edit permission. Distinguish requested from guaranteed access and avoid silently granting a writable mount when read-only was requested.
- [ ] Cover new jobs, clones, reruns, file parameters, startup scripts, inaccessible or removed drives, duplicate drive names, personal storage, unsupported providers, different token scopes and MCP approvals. Keep exclusive bindings separate. Test with synthetic projects A and B, including denied reads, read-only and edit permissions. See [evidence](wiki/state.md). Live verification requires separate authorization.

### Review acceptance

- [ ] Verify native file picking and upload interruption, reconnect with saved identities, actual provider permissions and model storage on each target. Keep remote operations out of fixture runs. No backend has yet been verified to support shortening.

- [ ] Compare before and after at desktop and phone widths with synthetic fixtures. Cover 320 px at 160% text, 390 px, desktop, landscape, long names, many projects, permission changes, loading, empty, stale and error states. Validate typography and hit targets on real devices before sign-off. The review renderer substituted fonts and could not reliably display all glyphs.
- [ ] Add regression tests for the reproduced failures. Check macOS first, then iOS, Android, Windows and Linux. Record fixture versus device evidence in the wiki. Do not use real services, credentials or workloads for these checks.

## Reviewed screens

Work through each flow with before-and-after mockups at phone and desktop widths. Cover keyboard navigation, large text, loading, empty results, access restrictions and recovery from errors. Use synthetic data for previews and tests. See the [verification backlog](wiki/todo.md) for platform checks.

- [x] **Start, configure and review** — shared launch, clone and rerun editor with app and version choice, machine comparison, resource estimates, access and reviewed submission.
- [x] **Folders and advanced settings** — scoped folder browser, compact mount rows, writable default for new mounts, manual paths and validated two-section JSON editor.

## Screens 7–16

Phone and desktop fixture comparisons cover screens 7–16. Implemented in the shared Flutter client. Physical-device checks remain in the verification backlog.

- [x] **Stop and cancellation** — make the workspace, job, resource impact, confirmation and uncertain outcomes unmistakable. Include MCP-requested actions.
- [x] **SSH and Web connection dialogs** — review saved choices, embedded and external apps, tmux session selection, interface and rank, and private link handling.
- [x] **Embedded terminal** — review host trust, key selection, keyboard, scrolling, zoom, tmux controls, error recovery and log visibility.
- [x] **SSH keys and device transfer** — review import, generation, registration, pairing, scan progress, manual fallback and removal.
- [x] **Connect another device and saved tokens** — review workspace selection, expiration, partial success, QR privacy, replacement and revocation.
- [x] **Workspace navigation and account controls** — make the active project, signed-in identity, permissions and sign-out consequences clear.
- [x] **System alerts and service events** — distinguish permission status, email preferences, live delivery limitations and current or upcoming incidents.

## In-app chatbot using MCP

Implemented in the shared client. See [Assistant setup](wiki/chat.md) and [verification backlog](wiki/todo.md).

- [x] Add an optional chat screen across all five clients. Show the selected model, AI billing project and workspaces the assistant may access. Keep the billing project independent of the job destination.
- [x] Default to the **UCloud AI API**. Allow an OpenAI API-compatible endpoint URI and model selection. Validate the URI, show the destination before sending any project data and keep credentials scoped to their endpoint.
- [x] Offer **Paste token** and **Generate token** for UCloud AI. List projects with a UCloud AI allowance and show their remaining allowance when reported. Let the user choose the eligible project and confirm generation. Handle no eligible projects, expiration, revocation and insufficient permissions. Verify the supported inference and token issuance APIs before implementation.
- [x] Store credentials in platform secure storage. Keep MCP credentials, UCloud workspace tokens and model API tokens separate. Exclude secrets from prompts, history and logs.
- [x] Reuse the [MCP tools and permissions](wiki/agents.md) for project selection, jobs, allocations and machine availability. Provide plain-language answers to “What is running or queued?” and “What allocations do we have left?” Include workspace names, units, freshness and incomplete results.
- [x] Support requests such as “Start four jobs with these settings.” List planned calls and use the editable MCP review for each job’s project, machines, duration, parameters and allocation impact. MCP owns confirmation, including warned exceptions for starts, clones, stops and resource applications. Track request IDs, submitted job IDs, failures and uncertain outcomes without duplicate launches.
- [x] Test with synthetic MCP and model endpoints. Cover read-only scopes, project isolation, cancelled approvals, partial batches, timeouts, untrusted tool output and switching endpoints without forwarding secrets.
