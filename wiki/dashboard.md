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
