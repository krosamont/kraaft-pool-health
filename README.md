# Pool health — Analytics Engineer take-home (Kraaft)

Every Monday, the CS team wants to know which customers are disengaging. This repo builds
`pool_health_weekly`: **1 row per pool and per complete week**, with the share of the pool's users who
opened the home screen (`view-home`) and the resulting colour: **green ≥ 80%, orange ≥ 50%, red
otherwise**.

```
Events API ─┐
            ├─ dlt (Python) ─► raw_* ─► stg_* ─► int_* ─► pool_health_weekly ─► Metabase
CSV exports ┘                  (one BigQuery dataset: kraaft-hiring-sandbox.kevin_rosamont)
```

Latest complete week (14–20 September 2026): **11 green, 17 orange, 9 red** out of 37 customers.
Message to the CS team: [MESSAGE_CS.md](MESSAGE_CS.md).

## Running the pipeline

Requirements: Python 3.12, `make`, and `gcloud auth application-default login` with an account that has
access to `kraaft-hiring-sandbox`.

The three CSV exports from the brief go in `data/` (not committed: they contain names and e-mails;
see [data/README.md](data/README.md)).

```bash
cp .env.example .env     # set KRAAFT_API_TOKEN and KRAAFT_DATASET
make setup               # venv, dependencies, dbt packages, pre-commit hooks
make run                 # ingestion (new events only), source freshness, dbt build (models + tests)
make reset               # replay everything from scratch
```

A first load takes about 3 minutes (API rate limit); later runs take a few seconds. The SQL is plain
BigQuery SQL, with no custom macro.

## The weekly table (`pool_health_weekly`)

The brief's output: 1 row per pool and per complete week (432 rows: 37 pools × 12 weeks, fewer for pools
created later). The CS view of the week, in Metabase or BigQuery:

```sql
select pool_name, total_users, active_users, active_rate, health_status,
       previous_active_rate, active_rate_change, health_trend
from `kraaft-hiring-sandbox.kevin_rosamont.pool_health_weekly`
where is_latest_week
order by active_rate
```

<details>
<summary>Result for the week of 14–20 September 2026 (37 pools, lowest rate first)</summary>

| Pool | Users | Active | Rate | Status | Previous week | Change (pts) | Trend |
|---|--:|--:|--:|---|--:|--:|---|
| thule-serrurerie | 6 | 0 | 0 % | red | 0 % | +0.0 | stable |
| dagobah-paysage | 17 | 4 | 24 % | red | 28 % | -4.2 | stable |
| neverland-carrelage | 9 | 3 | 33 % | red | 33 % | +0.0 | stable |
| mordor-terrassement | 183 | 64 | 35 % | red | 39 % | -3.8 | stable |
| krypton-isolation | 28 | 10 | 36 % | red | 61 % | -25.0 | declining |
| atlantide-construction | 409 | 169 | 41 % | red | 42 % | -0.5 | stable |
| bespin-toiture | 11 | 5 | 45 % | red | 55 % | -9.1 | declining |
| naboo-sols | 11 | 5 | 45 % | red | 55 % | -9.1 | declining |
| narnia-elec | 62 | 29 | 47 % | red | 52 % | -4.8 | declining |
| arrakis-forage | 24 | 12 | 50 % | orange | 52 % | -2.4 | stable |
| troie-echafaudage | 12 | 6 | 50 % | orange | 58 % | -8.3 | stable |
| pandora-reseaux | 40 | 21 | 52 % | orange | 42 % | +10.0 | improving |
| gotham-tp | 75 | 43 | 57 % | orange | 51 % | +6.7 | stable |
| ithaque-ascenseurs | 10 | 6 | 60 % | orange | 80 % | -20.0 | declining |
| hoth-climatisation | 8 | 5 | 62 % | orange | 25 % | +37.5 | improving |
| asgard-genie-civil | 297 | 189 | 64 % | orange | 67 % | -3.4 | stable |
| avalon-demolition | 9 | 6 | 67 % | orange | 67 % | +0.0 | stable |
| endor-bois | 16 | 11 | 69 % | orange | 88 % | -18.8 | declining |
| pixel-peinture | 10 | 7 | 70 % | orange | 70 % | +0.0 | stable |
| shire-menuiserie | 17 | 12 | 71 % | orange | 82 % | -11.8 | declining |
| oz-couverture | 7 | 5 | 71 % | orange | 86 % | -14.3 | declining |
| westeros-maconnerie | 43 | 31 | 72 % | orange | 81 % | -9.3 | declining |
| springfield-renov | 18 | 13 | 72 % | orange | 50 % | +22.2 | stable |
| tatooine-voirie | 54 | 40 | 74 % | orange | 85 % | -11.1 | declining |
| babel-cloisons | 8 | 6 | 75 % | orange | 88 % | -12.5 | declining |
| sparta-beton | 8 | 6 | 75 % | orange | 75 % | +0.0 | stable |
| hyrule-tp | 98 | 79 | 81 % | green | 71 % | +9.2 | improving |
| wakanda-batiment | 255 | 211 | 83 % | green | 80 % | +2.3 | stable |
| eldorado-piscines | 6 | 5 | 83 % | green | 83 % | +0.0 | stable |
| vulcain-soudure | 14 | 12 | 86 % | green | 79 % | +7.1 | improving |
| rivendell-renovation | 32 | 28 | 88 % | green | 94 % | -6.2 | stable |
| olympe-charpente | 56 | 50 | 89 % | green | 89 % | +0.0 | stable |
| poudlard-tp | 85 | 76 | 89 % | green | 85 % | +4.7 | stable |
| coruscant-facades | 11 | 10 | 91 % | green | 91 % | +0.0 | stable |
| kamino-etancheite | 12 | 11 | 92 % | green | 75 % | +16.7 | improving |
| jurassic-fondations | 18 | 18 | 100 % | green | 94 % | +5.6 | stable |
| lilliput-renov | 6 | 6 | 100 % | green | 83 % | +16.7 | stable |

