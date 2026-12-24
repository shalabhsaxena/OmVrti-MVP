# OmVrti MVP

OmVrti is designed to capture signals that users authorize from work and personal tools, store them in PostgreSQL, and make them searchable on iOS and Android. A second phase brings access into Glean and Microsoft Teams without requiring the mobile app.

## What exists today

This checkout contains a local PoC and a **planning-only** MVP scaffold. The [PoC runbook](ShalabhTesting/README-POC.md) records real Slack Socket Mode and Google Calendar integrations. Both preview each signal and require terminal approval before writing it to a fixed demo account in PostgreSQL. A standalone Expo sign-in screen is a simulator smoke test, not authentication. A React playground discovers and calls real MCP tools through a FastAPI gateway; the tools run bound PostgreSQL keyword queries without an LLM or vector database. See [evidence and limitations](docs/POC_ASSESSMENT.md): the PoC was not rerun for this scaffold.

## Planned architecture

Expo/React Native and a React internal web surface share a Python/FastAPI REST API. Connectors normalize approved-source data for an ingestion worker and PostgreSQL. Shared services enforce identity and authorized access across REST, MCP and future enterprise adapters. These are logical modules in one backend codebase, not independent microservices.

| Path | Purpose |
|---|---|
| [`apps/mobile/`](apps/mobile/README.md), [`apps/web/`](apps/web/README.md) | Planned mobile and web boundaries |
| [`backend/`](backend/) | Planned API, connectors, domain services, repositories, MCP and enterprise adapters |
| [`database/`](database/README.md), [`tests/`](tests/README.md), [`scripts/`](scripts/README.md) | Migration, verification and operational boundaries |
| [`docs/`](docs/) | [System design](docs/SYSTEM_DESIGN.md), [architecture](docs/architecture/system_architecture.md), [traceability](docs/REQUIREMENTS_TRACEABILITY.md), [delivery plan](docs/IMPLEMENTATION_PLAN.md) |
| [`ShalabhTesting/`](ShalabhTesting/README-POC.md) | Unmodified, independent local demo |

## Launch the existing PoC

On the configured macOS demo machine, stop earlier demo processes first and follow the [existing runbook](ShalabhTesting/README-POC.md#1-quick-start--the-complete-guided-demo). From this checkout:

```bash
cd ShalabhTesting
chmod +x build-OmVrtiMVP.sh clean-OmVrtiDB.sh
./build-OmVrtiMVP.sh
```

The launcher is interactive. **Decline cleanup unless intentionally resetting the dedicated demo database:** it truncates every signal in that database, not just sample rows. Launch iOS/Android, Slack, Calendar, DBeaver and the MCP chatbot as prompted; see the [demo guide](docs/DEMO_GUIDE.md). Keep the service terminals open during the walkthrough and stop each with Ctrl+C afterward. The new scaffold itself is not runnable and `.env.example` is for the planned application only.

## Next milestones

Confirm the phone-source scope with the customer and obtain test-tenant access. Then implement real mobile auth, isolation and unattended Slack/Calendar capture; qualify additional connectors one by one. Gate Glean and Teams access on tenant and user-authorization tests. Before delivery, exercise both mobile platforms, run the 100-user test plan, and hand over GitHub source, design diagrams, schema and a live walkthrough.
