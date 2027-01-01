# Directory Update Log

## 2027-01-01

Published [3.5.2](state.md) on GitHub for all five platforms and [verified the release](testing.md#352-release-checks--2027-01-01). Enabled both internal TestFlight groups and submitted both external groups for review with automatic notification.

Completed the remaining eight [3.5.2 storage improvements](todo.md#352-storage-review--2027-01-01). Split discovery, diagnostics, queue, activity and treemap list responsibilities into separate libraries. [Verified the shared workflows](testing.md#352-storage-workflows) and replaced and relaunched the local macOS app without a backup. No release.

Started the [3.5.2 review](todo.md#352-storage-review--2027-01-01). Extracted scan destination decisions and shared presentation. Clarified job scope and corrected the maximum index age used for job fallback. Verified [fixtures](testing.md#352-scan-planning) and a local macOS build.

Completed [3.5.1 TestFlight](state.md) compliance and tester notes. Verified two internal groups testing, both external groups awaiting review, automatic notification enabled and the public invitation page available.

Consolidated the [Drive size shortcut](dashboard.md#folder-sizes) after the TestFlight upload. Verified both row widths and the dialog.

Uploaded [3.5.1 build 2701.1.3](testing.md#351-testflight-packaging) after Apple rejected two standalone scanner assets. The remote command now ships in the signed executable.

Published [3.5.1](state.md) on GitHub for all five targets, verified [packages and fixture results](testing.md#351-release-checks--2027-01-01) and launched the installed Mac build. The audited TestFlight archive awaits Xcode distribution authentication.

Removed support for reading obsolete indexes. Require a validated partitioned manifest in the scanner, Files, terminal and device cache. Preparing 3.5.1 for distribution.

Implemented [partition support in the local scanner](contracts.md#subtree-partitions-and-device-cache) and added [encrypted device caching](dashboard.md#downloaded-indexes). The audited 3.5.1+37 macOS build was installed and restarted after [fixture checks](testing.md#subtree-caching--2027-01-01). No distribution or live workload tests.

Added [confirmed one-shot scan jobs and recurring refresh](contracts.md#scan-automation), adaptive listing retries, mounted fallback checks and the compact Scan shortcut. [Fixture and build evidence](testing.md#scan-automation-and-device-recovery--2027-01-01) covers the local 3.5.1+37 replacement and launch. No publication.

Unified [storage refresh and job recovery](dashboard.md#drive-index-in-a-running-job) with a 60-minute default age and CPU-ranked job selection. Connected the [treemap](dashboard.md#storage-treemap) to workspace measurements and verified newer readings in [offline fixtures](testing.md#unified-storage-and-treemap--2027-01-01).

Fixed [provider shell and mount discovery](contracts.md#drive-index-protocol) and retained available public network bindings in clones. [890 fixtures passed](testing.md). Installed and relaunched the audited Mac build. Verified two nested index reads in the live UI. No publication.

Added [job-side drive indexing](dashboard.md#drive-index-in-a-running-job) with SQLite, verified generation switching, summary import, explicit nested queries and configurable job threads. [885 fixtures passed](testing.md). Replaced and relaunched the local Mac app. No publication.

Added queue pause and resume, retained completed directory listings on cancellation and added confirmed workspace discard. [875 fixtures passed](testing.md). Replaced and relaunched the audited Mac app without backup. No release.

Combined subfolder scans into one persistent hierarchy, checked descendants recursively and updated measured parents. [867 fixtures passed](testing.md). Audited the local Mac build, then installed and relaunched it without backup. Verified both executables, signature and icon. No release.

Added [three scan modes](dashboard.md#folder-sizes) and saved reusable branch metadata and verification times across restarts. [866 fixtures passed](testing.md). Installed and relaunched the audited 3.5.1+37 Mac build without backup. No live scan or release.

## 2026-12-31

* Replaced and restarted the installed macOS [recovery build](state.md) without a backup. Verified the installed binaries and launch path.

* Added restart recovery for [manual scans](dashboard.md#folder-sizes), queued work and folder retries. Verified the saved state using synthetic folders and a native Apple encryption round trip.

* Added safe status messages, shared backoff and [selective folder retries](dashboard.md#folder-sizes). Verified recovery of interrupted pages and simulated HTTP 429 responses using [fixtures](testing.md).

* Added [storage scan preferences](dashboard.md#folder-sizes) for parallel reads and page size. Tested queue behavior and [settings](testing.md) across Flutter platform variants.

* Added a [scan queue](dashboard.md#folder-sizes) and requested up to 1,000 entries per nonblocking page. [Fixtures](testing.md) cover smaller provider limits, cancellation, duplicate requests, sign-out and workspace changes. Local build only.

* Added [3.5.1 storage reporting](dashboard.md#folder-sizes), isolated partial measurements and checked folder-level errors with [synthetic fixtures](testing.md). Installed and restarted local macOS build 37 without a backup. No release.

* Published [3.5.0](state.md) for all five platforms after [fixture and binary checks](testing.md). Verified macOS installation and all four TestFlight groups. Documented how [storage accounting](dashboard.md#folder-sizes) differs from measured folder totals.

* Prepared 3.5.0 with [session-owned rescans](dashboard.md#folder-sizes), project and account batches, progress, failure details and bounded concurrency. Verified [820 host tests](testing.md) with synthetic data.

* Removed the folder count limit. Saved [measurements](dashboard.md#folder-sizes) across restarts and checked [provider timestamps](contracts.md#storage-measurement-times) per folder. All [808 fixture tests](testing.md) passed, including reopening 12,001 totals. Verified the local Mac build and audit. No installation or release.

* Added a [read-only storage rescan](dashboard.md#folder-sizes) for stale provider totals. Tested account-scoped estimates, sorting and refresh with synthetic data. Left the installed app untouched.

* Replaced and relaunched the [refactored 3.4.1+36](state.md) locally with no backup. Verified the installed signature and byte equality of the launcher and compiled Dart framework. No release.

* Extracted [four feature controllers](architecture.md), kept device and presentation adapters in Home and added [widget-free fixture checks](testing.md). Verified the local Mac build without replacing the installed app.

* Implemented the [3.4.1 review changes](../TODO.md), mapped the [Dart library boundaries](architecture.md) and recorded [scale, visual, recovery and build evidence](testing.md). Installed and launched build 36 locally for review. No release.

* Recorded [16 prioritized findings](review-340.md), corrected the authoring and registry coverage map and expanded [automated journeys](testing.md). Verified 772 passing macOS host fixtures, clean analysis and the qualified local macOS package. No deployment.

* Rechecked the signed IPA and uploaded [3.4.0 (2612.30.4)](state.md) through Xcode. Completed export compliance and verified both internal groups are testing. Submitted both external groups including the public link with automatic notifications. Apple review pending.

* Published [3.4.0](state.md) for all five platforms on GitHub. Verified the public tag, eight digests and the installed Mac app. Recorded fixture results and the TestFlight account blocker.

## 2026-12-30

* Added [hybrid updates](dashboard.md#what-updates-live) to 3.4.0 on the shared client. Added fixtures for duplicate events, permission-independent delivery, deferred updates, selective reads and manual mode.

* Completed the [3.4.0+35 local review build](state.md) for all [15 review items](../TODO.md). Passed 750 [fixture tests](testing.md#340-fixture-checks), built local mobile previews, audited and replaced the Mac app without backup and verified relaunch. Documented [live streams and refresh](dashboard.md#what-updates-live). No release.

* Installed and restarted local [3.3.1+34](state.md) without backup after 727 fixture tests, clean analysis and macOS package audit. Recorded the [prioritized review](../TODO.md). Added [refresh settings](dashboard.md#automatic-refresh-and-recovery), directory recovery, clearer project selection and retryable draft saves. No release.

* Published [3.3.0](state.md) with [interface modes and compact job cards](interface-modes.md) for all five platforms. Verified all downloads and launched the installed Mac app. Uploaded iOS build 2612.30.3 to TestFlight.

* Installed and restarted the [compact job cards](interface-modes.md#job-cards) build locally without backup. Verified the installed app and process. No publication.

* Simplified [job cards](interface-modes.md#job-cards) in Beginner and Advanced. Added five fixture variants and verified the local build.

* Rebalanced [interface modes](interface-modes.md) and separated More tools and Expert tools in a single expansion. Fixed an overflow caught at 375 logical pixels. Passed 711 [fixture tests](testing.md) and verified the restarted local macOS build.

* Implemented [interface modes](interface-modes.md), guided defaults and temporary expansion. Passed 708 [fixture tests](testing.md), analysis and local macOS checks. Replaced and launched the local build without backup. No release.

* Reached 59/63 [feature areas](testing.md) with 700 passing host tests, added a shared research fixture and covered all five untouched files. Fixed synchronization dialog sizing. Recorded [interface modes](interface-modes.md) as a proposal.

* Expanded [offline UI testing](testing.md) with 12 journeys across five platform variants and a repeatable coverage report. Fixed immediate directory refresh failures so Retry reloads the list without repeating a confirmed action.

* Completed [3.2.0 TestFlight](state.md) compliance and verified Testing in both internal groups and Waiting for Review in both external groups.

* Published [3.2.0](state.md), synchronized grant inputs in native fixtures, verified the five platform packages, installed and launched macOS and uploaded iOS build 2612.30.2.

* Added optional [guided tasks](guides.md#guided-tasks) for new grants, first job launches and cross-workspace file transfers. Reused the existing forms, permission checks and confirmation screens. Added shared fixtures for all three paths. See [verification](state.md).

* Added the [interactive renewal wizard](guides.md#prepare-a-renewal), linked funding periods to originating applications and added editable start dates. Kept invalid file, project and AI settings inputs open for correction. See [verification](state.md).

* Added [3.2.0 setup, contextual wizards and spotlight tours](guides.md), per-account progress, a terminal practice view and [fixture coverage](state.md). Local review only.

* Published [3.1.1](state.md) with audited local Apple packages and verified Windows, Linux and Android artifacts. Fixed Windows DPAPI response handling before publication. Installed and launched the Mac release. Verified TestFlight 2612.30.1 in both internal groups and submitted it for review in both external groups.

* Prepared 3.1.1+31. Included the startup and key export polkit policy in the Linux tarball as well as the Debian package.

* Removed bundled OpenBSD bcrypt and Blowfish from Apple builds. Added [Mac system OpenSSH import and iOS transfer guidance](dashboard.md#ssh-keys-on-all-devices) and [stripped binary checks](release.md). The new checks rejected the previous local Mac executable and iOS archive.

* Added [protected SSH import](dashboard.md#ssh-keys-on-all-devices) and a default-on [startup lock](sign-in.md#startup-lock). Verified 14 independent synthetic key cases and simulated authentication. Recorded [Apple packaging review](release.md) for bundled OpenBSD bcrypt.

* Separated public registration, device key pairs and private-key actions under [SSH keys](dashboard.md#ssh-keys-on-all-devices). Added verified migration, per-key storage, device verification for sending and exporting, encrypted backups and offline conversion to encrypted OpenSSH. Ordinary connections still use the chosen key without a verification prompt. See [fixture evidence](state.md) and [remaining native checks](todo.md).

## 2026-12-29

* Published [3.1.0](state.md) for all five platforms after owner approval. Verified the tag and all eight digests. Replaced and restarted the Mac app. Confirmed both internal groups are testing and both external groups are waiting for Apple review.

* Updated embedded tmux control-mode tabs in the shared terminal. White on navy identifies other windows and a mint tab with bold navy text marks the selected window. The [terminal fixture](../test/embedded_terminal_test.dart) checks contrast under light and dark themes and verifies pane selection.
* Installed the earlier sorting update in /Applications without a backup. The relaunched process used that bundle and all 126 files and links matched the audited build. This installation predates the tab contrast change.

* Added [workspace sorting](dashboard.md#folder-sizes) with separate drive and folder preferences and tested switching workspaces, resuming after restart and account isolation on all five target variants. Simulated storage only.
* Isolated [iOS test registration](release.md#ios-test-plugin-isolation) to Debug. The audit rejected the earlier archive containing the test plugin and passed the corrected 3.1.0 build 30 archive. The macOS package passed its audit and the Android preview APK reports the same version. Flutter analysis, 568 host checks, both MCP loopback checks, 42 journey checks and 15 offline browser comparisons passed. The Android emulator and iOS simulator each passed 24 review checks and 13 disposable platform checks. macOS passed the 24 checks with a temporary click-through test window after occlusion stalled the initial run. Restored the runner source. Removed the test devices. No live account, provider or distribution step.
* [Desktop fixture run 52592663900](https://github.com/schneiderkamplab/DFM-UCloud/actions/runs/52592663900) passed on review branch commit `70aafa8` on 2026-12-29. Windows Server 2022 and Ubuntu 24.04 each built the Debug application and passed 341 shared tests, 13 platform checks and 24 native review checks. Linux also passed the loopback SSH and tmux test.

* [Desktop fixture run 52587873825](https://github.com/schneiderkamplab/DFM-UCloud/actions/runs/52587873825) passed on review branch commit `0d82993` on 2026-12-29. Windows Server 2022 and Ubuntu 24.04 each built the debug application and passed 336 shared tests, 13 platform checks and 16 native review checks. Linux also passed the loopback SSH and tmux test. Replaced the installed Mac app without a backup, verified the local build and confirmed launch. No release or TestFlight submission.

* Added [cross-provider folder transfer](dashboard.md#moving-files-between-workspaces), workspace selection, per-item conflict review, replay protection, trash and archive checks. Quick find and the document editor support keyboard navigation. Workspace chat explains thread-wide internet access, can request a block and isolates malformed provider parts. Renewals check overlapping and scheduled funding in fixtures. On macOS, analysis and 563 host tests passed. The [paired replay](../REVIEW-3.1.md#paired-observations) checked 15 web routes and flag combinations, including a transfer request. Sixteen native checks passed on each of macOS, Android emulator and iOS simulator. The macOS build, Android preview and ad hoc iOS archive all reported 3.1.0 build 30. Both Apple audits passed. The iOS archive contains the integration test framework. Windows, Linux and physical phones remain unverified. No publication or live UCloud changes.

* Added corrective feedback and a repeat limit for invalid aggregate workspace filters. [Synthetic model results](assistant-scenarios.md) record the LFM baseline and focused replay. The model still made scope errors. The pre-existing default Gemma results are separate. The final host run passed analysis, 539 tests, 42 journey checks and both MCP loopback tests. Rebuilt macOS, Android and iOS locally as 3.1.0 build 30. Both Apple audits passed, including packaged icons. The archive still includes the integration test framework. No distribution.

* Added reviewed restoration for interactive launch fields and scoped cleanup of unfinished [Workspace chat attachments](../AI-COMPARISON.md). Replayed PDF conversion against the pinned web client using synthetic transport. The local macOS host passed analysis, 537 tests, 42 acceptance checks and two loopback MCP checks. The macOS debug app, Android emulator and iOS simulator each passed all 15 native checks. Both mobile test devices were removed. The browser comparison covered a funded editor with a second project folder and an application with two funders. Added cases for interrupted job selection and split-quota validation. No live service or release.

* Added [recovery by checksum and firewall presets](dashboard.md#two-recovery-paths-in-310), creation-time rules, per-second pricing, capacity quotes and a check for changed job bindings. [Local review](../REVIEW-3.1.md) passed 506 host tests, 25 journey checks, 14 isolated upstream browser cases and 12 integration checks each on macOS, Android 36 emulator and iOS 27 simulator. Compared the touch terminal with the web xterm and matched 56 component names against the provider toolkit. The initial native launch fixture had an asynchronous assertion conflict and lost focus when a rule was added. The updated editor preserves the field subtree and releases focus between rules. The macOS build and ad hoc iOS archive passed local audits. The Android preview APK also reports build 30. Windows, Linux and physical phones remain unverified. No live service or workload changes, installation or publication.

* Corrected UCX string lengths using the [official TypeScript codec and isolated browser replay](../REVIEW-3.1.md#paired-observations). Improved provider chat recovery, background account and allowance checks, thread receipts, model attribution, provider wizard actions, transfer headroom and interrupted upload review. Added scoped task links, action checks and reviewed removal of the author's own grant comments. The [Assistant matrix](assistant-scenarios.md) exercises eight scripted tasks at one and eighteen workspaces. Added an AI workspace switch on unavailable credit and links to provider settings. Passed 500 host fixtures, both MCP loopback checks, a local SSH and tmux fixture, 23 serial journey checks, twelve browser route and flag combinations and nine native checks each on Mac, iOS simulator and Android emulator. See [state](state.md) for the later host changes, platform limits and local build evidence. No live UCloud changes or publication.

* Extended the [3.1.0 review](state.md) with feature checks and retries, service-specific access receipts, archive destinations, interactive provider lists and shortcuts, stack permissions and independent resource receipts in launch drafts. Added filtered and legacy usage, billing breakdowns, scoped renewal, grant revision comparisons and pending project edits. Improved media review, speech previews, chat settings recovery and unsent Assistant drafts. Checked 98 route declarations, nine isolated web combinations and [22 journey checks](../REVIEW-3.1.md#seven-acceptance-journeys). The 478 host tests, analysis and both MCP loopback checks passed with fixtures. The latest seven native checks passed on macOS, Android 36 emulator and iOS 27 simulator. The disposable mobile devices were deleted. Local APK, macOS build and ad hoc iOS archive report version 3.1.0 build 30. Apple package audits passed. No release or live service changes.

* Extended the [3.1.0 candidate](state.md) with provider and account return flows, scoped navigation, folder transfer recovery, file merging and previews, application discovery and private version tools, interactive forms, machine price revalidation, stack controller recovery, project departure, funding periods and grant splits. Added group selection before resource creation, grant notification routing, workspace return after departure, filtered balance CSV, folder tabs and range selection. The new [cross-workspace fixture](../test/paired_journey_test.dart) reaches review with separate compute and storage projects. Workspace chat adds stale settings protection, cross-provider comparison, conversation recovery, media intake and approval checks. Ran 434 host fixtures, analysis and both MCP loopback checks. Replayed all 21 [Gemma prompts](assistant-scenarios.md) and corrected explicit telemetry lookbacks. Compared five upstream views with a synthetic browser transport and recorded [limitations](../REVIEW-3.1.md#paired-observations). Local 3.1.0+30 macOS and iOS audits and Android preview compilation passed. The [native fixture](../integration_test/review_310_test.dart) passed six checks on each of macOS, Android 36 emulator and iOS 27 simulator. The Mac needed the debug runner brought to the foreground after a timeout. Removed both temporary devices. No native Windows or Linux result, production traffic, change to the installed client or distribution.

* Extended the [3.1.0 local review](state.md) with provider benchmark comparisons, local text-only drafts, interrupted chat recovery, session estimates, Syncthing status and rescan, file permission checks, product price links and rate revalidation before resource creation. Verified 391 host fixtures, Flutter analysis, both loopback smoke tests, the Android preview and the macOS build and icon audit. The local iOS archive passed the Apple audit. All three [native integration checks](../integration_test/review_310_test.dart) passed on macOS after foregrounding the debug runner and replacing a wait for all animations with waits for individual controls. Kept distribution on hold.

* Continued [3.1.0](state.md) with interactive job forms, VM restart checks, stack initialization progress, private versions, account avatars and appearance options, pending uploads, drive comparisons and renewal selection. Added Drives input and export workflows, provider pricing, filtered setup examples and reviewed file excerpts for Assistant. Updated the [action ledger](../REVIEW-3.1.md). Ran 383 synthetic tests and both MCP loopback checks on macOS. Flutter analysis passed. Built a local Android preview APK, macOS app and iOS archive, all 3.1.0 build 30. Both Apple audits passed. The iOS archive retains the integration test framework. No native Windows or Linux builds. No live calls, installation or distribution.

* Extended the local 3.1.0 work with job filters, presets, module and workflow inputs, job report settings, file streaming and deletion safeguards, revised grant applications, direct renewal comparisons, provider tool details and inference setup examples. Recorded [60 review actions](../REVIEW-3.1.md), [AI changes](../AI-COMPARISON.md) and [remaining work](todo.md). Fixed LFM tool grammar preparation for larger schemas and aligned the model fixture runner with the embedded chat path. Recorded [model outcomes](assistant-scenarios.md) separately from test completion. On macOS, 367 Flutter fixtures, static analysis and both synthetic MCP smoke checks passed. Local 3.1.0 build 30 passed Android preview compilation and the macOS and iOS archive audits. Gemma returned the right job counts and in-memory alert but did not resolve the missing GPU data. No live calls, deployment or installation.

* Implemented a [partial 3.1.0 local build](state.md) with shared account, file, job, project, reporting and AI changes. Recorded [remaining ordinary-user gaps](../TODO.md#implementation-310) separately from administrator and provider work. Ran 345 synthetic Flutter tests on macOS, including five target variants for workflow regressions. Both MCP loopback smoke tests, local macOS and Android builds and the local iOS archive passed. Verified both Apple archive or app audits. Kept distribution paused.


* Compared 3.0.0 with official upstream 490faeb63f and added the [3.1.0 plan](../TODO.md) for ordinary users, including the web Playground, Workspace AI and personal Assistant. Separated privileged workflows. This was a source review without live service tests. Paused the external TestFlight retry pending owner review.

* Published [3.0.0](state.md) for all five targets. Verified the GitHub tag and all published checksums. Uploaded the audited iOS build to TestFlight. Verified both internal groups after compliance. External review submission was blocked by the daily limit.

* Added [workspace and job subviews](dashboard.md#workspace-jobs) for 3.0.0+29. Active and Past share scope and search. History is paged per workspace with up to three concurrent reads. A regression fixture checks that identical job IDs in different projects open the correct source settings. Job details keep actions visible above Overview, Telemetry and Output.
* Grouped the application catalog, shares, sync provider views, project invitations, networking, AI and Assistant settings. Ran 309 fixtures on macOS, including Flutter variants for all five targets. Verified the macOS release signature, engine and icon. Replaced the installed app without a backup and verified all 106 files and links and the launched executable. No live service testing or publication.

* Added [segmented navigation](dashboard.md#workspace-layout-in-300) throughout Access and Notifications. Separated registered public keys and issued tokens from local identities and sign-in tokens. Connect devices starts with direction and offers separate workspace and SSH paths. Agent access separates Connection, Permissions and Activity. The SSH shortcut preselects the local identity by fingerprint.
* Replaced and restarted the local macOS app without a backup. Verified all 106 files and links and the new process path. Jobs navigation changes are proposals only.

* Replaced the height-dependent tools sheet and account dialog with [Access and Settings](dashboard.md#appearance-and-navigation). Embedded existing key, token, device, MCP, notification and model controls. Added visual theme selection and installed package information. Verified independent tabs and workspace return in [five target variants](../test/preferences_test.dart) and account actions with a [synthetic signed-in client](../test/platform_tokens_test.dart).
* Installed and opened 3.0.0+29 with the redesigned pages in Applications after signature, engine and icon checks. All 106 files and links matched the release build. No backup or publication.

* Extended [size sorting](dashboard.md#folder-sizes) to drives and added a project-specific member files switch. Metadata requests skip hidden drives. Recursive scans remain opt-in.
* Added [recursive folder sizes](dashboard.md#folder-sizes) with ascending and descending sorting. Missing totals can be calculated from directory metadata on request. Added [fixtures](../test/drive_sizes_test.dart) and kept the installed build unchanged during user testing.

* Replaced the installed macOS 2.1.8 with the audited local 3.0.0 build at the user’s request. Kept no backup. Publication awaits manual testing.
* Implemented the shared [3.0.0 workspace](dashboard.md), originally scoped as 2.2.0. Kept Jobs independent, added Drives and Project tabs, grouped AI and allocations under Resources and pinned compact access controls. Added scoped file operations, group administration, catalog and resource views, account SSH registrations and workspace AI transport. Recorded the [integration contracts](contracts.md), [fixture results](state.md) and [remaining work](todo.md). No live UCloud operations.

## 2026-12-28

* Published [2.1.8](state.md) with renewal drafting and context improvements. Verified all eight GitHub asset digests, launched the audited macOS app and confirmed both internal TestFlight groups. External review remains pending due to Apple's daily submission cap.

* Added [like-for-like renewal drafting](chat.md) in 2.1.8. The app matches approved history to an eligible provider and pre-fills quotas and dates. The model writes the answers. Verified the workflow with synthetic data and local inference.

* Added [2.1.8 embedded context controls](chat.md), measured reply budgets and single-provider grant clarification. Verified local Gemma generation and prompt sizes with synthetic workspaces and applications.

* Published [2.1.7](state.md), verified all five platforms, installed and launched macOS and verified both internal TestFlight groups. External submission hit Apple’s daily limit. Reproduced the embedded grant context overflow with synthetic forms and the Gemma tokenizer.

* Added a larger [Jobs workspace picker and All workspaces shortcut](dashboard.md). Covered switching projects, clearing stale filters and scaled touch targets. Completed TestFlight compliance and added both internal groups for 2.1.6.

* Published [2.1.6](state.md) with multiple chats and shared MCP access. Verified all eight release assets, installed and launched macOS build 26 and uploaded TestFlight build 2612.28.9.

* Made [MCP access](chat.md) common to all Assistant chats for the configured lifetime. Kept separate model contexts, shared action tracking and global revocation. Checked tool parity and message isolation with a fixture model and reran the [host suite and macOS audit](state.md).

* Added [New chat and Recent chats](chat.md), session drafts, rename and confirmed deletion. Migrated opt-in secure history to separate conversations and isolated model contexts. Verified with [host fixtures and a macOS build](state.md).

* Published [2.1.5](state.md) for all five platforms, verified eight release digests, launched macOS build 25 and uploaded TestFlight build 2612.28.8. Completed export compliance. Verified Testing in both internal groups and Waiting for Review in both external groups, including the public beta. Automatic tester notifications enabled.

* Cleaned outer final-answer tags from Markdown replies and follow-up history. Added workspace-scoped [job card details](chat.md) from the current read, keeping local metadata separate from model inputs.

* Reduced workspace context for embedded models and added one [read-only retry](chat.md) on first-generation truncation. Verified the [macOS candidate](state.md) with synthetic and user-authorized read-only checks.

* Fixed local context overflow with 18 fixture workspaces. Added [filtered cross-workspace job lists](agents.md) and tested the on-device LFM assistant twice with the same synthetic job request.

* Added [bulk workspace selection](agents.md), 24-hour access and all available permissions except stop and cancel as new dialog defaults. Review remains enabled. Made examples visible before MCP setup. Verified filtered selection, access editing and composer behavior with fixtures.

* Added [native result views and access-aware examples](chat.md) in 2.1.5. Fixed selection in nested receipts and verified scoped links, chart data, grant edits and prompt insertion with [fixtures](state.md).

* Published [2.1.4](state.md) for all five platforms, verified the GitHub downloads and launched the audited Mac build. Apple processed 2.1.4 (2612.28.4). Completed export compliance and verified Testing in both internal groups and Waiting for Review in both external groups, including the public beta. Automatic tester notifications were enabled.

* Made Gemma 4 E2B the [embedded download default](chat.md) in 2.1.4 with lightweight presets and custom IDs. Reviewed narrow and wide layouts, clarified permissions and alert thresholds, and added download cancellation and picker fixtures. Analysis, 260 tests and loopback isolation passed on macOS.

* Added [independent threshold notifications](chat.md) and reviewed local rule tools, scoped retry, observation summaries, job history, service notices, mount checks and price previews. Recorded [two-model fixture results](assistant-scenarios.md), including inaccurate answers. Refined the disposable simulator smoke test to wait for the offline dashboard and scroll to the target.
* Published and verified [2.1.3](state.md), opened the macOS installation, completed export compliance and assigned all four groups to the processed build. Submitted for external review.

* Added desktop chat shortcuts, selectable Markdown, scoped job counts and [reviewed application drafting](chat.md). Verified with synthetic data, a local GGUF, 246 tests and a macOS release build. See [current state](state.md).

* Published [2.1.2](state.md) on GitHub, installed and relaunched macOS build 19, and assigned the processed TestFlight build to both internal and external groups.

* Implemented 2.1.2 workflow and appearance updates. Verified the [job and runtime controls](dashboard.md#working-with-jobs) with synthetic data, 240 tests, clean analysis and a local macOS build. See [current state](state.md).

* Published 2.1.1 on GitHub, verified all assets, installed build 18 on macOS and uploaded build 2612.28.1 for TestFlight. See [release evidence](state.md).

* Consolidated embedded tmux session selection and command copying on SSH login. Retained reconnect and external handoffs. Verified 236 fixture tests, analysis and a local macOS release build.

## 2026-12-27

* Published 2.1.0 for five platforms, verified GitHub assets and installed macOS build 17. TestFlight build 2612.27.2 reached both internal groups and was submitted for external review. See [release evidence](state.md).

* Set the first public update after 2.0.0 to 2.1.0+17. Preserve all five implementation checkpoints and their fixture evidence.

* 2.3.0+16 — Finish scoped storage shortcuts and upload selection, allocation links, SSH reconnect and draft recovery. Document runtime permissions and remaining acceptance checks. Verified analysis, 235 fixture tests and the local macOS release build.

* 2.3.0 — Add interactive telemetry, optional desktop job details and system dark styling. Verified 232 fixture tests, analysis and a local macOS release build. No live operations.

* 2.2.0 — Guide Assistant configuration and isolate opt-in history from model context. Verified 227 fixture tests, analysis and a local macOS release build. No live operations.

* 2.1.2 — Review signed runtime adjustments across the UI and MCP. Verified 226 fixture tests, analysis and a local macOS release build. No live operations.

* 2.1.1 — Unify job cards and navigation and scope storage and resource workflows. Verified 220 fixture tests, analysis and a local macOS release build. No live operations.

* 2.1.0 — Protect launches and drafts and retain workspace and Assistant state. Verified 219 fixture tests, analysis and a local macOS release build. No live operations.

* Scheduled [job runtime changes](plan.md#212--job-runtime-changes) for 2.1.2. Included negative hours where supported and independent default MCP confirmations for extensions and reductions. Planning only.

* Added [runtime extension requirements](../TODO.md) including custom durations and default MCP review. Inspected sibling UCloud revision `74a8a8aab2` (web Jobs/View.tsx, core JobsExtendBulk and Kubernetes container and Slurm handlers). No supported shortening control identified. No live requests.

* Recorded the [2.0 usability backlog](../TODO.md), including mockups and acceptance checks. Traced project-scoped folder browsing and unlisted drive submission against local UCloud source and [synthetic fixtures](state.md). No application changes.

* Published [2.0.0](https://github.com/schneiderkamplab/DFM-UCloud/releases/tag/v2.0.0) with checksums, verified the local Mac installation and uploaded the SDU TestFlight build. See [release evidence](state.md).

* Added [downloadable and system models](chat.md) to the Assistant with optional llama.cpp assets, pinned Liquid AI weights, public GGUF discovery and verified storage. Integrated on-device Apple Intelligence and availability-gated Private Cloud Compute. Kept MCP as the action and approval boundary. Qualified the Apple framework metadata and recorded [fixture evidence and remaining gaps](state.md).

* Added the [Assistant](chat.md) on five clients with UCloud AI and a single OpenAI-compatible option for local and remote models. Shared the MCP dispatcher and permission checks with desktop access, added grant tools and enabled confirmation by default for each write with individually warned exceptions. Verified with fixtures and local Gemma 4 E4B. See [build evidence](state.md) for signing and platform limits.

* Implemented [screens 7–16](dashboard.md) and [device access review](sign-in.md). Embedded SSH remembers the connected session per account and job. Separated transfer approvals, grouped account controls and added live alert diagnostics and service refresh states. Verified with 188 fixture tests and a local macOS build.

* Added the [folder browser and advanced settings editor](dashboard.md) to launch configuration. Reviewed the remaining screens with 20 pairs of fixture comparisons at phone and desktop widths. No production service or workloads were used.

* Changed [Add folder](dashboard.md) to default to read and write access. Verified inherited read-only mounts stay read-only.

* Combined [launch, cloning and reruns](dashboard.md) into one editor with machine comparison, resource estimates, section edits and explicit submission. Reviewed folder and JSON improvements with interactive fixtures. No live jobs or workspace changes.

* Implemented [project member management and provider-grouped grant forms](dashboard.md) with role-aware controls, explicit review and allocation duration presets. Added the [screen and chatbot roadmap](../TODO.md).

* Shared allocation cards between Overview and Allocations, added provider and balance filters, and implemented [native grant applications](dashboard.md) for active workspaces. Reviewed Members using a synthetic project.

* Shared compact cards across [Jobs and Overview](dashboard.md). Added active counts, history outcome filtering and an on-demand settings preview. Compared Allocations with a proposed design using synthetic data from two providers.

* Implemented compact [workspace Overview](dashboard.md) cards, connection and queue disclosures, allocation balances and direct navigation to past jobs. Compared the existing Jobs and Past screens with interactive proposals using synthetic data.

* Matched UCloud’s [device token expiration choices](sign-in.md) and 30-day default. Unified the [terminal](dashboard.md) modifier label as Meta. Revised the workspace Overview mockup with compact job cards and explicit Details links.

* Grouped [Agent access](agents.md) setup, added local key visibility and copy controls, and separated paused and expired states. Ordered the embedded key bar Shift, Ctrl, Option/Meta. Reviewed workspace Overview with synthetic data.

* Fixed [embedded Return and mobile modifiers](dashboard.md). Reproduced soft keyboard LF on iOS and Android fixtures and checked CR versus LF in an isolated local tmux control session. Reviewed the three Agent Access states using synthetic data.

* Redesigned [job details](dashboard.md) with expandable connection fields, confirmed private web link copying, separate management controls and side-by-side GPU charts. Tested both summary and individual trajectories with synthetic samples.

* Grouped [dashboard](dashboard.md) activity by workspace scope and state. Added explicit launch destination selection and shared SSH and Web choosers with job-specific preferences. Verified with offline fixtures and a macOS release build.

* Enabled secure saving by default for [workspace tokens](sign-in.md) across the five clients. Verified opt-out, cancellation, re-enabling and retention after clearing credentials with local fixtures.

* Grouped [sign-in and workspace access](sign-in.md) by task. Transfers report the received count and verify automatically. Saved access, partial failures, token visibility and the fixed Continue action have [fixture coverage](state.md).

## 2026-12-25

* Uploaded [TestFlight 1.0.9](state.md), completed export compliance, verified both internal groups and submitted both external groups for review. Confirmed the public invitation opens.

## 2026-12-24

* Published [1.0.9](state.md) for all five platforms on GitHub and installed the audited Mac build. The iOS archive passed verification. Distribution export awaits Xcode account access.

* Added [embedded tmux commands and session discovery](dashboard.md) and verified them with isolated [SSH fixtures](state.md).

* Verified both external groups were waiting for review after Apple accepted [1.0.8](state.md).

* Completed [1.0.8 TestFlight compliance](state.md) and verified both internal groups. Apple blocked external submission at the daily limit.

* Published [1.0.8](state.md) for all five clients, installed the verified macOS build and uploaded the audited iOS build to Apple.

* Added [Apple SSH support for AES-CTR with encrypt-then-MAC](release.md) and specific negotiation errors. Verified the new cipher path with [loopback fixtures](state.md).

* Published [1.0.7](state.md), verified the release downloads, installed the audited Mac app and uploaded the signed iOS build to Apple.

* Added [SSH failure guidance and a private connection log](dashboard.md) and fixed waiting after a rejected authentication offer on Apple clients. See [fixture evidence and remaining device checks](state.md).

## 2026-12-23

* Completed [TestFlight 1.0.6 export compliance](state.md), verified internal testing, submitted both external groups and checked the public invitation.

* Published [1.0.6](state.md) on GitHub for all five platforms and verified the tag and all asset digests.

* Verified [1.0.6](state.md) on macOS and the iOS simulator, installed the audited Mac app and uploaded 2612.23.5 to TestFlight. Added a mocked clipboard test for sender approval and receiver confirmation.

* Added [bidirectional SSH key transfer](dashboard.md#ssh-keys-on-all-devices) for all five clients, camera-free pairing and encrypted text, version checks and QR playback controls. Included Past in 1.0.6.

* Completed [TestFlight 1.0.5 compliance](state.md), verified internal testing in both groups and submitted both external groups for review.

* Published [1.0.5](state.md), verified all downloads, installed the audited Mac app and uploaded the SDU iOS build. Reproduced the 1.0.4 scanner incompatibility and verified 1.0.5 reassembly with the same ten synthetic frames.

* Added [Past jobs](dashboard.md#rerun-a-past-job) on main after the 1.0.5 build. Tested pagination, editing, cancellation, confirmation and stale job rejection with fixtures.

* Added [OpenSSH RSA-4096 and animated QR transfer](dashboard.md#ssh-keys-on-all-devices) for Apple clients, with an isolated RSA SSH fixture and bounded frame reassembly.

* Completed [1.0.4 export compliance](state.md), verified both internal groups, submitted both external groups for review and confirmed the existing public invitation opens.

* Published [1.0.4](state.md) on GitHub and verified the download checksums. Installed and audited the Mac app. Confirmed the old Flutter artwork fails the new icon check and both new Mac packages pass. Uploaded the audited iOS distribution build to TestFlight.

* Replaced the Flutter placeholder in the macOS catalog with DFM UCloud artwork. Added [source and compiled icon checks](release.md) and aligned GitHub builds with local builds.

* Added [Apple SSH identities and encrypted QR pairing](dashboard.md#ssh-keys-on-all-devices), a confirmation step for public-key registration and one-shot Ctrl on mobile. Verified local fixture SSH on macOS and iOS, including tmux control mode. Documented [provider behavior](contracts.md#ssh-identities).

* Verified all [1.0.3](state.md) Actions jobs, completed TestFlight compliance and confirmed both internal groups can test. Submitted both external groups for review and verified the local macOS installation.

* Published [1.0.3](state.md) on GitHub, verified all download digests and uploaded the audited SDU distribution build to TestFlight.

* Added [Connect another device](sign-in.md#connect-another-device), explicit workspace and expiry review, partial creation reporting and atomic import from a single QR.

* Completed [1.0.2 TestFlight compliance](state.md), verified internal availability and submitted the update for external review. Confirmed the public invitation page opens.

* Published [1.0.2](state.md) on GitHub for all five platforms, verified uploaded digests and uploaded the separate audited iOS distribution build to TestFlight.

* Added [workspace QR transfer](sign-in.md) for verified platform tokens. Checked reveal, automatic hiding, payload filtering and synthetic QR decoding.

## 2026-12-22

* Completed export compliance for [2612.22.1](state.md), verified both internal groups and submitted the build for external review for both invitation and public testers.

* Uploaded [iOS 1.0.1 (2612.22.1)](state.md) after SDU distribution signing and IPA verification. Apple acknowledged processing.

* Published [1.0.1](https://github.com/schneiderkamplab/DFM-UCloud/releases/tag/v1.0.1) for five platforms and verified the package and manifest digests.

* Added a [Microsoft Edge choice](sign-in.md) for iOS workspace token setup. Verified the native notification prompt on a disposable iPhone 18 Pro Max simulator with iOS 27.0.

* Fixed Apple alert authorization on opt-in and added iOS Settings recovery and [telemetry filters](dashboard.md) for CPU, memory, GPU usage and GPU memory.

* Published [1.0.0 Preview 1](state.md) with seven packages and verified SHA-256 digests for every uploaded file.

* Verified loopback SSH and tmux reattachment with AsyncSSH 2.10.1 and 2.21.1 on macOS after using the resize event’s width and height directly.

* Isolated secure storage in widget fixtures after six Ubuntu timeouts. Run the three native login channel checks on the macOS release runner.

* Moved shared Flutter verification to Ubuntu to keep the Apple runner queue from blocking Linux, Windows and Android packaging. Both Apple targets still run native fixtures on macOS.

* Consolidated the platform and clone fixtures for the [1.0.0 preview](state.md). Kept the temporary VM probe out of the app and made CI use the reviewed iOS artwork.

* Distributed [2612.21.4](state.md) to all three groups using 2612.21.3 and confirmed the restored icon in Apple’s public beta build list.

* Verified [public beta access](state.md), restored the iOS cloud artwork and added [icon verification](release.md) before signing and during archive and IPA audits.

## 2026-12-21

* Uploaded [iOS 1.0.0 (2612.21.3)](state.md) to TestFlight and set up an external group for email invitations.

* Expanded SSH fixtures to cover plain SSH and standard tmux alongside control mode. Verified [iOS gestures and relaunch persistence](state.md) on a disposable simulator.

* Restored [last-used terminal settings](dashboard.md) per account, kept custom tmux names separate by job and retained embedded zoom and login choices.

* Added the [iTerm2 new-window handoff](dashboard.md) for tmux control mode and checked the native command builder and Flutter fallback with fixtures.

* Added [locally reviewed job stops](agents.md), repaired Apple telemetry and replaced executable terminal documents with SSH links. Added [live alerts and SDU events](dashboard.md) and recorded [build and fixture evidence](state.md).

* Enabled internal TestFlight testing, created the public beta link and submitted the [audited external candidate](state.md) for Beta App Review.

* Ported [Apple release packaging](release.md) from Mimir, added shared URLSession and SwiftNIO SSH transports and verified [native SSH fixtures and signed binary audits](state.md).

## 2026-12-20

* Verified [five native fixture suites](state.md), uploaded the internal iOS TestFlight build and isolated the [iOS CI simulator](release.md) from runner data.

* Extended the [embedded terminal](dashboard.md) to macOS, Linux and Windows. Added desktop keyboard and mouse controls, OpenSSH launch options and a native tmux rendering test to all five [release jobs](release.md).

* Added [mobile SSH](dashboard.md), tmux control mode, a zoomable terminal with minimum dimensions, and external mobile SSH options. Added [loopback and touch tests](state.md).

* Added [SSH and tmux](dashboard.md) with a macOS terminal choice, Terminal fallback and command copying across platforms. Recorded [offline checks](state.md).

## 2026-12-19

* Prepared [release builds](release.md) from source for all five platforms. Generate app icons from SVG during packaging and build the Android release bundle without signing credentials. Added offline tests for safe token verification errors.

* Preserved names, hostnames and SSH settings in [clone requests](contracts.md). Added four offline submission tests, including explicit SSH off and a separately confirmed duplicate retry. See [verification evidence](state.md).

* Verified [five-platform CI](state.md) on `2248f52`. All 62 host tests and 10 native integration checks passed using fixtures. Verified five artifact digests and the debug APK signature. Desktop installer testing remains open.

## 2026-12-18

* Added [release checks](release.md), opt-in storage across five platforms, bounded read and stream recovery, new launcher icons and desktop packaging scripts. Verified a live project read without writes, 62 host tests, macOS and iOS integration tests and an isolated Android storage fixture. See [current evidence](state.md).

* Verified the [Android release APK locally](state.md) on an API 36 arm64 emulator with synthetic input and the offline demo.

* Verified the [Android emulator, Linux and Windows app tests](state.md) and five preview builds. Added a fixture test for the full Mimir connection, DFM addition and sign-out. Local analysis and all 57 tests passed.

* Added [workspace token sign-in](sign-in.md#existing-ucloud-platform-tokens) on all five clients, optional Keychain storage on Apple platforms and a device test for token validation and offline dashboard navigation.

* Traced server session handling and documented the [manual platform token alternative](sign-in.md#existing-ucloud-platform-tokens) for managed Edge on iOS.

* Verified the embedded login page in iOS Simulator. Added the optional [Edge PKCE handoff](sign-in.md) and checked upstream 490faeb6 for native client support.

* Added [native sign-in and optional system-browser authorization](sign-in.md). Verified [52 local tests, Mac build and all five GitHub previews](state.md) with no new live authentication or workload changes.

* Published the source to private GitHub and verified [all five preview builds](state.md). Traced the production CLI sign-in restriction to the [development feature configuration](contracts.md#institutional-login-across-platforms).

* Prepared the initial [private GitHub repository](state.md) snapshot and excluded local Xcode caches and signing material.

* Added [Dashboard](dashboard.md), workspace navigation, compact rows, allocation alerts, copyable connection details and collapsible logs. Verified [Mac restart and live telemetry](state.md) and 43 fixture tests. Prepared a manual cross-platform preview workflow.

* Verified multi-project [MCP reads](agents.md), GPU queue queries and rejection of an unshared ID on the live Mac release. Transient job read failures recovered on retry.

* Added [MCP workspace selection and GPU queries](agents.md). Verified isolation with two synthetic clients and checked the default selection in the [Mac release](state.md).

* Verified authenticated [MCP reads](agents.md) on the live workspace using the local checker.

* Added [configurable MCP duration and persistent sharing](agents.md). Checked expiry and resume with fixtures and verified the restarted [macOS release](state.md).

* Added [scoped MCP job tools](agents.md), [drive names and GPU selectors](contracts.md). Verified login restoration, 29 fixture tests and the local HTTP smoke test.

* Added [machine availability and visible queue counts](contracts.md). Verified [22 tests and the Apple Silicon release](state.md).

* Corrected the [job creation route](contracts.md), added labeled configuration controls and verified [duplicate cancellation with fixtures](state.md).

* Added optional [Keychain session restoration](contracts.md), deferred WebKit cleanup and [verified the restarted login screen](state.md).

* Added [job networking and cloning](contracts.md), direct Terminal Ubuntu selection and visible [MCP port controls](agents.md). Recorded [verification limits](state.md).

## 2026-12-17

* **Update** Verified live project overview reads. Added [agent access](agents.md), account balance normalization, refresh failure handling and a narrow layout fix. See [test evidence](state.md).
* **Update** Documented the [WAYF and CLI failures](state.md), changed the WebKit store and added raise, cancel and retry controls.
* **Initialization** Created the [plan](plan.md), [integration notes](contracts.md), [implementation status](state.md) and [backlog](todo.md) for the first macOS build.
