# Charge .env (jeton API, dataset, destination) pour toutes les cibles.
ifneq (,$(wildcard .env))
include .env
export
endif

PY  := .venv/bin/python
DBT := cd dbt && ../.venv/bin/dbt

.PHONY: setup ingest transform run reset

setup:            ## environnement Python + paquets dbt
	python3.12 -m venv .venv
	.venv/bin/pip install -q --upgrade pip
	.venv/bin/pip install -q -r requirements.txt
	$(DBT) deps --profiles-dir .

ingest:           ## API + CSV -> tables raw_* (events en incrémental)
	$(PY) ingestion/pipeline.py

transform:        ## dbt : modèles + tests
	$(DBT) build --profiles-dir .

run: ingest transform   ## le run du lundi

reset:            ## tout rejouer de zéro
	$(PY) ingestion/pipeline.py --full-refresh
	$(DBT) build --profiles-dir . --full-refresh
