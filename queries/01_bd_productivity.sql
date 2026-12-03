-- Business development productivity per executive: activity volume, how many
-- meetings were held, and how many new requirements (mandates) came out of it.

SET search_path TO leasing;

WITH activity AS (
    SELECT user_id,
           count(*) FILTER (WHERE activity_type = 'call')                    AS calls,
           count(*) FILTER (WHERE activity_type = 'meeting')                 AS meetings,
           count(*) FILTER (WHERE outcome = 'requirement')                   AS mandates_from_outreach,
           count(*) FILTER (WHERE activity_type = 'meeting'
                              AND outcome = 'requirement')                   AS mandates_from_meetings
    FROM bd_activities
    GROUP BY user_id
),
won AS (
    SELECT r.owner_id AS user_id,
           count(*) FILTER (WHERE r.status = 'won')                          AS deals_won,
           count(*)                                                          AS all_requirements
    FROM requirements r
    GROUP BY r.owner_id
)
SELECT u.full_name                                                           AS executive,
       a.calls,
       a.meetings,
       a.mandates_from_outreach,
       round(100.0 * a.mandates_from_meetings / nullif(a.meetings, 0), 1)    AS meeting_to_mandate_pct,
       w.all_requirements,
       w.deals_won,
       round(100.0 * w.deals_won / nullif(w.all_requirements, 0), 1)         AS win_rate_pct
FROM users u
JOIN activity a USING (user_id)
LEFT JOIN won w USING (user_id)
ORDER BY w.deals_won DESC NULLS LAST, meeting_to_mandate_pct DESC;
