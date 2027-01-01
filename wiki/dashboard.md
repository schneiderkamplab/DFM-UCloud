---
type: User guide
title: Dashboard and workspace navigation
description: Find current jobs, inspect resource use and open the correct workspace.
---
# Dashboard and workspace navigation

## Workspace layout in 3.0.0

Dashboard and Assistant work across projects. Choose a workspace, then use **Overview**, **Jobs**, **Drives**, **Project** or **Resources**. Personal workspaces omit Project. On phones use More to open the drawer. Swipe along the tab row for additional sections.

* **Jobs** opens Active, Past, Applications and Stacks. Choose an application and version to configure a launch. Applications groups **Discover**, **Favorites**, **My apps** and **Repositories**. Filter Discover with **All categories**.
* **Drives** opens Files, Favorites, Shared, Synchronization and Trash. Open a drive and use the row menu for file actions. Select a folder and choose **Start job** to preselect a read/write mount for an application that accepts additional mounts. Select a file to pass it as the file to open. Existing job drafts take precedence when restored. The workspace remembers the folder during this session. Shared separates incoming and outgoing shares. Open a synchronization provider to switch between Devices and Folders.
* **Project** opens Members, Groups, Subprojects and Settings. Administrators can switch between Members and Pending invitations inside Members. Role and project membership determine the available actions.
* **Resources** opens Allocations, Usage, Networking, Licenses, AI and Grant applications. Networking separates Public links, IP addresses and Private networks. AI separates Models and Workspace chat. Usage shows 7, 30 or 90 days. Choose an AI model to open a workspace chat. Workspace messages use UCloud storage and allowance. Assistant has separate history, settings and MCP permissions.
* **Access** opens SSH keys, API tokens, Connect devices and Agent access. Use the segmented control below the tabs to switch views. Each choice is remembered while signed in. SSH keys compares registered public keys with local identities by public key. API tokens separates **Issued by UCloud** in the selected workspace from **On this device** for sign-in tokens. Revocation changes server access. Removing a local copy does not revoke it. Agent access has Connection, Permissions and Activity views. Opening a page grants nothing.
* **Settings** opens Account, Appearance, Notifications, Assistant and About. Notifications groups Inbox, Rules and Preferences. Assistant separates Provider, Models and Configuration. Set the endpoint under Provider, then select a model under Models. Configuration contains authentication for remote models and the context window for local downloads. About shows the installed version, releases, source and licenses.

## Two recovery paths in 3.1.0

* **Drives → Transfers → Verify destination** compares the first pending upload with a temporary download after an interruption. If both copies match, the pending item disappears. If they differ, the entry stays available for review. Verification needs temporary disk space equal to the file size.
* **Jobs → Configure → Public IP → Create resource** offers firewall rules when the provider supports them. Use SSH, HTTPS or HTTP for a common TCP port, or choose TCP or UDP and a first port. Leave the last port blank for a single port. Review the rules and capacity or rate before confirming. Cancelling job launch keeps the address allocated. Review it under **Resources → Networking → IP addresses**.

## Recover an interactive form or a chat attachment

After reconnecting an interactive launch form, open **Before the disconnect → Review**. Compare the current value with your previous entry before restoring each field. The app keeps eligible edits while this form is open. If the provider changed a field, enter its value again. Check Jobs before retrying an action with an uncertain result.

In **Resources → AI → Workspace chat**, attach a document from **Drives**. Review the source and destination, then confirm conversion if needed. The provider receives the document before you send the message. Check the extracted text. The app requests removal of the temporary source after conversion. Your original stays in Drives.

If an upload was interrupted, reopen Workspace chat on the same device, account, workspace and provider. Use **Review unfinished uploads** to confirm removal. If a message may already have reached the provider, check the conversation before sending again.

## Quick find

Enter a page, workspace or recent target. On a keyboard use ↑ and ↓ to select the highlighted match and Enter to open it. Changing the query selects the first new result. A changed account or workspace invalidates the selection.

## Moving files between workspaces

Select one or more items in Drives. Choose **Copy to folder** or **Move to folder**, then **Choose folder**. Use **Browse folders in** to pick another workspace without leaving the source. Review both workspaces and paths. When a file name is taken, keep both, skip it or replace a writable file after checking the destination. Restoring from Trash also offers a different destination when the old folder is gone.

