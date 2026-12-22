"""Airflow DAG: the Monday run of the pool health pipeline (example for production).

Same steps as `make run` and .github/workflows/weekly_run.yml, as separate tasks:

    ingest  ->  source_freshness  ->  dbt_build  ->  notify_cs

What Airflow adds over the GitHub Actions cron is documented in README.md ("Orchestration").
Not deployed: it assumes the repo is available on the workers at KRAAFT_REPO, a virtualenv in
it, and these Airflow Variables / Connections:
  - Variable kraaft_dataset            (e.g. kevin_rosamont)
  - Variable kraaft_api_token          (secret; better: a secrets backend such as GCP Secret Manager)
  - Connection google_cloud_default    (service account allowed to write the dataset)
"""

from __future__ import annotations

from datetime import timedelta

import pendulum
from airflow import DAG
from airflow.operators.bash import BashOperator
from airflow.operators.python import PythonOperator

KRAAFT_REPO = "/opt/airflow/repos/kraaft-pool-health"
VENV = f"{KRAAFT_REPO}/.venv/bin"
DBT = f"cd {KRAAFT_REPO}/dbt && {VENV}/dbt"

ENV = {
    "KRAAFT_DESTINATION": "bigquery",
    "KRAAFT_DATASET": "{{ var.value.kraaft_dataset }}",
    "KRAAFT_API_TOKEN": "{{ var.value.kraaft_api_token }}",
    # dlt resumes from _dlt_pipeline_state in BigQuery: workers need no local state.
    "DLT_DATA_DIR": "/tmp/dlt",
}


def notify_cs(**context) -> None:
    """Placeholder: post the P1/P2 list of pool_health_priorities to the CS Slack channel."""
    print("Run", context["run_id"], "done: pool_health_priorities is up to date")


with DAG(
    dag_id="kraaft_pool_health",
    description="Weekly pool health score: ingestion (dlt) then transformation (dbt)",
    schedule="0 6 * * 1",              # Monday 6 am, in the start_date timezone (Paris)
    start_date=pendulum.datetime(2026, 9, 21, tz="Europe/Paris"),
    catchup=False,                     # never replay missed Mondays one by one: a run covers all
    max_active_runs=1,                 # two runs must not move the dlt position at the same time
    default_args={
        "owner": "data",
        "retries": 2,                  # the API returns intermittent 503s
        "retry_delay": timedelta(minutes=10),
        "execution_timeout": timedelta(hours=1),
        "email_on_failure": True,
        "email": ["data-alerts@example.com"],
    },
    tags=["kraaft", "cs", "health_score"],
) as dag:
    ingest = BashOperator(
        task_id="ingest",
        bash_command=f"cd {KRAAFT_REPO} && {VENV}/python ingestion/pipeline.py",
        env=ENV,
        append_env=True,
    )

    # Stops the run if the data is too old (error after 15 days): CS keeps last week's table.
    source_freshness = BashOperator(
        task_id="source_freshness",
        bash_command=f"{DBT} source freshness --profiles-dir .",
        env=ENV,
        append_env=True,
    )

    # Models, snapshots and tests in dependency order; a failing blocking test stops the rest.
    dbt_build = BashOperator(
        task_id="dbt_build",
        bash_command=f"{DBT} deps --profiles-dir . && {DBT} build --profiles-dir .",
        env=ENV,
        append_env=True,
    )

    notify = PythonOperator(task_id="notify_cs", python_callable=notify_cs)

    ingest >> source_freshness >> dbt_build >> notify
