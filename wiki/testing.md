---
type: Verification
title: Automated user journeys
description: Reproduce offline interactions and estimate Dart feature coverage across platform variants.
---
# Automated user journeys

## 3.4.0 fixture checks

Run `flutter test --no-pub test/roadmap_test.dart test/workspace_refresh_test.dart test/review340_test.dart` for focused checks. Run the entire suite for editor, grant, SSH and Assistant interactions. All test identities, jobs, applications and storage are synthetic.

The [visual review test](../test/review340_test.dart) writes 12 local Jobs and Drives captures under `build/review340/`. Inspect both themes at 375 × 800, 320 × 640 with 160% type, and 1180 × 800. Check the first visible row, search and filter controls, breadcrumbs and sort direction. The test checks touch targets on the phone layout. Fixture fonts can differ from native text. The images are review aids and do not enforce pixel equality.

On 2026-12-30 a local macOS profile harness compared eager and lazy creation using the same active Jobs cards with 1,000 synthetic jobs. After warmup, six alternating trials per strategy recorded the maximum Flutter frame build duration in each 330 ms sample. The median of those maxima fell from 29.97 ms to 9.40 ms. The initial layout created 13 cards instead of 1,000. These measurements describe this viewport and machine only.

### Native checks before publication

- Verify clean installation and upgrade on physical phones, including device unlock and retained workspace, sort order, interface detail and refresh preference.
- Check keyboard focus, tab order, Escape, Quick find and focus restoration on all three desktops. Use a fixture terminal for Enter, Shift+Enter, Ctrl and Meta.
- Inspect Jobs, Drives and Assistant with 160% type in both themes. Check screen-reader labels, active scope, sort order, action menus and retry announcements with native assistive technology.
- Check offline recovery, foreground resume and manual refresh against synthetic data. Keep uploads, real submissions and workload actions disabled.

## General fixture suite

Run from the repository root with the pinned Flutter toolchain and dependencies already installed.

```sh
flutter test --no-pub test/user_journeys_test.dart
flutter test --no-pub --coverage
python3 tool/coverage_report.py coverage/lcov.info
```

The [journeys](../test/user_journeys_test.dart) run against synthetic accounts, storage and API responses. Each runs with Flutter's macOS, iOS, Android, Linux and Windows target settings on the host. Phone and desktop layouts have different viewport sizes. Tests can seed the signed-in workspace, inject an incoming notification or mount an editor directly. They then bring controls into view, check hit testing, tap, type, navigate and inspect rendered results and recorded fixture requests. Native gestures, OS permissions, system notification dispatch, desktop windows and real provider behavior need separate verification.

## Interaction checks

- Drives and mixed folders/files across two pages. Open Sort and check row positions for both directions of name, size and modified date. The fixture deliberately mixes case, tied values, zero, unknown metadata and recursive totals different from directory entry sizes. The [drive suite](../test/drive_sizes_test.dart) also checks recursive calculation and restoring preferences by list, user and workspace.
- Jobs. Combine filters, discard changes, recover from empty results, check expiry ordering and switch between workspace and default ordering.
- Access and account. Check service permissions, date selection, changed permissions, cancellation, confirmation and automatic receipt dismissal. Use Quick find to edit contact information, correct invalid input and reject a stale review.
- Files and invitations. Add and remove favorites, review sharing permissions, handle pending or changed sensitivity, preview expired invitations, cancel project acceptance and accept a folder. A failed refresh must offer Retry without repeating acceptance.
- Launch and network. Check module dependencies, workflow changes and revalidation of a reviewed network release.
- Notifications. Resolve duplicate job references, reject the wrong workspace and return from job details. Distinguish identically named projects, validate a decimal threshold, pause, cancel changes and restore a saved rule.

## Estimation method

[The report](../tool/coverage_report.py) maps the 60 ordinary-user rows in the [feature review](../REVIEW-3.1.md) to representative Dart files. G01, G02 and G03 add onboarding, tours and guided tasks. Each area has equal weight. A row counts only if **each** mapped file reaches the indicated fraction of executable lines. Missing files score zero. File selection and thresholds are judgment calls. Shared implementations can count toward several rows. Unit tests also contribute. These numbers estimate how broadly the suite exercises implementation code. They cannot establish how many complete user workflows succeed.

Line coverage counts unique executable lines reported by Flutter under lib/. To combine shards from the same source revision, pass multiple LCOV paths. A hit in any shard counts once. Keep the mapping fixed for before/after comparisons.

## 2026-12-30 fixture results

