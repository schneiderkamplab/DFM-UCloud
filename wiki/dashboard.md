---
type: User guide
title: Dashboard and workspace navigation
description: Find current jobs, inspect resource use and open the correct workspace.
---
# Dashboard and workspace navigation

Use **Account → Appearance** or the appearance icon on the sign-in screen. **Automatic** follows the system. **Always light** and **Always dark** override it on this device. The setting persists across sign-outs.

Use the workspace name in the sidebar or navigation drawer to search by name or project ID. The current workspace appears first. From Dashboard, choosing a workspace opens its Overview. Inside a workspace the app keeps the current tab when available. Job and grant editors stay in their own workspace while open.

**Tools and access** groups device and security controls. The pinned **Account** row shows the signed-in user and opens workspace role details, token management where available, and sign-out. Signing out leaves local SSH keys and running jobs alone.

Dashboard opens after sign-in. It combines your personal workspace and accessible projects. Agent access has its own [explicit workspace selection](agents.md).

- Use **All workspaces** to narrow the dashboard without switching the sidebar workspace. The list icon opens the workspace directory, including projects with no active jobs.
- Choose **Running**, **Queued** or **All**. Counts reflect the scope, **Mine** and search. Search by job name, ID, app, machine, project, owner or public IP. The density button switches between compact and expanded rows.
- Select a job to open it in its own project. Back retains the filters. Expand the row for technical details and a link to the workspace.
- Select an allocation warning to inspect balances at or above 90% usage. An incomplete check is shown separately.
- **Start app** on the dashboard asks where to run the job before opening setup. Inside a workspace it uses that workspace. Review does not submit a job.

## Working with jobs

Use **Details** for the full job view or **Addresses** for connection information. **All jobs** on Overview opens the unfiltered active list. Active and Past keep independent searches. In Past, select an outcome or enter a search term to enable **Search all older jobs**.

Choose **Adjust time** on a running job. Compare the current expiry and proposed expiry in local time. Choose **Extend** or, when supported, **Shorten**. Select a preset or enter positive hours and minutes in **Custom**. Review the resource change before confirming. **Edit** returns to the same selection. If the response is lost, **Check job** rereads the job without sending another adjustment.

In the folder browser, Back goes up a directory. The close button cancels browsing. If a later page fails, retry it or select the directory already open. **Discard unsaved changes** preserves the last saved draft. **Delete saved draft** removes it from this device. If a submission is unconfirmed, check Jobs before using the saved settings again. A delayed submission can still appear.
- Running rows offer **SSH** and **Web** when the job advertises the respective connection. Both open the same settings as job details. Opening settings does not start a connection.
- **Web** lets you choose the in-app or default browser and, when available, an interface and rank. Choosing **Open** requests a fresh session and launches the browser. The default browser is initially selected. Successful opens remember the browser and interface for this account and job on this device. Session links are never saved in preferences. Windows supports one in-app browser window at a time.

## Workspace Overview

The workspace strip shows the last update or an incomplete check. Overview shows up to five active jobs. Choose the name or **Details ›** to open a job. **Addresses** expands copy controls for a running job. **Queue info** compares visible requests in this workspace without predicting queue position. **Clone** opens the editable configuration. Choose **All jobs ›** for the full list or **View past jobs & rerun** to go straight to history.

The three allocations with the highest usage fractions appear beside jobs on wide windows and below them on narrow screens. Remaining amounts are quota minus recorded usage in the provider’s units. Actual availability can differ. Usage at or above 90% is highlighted. **View all ›** opens Allocations.

## Project members

Choose a project and open **Members**. The project card explains your role. The list shows the principal investigator first, then admins and members. Search by username or role. The counts reflect the search. **All** includes the principal investigator.

In a project where you are PI or admin, choose **Invite member**, enter a UCloud username and review the recipient and project before sending. **Manage** lets you review a role change or remove someone from the project. Each change requires its own confirmation. You cannot change your own role or the principal investigator’s access here.

## Allocations and grant applications

Overview and Allocations use the same cards. Search by resource or provider and use **All**, **Near limit** (at least 90% used) or **Unknown** (missing quota or usage). A missing percentage has no progress bar. At-limit and over-limit amounts appear in red.

