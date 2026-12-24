# Retrieval sequence

Planned MVP view; mirror of [system design §10](../SYSTEM_DESIGN.md#10-mcp-and-retrieval). See that section for constraints and PoC distinctions.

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