For a folder on another provider choose **Transfer to provider**. Pick a destination drive and folder. The original stays in place. If the destination already contains that name, skip it or choose another folder. After confirmation, open **Background tasks** from the receipt. An accepted request can still be in progress. If a batch stops, check the uncertain item before retrying. Later items are listed as **Not attempted**.

In a text file, use ⌘F on Mac or Ctrl+F on Windows and Linux. Use the up and down arrows next to the search field for previous and next matches. F3 advances and Shift+F3 goes back. Use ⌘S or Ctrl+S to review a save and add Shift to save a copy.

## Drive index in a running job

In **Drives → Files → All drives**, use **Drive size** beside the drive (the magnifying glass on compact displays). For a folder choose **⋯ → Folder size**. A writable job may scan the entire drive. Choose **This device** to limit the scan to that folder and its descendants. Changing location clears a manual full-rescan choice. An incompatible job index requires a full rescan to replace it. Look under **Scan location**. The app explains when only device scanning is available. The scan location defaults to the running job with the most CPU cores on the executing node among writable whole-drive mounts in this workspace. The picker also offers other jobs and **This device**. Change the default under **Settings → Appearance → Storage scans → Preferred scan location**. A failed lookup or no writable mount leaves device scanning available. The app never starts compute automatically.

**Start temporary scan job** appears at the drive root when job lookup succeeds without a writable candidate. Choose This device if a read-only mount is selected. Review the workspace, drive, Terminal Ubuntu version, CPU machine, estimate when available, and one-hour requested limit. Only Confirm submits a job. Leave the app running. The app asks UCloud to stop that specific job after scanning, cancellation, failure or a queue timeout. A queued job has no runtime countdown. If submission is uncertain, check Jobs for the displayed name before trying again. An unconfirmed stop needs attention in Jobs. The app retries cleanup of a known job while connected and on next sign-in.

**Schedule scans** appears for a selected writable running job at the drive root. Choose 15 or 30 minutes or 1, 2, 4, 8, 12 or 24 hours. The first check is due after one interval. The app needs to be running and signed in on this device. Sleep and mobile suspension can delay checks. Missed intervals coalesce. The schedule remains tied to that workspace, drive, job and mount and never starts or stops compute. Choose **Change schedule** to replace it or use the trash icon to remove it even if the job is gone.

### Downloaded indexes

Open **Drives → Files → Drive size → Device cache** at a drive root with a partitioned index. A running job is unnecessary for downloading. Incompatible indexes cannot be read. Choose **Full rescan** on a writable job to replace one. Confirming a full scan discards unfinished progress. Only the aggregate folder tree is copied. File contents, individual filenames and the scanner's SQLite database stay on the drive.

* Desktop defaults to the complete folder index. Android and iOS fetch the root first and load further parts as folders open. **Download full index once** retrieves the current publication without changing future downloads. **Keep complete index** sets the policy for future updates on this drive. The card shows the local and published timestamps, offline coverage and remaining bytes. Turning it off keeps previously downloaded parts until replacement or removal.
* **Download newer indexes automatically** applies when a new publication is discovered in Files or received from a scan. The transfer continues across screen changes. A temporary job can end before downloading finishes. The transfer needs the app running, a signed-in session and permission to download through Files.
* **Pause download** remembers completed parts across restarts. Resume from the drive card. **Cancel download** stops automatic transfers for this drive. Verified parts can be reused. The app can finish an in-flight request before stopping. **Remove offline copy** deletes downloaded partitions and turns off automatic download. It leaves separate size measurements and the remote publication intact.
* Use **Browse cached sizes** or **Downloaded indexes** in the Files menu to inspect locally available folders sorted by size, even if the drive listing fails. Check the displayed timestamp. This is a historical folder snapshot in a signed-in workspace, with no offline sign-in or file access. When the provider blocks both Files and job mounts the app cannot determine newer totals.

### Job indexing and recovery

