---
type: Architecture
title: Dart package and feature map
description: Library boundaries, screen ownership and the workspace refresh path in the 3.5.2 working tree.
---
# Dart package and feature map

One Flutter application package, `ucloud_app`, serves all five targets. At 3.5.2 the 253 Dart files in `lib/` comprise 104 library entry files and 149 parts. The largest library is [main.dart](../lib/main.dart) with 131 parts. A part shares private names and imports with its parent. A directory such as `ssh/` groups files but does not define a package or a privacy boundary.

## Where a change belongs

Examples below are relative to [lib](../lib). The right column lists collaborating libraries, including indirect dependencies.

| Area | Screen or adapter in the main library | Other libraries |
|---|---|---|
| Startup and sign-in | main.dart, account_setup.dart, token_login.dart | startup_lock.dart, browser_login.dart, credential_store.dart |
| Navigation and layout | home_layout.dart, home_navigation.dart | workspace_routes.dart, sections.dart |
| Workspace data and polling | home_data.dart, workspace_refresh.dart | workspace_directory.dart, workspace_controller.dart, workspace_loader.dart, refresh_policy.dart, live_refresh_controller.dart, live_changes.dart |
| All workspaces | dashboard.dart, jobs.dart | workspace_snapshot.dart, connections.dart |
| Jobs and launch | home_jobs.dart, job.dart, launch.dart | active_jobs_controller.dart, job_search.dart, job_inputs.dart, job_choices.dart, delivery_journal.dart |
| Allocations and grants | allocations.dart, grant_application.dart, grant_renewal.dart | allocation.dart, draft.dart, delivery_journal.dart |
| Drives | drives.dart, drive_sizes.dart, drive_rescans.dart, drive_scan_issues.dart, drive_index_ui.dart, drive_scan_options.dart, drive_cache_ui.dart, drive_automation_ui.dart, drive_treemap.dart, storage_panel.dart, drive_transfers.dart | scan_plan.dart, scan_discovery.dart, scan_issue_groups.dart, scan_queue.dart, storage_activity.dart, storage_entries.dart, job_index.dart, job_index_source.dart, index_manifest.dart, index_cache.dart, temporary_scan.dart, scan_automation.dart, storage_rescans.dart (scan_resume.dart, scan_retries.dart), scan_journal.dart, scan_reader.dart, scan_settings.dart, storage_scan.dart, scan_estimates.dart (scan_snapshot.dart), storage_map.dart, upload_receipts.dart |
| Assistant and MCP | chat.dart, chat_history.dart, home_sharing.dart, mcp_router.dart | transcript_store.dart, chat_engine.dart, sharing_controller.dart, agent.dart |
| Access and terminals | Connection setup and key selection | ssh/key_manager.dart, ssh/shell.dart, ssh/tmux.dart |
| Guides | Screen anchors and tour launch | guides/catalog.dart, guides/spotlight.dart, guides/wizard.dart |
| Monitoring | job.dart | observations.dart, sample_window.dart, telemetry_plot.dart |

## Feature controllers

Home creates one set of controllers for each signed-in view. No controller takes a BuildContext or an instance of Home. The UI keeps Flutter lifecycle checks, navigation, presentation, platform channels and consent dialogs.

| Controller | Owns | Test boundary |
|---|---|---|
| [SharingController](../lib/sharing_controller.dart) | Saved access, startup, expiry, revocation, disposal and failure outcomes. Restoration intersects the saved selection with available scopes. | [Fake server and store](../test/sharing_controller_test.dart). No port is bound. |
| [LiveRefreshController](../lib/live_refresh_controller.dart) | Task and notification invalidations, coalescing, blocked retries and deferred discovery. Manual mode clears pending work. | [Fake clock](../test/workspace_controllers_test.dart) and an injected asynchronous consumer. |
| [WorkspaceDirectory](../lib/workspace_directory.dart) | Current selection, title, personal scope, duplicate labels, fallback on removal and validation before replacement. | [Synthetic project lists](../test/workspace_controllers_test.dart). |
| [ActiveJobsController](../lib/active_jobs_controller.dart) | Active list cache, scoped selection, recent submission, ordering, status and detail lookup. [Job search](../lib/job_search.dart) is shared with Dashboard and Past. | [Fixture snapshots and date cutoff](../test/active_jobs_controller_test.dart). |

## Following a refresh

1. A manual request, timer or coalesced event reaches Home. The route and session identify the refresh scope.
2. WorkspaceController groups overlapping quiet reads and tracks source failures and last successful labels. WorkspaceLoader performs single-workspace reads. DashboardSnapshot manages the cross-workspace fan-out.
3. The Home adapters check the active request generation and account before applying results. A successful directory read can remove a workspace. A failed lookup cannot establish lost access.
4. The UI can offer previous labels for temporary failures. Labels are informational and cannot launch a job action.

## Remaining coupling

The 3.5.0 split reduced main.dart from 2,162 to 1,081 lines. The five home_* files are extensions. Across lib there are still 53 extensions on _HomeState in 49 files. They share the widget's mutable fields. When extracting more features, pass the narrowest typed input and callbacks required by the screen, keep widget lifecycle and context at the UI boundary and exercise state changes without a widget tree. Numeric tab adapters still exist. Creating separate pub packages would add little until these dependencies are narrower.
