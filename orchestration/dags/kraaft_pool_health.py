"""Airflow DAG for the Monday run (sketch for production, not deployed).

Same steps as `make run`, as three tasks, so a failure reruns only its own step:

    ingest  ->  freshness  ->  dbt_build

Assumes the repo and its virtualenv on the workers (REPO), and two Airflow Variables:
kraaft_dataset and kraaft_api_token (better: a secrets backend such as GCP Secret Manager).
"""

from datetime import timedelta

import pendulum
from airflow import DAG
from airflow.operators.bash import BashOperator

REPO = "/opt/airflow/repos/kraaft-pool-health"
ENV = {
    "KRAAFT_DATASET": "{{ var.value.kraaft_dataset }}",
    "KRAAFT_API_TOKEN": "{{ var.value.kraaft_api_token }}",
}

with DAG(
    dag_id="kraaft_pool_health",
    schedule="0 6 * * 1",                  # Monday 6 am, Paris time
    start_date=pendulum.datetime(2026, 9, 21, tz="Europe/Paris"),
    catchup=False,                         # one run covers every missed week
    max_active_runs=1,                     # two runs must not move the dlt position together
    default_args={"retries": 2, "retry_delay": timedelta(minutes=10)},  # the API's 503s
) as dag:
    ingest = BashOperator(
        task_id="ingest", bash_command=f"cd {REPO} && make ingest", env=ENV, append_env=True
    )
    # Stops the run if the data is more than 15 days old: CS keeps last week's table.
    freshness = BashOperator(
        task_id="freshness",
        bash_command=f"cd {REPO}/dbt && ../.venv/bin/dbt source freshness --profiles-dir .",
        env=ENV,
        append_env=True,
    )
    # Models, snapshots and tests in dependency order; a blocking test stops the rest.
    dbt_build = BashOperator(
        task_id="dbt_build",
        bash_command=f"cd {REPO}/dbt && ../.venv/bin/dbt build --profiles-dir .",
        env=ENV,
        append_env=True,
    )

    ingest >> freshness >> dbt_build
