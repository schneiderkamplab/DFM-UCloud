---
type: User guide
title: Setup wizards and spotlight tours
description: Find setup checks, reopen a wizard and explore the interface safely.
---
# Setup wizards and spotlight tours

**Help & guides** appears near Settings and the account in the workspace menu. On phones, open More or the navigation drawer. Before signing in, use Help & guides on the sign-in page to choose a sign-in method or explore the offline demo.

## Getting started

After the startup lock and saved access checks, a new installation with no usable access offers browser sign-in, workspace tokens or the offline demo. The app avoids diagnosing unavailable secure storage or an offline check as missing access.

After sign-in the setup wizard checks for outstanding workspace token issues, an SSH key match and optional system notifications. It skips satisfied checks and offers individual skips. A key match compares the key type and public material, ignoring comments. It does not test the SSH server or guarantee access to existing jobs. If a check fails, retry it. Public registration still requires confirmation. Notification delivery depends on device permission and the app running.

Use **Getting started → Check again** to refresh the key status. **Run setup wizard** checks again and includes previously skipped needs. Opening a wizard does not register keys, submit applications, enable MCP or start jobs.

## Wizards

* Connect to UCloud, set up SSH access and connect another device.
* Launch a first job or connect to a running job.
* Transfer files between workspaces.
* Apply for resources or prepare a renewal.
* Enable notifications or configure resource alerts.
* Configure Assistant or MCP access.

The illustrated steps open the relevant existing controls. Completing a walkthrough records progress through the guide only. Check actual device readiness under Getting started. Inline suggestions are dismissible and shown once in relevant contexts, such as a first empty job list.

## Guided tasks

The following three workflows are optional. Open them from the feature itself or start with the illustrated introduction in **Help & guides → Wizards**. The introduction to file transfer opens Drives so you can select the sources. The other introductions take you into their guided editors.

### Apply for resources

In **Resources → Allocations** or **Grant applications**, select **Guided application**. Choose the active workspace. From your personal workspace you can also name a new project to request. An application for an existing project requires administrator or PI access.

Select eligible grant givers and check the conditions. Set the period and total amounts in the units shown for each provider. Answer required questions and choose **Review application**. Back keeps answers and quantities. **Full editor** shows all sections together. The original **Apply for resources** button still opens the full form.

### Launch a job

Choose **Start app → Guided launch**. Check the paying workspace. When starting without an app or file, use **Change workspace** before choosing the app if more than one workspace is available. Compare machines, set nodes and runtime, and check estimated usage and the remaining balance where available. Under **Job access**, name the run and choose whether to enable SSH. The readiness check compares public keys and does not connect to a host. Set folders, permissions and app parameters, then **Review launch**. Edit a section or switch to **Full editor** without re-entering values. Provider-managed apps still open their dedicated forms.

### Transfer files between workspaces

In **Drives → Files**, open a drive and use the item’s **Actions → Select**. Select additional items if needed, then **Guided transfer**. Choose Copy or Move on the same provider, or Transfer to provider for folders on a different provider. Use **Browse folders in** to switch workspaces and pick the destination.

The app checks both workspaces and the destination listing. **Change destination** keeps the selected sources. Decide what to do for each matching name. Replacement is offered only for eligible files. Cross-provider transfers keep originals and cannot overwrite a conflict. Review both paths and every decision before confirming.

## Prepare a renewal

Choose **Prepare renewal** in Allocations. If you already have the approved application open, choose **Renew this application** to start at step 2.

1. Choose an approved application in this workspace. Active funding appears first. For longer lists, search by application number, date or resource.
2. Select the funding periods you need. Check the credited amount and expiry for each. Upcoming periods and amounts from an earlier request without a linked credit require explicit selection.
3. Choose a suggested start date or **Custom start date**. Dates use UTC. Check any gap or overlap warning. When no expiry is available, the wizard stays open until you choose a date, go back or cancel.

**Open draft** takes you to the editable application. Check the amounts, answer the provider questions and review the terms. Submission is a separate action. See the [renewal fixtures](../test/grant_renewal_test.dart).

## Tours

Discover DFM UCloud introduces the workspace menu after setup or skipping it. Dedicated tours cover Dashboard, Jobs, the embedded terminal and tmux, Drives, Project, Resources, Assistant and Access. Job details and the embedded terminal also have their own help shortcuts.

The tinted background leaves the current control visible. Follow the outlined navigation control or use Next and Back. The tour intercepts interaction with other controls. Unavailable features use labelled examples. The terminal walkthrough from the library uses an inert example with no SSH connection.

Use **Jump to step** in Tours or resume from Getting started. The close button pauses a tour. Tour options include **Remind me later** (seven days) and **Don't show again**. Guides remain available manually. **Settings → Account → Reset guides** clears the current account’s local progress and this device's sign-in suggestions.

Progress uses device preferences before sign-in and a separate account scope afterward. It stores guide identifiers, step numbers, reminder times and dismissal or completion state. It contains no credentials, key material, job output or form answers.

See the [guide fixtures](../test/guides_test.dart), [native fixtures](../integration_test/platform_test.dart) and [verification record](state.md).
