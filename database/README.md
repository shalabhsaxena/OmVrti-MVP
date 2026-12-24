# Database — planned

`migrations/` is for versioned reviewed PostgreSQL changes. `seeds/` is for synthetic, non-secret test data only. Both directories currently have only a `.gitkeep` marker. No DDL, migrations or demo data were added or executed.

See the [target schema](../docs/SYSTEM_DESIGN.md#7-database-design), [ERD](../docs/architecture/database_erd.md) and [independent PoC DDL](../ShalabhTesting/omvrti-setup.sql). Do not apply the demo schema or import demo accounts into pilot by default.