*Users*: users in the pool on Sunday night. *Active*: those who opened the home screen during the week.
*Rate*: active ÷ users. *Trend*: colour compared with the previous week (declining, improving, stable,
new).
</details>

| Column | Meaning |
|---|---|
| `week_start`, `week_end` | Monday and Sunday of the week (Paris time) |
| `pool_id`, `pool_name` | The pool (customer) |
| `total_users`, `active_users`, `inactive_users` | Users in the pool on Sunday night, those active that week, the rest |
| `active_rate` | `active_users / total_users`, between 0 and 1 |
| `health_status` | `green` (≥ 0.8), `orange` (≥ 0.5), `red` |
| `previous_active_rate`, `previous_health_status`, `active_rate_change`, `health_trend` | Same pool, the week before |
| `is_latest_week` | The latest complete week (the Monday view) |

## The score

| Question | Choice (to validate with CS) |
|---|---|
| Week | Monday → Sunday, Paris time; complete weeks only |
| Pool user (denominator) | Open membership and active account on Sunday night, all roles |
| Excluded | `@kraaft.co` employees, the `kraaft-demo` pool, archived pools |
| Active (numerator) | At least one `view-home` during the week |
| Thresholds | Inclusive: exactly 80% = green, exactly 50% = orange |
| User in several pools | Counted active in each: events carry no pool |

How it is built:
- `stg_*` clean each source;
- `int_weeks` lists the complete weeks;
- `int_pool_members_weekly` gives who is in each pool on Sunday night;
- `int_user_active_weeks` gives who opened the home screen that week;
- `pool_health_weekly` divides the two, applies the thresholds (`health_status` macro) and adds last
  week's rate and colour.

Thresholds live in `dbt/dbt_project.yml`. Every column is defined once in
`dbt/models/_definitions.md` and copied into BigQuery's Schema tab.

## Data pitfalls

Found by profiling the data before modelling. None of them crashes the pipeline; all of them silently
skew the result.

| Source | Pitfall | Handling |
|---|---|---|
| API | Overlapping pages (585 duplicates) | Deduplicated on `id`, latest `updatedAt` wins (`stg_events`) |
| API | `occuredAt` renamed `occurredAt` on 2026-08-24 | Both kept in raw, merged in `stg_events` |
| API | Three date formats (`Z`, `+02:00`, no offset) | Converted to UTC; no offset = UTC, checked against `updatedAt` |
| API | `view-home`, `view_home`, `View-Home` (18% of home views use the variants) | Name normalised |
| API | Events up to 27 days late | Loaded on `updatedAt`, not on the event date, so late events are not missed |
| CSV | 40 duplicate users, 20 duplicate memberships | One row per key: latest `updatedAt` for users; for a (user, pool) pair, latest `joinedAt`, then open membership, then highest role |
| CSV | `null`, `NULL` and empty for "no value" | `safe_cast` gives null; text columns compared to `''` / `'null'` |
| CSV | Referenced pool missing, two pools named `gotham-tp` | Joins on `pool_id`; warning-level test |
| CSV | `@kraaft.co` accounts inside a customer pool | Excluded from the score |

Ingestion (`ingestion/pipeline.py`, dlt) loads everything as received: the source's column names
(`userId`, `occurredAt`), every value as text, no filtering or deduplication. Staging renames to
snake_case. All the handling above is in dbt, where it is tested and can be replayed without calling
the API. A new field from the API becomes a new column and is reported, never blocking the run.

## Tests

`dbt build` runs 92 checks: 90 pass, and 2 warnings are expected (3 memberships point to a missing pool,
19 events to a missing user).