**Refresh size** on a job reads a recent index, resumes unfinished work or scans the entire drive. Check the job, mount, workspace and thread count before confirming. Even from a folder, a job rebuild covers the whole mounted drive. **Full rescan** starts over. Only confirmed job scans write the private index and checkpoints. **Read saved size without scanning** retrieves a published measurement even if expired. Read-only mounts only offer a read.

Pause from the progress strip and use **Refresh size** on a job with the same drive to resume. Completed direct listings are checkpointed in SQLite every 8,192 listings or roughly five seconds during activity. Resume verifies the folder identity, timestamps and age of saved listings. Uncommitted work can be lost on disconnect. **Discard job scan progress** removes the unfinished work after confirmation and preserves the published generation.

Browsing a drive checks for a summary at most once per minute. Opening the treemap can check again. No terminal opens for these checks. A readable newer summary supplies the drive total and up to 4,096 immediate folder totals. A newer measurement wins. The UCloud wallet remains separate.

Imported results join the local size cache for this account and workspace. Reading another folder from the same generation fills missing children without replacing newer local values. UCloud can supersede an entry with a newer confirmed scan. Local scans do not write to the job database. A folder total alone does not establish that its parent has been measured again.

Use **Read saved size without scanning** on a subfolder to query its total and up to 4,096 immediate children via a running job, without enumerating live files. It requires terminal access but can use a read-only mount. Both this and index creation use a separate provider shell on rank zero, Linux, Python 3.9+ with SQLite and the mounted drive. No custom SSH keys are needed. Keep the app connected. Cancelling requests an interrupt in the separate shell. Check the last published summary after a disconnect. The in-app API scanner's pause, cancel-and-reuse and local discard controls are independent of this on-drive database.

**Settings → Appearance → Storage scans → Job-side indexing threads** defaults to 16. Choose between 1 and 256. Higher settings share the running job's CPU, memory and storage bandwidth and can slow other work. Start conservatively on busy drives.

The hidden `.ucloud_index` directory holds a private SQLite database, a summary and compressed subtree parts. Totals include all these files and the index directory. Each regular file entry contributes its logical length. Symlinks and special files are skipped. The scanner requires an exact mount without nested mounts. Directory entries and file totals stay in the job. The app receives aggregate measurements and child directory names. Local discard does not delete the on-drive index.

## Storage treemap

Use the grid icon in Files, **Storage breakdown** on a folder, or **Storage treemap** inside its size panel. The drive comparison includes quota information. Select a drive or folder to explore a level and close it to return. The app reads pages for the selected level, never the full database. Displayed area and percentages use known visible bytes. Hidden items, unknown sizes and partial readings can explain differences from the recursive total. Tiny entries are grouped under Other. Search the current level by filename or folder name, including entries without a known size. The list expands 50 entries at a time. Tap a breadcrumb to return to an earlier level without reading it again.

Maps follow changes to the workspace measurement store while open. A newer timestamped measurement for a path supersedes older data. The provider timestamp on a parent cannot certify a child's age. Up to 12 of the largest cached child folders get individual timestamp checks when exploring a folder. A nested job database query still requires an explicit read from the size panel. Opening a map never runs a job command.

## Folder sizes

The size dialog shows known measurements while it looks for running jobs. Choose **Use this device** to keep the scan local during lookup. If discovery times out, retry inside the dialog. Once you choose a destination a late reply cannot switch it. From a storage allocation, **Review drive scan** opens the workspace scope and member-drive options. Check scope before starting. The workspace scan can cover multiple providers.

When tasks overlap or space is limited, tap **Storage activity** for separate controls for the device queue, job indexing, automation and downloads. Issues are grouped by drive and reason. **Retry failed folders** reuses successful listings. Using a running job instead can scan the whole drive. If temporary job shutdown is unconfirmed, check Jobs. The cleanup receipt survives restart and the app retries with workspace access.

**Settings → Appearance → Storage scans → Maximum index age (minutes)** defaults to 60. Refresh reuses complete measurements within that window and scans missing, invalidated or expired branches. The last known result is still displayed after expiry. **This device** can scan just a folder. **Full rescan** bypasses reuse for the selected scope, including hidden files and Trash. Choose it for changes made elsewhere inside the age window, including files rewritten in place. Neither method provides a point-in-time filesystem snapshot.