Open **Allocations → Apply for resources** in a personal workspace or an existing project where you are PI or admin. Choose 1, 3, 6, 12 or 24 months from the start of the current UTC month, or choose custom dates. The default is three months. Select one or more grant givers. Enter amounts under the relevant providers for the entire period, including at least one resource per selected giver. Leave unused amounts blank. Collapsing a provider preserves its entries.

Complete the questions listed for each selected grant giver. Optional questions are labelled. The footer shows how many resources and outstanding required answers you have. Review takes you to the first missing answer. Drafts are held only while the screen is open.

**Review application** shows the account, workspace, dates, requested resources and answers. Use **Back to edit** or **Submit application**. Submission requests a grant and approval is separate. If the result is unconfirmed, check sent applications before repeating. The offline demo simulates submission. Creating a new project or editing existing applications is outside this flow.

## Job details

Open **Connection details** beneath SSH and Web. Use the copy icon beside the SSH endpoint, complete SSH command, individual public IP, app ports or firewall rules. The command uses the validated address and port and starts a plain SSH connection when run. Copying does not run it.

The **Web address** icon opens a confirmation dialog. Choose the interface and rank if needed. **Create and copy** requests a fresh private session and copies the validated HTTPS link without opening a browser. Treat the clipboard contents as private. Cancel to leave the clipboard unchanged. The offline demo cannot create a session.

Choose a rank on multi-node jobs. Combine **CPU**, **Memory**, **GPU usage** and **GPU memory** filters, or choose **All**. The GPU panel appears when samples include GPU data. Compute and memory charts share the same timeline for the selected rank.

- The summary shows the minimum and maximum compute percentages and summed GPU memory usage. Memory is measured in GiB. The upper chart label shows the scale, not device capacity.
- **Expand per GPU** draws individual lines with the same device colors on both charts. Select a GPU to highlight it and read its values. Select again to restore the aggregates. **Collapse to summary** returns to the range and total. The app remembers the view for the job and account on this device.
- Missing readings leave gaps in the affected aggregate. The reporting count compares complete pairs with the GPU columns seen in the retained samples.
- **Recent output** expands to show logs. **Manage job** separates cloning and confirmed stop actions from connection controls.

On Mac, use ⌘1 for Dashboard, ⌘2 for workspace Jobs, ⌘F to search and ⌘R to refresh. Narrow layouts use the navigation drawer.

## Workspace Jobs

Use **Switch workspace** above the job filters to search for another workspace. **All workspaces** opens Dashboard with every accessible workspace, running and queued jobs, an empty search and **Mine** off. Select **Running** to hide the queue or **Mine** for your jobs. Your workspace Jobs filters remain separate. The shortcut appears when more than one workspace is available.

**Active** combines **Running** and **Queued**. Tab counts cover the workspace. The heading reflects the filtered results. Use the same job controls as Overview. Switching between active and past jobs retains their separate searches and the loaded history pages.

## Start, clone and review

**Start app** opens **App → Configure → Review**. Choose a recent app in the destination workspace, search by name or enter an exact `app:version`. **Change version** reloads application parameters and retains the machine, time, job name, SSH and mounts. **Change app** asks before discarding the draft.

**Compare machines** filters by provider, hardware class and model. Select a row to inspect per-node hardware, totals and the visible workspace queue. **Use machine** applies it. Capacity does not guarantee a start time. Estimates assume the full duration, catalog price and reported billing period. Balances use the matching provider and category. They may change before the job starts. GPU model and count depend on the catalog. A separate GPU memory field is absent from the reference compute schema.

**Clone** and **Review & rerun** open the same editor with inherited values. New folders added with **Add folder** default to read and write access. Existing mounts retain their permissions. Review exclusive bindings and unlisted drives. The drive list cannot establish whether a particular path still exists. **Edit** on the review page returns to the corresponding section. Only **Start job** submits a request. Duplicate requests need separate confirmation. When the result is uncertain, check Jobs before attempting another launch.

## Folders and advanced settings

In **Configure → Folders and app settings**, choose **Add folder**, then **Browse folders**. Choose a drive and open subfolders. **Use folder** selects the current directory. At a drive root the action is **Use entire drive**. **Load more** requests the next page. Filtering searches loaded entries only. App inputs that require a file can use **Browse files**.

