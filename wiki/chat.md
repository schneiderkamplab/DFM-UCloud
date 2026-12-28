---
type: User guide
title: Assistant and MCP permissions
description: Configure an inference endpoint, choose billing and control which UCloud operations a model can request.
---
# Assistant and MCP permissions

## Manage chats (2.1.6)

Choose **New chat** to start a separate conversation. On wider screens, **Recent chats** stays on the left. On smaller screens, open **Chats** from the top bar. Select a chat to return to it or use its three-dot menu to **Rename** or **Delete** it. Deletion asks for confirmation and removes the draft too.

Unsent drafts stay in memory during the signed-in session. While Assistant stays open, each chat keeps its own messages, selected workspace and model context. All chats use the current MCP grant, including its workspace scope, tools, confirmation rules and original expiration. Starting, switching or deleting a chat leaves that grant unchanged. Earlier saved messages are for display only.

**Stop access** affects all chats. Changing permissions clears previous model context and interactive tool results across chats. Access also ends at expiry, when changing models, when leaving Assistant or at sign-out. A linked desktop grant remains under the desktop server’s control.

## Expand tool results (2.1.5)

In **Assistant**, configure a model and grant MCP access. Use the lightbulb beside the message field to open **Example prompts**. After model setup the lightbulb offers planning prompts even without MCP. Enabling MCP replaces them with categories for the enabled tools. For example, grant drafting and local rules require their own permissions. Selecting an example appends it to the current draft. Edit or remove it before pressing Send. The [scenario checks](assistant-scenarios.md) describe model limitations.

For lists across projects the assistant can request active jobs in one call. Check individual workspace results for ownership and scope. With more than five approved workspaces, the embedded model looks up workspace names and IDs on demand. If its first response reaches the generation limit, the app discards the entire response and retries once with basic read-only tools. The retry cannot perform writes. This leaves your access settings unchanged. MCP checks each workspace against your grant. Long conversations or large tool results can still exceed the context window.

Active job summaries pair workspace names with up to four IDs. Expand a card for job names, ownership, application, machine, nodes, hardware, queue position and expiry when returned. The client matches these fields by workspace and job ID from the same read. Local display does not grant the model additional access.

Expand a tool call to see its result independently of the model's answer. Open **Tool receipt** for the underlying text summary. The panel shows what the tool returned at that point in the conversation. Expandable calls expose activity and evidence, never private model reasoning.

| Result | What to look for |
|---|---|
| Jobs | State, ownership and job buttons. Open a job to fetch its current details. |
| Workspace comparison | Running and queued counts with your share in parentheses. Failed workspaces invalidate the combined total. |
| Allocation | Bars show the proportion left. Free and unknown balances have no bar. |
| GPU | Compute and memory charts use observations from Job details in the last hour of this login. The model sees statistics. Local charts sample at most 96 points per rank. |
| Alerts | Check delivery status, then edit a current rule through the existing editor. If a rule changed since the tool ran, ask for a fresh list. |
| Costs and machines | Compare total estimates with balances, hardware and reported availability. A quote never reserves a machine. |
| Applications | After review, see the locally saved or submitted version, including user edits. Closing without saving produces no preview. The editor remains the only place to submit. |

The most recent 32 eligible native results stay in memory. Changing model or access clears the interactive snapshots. Large results and those caught by credential filters can fall back to text receipts. Chat history excludes tool cards, local plots and editor previews. The model may repeat information in its own response.

## Threshold alerts (2.1.4)

Open **System alerts → Threshold alerts → Add alert**. Choose a workspace, metric and positive threshold, then save. Enable system alerts and allow notifications on the device. Rules work independently of email and the assistant. Each rule covers all visible running jobs or matching allocation wallets in one workspace. Pause, edit or delete a rule by selecting it.

The client checks once a minute while running and connected. The first low reading can notify immediately. A resource must recover to the threshold before another crossing triggers an alert in that session. Restarting resets this suppression. Background suspension can delay checks. A job percentage needs both start and expiry. Storage GB uses decimal gigabytes from recognized quota units. Unreported values, unlimited or free wallets and unsupported units are skipped. Storage is the accounting balance, not a filesystem scan.

In **Assistant → Configure MCP access**, enable **Threshold alerts** for selected workspaces. Ask “Alert me when DFM has less than 10% of its storage quota left” or “Which alerts are enabled for DFM?” The tools read local rules and propose changes in a confirmation dialog. They cannot enable OS notifications or change email preferences. Reusing an external server's permissions does not grant this access.

With **Job details and connections**, the assistant can inspect recent jobs, observed GPU and allocation trends, maintenance notices and cost estimates. Also enable start and clone access to check a supplied folder path. Review the [scenario test results](assistant-scenarios.md) before relying on model summaries.

## Draft a resource application

