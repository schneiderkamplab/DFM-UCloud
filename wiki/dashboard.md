---
type: User guide
title: Dashboard and workspace navigation
description: Find current jobs, inspect resource use and open the correct workspace.
---
# Dashboard and workspace navigation

Dashboard opens after sign-in. It combines your personal workspace and accessible projects. Agent access has its own [explicit workspace selection](agents.md).

- Click **Running** or **Queued** to filter jobs. Select the same tile again to reset. **Mine** limits the list to your account. The totals cover all visible workspaces.
- Search for a job name, ID, app, machine, project, owner or public IP. Use the density button above the list for compact rows. Owner and job ID distinguish identical names.
- Click a job to open it directly in its own project. Back retains the dashboard filters. On desktop, click the project name to open its overview.
- Click **Near limit** to inspect allocations at or above 90% usage. The tile counts allocations. Choose a row to see the workspace balances. **Workspaces** includes projects with no active jobs.
- Use the sidebar workspace picker to set the context for Overview, Jobs, Allocations, Members and Start app. The launch form and confirmation show the target. Review does not submit a job.
- Job details show connections, rank controls for multi-node runs and available telemetry. Select CPU, Memory, GPU usage or GPU memory above the charts. Combine filters to see multiple groups, or select All to restore every chart. GPU options appear when the provider supplies data. Changing the filter keeps the live stream and sample history intact. Expand Recent output for logs. Open web interface requests a fresh web session.

On Mac, use ⌘1 for Dashboard, ⌘2 for workspace Jobs, ⌘F to search and ⌘R to refresh. Narrow layouts use the navigation drawer.

## Rerun a past job

In the target workspace open **Jobs → Past**. Search loaded pages by name, ID, app, machine or outcome. Choose **Load older jobs** for earlier runs. Select a completed, failed or expired job to open **Review & rerun**. Active and suspended jobs stay outside history.

Check the app version, machine, number of nodes, duration, name, hostname, SSH, startup inputs and folders. Use Advanced settings for structured inputs. Recheck writable folders because they still point to the source paths. Exclusive bindings such as public IPs are listed as exclusions. If the machine is unavailable, choose a replacement. **Review launch** shows the target workspace and draft. **Cancel** returns to editing. Only **Confirm** submits a new job. Running processes and filesystem snapshots are not restored.

The dashboard loads up to three workspaces concurrently. It checks for refresh every 45 seconds when visible and reloads after at least two minutes. Workspace views refresh every 45 seconds. During refresh, data from previous successful reads may still be visible. A plus indicates incomplete totals and a dash indicates no confirmed count. Open the incomplete indicator for affected workspaces. Queue counts only cover jobs visible to your account.

## Job controls and alerts

Open a job and choose **Stop job** or **Cancel queued job**. Check the workspace and numeric ID, especially if several jobs have the same name. The app checks again after confirmation. A submitted stop can take time to appear. Refresh before considering another request.