You can also select a drive and type the path. If drive names cannot be loaded, enter the absolute UCloud path. Choose **Read & write** or **Read only** and optionally set the path inside the job. **Save folder** updates the draft. Removing a mount only removes the reference from that draft.

Choose **Edit JSON** to work on **Parameters** and **Resources**. Switch tabs without losing edits. **Format** indents the current section, **Restore section** restores its initial content and **Discard edits** abandons both tabs. **Apply to draft** validates and replaces both sections together. Review the destination and permissions before starting the job.

## Rerun a past job

In the target workspace open **Jobs → Past**. Search loaded pages by name, ID, app, machine or outcome. Filter by **Completed**, **Failed** or **Expired**. Choose **Load older jobs** for earlier runs. Expand **Settings** to retrieve the source configuration and inspect folders, machine, duration, SSH, parameter names and excluded bindings. Open the editable review for full parameter values. The client checks the source again before opening the draft. Select a completed, failed or expired job to open **Review & rerun**. Active and suspended jobs stay outside history.

Check the app version, machine, number of nodes, duration, name, hostname, SSH, startup inputs and folders. Use Advanced settings for structured inputs. Recheck writable folders because they still point to the source paths. Exclusive bindings such as public IPs are listed as exclusions. If the machine is unavailable, choose a replacement. **Review launch** shows the target workspace and draft. **Cancel** returns to editing. Only **Start job** submits a new job. Running processes and filesystem snapshots are not restored.

The dashboard loads up to three workspaces concurrently. It checks for refresh every 45 seconds when visible and reloads after at least two minutes. Workspace views refresh every 45 seconds. During refresh, data from previous successful reads may still be visible. A plus indicates incomplete totals and a dash indicates no confirmed count. Open the incomplete indicator for affected workspaces. Queue counts only cover jobs visible to your account.

## Job controls and alerts

Open a job and choose **Stop job** or **Cancel queued job**. Check the workspace and numeric ID, especially if several jobs have the same name. The app checks again after confirmation. A submitted stop can take time to appear. If the response is lost, **Check job** reads the latest state without sending another stop. Agent requests identify their origin and request reference. A queued job that starts before confirmation requires a fresh review.

