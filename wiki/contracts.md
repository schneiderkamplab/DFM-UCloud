---
type: Integration reference
title: Integration notes
description: Source references and protocol boundaries.
---
# Integration notes

## Storage measurement times

The provider integration in `im2/pkg/integrations/k8s/filesystem/metadata_visualization.go` attaches the requested root’s aggregate observation time to `files/visualize` as `lastUpdatedAt` in epoch milliseconds. Match one exact directory path and its recursive size. For truncated breakdowns require the listing to corroborate that size. Skip indexing, missing, future, equal and older timestamps. Never infer a descendant’s observation time from an ancestor, or use listing fetch time or `modifiedAt`. Only check visible saved estimates with indexed totals automatically, one at a time. Wallet usage remains independent.

## Interactive renewals

For the [renewal wizard](guides.md#prepare-a-renewal), match approved outgoing applications by workspace and application ID. In wallet allocation groups, use each allocation’s `grantedIn` to identify its originating application. Keep separate periods selectable even within one provider and product. Convert with the category accounting scale. Aggregate only selected amounts when preparing the form. Workspace quota is context and can include unrelated awards. Distinguish previous requests from linked credits and require opt-in for unlinked amounts. The interactive date choice is independent of the assistant’s automatic expiry checks. Opening a draft does not submit a request.

## Local 3.1.0 review

The [ordinary-user ledger](../REVIEW-3.1.md) uses upstream 490faeb63f. Fixture evidence covers local behavior only. Read-only retries must never resubmit a grant revision, job or provider prompt. Leave-share uses the same removal contract as upstream core2 ShareReject. Re-read the approved share and match the recipient, owner, source, target and active workspace first. Individual trash deletion requires a drive trash marker and a fresh check of the reviewed item and write access. These checks cannot eliminate changes between read and write.

Resource creation in the job editor is independent of launch. Retain the returned ID in the open draft and never copy receipts into job parameters. A missing receipt is an unknown outcome. Recheck the target list and do not replay the same quote. Cancelling launch cannot delete independently created resources.

Read the list of strings from `features/retrieveEnabled` in the active scope. Check `custom-applications` before authoring and again before committing changes. An unavailable flag lookup cannot authorize a private write. When `usage-v2` is absent, offer legacy reports. A failed overview does not rule out a working legacy endpoint.

For interactive forms the provider receives a node ID, bound path and value on model input. The reviewed row buttons can include a separate event value. Do not treat a repeated input with the same node ID and relative path as uniquely addressed. Validation must remain active inside collapsed sections.

A lost connection to a form invalidates the previous review. Reconnect starts a new UCX channel, resets support information and never repeats an action. Compatible text, numeric and switch edits stay in the route's memory. Restore one field after comparing the provider's new value and rechecking field ID, bound path, label, type, range, enablement, account and revision. Never offer credentials, handoff data, resource selections or code for recovery. An unacknowledged submit requires separate confirmation to reopen. It carries no recoverable edits.

**UCX at upstream 490faeb63f.** The [web codec](https://github.com/SDU-eScience/UCloud/blob/490faeb63faaa2da519df168fa3206895dc00d12/frontend-web/webclient/app/UCX/protocol.ts) and [provider codec](https://github.com/SDU-eScience/UCloud/blob/490faeb63faaa2da519df168fa3206895dc00d12/provider-integration/shared/pkg/ucx/00_module.go) prefix UTF-8 strings with unsigned variable-length byte counts. Binary fields, child counts and collection sizes use four-byte big-endian lengths. The 17-byte frame header contains the opcode and two signed 64-bit sequence numbers. This framing is shared by chat, forms, stack controls and sync. The [paired replay](../tool/upstream_review/replay.mjs) verifies both directions with the official TypeScript codec, including a long Unicode string. Earlier fixed-length fixtures were internally consistent but incompatible with this upstream revision. The deployed revision has not been probed.

Workspace AI uses the selected provider’s UCX channel. Upload requests and acknowledgments are correlated. Internet decisions belong to the requesting thread and do not enable MCP tools. A disconnected prompt may have reached the provider. Restore text for review without silently resending or attaching files. Provider-managed job forms use the separate authenticated application UCX channel at `hpc/apps/ucx/connect`. The client sends the application hello before waiting for acceptance. Keep the inference handshake separate. Confirm provider switches and actions against the current form revision. Unsupported controls block submission. Never replay a disconnected action or substitute the standard launch payload.

The [Playground handler](https://github.com/SDU-eScience/UCloud/blob/490faeb63faaa2da519df168fa3206895dc00d12/provider-integration/im2/pkg/integrations/k8s/inference/playground.go) persists internet decisions by thread. A site is the reason for the prompt, not the scope of consent. The client can send a negative decision for the current thread. The protocol provides no independent receipt for enforcement or recall of an earlier request. A stale permission widget cannot answer a replacement request. Unsupported message parts retain their position and cannot contribute downloads or handoff text.

**Unsent media.** The upstream [attachment store](https://github.com/SDU-eScience/UCloud/blob/490faeb63faaa2da519df168fa3206895dc00d12/provider-integration/im2/pkg/integrations/k8s/inference/attachments.go) expires stale files after an hour and removes the converted copy together with the original. Check local storage before creating an upload. Secure storage holds only the unsent attachment reference and timestamp under a key scoped to account, project, provider and authority. Register the receipt before appending bytes. Remove it before transmitting a message so uncertain delivery can never trigger cleanup of sent media. A terminated process between remote creation and the ID reply can leave an empty file for provider expiry. A termination after receipt removal but before transmission can also leave an orphan. Neither situation is safe to retry automatically. Restored cleanup needs review and cancellation leaves references untouched. Converted documents use the extracted text. The client requests removal of the temporary source after downloading its Markdown.

Gallery and transcript downloads require an HTTPS URL under the active provider’s inference API. A gallery edit reuses the loaded bytes and checks the originating conversation and image before upload. A speaker or timestamp request checks the source, model and capability again after confirmation.

Stack access uses the project-scoped stack API. Stack responses may omit an owner. Check the stack ID, type, machine project, resource dependencies, admin permission and current group identity before changing the ACL. The web permission called Use represents READ and EDIT together. In provider forms a relative binding beginning with ./ reads the current list row. Review a row action and send the bound value only while the same form revision remains active.

Service access requests use one provider and permission context. Retrieve options again after review. Before showing the one-time copy control, compare the account, workspace, service provider, label, expiry and exact set of actions with the receipt. A mismatch may still mean an access grant exists. Never silently retry.

For outgoing grant comments, compare the account, workspace, application revision, comment ID, text and author again before requesting removal. Only the current author's comment can be removed here. Use \`grants/v2/deleteComment\` with \`applicationId\` and \`commentId\`. Do not retry an uncertain removal automatically.

The background task view consumes TASK messages for the signed-in user and matching workspace. Recheck the latest stream and task state before a control request. Links from completed tasks accept a numeric job or a validated catalog application reference. These messages are separate from the notification filter.

Usage comparisons must match product, provider, accounting units and period length. A provider quota drop does not by itself identify a grant. Recheck the relevant wallet before preparing a renewal. Keep a pending new-project application in the creator’s personal scope until the project exists. Compare revision numbers supplied by the service, which may have gaps.

Live synchronization uses `hpc/apps/ucx/connectJob` for the verified personal Syncthing job. Keep this channel separate from interactive application creation. Check the home drive, job ID, owner, provider and product before requesting status. Reject unknown snapshot schemas. Only enable rescan for a current folder and server, rechecking after confirmation. A successful send is not confirmation of a completed scan. Reconnect starts a new stream without replaying actions.

Resource review uses the product returned by the selected workspace. Fetch support and pricing again before creation. If identity, capability or pricing changes, stop and require a new review. The rate is a unit estimate and does not guarantee a final charge. Cross-workspace file operations check access from both sides, preserve the reviewed conflict policy and stop on the first failure.

**Provider transfer.** The pinned [file API](https://github.com/SDU-eScience/UCloud/blob/490faeb63faaa2da519df168fa3206895dc00d12/provider-integration/shared/pkg/orchestrators/files.go) defines a separate `files/transfer` operation. Send one folder pair as `sourcePath` and `destinationPath` in the source workspace. An empty successful receipt acknowledges the request only. Check both workspaces, source visibility, destination write access and distinct provider IDs. A collision stops transfer of that folder. There is no overwrite flag or implied deletion. Check Background tasks for progress.

For same-provider copy and move, re-read permissions, size, type and change time. Check hidden names and every destination page. Request `RENAME` for keep-both. Only offer `REPLACE` for an explicitly reviewed writable file with a known provider, size and timestamp. Never replace on restore. Revalidation reduces the race window but cannot guarantee atomic create-if-absent. The [Slurm move implementation](https://github.com/SDU-eScience/UCloud/blob/490faeb63faaa2da519df168fa3206895dc00d12/provider-integration/im2/pkg/integrations/slurm/files.go) can fall through to a filesystem rename. Verify the drive trash root, icon, type, support and permissions before permanent deletion or emptying.

Upload recovery stores pending names, sizes, checksums and the destination under the account and workspace. Keep provider cursors and upload credentials in memory only. Recheck destination access and file checksums before resuming. After restart request the files again and refuse collisions. Do not equate loss of an acknowledgment with a failed write.

**Interrupted files.** Verify destination streams a temporary copy through the authenticated download path. Check size and change time before and after the read and compare SHA-256 with the pending local manifest. A match clears that local entry only. Reject changed metadata, mismatched contents, a switched account or cancellation. The check cannot prevent another writer changing the file afterwards.

**Public IP creation.** The pinned upstream public IP specification accepts firewall.openPorts at creation. The orchestrator validates the entries before provisioning. Send the reviewed TCP and UDP ranges with the IP when the product advertises firewall support. The Kubernetes capacity fixture has ONCE frequency and one IP per reservation. A separate hypothetical product with a 1.5-credit daily rate produced 2,160 credits/day in the browser fixture. The web calculation multiplies by 1,440 minutes. The native quote uses the declared accounting interval. The pinned provider implementation maps daily payment to PERIODIC_DAY in im2/pkg/integrations/k8s/shared/products.go. AccountingFrequency.ToSeconds in shared/pkg/accounting/products.go returns 86,400 for that interval. A per-day quote therefore covers one interval. The browser multiplier would cover 1,440 daily intervals. No real tariff or bill was checked.

## Workspace services in 3.0.0

The read-only reference is the sibling UCloud checkout at `74a8a8aab2`. Resource calls follow the definitions in `provider-integration/shared/pkg/orchestrators`. Project groups and invitations follow `foundation/projects.go`. Separate bulk DELETE requests from retriable reads. Verify the current workspace at confirmation and fetch current dependencies before releasing a resource. File operations use absolute drive paths, reject conflicts by default and do not replay uncertain writes.

The inference API uses `jobs/inference/retrieveModels`, `retrievePlaygroundThreads` and `openPlayground`. The workspace chat client implements the binary UCX model and event subset used by `Inference/Playground.tsx`. Apple platforms use URLSession. The client reads model fields and ignores the remote layout. Keep credentials and message bodies out of logs. Streaming preferences and active streams have different fields. Merge in-progress messages only for the current thread. The protocol fixture validates framing and model updates without contacting a provider.

## Assistant and grants

The in-app renewal tool requires application draft permission, an explicit shared workspace and an eligible role. It reads approved outgoing history and accounting/v2/browseWallets. The current grant giver response can repeat the ID in the title field. Use the description for the visible label and preserve the ID for matching. Convert active quotas with the category accounting scale, exclude free and zero resources and require matching provider, category, units and a common expiry. The app handles UTC midnight boundaries and inclusive end dates. The draft tool ignores numeric zero placeholders and rejects negative or empty requests. The submission contract is unchanged.

The grant eligibility response contains all eligible forms. For a new application, Assistant selects a single eligible provider locally before reading history and sends only the chosen form to the model. The draft must match the reviewed project, provider and revision. Assistant drafting reads outgoing applications through GET grants/v2/browse with SHOW_ALL, includeOutgoingApplications=true and includeIngoingApplications=false. Restrict results to the chosen recipient, accepting newProject only when its assigned projectId matches. Follow up to five pages, using up to three applications and 6,000 characters of text from their current revisions. Exclude comments and old revisions. See the sibling UCloud grants.go and web Grants/index.ts.

Source baseline is `../ucloud-api/ucloud` at `1126a433bd`. Verify production separately. The [UCloud login guide](https://docs.cloud.sdu.dk/guide/login.html) describes WAYF. The user completes institutional SSO and any authenticator prompt. Google account federation is not assumed.

| Feature | Local source and behavior |
| --- | --- |
| Folder browser | The reference Files/FileSelectorSidebar.tsx lists files in the active project. GET files/browse with path, itemsPerPage and next returns full path IDs and status.type. Show immediate DIRECTORY children, plus FILE for file inputs. Selecting a path edits only the draft. |
| Grants | UCloud frontend Grants/Editor.tsx and shared accounting/grants.go. POST grants/v2/retrieveGrantGivers reads eligibility for PersonalWorkspace or ExistingProject. POST grants/v2/submitRevision creates a new application only after review. Use lower camel case recipient types, structured answer forms with template revision numbers, per-giver raw amounts, inclusive UTC dates and project-scoped credentials. Never automatically repeat a submission. |
| Login | `ucloud-cli/pkg/weblogin/session.go` validates a renewable session with POST /auth/refresh. macOS 14+ uses a per-attempt disk-backed WebKit store. Cleanup is asynchronous on completion or cancellation and retried on next launch. Earlier versions use ephemeral storage. Only the matching UCloud HTTP-only secure refresh cookie is passed to Dart. With explicit opt-in, the [device credential store](release.md) stores the refresh credential for automatic renewal on restart. Sign-out or rejected renewal clears the saved login. Failed restoration offers retry or removal. |
| External browser | `frontend-web/webclient/app/Login/ExternalLogin.tsx` uses localhost port 59421 and /auth. Production rejected this service on 2026-12-17. The app no longer exposes this flow or opens a login listener. |
| REST | Under `provider-integration/shared/pkg`, see rpc/00_module.go, foundation/projects.go, accounting and orchestrators. Use /api, Bearer access token, Project header for project scope and next cursors. Bulk writes use items and return responses. |
| Resources | projects/v2, accounting/v2/browseWallets, products/v2, hpc/apps/search and jobs. Project invites, changeRole and deleteMember need project context. |
| Monitoring | `frontend-web/webclient/app/Applications/Jobs/View.tsx` subscribes to jobs.follow on /api/jobs. JobViz/StreamProcessor.ts consumes utilization-data and utilization-data-reset. Queue utilization alone cannot establish job resource use. |
| Charts | `provider-integration/im2/pkg/ucmetrics/cli.go` uses milliseconds, CPU percent, memory bytes, two network pairs and GPU utilization/memory pairs. The exported CSV adds limit fields absent in live rows. Separate ranks and cap retained history. |
| Browser | POST jobs/interactiveSession with id, rank and WEB. Validate the returned job and HTTPS redirectClientTo. Open in the selected browser or copy only after explicit clipboard confirmation. Never log or persist the link. |

## Stops, system alerts and service events

- Check `jobs/retrieve` in the intended workspace and verify owner project, job ID and active state. After approval, repeat the checks. The Core2 JobsTerminate operation accepts POST `/api/jobs/terminate` with a single ID in items. Require a single empty result in responses. An ambiguous outcome must not trigger a replay.
- Follow `core2/pkg/foundation/task_stream.go` and `Services/TaskAndNotificationStream.ts`. After the core2 handshake on `/api/tasks`, send READY and accept only NOTIFICATION messages. Read `/api/mail/retrieveEmailSettings` for account preferences. Ignore unknown types, duplicate IDs and missing flags. The notification service has its own upstream filters. No settings or read receipts are written.
- Darwin exposes the HTTP upgrade scheme on WebSocket tasks. Accept the matching secure upgrade only at the original destination. Redirects remain disabled. The public status page uses a separate request to the exact HTTPS root of status.cloud.sdu.dk with no credentials. Display only Ongoing and Upcoming sections under the events container.

## Job networking and reuse

- Past uses workspace-scoped GET jobs/browse in pages of 50. The API accepts one filterState, so retain server ordering and select SUCCESS, FAILURE and EXPIRED locally following JobState.IsFinal in shared/pkg/orchestrators/jobs.go. Fetch the full source with jobs/retrieve on selection. Require matching ID, workspace and terminal status before building the editable draft.

- Read jobs with includeApplication and includeUpdates. Use resolvedApplication.invocation.web.port and vnc.port plus rank-specific Target updates. Parse the provider SSH status and legacy SSH Access messages as text. Never execute them. An SSH command without a port shows 22 as a default. Accept one host, an optional username via user@host or -l and an optional -p port in the range 1–65535. Reject other options and remote commands. Build a fresh OpenSSH invocation from validated fields with agent and X11 forwarding disabled. The launcher receives no UCloud credentials. Embedded SSH uses a separate connection and pins the verified host key by host and port. The control client decodes tmux output separately from command replies, selects numeric pane IDs from the attached session and encodes keyboard input as hex bytes. No provider text is interpreted as a shell command.
- In the same workspace page through networkips/browse. Join status.boundTo to job IDs. Use status.ipAddress and specification.firewall.openPorts. A gateway address, a firewall rule and a listening application are separate facts. The details view uses the dashboard IP snapshot and consumes subsequent target and SSH updates.
- Lookup by ID uses hpc/apps/byNameAndVersion with appName and optional appVersion, following ucloud-cli/pkg/command/job.go. Catalog text search is the fallback for unversioned terms.
- Clone reads jobs/retrieve with includeParameters. Use the original name without adding a suffix and preserve a nonblank hostname. Read sshEnabled from the specification even when false. Use the exported request only for missing values and default SSH to off if neither source provides it. An SSH endpoint update is independent of the requested flag. Preserve app version and match product by provider, category and ID. Filter exclusive bindings. Only a separate confirmation submits a new job. Review mounts because the clone may share writable paths with its source.

- Follow frontend-web/webclient/app/UCloud/index.ts and Applications/Jobs/Create.tsx. Submit a bulk POST to /api/jobs without a trailing slash. On HTTP 409, require a second confirmation before sending allowDuplicateJob. Never automatically retry a timeout.
- Combine invocation.parameters with POST jobs/requestDynamicParameters for the selected provider. Enumerations use text values. File and directory inputs use file values. Keep changed mounts in the draft until review.

## Availability and workspace queue

GET jobs/retrieveProducts with providers, following Products/Selector.tsx. Match provider, category and product name. Show support.queueStatus and maintenance, preserve unknowns and refresh the open picker every minute. The Kubernetes implementation in provider-integration/im2/pkg/integrations/k8s/monitoring.go tests one and two replicas. It gives no exact free count or guaranteed start time.

Page jobs/browse with filterState=IN_QUEUE in the active workspace. Deduplicate IDs, exclude the current job and show exact product matches, equal replica counts and strictly earlier createdAt times. The scheduler in scheduler.go considers age, size and possible backfill. These counts cannot establish global rank.

The [MCP availability query](agents.md) has no reference job. For each matching product, queuedSameProduct counts visible queued jobs in the approved target workspace and queuedSameProductAndNodes restricts that count to the requested replicas. A failed queue fetch yields null. Provider status is independent of queue depth. Job and IP reads check owner.project against the target scope before returning data.

## Drive and machine selection

Browse files/collections/browse with project scope. Drive specification.title is a display label. Preserve the ID as the first component of the submitted UCloud path. Group products by provider, category, GPU model and MIG mode. The GPU count and exact product select a catalog entry. Replicas specify node count.

## Institutional login across platforms

The checked UCloud source at `1126a433bd` defines only `ucloud-cli` in `frontend-web/webclient/app/Login/ExternalLogin.tsx`. Its lookup requires an enabled feature. In `Features/index.ts`, both flag settings for that feature use `allDevEnvironments`, which excludes production. This explains the observed Unknown service response. The development callback places a refresh token in a URL. Do not copy that mechanism into a public client.

Ask [SDU eScience support](https://docs.cloud.sdu.dk/help/troubleshooting.html) whether cloud.sdu.dk supports registering public clients with authorization code and PKCE for UCloud API access. Request the authorization and token endpoints, permitted redirects, scopes, refresh and revocation behavior, and a test environment. Check whether a device authorization grant is available if browser redirects cannot be supported. No production authorization-code endpoint has been confirmed.

Follow [RFC 8252](https://www.rfc-editor.org/rfc/rfc8252) if supported. Use the system browser for WAYF and the institution's existing MFA. Bind a random state and PKCE S256 challenge to each attempt. The [implementation and support draft](sign-in.md) propose a mobile scheme pending operator approval and a loopback listener bound to an IP literal on desktop. Prefer verified HTTPS app links when available. Redeem the single-use code in the client. Never embed a shared client secret. Keep access tokens in memory and persist refresh credentials only with opt-in using the operating system's credential store. Test cancellation, wrong state, replay, renewal, revocation and account switching on each platform.


## Device provisioning

Upstream [token creation](https://github.com/SDU-eScience/UCloud/blob/490faeb63faaa2da519df168fa3206895dc00d12/core2/pkg/orchestrator/api_tokens.go#L76-L199) accepts one specification per POST to `/api/tokens`. Only a browser-authenticated user can initiate creation in this app. Use a project header for project workspaces and omit it for personal. Pass a null provider, empty requested permissions and expiry in Unix milliseconds. Check owner, context, resource ID, label, expiry and provider before including the response. Never replay a failed creation. Verify every received token separately with UCloud before committing the set locally.

Multi-workspace codes use a DFMU1 prefix, colon and padded URL-safe Base64 of a count byte followed by fixed 40-byte records (eight-byte big-endian positive resource ID and 32 credential bytes). Single tokens retain the original text encoding. Encoding offers no confidentiality. Never send these values to analytics or error reports.

## SSH identities

The shared orchestrator’s `ssh.go` defines bulk creation at POST `/api/ssh`. Each item carries a title and an OpenSSH public key. The returned ID is a string. The owner is the signed-in user. `core2/pkg/orchestrator/ssh.go` uses the active project when identifying providers to notify. Cancellation and local Keychain operations do not invoke this endpoint. Registration failures can be ambiguous, so check the portal before retrying.

In the IM2 provider sources, `k8s/containers/ssh_keys.go` writes authorized keys during initialization. KubeVirt has a key-upload listener and Slurm updates authorized keys. Propagation to running systems depends on provider configuration.

The visible DFM-SSH-PAIR-2 format requires a 1.0.6 receiver. Reject older codes before releasing a key. Apple clients use CryptoKit and the other clients use the cryptography package for ephemeral X25519 agreement, HKDF-SHA256 with both public keys and an SSH-specific version label, and AES-GCM. Desktop clients can send a selected file. All clients can send saved keys after confirmation. The clipboard fallback transports the public pairing request and encrypted response. The receiver consumes its temporary key on the first opening attempt and rejects expired transfers after three minutes. The pairing ID and source fingerprint require user comparison. No pairing service is involved.

Since 1.0.5, large encrypted boxes cycle through 512-character chunks every 650 ms. A truncated SHA-256 transfer identifier, frame count and one-based index support out-of-order assembly and duplicate suppression. Only a complete box with a matching digest reaches authenticated decryption. Frame metadata is untrusted. The client preserves the single-code format for small transfers and bounds key text at 8 KiB.

The pinned NIOSSH extension signs the session-bound client authentication request with RSA-SHA2-512. The public blob retains the OpenSSH ssh-rsa encoding. This adds no SHA-1 fallback and does not change server host authentication.

## Chat inference

The sibling UCloud source under frontend-web/webclient/app/Inference/api.ts and ConfiguringTools.tsx defines GET jobs/inference/models with providerId, the server base URL, TextGeneration capabilities and chatSettings.disableTools. Match the INFERENCE wallet provider in accounting/v2/browseWallets. The provider may still reject an exhausted or locked wallet.

The inference API token provider in provider-integration/im2/pkg/integrations/k8s/inference/api_tokens.go uses project context and the single inference/use permission. Browser-authenticated creation uses POST tokens in the chosen project. Verify owner, workspace, provider, expiry, requested permission and returned server before storing. Use status.token only at the selected model endpoint. A model configuration is separate from the UCloud session and any MCP grant.

The [assistant](chat.md) uses GET models for optional discovery and POST chat/completions with non-streaming function calls. Model requests use a separate client. On Apple the model method allows only these suffixes, HTTP loopback or HTTPS, and model headers. Other UCloud requests retain the origin allowlist. Redirects are disabled. The in-process chat adapts MCP input schemas and uses the same scoped dispatcher and request tickets. Local tests use synthetic jobs and a loopback model. Production inference and issuance have not been tested.

## Device inference

The [assistant](chat.md) requests one completion at a time. In-process llama.cpp uses the GGUF chat template and typed tool parameters. The Apple system provider returns a guided choice of function, JSON arguments or answer. Both return to the same MCP session dispatcher. Only parsed tool calls enter validation. Provider text never runs as commands. The per-request workspace schema lists approved IDs and a sole optional workspace is implicit in the llama.cpp template. The host enforces original numeric bounds and confirmations.

Hugging Face model lookup uses public repository metadata with file sizes and LFS SHA-256 digests. Resolve at the returned revision and verify the single GGUF before installing it by digest. No provider credentials are included. Apple uses an ephemeral system download task with redirects confined to HTTPS Hugging Face hosts. The llama.cpp runtime is separate from the Flutter networking engine. No custom PrefixLM patch is required.

## Adjust time

At sibling revision `74a8a8aab2`, core2 JobsExtendBulk requires edit permission and the application backend's extension support. Retrieve the job with application, product and support included, then check owner project, state, expiry and permissions before review and submission. POST `jobs/extend` with one jobId and requestedTime delta, then retrieve again. Acknowledgement alone does not establish a new expiry.

The source does not establish a production shortening contract. The synthetic backend explicitly advertises timeReduction and uses signed hour and minute components. Neither a provider name nor timeExtension enables reductions on its own. Optional minute limits in fixtures are not claims about a deployed provider.
