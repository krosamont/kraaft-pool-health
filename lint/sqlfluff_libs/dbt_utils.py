"""Stand-ins for dbt_utils macros, for SQLFluff: SQL of the same shape, without the real code."""


def date_spine(datepart, start_date, end_date):
    return (
        "select date_week from unnest(generate_date_array("
        f"{start_date}, {end_date}, interval 1 {datepart})) as date_week"
    )


def generate_surrogate_key(field_list):
    cols = ", ".join(f"cast({c} as string)" for c in field_list)
    return f"to_hex(md5(concat({cols})))"
