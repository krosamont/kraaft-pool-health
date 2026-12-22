{#
  Definitions dictionary: each term is defined once and reused in the .yml files
  via doc('def_...'), and therefore also in BigQuery (persist_docs).
  [BUSINESS] definitions are changed together with CS.
#}

{% docs def_week_start %}
Monday of the week. A week runs from Monday 00:00 to Sunday 23:59, Paris time.
{% enddocs %}

{% docs def_week_end %}
Sunday of the week. This is the day the pool's headcount "snapshot" is taken.
{% enddocs %}

{% docs def_pool_id %}
Unique identifier of the pool, i.e. a client company's workspace. Always join and group on this column: the name is not unique.
{% enddocs %}

{% docs def_pool_name %}
Pool name, for display. Not unique: two pools can have the same name.
{% enddocs %}

{% docs def_user_id %}
Unique identifier of an application user.
{% enddocs %}

{% docs def_internal_user %}
[BUSINESS] True if the user is a Kraaft employee (@kraaft.co e-mail). Kraaft employees never count towards a client's score.
{% enddocs %}

{% docs def_pool_user %}
[BUSINESS] Pool users: people whose pool membership is open and whose account is not deleted on the Sunday evening of the week, excluding Kraaft employees. All roles count (admin, member, guest). Archived pools and the demo pool are not scored.
{% enddocs %}

{% docs def_active_user %}
[BUSINESS] Active users: pool users who opened the application home screen (view-home event, whatever its spelling) at least once during the week. A person counts once, however many times they opened it.
{% enddocs %}

{% docs def_inactive_user %}
Pool users who did not open the home screen during the week: total_users - active_users.
{% enddocs %}

{% docs def_active_rate %}
[BUSINESS] Activity rate: active_users / total_users, between 0 and 1 (0.65 = 65%).
{% enddocs %}

{% docs def_health_status %}
[BUSINESS] Pool health colour for the week: green if active_rate >= 0.8; orange if active_rate >= 0.5; red otherwise. Thresholds are inclusive: exactly 80% is green.
{% enddocs %}

{% docs def_previous_active_rate %}
active_rate of the previous week. Empty for the pool's first week.
{% enddocs %}

{% docs def_previous_health_status %}
health_status of the previous week. Empty for the pool's first week.
{% enddocs %}

{% docs def_active_rate_change %}
Change in active_rate since the previous week, in points: -0.10 means -10 points.
{% enddocs %}

{% docs def_health_trend %}
[BUSINESS] Change in colour since the previous week: "declining" (the colour got worse), "improving" (got better), "stable", or "new" (the pool's first week in the table).
{% enddocs %}

{% docs def_is_latest_week %}
True for the latest complete week available. This is the filter for the Monday view.
{% enddocs %}

{% docs def_event_id %}
Unique identifier of an event (an action in the application).
{% enddocs %}

{% docs def_event_name %}
Event name, normalised to lowercase with hyphens: view-home, send-message or open-report. Source variants (view_home, View-Home) are mapped to view-home.
{% enddocs %}

{% docs def_occurred_at %}
Time of the action, in UTC. It is converted to Paris time to determine which week it falls in.
{% enddocs %}

{% docs def_updated_at %}
Last modification of the row in the source, in UTC. For events, this is the incremental load watermark.
{% enddocs %}

{% docs def_dlt_load_id %}
Identifier of the dlt load that brought this row (also its load time, as a Unix timestamp). Incremental models use it to process only loads they have not seen yet.
{% enddocs %}

{% docs def_published_at %}
When this version of the score was recorded by the snapshot (the run that computed it), in UTC.
{% enddocs %}

{% docs def_replaced_at %}
When this version was replaced by a newer one, in UTC. Empty for the current version.
{% enddocs %}

{% docs def_version_number %}
Version of the score for this pool and week, in date order: 1 is the first score published.
{% enddocs %}

{% docs def_is_current_version %}
True for the latest version of the score (replaced_at empty): the up-to-date score. Exactly one per pool and week.
{% enddocs %}

{% docs def_active_rate_change_since_first %}
Difference between this rate and the first rate published for the same week, in points: the correction brought by late events.
{% enddocs %}

{% docs def_pool_size %}
Pool size: the users in the pool on Sunday night of the week (open membership, all roles: admin, member, guest), without Kraaft employees or deleted accounts. Same figure as total_users in pool_health_weekly.
{% enddocs %}

{% docs def_usage_rate %}
Usage rate: active users ÷ pool size, between 0 and 1. Same figure as active_rate in pool_health_weekly.
{% enddocs %}

{% docs def_is_holiday_period %}
True for the August site-closure weeks (holiday_start to holiday_end in dbt_project.yml). These weeks are not interpreted and are skipped by every comparison.
{% enddocs %}

{% docs def_previous_usage_rate %}
Usage rate of the previous normal week (holiday weeks skipped).
{% enddocs %}

{% docs def_usage_rate_change_1w %}
Usage rate minus the previous normal week's rate, in points (-0.10 = lost 10 points).
{% enddocs %}

{% docs def_usage_rate_change_nw %}
Usage rate minus the average of the N previous normal weeks, in points. Empty when fewer than N normal weeks exist before.
{% enddocs %}

{% docs def_trend %}
The change in words: declining or improving (at least trend_threshold points), stable, not enough history, or holiday.
{% enddocs %}

{% docs def_priority %}
Who CS calls first. P1: just turned red, or -15 points vs the 4-week average, or -20 points vs the 8-week average. P2: green to orange, or -10 points vs the 4- or 8-week average, or red for several weeks. P3: the rest. Empty on holiday weeks. Thresholds in dbt_project.yml.
{% enddocs %}

{% docs def_priority_reason %}
The priority rule that applied, in plain words.
{% enddocs %}

{% docs def_contact %}
The pool's contact today: the admin who used the app most recently, then the longest-standing. Personal data: access to restrict.
{% enddocs %}