Open **Configure MCP access** or **Change access**, select the intended workspace and enable **Draft resource applications**. This separately authorizes sharing excerpts from prior outgoing applications with the selected model. Check the provider before enabling. Reusing an external MCP grant does not enable this permission.

For a like-for-like renewal, ask “Draft a renewal application for Orchard.” Replace Orchard with the project name. The assistant looks up the latest approved outgoing application, finds its eligible grant giver and fills in the current positive quotas by provider and resource. It starts at the shared expiry in UTC and uses the prior whole-month period when available, otherwise six months. Recognized large-project limits cap that duration. If the records conflict, check the indicated missing details before continuing.

The model drafts the written answers from approved examples. Review progress, dates and the current provider conditions. The app flags the national DeiC application requirement when recognized in a large-project form. It cannot verify that an external application was filed.

For a new request, ask in chat, for example “Draft a new resource application for our research project.” Name the project if several are available. If several providers are eligible, choose one in the picker. Cancelling stops before the history lookup. The model can check previous applications and the selected form, then ask what changed, what resources you need and for how long. It needs your reply before opening an editable application. Check the project, giver, answers, units and dates carefully. Models can omit or misinterpret information.

**Save local draft** keeps the draft on this device for **Apply for resources**. To send instead, choose **Review application** and then **Submit application**. Chat always requires explicit confirmation. An external MCP waiver does not bypass this review.

## Conversation controls

In 2.1.3, **Enter** sends on macOS, Windows and Linux. **Shift+Enter** inserts a line break. Mobile keyboards keep multiline entry. Assistant replies support selectable Markdown. Links show their address and remote images stay unloaded.

The model receives the names and IDs of approved workspaces. Individual job results include creator usernames. A compact read-only tool exchange can accompany the next question in memory. Tool records are excluded from saved history. For job counts, check the MCP result above the reply for running and queued counts and the signed-in user's share. A partial response omits totals. Models can choose the wrong scope or misstate the figures.

After a failed response, **Edit message** restores your prompt. **Retry** is available only when the failed turn attempted no workspace write and the composer is empty. If a write may have run, check the action list before sending anything again.

Open **Assistant** under **Across workspaces** on any of the five clients. Chat works without workspace access. Configure a model first. The selected model receives your messages and any permitted tool results. Do not paste credentials into messages. Messages are kept in memory while this screen is open. The provider may retain the data it receives.

## Choose a model

- **UCloud AI** is the default when signed in. Choose **Find AI allowances** and a project to discover providers, remaining balance where available and models that advertise text generation with tools. This step reads wallet metadata from accessible workspaces. Only model calls send chat content to the provider.
- Choose **Generate token** after browser sign-in to review the account, provider, billing project and 30-day lifetime. This creates a separate inference-only key. Save it with **Use model**. Closing setup after issuance leaves the token active at UCloud. Review and revoke unused keys there.
- Alternatively paste a provider inference token. The supplied key determines billing. Workspace API tokens and MCP keys serve different purposes. For expired or denied credentials, check the project balance and replace the key.
- **OpenAI compatible** uses the same base URL field for remote and local servers. Include the API prefix such as `/v1`. Use HTTPS, except that HTTP is allowed for device loopback. With Ollama running locally, for example, use `http://127.0.0.1:11434/v1` and an installed model such as `gemma4:e4b`. On a phone loopback means the phone itself. Use **List models** or enter the model ID. MCP requires a model that supports function calls.
- Changing the endpoint clears the key and model fields. Changing profiles preserves the visible transcript and unsent draft, ends MCP access and starts a fresh model context. Model settings are stored in platform secure storage per account. **Forget settings on this device** removes the saved profile. The offline demo uses synthetic UCloud data and keeps configuration in memory. A configured model still receives what you type.

## Run a model on the device

Choose **On device · llama.cpp** in Model settings. The **Embedded model** menu starts with Gemma 4 E2B when setting up a new download. Saved selections still work. Downloading is optional and requires confirmation. No weights are packaged in the app.

Under **Context window**, Automatic targets 32K tokens on macOS, Linux and Windows and 16K on iOS and Android. A saved manual choice from 8K to 128K sets an upper bound. Model limits, available memory estimates and allocation failures can reduce it. Mobile devices without memory information target at most 8K. A 4K fallback uses shorter tool descriptions. Hosted endpoints and Apple system models manage their own context.

Tap the context percentage above the composer for the last prompt size and reserved reply space. The app measures the formatted prompt including tools for each local inference and targets up to 2,048 reply tokens. Under pressure it omits older turns, earlier tool output or older grant examples from the prompt. The displayed chat stays intact. If the current request still cannot fit, narrow it or select a larger window. The active form and clarification history stay in the model conversation for up to 12 user turns. Starting another brief, finishing the draft, changing access or resetting the conversation clears that selection.

