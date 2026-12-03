-- Outstanding brokerage invoices as of the report date, by who was billed,
-- bucketed by days past due. Partial receipts are netted off.

SET search_path TO leasing;

WITH as_of AS (
    SELECT as_of_date FROM report_settings
),
balance AS (
    SELECT i.invoice_id,
           i.billed_to,
           i.due_date,
           i.amount_inr - coalesce(sum(r.amount_inr), 0)                     AS outstanding_inr
    FROM invoices i
    CROSS JOIN as_of a
    LEFT JOIN receipts r
           ON r.invoice_id = i.invoice_id
          AND r.received_on <= a.as_of_date
    GROUP BY i.invoice_id, i.billed_to, i.due_date, i.amount_inr
)
SELECT coalesce(b.billed_to, 'All')                                          AS billed_to,
       count(*)                                                              AS open_invoices,
       sum(outstanding_inr) FILTER (WHERE a.as_of_date <= b.due_date)        AS not_yet_due_inr,
       sum(outstanding_inr) FILTER (WHERE a.as_of_date - b.due_date BETWEEN 1 AND 30)  AS overdue_1_30_inr,
       sum(outstanding_inr) FILTER (WHERE a.as_of_date - b.due_date BETWEEN 31 AND 90) AS overdue_31_90_inr,
       sum(outstanding_inr) FILTER (WHERE a.as_of_date - b.due_date > 90)    AS overdue_over_90_inr,
       sum(outstanding_inr)                                                  AS total_outstanding_inr
FROM balance b
CROSS JOIN as_of a
WHERE b.outstanding_inr > 0
GROUP BY ROLLUP (b.billed_to)
ORDER BY b.billed_to NULLS LAST;
