# AI Playground, Workspace chat and Assistant

[3.1.0 roadmap](TODO.md) · Source review of DFM UCloud 3.0.0 and official upstream 490faeb63f. Provider availability may vary.

**Which should I use in 3.0.0?** For UCloud jobs, allocations and grant drafts, choose Assistant. For existing provider conversations, choose Resources → AI → Workspace chat. For attachments and media tools, use the web Playground where supported.

The comparison below uses 3.0.0 as its baseline. See the [3.1.0 implementation review](TODO.md#implementation-310) for the local changes and outstanding checks.

## What changed in the local 3.1.0 build

From Resources → AI, a locked allocation offers a workspace change and a retry. Eligible applicants can apply for resources. Personal Assistant remains available. A provider failure links to connection settings. Workspace chat → Choose model for new chat opens the model list without sending anything.

With a synthetic connection loss immediately after one prompt, both clients sent exactly once. Upstream reconnected automatically with an empty composer. Flutter let the user check delivery and restore the draft. Both clients sent the same denial for the same provider internet request. The [paired comparison](REVIEW-3.1.md#paired-observations) exercises the official web codec in both directions. No live provider was used.

The [recovery tests](test/provider_recovery_test.dart) cover restoration after backgrounding, a locked allocation, an account switch, new conversations, stale models, unrelated stream events, changed provider, one stop per active response and provider confirmation before leaving a deleted chat. The [Assistant matrix](test/assistant_matrix_test.dart) checks eight tasks with one and eighteen workspaces. Model decisions are scripted there. See the [separate local model results](wiki/assistant-scenarios.md) for quality limitations.

The [document fixture](test/provider_upload_test.dart) selects a PDF from the next page of a Drive. Both clients sent the same converted text in the [paired comparison](REVIEW-3.1.md#paired-observations). The app requests removal of the uploaded source after conversion and sends the filename and text without a provider link. A second open chat cannot claim the first chat’s files. The app asks for a fresh attachment after an hour.

The [phone layout fixture](test/workspace_300_test.dart) checks all ten request options against the binary messages, supplies matching provider responses on reconnect and checks the restored controls. Clearing the system prompt sends an empty string. A reasoning option removed by the provider while the menu is open sends nothing. The same file tests handing just the selected text to Assistant, editing the draft without a configured model and returning to the thread without sending.

The [workflow fixtures](test/review_workflows_test.dart) check that a conversation locator cannot cross accounts, projects or providers. They also check pasted image signatures and block expired or malformed permission requests. The [macOS, iOS simulator and Android emulator integration test](integration_test/review_310_test.dart) verified the comparison and restored a synthetic prompt after disconnection with one send in total. The provider chat supports exporting media and transcripts to Drives and starting an edit from an image. The personal Assistant accepts reviewed text from Drives or a device file. These are separate destinations. Selecting a file never gives the provider access to MCP. Last-query estimates use the model that produced the response. A mixed-model session with only aggregate counts has no reliable session estimate. Pricing uses provider microcredit rates and distinguishes missing cached rates from zero. It does not reconcile media or a complete invoice. Setup examples omit private prompts and credentials. See [AI01–15](REVIEW-3.1.md) for missing checks.

| Task | Where to look | What to check with synthetic data |
|---|---|---|
| Choose a provider | Resources → AI → Models | Look at the workspace, provider, modality, context and pricing before opening a chat. Unpriced data must remain distinct from zero. Client setup examples use a separate inference key placeholder. |
| Compare models | Models → choose a model → Compare models | Compare context, capabilities, benchmark descriptions and scores, and unit prices across eligible providers in the selected workspace. A zero score remains visible. The same model name on two providers stays comparable when a third is offline. A repeated name within one catalog marks that provider unavailable. |
| Save an unsent prompt | Workspace chat → Actions → Save text locally | Saved prompt lets you review, append, restore or delete the local text. The device copy excludes attachments and is scoped to the account, workspace, provider and conversation. |
| Recover after interruption | Workspace chat → Reload without resending | Review the previous prompt and file names. Verify delivery before sending. The app discards attachment links from the composer. It keeps scoped cleanup records for unfinished uploads on this device. Once delivery is possible it no longer offers to remove those files. |
| Continue a provider thread | Workspace chat → select thread | Check the last conversation marker and confirm the provider and model at the top. The app checks entitlement before connecting again. Use the menu for Usage, Settings, Choose model, Rename and New chat. Drafts restrict actions that could lose work. |
| Add context | Attachment menu → This device or Drives | Review the file and upload destination. Desktop also accepts dropped files. Mobile users can select a photo or take one. Clipboard images are previewed before upload. Reopening Workspace chat offers reviewed removal of unfinished uploads. A locked cleanup store prevents a new upload. Conversion can send data to the provider before the prompt is sent. |
| Work with media | Image prompt or Transcribe audio | The [media fixture](test/provider_transcript_test.dart) checks image reuse, expiry during edit confirmation, transcript preview, speaker label consent and invalid JSON on all five target settings. Native export still needs device checks. |
| Inspect tool activity | Provider response → tool details | Check command results and timeouts. The prompt shows the requesting site. Approval applies to future requests in this conversation. Use Actions → Block internet access to request a block. Past requests may already have run. Unsupported parts are marked and excluded from Assistant drafts. This decision applies to the provider thread, independently of Assistant permissions. |
| Tune replies | Workspace chat → Actions → Settings | Set streaming, output length, temperature, top P and a system prompt. Reasoning appears for models that advertise choices. Expand Advanced settings for penalties and log probabilities. If the thread, connection, model or edited value changes, reopen Settings before applying it. |
| Ask about jobs | Draft in Assistant | Review and minimize the excerpt, check the destination model and MCP access, and edit before sending. Provider chat history and personal Assistant history stay separate. |

[AI01–AI15 implementation and evidence](REVIEW-3.1.md#ai) lists the remaining tests, including interrupted uploads, changed destinations, mobile capture, provider accounting and offline model quality. None of these local checks sends a request to a live provider.

The [isolated upstream comparison](REVIEW-3.1.md#paired-observations) showed both clients preserving zero versus nonzero benchmark scores. The new comparison also distinguishes a missing rate from a free one. The [21-prompt Gemma replay](wiki/assistant-scenarios.md) identified residual tool-selection failures, including scheduled maintenance.

## AI01 · Choose where inference runs

- **Web Playground** — UCloud provider models
- **Workspace AI 3.0.0** — Provider chosen from AI wallets
- **Assistant 3.0.0** — UCloud AI, OpenAI-compatible URI including local servers, downloaded GGUF, supported Apple models
- **Proposed for 3.1.0** — Preserve Assistant choice. Always show the actual destination

## AI02 · Find a model

- **Web Playground** — Search, capabilities, documentation, context, benchmarks and modality prices
- **Workspace AI 3.0.0** — Model list, provider, capabilities, context, input/output pricing and example
- **Assistant 3.0.0** — Endpoint model list or ID, presets and custom Hugging Face ID
- **Proposed for 3.1.0** — Share model facts and show effective availability, including missing permissions

## AI03 · Pay and store

- **Web Playground** — Project AI and file storage requirements, access application
- **Workspace AI 3.0.0** — Wallet selection and storage notice, limited failure guidance
- **Assistant 3.0.0** — Inference allowance or supplied key, external billing or device inference. MCP workspace is independent
- **Proposed for 3.1.0** — Show payer, storage and action scope before sending. Never infer one from another

## AI04 · Conversations

- **Web Playground** — Provider threads, open, new, rename, delete
- **Workspace AI 3.0.0** — Corresponding UCX events and thread listing
- **Assistant 3.0.0** — Separate local history, drafts, rename and delete
- **Proposed for 3.1.0** — Resume the same authorized web thread from another device. No silent merging

## AI05 · Compose and recover

- **Web Playground** — Text, streaming, stop, regenerate and state rehydration
- **Workspace AI 3.0.0** — Text, live updates, stop and retry. Disconnect directs the user to reopen
- **Assistant 3.0.0** — Text, stop, Markdown, examples, desktop keyboard and context feedback
- **Proposed for 3.1.0** — Share composer behavior. Reconcile partial and final responses before offering retry

## AI06 · Add inputs

- **Web Playground** — Picker, paste, drop, text, convertible documents, images, audio and video subject to capability
- **Workspace AI 3.0.0** — Composer sends an empty attachments list
- **Assistant 3.0.0** — Text composer without a general attachment pipeline
- **Proposed for 3.1.0** — Close workspace gap first. Add explicit selection from Drives and device for both where supported

## AI07 · Media tools

- **Web Playground** — /image, generated and edited images, gallery and downloads
- **Workspace AI 3.0.0** — No equivalent media controls
- **Assistant 3.0.0** — No dedicated image workflow
- **Proposed for 3.1.0** — Support provider generation and edit results with source and revised prompts, download and save to Drives

## AI08 · Speech

- **Web Playground** — /transcribe, optional speaker labels, timestamps, transcript and JSON download
- **Workspace AI 3.0.0** — —
- **Assistant 3.0.0** — —
- **Proposed for 3.1.0** — Add audio and transcript cards, supported follow-ups and export

## AI09 · Provider tools

- **Web Playground** — Command and web-fetch traces, internet approval, output and error details
- **Workspace AI 3.0.0** — Tool name/status and current-thread Allow/Deny prompt
- **Assistant 3.0.0** — Different MCP tool family with expandable receipts
- **Proposed for 3.1.0** — Render provider events separately. Never translate a provider command into a local shell action

## AI10 · Operate UCloud

- **Web Playground** — No equivalent first-party workspace MCP control surface found
- **Workspace AI 3.0.0** — No personal MCP grant
- **Assistant 3.0.0** — Scoped job reads and actions, reports, allocation comparisons, alerts and grant drafting
- **Proposed for 3.1.0** — Preserve the Assistant advantage. Keep mutations in reviewed native flows

## AI11 · Inspect results

- **Web Playground** — Structured provider parts, tool progress, partial content and media
- **Workspace AI 3.0.0** — AssistantReply for model text, limited part handling
- **Assistant 3.0.0** — Markdown, native job and allocation cards, tool results and receipts
- **Proposed for 3.1.0** — Reuse rendering primitives with source-specific adapters, safe links and accessible text

## AI12 · Tune requests

- **Web Playground** — System prompt, output limit, temperature, top P, penalties, streaming toggle, reasoning effort, logprobs and top logprobs where supported
- **Workspace AI 3.0.0** — First six settings via UCX, limited validation
- **Assistant 3.0.0** — Provider and model configuration, adjustable local context and adaptive prompt budgets
- **Proposed for 3.1.0** — Match supported controls in Workspace AI. Keep advanced controls collapsed

## AI13 · Explain usage

- **Web Playground** — Context, session and last-query input, cached input, output and reported token counts
- **Workspace AI 3.0.0** — Context shown on model details, no equivalent usage inspector
- **Assistant 3.0.0** — Prompt/context indicator and reply reserve
- **Proposed for 3.1.0** — Distinguish context occupancy, provider counts and estimated cost. Show unknown when unavailable

## AI14 · Connect another client

- **Web Playground** — Generated curl and guides for compatible clients, VS Code, OpenCode and Codex CLI
- **Workspace AI 3.0.0** — Example request and server details
- **Assistant 3.0.0** — Configure or test an endpoint for this app
- **Proposed for 3.1.0** — Add a scrubbed example matching the chosen settings, provider-specific setup and explicit token management

## AI15 · Work offline

- **Web Playground** — Provider-backed session
- **Workspace AI 3.0.0** — Provider-backed session
- **Assistant 3.0.0** — Local inference with installed models, subject to device support. Live tools still require access
- **Proposed for 3.1.0** — Test model-only use without network. Do not equate local inference with offline authentication or cached authority

## AI implementation and evidence

- [ ] **AI01–03 · Entry and entitlement.** Show two persistent labels, “Workspace chat” and “Assistant”, with concise storage and billing summaries. Link both from AI balances. Retain the current thread when switching views. Offer Switch workspace, Apply for resources or Configure provider according to the actual failure. Test personal, multiple projects, no storage, no AI credit, unavailable model and token-only access.
- [ ] **AI04–05 · Conversation reliability.** Scope by account, project, provider and thread. Build a synthetic UCX provider covering create, list, rename, delete, reconnect, out-of-order frames, app backgrounding, provider restart, partial stream, regenerate and stop. Rehydrate settings and in-flight output. Ignore late responses from another conversation. Preserve unsent drafts. Never replay a send or tool call after ambiguity.
- [ ] **AI06–08 · Attachments.** Validate capability, MIME type, size and model changes before upload. Match text truncation warnings and conversion failures. Show per-file progress, cancel, remove and cleanup, including partial uploads. Support authenticated previews, expired downloads and missing files. For Drives selections show source, destination and whether a copy is created. Never send attachments or contents to a different endpoint by default.
- [ ] **AI09–11 · Tool trust.** Separate provider sandbox, internet permission and UCloud MCP approval. Show which service requested what, pending/running/completed/failed status, safe previews and truncation. Denial, revocation, expired grants, changed targets and duplicate proposals must fail safely. A URL allowance is not a grant to an MCP tool. Treat file contents, tool output and model suggestions as untrusted data.
- [ ] **AI12–14 · Developer view.** Validate ranges and token budget against selected model metadata. Round-trip through thread reload. Match latest and session usage to fixtures including cache hits, non-text billing and missing prices. Show whether counts are measured or estimated. Redact examples, logs, copied commands and diagnostics by default. Keep provider setup guides separate from enabling tools.
- [ ] **AI15 + Extra · Handoff.** Offer “Ask Assistant about this” from a job, usage report, grant or selected message. Preview exactly what moves, to which endpoint and under which workspace permissions. Start a new draft and wait for Send. Test cancellation, changed identity, insufficient scope and a local model too small for the excerpt. Never transfer an entire thread, credential, tool grant or file by implication.
- [ ] **Assistant regression suite.** Replay running-job comparison, queue explanation, GPU summary, threshold edit, launch review, duration adjustment, clone and renewal draft with 1 and 18 synthetic workspaces. Use a deterministic tool server and model doubles on every target, then representative installed local models where available. Score correct tool and project, complete evidence, missing-data disclosure, confirmation, no duplicate execution and graceful context recovery. Test natural paraphrases without hard-coded prompt routing. Record model-specific failures separately from UI parity.

## Source references

Upstream [model browser](https://github.com/SDU-eScience/UCloud/blob/490faeb63faaa2da519df168fa3206895dc00d12/frontend-web/webclient/app/Inference/Models.tsx), [model detail](https://github.com/SDU-eScience/UCloud/blob/490faeb63faaa2da519df168fa3206895dc00d12/frontend-web/webclient/app/Inference/ModelPage.tsx), [Playground](https://github.com/SDU-eScience/UCloud/blob/490faeb63faaa2da519df168fa3206895dc00d12/frontend-web/webclient/app/Inference/Playground.tsx), [thread store](https://github.com/SDU-eScience/UCloud/blob/490faeb63faaa2da519df168fa3206895dc00d12/frontend-web/webclient/app/Inference/ThreadStore.ts), [client setup guides](https://github.com/SDU-eScience/UCloud/blob/490faeb63faaa2da519df168fa3206895dc00d12/frontend-web/webclient/app/Inference/ConfiguringTools.tsx) and [UCX](https://github.com/SDU-eScience/UCloud/tree/490faeb63faaa2da519df168fa3206895dc00d12/frontend-web/webclient/app/UCX). Native [model and thread browser](lib/workspace_ai.dart), [Workspace chat](lib/playground.dart), [UCX subset](lib/ucx.dart), [Assistant](lib/chat.dart), [history](lib/chat_history.dart), [model settings](lib/chat_settings.dart), [results](lib/chat_results.dart), [tool contracts](lib/agent_schemas.dart) and [permissions](wiki/chat.md). A dash means no equivalent user control found in the reviewed client. Check the provider contract before enabling optional functionality.