| Model | Q4_K_M download | Guidance |
|---|---:|---|
| [Gemma 4 E2B](https://huggingface.co/unsloth/gemma-4-E2B-it-GGUF) | 3.11 GB | Recommended for tool use. Allow additional memory for inference. |
| [LFM2.5 1.2B Thinking](https://huggingface.co/LiquidAI/LFM2.5-1.2B-Thinking-GGUF) | 731 MB | Lightweight alternative. |
| [Qwen 3.5 0.8B](https://huggingface.co/unsloth/Qwen3.5-0.8B-GGUF) | 533 MB | Smallest download. More tool errors in the [fixture comparison](assistant-scenarios.md). |

Choose **Download**, confirm and keep the app open for verification. The app checks each preset against its pinned size and SHA-256 digest. Choose **Test model** to try a short prompt without workspace data, then **Use model** to save. This runtime requires 64-bit hardware, iOS 16.4 or newer on iPhone, and macOS 14 or newer on Mac. No local server or inference key is needed. Models are shared by accounts on this device. The trash icon removes a download for all of them. Forgetting settings only removes the profile.

For another model choose **Custom Hugging Face ID**, enter a public Hugging Face repository ID such as `owner/model-GGUF`, choose **List files** and download one quantization. Choose a trusted chat model with a suitable license, embedded template and tool support. Private repositories, split weights, separate vision projectors and raw safetensors are unsupported. Storage size is smaller than the memory needed during inference. Large models may exhaust memory. The app verifies the file against the repository digest. That check cannot establish whether the author is trustworthy.

On compatible Macs and iPhones, choose **Apple Intelligence · On device** to use the system model. Enable Apple Intelligence in system settings first. **Apple Private Cloud Compute** is a separate remote choice requiring OS 27, Apple’s managed entitlement and runtime availability. The app does not switch providers automatically.

Local inference keeps the model conversation on device. Downloads contact Hugging Face. MCP operations still use workspace services when connected. Small models can invent IDs or misread a result. Review action details and keep confirmations enabled. A short chat and a single workspace are a good starting point.

## Choose MCP permissions

**Configure MCP access** opens the same [permissions](agents.md) used for desktop clients. This starts an in-process session with no HTTP listener. Select workspaces and a duration. New access starts with the current workspace selected for 24 hours. All available permissions except stop and cancel start checked. This includes reading previous applications. Use **Select all** for every listed workspace or **Select matches** to add search results. **Change access** keeps the selected permissions and workspace scope, resetting automatic actions to require confirmation. The billing project does not choose where jobs run.

If a desktop grant is already active, **Use active MCP permissions** links to that grant's permissions, ticket history and expiry. Workspace selection stays separate. Stopping chat access isolates the old model context and leaves the desktop listener alone.

The assistant can request every tool in the active MCP schema. Job details, starting and cloning jobs, stopping jobs and submitting resource applications are optional. **Require confirmation** starts enabled for each write action. Turning one off requires accepting a warning. Automatic actions can spend resources, modify files, end jobs or submit grant answers without further input. Incorrect model output or malicious instructions in returned data can cause unintended actions. Use read-only access whenever possible.

Ask for running jobs, available machines or allocation summaries. For multiple launches, specify the workspace, application, machine, number of jobs, duration and desired parameters. MCP handles each request in order. With review enabled, edit the normal job or application form and confirm each submission. Cancelling an action or an uncertain result stops the remaining batch. Read the MCP activity entries for request IDs and returned job or application IDs. Check Jobs or submitted applications before retrying. Stopping a response prevents further tool calls and cannot undo completed requests.

## Fixture verification

Run `flutter test --no-pub` for the synthetic suite. The optional local check uses an isolated Ollama listener on 127.0.0.1 port 51871 with an already installed Gemma 4 E4B model. Run `flutter test --no-pub --dart-define=LOCAL_FIXTURE=true test/local_model_test.dart` with that listener active. Only the preview project and synthetic jobs are supplied. No production service or account is required.

Use `flutter test --no-pub --dart-define=GGUF_FIXTURE=/absolute/path/to/model.gguf test/local_model_test.dart` to exercise local inference against the two synthetic jobs. The optional Apple system model check uses `APPLE_MODEL_FIXTURE=1 swift test --package-path apple --filter ModelServicesTests` and skips when on-device inference is unavailable. Neither check requires a UCloud account.

## Local history and model checks

Chats are **Session only** by default. Choose **Turn on local history** below the list to keep up to 100 messages per chat in per-account secure storage. Tool records and drafts are excluded. Responses can contain project information. Chats expire individually on the next load after 30 days of inactivity. A previously saved single conversation appears in the list. Restoring chats does not restore MCP access or send earlier messages to a model. Choose **Manage history** and **Delete and turn off** to remove all saved copies. In-memory chats remain available until sign-out.

**Test connection** asks before sending a fixed prompt to the displayed model without tools or conversation history. The provider may charge for inference. Expand a completed tool call for workspace and job links based on MCP results. Text generated by a model never creates actionable links.
