"""Ingestion des sources brutes Kraaft vers BigQuery (ou DuckDB en local) avec dlt.

Deux sources :
  - l'API events  -> table raw_events            (append incrémental sur updatedAt)
  - les 3 CSV     -> raw_pools / raw_users / raw_pool_memberships (remplacement complet)

Principe : on charge les données TELLES QUELLES (tout en texte, doublons compris).
Tout le nettoyage (dédoublonnage, dates, noms d'events) se fait dans dbt, là où il est
visible, versionné et testé.

Usage :
    python ingestion/pipeline.py                 # incrémental (events) + CSV
    python ingestion/pipeline.py --full-refresh  # repart de zéro
"""

from __future__ import annotations

import argparse
import csv
import os
from pathlib import Path
from typing import Iterator

import dlt
from dlt.sources.helpers import requests as dlt_requests
from dlt.sources.helpers.rest_client import RESTClient
from dlt.sources.helpers.rest_client.auth import BearerTokenAuth
from dlt.sources.helpers.rest_client.paginators import JSONResponseCursorPaginator

ROOT = Path(__file__).resolve().parent.parent
DATA_DIR = ROOT / "data"

API_BASE_URL = os.environ.get(
    "KRAAFT_API_BASE_URL",
    "https://events-api-1071381690504.europe-west1.run.app/v1",
)
PAGE_SIZE = 500  # maximum accepté par l'API

# Toutes les colonnes brutes sont chargées en texte : les formats de date de l'API
# ne sont pas homogènes et les CSV contiennent des "null" littéraux. On ne veut pas
# que dlt devine un type et crée des colonnes variantes ; le typage se fait dans dbt.
def _text() -> dict:
    return {"data_type": "text", "nullable": True}


EVENT_COLUMNS = {
    c: _text()
    for c in ("id", "name", "userId", "platform", "updatedAt", "occuredAt", "occurredAt")
    # NB : l'API a renommé occuredAt -> occurredAt en cours de route (24/08/2026).
    # On déclare les deux pour que les deux colonnes existent toujours côté dbt.
}


def _api_client() -> RESTClient:
    token = os.environ.get("KRAAFT_API_TOKEN")
    if not token:
        raise SystemExit("KRAAFT_API_TOKEN manquant (voir .env.example)")
    # Le client HTTP de dlt réessaie tout seul sur 429 (en respectant Retry-After)
    # et sur les 5xx (l'API renvoie de temps en temps des 503 "upstream timeout").
    session = dlt_requests.Client(
        request_timeout=60,
        request_max_attempts=10,
        request_backoff_factor=1,
        respect_retry_after_header=True,
        raise_for_status=False,  # RESTClient lève lui-même l'erreur une fois les essais épuisés
    ).session
    return RESTClient(
        base_url=API_BASE_URL,
        auth=BearerTokenAuth(token),
        paginator=JSONResponseCursorPaginator(cursor_path="next_cursor", cursor_param="cursor"),
        data_selector="data",
        session=session,
    )


@dlt.resource(
    name="raw_events",
    write_disposition="append",
    primary_key="id",
    columns=EVENT_COLUMNS,
)
def events(
    updated_at=dlt.sources.incremental("updatedAt"),
) -> Iterator[list[dict]]:
    """Events de l'app, en append incrémental.

    - 1er run : tout l'historique. Runs suivants : seulement ce qui a été créé OU modifié
      depuis le dernier updatedAt chargé (paramètre updated_since de l'API).
    - Un event modifié ou arrivé en retard revient donc une 2e fois : la table brute est un
      journal, et c'est stg_events (dbt) qui garde la dernière version de chaque id.
    - La pagination de l'API se chevauche (une même ligne peut sortir sur 2 pages) :
      même traitement, dédoublonnage dans dbt.
    """
    params: dict = {"limit": PAGE_SIZE}
    if updated_at.last_value:
        params["updated_since"] = updated_at.last_value
    yield from _api_client().paginate("/events", params=params)


def _csv_resource(table: str, filename: str):
    path = DATA_DIR / filename
    with path.open(newline="", encoding="utf-8") as f:
        header = next(csv.reader(f))

    @dlt.resource(
        name=table,
        write_disposition="replace",  # export complet à chaque fois -> on remplace
        columns={c: _text() for c in header},
    )
    def _rows() -> Iterator[dict]:
        with path.open(newline="", encoding="utf-8") as f:
            yield from csv.DictReader(f)

    return _rows


@dlt.source(name="kraaft")
def kraaft_source():
    return [
        events,
        _csv_resource("raw_pools", "pools.csv"),
        _csv_resource("raw_users", "users.csv"),
        _csv_resource("raw_pool_memberships", "pool_memberships.csv"),
    ]


def _bigquery_location(project: str, dataset: str) -> str:
    """Région du dataset existant. dlt suppose "US" par défaut, et un job lancé dans la
    mauvaise région échoue : on la lit donc sur le dataset (qu'on n'a pas le droit de créer)."""
    if os.environ.get("KRAAFT_BQ_LOCATION"):
        return os.environ["KRAAFT_BQ_LOCATION"]
    from google.cloud import bigquery

    return bigquery.Client(project=project).get_dataset(dataset).location


def _destination(dataset: str):
    kind = os.environ.get("KRAAFT_DESTINATION", "bigquery")
    if kind == "duckdb":
        db_path = os.environ.get("KRAAFT_DUCKDB_PATH", str(ROOT / "local.duckdb"))
        return dlt.destinations.duckdb(db_path)
    if kind == "bigquery":
        # Authentification par `gcloud auth application-default login` (ADC).
        os.environ.setdefault(
            "DESTINATION__BIGQUERY__CREDENTIALS__PROJECT_ID",
            os.environ.get("KRAAFT_BQ_PROJECT", "kraaft-hiring-sandbox"),
        )
        project = os.environ["DESTINATION__BIGQUERY__CREDENTIALS__PROJECT_ID"]
        return dlt.destinations.bigquery(location=_bigquery_location(project, dataset))
    raise SystemExit(f"KRAAFT_DESTINATION inconnue : {kind}")


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument(
        "--full-refresh",
        action="store_true",
        help="supprime les tables brutes et l'état incrémental, puis recharge tout",
    )
    args = parser.parse_args()

    dataset = os.environ.get("KRAAFT_DATASET")
    if not dataset:
        raise SystemExit("KRAAFT_DATASET manquant (voir .env.example)")

    pipeline = dlt.pipeline(
        # un état local par destination : un test DuckDB ne perturbe pas l'incrémental BigQuery
        pipeline_name=f"kraaft_raw_{os.environ.get('KRAAFT_DESTINATION', 'bigquery')}",
        destination=_destination(dataset),
        dataset_name=dataset,  # un seul dataset autorisé : brut et dbt cohabitent
    )
    info = pipeline.run(
        kraaft_source(),
        refresh="drop_sources" if args.full_refresh else None,
    )
    print(info)
    counts = pipeline.last_trace.last_normalize_info.row_counts
    print("Lignes chargées :", {k: v for k, v in counts.items() if not k.startswith("_dlt")})


if __name__ == "__main__":
    main()
