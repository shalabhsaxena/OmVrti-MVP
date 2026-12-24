# System architecture

Planned MVP view; mirror of [system design §4](../SYSTEM_DESIGN.md#4-architecture). See that section for constraints and PoC distinctions.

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
