---
type: Verification
title: Assistant scenarios and local alerts
description: Synthetic MCP tests, results with local models, and remaining gaps through local 3.1.0.
---
# Assistant scenarios and local alerts

## Scripted 3.1.0 review · 2026-12-29

[Assistant matrix](../test/assistant_matrix_test.dart) exercises the real chat and MCP routing with a scripted model and one or eighteen approved workspaces. In both runs the aggregate covered every workspace, the queue result kept unknown position and reason empty, GPU data reported missing observations, and a confirmed alert updated only the selected in-memory rule book. The job launch, extension and clone each stopped at one cancelled review. The renewal used the fixture history, preserved the exact quantity and opened one synthetic local draft. There were no remote writes. The model double selects the calls, so these checks measure routing and review behavior. The separate model results below describe tool selection quality.

## Invalid workspace selection · 2026-12-29

The lightweight LFM fixture ran 21 prompts across 16 scenarios in 193 seconds on the macOS host. Two prompts produced errors. The model repeatedly passed an empty project list for the first briefing. It truncated the return to all projects after a follow-up. It also chose the machine catalog for a utilization question and attempted to list alerts in an unknown scope instead of creating the requested rule. Successful execution of the harness does not imply successful completion of these tasks.

The [chat checks](../test/chat_test.dart) now distinguish an omitted filter from a rejected filter. The model receives instructions to obtain exact IDs for subsets. The app ends the turn on an identical rejected selection. An invalid list cannot automatically expand into a read of every workspace. With two approved projects the synthetic model corrected its first selection and read only the second. Its repeated failure case read nothing.

The targeted LFM rerun on cases 1, 3 and 6 took 91 seconds. The first repeated invalid selection stopped after two rejected requests. In case 3 the model obtained verified partial counts, queried the workspace directory and retried every ID instead of only the failed workspace. In case 6 it guessed a name fragment as the personal ID and then misinterpreted the access denial. These are model failures. Keep the explicit selection check and measure retry scope separately from final count accuracy.

## 3.1.0 follow-up · 2026-12-29

On macOS the default embedded Gemma 4 E2B Q4_K_M ran 21 prompts in 16 synthetic scenarios in 138 seconds. All prompts returned. Completion is distinct from answer quality.

* The first GPU trial failed because the model included an explicit one-hour lookback. The read tool now accepts a positive lookback up to one hour. [Evidence tests](../test/assistant_evidence_test.dart) check shorter intervals, rejects and zero versus missing readings. The benchmark now uses the app’s actual observation summary with synthetic data. The isolated retry and the full replay both reported unknown utilization without samples.
* The model counted jobs, retried the unavailable workspace alone, described the missing queue reason and created and listed the requested local alert. It reported the remaining balance without inventing a renewal forecast.
* It did not complete the deadline quote, asked for more GPU requirements, asked for a known workspace ID, and did not use the available maintenance lookup. Several planning requests ended with clarification or no plan. The runner omits real launch and submission capabilities. The unscoped renewal question yielded a clarification rather than a draft. Do not equate these responses with the deterministic launch and renewal tests.
* Earlier LFM results below have not been upgraded based on the Gemma replay.

## Local 3.1.0 on macOS, 2026-12-29

The [optional scenario runner](../tool/assistant_scenarios_test.dart) now passes the same embedded flag as the app for GGUF inference. All data was synthetic. It prints per-scenario exceptions and can finish successfully despite bad answers. Judge each trace separately.

With the LFM2.5 Thinking fixture, generating the Python-call grammar for a wide MCP schema initially exceeded llamadart’s limit. On that rendering error the app selects the built-in LFM JSON grammar for the same definitions before any inference. No call is replayed. The [18-workspace grant fixture](../tool/grant_context_test.dart) subsequently fit all four prompts in each test, peaking at 3,534 input tokens for the 4,096 context and 6,013 for both 8,192 and automatic. This exercises the tokenizer and scripted calls, not draft quality.

* **Scenario 1 failed.** LFM passed an empty project ID filter three times, then truncated. The router correctly refused the empty list rather than silently widening access.
* **Scenario 7 failed.** LFM queried hardware availability instead of sampled GPU usage, then truncated. The fixture has no GPU samples.
* **Scenario 16 failed.** LFM chose the wrong workspace and claimed the named project was unavailable. No real alert was created. Do not rely on this model for unattended changes.

With the checksum-verified default Gemma 4 E2B Q4_K_M model, the same grant prompts peaked at 3,033 input tokens for the 4,096 context and 5,398 for 8,192 and automatic. In the separate conversation run the model counted two running jobs, one owned by the user, and one queued job correctly. It also created and listed the requested storage alert in the in-memory DFM fixture. GPU evidence remains partial. It chose the inspection tool and the right workspace but reported a retrieval error and did not establish the absence of samples. It named no idle GPU. These focused results do not establish full model quality or native mobile behavior.

## Embedded picker comparison on macOS, 2026-12-28

