# OmVrti — Enterprise Signal Capture and Access Platform

**MVP System Design Document**  
**Author: Shalabh Saxena**

## 1. Executive summary

OmVrti gives up to 100 pilot users an iOS/Android inbox for authorized work and personal signals. Phase 1 connects supported sources and stores searchable signals centrally. Phase 2 exposes the same authorized corpus inside Glean and Teams without requiring the mobile app. The local PoC contains two real integrations and an MCP query path; the scaffold does not implement the MVP. The customer needs to accept intentional phone submissions or revise the scope for Apple Mail, Siri and Android; there is no general passive device-capture API in this design.

## 2. Functional requirements

- Register, sign in/out, and restore an authorized session on iOS and Android. Manage each connection: consent, connect, check status, revoke or disconnect, and recover expired consent.
- Automatically capture new or updated authorized cloud signals for eligible sources. Surface intentional device submissions separately. Centralize canonical signals with source, time, provenance and authorized owner; browse, view and keyword-search.
- Cover Slack, Teams messages, Outlook Mail, Apple Mail, Apple Siri, Google Android voice, Google Calendar and Outlook Calendar within verified scopes. Teams message capture is separate from accessing OmVrti **inside** Teams.
- Deliver a working MVP, GitHub source, architecture diagram, database design and live demo. See [traceability](REQUIREMENTS_TRACEABILITY.md) for individual evidence and acceptance, including enterprise access.

## 3. Non-functional requirements

Pilot targets, not measurements. Measure over declared workloads and report counts, p50/p95/p99 and error categories; meter provider delays separately and disclose outage/revocation exclusions from steady-state SLIs.

| SLI | Proposed acceptance |
|---|---|
| Push freshness | p95 provider-change-to-queryable ≤60 s when provider timestamps and notifications are available; p95 notification-received-to-queryable ≤30 s |
| Poll freshness | p95 eligible change-to-queryable ≤5 min with a ≤2 min steady-state reconciliation cadence where quotas allow |
| Device delivery | p95 ≤10 s from online submission to queryable; offline queued, with p95 ≤60 s from foreground retry/resumed network, not an always-on OS guarantee |
| Retrieval/API | At 100 active sessions, p95 list/search/detail ≤500 ms and MCP tool result ≤1 s excluding vendor-host latency; <1% unexpected API failures |
| Isolation and durability | Zero cross-user/unauthorized results, zero duplicate canonical rows, zero accepted signals lost in forced worker restart; compare against an expected event ledger |
| Availability and recovery | Propose 99.5% pilot API availability over 30 days using synthetic checks; restore exercise RPO ≤24 h and RTO ≤4 h; verify deletion propagation |
| Disconnect | Next request denies stale connected-state access immediately after commit; in-flight writes fenced, provider cleanup retried; alert on unresolved revocation |

## 4. Architecture

Target design. All eight connectors converge on one normalized contract. REST and MCP are entry points to shared policy, not alternate data-access paths. Glean and Teams are gated access surfaces; the Glean link represents whichever authenticated integration passes its tenant gate.

```mermaid
flowchart LR
    Slack["Slack"] --> Connectors
    TeamsMessages["Teams messages"] --> Connectors
    OutlookMail["Outlook Mail"] --> Connectors
    AppleMail["Apple Mail: provider or share"] --> Connectors
    Siri["Apple Siri: intentional action"] --> Connectors
    Android["Google Android voice: intentional action"] --> Connectors
    GoogleCalendar["Google Calendar"] --> Connectors
    OutlookCalendar["Outlook Calendar"] --> Connectors
    Connectors["Connector registry and adapters"] --> Ingestion["Ingestion service and worker"]
    Ingestion --> Normalization["Event normalizer"]
    Normalization --> Postgres[("PostgreSQL: users, connections, signals")]
    Postgres <--> Services["Shared services and repositories"]
    Services <--> REST["FastAPI REST"]
    Services <--> MCP["Authorized MCP server"]
    REST <--> Mobile["Expo mobile"]
    REST <--> Web["React web"]
    REST <--> Adapter["Enterprise adapters"]
    MCP <--> Adapter
    Adapter <--> Glean["Glean access: gated"]
    Adapter <--> TeamsAccess["Teams access: gated"]
```

