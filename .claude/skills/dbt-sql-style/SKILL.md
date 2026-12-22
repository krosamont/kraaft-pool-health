---
name: dbt-sql-style
description: SQL syntax and style rules for every .sql file under dbt/ (models, tests, snapshots) in the pool health project. Use when writing, editing or reviewing dbt SQL.
---

# dbt SQL style

## Rules

1. **Never `select *`.** Not in the final select, not in a CTE, not as `table.*`. List only the
   columns the model uses. Why: the model must not change silently when an upstream table gains a
   column, and a reader must see what it depends on. The only accepted exception is a query whose
   columns are unknown by design, and it must say so in a comment.
2. **CTEs, read top to bottom**: one import CTE per input (`select col_a, col_b from {{ ref(...) }}`),
   then one CTE per transformation step, then a final `select` that lists every output column.
3. **Qualify columns** when a select reads more than one table (`members.user_id`), and alias every
   table in a subquery (`from {{ ref('int_weeks') }} as weeks`).
4. **Lower case** keywords and functions, 4-space indent, lines up to 100 characters, trailing
   commas, `as` for every alias, `left join` / `inner join` spelled out.
5. **`ref()` and `source()` only**, never a table name written by hand.
6. **Native BigQuery SQL, no custom macro.** The project targets BigQuery only: write
   `safe_cast(x as timestamp)`, `date(ts, 'Europe/Paris')`, `date_trunc(d, week(monday))` directly.
   A macro is justified only when the same non-trivial logic is needed in several models.
7. **Strings**: BigQuery does not accept `''` as an escaped quote; use a typographic apostrophe (’) in
   labels.
8. **Thresholds and lists live in `dbt_project.yml` vars** (`green_threshold`, `holiday_start`,
   `priority_p2_drop`...), never as literals in a model.
9. **Comments say why**, not what: the business reason, the data pitfall, the choice made.
10. **Source names are kept at ingestion** (`userId`, `occurredAt`); staging renames them to
    snake_case. A renamed source field is merged in staging (`coalesce(occurredAt, occuredAt)`).

## Check

```bash
make lint                                  # SQLFluff, 0 issues expected (AM04 select * is on)
.venv/bin/pre-commit run --all-files       # includes the no-select-star hook
```
