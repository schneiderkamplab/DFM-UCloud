# UCloud app roadmap

## Reviewed screens

Work through each flow with before-and-after mockups at phone and desktop widths. Cover keyboard navigation, large text, loading, empty results, access restrictions and recovery from errors. Use synthetic data for previews and tests. See the [verification backlog](wiki/todo.md) for platform checks.

- [x] **Start, configure and review** — shared launch, clone and rerun editor with app and version choice, machine comparison, resource estimates, access and reviewed submission.
- [x] **Folders and advanced settings** — scoped folder browser, compact mount rows, writable default for new mounts, manual paths and validated two-section JSON editor.

## Screens 7–16

Phone and desktop fixture comparisons cover screens 7–16. Implemented in the shared Flutter client. Physical-device checks remain in the verification backlog.

- [x] **Stop and cancellation** — make the workspace, job, resource impact, confirmation and uncertain outcomes unmistakable. Include MCP-requested actions.
- [x] **SSH and Web connection dialogs** — review saved choices, embedded and external apps, tmux session selection, interface and rank, and private link handling.
- [x] **Embedded terminal** — review host trust, key selection, keyboard, scrolling, zoom, tmux controls, error recovery and log visibility.
- [x] **SSH keys and device transfer** — review import, generation, registration, pairing, scan progress, manual fallback and removal.
- [x] **Connect another device and saved tokens** — review workspace selection, expiration, partial success, QR privacy, replacement and revocation.
- [x] **Workspace navigation and account controls** — make the active project, signed-in identity, permissions and sign-out consequences clear.
- [x] **System alerts and service events** — distinguish permission status, email preferences, live delivery limitations and current or upcoming incidents.

## In-app chatbot using MCP

Implemented in the shared client. See [Assistant setup](wiki/chat.md) and [verification backlog](wiki/todo.md).

- [x] Add an optional chat screen across all five clients. Show the selected model, AI billing project and workspaces the assistant may access. Keep the billing project independent of the job destination.
- [x] Default to the **UCloud AI API**. Allow an OpenAI API-compatible endpoint URI and model selection. Validate the URI, show the destination before sending any project data and keep credentials scoped to their endpoint.
- [x] Offer **Paste token** and **Generate token** for UCloud AI. List projects with a UCloud AI allowance and show their remaining allowance when reported. Let the user choose the eligible project and confirm generation. Handle no eligible projects, expiration, revocation and insufficient permissions. Verify the supported inference and token issuance APIs before implementation.
- [x] Store credentials in platform secure storage. Keep MCP credentials, UCloud workspace tokens and model API tokens separate. Exclude secrets from prompts, history and logs.
- [x] Reuse the [MCP tools and permissions](wiki/agents.md) for project selection, jobs, allocations and machine availability. Provide plain-language answers to “What is running or queued?” and “What allocations do we have left?” Include workspace names, units, freshness and incomplete results.
- [x] Support requests such as “Start four jobs with these settings.” List planned calls and use the editable MCP review for each job’s project, machines, duration, parameters and allocation impact. MCP owns confirmation, including warned exceptions for starts, clones, stops and resource applications. Track request IDs, submitted job IDs, failures and uncertain outcomes without duplicate launches.
- [x] Test with synthetic MCP and model endpoints. Cover read-only scopes, project isolation, cancelled approvals, partial batches, timeouts, untrusted tool output and switching endpoints without forwarding secrets.