In the PoC, two standalone listeners write via terminal approval; local FastMCP functions query one fixed user through a separate web playground. Expo is disconnected from that data path. See the [standalone architecture diagram](architecture/system_architecture.md) and [PoC assessment](POC_ASSESSMENT.md). Planned API and worker may share a deployment image and run as separate process roles where needed for reliability. No per-connector deployment is implied.

## 5. Technology stack and alternatives

| Choice | Reason and when to revisit |
|---|---|
| Expo / React Native with TypeScript | One mobile UI and shared client contracts. Use development builds/native modules for App Intents or Android integration once qualified; Expo Go does not prove them. Separate Swift/Kotlin apps would offer deeper OS control at higher duplication; use native code only for constrained boundaries. |
| React web | Small support/retrieval surface and shareable DTOs; no need for SSR or a separate web backend. Native enterprise surfaces may embed a tailored view. |
| Python / FastAPI | Matches the PoC and provider libraries; typed HTTP validation and OpenAPI. Node/TypeScript would unify languages but require rewriting the Python capture and MCP evidence paths. |
| PostgreSQL / JSONB | Enforce ownership and relationships in SQL and retain small, versioned provider metadata in JSONB. A document DB would shift relationship/integrity work to the app. Bound keyword search first; add `pg_trgm` or full-text search only after measured need. No vector DB or embeddings without a demonstrated semantic search requirement and data-governance approval. |
| REST and MCP | REST is the simplest UI contract. MCP adds discoverable, typed tools for cooperating clients. A REST-only pilot would satisfy mobile; preserve MCP for portable enterprise tooling where approved. |
| OAuth and app sessions | Provider consent is distinct from app login. Use provider-supported authorization-code flows with state and PKCE where supported; keep OAuth grants server-side. Start with server-side revocable app sessions; a managed identity provider is a practical alternative if the pilot already has one. |
| Modular monolith | One codebase, Postgres-backed work queue and bounded workers; no Kubernetes, Kafka or default microservices for a ≤100-user pilot. Revisit only when measured capacity, isolation or operating needs justify the overhead. |

## 6. Eight connector designs

| Source | Proposed capture | Evidence/gate |
|---|---|---|
| Slack | Approved conversation messages via Events API, restricted by app installation and membership; OAuth install and revocation | Socket Mode and approved writes in PoC; unattended scoped capture still to implement |
| Teams messages | Graph notifications and reconciliation for explicitly selected chats/channels | Entra/Teams test tenant, permission type and RSC/admin consent gate |
| Outlook Mail | Delegated Graph for approved mailbox/folders, notifications plus per-folder delta | Test tenant/account, mailbox access and consent gate |
| Apple Mail | Use underlying provider integration for eligible accounts, or user shares with OmVrti where supported | No universal Apple Mail inbox API; account and per-device share test |
| Apple Siri | User invokes an App Intent or Shortcut and intentionally sends supplied content | Native build, intent eligibility and explicit-submit acceptance |
| Google Android voice | Supported App Action/shortcut or Android Sharesheet, user submits dictated/shared content | Device/locale/assistant eligibility and explicit-submit acceptance |
| Google Calendar | Read-only OAuth, incremental `events.list`; poll or authenticated watch hint and reconcile | Desktop OAuth and polling in PoC; hosted OAuth, expiry and recovery need qualification |
| Outlook Calendar | Delegated Graph notifications plus delta for supported calendar view/window | Test tenant/account, scope and supported calendar path gate |

Exact boundary, grants, normalized fields and disconnect behavior are in the [connector design](connectors/CONNECTOR_DESIGN.md). A connected status means the configured flow is healthy within its verified capabilities, never that all content from a platform is accessible.

## 7. Database design

This target ERD retains the PoC's three core entities. It adds revocable sessions and per-resource sync state; a small leased work table supports retries without a separate broker. Provider credentials live outside signals behind a restricted secret reference. `[PK]`, `[FK]` and unique constraints express application ownership, not a provider ACL by themselves.

