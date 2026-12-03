-- Requirement funnel by source: how many mandates reached proposal, site
-- visit and signed deal, and how long a won mandate took to close.

SET search_path TO leasing;

WITH steps AS (
    SELECT r.requirement_id,
           r.source,
           r.status,
           r.created_on,
           r.closed_on,
           EXISTS (SELECT 1 FROM proposals p   WHERE p.requirement_id = r.requirement_id) AS proposed,
           EXISTS (SELECT 1 FROM site_visits v WHERE v.requirement_id = r.requirement_id) AS visited
    FROM requirements r
)
SELECT coalesce(source, 'All sources')                                     AS source,
       count(*)                                                              AS requirements,
       count(*) FILTER (WHERE proposed)                                      AS proposed,
       count(*) FILTER (WHERE visited)                                       AS site_visited,
       count(*) FILTER (WHERE status = 'won')                                AS won,
       count(*) FILTER (WHERE status = 'lost')                               AS lost,
       round(100.0 * count(*) FILTER (WHERE visited)
             / nullif(count(*) FILTER (WHERE proposed), 0), 1)               AS proposal_to_visit_pct,
       round(100.0 * count(*) FILTER (WHERE status = 'won')
             / nullif(count(*) FILTER (WHERE visited), 0), 1)                AS visit_to_deal_pct,
       round(100.0 * count(*) FILTER (WHERE status = 'won')
             / nullif(count(*) FILTER (WHERE status IN ('won', 'lost')), 0), 1)
                                                                             AS win_rate_closed_pct,
       percentile_cont(0.5) WITHIN GROUP (ORDER BY closed_on - created_on)
           FILTER (WHERE status = 'won')                                     AS median_days_to_win
FROM steps
GROUP BY ROLLUP (source)
ORDER BY source NULLS LAST;