| Measure | Before | With journeys |
|---|---:|---:|
| Unique Flutter cases including variants | 624 | 684 |
| Dart lines | 23,827 / 32,442 (73.44%) | 24,460 / 32,441 (75.40%) |
| Areas reaching 50% in every mapped file | 44 / 63 (69.8%) | 48 / 63 (76.2%) |
| Areas reaching 80% in every mapped file | 17 / 63 (27.0%) | 22 / 63 (34.9%) |
| Reported Dart files with no executed lines | 11 | 5 |

The baseline combines the initial suite with the passing key backup rerun after one timeout. Only the repeated password derivation case received a longer timeout. The updated measurement combines the 679 passing cases with five additional Quick find profile variants. The shared directory reload fix changed the executable line count. The new tests exercise previously untouched service permissions, contact details, metadata, invitation links, launch components and network options. Job selection grew from 49/117 to 116/117 lines. Sort checks exercise all six menu choices for both list types in all five layouts, giving 60 separate order checks.

Remaining zero-hit files are device_auth, ssh/native_session, remote_desktop, provider_table and stack_progress. Partial coverage is still substantial in invitation link management, drive services and network options. Check native integrations independently of widget coverage.

## 2026-12-30 expanded research and session fixtures

The next full run passed **700 tests** on the macOS host. Using the same mapping and threshold, coverage rose from **48 to 59 of 63 areas (93.7%)**. At the stricter 80% threshold the count rose from 22 to 25 (39.7%). Line coverage increased from 75.40% to 78.12% (25,346 / 32,445). The production edits changed line positions, so the final report uses the fresh full run alone.

| Previously unexecuted file | Lines hit | Fixture behavior checked |
|---|---:|---|
| device_auth | 11/21 | Local authentication success, cancellation and unavailable service |
| provider_table | 58/107 | Render, filter and show empty results |
| remote_desktop | 92/112 | Decode a frame, pointer clicks, pan lock, keyboard input and disconnect |
| ssh/native_session | 31/35 | Simulated platform-channel verification, failure, data, resize and close |
| stack_progress | 74/113 | Select machines, reject a foreign workspace and explicitly reconnect |

[Session tests](../test/session_journeys_test.dart) use in-memory streams and mock platform calls. No desktop, SSH or authentication service is contacted. The Linux polkit path and native OS enforcement still need platform checks. [Workspace tests](../test/workspace_paths_test.dart) include provider disconnection, terminal failure after billing review, synchronization, workspace token cancellation, navigation history, reservations and onboarding. The synchronization test exposed an intrinsic sizing error in the dialog. Fixed-label subtabs now avoid the conflicting layout measurement.

[ResearchFixture](../test/research_fixture.dart) adds an opt-in account for tests only. Its 17 projects plus personal workspace include PI, administrator and ordinary member roles, identical names, a subproject, an empty project, expired and unknown balances, two GPU providers, AI credits, and overlapping or missing funding dates. Six applications per populated history include approved, rejected and pending examples, revisions and comments. [Research journeys](../test/research_paths_test.dart) use the workspace picker, inspect earlier revisions, verify role-dependent renewal actions, follow linked funding periods and check invitation changes against fresh group membership. The public offline demo remains unchanged.

Four areas fell below 50%. D07 (file operations and archives) and D09 (synchronization) share drive_services at 216/455. J03 includes catalog_management at 1/115. AI15 includes embedded_chat at 81/175. The proxy also has imperfect attribution. For example, AI09 maps to provider_controls, which includes provider form controls. A gain in that file cannot establish additional AI permission coverage. Excluding that entire row from the numerator still gives 58/63 (92.1%).

## Interface modes, 2026-12-30

All 708 host cases passed with the [mode tests](../test/interface_detail_test.dart). The A05 mapping now also requires interface_detail.dart (136/143 lines). Feature coverage remained 59/63 (93.7%) at 50% and 25/63 (39.7%) at 80%. Overall Dart coverage was 25,631/32,762 lines (78.23%) with no unexecuted files. D07, D09, J03 and AI15 remain below 50%. Target platform variants exercise shared Flutter behavior on the macOS host. Only macOS was built and launched for this change.

The subsequent mode refinements passed 711 host tests. Added coverage of grouped file actions, preserved job inputs and on-device model options. Navigation tests exercised the group headings and opened Applications across all five target variants. The 375-pixel layout initially overflowed and passed after switching to compact labels. Dart coverage reached 25,712/32,841 (78.29%) with no untouched files. The mapped area counts remained 59/63 at 50% and 25/63 at 80%.