```mermaid
erDiagram
    USERS ||--o{ CONNECTIONS : owns
    USERS ||--o{ SIGNALS : owns
    USERS ||--o{ SESSIONS : authenticates
    CONNECTIONS ||--o{ SIGNALS : produces
    CONNECTIONS ||--o{ SYNC_STATE : tracks
    CONNECTIONS ||--o{ INGESTION_JOBS : schedules
    USERS {
        bigint id PK
        text email UK
        text password_hash
        boolean is_active
    }
    CONNECTIONS {
        bigint id PK
        bigint user_id FK
        text source
        text status
        text external_account_id
        text auth_ref
        bigint generation
    }
    SIGNALS {
        bigint id PK
        bigint user_id FK
        bigint connection_id FK
        text source
        text external_id
        text signal_type
        text title
        text content
        text sender
        timestamptz occurred_at
        timestamptz event_start_at
        timestamptz event_end_at
        timestamptz captured_at
        jsonb metadata
    }
    SESSIONS {
        bigint id PK
        bigint user_id FK
        text session_digest UK
        timestamptz expires_at
    }
    SYNC_STATE {
        bigint id PK
        bigint connection_id FK
        text resource_key
        text cursor
        text subscription_id
        timestamptz renewal_at
    }
    INGESTION_JOBS {
        bigint id PK
        bigint connection_id FK
        bigint generation
        text dedupe_key
        timestamptz next_attempt_at
        timestamptz lease_until
    }
```

- Normalize emails; constrain `(user_id, source)` to one active configured account per source in pilot. Provider account replacement creates a new generation and retires the prior account's visibility and sync state before enabling the new one. Use the composite FK `(connection_id, user_id, source)` to `connections(id, user_id, source)` and `UNIQUE (connection_id, external_id)` on signals. Namespace external IDs with the provider/account/resource as needed. Sync state is unique per connection and resource, work by connection/generation/deduplication key. Cross-tenant IDs and mapped subjects include the tenant/issuer.
- Keep B-tree indexes on `(user_id, captured_at DESC, id DESC)`, `(user_id, source, occurred_at DESC, id DESC)` and due work; add an event-time index if calendar-range queries require it. Use stable keyset pagination. Index text only after observing query plans.
- `occurred_at` is provider occurrence time if known; `event_start_at` and `event_end_at` are calendar bounds; `captured_at` is first successful persistence, not meeting time. Keep provider update/version and last material update distinct. Use UTC `timestamptz`; preserve original all-day dates, source timezone and exclusive end where provided. Never fabricate missing timestamps.
- The normalized contract is typed columns plus bounded JSONB `metadata` (`schema_version`, `provider_account`, `resource_id`, `provider_updated_at`/version, `provenance`, optional all-day date/timezone and safe source link). Provider-specific fields are allowlisted; no raw credential-bearing payloads, headers, OAuth tokens or attachments. Use a migration from PoC `raw_payload` only if a reviewed sanitizer and explicit data-import decision exist; do not copy demo users or sample rows into pilot.
- Retain existing connection timing fields, add last-success/error and scoped sync state. Fenced deletion or tombstones suppress out-of-order resurrection, with expiry under retention rules. Cursor/lease data has restricted access; ordinary searches do not expose it. [Standalone ERD](architecture/database_erd.md).

## 8. Ingestion design

```mermaid
sequenceDiagram
    participant P as Provider or device
    participant C as Connector
    participant W as Ingestion worker
    participant N as Normalizer
    participant D as PostgreSQL
    P->>C: Authorized notification or intentional submission
    C->>D: Commit deduplicated job with connection generation
    C-->>P: Acknowledge accepted input
    W->>D: Lease due job or poll task
    W->>C: Resolve changes using persisted cursor
    C->>P: Fetch permitted records when needed
    P-->>C: Records and continuation or next cursor
    C-->>W: Validated provider records
    W->>N: Map allowlisted fields and provenance
    N-->>W: Canonical signals or tombstones
    W->>D: Fence by generation and commit idempotent changes and cursor
    alt Accepted and complete
        W->>D: Mark work done and update health
    else Retryable failure
        W->>D: Schedule backoff without skipping changes
    end
```