| Test | What it protects |
|---|---|
| Primary key unique and not null on every model (severity `error`) | A duplicate would inflate every count: the build stops and CS keeps last week's table |
| Unit tests | Exactly 80% is green, exactly 50% orange; one row per (user, pool) whatever the duplicates; weeks cut at midnight Paris time (Sunday 23:30 vs Monday 00:30, summer and winter time); an older version of an event never replaces a newer one; priorities skip holidays |
| `active_users ≤ total_users`, rate between 0 and 1, accepted colours | The score's own invariants |
| Referential integrity (warn, blocks above a threshold) | Orphan rows are reported without depriving CS of the table |
| Source freshness (warn after 8 days, error after 15) | A stalled load is not mistaken for disengagement |
| Volume (warn) | Active users dropping under half the 4-week average usually means an incomplete load |

SQL style is checked by SQLFluff and pre-commit hooks (no `select *`, no API token in the code), before
each commit and again on GitHub at every push (`.github/workflows/ci.yml`, with `dbt parse`). The unit
tests also run there on BigQuery once the `GCP_SA_KEY` secret exists.

## Limitations

- The latest week is provisional: about 3% of home views arrive after the following Monday.
- Small pools: with 6 users, one person weighs 17 points.
- August turns almost everyone red: the brief's rule cannot tell holidays from disengagement.
- A user in several pools counts as active in each of them: events carry no pool, so there is no way
  to know where they worked. Measured on the latest week: 80 such users, in 34 of the 37 pools; they
  are more active than the others (72% vs 60%). Without them, a pool's rate moves by 0.5 point on
  average and 12.5 points at most, and 3 colours would change, in both directions (pandora-reseaux
  53% → 49%, arrakis-forage 50% → 48%, sparta-beton 75% → 83%). Fixing it needs a pool on the event,
  to ask the product team.

## Going further (beyond the brief)

Built on top of the score, in the same dataset; not needed to read `pool_health_weekly`.

### Who CS calls first (`pool_health_priorities`)

1 row per pool and week: the rate change over 1, 4 and 8 weeks (August weeks skipped), a priority with
its reason, and the pool's contact (the admin who used the app most recently). It contains personal
data (contact name and e-mail), so its access should be restricted. The rules and thresholds are
proposals, to set with CS (`dbt/dbt_project.yml`):

| Priority | When |
|---|---|
| **P1** | just turned red; or −15 points vs the 4-week average; or −20 points vs the 8-week average |
| **P2** | green → orange; or −10 points vs the 4- or 8-week average; or red for several weeks |
| **P3** | everything else (21 pools this week) |

Week of 14 September, P1 and P2 (e-mails masked here, complete in the table):

```sql
select priority, pool_name, pool_size, active_users, usage_rate,
       previous_health_status, health_status,
       usage_rate_change_1w, usage_rate_change_4w, usage_rate_change_8w,
       priority_reason, contact_name, contact_email, contact_was_active_last_week
from `kraaft-hiring-sandbox.kevin_rosamont.pool_health_priorities`
where is_latest_week and priority in ('P1', 'P2')
order by priority, usage_rate_change_8w
```

| Prio. | Company | Pool size | Active | Usage rate | Status | 1 wk | 4 wk | 8 wk | Reason | Contact |
|---|---|--:|--:|--:|---|--:|--:|--:|---|---|
| **P1** | mordor-terrassement | 183 | 64 | 35 % | red → red | -3.8 | -12.0 | -25.9 | steady drop over 8 weeks | Vivienne Paul · v•••@free.fr |
| **P1** | krypton-isolation | 28 | 10 | 36 % | orange → red | -25.0 | -21.4 | -23.2 | just turned red | Zaria Rangel · z•••@free.fr |
| **P1** | dagobah-paysage | 17 | 4 | 24 % | red → red | -4.2 | -11.0 | -20.5 | steady drop over 8 weeks | Alejandro Preston · a•••@gmail.com · inactive themself |
| **P1** | bespin-toiture | 11 | 5 | 45 % | orange → red | -9.1 | -13.6 | -6.8 | just turned red | Lilly Sutton · no e-mail |
| **P1** | naboo-sols | 11 | 5 | 45 % | orange → red | -9.1 | +6.8 | -6.8 | just turned red | Hassan McBride · h•••@wanadoo.fr · inactive themself |
| **P1** | narnia-elec | 62 | 29 | 47 % | orange → red | -4.8 | -2.3 | -1.0 | just turned red | Kara Sierra · k•••@outlook.fr |
| **P2** | shire-menuiserie | 17 | 12 | 71 % | green → orange | -11.8 | -13.0 | -15.7 | just turned orange | Kyro Watkins · k•••@wanadoo.fr |
| **P2** | neverland-carrelage | 9 | 3 | 33 % | red → red | +0.0 | -12.5 | -10.8 | drop over 4 weeks | Finnley Best · f•••@outlook.fr · inactive themself |
| **P2** | babel-cloisons | 8 | 6 | 75 % | green → orange | -12.5 | -9.4 | -9.4 | just turned orange | Dion Sheppard · d•••@orange.fr |
| **P2** | westeros-maconnerie | 43 | 31 | 72 % | green → orange | -9.3 | -8.5 | -8.8 | just turned orange | Elisha Castillo · e•••@wanadoo.fr |
| **P2** | oz-couverture | 7 | 5 | 71 % | green → orange | -14.3 | -10.7 | -5.3 | just turned orange | Calliope Gibbs · c•••@gmail.com |
| **P2** | ithaque-ascenseurs | 10 | 6 | 60 % | green → orange | -20.0 | +2.2 | -3.6 | just turned orange | Laurel Wilcox · l•••@gmail.com |
| **P2** | tatooine-voirie | 54 | 40 | 74 % | green → orange | -11.1 | -2.3 | -0.4 | just turned orange | Maximo Jacobs · m•••@free.fr |
| **P2** | atlantide-construction | 409 | 169 | 41 % | red → red | -0.5 | +2.5 | +2.4 | red for several weeks | Calliope Williams · c•••@free.fr |
| **P2** | endor-bois | 16 | 11 | 69 % | green → orange | -18.8 | +3.9 | +9.1 | just turned orange | Samuel Quintero · s•••@wanadoo.fr |
| **P2** | thule-serrurerie | 6 | 0 | 0 % | red → red | +0.0 | – | – | red for several weeks | Kellan Ingram · k•••@outlook.fr · inactive themself |

