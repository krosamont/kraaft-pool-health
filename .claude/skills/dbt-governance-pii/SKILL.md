---
name: dbt-governance-pii
description: Documentation, definitions and personal-data (PII) rules for the pool health project - single definitions, descriptions in BigQuery, where names and e-mails may appear and how they are flagged and masked. Use when documenting a model, adding a column, or touching user names, e-mails or contacts.
---

# Governance and personal data

## Documentation

- Every model and every column is described in its folder's `.yml`.
- A column that appears in several models has **one definition**, written once in
  `dbt/models/_definitions.md` (`{% docs def_... %}`) and reused with `"{{ doc('def_...') }}"`.
  Same name, same meaning everywhere; a different meaning gets a different name.
- `persist_docs` copies descriptions into BigQuery (Schema tab); labels mark the layer.
- After a model change, regenerate the docs (`make docs`) and the schema page (`docs/schema.html`).

## Personal data (names, e-mails, phone numbers)

1. **Not in the score.** `stg_users` keeps no name and no e-mail; the health score does not need them.
2. **Isolated.** Names and e-mails come out of the raw data in one staging model only,
   `stg_user_contacts`, are matched to the current users in `int_user_contacts`, and reach one mart
   only, `pool_health_priorities` (the CS contact).
3. **Flagged.** Those models have `meta: {contains_pii: true}` (copied into BigQuery labels); access to them
   must be restricted (CS and data team).
4. **Never in a snapshot.** Snapshots are never dropped: a deleted user's e-mail would stay forever
   and the right to erasure could not be honoured. The contact uses the current value only.
5. **Masked outside the warehouse.** In the README, docs, artifacts, screenshots and logs, e-mails are
   shown as `v•••@domain`.
6. **Raw tables hold personal data** (`raw_users`): the dataset itself must have restricted access.

## Secrets

The API token lives only in `.env` (git-ignored) or in the scheduler's secrets; never in code, docs,
logs or commit messages. The `no-api-token` pre-commit hook refuses it.