You can navigate to Jobs, Settings, another folder or another workspace. Keep the app open and signed in for uninterrupted progress. Mobile operating systems can suspend the app. A full scan can take time and use mobile data.

For a batch, choose **Drives → Files → File tools → Rescan drive sizes**. Choose **This workspace** or **All connected workspaces** (including personal storage when accessible). Review **Prefer running jobs**, **Full rescan** and **Include member drives** and choose **Start scan**. The batch option starts from the current workspace’s member visibility setting and does not change it. Drive selection ignores search filters.

While a scan runs, use **Refresh size** again or **Queue scan** for another batch. The numbered list in the progress strip opens **Scan queue**. Its badge counts waiting requests. Remove a waiting request there or cancel the current one and let the next start once pending reads finish. Requests run in submission order and keep the workspaces and member filter chosen at confirmation. Exact duplicates are ignored. Overlapping requests such as a folder and its parent can both run. If the app closes, sign in with the same account on this device. Choose **Resume** on the progress strip to continue the interrupted request and its queue. No scan starts automatically. Completed drives and saved directory listings are reused. An interrupted or unsaved directory starts again at page one. Completed drive totals remain available after cancellation.

The app checkpoints the queue at scan boundaries, after the first listing, roughly every five seconds and when leaving the foreground. An unexpected exit may lose work since the last successful save. Folder paths, issue details and counts are stored in an encrypted local file. No file contents, credentials or pagination cursors are included. Preview sessions have no disk recovery. If a folder changed after it was scanned, use a fresh rescan to include those changes.

After cancelling or finishing outstanding requests, choose **Drives → File tools → Discard scan data** and confirm the workspace. This clears local measured totals, saved direct listings and retry data for that workspace. Files and provider quotas are unaffected.

**Settings → Appearance → Storage scans** controls manual scans on this device. Choose 1, 2, 3, 4 (default), 6, 8, 12 or 16 concurrent folder reads and 50, 100, 250, 500 or 1,000 (default) entries per page. Each request uses the settings in effect when it starts, including requests already waiting. An active batch keeps its settings throughout. More concurrent reads can help with many folders. Large pages reduce round trips in wide folders. Reduce the values for timeouts or throttling. Normal browsing and quick estimates are unchanged.

The progress strip shows the current workspace and drive, their positions in the batch, and file and folder counts. The total tree size is unknown while scanning. **Pause scan** stops the queue after outstanding reads drain. Use **Resume** to continue it here or after reopening the app. **Cancel scan** abandons the current request and keeps fully listed folders for the next refresh within the maximum age. Matching metadata is required. An incomplete page, a missing timestamp or a failed listing requires a new listing from page one. A completed parent listing can contribute direct file totals while its children are checked independently. The app never publishes the cancelled drive as a complete measurement. The app scans one drive at a time with the configured number of concurrent folder reads, keeps each folder’s pages in order, continues after a failed drive and lists failures under **Issues**. Closing the app pauses work. Explicit cancellation prevents resuming that request. Device scans only read UCloud files. Confirmed job scans also maintain the on-drive index.

The result shows the estimated logical file size, the latest UCloud total from the listing and the completion time. When the provider identifies Trash, the result splits out its contribution. Moving files to Trash can leave bytes on the drive. The scan does not empty Trash or change availability or accounting. Files may change during traversal, and providers can omit inaccessible entries.

**Scanned** marks a manual total. The app remembers the drive and every scanned subfolder on this device, separately for each server, account and workspace. There is no folder-count limit. Display, size sorting and drive comparisons use the latest measured total for each path across navigation, refreshes and restarts. Memory and local storage grow with the number of folders. Preview estimates stay in memory.

A newer successful manual scan or a newer timestamped **UCloud scan** for the same path replaces that total. Refresh checks visible indexed folders without walking the tree again. A modified date, file operation or fresh listing alone cannot replace a measurement. If the provider supplies no reliable scan time, use **Refresh size** again after changes. Scanning a child does not remeasure its parent. **Drive size** and **Folder size** show the source and time. **Use UCloud size** explicitly discards the selected estimate and results still tied to that scan.

### Device scan recovery

**Issues** lists skipped paths and safe failure details, including the page and number of entries received. A partial scan preserves completed sibling measurements and the previous complete total. A 502 does not prove a folder is too large.

