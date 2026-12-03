-- Brokerage revenue by quarter of signing: fee earned on signed deals, how
-- much of it has been invoiced, and how much has been collected so far.

SET search_path TO leasing;

WITH deal_fee AS (
    SELECT d.deal_id,
           date_trunc('quarter', d.signed_on)::date                          AS quarter,
           d.area_sqft::bigint * d.rent_psf
               * (d.fee_months_client + d.fee_months_landlord)               AS fee_inr,
           d.area_sqft
    FROM deals d
),
billed AS (
    SELECT i.deal_id,
           sum(i.amount_inr)                                                 AS invoiced_inr,
           sum(coalesce(r.received, 0))                                      AS collected_inr
    FROM invoices i
    LEFT JOIN (SELECT invoice_id, sum(amount_inr) AS received
               FROM receipts GROUP BY invoice_id) r USING (invoice_id)
    GROUP BY i.deal_id
)
SELECT to_char(f.quarter, 'YYYY-"Q"Q')                                       AS quarter,
       count(*)                                                              AS deals,
       sum(f.area_sqft)                                                      AS sq_ft_leased,
       round(sum(f.fee_inr))                                                 AS fee_earned_inr,
       coalesce(sum(b.invoiced_inr), 0)                                      AS invoiced_inr,
       coalesce(sum(b.collected_inr), 0)                                     AS collected_inr,
       round(100.0 * coalesce(sum(b.collected_inr), 0) / nullif(sum(f.fee_inr), 0), 1)
                                                                             AS collected_pct
FROM deal_fee f
LEFT JOIN billed b USING (deal_id)
GROUP BY f.quarter
ORDER BY f.quarter;
