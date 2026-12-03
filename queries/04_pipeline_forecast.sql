-- Weighted pipeline of open mandates: expected brokerage if each open
-- requirement closes, weighted by how far it has progressed.
--
-- Expected fee = mid-point area x budget rent x 1.5 months (typical total
-- fee across both sides). Stage weights are assumptions; adjust to taste.

SET search_path TO leasing;

WITH open_req AS (
    SELECT r.requirement_id,
           r.owner_id,
           (r.size_min_sqft + r.size_max_sqft) / 2 * r.budget_psf * 1.5      AS expected_fee_inr,
           CASE
               WHEN EXISTS (SELECT 1 FROM site_visits v
                            WHERE v.requirement_id = r.requirement_id
                              AND v.feedback = 'shortlisted')  THEN 'shortlisted'
               WHEN EXISTS (SELECT 1 FROM site_visits v
                            WHERE v.requirement_id = r.requirement_id) THEN 'site_visit'
               WHEN EXISTS (SELECT 1 FROM proposals p
                            WHERE p.requirement_id = r.requirement_id) THEN 'proposal'
               ELSE 'new'
           END                                                               AS stage
    FROM requirements r
    WHERE r.status = 'open'
),
weighted AS (
    SELECT *,
           CASE stage WHEN 'shortlisted' THEN 0.50
                      WHEN 'site_visit'  THEN 0.30
                      WHEN 'proposal'    THEN 0.15
                      ELSE 0.05 END                                          AS weight
    FROM open_req
)
SELECT coalesce(u.full_name, 'All executives')                               AS owner,
       count(*)                                                              AS open_mandates,
       count(*) FILTER (WHERE stage = 'shortlisted')                         AS shortlisted,
       round(sum(expected_fee_inr))                                          AS unweighted_fee_inr,
       round(sum(expected_fee_inr * weight))                                 AS weighted_fee_inr
FROM weighted w
JOIN users u ON u.user_id = w.owner_id
GROUP BY ROLLUP (u.full_name)
ORDER BY u.full_name NULLS LAST;
