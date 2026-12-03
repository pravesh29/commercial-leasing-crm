-- Data integrity checks. Any failure raises an error, so CI fails.

SET search_path TO leasing;

DO $$
BEGIN
    -- every won requirement has exactly one deal, and only won ones do
    IF EXISTS (SELECT 1 FROM requirements r
               WHERE (r.status = 'won') <> EXISTS (SELECT 1 FROM deals d
                                                   WHERE d.requirement_id = r.requirement_id)) THEN
        RAISE EXCEPTION 'won status and deals disagree';
    END IF;

    -- a deal is signed in a building the client actually visited
    IF EXISTS (SELECT 1 FROM deals d
               WHERE NOT EXISTS (SELECT 1 FROM site_visits v
                                 WHERE v.requirement_id = d.requirement_id
                                   AND v.building_id = d.building_id)) THEN
        RAISE EXCEPTION 'deal without a site visit to that building';
    END IF;

    -- events happen in order: requirement, proposal, visit, deal
    IF EXISTS (SELECT 1 FROM proposals p JOIN requirements r USING (requirement_id)
               WHERE p.sent_on < r.created_on)
       OR EXISTS (SELECT 1 FROM site_visits v
                  WHERE v.visited_on < (SELECT min(sent_on) FROM proposals p
                                        WHERE p.requirement_id = v.requirement_id))
       OR EXISTS (SELECT 1 FROM deals d
                  WHERE d.signed_on < (SELECT max(visited_on) FROM site_visits v
                                       WHERE v.requirement_id = d.requirement_id)) THEN
        RAISE EXCEPTION 'events out of order';
    END IF;

    -- invoices match the fee months agreed in the deal (to the nearest 100)
    IF EXISTS (SELECT 1 FROM invoices i JOIN deals d USING (deal_id)
               WHERE abs(i.amount_inr - d.area_sqft::numeric * d.rent_psf
                         * CASE i.billed_to WHEN 'client' THEN d.fee_months_client
                                            ELSE d.fee_months_landlord END) > 50) THEN
        RAISE EXCEPTION 'invoice amount does not match the deal';
    END IF;

    -- no invoice is collected more than once over
    IF EXISTS (SELECT 1 FROM invoices i JOIN receipts r USING (invoice_id)
               GROUP BY i.invoice_id, i.amount_inr
               HAVING sum(r.amount_inr) > i.amount_inr) THEN
        RAISE EXCEPTION 'over-collected invoice';
    END IF;

    -- nothing happens after the report date
    IF (SELECT max(d) FROM (SELECT max(signed_on) AS d FROM deals
                            UNION ALL SELECT max(received_on) FROM receipts
                            UNION ALL SELECT max(created_at)::date FROM bd_activities) x)
       > (SELECT as_of_date FROM report_settings) THEN
        RAISE EXCEPTION 'data after the report date';
    END IF;

    RAISE NOTICE 'all integrity checks passed';
END $$;
