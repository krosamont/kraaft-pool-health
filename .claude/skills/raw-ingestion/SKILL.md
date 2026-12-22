---
name: raw-ingestion
description: Rules for the dlt ingestion in ingestion/ (events API and CSV exports into raw_* tables) - load as received, schema-agnostic, incremental position, new fields reported. Use when editing ingestion/pipeline.py or ingestion/sources.yml.
---

# Raw ingestion (dlt)

1. **Load as received.** No renaming, filtering, deduplication or type conversion at ingestion; every
   interpretation is in dbt, versioned, tested and replayable without the API.
   - Values are stored as text, nested values as JSON text.
   - dlt's automatic type detection is off (`raw_schema()`), so `+02:00` stays `+02:00`.
   - Column names are kept as the source sent them (`userId`): dlt's `direct` naming convention.
2. **Schema-agnostic.** No column list in code or configuration. A new field becomes a new column on
   the next run, is **reported** at the end of the run, and **never blocks** it. A new CSV export in
   `data/` is loaded as `raw_<file name>`.
3. **Configuration, not code.** `ingestion/sources.yml` says where each source is (endpoint, cursor,
   file pattern), nothing about its columns.
4. **Events: incremental append on `updatedAt`** (late events have a recent `updatedAt`). The
   position only moves forward after a successful run and is stored in `_dlt_pipeline_state`, so any
   machine resumes correctly. CSV files are fully replaced (full exports); snapshots keep their past.
5. **One dataset only**: raw tables and dbt models share it.
6. **Never print or commit the API token.**

Check after a change: an incremental run loads 0 events when nothing is new; a full refresh reloads
everything (`make reset`); a fake page with an unknown field adds a column and prints the warning.
