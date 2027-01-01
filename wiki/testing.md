---
type: Verification
title: Automated user journeys
description: Reproduce offline interactions and estimate Dart feature coverage across platform variants.
---
# Automated user journeys

## 3.5.2 release checks · 2027-01-01

[Release source](https://github.com/schneiderkamplab/DFM-UCloud/commit/2d6d7e5) passed the [host and simulator checks](#352-storage-workflows), loopback MCP isolation, three engine tests and two registrant tests. [Release workflow](https://github.com/schneiderkamplab/DFM-UCloud/actions/runs/53190064948) and [desktop fixtures](https://github.com/schneiderkamplab/DFM-UCloud/actions/runs/53190097495) used synthetic inputs. No production workloads or drive changes.

The Apple downloads use the local audited engine. The extracted iOS ZIP matched its unsigned archive and all 13 Mach-O executable sections matched an ad hoc inspection copy. Both Apple ZIPs passed artwork and 3.5.2+38 checks. The signed iOS archive and exported IPA passed audit for the SDU team. [TestFlight 2701.1.4](https://appstoreconnect.apple.com/teams/69a6de74-0d84-47e3-e053-5b8c7c11a4d1/apps/6849980688/testflight/ios/ce953202-03b0-4238-b527-d8451876735d) processed. Saved compliance and tester notes. Verified Testing in both internal groups and Waiting for Review in DFM UCloud iOS Invitations and DFM UCloud Beta with automatic notification enabled. External access depends on Apple approval.

All eight release jobs and both desktop fixture jobs passed. Checked Windows and Linux version 3.5.2+38, Linux policy files and Android version 3.5.2 code 38 for ARM64, ARMv7 and x86-64. Verified all three downloaded artifact digests and the seven published packages plus SHA256SUMS. The remote v3.5.2 tag matches the tested source.

## 3.5.2 storage workflows

2027-01-01 · Formatting and analysis passed. All 946 Flutter tests passed on macOS, including 14 additional tests since the first scan-planning pass. The local 3.5.2+38 release-mode build passed strict code signature verification and the Apple engine and icon audit after renewing its ad hoc signature. Verified the installed executable and Flutter application framework against the build, then confirmed the process running from /Applications.

- `storage_workflow_test.dart` covers late and superseded lookup replies, device selection, timeout and retry, error grouping, unknown-only search and concurrent activity at 320 logical pixels with double text scale and keyboard insets. Activity controls ran with all five Flutter target variants.
- `drive_sizes_test.dart` checks the open size dialog through a simulated timeout and retry, treemap backtracking without new reads, and review and cancellation from storage metrics. `scan_estimates_test.dart` checks provider and category isolation.
- `index_cache_test.dart` covers a missing partition, restart and successful one-time completion without enabling future downloads. `scan_automation_test.dart` checks an unconfirmed cleanup receipt after restart and subsequent identity verification.

All 17 platform integration fixtures passed on a new disposable iOS simulator. These are general platform checks. Storage-specific UI coverage uses the host widget suite. Only synthetic fixtures were used. No native Windows, Linux or Android runs, physical devices, live scans or UCloud workload operations were part of this pass.

## 3.5.2 scan planning

On 2027-01-01, analysis, 932 Flutter tests on macOS and the macOS 3.5.2+38 release build and ad hoc audit passed. Confirmed all five simulated platform variants in the targeted job fallback test with a 15-minute limit. Tested the folder warning on a narrow dark screen, switching destinations, incompatible and read-only mounts, temporary job eligibility and cancellation of a batch. No native device matrix, production data or live jobs used for this pass.

## Drive size shortcut

After the upload, 927 host fixtures passed, including a wide and narrow drive-row check for a single size action and the measurement dialog. Analysis, the macOS release build and the ad hoc binary audit passed. No live scan was run.

## 3.5.1 TestFlight packaging

Apple validation rejected the standalone scanner in 2701.1.1 and rejected it again as a text asset in 2701.1.2. In 2701.1.3 (`4b988df`) the remote command is a Dart constant inside the signed executable. Its runtime value matched the original source byte for byte. It runs only in the selected remote shell. The iOS audit rejects both earlier paths.

Analysis, 926 host fixtures, 17 disposable iOS simulator checks, three audit regression tests, the macOS build and its ad hoc signature audit passed. The iOS archive and signed export passed their audits. Xcode confirmed upload and App Store Connect showed Processing. The GitHub release tag predates these packaging changes.

## 3.5.1 release checks · 2027-01-01

The first analysis run flagged three missing blocks. After enclosing the validation branches, `b97ed74` passed formatting, analysis, 926 Flutter tests on macOS, the MCP smoke test, four Apple audit and registrant tests and 17 native fixtures on a disposable iPhone 18 Pro simulator running iOS 27.0. No production workloads or drive changes were involved.

Checked the local macOS and unsigned iOS packages for version 3.5.1 build 37, packaged icons and matching scanner source. The ad hoc verification copy of the iOS app matched the unsigned executable sections across 13 Mach-O files. The TestFlight archive passed its Apple engine, signature and symbol checks. Verified both installed Mac executables against the build and launched the app from `/Applications` without a backup.

[Release verification](https://github.com/schneiderkamplab/DFM-UCloud/actions/runs/53146766354) passed analysis, tests, icons, the Android emulator and Windows, Linux and Android packaging. [Native desktop fixtures](https://github.com/schneiderkamplab/DFM-UCloud/actions/runs/53146769431) passed on Windows and Linux. Checked the three downloaded artifact digests, package versions, Linux policy files and all eight published asset digests. The separate hosted Apple previews were still pending at publication. The release uses the local Apple packages.

## Mandatory partitions · 2027-01-01

The strict-format [job fixtures](../test/job_index_test.dart) reject older summaries, missing pages and invalid versions and exercise confirmed full replacement on disk. Ten cache and job index dialogs passed across all platform variants on macOS. No real index was replaced.

## Subtree caching · 2027-01-01

On macOS, 925 Flutter fixtures passed after fixing a legacy summary-only treemap wait. [Device cache tests](../test/index_cache_test.dart) cover changed-only downloads, authenticated local storage, corruption, interruption during publication, cancellation, pause across restart, workspace separation, ordering, Unicode, 1,030 children and scanner-to-device round trips. The enhanced focused run passed all five cache tests. A separate local synthetic SQLite export packed 600,001 directories into two bounded parts. Its repetitive data is unsuitable for predicting real drive compression. [UI tests](../test/drive_sizes_test.dart) opened locally saved folder sizes at phone width across five Flutter platform variants.

Dart format, Flutter analysis, Ruff, macOS release build, Apple binary and icon audit and local signature verification passed. Installed executable, App framework and bundled Python scanner matched the build or source. Verified launch from /Applications. No provider, real drive, job or workload testing. No native build on other platforms and no release.

## Scan automation and device recovery · 2027-01-01

On macOS, 915 Flutter fixtures passed. [Automation tests](../test/scan_automation_test.dart) cover job selection, changed pricing, revoked access, completion, cancellation, failures, lost submission replies, mismatched owners, cleanup after restart and persistent schedules with skipped intervals. [Drive dialogs](../test/drive_sizes_test.dart) review and decline temporary jobs and schedules across all five Flutter target variants. [Provider failure fixtures](../test/scan_reliability_test.dart) exercise cooldown and selective retries. The accessibility and sorting checks passed after restoring a 48-point compact control.

Dart format, Flutter analysis, Ruff checks, the macOS release build, Apple binary and icon audit and strict local signature verification passed. Swift ran 15 tests with one opt-in model test skipped and no failures. The installed executable, App framework and Python scanner matched the build or source. Verified launch from /Applications. No real job submission, termination, provider access or live scan was tested. No native build on other platforms or distribution.

## Unified storage and treemap · 2027-01-01

On macOS, 891 Flutter fixtures passed in the full run. The final focused run passed 92 tests including an added cutoff boundary test. Formatting, Flutter analysis and Ruff checks passed. [Drive fixtures](../test/drive_sizes_test.dart) exercise Android, iOS, Linux, macOS and Windows Flutter variants. A 16-core writable job outranks a 2-core job. A 64-core job from another project is excluded. The picker allows a device override. A treemap opens a job-indexed child, rejects an older provider observation, then redraws with a newer observation. A separate fixture drills into an unknown folder across two listing pages, then returns from its child.

The [index test](../test/job_index_test.dart) uses a temporary synthetic drive with 2,050 child directories. It verifies recent reuse, expiry, forced rebuilding, an interrupt followed by resume in a separate Python process, expired checkpoints, discard and failed publication. Local tests cover invalidation across restart, branch reuse at the age boundary, missing and expired branches, retries and a forced pass. No provider, real job, cloud file or live network failure was exercised. The other four native targets were not built for this change.

## Nested index lookup and network reuse · 2027-01-01

890 Flutter tests passed on macOS, with clean analysis, formatting and a local release build. The drive picker ran on five simulated platform variants with no cached jobs and with a foreign workspace present. The protocol tests cover a login banner, fragmented readiness, a local Python subprocess, same-generation descendants and newer measurements. Clone fixtures verify retention of a free public IP and ingress, exclusion of a bound IP and a launch blocked by changed availability. No live submission. The installed Mac app passed strict signature, engine, binary and icon audits. No other native builds.

Separate authorized live macOS checks used a running job’s provider terminal to read two existing indexed subtrees. In both cases the displayed totals changed from older provider values to the indexed values. The recursive counts, timestamp and sampled child totals matched independent immutable SQLite reads. No index rebuild, job lifecycle operation or cloud file edit. No release.

## Job-side drive index · 2027-01-01

All 885 Flutter fixtures passed on macOS. Five simulated platform variants verified automatic summary import, explicit load and cancellation of a proposed job-side operation before execution. [Job index fixtures](../test/job_index_test.dart) exercised separate thread preferences, mount selection, response fragmentation and invalid data. The local Python round trip enumerated 2,050 child directories, re-indexed an unchanged tree, added a file, tested an in-place change with full rebuild, counted both index files and injected a failure before publication. Dart formatting, analysis, the macOS build, strict signature checks after ad hoc refresh, icon and binary audits and installed scanner comparison passed. No native run on the other four platforms. Provider terminal frames used fixtures. During a separate authorized SSH run the scanner published a complete on-drive generation. A fresh read-only process used the packaged query protocol, checked all top-level totals and a nested sample against SQLite and compared index accounting to the sizes on disk. Live app-to-provider shell launch and signed-in UI consumption were not exercised.

## 3.5.1 pause and cancellation · 2027-01-01

875 Flutter fixtures passed on macOS. Five simulated platforms tapped pause, resume, discard, decline and confirm. [Scan fixtures](../test/scan_modes_test.dart) reopen completed direct listings after cancellation of both full and incremental passes, read an interrupted folder again from page one and prove a new full pass ignores cached measurements. [Queue fixtures](../test/scan_journal_test.dart) exercise cancel after relaunch without automatic reads. Formatting, analysis, local macOS build, ad hoc signature refresh, strict verification, binary and icon audits and installed executable comparisons passed. No other native platform run. An independent authorized SSH metadata benchmark did not exercise the app or populate its cache.

## 3.5.1 recursive incremental scans · 2027-01-01

All 867 Flutter fixtures passed on macOS. [Tree fixture](../test/scan_modes_test.dart) measures a leaf first, restores the cache, joins missing branches, checks all four folder timestamps without listing unchanged files, then changes a nested timestamp alone and verifies just one listing. A separate leaf scan propagates new totals through two ancestors across restart. The five simulated platform variants cover the scan selector. Formatting, analysis, macOS build and strict verification after refreshing the ad hoc signature and the packaged binary and icon audits passed. No live scan or native execution on the other platforms.

## 3.5.1 scan modes · 2027-01-01

All 866 Flutter fixtures passed on macOS, with 28,603/35,653 Dart lines executed (80.23%). [Drive interactions](../test/drive_sizes_test.dart) select all three modes on five simulated platform variants. [Disk fixtures](../test/scan_modes_test.dart) repeatedly reopen saved measurements, verify reuse and last verification, invalidate changed paths, check unavailable metadata and recover a failed branch alongside reused totals. Formatting and analysis passed. The local macOS release build required refreshing its ad hoc signature and passed strict verification and binary and icon audits. Both installed executables matched the build. Confirmed relaunch. No live scan, other native platform run or publication.

## 3.5.1 restart recovery · 2026-12-31

All 859 macOS Flutter fixture tests passed. Dart lines executed 28418/35444 (80.18%). [Recovery journeys](../test/scan_journal_test.dart) reopen Home with a saved queue, tap Resume and retry failed folders on five simulated platform variants. Separate temporary-directory tests recreate the controller with a mock secure store and real encrypted files. They cover completed drives, interrupted listings, account separation, cancellation, corrupt data and cleanup. Six native Swift TransportTests passed, including a CryptoKit checkpoint round trip. Formatting, analysis, local macOS release build, signature verification, binary and packaged icon checks passed. No live scan was started. Verified both installed executables against the recovery build, checked the signature and icon, and confirmed relaunch from /Applications. No native run on the other four platforms or publication.

## 3.5.1 selective retries · 2026-12-31

851 Flutter host fixture tests passed (28,171 of 35,179 Dart lines, 80.08%) plus five native Swift TransportTests. [Recovery tests](../test/scan_recovery_test.dart) cover safe diagnostics, backoff at 1, 2 and 4 seconds, shrinking the worker limit, cancellation, repeated failure, child reuse, partial page replacement and Trash. [Drive tests](../test/drive_sizes_test.dart) exercise the Issues button on five simulated platform variants, verify only failed folders are requested and show HTTP 429 on a 360-point layout. Formatting, analysis, macOS build, packaged icon and binary audits and strict signature checks passed. Verified both installed executables and relaunch from /Applications. No live scans, workload operations or native runs on other platforms.

## 3.5.1 scan preferences · 2026-12-31

All 841 macOS host fixture tests passed (28,051 of 35,050 Dart lines, 80.03%). [Settings tests](../test/preferences_test.dart) change both values and return to Appearance on all five simulated platform variants. [Queue tests](../test/drive_sizes_test.dart) check restored values, invalid settings, preview isolation and queued page size changes. [Concurrency tests](../test/scan_estimates_test.dart) check peak reads at 1, 4, 8 and 16 with ordered pages. Formatting, analysis, macOS release build, binary and icon audits and strict signature verification after renewing the ad hoc signature passed. Compared both installed executables with the build and verified relaunch from /Applications. No live scan benchmarks or native tests on other platforms.

## 3.5.1 queued scans · 2026-12-31

All 837 macOS host fixture tests passed (27,990 of 34,986 Dart lines, 80.00%). The 51 [drive tests](../test/drive_sizes_test.dart) include five simulated platform variants for queue order, project isolation and continuation after errors. They also cover duplicate requests, removal, cancellation, late reads and session disposal. A 1,000-file folder took one listing request with the requested limit and four with a 250-entry cap. These counts do not measure live elapsed time. Formatting, analysis, macOS release build, binary and icon audits and strict signature verification after local ad hoc re-signing passed. No live service tests, additional native targets, installation or publication for this rebuild.

## 3.5.1 local storage checks · 2026-12-31

All 828 synthetic host tests passed on macOS, with 27,901 of 34,898 Dart lines executed (79.95%). The [shared widget journeys](../test/drive_sizes_test.dart) simulate 51,000 GB reported against a 50,000 GB quota on five Flutter target variants. They check Overview, Allocations and the drive comparison, including separate complete and partial totals. [Scan fixtures](../test/scan_estimates_test.dart) cover an interrupted page, denied subtree, missing size, looping cursor, isolation by category and owner, disk reopen and replacement by a newer complete observation. Formatting and analysis passed. The local macOS build passed the binary and icon audits and strict signature verification after renewing its local ad hoc signature. Verified both installed executables and relaunched build 37. No live storage reads for testing and no native tests on the other four platforms.

## 3.5.0 scan fixtures · 2026-12-31

All 820 host tests passed on macOS, with 27,717 of 34,710 Dart lines executed (79.85%). [Drive tests](../test/drive_sizes_test.dart) cover navigation during a blocked scan on five target variants, cancellation, workspace switches, session disposal, partial batches, member filtering and identical paths in personal and project storage. [Tree tests](../test/scan_estimates_test.dart) verify four simultaneous reads, page order, continued progress behind a blocked sibling and cancellation. A local 80-folder timing fixture with 25 ms per response took 2.229 and 2.225 seconds sequentially and 0.574 seconds twice with parallel reads. Both modes read 81 pages and counted 40,960 bytes. This measures synthetic latency only. A clean checkout of release commit `4ec2c4d` repeated all 820 tests and the same line coverage. Formatting, analysis, MCP project loopback and Apple registrant and audit unit tests passed on the release tree.

[Desktop fixtures](https://github.com/schneiderkamplab/DFM-UCloud/actions/runs/52941077084) passed 17 platform journeys and 24 further synthetic checks each on Windows and Linux. The [Android emulator](https://github.com/schneiderkamplab/DFM-UCloud/actions/runs/52941072714) and a disposable local iPhone simulator each passed 17. The installed Mac passed strict signature and binary checks. The archived and exported TestFlight build passed Apple engine, framework and icon audits. The unsigned iOS ZIP matched the unsigned archive. Its ad hoc inspection copy passed signature and binary checks with the same text sections in all 13 Mach-O files. No live storage scans or physical device upgrades were tested.

## 3.4.1 drive rescans · 2026-12-31

All 808 host fixtures passed on macOS with 27,535/34,519 Dart lines covered (79.77%). [Persistence tests](../test/scan_estimates_test.dart) reopened all 12,001 totals from a temporary directory, checked server, workspace and account boundaries and rejected stale or mismatched timestamps. A widget refresh kept a manual 3 KiB result, accepted a newer official 5 KiB total and rejected a later stale reply. [Drive checks](../test/drive_sizes_test.dart) simulate a 4 KiB root, stale child sizes, hidden and paginated contents, 1 KiB in Trash and an actual 3 KiB listed total. Verified refresh, navigation, a denied subtree, restoring provider data, repeated wallet reads and size ordering on five Flutter platform variants. No Mimir data, real quota changes or native tests on other platforms. Analysis and formatting were clean. Built the local macOS release configuration, refreshed the ad hoc signature and verified signature, icon and binary audit. No installation or release.

## 3.4.1 controller extraction · 2026-12-31

On macOS, `dart format lib test` was clean on 322 files and `flutter analyze --no-pub` found no issues. The full fixture run passed 798 tests. A focused run passed 13 controller tests, including disconnect before a pending timer fires. These runs overlap. The full suite includes widget variants for each of the five targets. Project departure also passed a focused run on each variant with empty navigation history asserted.

Combined LCOV from the full and focused runs recorded 27300/34270 (79.66%) across lib. All 261 reported lines in the four controllers and all 26 lines in the common job search library ran. This measures line execution only. The Flutter sharing adapter remains lightly exercised at 15/44. The [sharing fixtures](../test/sharing_controller_test.dart) use a fake server and in-memory storage, with no socket, real sharing or keychain. [Workspace tests](../test/workspace_controllers_test.dart) use a simulated clock and synthetic directories. [Job list tests](../test/active_jobs_controller_test.dart) cover duplicate IDs across scopes, cache reuse, revocation, time filters and missing expiry.

Built the macOS release configuration locally and verified the ad hoc signature, packaged icon and 17 binaries. No installation, native builds for the other four targets, live UCloud calls, or publication in this pass.

## 3.4.1+36 local review · 2026-12-31

On macOS, `dart format lib test` left 314 files unchanged and `flutter analyze --no-pub` reported no issues. The full Flutter suite used synthetic inputs and included macOS, iOS, Android, Linux and Windows widget variants. No production service was used for testing.

All **785 Flutter tests passed**. LCOV recorded 27,157 of 34,178 lines (79.46%). All 63 mapped areas met the 50% minimum and 24 met 80% in every representative file. This measure omits some branches. The report now prints the extracted files separately, including home_sharing.dart at 13/82 lines (15.9%). No sharing was enabled for this check.

- [Workspace journeys](../test/workspace_refresh_test.dart) distinguish a missing project from a transient failure. [Delivery checks](../test/delivery_journal_test.dart) cover duplicate prevention and storage failure. [Alert fixtures](../test/events_test.dart) keep refresh working through preference and presentation failures.
- [Scale checks](../test/scale_341_test.dart) exercise 1, 18 and 100 workspaces with one changed running set. Discovery used 3, 37 and 201 reads respectively with at most six simultaneous calls. A burst deferred the next discovery. An unchanged known job needed two reads. The storage test reopens 100 threads of 100 messages and checks replacement and deletion with mocked storage.
- [Drives](../test/drive_sizes_test.dart) shows 50 preview entries before a delayed fetch completes, then orders 10,000 files. [Visual checks](../test/review340_test.dart) produce 36 local captures across six screens, light and dark themes and three widths with bundled test fonts. Narrow screens enforce Android tap targets. Manually inspected the narrow Jobs and enlarged Resources renders. These are geometry checks and sample inspections, not pixel comparisons against golden images.
- [Eight-GPU telemetry](../test/performance_341_test.dart) replayed 6,000 batches including log output. An isolated run took 475 ms before and 57 ms after the changes. The final concurrent suite recorded 94 ms. Wall-clock values are illustrative. Assertions cover ordering, buffers, reset and peak retention. Rendering times on physical devices remain unmeasured.
- Two Apple binary-audit and two iOS registrant Python fixtures passed. Built macOS locally with `flutter build macos --release --no-pub`. Refreshed the ad hoc envelope after nested-code verification failed. Verified the resulting signature, packaged icon and 17 binaries. No native iOS, Android, Linux or Windows build or hardware validation in this pass. No real job submission, identity, terminal, OS notification or keychain test.

## 3.4.0 post-release review · 2026-12-31

[Review and reproductions](review-340.md). Same production revision and macOS host before and after the additions. Run `flutter test --no-pub --coverage` and `python3 tool/coverage_report.py coverage/lcov.info`. Both runs used synthetic data. No running service, model download, production credentials or real workspace was needed.

| Measure | Before | After |
|---|---:|---:|
| Passing host tests | 756 | 772 |
| Areas at ≥50% in every representative file | 59/63 (93.7%) | 63/63 (100%) |
| Areas at ≥80% in every representative file | 24/63 (38.1%) | 24/63 (38.1%) |
| Dart lines | 26516/33669 (78.75%) | 26769/33669 (79.51%) |
| Files at ≥50% of reported lines | 199/208 | 203/208 |

Both columns use the corrected ownership mapping. J02 includes private_apps and catalog_management for authoring. J03 uses catalog for the registry and image controls. The original mapping assigned catalog_management to J03. With that original mapping the 50% figures are identical and the 80% count is 25/63 in both runs. No threshold was lowered. The map uses 100 distinct representative files. Flutter reported executable lines in 208 files, all with hits. The constants-only profile_choices file had no LCOV record.

The 16 added cases cover [catalog creation, preview and guarded changes](../test/workspace_300_test.dart), [archive options and a dropped folder with hidden and nested data](../test/drive_sizes_test.dart), [sync device changes](../test/workspace_paths_test.dart), [missing or closed local models](../test/model_files_test.dart), [group actions and a changed role](../test/research_paths_test.dart), and [four live update cases](../test/workspace_refresh_test.dart). An existing registry check now verifies the exact pull reference for a selected tag, alongside the read-only permission check.

The four previously weak areas are archive operations and sync (shared drive_services 250/456), authoring (catalog_management 75/115) and embedded inference (embedded_chat 100/175). The new local model cases exercise cancellation and missing files. They do not measure model quality. Beyond the original matrix, refresh_policy reached 28/28, live_changes 18/18, workspace_refresh 89/99, workspace_snapshot 119/120 and submission_receipt 43/45.

Five reported files remain below half their lines. These are ssh/connection (22/153), ssh/key_import (43/137), local_files (33/123), apple_transport (66/155) and system_chat (5/38). Prioritize isolated native fixtures and file picker tests here. Physical-device checks remain separate. The 63-area result cannot establish complete end-to-end coverage or production reliability.

## 3.4.0 fixture checks

Run `flutter test --no-pub test/roadmap_test.dart test/workspace_refresh_test.dart test/review340_test.dart` for focused checks. Run the entire suite for editor, grant, SSH and Assistant interactions. All test identities, jobs, applications and storage are synthetic.

The [visual review test](../test/review340_test.dart) writes 36 local captures covering Dashboard, Overview, Jobs, Drives, Project and Resources under `build/review340/`. Inspect both themes at 375 × 800, 320 × 640 with 160% type, and 1180 × 800. Check the first visible row, search and filter controls, breadcrumbs and sort direction. The test checks Android touch targets on phone layouts. The known All providers control in Resources has a temporary 44-pixel height floor. Remove the exception after correcting the [measured shortfall](review-340.md). Fixture fonts can differ from native text. The images are review aids and do not enforce pixel equality.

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
