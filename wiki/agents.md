---
type: Integration guide
title: Local agent access
description: Connect a local MCP client to approved workspaces with optional job details and locally approved job requests.
---
# Local agent access

All five clients provide [in-app chat](chat.md) through the MCP dispatcher. The desktop app also offers a local [Streamable HTTP](https://github.com/modelcontextprotocol/modelcontextprotocol/blob/main/docs/specification/2025-11-25/basic/transports.mdx) endpoint. Access defaults to off. Opening the app alone never grants access.

1. Choose a workspace. For evaluation use **Explore offline demo** and synthetic data.
2. Select **Access → Agent access → Permissions** and check **Workspaces**. Only the current workspace starts checked. Use **Select all** or **Clear all**, or search and change only matching workspaces. At least one must remain. Select **Connection → Duration**. Pick a preset from 15 minutes to 24 hours, custom minutes (1–525600), or **Until I turn it off**. The default is 24 hours. The assigned port appears under **Connection** when active. New access starts with all available permissions checked except stopping and cancelling jobs. Select **Job details and connections**, **Start and clone requests**, **Adjust runtime**, **Stop and cancel requests** and **Grant forms and submission** independently. Check the summary and choose **Enable access** only when ready to share with a trusted local client.
3. Use **Copy server URL** to set the client's Streamable HTTP URL. The eye next to the masked MCP key reveals or hides it. Leaving the app masks the key again. Copy actions keep the page open. Use **Copy MCP key** to enter a bearer secret in the client's protected credential field. The key goes on the system clipboard. Avoid clipboard history, chat, logs and plaintext config. Replace the clipboard contents after use.
4. Ask the client to list tools and call `ucloud_workspace` with an empty object. Check the workspace name, demo flag and timestamp before relying on results.
5. Open **Access → Agent access**, select **Stop access** and confirm to revoke. For paused access, review the saved workspaces and retry or confirm removal. Expired access no longer displays connection controls. Timed sharing also ends on sign-out or process exit. Re-enabling generates a fresh key.

On macOS, **Until I turn it off** stores one grant per account in Keychain, separate from the login session. It preserves the key, loopback port, permissions and workspace selection. Existing single-workspace grants stay limited to one. Dashboard changes leave the grant unchanged. Signing out pauses access. Login can resume sharing after workspace checks. A port conflict leaves sharing paused. Use **Stop access** to remove the grant even while paused. Request tickets are in memory only. Check Jobs before retrying after a restart. Demo and non-Mac sessions have no persistent storage.

Each client starts in the current workspace if shared, otherwise the first approved one. Send the Mcp-Session-Id header from initialize on subsequent calls. Selection is local to that session. Stateless clients can pass projectId on each data or launch call. Only IDs returned by ucloud_projects are accepted, including personal when shared. To change the set, stop and re-enable sharing.

| Tool | Result |
| --- | --- |
| ucloud_projects | Approved IDs and titles plus selectedProjectId |
| ucloud_select_project | Select projectId for this session |
| ucloud_workspace | Selected workspace, demo flag and timestamp |
| ucloud_machines | Usable compute products and per-node hardware |
| ucloud_machine_availability | Matching machines, reported capacity, total hardware and workspace queue counts |
| ucloud_jobs | One workspace with active job IDs, applications, states, creator usernames, ownership and counts |
| ucloud_all_jobs | List active job IDs, owners and applications across shared workspaces. Optional projectIds, mine and state (RUNNING or IN_QUEUE) filters. Empty matches are omitted. Failed reads mark the result incomplete. |
| ucloud_job_counts | No arguments. Running and queued counts per shared workspace and totals, including the signed-in user’s counts. Unknown ownership returns null. A failed workspace suppresses totals. |
| ucloud_allocations | Category, provider, usage, quota and unit |

For example, query ucloud_machine_availability for eight GPUs distributed across two nodes.

```json
{"gpuType":"B200","gpusPerNode":4,"nodes":2}
```

Optionally filter by provider or set mig to true to count slices. See [queue semantics](contracts.md). No matching product and unknown capacity are different results.

## Runtime adjustments

**Adjust runtime** enables `ucloud_extend_job` and `ucloud_shorten_job` for MCP and the Assistant. Both require review by default. Each has a separate waiver with a warning. Supply `jobId`, a unique `requestId`, integer `hours` and optional unsigned `minutes` from 0 to 59. For example, −1 hour and 30 minutes on the shortening tool removes 90 minutes. Zero hours is valid for a change of 1–59 minutes. Only the fixture currently advertises explicit reduction support. Poll `ucloud_request_status` for `expiresAt` in epoch milliseconds. Check the job after an unknown outcome and avoid resubmission.

## Confirmation settings

Access stays off until explicitly enabled. To grant read-only access, deselect all permissions that allow changes. Under **Require confirmation**, review is on separately for start, clone, stop or cancel, extension, shortening and resource submission. Removing a check requires a warning and explicit agreement. This authorizes immediate submission by any client using the grant, including linked chat. Persistent macOS grants store these exceptions. Earlier saved grants keep confirmations and have no grant submission permission. To change scope or permissions, stop the grant and enable a new one. The model cannot change confirmation settings through tool arguments. Selecting a project only changes the calling MCP session.

Automatic execution still uses the scoped forms and validation. Supply a machine for a new job. Duplicate launch conflicts stop the automatic request. Missing inputs or a changed grant template can prevent submission. Confirmed requests return a ticket with the job or application ID. Cancellation, failure and unknown outcomes are distinct. A turned-off confirmation can let a model act on a mistake or on untrusted tool data.

## Optional tools

**Grant forms and submission** adds `ucloud_grant_forms`, `ucloud_apply_for_resources` and `ucloud_request_status`. The catalog returns eligible grant givers and their template revision, questions and resources. Use one giver per request. Project applications recheck PI or administrator access before submission. Pass requestId, giverId, revision, months (1–24 starting this month), answers keyed by question index and positive amounts keyed by the exact resourceKey in the displayed unit. Use the same project for both calls. The default opens the editable application. On submission check applicationId. Unknown outcomes require checking sent applications before retrying.

**Job details and connections** adds job names to ucloud_jobs. Call ucloud_job_details with jobId for an active job's version, times, product, nodes, hardware, SSH endpoint and port, application ports, assigned IPs and firewall rules. A failed IP lookup is reported separately. Data reads use fresh requests in the targeted workspace independent of dashboard refresh. No raw job parameters, logs, project roster, session links or credentials are returned.

**Stop and cancel requests** enables `ucloud_stop_job` and `ucloud_request_status`. Existing grants default to stops disabled. To change one, stop access and create a new grant. Pass an exact active jobId and a fresh requestId. Include projectId to target a specific shared workspace. By default the app displays the workspace, ID, name, creator and state. **Decline** cancels a reviewed agent request. Confirmation rechecks the target and access before a single termination request. A changed state requires a fresh review. A submitted stop indicates acceptance, so check the job list for completion. Never automatically repeat an uncertain request.

**Start and clone requests** enables three tools. Return to the app dashboard and close the access dialog before requesting a review.

- ucloud_start_job requires requestId and application. Use an exact app ID and optionally version.
- ucloud_clone_job requires requestId and jobId from ucloud_jobs. The app reloads the source in the selected workspace and checks public IPs and links for availability before retaining them. Other exclusive bindings are omitted.
- ucloud_request_status takes requestId. Only submitted with a jobId establishes success. On outcome_unknown check Jobs before considering another request.

Both launch tools accept optional name, product, nodes, hours, minutes, ssh and parameters. Parameters map known input names to plain strings, booleans or numbers. File inputs take absolute UCloud paths and default to read only. Supplying hours or minutes replaces the duration. Never include secrets. For example, an offline demo request for ucloud_start_job could use the following arguments.

```json
{"requestId":"demo-1","application":"terminal-ubuntu","nodes":1,"hours":2,"product":{"provider":"ucloud","category":"uc","id":"uc-4"}}
```

With confirmations enabled the client opens one editable review at a time. Back cancels the draft. Confirming a job can spend allocation and write to shared files. Review scripts, mounts and parameters. The client checks access again before submission. Poll for completion with the original requestId. Repeating an identical request in this session returns its ticket. Reusing the ID with different arguments fails. Agent tools cannot administer members. A client may send returned metadata to its model provider.

This is a local integration for native clients accepting an explicit bearer credential. Browser-origin requests are denied. A remote hosted client cannot ordinarily reach the loopback address. Keep the listener private. A live read-only check of the earlier single-workspace build succeeded on 2026-12-18. No client registration is required.

## Verification

The dispatcher, field filtering, scope isolation, approval checks, cancellation, duplicate request IDs and consent UI were tested with fixtures. On 2026-12-18 the loopback smoke test passed. Run `dart tool/mcp_smoke.dart` in a socket-enabled test environment to exercise missing authorization, forbidden origins and authorized fixture reads and proposals. This test never needs a UCloud session.

Run `dart tool/mcp_projects_smoke.dart` for two independent sessions and denied workspace checks using synthetic data.

Run `python3 tool/check_mcp.py PORT --gpu B200 4 2` from the project root and paste the key at the hidden prompt. Optionally add `--project ID` to test another approved project. The checker connects only to IPv4 loopback, lists tools and prints counts from read tools. It never requests a launch or clone. Revoke exposed keys with **Stop access** before enabling a new key.
