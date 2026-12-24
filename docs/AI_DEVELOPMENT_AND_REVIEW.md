# AI development and review

## Evidenced in this pass

This agent inspected permitted local sources, compared PoC claims with the owner's runbook and platform documentation, and authored design, traceability and comment-only scaffold. No launch, build, database query, provider auth, load test, or video review occurred.

The [owner's runbook](../ShalabhTesting/README-POC.md#10-why-these-technology-choices) credits ChatGPT with iterating scripts, SQL and debugging approaches. It reports human verification of the Android Metro URL fix, Python environment compatibility, live Slack capture, PostgreSQL/MCP retrieval, query parsing and React empty results, plus syntax and targeted parser/formatting checks. This is runbook-reported evidence, not independent review of prior prompts, tool logs or test output. Cursor's work evidenced here is this scaffold and source assessment; do not infer earlier Cursor usage or a full automated end-to-end pass.

## Proposed implementation workflow

| Activity | ChatGPT / Cursor contribution | Human validation and retained evidence |
|---|---|---|
| Research and design | Use ChatGPT to compare APIs/stack choices and identify permission assumptions; use Cursor to reconcile findings with local modules. | Confirm against versioned official docs and actual tenant/admin settings; document decisions and exclusions. |
| Coding drafts | Use Cursor for focused changes, migrations, tests and docs that map to requirement IDs. Use ChatGPT to critique contracts or propose edge cases without real user payloads. | Review every diff for correctness, privilege/ACL and naming/reuse decisions; run tests independently before authorization to publish. |
| Debugging | Use redacted failing checks, minimal synthetic reproductions and code navigation; ask for alternative hypotheses and isolated fixes. | Verify actual failure and cause, rerun targeted and regression checks, record known limitations. Never feed credentials or private traffic to an assistant. |
| Iteration and delivery | Compare measured test results with agreed thresholds, update traceability and demo steps. Use assistants to summarize reviewed evidence and spot missing acceptance coverage. | Product/engineering owners approve scope and vendor grants; test on both mobile platforms and authorized tenant accounts. Retain redacted test reports, review decisions and signed acceptance. |

This is AI-assisted engineering, not an AI-dependent product. Deterministic capture/retrieval, provider policy and human acceptance are primary; an LLM is optional only after privacy/quality review. See [implementation plan](IMPLEMENTATION_PLAN.md).
