---
type: User guide
title: Beginner, Advanced and Expert modes
description: Choose how much detail to show and reveal additional tools as needed.
---
# Beginner, Advanced and Expert modes

Change **Settings → Appearance → Interface detail** at any time. Alternatively, search Quick find for **Interface detail** or use the sliders icon in Help & guides. The same choice applies across workspaces on this device. Each signed-in account and the offline demo have separate preferences.

**Expert** keeps the familiar interface on existing installations. The first welcome card offers all three choices with **Beginner** preselected. The app remembers the welcome choice through sign-in. An existing account preference takes precedence.

## What appears by default

Each column adds to the preceding column. Availability still depends on the active account, project role and provider.

| Area | Beginner | Advanced | Expert |
|---|---|---|---|
| Jobs and Overview | Active and past jobs, cross-workspace view, filters and sorting, rerun, connect, stop, adjust time, individual GPU charts and logs | Job selection, machine identifiers, chart filters and application catalog | Private apps, repositories, stacks and VMs |
| Launch | Guided launch, job script, folders and required inputs | Full editor by default, saved settings, provider connections and optional modules | Parameter files, workflow loading, optional workflows, initialization and JSON editor |
| Drives | Files, Favorites, Shared, Trash, search, sort, recursive sizes, uploads, downloads, move, share and restore | Multi-select, bulk actions, archive creation and extraction, invitation links, synchronization, transfers, start job from folder, folder tabs and storage breakdown | Group access, sensitivity, provider terminal and sync recovery |
| Project and Resources | Members, balances, expiry, guided application, renewals, grant applications and history | Member tools, invitations, groups, subprojects, usage, AI and CSV export | Project settings, networking, licenses and pricing |
| Access and Settings | Keys, device pairing, existing tokens, notifications and preferences | Token creation, custom alerts, terminal options, providers, background tasks and job reports | Agent access, service tokens and private key export |
| Assistant | Chat, examples, history, attachments, model setup, tool summaries, review and consent | Workspace chat, on-device model downloads and context usage | Custom endpoints, custom model downloads, context limits and detailed tool receipts |

## Job cards

Beginner and Advanced use compact cards on Dashboard, Overview and Jobs. The job name opens full details. SSH and Web open connection options where available. Expand one card using the down arrow for the job identifiers, hardware, cloning, time adjustment on running jobs, and addresses or queue information. The up arrow collapses that card. Cross-workspace lists retain the workspace and available owner information. Advanced also shows the job number and product on compact cards.

On Dashboard, toggle compact or expanded rows. On Overview and Jobs → Active, open **Section tools** (•••) and choose **Expanded job cards**. The app remembers this layout across those views for the current account and mode. Expert starts expanded. Past jobs use shorter summaries in simplified modes and retain Settings and Review & rerun.

## Reaching additional controls

Use **Section tools** beside the tabs to see destinations under **More tools** and **Expert tools**. Selecting Applications opens that tab alone. Returning to Active preserves the card layout. Options such as multi-job selection and additional file actions apply only to that section. In Access, select Agent access directly from this menu. In Settings, the menu offers additional account pages, notification rules or model options where applicable.

Editors, the embedded terminal and Assistant still have local **Show more** controls. Expanding one of those editors keeps entered values and leaves workspace navigation unchanged.

Quick find can open a hidden destination directly. For example, search for **Stacks**, open the result and return to **Active**. Stacks disappears from the tab row again. A selected destination stays visible until you leave it. A running Agent access session remains reachable in Access. The modes do not change sharing grants, workspace permissions, MCP confirmation policies or credential protection.

Active filters, existing custom or local model providers and saved chart choices remain accessible. Required modules, selected optional inputs and existing initialization scripts stay visible. A workflow with incompatible settings offers recovery even when the workflow loader would normally be hidden. Desktop selection shortcuts continue to work in all modes. Clones and agent launch proposals retain the full editor for review. Job costs, access warnings, failure receipts and confirmations still apply. Some advanced actions remain accessible in context, including required provider setup and editing specialized job inputs.

## Tests

[Mode fixtures](../test/interface_detail_test.dart) simulate switching modes through Appearance and keyboard search, opening hidden tabs, restoring the preference after recreating Home, keeping separate users and demo preferences, and expanding a guided launch without losing entered text. They also check independent Drives and Access expansion, grouped navigation, file menus, local model availability and required or already configured job inputs. The [guide fixtures](../test/guides_test.dart) exercise the welcome choice. Platform variants use the Flutter test host.
