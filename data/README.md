# Product database exports

Put the three CSV exports here before running the pipeline (they are not in git: `users.csv`
holds names and e-mails):

- `users.csv`
- `pools.csv`
- `pool_memberships.csv`

Every `*.csv` in this folder is loaded as `raw_<file name>` (see `ingestion/sources.yml`).
