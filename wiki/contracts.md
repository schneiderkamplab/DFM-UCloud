---
type: Integration reference
title: Integration notes
description: Source references and protocol boundaries.
---
# Integration notes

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
