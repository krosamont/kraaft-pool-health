"""Load the Kraaft sources (events API + CSV exports) into BigQuery, or DuckDB locally, with dlt.

Ingestion is deliberately "dumb": every field is loaded as it arrives, nothing is renamed,
filtered or deduplicated. All interpretation happens in dbt, where it is versioned, tested and
can be replayed without calling the API again.

- New fields: a field the source starts sending becomes a new column, automatically. It never
  blocks the run; it is reported at the end of the run.
- New CSV exports: every file matching the pattern in ingestion/sources.yml is loaded.
- Where to reach each source (endpoint, cursor, files) lives in ingestion/sources.yml.

    python ingestion/pipeline.py                 # incremental (events) + CSV files
    python ingestion/pipeline.py --full-refresh  # start from scratch
"""

from __future__ import annotations

import argparse
import csv
import json
import os
from pathlib import Path
from typing import Iterator

import dlt
import yaml
from dlt.sources.helpers import requests as dlt_requests
from dlt.sources.helpers.rest_client import RESTClient
from dlt.sources.helpers.rest_client.auth import BearerTokenAuth
from dlt.sources.helpers.rest_client.paginators import JSONResponseCursorPaginator

ROOT = Path(__file__).resolve().parent.parent
SOURCES_CONFIG = Path(__file__).resolve().parent / "sources.yml"
API_BASE_URL = os.environ.get(
    "KRAAFT_API_BASE_URL", "https://events-api-1071381690504.europe-west1.run.app/v1"
)


def load_config(path: Path = SOURCES_CONFIG) -> dict:
    return yaml.safe_load(path.read_text())


def as_text(row: dict) -> dict:
    """Store every value as text, unchanged.

    Values are not interpreted: dates stay in whatever format the source used, "null" strings
    stay "null". Storing everything as text keeps the raw schema stable (dlt would otherwise
    guess a type per column and create variant columns when the guess changes). Nested
    values are kept as JSON text in one column instead of being split into child tables.
    """
    for field, value in row.items():
        if isinstance(value, (dict, list)):
            row[field] = json.dumps(value, ensure_ascii=False)
        elif value is not None and not isinstance(value, str):
            row[field] = str(value)
    return row


def _api_client() -> RESTClient:
    token = os.environ.get("KRAAFT_API_TOKEN")
    if not token:
        raise SystemExit("KRAAFT_API_TOKEN is missing (see .env.example)")
    # Retries on 429 (honouring Retry-After) and on the API's intermittent 503s.
    session = dlt_requests.Client(
        request_timeout=60,
        request_max_attempts=10,
        request_backoff_factor=1,
        respect_retry_after_header=True,
        raise_for_status=False,
    ).session
    return RESTClient(
        base_url=API_BASE_URL,
        auth=BearerTokenAuth(token),
        paginator=JSONResponseCursorPaginator(cursor_path="next_cursor", cursor_param="cursor"),
        data_selector="data",
        session=session,
    )


def events_resource(cfg: dict):
    """Events, appended incrementally on the cursor field (updatedAt).

    - updatedAt rather than occurredAt: some events arrive up to 27 days late.
    - append rather than merge: dlt's BigQuery merge needs a staging dataset, which the brief
      does not allow. The table is therefore a log; stg_events keeps the latest version.
    - updated_since is inclusive: dlt drops the boundary events it has already seen.
    - The position only moves forward after a successful run; it is stored locally and in
      _dlt_pipeline_state, so a fresh machine (Airflow worker, CI runner) resumes correctly.
    """

    @dlt.resource(name=cfg["table"], write_disposition="append", primary_key=cfg["primary_key"])
    def events(cursor=dlt.sources.incremental(cfg["cursor_field"])) -> Iterator[list[dict]]:
        params: dict = {"limit": cfg.get("page_size", 500)}
        if cursor.last_value:
            params["updated_since"] = cursor.last_value
        yield from _api_client().paginate(cfg["endpoint"], params=params)

    return events.add_map(as_text, insert_at=1)


def csv_resources(cfg: dict) -> list:
    """One resource per CSV export found, fully replaced on every run (full exports)."""
    files = sorted((ROOT / cfg["directory"]).glob(cfg["pattern"]))
    if not files:
        raise SystemExit(f"No file matches {cfg['directory']}/{cfg['pattern']}")
    resources = []
    for path in files:

        @dlt.resource(name=f"raw_{path.stem}", write_disposition="replace")
        def rows(path: Path = path) -> Iterator[dict]:
            with path.open(newline="", encoding="utf-8") as f:
                yield from csv.DictReader(f)

        resources.append(rows.add_map(as_text, insert_at=1))
    return resources


@dlt.source(name="kraaft")
def kraaft_source(config: dict):
    return [events_resource(config["events"]), *csv_resources(config["csv"])]