Validate webhook authenticity and subscriber state before enqueue. Treat notification as a hint and reconcile missed changes where APIs permit. Poll independently per eligible resource; persist cursor/page continuation only with corresponding writes (or advance only after all pages commit idempotently). On expired cursor, resync the approved window, replay safely, reconcile deletions only for an authoritative complete listing. Track channel expiration, renew early with overlap and deduplication, and fall back to bounded reconciliation. Honor provider `Retry-After`, jitter backoff, bound per-tenant concurrency and payloads, expose oldest-job age/lag/last success, and send exhausted jobs to a restricted review/replay state. Jobs that cannot be accepted durably return a provider-appropriate retry response. Transactions fence writes and checkpoint changes on connection/user/generation; disconnect invalidates in-flight work before best-effort remote cleanup. PoC per-record approval is never an MVP automation dependency. See [standalone ingestion sequence](architecture/ingestion_sequence.md).

## 9. Mobile design

Login and Register establish a server-verified session; protected navigation restores or expires the session and Settings permits sign-out and privacy actions. Dashboard shows recent signals, last capture and unhealthy sources. Connections shows each source's capability, configured account, OAuth/reconnect/disconnect state and last known success. Signals supports text, source, date range and pagination; Signal Details shows safe content, source, occurrence/event/capture times and approved links. Distinguish pending sync, empty results, authorization failures and transient failures; accessible labels and usable large text on both platforms. Device actions may open an explicit confirmation flow. Use OS secure storage for mobile session material; sign-out clears protected caches and invalidates the session. REST design: `/auth/register`, `/auth/login`, `/auth/logout`, `/users/me`, `/connections` with connect/callback/disconnect actions, `/signals` and `/signals/{id}`. Web uses these contracts, not direct queries.

## 10. MCP and retrieval

```mermaid
sequenceDiagram
    participant U as Authorized client
    participant E as REST or MCP entry point
    participant S as Shared signal service
    participant D as PostgreSQL repository
    U->>E: Authenticated list, detail, search, or tool discovery
    E->>E: Verify session or delegated token
    E->>S: Verified principal and validated request
    S->>D: Bound query scoped to owner and provider access
    D-->>S: Authorized rows or empty result
    S-->>E: Paginated safe DTO or friendly empty response
    E-->>U: Result without raw provider data
```

The sequence shows the data path; MCP discovery lists schemas after authentication and need not query signals. Target MCP operations: discover tools, list connection/status summaries, retrieve one signal and keyword-search authorized recent signals. Backend-owned endpoints/allowlists replace arbitrary client-supplied MCP URLs. Validate content, query length, time ranges, limits/cursors; bind parameters, time-box queries and expose no arbitrary SQL. Apply the same owner/resource policy to detail, search, REST and enterprise tools. The PoC initializes the MCP client, discovers two tools, routes deterministic phrases to them and returns records or a friendly no-match response. An LLM is optional after privacy review, never required for ingestion, auth or accurate retrieval. [Standalone retrieval sequence](architecture/retrieval_sequence.md).

## 11. Enterprise integration

Use the [enterprise integration design](enterprise/ENTERPRISE_INTEGRATION.md). Prefer a live, delegated Glean action/MCP integration only if the tenant can call **OmVrti's** remote tools with verifiable user identity; Glean's own remote MCP is the reverse direction and useful for interoperability, not proof of that ability. Consider native action/API or controlled indexing if approvals, ACLs and deletion propagation permit. For Teams, start with a personal tab and Entra SSO; add a bot only if a conversation UX warrants it. Teams Graph ingestion permissions are unrelated to tab/bot sign-in. Require test tenants, HTTPS endpoints, explicit admin approvals where required and no-mobile-install validation.

## 12. Security and privacy

Use HTTPS, managed encryption at rest for database and backups, and scoped grants stored in a secrets backend. Use Argon2id via an established library if storing passwords; opaque session values stored as digests, revocation on logout, rotation/expiry, throttling, and Secure/HttpOnly/SameSite cookies plus CSRF protection for browser writes. Validate identity audience/issuer/tenant, OAuth state and callback allowlists. Derive owner from authenticated context; never accept a request's owner ID as authority. Intersect local connection, selected resource and current provider ACL; unknown or expired entitlement fails closed. Apply authorization on every read, including detail, caches and enterprise replicas; validate revoked membership and cross-tenant negatives. Separate API/read, worker/write and migration roles, least privileges, optional row-level security in defense in depth and bound SQL only. Redact logs, prevent token exposure, audit authorization changes, minimize fields, and use privacy-reviewed provider policy for retention (pilot proposal: 90 days). Disconnect stops capture and hides data until applicable policy permits it; deletion clears rows, indexes/exports and applicable enterprise replicas, with backup expiry and replay protection. Define provider and tenant retention terms before pilot.

