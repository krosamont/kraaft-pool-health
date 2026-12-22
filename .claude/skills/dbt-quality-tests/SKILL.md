---
name: dbt-quality-tests
description: Data quality rules for the pool health dbt project - which tests every model needs, severities, unit tests, freshness and volume checks, and how to verify a change end to end. Use when adding a model, a column or a business rule, or before delivering a change.
---

# dbt quality and tests

## Every model

- **Primary key**: `unique` + `not_null` on a single key, or
  `dbt_utils.unique_combination_of_columns` on a composite one, with `severity: error`. A duplicate
  stops the build, so downstream tables are not rebuilt on bad data and CS keeps last week's table.
- **Natural key** when the primary key is a hash (`stg_pool_memberships`: `user_id` + `pool_id`).
- `not_null` on the columns the logic relies on; `accepted_values` on labels (`green`, `orange`,
  `red`; `P1`, `P2`, `P3`); `expression_is_true` / `accepted_range` for invariants
  (`active_users <= total_users`, rate between 0 and 1).

## Severities

| Situation | Severity | Why |
|---|---|---|
| Duplicate key, broken grain | `error` | Every count downstream would be wrong |
| Orphan rows (membership without pool, event without user) | `warn`, `error_if` above a threshold | A few rows must not deprive CS of its table |
| Contact missing on the latest week | `warn` with `where: is_latest_week` | CS must find someone else, the score is still right |

## Business rules

- Every threshold or rule gets a **unit test** with edge cases: exactly 80% is green, exactly 50% is
  orange; holiday weeks skipped; a pool turning red is P1.
- Unit test inputs use the model's real upstream refs (snapshots included, with an old closed
  version that must be ignored).

## Pipeline checks

- **Freshness** on the sources: warn after 8 days, error after 15.
- **Volume** (`tests/assert_weekly_active_users_volume.sql`, warn): active users of the latest
  week below half the 4-week average usually means an incomplete load.

## Verify a change

```bash
make lint
cd dbt && dbt build                 # models, snapshots, tests: ERROR=0 expected
dbt build --full-refresh            # incremental models: same result as the incremental run
```
Then compare the final table with the previous version (row count and figures), and say what was
checked and what was not.
