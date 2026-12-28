---
type: Verification
title: Assistant scenarios and local alerts
description: Synthetic MCP tests, results with local models, and remaining gaps for 2.1.4.
---
# Assistant scenarios and local alerts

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