## 13. Scalability and 100-user plan

On staging with synthetic data, exercise 100 concurrent authenticated sessions for 30 minutes at roughly 20 mixed list/search/detail requests/s, at least 100 seeded owners with 1,000 signals each and 10 captures/s sustained plus a 50/s one-minute burst. Use realistic connector/ACL shapes, not 100 live provider accounts as an implicit requirement. Exercise pagination, simultaneous push/poll, replica lag if applicable, rate limiting, cursor invalidation, duplicate/out-of-order notifications, worker restart after commit and before acknowledgement, provider outage, reconnect and disconnect during a write. Reconcile expected ledger to authorized queries and table counts in the future test environment; compare §3 targets and report measured usage, backlog drain, scaling assumptions, bugs and reruns. Qualify actual provider quotas in separately authorized small test tenants. Tune connection pool, work concurrency and query plans before adding infrastructure. No such test has run.

## 14. Reuse across phases

Reuse PoC field mappings, bound query patterns, MCP tool handshake and mobile UI layout concepts after review; don't copy local startup, hard-coded demo identity, manual approvals, credentials or seed users. Reuse registry, normalizer, service, repository, policy and DTOs across mobile/web/enterprise. Keep Graph and OAuth transport shared while connector resource policy remains separate. `teams_connector` is inbound capture, `teams_adapter` is outbound-facing access; keep distinct lifecycle and permissions. `android_voice_connector` describes scope; retain compatibility with the PoC key `google_android` in a future migration. See [mapping](POC_ASSESSMENT.md).

## 15. Deployment and operations

Use isolated development/staging/pilot DBs and provider registrations. Proposed hosting: managed Postgres with encrypted backups, HTTPS ingress, one API deployment and bounded worker role from the same package; put web behind authenticated access. Apply reviewed reversible/forward-compatible migrations in staging, then use a dedicated migrator with rollback/restore procedures. Health separates liveness, DB/readiness and connector age/health; monitor API p95, failure rate, cursor age, renewal lead, backlog oldest, dead letters and revoked grants; alert operators without exposing user data. Restore backup to isolated staging, run ownership checks, and replay source changes where allowed; never reactivate deleted/disconnected data from a backup. This scaffold deploys nothing.

## 16. Testing

Unit-test mappings, timestamps/all-day, IDs/dedup, permission decisions and malformed payloads. Integration-test real PostgreSQL migrations/constraints and transaction retries, provider contracts with sanitized fixtures, OAuth callbacks, cursor recovery, webhook spoof rejection, connection generation fences and every REST/MCP isolation path. E2E on both mobile platforms with account/persistence/empty states, followed by authorized provider canaries and Glean/Teams installed-user/no-mobile verification. Include offline/reload, provider revocation, expired sessions, load/fault injection, accessibility, backup/restore and privacy deletion acceptance before release. See [test boundaries](../tests/README.md).

## 17. AI-native development

Use ChatGPT for research synthesis and design alternatives; use Cursor for code navigation, scaffold/documentation, implementation drafts, debugging and iterative fixes under human review. Keep official evidence separate from runtime results. Human owners validate product scope, consent, real tenant behavior, security/ACLs and acceptance; do not send secrets or private participant content to assistants. The PoC runbook documents the exercise; the current pass assesses sources and creates architecture, not independent evidence of prior AI tool usage or rerun success. See [AI development and review](AI_DEVELOPMENT_AND_REVIEW.md).

## 18. Completion roadmap

Confirm cloud/device scope and vendor access; implement isolated identity, connection and signal vertical slice with unattended Slack and Calendar; integrate additional gated sources; qualify Phase 2 access; exercise two-platform, load, privacy and recovery acceptance; deliver source, diagrams, database design and live demo. Use [implementation plan](IMPLEMENTATION_PLAN.md), [traceability](REQUIREMENTS_TRACEABILITY.md), and [demo guide](DEMO_GUIDE.md). Gate anything a provider or customer has not approved; do not present it as shipped.