def raw_schema() -> dlt.Schema:
    """The schema the source is loaded with: automatic type detection turned off.

    By default dlt converts ISO-looking strings to timestamps: a "+02:00" date would be shifted
    to UTC and its original text lost. With detection off, every value stays the text it was.
    (Removing it on the source's schema is not enough: it must be passed to pipeline.run.)
    """
    schema = dlt.Schema("kraaft")
    for detection in list(schema.settings.get("detections", [])):
        schema.remove_type_detection(detection)
    return schema


def _bigquery_location(project: str, dataset: str) -> str:
    # dlt assumes "US"; a job started outside the dataset's region fails.
    if os.environ.get("KRAAFT_BQ_LOCATION"):
        return os.environ["KRAAFT_BQ_LOCATION"]
    from google.cloud import bigquery

    return bigquery.Client(project=project).get_dataset(dataset).location


def _destination(dataset: str):
    kind = os.environ.get("KRAAFT_DESTINATION", "bigquery")
    if kind == "duckdb":
        return dlt.destinations.duckdb(
            os.environ.get("KRAAFT_DUCKDB_PATH", str(ROOT / "local.duckdb"))
        )
    if kind == "bigquery":
        # Credentials: gcloud auth application-default login (or a service account in prod).
        project = os.environ.setdefault(
            "DESTINATION__BIGQUERY__CREDENTIALS__PROJECT_ID",
            os.environ.get("KRAAFT_BQ_PROJECT", "kraaft-hiring-sandbox"),
        )
        return dlt.destinations.bigquery(location=_bigquery_location(project, dataset))
    raise SystemExit(f"Unknown KRAAFT_DESTINATION: {kind}")


def _known_columns(pipeline) -> dict[str, set[str]]:
    """Columns dlt knows for each table, from its stored schema (empty on a first run)."""
    try:
        schema = pipeline.default_schema
    except Exception:  # no schema yet
        return {}
    return {
        name: {c for c in schema.get_table_columns(name) if not c.startswith("_dlt")}
        for name in schema.data_table_names()
    }


def _report_new_columns(before: dict[str, set[str]], after: dict[str, set[str]]) -> None:
    """Report columns that appeared during this run in tables that already existed."""
    new = {t: sorted(after[t] - before[t]) for t in after if t in before and after[t] - before[t]}
    if not new:
        return
    print("\nWARNING: the source sent new field(s), loaded as new column(s):")
    for table, columns in sorted(new.items()):
        print(f"  - {table}: {', '.join(columns)}")
    print("Nothing is lost and dbt is unaffected. Use them in a staging model when needed.")
    # In GitHub Actions or Airflow logs, also emit a machine-readable line.
    for table, columns in sorted(new.items()):
        print(f"::warning title=New columns in {table}::{', '.join(columns)}")


def _events_position(pipeline, cfg: dict) -> str | None:
    try:
        return pipeline.state["sources"]["kraaft"]["resources"][cfg["table"]]["incremental"][
            cfg["cursor_field"]
        ]["last_value"]
    except KeyError:
        return None


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--full-refresh", action="store_true", help="reload everything from scratch")
    args = parser.parse_args()

    dataset = os.environ.get("KRAAFT_DATASET")
    if not dataset:
        raise SystemExit("KRAAFT_DATASET is missing (see .env.example)")
    config = load_config()
    events_cfg = config["events"]

    pipeline = dlt.pipeline(
        # One state per destination: a DuckDB run does not move the BigQuery position.
        pipeline_name=f"kraaft_raw_{os.environ.get('KRAAFT_DESTINATION', 'bigquery')}",
        destination=_destination(dataset),
        dataset_name=dataset,  # only one dataset allowed: raw tables and dbt models share it
    )
    before = None if args.full_refresh else _events_position(pipeline, events_cfg)
    columns_before = {} if args.full_refresh else _known_columns(pipeline)

    if args.full_refresh:
        # write_disposition="replace" on top of drop_sources: if the local state is lost,
        # drop_sources does not know what to drop and the history would be appended twice.
        info = pipeline.run(
            kraaft_source(config),
            schema=raw_schema(),
            refresh="drop_sources",
            write_disposition="replace",
        )
    else:
        info = pipeline.run(kraaft_source(config), schema=raw_schema())
    print(info)

    counts = pipeline.last_trace.last_normalize_info.row_counts
    print("Rows loaded:", {k: v for k, v in counts.items() if not k.startswith("_dlt")})
    after = _events_position(pipeline, events_cfg)
    print(f"Events: resumed from {before or 'the beginning'} -> {after} "
          f"({counts.get(events_cfg['table'], 0)} new or updated)")
    _report_new_columns(columns_before, _known_columns(pipeline))
    if before and after and after < before:
        raise SystemExit("The incremental position went backwards: check the load")


if __name__ == "__main__":
    main()
