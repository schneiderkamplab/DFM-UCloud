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
- Job details show connections, rank controls for multi-node runs and available telemetry. Expand Recent output for logs. Open web interface requests a fresh web session.

On Mac, use ⌘1 for Dashboard, ⌘2 for workspace Jobs, ⌘F to search and ⌘R to refresh. Narrow layouts use the navigation drawer.

The dashboard loads up to three workspaces concurrently. It checks for refresh every 45 seconds when visible and reloads after at least two minutes. Workspace views refresh every 45 seconds. During refresh, data from previous successful reads may still be visible. A plus indicates incomplete totals and a dash indicates no confirmed count. Open the incomplete indicator for affected workspaces. Queue counts only cover jobs visible to your account.

## SSH and tmux

Open a running job with a recognized SSH address and select **SSH terminal**. Review the destination and generated command. On macOS, choose Terminal (the default) or iTerm2 if installed. The app remembers your terminal choice after a successful handoff. If iTerm2 cannot open, the launcher retries in Terminal with standard tmux for integrated sessions. All platforms offer **Copy command** for use with OpenSSH. OpenSSH handles authentication and host verification.

Choose **Plain SSH** for a shell without tmux. If the job has tmux installed, choose **tmux** to create or rejoin a session. The suggested name is `ucloud-<job-id>`. To detach with standard tmux bindings, press Ctrl+B, then D. Reconnect with the same name while the job and session are still running. On trusted hosts, **tmux · iTerm2 windows** uses [iTerm2 control mode](https://iterm2.com/documentation-tmux-integration.html) to display remote tmux windows and panes natively.

### Desktop terminals

All three desktop platforms offer **Embedded terminal**. Linux and Windows default to it. On macOS choose it in the same list as Terminal and iTerm2. Use the physical keyboard, drag to pan, scroll vertically, Shift-scroll horizontally and Ctrl-scroll to zoom. Double-click to reset the view.

For external SSH on Linux, **System terminal** tries x-terminal-emulator, GNOME Terminal, Konsole and xterm in order until a process starts. On Windows choose **Windows Terminal** with the Windows OpenSSH client installed. Both use separate arguments for the validated destination and standard tmux. If the external client is unavailable, choose the embedded terminal or copy the reviewed command.

### Embedded SSH on all five platforms

Choose **Embedded terminal** and select plain SSH, standard tmux, or **tmux -CC**. Use **Continue** to review the address and enter the SSH username and authentication method. These are SSH credentials, separate from UCloud sign-in. On first connection verify the SHA-256 host fingerprint independently. A changed key blocks the connection. **Forget host and saved key** deletes both for the endpoint.

You can paste an OpenSSH or PEM key and optionally save it in device secure storage. Clear the clipboard after import. Passwords and key passphrases are never saved. A key-authenticated tmux connection can retry once after an interruption while the screen is open. To reconnect manually, use the same session name.

- Set minimum columns and rows before connecting. Defaults are 80×24. The saved ranges are 40–300 columns and 12–120 rows.
- On a touch screen tap to type, pinch to zoom and drag to pan. Continue dragging at the vertical edge to reach scrollback. Hold to find the cursor or double-tap to reset the view. Scroll the key bar sideways for arrows, Escape, Tab and control keys.
- In [tmux control mode](https://github.com/tmux/tmux/wiki/Control-Mode), use the pane menu to view and type into a window or pane in the named session. Split panes can be smaller than the full session grid. Zooming leaves the remote grid unchanged.

### External mobile clients

On iOS, **Blink Shell** copies the command and opens Blink for pasting. Use a release that supports the [Blink URL scheme](https://apps.apple.com/us/app/id1594898306). To target **Termius**, create a shortcut named **Open Termius** with an **Open App** action pointing to Termius. The client copies the command and [runs the shortcut](https://support.apple.com/en-is/guide/shortcuts/apd624386f42/10.0/ios/27). **Default SSH app** sends an SSH link to the registered iOS handler.

On Android, choose **ConnectBot** or **Termius**. The app directs the address to that package. If the receiver only supports opening its home screen, use the displayed command for manual setup. SSH links carry only the username, host and port. For tmux, paste the copied tmux command after login. External clients handle authentication independently.
