# Database entity relationship diagram

Planned MVP view; mirror of [system design §7](../SYSTEM_DESIGN.md#7-database-design). See that section for constraints and PoC distinctions.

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
