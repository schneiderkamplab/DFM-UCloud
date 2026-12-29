# UCloud app roadmap

## Public release 3.0.0 · Drives, Resources, AI and web feature coverage

This is the next release after 2.1.8 on macOS, iOS, Windows, Linux and Android. The older 2.2.0 heading below was an implementation checkpoint shipped in 2.1.0. The public version was changed from 2.2.0 to 3.0.0. The table below describes the implemented navigation. Unchecked items include partial workflows and unverified acceptance criteria. Compare the available actions and outcomes for each role, including secondary menus and detail pages. Preserve what already works.

### Implementation status · 2026-12-29

- [x] Keep all-workspace Active and Past inside Jobs. Share the search and separate status filters. Group job details under Overview, Telemetry and Output. Add subviews for Applications, Shared, Synchronization, Members, Networking, AI and Assistant settings.
- [x] Add the shared workspace layout, horizontal content tabs and pinned Access and Settings destinations above the account identity. Preserve the existing phone navigation and the standalone Jobs destination.
- [x] Keep drive paths, recently visited folders, sorting, catalog queries, activity filters and usage periods separate per workspace during a session. Ignore stale folder responses. Keep token sign-in management separate from cloud token administration.
- [x] Add native file browsing, multi-selection, reviewed file actions, existing favorite lookup, incoming and outgoing shares, Syncthing device management and folder-to-job handoff. Reuse the job picker's scoped reader and upload protocol.
- [x] Add resource inventories and creation, reviewed release with a dependency recheck, project group access, historical usage, grant history, application categories, repositories and stacks.
- [x] Add workspace model discovery, a separate UCX conversation client, model controls and an Assistant shortcut. Keep local history and MCP permissions separate from the workspace chat service.
- [x] Exercise navigation, pagination, review cancellation, late responses, usage, AI and resource release with [synthetic fixtures](test/workspace_300_test.dart). See [verification](wiki/state.md) for what was built.

### Outstanding coverage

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

Source inventory — sibling UCloud checkout `74a8a8aab2`, under `frontend-web/webclient/app`. Start with `Core.tsx`, `Routes.ts`, `ui-components/Sidebar.tsx` and each feature router. This is a source comparison, not confirmation of the deployed feature flags.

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
