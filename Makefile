ifneq (,$(wildcard .env))
include .env
export
endif

PY  := .venv/bin/python
DBT := cd dbt && ../.venv/bin/dbt

.PHONY: setup ingest transform run reset lint docs

setup:        ## Python environment + dbt packages
	python3.12 -m venv .venv
	.venv/bin/pip install -q --upgrade pip
	.venv/bin/pip install -q -r requirements.txt
	$(DBT) deps --profiles-dir .
	.venv/bin/pre-commit install

ingest:       ## API + CSV -> raw_* (incremental events)
	$(PY) ingestion/pipeline.py

transform:    ## source freshness, then models and tests
	$(DBT) source freshness --profiles-dir .
	$(DBT) build --profiles-dir .

run: ingest transform   ## the Monday run

reset:        ## replay everything from scratch
	$(PY) ingestion/pipeline.py --full-refresh
	$(DBT) build --profiles-dir . --full-refresh

lint:         ## SQL style (SQLFluff)
	.venv/bin/sqlfluff lint dbt/models

docs:         ## dbt documentation in the browser (localhost:8080), generated from the warehouse
	$(DBT) docs generate --profiles-dir .
	$(DBT) docs serve --profiles-dir . --port 8080