* Temporary listing failures get up to three short retries after 1, 2 and 4 seconds. The scanner reduces the affected folder's page size through 500, 250, 100 and 50 entries, always respecting your lower setting. It never changes page sizes mid-cursor. A repeatedly failing continuation restarts from page one on the next pass.
* Parallel reads drop during failures. Three distinct failing folders within 30 seconds trigger a 30-second cooldown for that provider, followed by one reader. After 12 successful pages a reader can be added up to the configured limit. If the provider is unknown, the cooldown is scoped to the workspace and drive.
* Other queued scans can finish first. Transient failures get another pass after 30 seconds, then 2 minutes and 10 minutes after the preceding failed pass. Permission and missing-path failures require manual retry. Reused work is subject to the maximum age. Device settings stay unchanged.
* The encrypted recovery journal retains the retry round, due time, affected folders and reduced page limits. **Issues → Pause automatic retries** suspends future passes. After reopening, sign in with the same account and use **Issues → Resume automatic retries** or retry immediately. The app does not run scans while closed. Dismissing the result discards the retry plan.
* **Issues → Scan with …** appears for a verified running job in the same workspace with the whole drive mounted writable. The app checks again after confirmation. The provider can still refuse terminal access or the drive can become read-only. In those cases the device retry remains available. A job scans the whole mounted drive even when only a subfolder failed. **Full rescan** replaces unfinished job progress. This option never launches or stops a workload.

Choose **Issues → Retry failed folders** before dismissing the report, even after reopening the app. This retries all incomplete listings in that result, across workspaces, starting at half the current parallel read limit. It reads a failed folder again from page one and lists newly discovered folders. It reuses successful listings and recalculates parent totals, including Trash, without counting earlier pages twice. A missing file size requires rereading the containing folder. Errors listing the drives themselves or saving results have no folder to retry. Only scans started on a build that supports checkpoints can be recovered after restart.

**Overview**, **Resources → Allocations** and **Drives → File tools → Compare drive sizes** use the same storage panel. Opening the comparison requests fresh UCloud accounting data.

* **Reported usage** uses the wallet’s `totalUsage` (local usage plus usage passed up from children), falling back to a labelled workspace-only value if available. The card can show overage even when **Counted against quota** (`activeUsage`) stops at the limit. UCloud may report accounting changes later.
* **Scanned usage** sums measured drive roots matched by workspace, provider and product category, without adding their subfolders twice. Coverage and measurement time refer to the current drive listing. Open Drives once after upgrading from 3.5.0 to associate existing measurements with storage categories. Excluded member drives, shared content and unreported entries can cause differences. A **Partial scan** shows only bytes counted in incomplete roots. Never add that value to the complete measurement.
* **Quota** uses active quota when supplied. **Maximum usable** shows the provider’s separate allowance. File estimates cannot establish quota availability. **Storage breakdown** shows the provider index and its own update time.

In **Drives → Files → All drives**, use **Sort** to order drives by name, modification date or total size in either direction. The app checks up to four visible drive roots at once. Choose **Drive size** for exact bytes. The drive list and the contents of folders have independent sort orders. Both remember the field and direction on this device for each server, account and workspace, including the personal workspace. Changing folders keeps the file order. A new workspace starts with **Name · A to Z**. The preferences contain no drive names or paths. Preview data uses session-only choices.

In a project, turn off **Show member files** to hide member drives, including your own, from the drive and trash lists and their recent folder shortcuts. This preference is saved locally per account and project. Access permissions and job folder selection stay unchanged.

Open a drive. A folder marked **total** includes files in subfolders. Its menu includes **Folder size** for the exact byte count. Use **Sort → Size · largest first** or **Size · smallest first** to compare folders and individual files. Unknown sizes appear below measured entries, including empty folders.

If the provider omits a total, choose **Calculate size** on one folder or **Calculate missing sizes** above a size-sorted list. This reads directory listings, including hidden files. UCloud may serve cached totals. The app skips subtrees with reported totals. Cancel stops further reads. Incomplete results stay unavailable. A manual refresh or leaving the folder discards these quick calculations. Explicit rescans follow the separate rules above.

## Appearance and navigation