Pool size: users in the pool on Sunday night. Active: those who opened the home screen that week.
Usage rate: active ÷ pool size. Changes in points of usage rate.

### How it is built

- **Snapshots: keeping what the exports overwrite.** The CSV files only describe today, and
  `pool_health_weekly` is rebuilt every Monday, so neither remembers last week. A dbt snapshot
  (`dbt/snapshots/_snapshots.yml`) is a table that keeps every version of a row: at each `dbt build`, a
  changed row gets a new version and the old one is closed (`dbt_valid_to` = run date).
  - `snap_users`, `snap_pools`, `snap_pool_memberships`: an admin turned member, a corrected join date,
    a removed membership stay visible.
  - `snap_pool_health_weekly`: the score as CS saw it on a given Monday, before late events corrected
    it; `pool_health_history` shows each published version.
  - The models read the latest version only (`where dbt_valid_to is null`); a test checks there is
    exactly one per key.
  - Limits: history starts at the first run; snapshots run with `dbt build`, not `dbt run`; no personal
    data in a snapshot, so contact names come from staging (`stg_user_contacts`) and are matched to the
    current users in `int_user_contacts`.
- **Scale.** `stg_events` is incremental: each run reads only the new dlt loads, and the version with
  the latest `updatedAt` wins, including against the version already stored. The table is partitioned by
  day and clustered by user and event name, so weekly queries read only what they need; the merge itself
  still reads the whole table. Everything downstream is rebuilt from it, so a corrected event moves its
  activity to the right week. At today's volume plain views would be enough. Not handled: an event
  deleted at the source is never sent again by the API, so only a full reload (`make reset`) removes it.
- **Scheduling: GitHub Actions today, Airflow in production.**
  - `.github/workflows/weekly_run.yml` runs `make run` every Monday at 6 am. It has not run yet: it
    needs three secrets, and the CSV exports, which are not in git (in production they would be
    dropped in a Cloud Storage bucket that the run reads).
  - `orchestration/dags/kraaft_pool_health.py` is the same run as an Airflow DAG (a sketch, not
    deployed): three tasks, `ingest → freshness → dbt_build`. What it adds: a failed step is rerun
    alone (dbt again without calling the API), retries on the API's 503s, never two runs at once (they
    would both move the load position), and a run history with alerts.
- **Documentation.**
  - [docs/SCHEMA.md](docs/SCHEMA.md): lineage, keys and joins.
  - `make docs`: the dbt documentation (every model and column, tests, lineage graph) in the browser.
  - [.claude/skills/](.claude/skills/README.md): the project's rules written for Claude Code.

## Delivery status

- [x] Run end to end in `kraaft-hiring-sandbox.kevin_rosamont`: 168,907 events and 3 CSV exports
  loaded; `dbt build` 90 pass, 2 expected warnings
- [x] A second run loads no new event; the score is identical after a full reload (432 rows, no
  published score changed)
- [ ] Weekly schedule: needs the repository secrets

## Time spent and AI usage

- Time spent: 4 hours
- AI: Claude Code used for profiling, code, tests and documentation; every choice reviewed and validated by me.
  The rules it had to follow are in `.claude/skills/`
