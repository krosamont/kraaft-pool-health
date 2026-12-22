# Database schema

Everything lives in one BigQuery dataset (`kraaft-hiring-sandbox.kevin_rosamont`); the layer is read
from the table prefix. Columns and types below come from the dbt catalog (BigQuery). The diagrams
render on GitHub.

Full dbt documentation (descriptions of every model and column, tests, lineage graph): run
`make docs`.

## 1. Lineage: which table is built from which

```mermaid
flowchart LR
    subgraph Sources
        API[Events API]
        CSV[CSV exports]
    end
    subgraph raw["raw_* (dlt, as received)"]
        re[raw_events]
        ru[raw_users]
        rp[raw_pools]
        rm[raw_pool_memberships]
    end
    subgraph stg["stg_* (cleaned)"]
        se[stg_events]
        su[stg_users]
        sc[stg_user_contacts]
        sp[stg_pools]
        sm[stg_pool_memberships]
    end
    subgraph snap["snap_* (history)"]
        nu[snap_users]
        np[snap_pools]
        nm[snap_pool_memberships]
        nh[snap_pool_health_weekly]
    end
    subgraph int["int_* (building blocks)"]
        iw[int_weeks]
        im[int_pool_members_weekly]
        ia[int_user_active_weeks]
        ic[int_user_contacts]
    end
    subgraph marts["marts (read by Metabase)"]
        w[pool_health_weekly]
        p[pool_health_priorities]
        h[pool_health_history]
    end
    API --> re
    CSV --> ru & rp & rm
    re --> se --> ia
    se --> iw
    ru --> su --> nu
    ru --> sc
    sc & nu --> ic
    rp --> sp --> np
    rm --> sm --> nm
    nu & np & nm & iw --> im
    im & ia & np --> w
    w --> nh --> h
    w & im & nm & iw & ia & ic --> p
```

## 2. Modelled tables: keys and relationships

PK = primary key (tested unique and not null, blocking). FK = refers to another table's key. Snapshots
have the same columns as the model they copy, plus `dbt_valid_from` / `dbt_valid_to` (empty = latest
version); downstream models read only the latest version.

```mermaid
erDiagram
    stg_pools ||--o{ stg_pool_memberships : "has members"
    stg_users ||--o{ stg_pool_memberships : "belongs to pools"
    stg_users ||--o{ stg_events : "generates"
    stg_users ||--|| stg_user_contacts : "contact details"
    stg_pools ||--o{ pool_health_weekly : "scored each week"
    pool_health_weekly ||--|| pool_health_priorities : "same pool and week"
    pool_health_weekly ||--o{ pool_health_history : "published versions"
    stg_user_contacts ||--o{ pool_health_priorities : "contact, via int_user_contacts"

    stg_pools {
        string pool_id PK
        string pool_name
        date created_date
        date archived_date
        bool is_internal_pool
    }
    stg_users {
        string user_id PK
        bool is_kraaft_employee
        timestamp created_at
        timestamp updated_at
        timestamp deleted_at
    }
    stg_user_contacts {
        string user_id PK "FK stg_users, PII"
        string contact_name "PII"
        string contact_email "PII"
    }
    stg_pool_memberships {
        string membership_id PK "hash of user_id + pool_id"
        string user_id FK
        string pool_id FK
        string role "admin, member, guest"
        timestamp joined_at
        timestamp left_at
    }
    stg_events {
        string event_id PK
        string user_id FK
        string event_name "view-home, ..."
        string platform
        timestamp occurred_at "partition (day)"
        timestamp updated_at
        string dlt_load_id "incremental cursor"
    }
    pool_health_weekly {
        date week_start PK
        string pool_id PK "FK stg_pools"
        string pool_name
        int total_users
        int active_users
        int inactive_users
        float active_rate
        string health_status "green, orange, red"
        float previous_active_rate
        string previous_health_status
        float active_rate_change
        string health_trend
        bool is_latest_week
    }
    pool_health_priorities {
        date week_start PK
        string pool_id PK "FK stg_pools"
        int pool_size
        int active_users
        float usage_rate
        string health_status
        float usage_rate_change_1w
        float usage_rate_change_4w
        float usage_rate_change_8w
        string priority "P1, P2, P3"
        string priority_reason
        string contact_user_id FK "int_user_contacts"
        string contact_name "PII"
        string contact_email "PII"
        bool is_holiday_period
        bool is_latest_week
    }
    pool_health_history {
        date week_start PK
        string pool_id PK
        int version_number PK
        float active_rate
        string health_status
        timestamp published_at
        timestamp replaced_at
        bool is_current_version "one per pool and week"
        float active_rate_change_since_first
    }
```

