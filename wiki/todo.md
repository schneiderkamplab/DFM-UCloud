---
type: Backlog
title: TODOs
description: Ordered work and acceptance checks.
---
# TODOs

## P0 • Prove the Mac read path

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
- [ ] Verify WAYF, SSO, MFA and logout on each platform. Verify opt-in storage and account switching through a full process restart on every platform.

- [ ] Confirm a supported browser callback with SDU. Add identity-provider failure recovery and lifecycle tests. Verify revocation and failed storage recovery.
- [ ] Test iOS and Android browser return and process suspension. Check every platform with screen readers, keyboard navigation and small viewports.
- [ ] Confirm ownership of app identifiers and artwork, verify distribution signing and notarization, then test on clean devices. See the [release checklist](release.md).
