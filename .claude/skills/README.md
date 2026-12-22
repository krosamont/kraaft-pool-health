# Claude Code skills for this repo

A **skill** is a folder with a `SKILL.md` file: a short set of rules that Claude Code loads when a
task matches its `description` (or when you type `/<skill-name>`). These skills hold the constraints
this project was built with, so that any later change made with Claude (or read by a human) follows
the same rules. They are the written form of what the CI, the pre-commit hooks and the dbt tests
enforce.

| Skill | Use it when | Main constraints |
|---|---|---|
| [`dbt-sql-style`](dbt-sql-style/SKILL.md) | Writing or editing any `.sql` in `dbt/` | Lower case, CTEs, **no `select *`**, explicit and qualified columns, native BigQuery SQL, no custom macro, SQLFluff clean |
| [`dbt-model-config`](dbt-model-config/SKILL.md) | Creating a model or changing how it is built | Layer prefix, `config()` block with materialization, tags, grain, primary key and PII flag; incremental and snapshot rules |
| [`dbt-quality-tests`](dbt-quality-tests/SKILL.md) | Adding a model, a column or a business rule | Blocking primary key tests, warn-level integrity tests with thresholds, unit tests for rules, freshness and volume checks, how to verify a change |
| [`dbt-governance-pii`](dbt-governance-pii/SKILL.md) | Documenting, exposing or adding personal data | One definition per column (`_definitions.md`), descriptions everywhere, personal data isolated in `contains_pii` models, masked outside the warehouse |
| [`raw-ingestion`](raw-ingestion/SKILL.md) | Touching `ingestion/` | Load as received, never rename or filter at ingestion, new fields reported not rejected, never expose the API token |

## Where each constraint is enforced

| Constraint | Written in | Enforced by |
|---|---|---|
| SQL style, no `select *` | `dbt-sql-style` | SQLFluff (`make lint`, pre-commit), `no-select-star` pre-commit hook |
| Primary keys unique and not null | `dbt-quality-tests` | dbt tests, severity `error` (stops the build) |
| Config block in every model | `dbt-model-config` | Code review (the block is the only place materialization is set) |
| Personal data isolated | `dbt-governance-pii` | `contains_pii` meta and labels, review; restricted access to those tables |
| API token never committed | `raw-ingestion` | `no-api-token` pre-commit hook, `.env` in `.gitignore` |