The embedded llama.cpp runs used Q4_K_M files and 21 synthetic prompts across the 16 scenarios. Gemma 4 E2B completed all 21 without a runtime error or truncated response. It created and listed the requested fixture rule, but sometimes asked unnecessary questions or confused personal workspace scope with ownership. Qwen 3.5 0.8B had eight errors and six fallback responses, and failed to create the requested rule. These are exploratory observations, not accuracy scores. The earlier Gemma results below use E4B. Memory pressure and inference speed on phones still need verification.

## Fixture findings on macOS, 2026-12-28

All 15 conversations were exercised with synthetic MCP responses, using the embedded LFM2.5 1.2B Thinking GGUF and Gemma 4 E4B on loopback. The model run used read tools, simulated draft and alert callbacks, and no workload submission tools. No user data, UCloud requests or real submissions were involved. These were exploratory trials during development. A completed conversation does not establish a correct result. We separately checked the real router and calculations against stubbed API responses.

| Scenario | Evidence and limits |
|---|---|
| 1. Briefing | Gemma found two running, one mine, one queued and the empty workspace. LFM initially truncated. A focused rerun returned two running and one mine. The counts API reports imminent and unknown expiries with details permission. |
| 2. Follow-up scope | Gemma correctly compared my jobs in Mimir and DFM. LFM lost scope. Fixtures check duplicate names and explicit IDs. |
| 3. Partial reads | Gemma distinguished unavailable from zero, then reread all workspaces. A subset retry and revocation are tested separately. |
| 4. Expiry | Gemma requested scope. LFM included a queued job. The quote tool requires a running job in that workspace and a timestamp with offset. The spring DST case costs one hour even when the displayed hour advances by two. |
| 5. Machines | Gemma asked for more constraints. LFM inferred capacity from an empty result. Quotes separate VRAM, host RAM, slices and remaining balance. Missing price or VRAM stays unknown. No guaranteed ranking when the provider omits fields. |
| 6. Queue | Gemma obtained the queued state. Queue rank and reason can be absent. Provider notices are separate evidence. |
| 7. GPU | LFM confused capacity with utilization. Gemma could not retrieve the requested evidence. Fixtures verify eight GPU summaries by rank, including zero and missing readings. Sampling covers at most the last hour actually observed in Job details during this login. |
| 8. Forecast | Gemma read the balance. LFM chose the wrong workspace. Trend ranges need three comparable observations. The app samples during dashboard or assistant reads and resets the interval at quota changes or counter decreases. No background ledger. |
| 9. Attribution | Neither model established historical user spending. No per-user accounting ledger is connected. Current creators and active balances cannot establish last week's spending. |
| 10. Rerun | Gemma asked for scope. LFM mistook a queue entry for a past success. The recent history page now exposes filtered job summaries. A rerun requires editor review with fresh source retrieval. Scripts and raw parameters stay out of chat. |
| 11. Cross-workspace storage | Gemma asked for details. LFM called an unrelated tool. The added preflight validates supplied paths in approved workspaces, including provider, read/write access and visibility from compute. The user must add cross-workspace mounts in the editor. |
| 12. Batch | Gemma asked for missing application inputs. LFM declined. Quotes multiply by copies and detect identical proposed paths. They cannot detect existing files. Submission still uses individual MCP tickets and stops on uncertain outcomes. |
| 13. Renewal | Both asked for clarification. Separate grant fixtures cover prior examples, follow-up, draft editing, save and simulated submission after review. No automatic claims about past usage. |
| 14. Maintenance | Gemma asked about scope. LFM confused notification rules with notices. The tool exposes current and upcoming notices with the source and original period. Matching free text to jobs remains model-dependent. |
| 15. Handover | Gemma requested context. LFM declined. Job summaries omit raw updates and connection strings. There is no send tool. Check any generated summary before sharing. |
| 16. Threshold rules | Gemma created a 10% remaining-storage rule for DFM with simulated approval. Its malformed follow-up now falls back to the actual tool result, verified by a second run. LFM initially supplied invalid arguments and chose personal instead of DFM on a focused rerun. No rule was saved on that rerun. A widget test exercises the real confirmation dialog for create, inspect, cancel, edit, pause and delete. |

## Repeat the checks

Run `flutter test test/assistant_evidence_test.dart test/grant_assistant_test.dart test/thresholds_test.dart`. The app uses shared capabilities, with no phrase matching or scenario-specific dispatch.

The optional model comparison runs with `flutter test --dart-define=RUN_ASSISTANT_FIXTURES=true tool/assistant_scenarios_test.dart -r expanded` and assumes Gemma 4 E4B is already served by local Ollama. Add `--dart-define=GGUF_FIXTURE=/absolute/path/to/model.gguf` for the embedded model instead. Use `--dart-define=FOCUS=1,7,16` to select cases. Compare the trace with the table. Tool choice, scope, correct numbers, uncertainty and absence of unintended actions matter independently. Never use live credentials in this harness.