`pool_health_priorities` also has `previous_health_status`, `previous_usage_rate`,
`contact_was_active_last_week`, `admin_count` and `pool_name`, left out of the diagram
for readability.

## 3. Joins: how the tables are combined

Every join used by the models, in build order. Snapshots are always filtered on
`dbt_valid_to is null` (latest version) before joining.

| Model | Left table | Join | Right table | On | Why this join type |
|---|---|---|---|---|---|
| `int_weeks` | latest event week (from `stg_events`) | `cross join unnest` | `generate_date_array` of Mondays | — (one-row table) | Keeps complete weeks only: `week_start` < the week of the latest `updated_at` |
| `int_pool_members_weekly` | `snap_pool_memberships` | `inner join` | `snap_users` (not Kraaft employees) | `user_id` | Drops Kraaft employees and users missing from the export |
| `int_pool_members_weekly` | `snap_pool_memberships` | `inner join` | `snap_pools` (not the demo pool) | `pool_id` | Drops the demo pool and unknown pools (3 orphan memberships) |
| `int_pool_members_weekly` | memberships | `cross join` + filter | `int_weeks` | `joined_date ≤ week_end`, and `left_date`, the user's `deleted_date` and the pool's `archived_date` empty or `> week_end` (Paris dates) | One row per member per week they were in the pool on Sunday night |
| `pool_health_weekly` | `int_pool_members_weekly` | `left join` | `int_user_active_weeks` | `user_id`, `week_start` | **Left**: inactive members must stay in the denominator (no match = inactive) |
| `pool_health_weekly` | weekly counts | `inner join` | `snap_pools` | `pool_id` | Adds `pool_name` |
| `pool_health_priorities` | `pool_health_weekly` | `left join` | same table, normal weeks only (windows) | `pool_id`, `week_start` | **Left**: holiday weeks stay, with empty comparisons |
| `pool_health_priorities` | `int_pool_members_weekly` (latest week) | `inner join` | `snap_pool_memberships` (role `admin`) | `pool_id`, `user_id` | Keeps the admins present in the latest week |
| `pool_health_priorities` | admins | `left join` | `int_user_active_weeks` (last active week per user) | `user_id` | **Left**: an admin never active stays a candidate, ranked last |
| `pool_health_priorities` | chosen admin (rank 1) | `left join` | `int_user_contacts` | `user_id` | **Left**: an admin without contact details is still shown |
| `pool_health_priorities` | weekly rows | `left join` | main contact | `pool_id` | **Left**: a pool with no admin keeps its row (warning-level test) |
| `int_user_contacts` | `stg_user_contacts` | `inner join` | `snap_users` (latest version) | `user_id` | Contacts follow the same users as the score; no personal data in snapshots, so names come from staging |
| `pool_health_history` | `snap_pool_health_weekly` | — | — | — | No join: window functions over versions of (`pool_id`, `week_start`) |

Integrity checks on these keys (dbt tests): `relationships` from `stg_pool_memberships.pool_id` to
`stg_pools` and from `stg_events.user_id` to `stg_users` (warn: 3 and 19 orphans), and uniqueness of
every primary key above (blocking).

## 4. Intermediate tables

| Table | Key | Columns | Role |
|---|---|---|---|
| `int_weeks` | `week_start` | `week_start`, `week_end` | Every complete week covered |
| `int_pool_members_weekly` | `week_start`, `pool_id`, `user_id` | same | Denominator: who is in each pool on Sunday night |
| `int_user_active_weeks` | `user_id`, `week_start` | same | Numerator: who opened the home screen that week |
| `int_user_contacts` | `user_id` | `contact_name`, `contact_email` (PII) | Contact details of the current users, for the CS contact |

## 5. Raw tables (as received, all text)

| Table | Columns | Loaded |
|---|---|---|
| `raw_events` | `id`, `name`, `userId`, `platform`, `updatedAt`, `occuredAt`, `occurredAt`, `_dlt_load_id`, `_dlt_id` | Appended (incremental on `updatedAt`) |
| `raw_users` | `id`, `name`, `email`, `createdAt`, `updatedAt`, `deletedAt`, `_dlt_*` | Replaced each run |
| `raw_pools` | `id`, `name`, `createdAt`, `archivedAt`, `_dlt_*` | Replaced each run |
| `raw_pool_memberships` | `userId`, `poolId`, `role`, `joinedAt`, `leftAt`, `_dlt_*` | Replaced each run |

Column names are the source's own (nothing renamed at ingestion); staging renames them to snake_case.
`occuredAt` and `occurredAt` are the same field before and after the API renamed it on 2026-08-24;
`stg_events` merges them. `_dlt_load_id` identifies the load that brought a row; `_dlt_*` tables
(`_dlt_loads`, `_dlt_pipeline_state`, `_dlt_version`) hold dlt's load history and incremental position.
