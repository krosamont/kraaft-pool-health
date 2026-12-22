"""Stand-in for `dbt.dateadd`, for SQLFluff."""


def dateadd(datepart, interval, from_date_or_timestamp):
    return f"date_add({from_date_or_timestamp}, interval {interval} {datepart})"