Use **Settings → Appearance** or the appearance icon on the sign-in screen. **Automatic** follows the system. **Always light** and **Always dark** override it on this device. The setting persists across sign-outs.

Use the workspace name in the sidebar or navigation drawer to search by name or project ID. The current workspace appears first. From Dashboard, choosing a workspace opens its Overview. Inside a workspace the app keeps the current tab when available. Job and grant editors stay in their own workspace while open.

**Access** and **Settings** stay pinned above the account identity. On phones use **More**. Each page remembers its own last tab during this session. Choose the identity to open **Settings → Account** directly for workspace role, sign-in tokens and sign-out. Confirming sign-out leaves SSH keys, saved drafts and running jobs alone. Close the page to return to the current workspace view.

Dashboard opens after sign-in. It combines your personal workspace and accessible projects. Agent access has its own [explicit workspace selection](agents.md).

- Use **All workspaces** to narrow the dashboard without switching the sidebar workspace. The list icon opens the workspace directory, including projects with no active jobs.
- Choose **Running**, **Queued** or **All**. Counts reflect the scope, **Mine** and search. Search by job name, ID, app, machine, project, owner or public IP. The density button switches between compact and expanded rows.
- Select a job to open it in its own project. Back retains the filters. Expand the row for technical details and a link to the workspace.
- Select an allocation warning to inspect balances at or above 90% usage. An incomplete check is shown separately.
- **Start app** on the dashboard asks where to run the job before opening setup. Inside a workspace it uses that workspace. Review does not submit a job.

## Working with jobs

Use **Details** for the full job view or **Addresses** for connection information. **All jobs** on Overview opens the unfiltered active list. Active and Past share the same search and workspace selection. In Past, select an outcome or enter a search term to enable **Search all older jobs**.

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
- Open **Output** to read the recent log. The job name, status and available actions stay above the detail views. On small screens scroll the action row sideways to reach additional controls.

On Mac, use ⌘1 for Dashboard, ⌘2 for workspace Jobs, ⌘F to search and ⌘R to refresh. Narrow layouts use the navigation drawer.

## Workspace Jobs

Use **Switch workspace** above the job filters. With multiple workspaces, select **All workspaces** to stay in Jobs and combine the accessible workspaces. This leaves Dashboard filters intact. Details, connections and reruns use the source workspace. Starting a new job in this view asks for a destination.

**Active** shows counts for All, Running and Queued within the search. **Past** filters the loaded pages by outcome. Switching between them preserves the workspace selection, search, separate status filters and loaded history. Open a running job for **Overview**, **Telemetry** and **Output**. Queued jobs show the queue and configuration until they start.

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

Check the app version, machine, number of nodes, duration, name, hostname, SSH, startup inputs and folders. Use Advanced settings for structured inputs. Recheck writable folders because they still point to the source paths. The editor keeps available public IPs and links, lists unavailable or unverifiable bindings as exclusions and checks availability again before launch. It never detaches a resource from another job. If the machine is unavailable, choose a replacement. **Review launch** shows the target workspace and draft. **Cancel** returns to editing. Only **Start job** submits a new job. Running processes and filesystem snapshots are not restored.

## Automatic refresh and recovery

Open **Settings → Appearance → Automatic refresh**, or search Quick find for **Automatic refresh**. The default is **2 minutes** to balance freshness and network use across many workspaces. Choose **Manual only**, **30 seconds**, **1 minute**, **2 minutes**, **5 minutes** or **10 minutes**. The setting takes effect immediately and stays on this device. Demo settings are separate. Manual refresh, notifications and live telemetry remain available independently.

Scheduled updates run while the workspace is visible in the foreground. They skip open dialogs and busy screens. In Drives, the timer refreshes the idle Files or Trash listing and leaves active selections and transfers alone. If the workspace directory is unavailable, the dashboard keeps your filter and search. Use **Retry** to recheck access. When the directory confirms a project is gone, the app removes its cached data and explains the change if it was selected.

The dashboard loads up to three workspaces concurrently, prioritizing activity before balances. All-workspace Jobs skips wallets. Running jobs trigger address lookups. A balance failure leaves the job list available. Drives uses the header refresh button or ⌘R on Mac and Ctrl+R elsewhere. The listing refresh keeps the path, order and still-valid selection. **File tools** contains path and size actions. The arrow beside the sort field indicates direction.