Select the service status row for ongoing and upcoming [SDU events](https://status.cloud.sdu.dk/). Ongoing and upcoming items appear separately. Explicitly zoned ISO timestamps use local time. Other periods retain the published label. A failed refresh marks the last successful results as stale. It checks every five minutes while visible. Use **Refresh** in the event dialog for a new check.

Open **System alerts** to inspect device authorization and live delivery. **Check preferences** reads your email settings without enabling notifications. Choose **Enable system alerts** to request permission. On iOS, if access was denied, tap **Open notification settings**, allow notifications and turn on **System alerts** again. This device remembers the choice per account. The client reads your existing UCloud email preferences for each incoming notification batch. Change the subscriptions in UCloud. Alerts use generic labels and omit job names and messages. The stream needs a connected client and may pause when the operating system suspends the app. It has no history replay. UCloud may suppress events or send some categories only by email.

## SSH and tmux

Open a running job with a recognized SSH address and select **SSH terminal**. Review the destination and generated command. On macOS, choose Terminal (the default) or iTerm2 if installed. Plain SSH and standard tmux use an SSH link with the chosen app’s settings. This passes only the address, user and port. For standard tmux, paste the automatically copied tmux command after login. If iTerm2 cannot open, the launcher retries in Terminal and copies a standard tmux command for integrated sessions. Use the embedded client to start tmux directly. All platforms offer **Copy command** for use with OpenSSH. OpenSSH handles authentication and host verification.

If an embedded SSH connection fails, read the message above the login fields and select **View SSH log**. During a session, use the log icon in the terminal toolbar. The log shows elapsed times and fixed connection steps only. It keeps up to 48 events in memory through automatic reconnection and resets on the next manual attempt or when you leave the screen. A failure before host verification can indicate a network or handshake problem. A previously trusted host can skip the fingerprint prompt. Do not remove a saved fingerprint to troubleshoot a connection failure.

Choose **Plain SSH** for a shell without tmux. If the job has tmux installed, choose **tmux** to create or rejoin a session. The suggested name is `ucloud-<job-id>`. To detach with standard tmux bindings, press Ctrl+B, then lowercase d. Reconnect with the same name while the job and session are still running. For a trusted host, select **iTerm2** and **tmux -CC · Tabs in a new window**. Choose **Open iTerm2**, review the SSH command in iTerm2’s [command URL dialog](https://iterm2.com/documentation-one-page.html) and click **Run in New Window**. Other choices may reuse an existing session. The command starts SSH and attaches [tmux control mode](https://iterm2.com/documentation-tmux-integration.html) directly. No clipboard paste is needed.

With [Open tmux windows as tabs in the attaching window](https://iterm2.com/documentation-preferences-general.html) enabled in iTerm2, new tmux windows appear as tabs in that dedicated window. iTerm2 may restore saved layouts for previously attached windows. UCloud leaves global iTerm2 preferences unchanged.

### Remembered settings

On this device, UCloud restores the terminal app, mode and tmux name for this account and job. New jobs inherit the account’s last app and mode with their own suggested session name. The embedded client saves the selection on connection and waits for a pane in control mode. Opening login, browsing sessions and cancelling leave it unchanged. An external handoff or **Copy command** also saves the launcher choice. **Close** discards unused edits. Selecting a job never connects automatically. If iTerm2 is unavailable, the dialog offers standard tmux in Terminal.

Each job has its own tmux name. UCloud remembers up to 64 custom names per account. Returning to the suggested name removes that override. Preview sessions ignore these settings.

The embedded terminal remembers device zoom and the minimum grid. After connecting it saves the SSH username and authentication method in secure storage for the same account, job and endpoint. **Forget host and saved key** also resets that login choice. Saving a private key still requires explicit opt-in.

### Desktop terminals

All three desktop platforms offer **Embedded terminal**. Linux and Windows default to it. On macOS choose it in the same list as Terminal and iTerm2. Use the physical keyboard, drag to pan, scroll vertically, Shift-scroll horizontally and Ctrl-scroll to zoom. Double-click to reset the view.

For external SSH on Linux, **System terminal** tries x-terminal-emulator, GNOME Terminal, Konsole and xterm in order until a process starts. On Windows choose **Windows Terminal** with the Windows OpenSSH client installed. Both use separate arguments for the validated destination and standard tmux. If the external client is unavailable, choose the embedded terminal or copy the reviewed command.

### Embedded SSH on all five platforms

Choose **Embedded terminal** and select plain SSH, standard tmux, or **tmux -CC**. Use **Continue to login** to review the address and enter the SSH username and authentication method. These are SSH credentials, separate from UCloud sign-in. On first connection verify the SHA-256 host fingerprint independently. A changed key blocks the connection. **Forget host and saved key** deletes both for the endpoint.

You can paste an OpenSSH or PEM key and optionally save it in device secure storage. Clear the clipboard after import. Passwords and key passphrases are never saved. A key-authenticated tmux connection can retry once after an interruption while the screen is open. To reconnect manually, use the same session name.

- Set minimum columns and rows before connecting. Defaults are 80×24. The saved ranges are 40–300 columns and 12–120 rows.
- On a touch screen tap to type, pinch to zoom and drag to pan. Continue dragging at the vertical edge to reach scrollback. Hold to find the cursor or double-tap to reset the view. Scroll the key bar sideways for arrows, Escape, Tab and control keys.
- On iOS and Android, tap **Shift**, **Ctrl** or **Meta** before the next key. Combine modifiers or tap a highlighted modifier again to cancel it. For Ctrl+C tap **Ctrl**, then **c**. Option and Meta share the same key. Meta prefixes ordinary characters with Escape and uses the terminal Alt modifier for arrows. Local operating system shortcuts stay local.
- **Enter** sends carriage return. **Shift+Enter** and **Ctrl+J** send line feed for programs that support multiline input. The remote program determines the effect. Shift+Tab sends reverse Tab.
- For **Embedded terminal**, choose **tmux** or **tmux -CC** and **Continue to login**. Session selection and the SSH command preview are on the login screen. Keep the saved name or edit it and press **Connect** to join or create that session. **Reconnect** on the first screen is a shortcut for the previously successful setup. External apps still take the session name in the launcher because they handle their own login. **Browse existing tmux sessions** authenticates and lists sessions on the remote account in order of last activity. The picker shows recent activity, window count, attached clients and **Last used** for the last embedded connection. Names outside the supported command syntax are matched by digest only in a fresh session list. Tap a session to attach over a new SSH connection or choose **New session** to focus the editable name on the login screen. Cancel to return to the name-based option. The picker uses session IDs and never creates a replacement for a missing session.
- For standard tmux, including when you type `tmux` after plain SSH login, the menu sends default Ctrl+B shortcuts. Use it only once tmux is running. On mobile tap **Ctrl**, then **b** to send the prefix.
- In [tmux control mode](https://github.com/tmux/tmux/wiki/Control-Mode), use the window strip and **+** button or open the pane menu and choose **New window**, **Split left/right**, **Split top/bottom**, navigation, pane zoom or detach. Choosing a pane also changes the active tmux window and pane for other clients attached to that session.
- In the embedded control client, press **Ctrl+B**, release, then press lowercase **c** for a new window. Use **n** or **p** for next or previous window, **0–9** for a window number, **%** or **"** to split, **o** or arrows to move between panes, **z** to zoom a pane, and **d** to detach. Esc cancels the prefix and a second Ctrl+B sends a literal Ctrl+B. Use standard **tmux** for server-defined bindings and the full command prompt. Split panes can be smaller than the full session grid. Zooming leaves the remote grid unchanged.

### SSH keys on all devices

For transfers update **both devices to 1.0.6 or later**. Start in **SSH keys** in the sidebar or **Connect another device → Send or receive a key**. Saved keys appear first. Registration is shown as unchecked until confirmed here. **Key options** removes a local key separately from registration. **Generate device key** creates a P-256 identity on Apple devices or Ed25519 elsewhere. You can also use an unencrypted OpenSSH RSA-4096, OpenSSH Ed25519 or ECDSA PEM private key. Use an external client for passphrase-protected keys.

1. Choose **Receive SSH key** on the destination. Keep the public pairing code and pairing ID visible.
2. On the source choose **Send SSH key** on a saved key. On a desktop you can instead choose **Send key file** and pick the private file without saving a second local copy.
3. Scan the pairing code with macOS, Android or iOS. For Windows, Linux or a missing camera, choose **Copy pairing code** on the receiver, move that public text between your devices and choose **Paste pairing code** on the sender.
4. Compare the pairing ID directly on both screens. If it matches, choose **Send encrypted key**. This gives the other device the same SSH access.
5. On the receiver tap **Receive encrypted key**. Scan the sender’s QR or use **Copy encrypted transfer** on the sender and **Paste encrypted transfer** on the receiver. Only move the app’s encrypted text between devices. The raw private key is never needed for this step.
6. Compare fingerprints, then choose **Save key**. For a running job use a key it already accepts. **Register public key** asks separately before authorizing a key across the UCloud account.

The transfer limit is 8 KiB. Large codes repeat. Watch the frame count and use Slow, Pause or the frame arrows on the sender as needed. Each code closes after 150 seconds. The receiver expires after three minutes and accepts one opening attempt. Pair again if interrupted.

Select **Embedded terminal → Continue to login → Private key** and check **SSH identity**. A single device key is suggested unless a host key credential is already saved. Check the server’s own fingerprint separately. The web interface has its own keyboard.

Saved device identities survive sign-out. **Delete local key** removes that local copy. To revoke access, remove the public key in UCloud and check the affected hosts. Every copy of the same key shares its authorization.

### External mobile clients

On iOS, **Blink Shell** copies the command and opens Blink for pasting. Use a release that supports the [Blink URL scheme](https://apps.apple.com/us/app/id1594898306). To target **Termius**, create a shortcut named **Open Termius** with an **Open App** action pointing to Termius. The client copies the command and [runs the shortcut](https://support.apple.com/en-is/guide/shortcuts/apd624386f42/10.0/ios/27). **Default SSH app** sends an SSH link to the registered iOS handler.

On Android, choose **ConnectBot** or **Termius**. The app directs the address to that package. If the receiver only supports opening its home screen, use the displayed command for manual setup. SSH links carry only the username, host and port. For tmux, paste the copied tmux command after login. External clients handle authentication independently.
