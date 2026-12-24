# Ingestion sequence

Planned MVP view; mirror of [system design §8](../SYSTEM_DESIGN.md#8-ingestion-design). See that section for constraints and PoC distinctions.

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
