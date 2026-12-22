---
name: dbt-model-config
description: How dbt models are named, configured and materialized in the pool health project (layers, config() block, incremental models, snapshots, single dataset). Use when creating a model or changing how one is built.
---

# dbt model configuration

## Layers and names

Everything lives in **one BigQuery dataset** (brief constraint): the layer is the table prefix.

| Folder | Prefix | Reads | Materialization |
|---|---|---|---|
| `models/staging` | `stg_` | `source()` only | view, or incremental for large sources (`stg_events`) |
| `snapshots` | `snap_` | a staging model or a mart | snapshot (`strategy: check`, `hard_deletes: invalidate`) |
| `models/intermediate` | `int_` | staging, snapshots, intermediate | view, table (large result read often) or incremental |
| `models/marts` | `pool_health_` | any of the above, other marts | table |

## The config() block: mandatory in every model

Materialization is set **only** in the model (not in `dbt_project.yml`), with tags and meta:

```sql
{{
    config(
        materialized='table',
        tags=['health_score'],
        meta={
            'grain': 'one row per (pool, complete week)',
            'primary_key': ['pool_id', 'week_start'],
            'contains_pii': false,
        },
    )
}}
```

`primary_key` must match the blocking uniqueness test in the `.yml` (see `dbt-quality-tests`).

**Tags: exactly one, and only these three.**

| Where | Tag |
|---|---|
| `models/staging` and the snapshots of staging models | `staging` |
| `models/intermediate` | `intermediate` |
| `models/marts` and `snap_pool_health_weekly` | `health_score` |

No other tag: personal data is flagged by `meta.contains_pii`, not by a tag. Run one layer with
`dbt build --select tag:staging`.

## Incremental models

- Cursor: `_dlt_load_id` (the load that brought the row), never the event date: a late event comes in
  a new load and is caught whatever its date.
- Only `stg_events` is incremental: `unique_key` + `merge`, the newest `updatedAt` wins (the version
  already in the table competes with the new ones).
- Partition by day on the event timestamp and cluster by the columns weekly queries filter on.
  The merge reads the whole table; no clock-based `incremental_predicates` while the data is
  replayed (an old event would be inserted twice).
- Aggregates built from it (`int_user_active_weeks`) are tables: an incremental aggregate can add a
  user-week but never remove one when an event is corrected.
- `on_schema_change='append_new_columns'`.
- After changing an incremental model, compare an incremental run with `--full-refresh`: the tables
  must be identical.

## Snapshots

- Defined in `dbt/snapshots/_snapshots.yml`, one per full export (users, pools, memberships) and one for
  the published score.
- **Downstream models read the latest version only**: `where dbt_valid_to is null`.
- Each snapshot has a test: exactly one current version per key.
- Never put personal data in a snapshot (it is never dropped, even by `--full-refresh`).
