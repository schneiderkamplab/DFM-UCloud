---
type: Backlog
title: TODOs
description: Ordered work and acceptance checks.
---
# TODOs

## 3.5.2 storage review · 2027-01-01

Reviewed the shared UI and control flow using the [storage workflows](dashboard.md#folder-sizes), source and synthetic screens. All ten items are implemented in the shared client. Effort reflects the original estimates. See [fixture coverage and remaining platform checks](testing.md#352-storage-workflows).

| Priority | Workflow and finding | Change and acceptance check | Impact | Effort |
| --- | --- | --- | --- | --- |
| 1 | Drive size offered two labels for the same action. | Implemented a single entry per row. Open the dialog from wide and compact layouts and retain the folder menu. | High | Small |
| 2 | Folder selection can refresh the entire drive through a job. Full scan, device fallback and index age varied between dialogs. | Implemented explicit scope, reset on destination change, consistent age and shared full-rescan controls. Check incompatible indexes, read-only jobs, device preference and retry after a mount disappears. | High | Medium |
| 3 | The size dialog waits for job discovery before displaying available measurements. Its snapshot can miss a newly loaded manifest. | Show saved measurements immediately. Share pending manifest reads. Offer a timeout, retry and explicit device selection. Ignore results after closure, workspace change or a newer lookup. Tested delayed responses and user selection. | High | Medium |
| 4 | Indexing, downloads, automation and the device queue stack separate status strips below the page. | Use one live activity summary with a details sheet for concurrent work or constrained layouts. Keep controls specific to the task. Checked phone width with keyboard and enlarged text. | High | Medium |
| 5 | Storage metrics show a navigation hint when no drive has been scanned. Partial counts and quota are easy to conflate. | Review drive scan opens scope selection in the active workspace. A second action starts or queues work. Keep billed, complete and partial totals distinct. Checked cancellation, member filtering and provider boundaries. | High | Small |
| 6 | Scan issues are mostly free text, and assisted retry may have wider scope than the failed folder. | Group issues by drive and reason. Keep failed-folder retry primary. Show the separate cost and whole-drive scope of job recovery. Checked access, quota, provider and listing failures. | High | Medium |
| 7 | Device cache combines retention, automatic updates and one-time download. | Show offline coverage, remaining transfer size and publication times. Separate a one-time download from future retention. Confirm local removal. Checked missing parts, interruption, restart and retry. | Medium | Medium |
| 8 | The treemap can omit unknown sizes and truncate long lists. | Show coverage and exclusions with the total. Search all entries at the current level, including unknown sizes. Use breadcrumbs to return without new reads. Tested unknown-only, mixed and nested lists. | Medium | Medium |
| 9 | Scheduling and temporary jobs are easy to confuse. | Separate temporary compute from recurring checks. Show the first and next check, app-open requirement and unresolved shutdown status. Checked restart, unverifiable ownership and subsequent cleanup. | High | Medium |
| 10 | The drive view still coordinates listing, actions and navigation. | Extracted per-dialog discovery with stale reply protection, typed actions, queue dialog, activity presentation, grouped diagnostics and searchable entries. Left provider commands and verification in their existing libraries. | Medium | Large |

## Product roadmap

- [x] 3.5.1 · Publish [subtree partitions](contracts.md#subtree-partitions-and-device-cache) and add encrypted [device caching](dashboard.md#downloaded-indexes) with desktop and mobile defaults, changed-only downloads, pause, restart, removal and offline inspection of saved folder totals.

- [x] 3.5.1 · Add [explicit temporary jobs and opt-in recurring drive scans](dashboard.md#drive-index-in-a-running-job), encrypted per-account cleanup receipts, post-stop verification and exact mount checks. Keep ordinary jobs outside cleanup.
- [ ] Investigate provider-reported, timestamped directory totals for locked drives. Distinguish stale cached totals, partial listings and authoritative usage. Verify provider permissions before relying on any listing or summary.

- [x] 3.5.1 · Add [device scan recovery](dashboard.md#device-scan-recovery) with adaptive pages, delayed retries, provider cooldown, gradual concurrency recovery, durable retry state and confirmed fallback on an existing writable whole-drive mount.

- [x] 3.5.1 · Unify drive and folder measurements, default to the highest-CPU eligible writable job, retain a device preference, resume job scans from durable checkpoints and use a configurable 60-minute freshness window. Connect the [treemap](dashboard.md#storage-treemap) to the same live size measurements.

- [x] 3.5.1 · Resolve running mounts directly from Drives, handle provider shell startup and verify nested folder totals against the published index in the live Mac app. Preserve available public IPs and ingresses when cloning and recheck before submission.

- [x] 3.5.1 · Offer job-side indexing of mounted drives. Read published summaries without starting a job, query nested folder totals on request, and keep the index itself in the reported usage. Separate job thread settings from API concurrency.

- [x] 3.5.1 · Pause a scan queue, cancel a single request while retaining finished direct listings and explicitly discard local saved measurements for a workspace.

- [x] 3.5.1 · Merge separate scans into one persisted folder tree per workspace. Check descendants even when parents match, reuse direct file totals and update known ancestors after subtree scans.


- [x] 3.5.1 Save encrypted, account-scoped [scan progress](dashboard.md#folder-sizes) and failed listings for explicit resume and retry after restart. Identify the failed page without storing provider cursors.

- [x] 3.5.1 Report HTTP and transport reasons safely, reduce concurrency during automatic retries and [retry only failed folders](dashboard.md#folder-sizes) while preserving successful listings and their timestamps.

- [x] 3.5.1 Persist [manual scan limits](dashboard.md#folder-sizes) per device. Keep active batches stable and apply changed limits to the next waiting request.

- [x] 3.5.1 Queue additional folder, drive and workspace [rescans](dashboard.md#folder-sizes). Retain scope across navigation, remove individual requests, continue after cancellation or errors and reduce listing calls for large directories.

- [x] 3.5.1 [storage panel](dashboard.md#folder-sizes) distinguishes reported usage, charged amount, measured drive roots and quota. Keep partial totals separate, retry interrupted pages with backoff and identify skipped paths.

- [x] Verify TestFlight 3.5.0 (2612.31.1) processing, export compliance, tester notes, both internal groups and both external review submissions.
- [ ] Verify Apple approves 3.5.0 and offers it to both external groups including the [public link](https://testflight.apple.com/join/qBzueskK).

- [x] Support [background rescans](dashboard.md#folder-sizes) across navigation, one workspace or all connected workspaces. Include progress, cancellation, optional member drives and per-drive failure reporting.

- [x] Add an explicit [size rescan](dashboard.md#folder-sizes) for already indexed drives and folders. Persist every scanned folder across refreshes and restarts until a newer verified scan of that folder arrives. Separate Trash when identified and query balances when opening the comparison.

- [x] Apply the [16 review changes](../TODO.md) to the shared 3.4.1 working tree. See the [package map](architecture.md) and [fixture evidence](testing.md).
- [ ] Before release, review the new build on devices. Include large text and keyboard focus, large folders, loss of access, background and resume, alert delivery, secure storage errors, SSH disconnect wording and telemetry frame times. Do not treat simulated platforms as native verification.
- [x] Extract sharing, live event scheduling, directory selection and active jobs into [standalone controllers](architecture.md). Exercise sharing through a fake server and fake storage.
- [ ] Continue replacing integer route adapters as the owning feature moves to a library. Keep platform channel tests separate from controller fixtures.

- [x] Implement the [15 review items](../TODO.md) for the local 3.4.0 build, including refresh preference failure handling and the [fixture review](testing.md#340-fixture-checks).
- [x] Verify [3.4.0](state.md) packages including Windows and Linux, publish GitHub downloads and replace the local macOS app.
- [x] Verify processing, complete export compliance and assign TestFlight 3.4.0 (2612.30.4) to all four groups.
- [ ] Verify external approval and public link access to 3.4.0 after Beta App Review.
- [ ] Complete remaining [physical upgrade and assistive technology checks](testing.md#native-checks-before-publication) on dedicated devices.

- [x] Implement the first [3.3.1 review build](state.md) and verify shared Flutter behavior with fixtures across five target variants.

- [x] Publish [3.3.0](state.md) for five platforms, verify package checksums, launch the installed Mac build and upload to TestFlight.

- [x] Simplify [job cards](interface-modes.md#job-cards) while keeping SSH, Web and job details accessible in one step.

- [x] Refine [interface modes](interface-modes.md), group additional controls by level and preserve required or selected launch inputs.

- [x] Add [automated journeys](testing.md) for all drive and file sort options, job filters, account and service access, launch components, reservations, invitations and notifications.
- [x] Reach 90% [feature coverage](testing.md), exercise all five previously untouched files and verify paginated grant history and roles on a shared 18-workspace fixture.
- [ ] Deepen archive and synchronization coverage, custom application catalog management and embedded chat. Verify native device authentication, SSH session integration and remote input on real hosts.
- [x] Implement [Beginner, Advanced and Expert](interface-modes.md) across the shared client, including saved preferences and temporary expansion.
- [ ] Verify first-install and upgrade behavior on physical mobile devices and native Windows and Linux, including large text and keyboard navigation.

- [ ] Review [renewals](guides.md#prepare-a-renewal) with overlapping awards, missing expiry, multiple periods, Back and Cancel. Verify the draft before any submission.
- [x] Add optional [guided applications, launches and transfers](guides.md#guided-tasks) with editable steps and separate review.
- [ ] Review the three guided paths on the installed Mac. Check new-project applications from the personal workspace, workspace changes before app selection, SSH readiness, read-only destinations and conflict handling. Cancel at review when testing.

- [ ] Review the [3.2.0 guides](guides.md) on the installed Mac. Check automatic setup with an existing user, dismissal and replay. Review Windows and Linux native layouts beyond the automated fixtures, an Android handset and iOS hardware with large text, screen readers and rotation using disposable fixture profiles.

- [ ] Test [startup authentication](sign-in.md#startup-lock) on five real OS profiles with synthetic credentials. Verify cancel, retry, unavailable device security, persisted opt-out, resume and cold start. Check the installed Linux unlock policy. Test protected PEM everywhere and protected OpenSSH on Mac, Windows, Linux and Android via paste and file. Check system OpenSSH prompts on supported macOS versions. On iOS verify the protected OpenSSH guidance, encrypted QR receipt and backup restore. Restart and verify ordinary SSH reuse without a passphrase. Review export compliance against the final signed artifacts before upload.
- [ ] Follow up on [SSH key management](dashboard.md#ssh-keys-on-all-devices) after the disposable Windows and Linux runner checks. On all five systems exercise the actual OS authentication prompt with synthetic keys, including cancellation, unavailable credentials, a second export and ordinary SSH use without a prompt. Test installed Linux polkit policy, Windows Hello, both mobile share sheets and file-picker restore, and a cross-device backup round trip. Keep production credentials and workloads out of these checks.

- [ ] Complete paired web coverage of the [seven journeys](../REVIEW-3.1.md#seven-acceptance-journeys) after the 42 host checks. Compare actual background completion after an accepted transfer. The browser and app fixtures each recorded one cross-provider folder request. Use the [60-action review ledger](../REVIEW-3.1.md) to verify the new provider navigation, recovery, funding and AI controls against the paired acceptance journeys. Check provider-specific list editors, guided step changes, interrupted archive jobs, interrupted folder and media transfers after process death, including temporary space exhaustion during destination verification, external consent returns, live sync recovery and changing grant periods during review with synthetic providers. Repeat the [isolated browser comparison](../REVIEW-3.1.md#reproduce-the-web-comparison) for full task flows. The funded web rerun retained a second folder from another project. Compare the initial scoped lookup through final review as a single journey against Flutter’s 18-workspace review. Check inherited group access, interrupted permission receipts and mobile settings changes during reconnection. Replay [the native fixture](../integration_test/review_310_test.dart) on physical phones. The expanded 24 checks passed on all five target systems, including mobile simulators. Physical permission dialogs and forced process termination still require device verification.
- [ ] Finish the gaps in the [3.1.0 implementation review](../TODO.md#implementation-310) and verify the full [3.1.0 ordinary-user plan](../TODO.md#scope-310) and [three-way AI comparison](../TODO.md#ai-310). Confirm deployment flags and provider capabilities with fixtures. Track [elevated roles](../TODO.md#roles-310) separately. The 3.1.0 signed IPA passed the test-plugin audit. Check external approval and public availability after Apple review.

- [x] Run the [desktop workflow](../.github/workflows/desktop-fixtures.yml) on the review branch. [Desktop fixture run 52592663900](https://github.com/schneiderkamplab/DFM-UCloud/actions/runs/52592663900) passed on review branch commit `70aafa8` on 2026-12-29. Windows Server 2022 and Ubuntu 24.04 each built the Debug application and passed 341 shared tests, 13 platform checks and 24 native review checks. Linux also passed the loopback SSH and tmux test.

- [x] Add [cross-provider folder transfer](dashboard.md#moving-files-between-workspaces), workspace selection for local provider copies and moves, per-item decisions and interruption receipts. Validate the trash root and archive destination. Check keyboard navigation, consent scope and unknown AI replies with synthetic fixtures.

- [x] Add [Jobs and job details subviews](dashboard.md#workspace-jobs), scoped cross-workspace history and segmented navigation across the catalog, sharing, synchronization, project invitations, networking, AI and Assistant settings.

- [x] Add remembered subviews for each Access tab and Notifications. Separate local credentials from cloud registrations and sending from receiving.

- [x] Sort drive roots by total size and filter member drives per project.
- [x] Show and sort [recursive folder sizes](dashboard.md#folder-sizes). Exercise paginated listings, hidden files, denied access and cancellation with synthetic fixtures.

- [x] Implement the [3.0.0 workspace structure](dashboard.md) and check shared navigation in the five Flutter target variants. Keep Jobs independent. Pin Access and Settings above the account identity and remember their tabs separately.
- [ ] Validate the [3.1.0 additions](../TODO.md#implementation-310) against the [3.0.0 baseline](../TODO.md#outstanding-coverage-at-300). Verify mobile and desktop file pickers, hardware accessibility and session recovery after termination. Extend synthetic coverage of sharing permissions, partial transfers and release races. See [current evidence](state.md).

- [x] Prepare like-for-like [renewals](chat.md) from approved history and current quotas. Verify provider labels, positive amounts, expiry boundaries, large-project limits and local draft review with fixtures.
- [ ] Expand grant term recognition if providers adopt alternative wording or structured eligibility rules. Keep the source guidance visible.

- [ ] Verify [automatic context sizing](chat.md) on memory-constrained physical phones and Windows and Linux hosts. Exercise manual overrides, recovery from allocation failure and the usage tooltip with long synthetic forms and assistive technology.

- [x] Implement [grant drafting context management](state.md) with provider selection, token budgets, device limits, clarification history and approval checks in 2.1.8.

- [ ] Check the Jobs workspace picker and all-workspace selection with VoiceOver and TalkBack on physical devices using fixture projects with long names.

- [ ] Check [chat navigation](chat.md) on physical devices with VoiceOver or TalkBack, long chat names, the software keyboard open and a large list. Verify platform secure storage across restarts with a fixture account. Check shared MCP expiry in the background and revocation of a linked desktop grant across open chats.

- [ ] Verify the expandable result fixture in the hosted macOS native job once a runner is available. Check screen reader labels, large text and touch devices with long workspace names, alert edits and multiple GPU ranks.

- [ ] Verify on-device Gemma memory, first response, cancellation and repeated tool use on physical phones. Test the lightweight choices on constrained devices and check saved model selection on upgrade.

- [ ] Make Android NDK installation resilient to incomplete SDK archives on hosted runners. The disposable emulator passed all 12 checks after prebuilding before startup. The independent 2.1.4 bundle job failed extracting the NDK and required a local build.

- [ ] Verify device notification delivery, suspension, cold starts, storage unit variants and permission revocation on disposable devices on all five platforms. Keep test credentials and workloads synthetic.
- [ ] Investigate historical attribution, richer GPU coverage and provider incident matching. Preserve explicit unknowns where the provider supplies no evidence.

- [ ] Investigate intermittent striped letters and icons on macOS. Reopening 2.1.2 cleared the issue on one Mac. Reproduce in a disposable session before changing the renderer.
- [ ] Follow up on [assistant fixture results](assistant-scenarios.md). Improve smaller-model scope reliability, exercise additional models, and compare claims against the actual MCP counts.

- [ ] 2.1.2 device checks — Verify appearance persistence through a cold start, job action wrapping, the time editor with a real phone keyboard, folder Back gestures and tmux credential focus on disposable clients. Use synthetic data.

- [ ] Recheck the [embedded tmux login](dashboard.md#embedded-ssh-on-all-five-platforms) and session restoration on disposable mobile devices with the updated relaunch fixture. Verify focus after choosing New session with the keyboard open.

- **2.3.0 local checkpoint** — Real hardware and native assistive technology remain unverified.

- **2.2.0 local checkpoint** — System availability, free-space reporting and inference still require device verification.

- **2.1.2 local checkpoint** — Only the fixture explicitly advertises shortening. No production reduction support was assumed.

- **2.1.1 local checkpoint** — Provider-specific upload and mount behavior remain unverified. Favorites and member shortcuts have fixture coverage. Device usability checks remain open.

- **2.1.0 local checkpoint** — Still verify native gestures, device storage, screen readers and suspension on devices.

- [x] **[2.1.2 job runtime changes](../TODO.md#212--job-runtime-changes)** — presets, custom durations, negative hours on supporting backends and MCP confirmation by default for both directions. Use fixtures only.

- [ ] Complete [device acceptance](../TODO.md#review-acceptance) for the five local checkpoints. Prioritize suspension during submissions, SSH reconnect, secure storage, accessibility, provider permissions and effective mount access. See [fixture evidence](state.md).

See [screen reviews and the in-app MCP chatbot](../TODO.md) for the UI sequence, UCloud AI project and token selection, compatible model endpoints and reviewed job actions.

- [x] Implement the [in-app assistant](chat.md), project-scoped inference setup, shared MCP permissions, reviewed and automatic job actions and resource requests.
- [ ] With authorization, verify actual inference catalog access, project balances, token issuance and revocation. Test secure storage and network policy on devices. Keep production writes and automatic actions disabled during read-only verification.
- [x] Add downloadable GGUF models through llama.cpp and the Apple system model to the [assistant](chat.md).
- [ ] Verify on-device download, cancellation, memory use, long tool results and model switching on phones. Confirm Private Cloud Compute entitlement before offering a signed build with that service. Evaluate Gemini Nano without raising the Android API 24 minimum and Windows system AI with Windows App SDK packaging.
- [ ] Exercise the assistant on Windows and Linux builds and real phones with synthetic services.

## P0 • Prove the Mac read path

- [x] Exercise the shared editor with 320-pixel and desktop fixtures, version changes, GPU filters, allocation estimates, unlisted drives, review edits, duplicate confirmation and uncertain outcomes.
- [ ] Verify billing estimates and availability against provider data in an authorized environment. Check larger accessibility sizes and mobile keyboards.
- [x] Verify folder selection, retry, pagination, draft cancellation, inherited access and atomic JSON edits using workspace fixtures.
- [ ] Verify file and directory listings across providers in an authorized environment, especially denied listings and empty drives.
- [x] Implement screens 7–16 following phone and desktop comparisons. Exercise saved choices, cancellation, session tabs, transfer review, workspace search, notification permissions and service refresh with fixtures.
- [ ] Check the revised layouts on physical phones with the keyboard open, large text and simulated transfers. Verify live services only with authorization.

- [x] Verify member permissions, duplicate invitations, review, cancellation and changed roles with synthetic accounts.
- [x] Check provider-specific resource amounts, duration presets and separate required and optional grant answers with fixtures.
- [ ] Review the optional profile information step in the web grant editor, new project applications and sent application history.

- [x] Verify allocation filters, balance states and confirmed grant submission for personal and project scopes with fixtures.
- [ ] Verify grant template availability and request acceptance with a separately authorized test environment.

- [x] Verify Jobs and Past filters, pagination, shared search, per-workspace history, settings preview and source revalidation using offline fixtures.

- [x] Check Overview navigation, job details, queue context, settings and incomplete data using fixtures at compact and desktop widths.

- [x] Check device token expiration presets, month ends, custom dates and cancellation with synthetic transfers.

- [x] Verify Agent Access setup, masked key, visibility reset, separate copy actions and confirmation with synthetic fixtures.

- [x] Verify embedded Return, Ctrl+J, Shift+Enter and one-shot modifier combinations with keyboard fixtures and check CR and LF in a local tmux control pane.
- [ ] Verify submission and multiline editing on physical mobile keyboards with an isolated CLI fixture.

- [x] Verify copy actions and synchronized condensed and expanded GPU plots with offline fixtures.
- [ ] Check whether reliable per-device GPU capacity is available separately from live usage before displaying a capacity denominator.

- [x] Verify dashboard scope, explicit launch destination and SSH and Web settings with local fixtures.
- [ ] Exercise the in-app and external browser choices against an isolated HTTPS fixture on all five clients, including window closure and returning to the job.

- [x] Verify device-level token saving defaults and changes across connections with fixture storage.
- [x] Verify [token sign-in](sign-in.md) with simulated scans, a long workspace list, partial restore and masked manual entry on the Mac test host.
- [ ] Check the redesigned sign-in and token receipt with the physical camera, screen reader and enlarged text on mobile devices. Verify native storage on each target.

- [x] Verify embedded tmux window creation, splits, pane selection, zoom and detach with an isolated server.
- [ ] Verify the tmux menu and prefix shortcuts with a physical phone keyboard against a disposable session.

- [x] Verify past job selection, editing and confirmation with synthetic job history on desktop and phone layouts.

- [ ] Verify animated RSA transfer between physical Mac, iPhone and Android cameras using a disposable key. Check camera-free transfer to and from Windows and Linux. Test partial scans, duplicate frames and re-pairing.

- [ ] Check external approval of 2612.23.3 for public and invited testers.

- [x] Verify processing, compliance and group distribution of 2612.23.3.

- [ ] Verify the Apple AES-CTR fallback on a physical iPhone after distribution. The server algorithm list was confirmed from a Mac handshake. No live login was attempted.
- [ ] Exercise both SSH QR camera directions with disposable keys on a physical Mac and iPhone. Check first-use permissions, pairing ID, fingerprint and interrupted transfers. Keep registration and provider checks fixture-only until separately authorized.

- [ ] Verify external approval of 2612.23.2 for public and invited testers.

- [x] Verify processing, export compliance, both internal groups testing and both external groups submitted for 2612.23.2.

- [ ] Verify multi-workspace transfer on physical devices with synthetic QR fixtures. Live provisioning requires separate authorization.

- [ ] Verify external approval of 2612.23.1 for public and invited testers.

- [x] Verify processing, compliance, all four group assignments and internal Testing status for 2612.23.1.

- [ ] Check physical QR scanning, denied camera permissions and manual fallback on iOS, Android and macOS with a synthetic token.

- [x] Verify external approval and availability of 2612.22.1 through the public link and email invitations.

- [x] Verify processing, export compliance and Testing status in both internal groups for 2612.22.1.

- [ ] Verify Edge workspace setup and notification delivery on a managed iPhone after granting and denying permission.

- [x] Cover Apple permission requests, silent restoration, denied access and live chart filtering with fixtures.

- [x] Rebuild Windows and Linux and publish the [five-platform preview](state.md) with verified checksums.

- [x] Use the reviewed iOS catalog in the GitHub preview workflow so the asset download cannot replace it.

- [x] After Apple approved 2612.21.2, assign 2612.21.3 to the email and public beta groups and verify the three invitations and public landing page.

- [x] Cover terminal selection and mode restoration, account isolation, job-specific tmux names, embedded login defaults and zoom changes with fixtures.
- [x] Verify embedded mode and custom tmux session restoration across launches in the iOS simulator.
- [ ] Verify saved terminal choices on physical iOS and Android devices and the three desktop platforms with isolated SSH endpoints.

- [x] Reproduce the Apple job stream upgrade failure locally. Cover reconnects, stop review and revocation, preference filtering and current SDU events with fixtures.
- [ ] Verify device alerts on all five systems with a synthetic Core2 publisher, including denied permissions and sleep recovery. Closed-app push is deferred.
- [ ] Confirm the signed client can follow a live job during a read-only session. Keep all stop tests synthetic.

- [x] Audit the Apple OS-only engine and test embedded Swift SSH and tmux on macOS and the iOS simulator with loopback fixtures.
- [ ] Verify signed Apple builds on physical devices, including URLSession login, job monitoring, password authentication and SSH reconnection after backgrounding.

- [x] Add [embedded SSH](dashboard.md) to all five platforms and verify desktop keyboard, zoom and launch arguments with fixtures.
- [ ] Verify desktop terminal launch and key storage with an isolated SSH fixture on clean Linux, Windows and macOS systems.

- [x] Verify embedded [mobile SSH](dashboard.md) gestures, minimum grid and tmux pane reconnection with fixtures.
- [ ] Verify keyboard, device secure storage, background interruption, external app routing and screen rotation on physical iOS and Android devices using an isolated fixture host.

- [x] Check [SSH terminal](dashboard.md) parsing, stale endpoints, simulated macOS fallback and local tmux reconnection offline.
- [x] Verify iTerm2 command URL construction, input rejection, clipboard behavior and standard Terminal fallback with fixtures.
- [ ] Verify the signed macOS app opens Terminal and iTerm2 with an isolated SSH fixture. In iTerm2 choose Run in New Window and check two tmux windows appear as tabs together without changing existing windows. With explicit authorization, check host verification and reattachment on a running job.

- [x] Verify dashboard aggregation, one-click job and project navigation, telemetry and saved MCP resumption on Mac.
- [ ] Diagnose intermittent session restoration failures. Manual retry succeeded on the dashboard release.

- [x] Observe an authenticated project dashboard after the Mac login retry.
- [ ] Verify opt-in login, quit, relaunch, production token renewal, cancellation and sign-out. Confirm no restoration after sign-out or with persistence disabled. Verify cleanup on success, cancellation and interruption. The external CLI service was rejected by production.
- [ ] Compare personal and two project dashboards with the portal. Verify pagination, member visibility, wallet units and stale-data handling after revoked access.
- [ ] Follow an existing job. Match rank, CPU, memory, GPU, logs, disconnect and reset against the portal. Open its web UI and check redirect validity.

- [x] Run the [MCP transport checks](agents.md) with local synthetic data.
- [x] Verify MCP project isolation, default selection and GPU queries with fixtures.
- [x] Compare live MCP reads and queue counts in two shared projects and verify denial for an unshared test ID.
- [ ] Investigate intermittent job and capacity read failures and compare counts against the portal.
- [x] Verify saved session restoration on relaunch.
- [ ] Test opt-in MCP Keychain restoration, sign-out pause, port conflict and deletion with an approved client. Compare drive labels, machine families and GPU choices against the live portal.
- [ ] On the new build compare an existing job’s IP, SSH port and app ports with the portal. Compare Terminal Ubuntu clone fields and provider options against the live Firefox form without submitting. Check visibility for a project member without public IP permissions.

- [ ] Compare native queue labels with the same product in the portal and verify visible counts with existing queued jobs. Investigate provider-supported global queue metrics if exposed.

- [x] Check the original name, hostname and SSH flag in clone review and both simulated submission attempts.
- [x] Distinguish network, TLS, timeout, malformed response and access errors during token verification without exposing private error details.
- [ ] Verify a Windows dashboard with an authorized account after checking guest connectivity.

## P1 • Validate writes with permission

- [ ] Use a designated test project and consenting account for invitation, role change and removal. Verify denial for ordinary members.
- [ ] Launch one approved low-cost job. Confirm exactly one job ID even after an ambiguous timeout. Verify POST /api/jobs against production only with approval. Add a graphical file picker, compatibility checks and cost preview.
- [x] Add bounded socket reconnect with backoff and cancellation tests.
- [ ] Add terminal-state history, grant, share, invite and news cards.

## P2 • Release

- [x] Verify isolated synthetic storage on macOS, iOS Simulator and the Android emulator.
- [x] Run all five native fixture suites, build preview packages and verify their archive digests. See [CI evidence](state.md).
- [ ] Install, upgrade and remove the Debian and Windows packages on clean systems.

- [x] Test the Android release APK locally on an arm64 emulator with synthetic input, offline job details, background resume and cold restart. See [API 36 results](state.md).

- [x] Verify the manual preview workflow on GitHub Actions for all five targets.
- [x] Add native sign-in bridges and the configurable system browser flow.
- [x] Add [platform token import](sign-in.md#existing-ucloud-platform-tokens) across all five targets and test workspace routing with fixtures.
- [ ] Verify Keychain persistence, replacement and sign-out on Apple devices. Test managed Edge, desktop browsers and physical Android with approved credentials. Verify revocation with a disposable token only after explicit approval.
- [ ] Verify whether UCloud offers a native authorization code grant and whether managed iOS Edge permits the callback. Test on a physical iPhone after registration. Keep the support message unsent pending user review.
- [ ] Verify WAYF, SSO, MFA and logout on each platform. Verify browser opt-in, workspace token saving defaults and persisted opt-out through an account switch and a full process restart on every platform.

- [ ] Confirm a supported browser callback with SDU. Add identity-provider failure recovery and lifecycle tests. Verify revocation and failed storage recovery.
- [ ] Test iOS and Android browser return and process suspension. Check every platform with screen readers, keyboard navigation and small viewports.
- [ ] Confirm ownership of app identifiers and artwork, verify distribution signing and notarization, then test on clean devices. See the [release checklist](release.md).