For an unconfirmed submission, use **Check Jobs** or **Check sent applications** to inspect the original workspace. Compare the ID, settings and request details. A similar name or an empty result cannot establish delivery. Neither check resubmits.

During refresh, data from previous successful reads may still be visible. A plus indicates incomplete totals and a dash indicates no confirmed count. Open the incomplete indicator for affected workspaces. Queue counts only cover jobs visible to your account.

### What updates live?

With automatic refresh enabled, UCloud listens for changes over a WebSocket. System notification permission is optional. Job changes update the affected dashboard workspaces when the job IDs are known. A new job with no known workspace triggers an activity check across the dashboard. Low balance and grant decisions refresh visible balances. Project changes prompt an access check. Successful scoped tasks can refresh an idle file listing. The app batches nearby events and defers updates while busy.

The interval covers changes the stream misses, including events suppressed by server preferences. **Manual only** disables both scheduled and event-driven page refresh. System alerts, individual job telemetry and streaming file searches remain independent. Closing the app ends the connection.

## Job controls and alerts

On phones, open a job and tap **Actions** to find Adjust time, Clone, Assistant and job management. SSH and Web stay directly visible when available. Wider views show direct buttons. Choose **Stop job** or **Cancel queued job**. Check the workspace and numeric ID, especially if several jobs have the same name. The app checks again after confirmation. A submitted stop can take time to appear. If the response is lost, **Check job** reads the latest state without sending another stop. Agent requests identify their origin and request reference. A queued job that starts before confirmation requires a fresh review.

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

The embedded terminal remembers device zoom and the minimum grid. After connecting it saves the SSH username and authentication method in secure storage for the same account, job and endpoint. Use **Host trust → Reset job login** to clear that login choice. Saving a private key still requires explicit opt-in.

### Desktop terminals

All three desktop platforms offer **Embedded terminal**. Linux and Windows default to it. On macOS choose it in the same list as Terminal and iTerm2. Use the physical keyboard, drag to pan, scroll vertically, Shift-scroll horizontally and Ctrl-scroll to zoom. Double-click to reset the view.

For external SSH on Linux, **System terminal** tries x-terminal-emulator, GNOME Terminal, Konsole and xterm in order until a process starts. On Windows choose **Windows Terminal** with the Windows OpenSSH client installed. Both use separate arguments for the validated destination and standard tmux. If the external client is unavailable, choose the embedded terminal or copy the reviewed command.

### Embedded SSH on all five platforms

Choose **Embedded terminal** and select plain SSH, standard tmux, or **tmux -CC**. Use **Continue to login** to review the address and enter the SSH username and authentication method. These are SSH credentials, separate from UCloud sign-in. On first connection verify the SHA-256 host fingerprint independently. A changed key blocks the connection. After verifying the change, **Host trust → Forget host fingerprint** removes just the pin. The next connection asks for verification again.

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

In **Access → SSH keys**, **Registered on UCloud** shows public registrations for the account. **On this device** shows saved pairs and whether UCloud recognizes each public key. The shorter phone labels are **UCloud** and **This device**. If the registration check fails, choose **Check registration** to retry.

**Generate device key** creates a P-256 pair on Apple devices or Ed25519 elsewhere. **Import key or backup** accepts a file or pasted private key as well as encrypted UCloud backup files. Supported keys include RSA-4096, Ed25519 and NIST P-256, P-384 and P-521 ECDSA. Every platform accepts unencrypted OpenSSH keys, traditional RSA or EC PEM with AES-CBC or 3DES-CBC, and PKCS#8 PEM with PBES2, PBKDF2 and AES-CBC or 3DES-CBC.

For a **passphrase-protected OpenSSH key** (single key, bcrypt with AES-CTR or AES-CBC), import directly on macOS, Windows, Linux or Android. On the Mac the system OpenSSH tool accepts a single line of up to 1,023 UTF-8 bytes. For iPhone or iPad choose **Receive SSH key** and **Send key** on the importing device, or restore its encrypted `.ucssh` backup. iOS explains these options before asking for any OpenSSH passphrase. Import limits include 256 bcrypt rounds and two million PBKDF2 iterations.

