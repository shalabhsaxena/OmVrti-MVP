# Tests — planned

| Directory | Planned coverage |
|---|---|
| `unit/` | Normalization, dates, ACL decisions, input limits and dedupe |
| `integration/` | Repository constraints, API/MCP authorization, connector contract/recovery and bounded retries |
| `end_to_end/` | iOS/Android, consenting provider accounts, enterprise tenant acceptance, revocation and load/recovery |
| `fixtures/` | Synthetic or sanitized payloads, with no live credentials or private content |

These are marker-only directories. No test cases were added or run. See the [test design](../docs/SYSTEM_DESIGN.md#16-testing) and [implementation gates](../docs/IMPLEMENTATION_PLAN.md).