Select the service status row for ongoing and upcoming [SDU events](https://status.cloud.sdu.dk/). The dashboard uses the public page’s own sections and time labels. It checks every five minutes while visible. Use **Refresh** in the event dialog for a new check.

Enable **System alerts** in the sidebar or navigation drawer and allow operating system notifications. On iOS, if access was denied, tap **Open notification settings**, allow notifications and turn on **System alerts** again. This device remembers the choice per account. The client reads your existing UCloud email preferences for each incoming notification batch. Change the subscriptions in UCloud. Alerts use generic labels and omit job names and messages. The stream needs a connected client and may pause when the operating system suspends the app. It has no history replay. UCloud may suppress events or send some categories only by email.

## SSH and tmux

Open a running job with a recognized SSH address and select **SSH terminal**. Review the destination and generated command. On macOS, choose Terminal (the default) or iTerm2 if installed. Plain SSH and standard tmux use an SSH link with the chosen app’s settings. This passes only the address, user and port. For standard tmux, paste the automatically copied tmux command after login. If iTerm2 cannot open, the launcher retries in Terminal and copies a standard tmux command for integrated sessions. Use the embedded client to start tmux directly. All platforms offer **Copy command** for use with OpenSSH. OpenSSH handles authentication and host verification.

If an embedded SSH connection fails, read the message above the login fields and select **View SSH log**. During a session, use the log icon in the terminal toolbar. The log shows elapsed times and fixed connection steps only. It keeps up to 48 events in memory through automatic reconnection and resets on the next manual attempt or when you leave the screen. A failure before host verification can indicate a network or handshake problem. A previously trusted host can skip the fingerprint prompt. Do not remove a saved fingerprint to troubleshoot a connection failure.

Choose **Plain SSH** for a shell without tmux. If the job has tmux installed, choose **tmux** to create or rejoin a session. The suggested name is `ucloud-<job-id>`. To detach with standard tmux bindings, press Ctrl+B, then lowercase d. Reconnect with the same name while the job and session are still running. For a trusted host, select **iTerm2** and **tmux -CC · Tabs in a new window**. Choose **Open iTerm2**, review the SSH command in iTerm2’s [command URL dialog](https://iterm2.com/documentation-one-page.html) and click **Run in New Window**. Other choices may reuse an existing session. The command starts SSH and attaches [tmux control mode](https://iterm2.com/documentation-tmux-integration.html) directly. No clipboard paste is needed.

With [Open tmux windows as tabs in the attaching window](https://iterm2.com/documentation-preferences-general.html) enabled in iTerm2, new tmux windows appear as tabs in that dedicated window. iTerm2 may restore saved layouts for previously attached windows. UCloud leaves global iTerm2 preferences unchanged.

### Remembered settings

On this device, UCloud restores the last terminal app and connection mode used by your account. **Continue** into the embedded client, a successful external handoff or **Copy command** saves the selection. **Close** discards unused edits. Selecting a job never connects automatically. If iTerm2 is unavailable, the dialog offers standard tmux in Terminal.

Each job has its own tmux name. UCloud remembers up to 64 custom names per account. Returning to the suggested name removes that override. Preview sessions ignore these settings.

The embedded terminal remembers device zoom and the minimum grid. After connecting it saves the SSH username and authentication method in secure storage for the same account, job and endpoint. **Forget host and saved key** also resets that login choice. Saving a private key still requires explicit opt-in.

### Desktop terminals

All three desktop platforms offer **Embedded terminal**. Linux and Windows default to it. On macOS choose it in the same list as Terminal and iTerm2. Use the physical keyboard, drag to pan, scroll vertically, Shift-scroll horizontally and Ctrl-scroll to zoom. Double-click to reset the view.

For external SSH on Linux, **System terminal** tries x-terminal-emulator, GNOME Terminal, Konsole and xterm in order until a process starts. On Windows choose **Windows Terminal** with the Windows OpenSSH client installed. Both use separate arguments for the validated destination and standard tmux. If the external client is unavailable, choose the embedded terminal or copy the reviewed command.

### Embedded SSH on all five platforms

Choose **Embedded terminal** and select plain SSH, standard tmux, or **tmux -CC**. Use **Continue** to review the address and enter the SSH username and authentication method. These are SSH credentials, separate from UCloud sign-in. On first connection verify the SHA-256 host fingerprint independently. A changed key blocks the connection. **Forget host and saved key** deletes both for the endpoint.

You can paste an OpenSSH or PEM key and optionally save it in device secure storage. Clear the clipboard after import. Passwords and key passphrases are never saved. A key-authenticated tmux connection can retry once after an interruption while the screen is open. To reconnect manually, use the same session name.

- Set minimum columns and rows before connecting. Defaults are 80×24. The saved ranges are 40–300 columns and 12–120 rows.
- On a touch screen tap to type, pinch to zoom and drag to pan. Continue dragging at the vertical edge to reach scrollback. Hold to find the cursor or double-tap to reset the view. Scroll the key bar sideways for arrows, Escape, Tab and control keys.
- With either embedded tmux mode, keep the suggested name or enter your own. On the SSH login screen, **Connect** joins or creates the named session. **Browse existing tmux sessions** authenticates and lists sessions on the remote account in order of last activity. Tap a session to attach over a new SSH connection. Cancel to return to the name-based option. The picker uses session IDs and never creates a replacement for a missing session.
- For standard tmux, including when you type `tmux` after plain SSH login, the menu sends default Ctrl+B shortcuts. Use it only once tmux is running. The **Ctrl+B** key beside Ctrl also works directly with the terminal.
- In [tmux control mode](https://github.com/tmux/tmux/wiki/Control-Mode), open the pane menu and choose **New window**, **Split left/right**, **Split top/bottom**, navigation, pane zoom or detach. Choosing a pane also changes the active tmux window and pane for other clients attached to that session.
- In the embedded control client, press **Ctrl+B**, release, then press lowercase **c** for a new window. Use **n** or **p** for next or previous window, **0–9** for a window number, **%** or **"** to split, **o** or arrows to move between panes, **z** to zoom a pane, and **d** to detach. Esc cancels the prefix and a second Ctrl+B sends a literal Ctrl+B. Use standard **tmux** for server-defined bindings and the full command prompt. Split panes can be smaller than the full session grid. Zooming leaves the remote grid unchanged.

### SSH keys on all devices

For transfers update **both devices to 1.0.6 or later**. Start in **SSH keys** in the sidebar. **Generate device key** creates a P-256 identity on Apple devices or Ed25519 elsewhere. You can also use an unencrypted OpenSSH RSA-4096, OpenSSH Ed25519 or ECDSA PEM private key. Use an external client for passphrase-protected keys.

1. Choose **Receive SSH key** on the destination. Keep the public pairing code and pairing ID visible.
2. On the source choose **Send SSH key** on a saved key. On a desktop you can instead choose **Send key file** and pick the private file without saving a second local copy.
3. Scan the pairing code with macOS, Android or iOS. For Windows, Linux or a missing camera, choose **Copy pairing code** on the receiver, move that public text between your devices and choose **Paste pairing code** on the sender.
4. Compare the pairing ID directly on both screens. If it matches, choose **Send encrypted key**. This gives the other device the same SSH access.
5. On the receiver tap **Receive encrypted key**. Scan the sender’s QR or use **Copy encrypted transfer** on the sender and **Paste encrypted transfer** on the receiver. Only move the app’s encrypted text between devices. The raw private key is never needed for this step.
6. Compare fingerprints, then choose **Save key**. For a running job use a key it already accepts. **Register public key** asks separately before authorizing a key across the UCloud account.

The transfer limit is 8 KiB. Large codes repeat. Watch the frame count and use Slow, Pause or the frame arrows on the sender as needed. Each code closes after 150 seconds. The receiver expires after three minutes and accepts one opening attempt. Pair again if interrupted.

Select **Embedded terminal → Continue → Private key** and check **SSH identity**. A single device key is suggested unless a host key credential is already saved. Check the server’s own fingerprint separately. Tap **Ctrl** once and type a letter for a control chord, or tap **Ctrl** again to cancel. This works in the embedded terminal on iOS and Android. The web interface has its own keyboard.

Saved device identities survive sign-out. **Delete local key** removes that local copy. To revoke access, remove the public key in UCloud and check the affected hosts. Every copy of the same key shares its authorization.

### External mobile clients

On iOS, **Blink Shell** copies the command and opens Blink for pasting. Use a release that supports the [Blink URL scheme](https://apps.apple.com/us/app/id1594898306). To target **Termius**, create a shortcut named **Open Termius** with an **Open App** action pointing to Termius. The client copies the command and [runs the shortcut](https://support.apple.com/en-is/guide/shortcuts/apd624386f42/10.0/ios/27). **Default SSH app** sends an SSH link to the registered iOS handler.

On Android, choose **ConnectBot** or **Termius**. The app directs the address to that package. If the receiver only supports opening its home screen, use the displayed command for manual setup. SSH links carry only the username, host and port. For tmux, paste the copied tmux command after login. External clients handle authentication independently.