Enter the passphrase during import and review the fingerprint. The app keeps the unlocked key in device secure storage. It leaves the original file unchanged and does not save the passphrase. Ordinary SSH use needs no additional verification. The app derives the matching public key. Both generated and imported pairs offer the same actions.

- **Copy public key** copies the matching OpenSSH public line. **Register on UCloud** asks separately before sending just that public key. Registering authorizes the key across your UCloud account.
- **Export private key** creates a password-protected `.ucssh` backup. Enter and repeat a passphrase of at least 12 characters, verify your identity with the device and save to a new file. On mobile choose a trusted destination in the share sheet. Store the passphrase separately. To restore, choose **Import key or backup**, enter the passphrase and check the fingerprint.
- For OpenSSH outside the app, [the offline converter](../tool/ssh_backup.py) requires Python with `cryptography` and `bcrypt`. Run `python3 tool/ssh_backup.py backup.ucssh new-key` in a terminal and enter the passphrase at the prompt. The new OpenSSH file uses the same passphrase. The converter refuses to overwrite an existing destination.
- **Send key** transfers a copy using paired devices. Export and sending each require fresh device verification. On Linux use the packaged app with its polkit policy and a desktop authentication agent. Canceling verification or an unavailable authentication service blocks the copy. Normal SSH use, including reconnects, does not request this verification.

Saved pairs migrate automatically on first access, one account at a time. After migration, listing keys reads the public index. Keys saved only for a specific address migrate separately when that address is opened. Use **Host trust → Forget saved identity** to remove the address-specific copy. This preserves the pin, job preferences, device library and public registration.

#### Transfer a private key

Start in **Access → SSH keys → On this device** or **Access → Connect devices → Send / Receive → SSH key**. Use version 1.0.6 or later on both devices.

1. Choose **Receive SSH key** on the destination. Keep the public pairing code and pairing ID visible.
2. On the source choose **Send key** on a saved key. On a desktop you can instead choose **Send key file** and pick the private file without saving a second local copy.
3. Scan the pairing code with macOS, Android or iOS. For Windows, Linux or a missing camera, choose **Copy pairing code** on the receiver, move that public text between your devices and choose **Paste pairing code** on the sender.
4. Compare the pairing ID directly on both screens. If it matches, choose **Send encrypted key** and verify your identity. This gives the other device the same SSH access.
5. On the receiver tap **Receive encrypted key**. Scan the sender’s QR or use **Copy encrypted transfer** on the sender and **Paste encrypted transfer** on the receiver. Only move the app’s encrypted text between devices. The raw private key is never needed for this step.
6. Compare fingerprints, then choose **Save key**. For a running job use a key it already accepts. **Register public key** asks separately before authorizing a key across the UCloud account.

The transfer limit is 8 KiB. Large codes repeat. Watch the frame count and use Slow, Pause or the frame arrows on the sender as needed. Each code closes after 150 seconds. The receiver expires after three minutes and accepts one opening attempt. Pair again if interrupted.

Select **Embedded terminal → Continue to login → Private key** and check **SSH identity**. A single device key is suggested unless a host key credential is already saved. Check the server’s own fingerprint separately. The web interface has its own keyboard.

Saved device identities survive sign-out. **Delete local key** removes that local copy. To revoke access, remove the public key in UCloud and check the affected hosts. Every copy of the same key shares its authorization.

### External mobile clients

On iOS, **Blink Shell** copies the command and opens Blink for pasting. Use a release that supports the [Blink URL scheme](https://apps.apple.com/us/app/id1594898306). To target **Termius**, create a shortcut named **Open Termius** with an **Open App** action pointing to Termius. The client copies the command and [runs the shortcut](https://support.apple.com/en-is/guide/shortcuts/apd624386f42/10.0/ios/27). **Default SSH app** sends an SSH link to the registered iOS handler.

On Android, choose **ConnectBot** or **Termius**. The app directs the address to that package. If the receiver only supports opening its home screen, use the displayed command for manual setup. SSH links carry only the username, host and port. For tmux, paste the copied tmux command after login. External clients handle authentication independently.
