-- Commercial office leasing CRM: business development -> requirement ->
-- proposal -> site visit -> deal -> brokerage invoice -> collection.
-- PostgreSQL 14+
--
-- Design notes
--   * A requirement is a client's mandate to find space. Proposals, site
--     visits and the final deal all hang off it, so the funnel is derived
--     from facts that happened, not from a status someone typed.
--   * Brokerage is earned as a number of months of rent, billed separately
--     to the client and/or the landlord, so one deal can have several invoices.
--   * Money is stored in whole rupees (bigint).
--   * report_settings.as_of_date pins "today" so reports are reproducible.

SET client_min_messages = warning;

BEGIN;

DROP SCHEMA IF EXISTS leasing CASCADE;
CREATE SCHEMA leasing;
SET search_path TO leasing;

CREATE TABLE report_settings (
    id          boolean PRIMARY KEY DEFAULT true CHECK (id),
    as_of_date  date NOT NULL
);

CREATE TABLE users (
    user_id    integer PRIMARY KEY,
    full_name  text NOT NULL,
    role       text NOT NULL CHECK (role IN ('bd_exec', 'transaction_manager', 'manager')),
    joined_on  date NOT NULL
);

CREATE TABLE clients (
    client_id  integer PRIMARY KEY,
    name       text NOT NULL UNIQUE,
    industry   text NOT NULL,
    headcount  integer NOT NULL CHECK (headcount > 0)
);

CREATE TABLE buildings (
    building_id      integer PRIMARY KEY,
    name             text NOT NULL UNIQUE,
    micro_market     text NOT NULL,
    grade            text NOT NULL CHECK (grade IN ('A+', 'A', 'B')),
    asking_rent_psf  integer NOT NULL CHECK (asking_rent_psf > 0)   -- per sq ft per month
);

-- Business development touches, before and after a requirement exists.
CREATE TABLE bd_activities (
    activity_id    bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    user_id        integer NOT NULL REFERENCES users,
    client_id      integer NOT NULL REFERENCES clients,
    activity_type  text NOT NULL CHECK (activity_type IN ('call', 'email', 'meeting')),
    outcome        text NOT NULL CHECK (outcome IN ('no_answer', 'not_now', 'follow_up', 'requirement')),
    created_at     timestamp NOT NULL
);

CREATE TABLE requirements (
    requirement_id  integer PRIMARY KEY,
    client_id       integer NOT NULL REFERENCES clients,
    owner_id        integer NOT NULL REFERENCES users,
    source          text NOT NULL CHECK (source IN ('cold_call', 'inbound', 'referral', 'existing_client')),
    created_on      date NOT NULL,
    size_min_sqft   integer NOT NULL CHECK (size_min_sqft > 0),
    size_max_sqft   integer NOT NULL,
    budget_psf      integer NOT NULL CHECK (budget_psf > 0),
    status          text NOT NULL CHECK (status IN ('open', 'won', 'lost', 'on_hold')),
    closed_on       date,
    lost_reason     text,
    CHECK (size_max_sqft >= size_min_sqft),
    CHECK ((status IN ('won', 'lost')) = (closed_on IS NOT NULL)),
    CHECK ((status = 'lost') = (lost_reason IS NOT NULL))
);

CREATE TABLE proposals (
    proposal_id         bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    requirement_id      integer NOT NULL REFERENCES requirements,
    building_id         integer NOT NULL REFERENCES buildings,
    sent_on             date NOT NULL,
    proposed_area_sqft  integer NOT NULL CHECK (proposed_area_sqft > 0),
    quoted_rent_psf     integer NOT NULL CHECK (quoted_rent_psf > 0),
    UNIQUE (requirement_id, building_id)
);

CREATE TABLE site_visits (
    site_visit_id   bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    requirement_id  integer NOT NULL REFERENCES requirements,
    building_id     integer NOT NULL REFERENCES buildings,
    visited_on      date NOT NULL,
    feedback        text NOT NULL CHECK (feedback IN ('shortlisted', 'maybe', 'rejected'))
);

CREATE TABLE deals (
    deal_id             integer PRIMARY KEY,
    requirement_id      integer NOT NULL UNIQUE REFERENCES requirements,
    building_id         integer NOT NULL REFERENCES buildings,
    signed_on           date NOT NULL,
    area_sqft           integer NOT NULL CHECK (area_sqft > 0),
    rent_psf            integer NOT NULL CHECK (rent_psf > 0),
    lease_term_months   smallint NOT NULL CHECK (lease_term_months BETWEEN 12 AND 180),
    fee_months_client   numeric(3, 1) NOT NULL DEFAULT 0,
    fee_months_landlord numeric(3, 1) NOT NULL DEFAULT 0,
    CHECK (fee_months_client + fee_months_landlord > 0)
);

CREATE TABLE invoices (
    invoice_id    integer PRIMARY KEY,
    deal_id       integer NOT NULL REFERENCES deals,
    billed_to     text NOT NULL CHECK (billed_to IN ('client', 'landlord')),
    invoice_date  date NOT NULL,
    due_date      date NOT NULL,
    amount_inr    bigint NOT NULL CHECK (amount_inr > 0),
    UNIQUE (deal_id, billed_to),
    CHECK (due_date >= invoice_date)
);

CREATE TABLE receipts (
    receipt_id   bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    invoice_id   integer NOT NULL REFERENCES invoices,
    received_on  date NOT NULL,
    amount_inr   bigint NOT NULL CHECK (amount_inr > 0)
);

CREATE INDEX bd_activities_user_time_idx ON bd_activities (user_id, created_at);
CREATE INDEX requirements_owner_idx      ON requirements (owner_id);
CREATE INDEX proposals_requirement_idx   ON proposals (requirement_id);
CREATE INDEX site_visits_requirement_idx ON site_visits (requirement_id);
CREATE INDEX invoices_due_idx            ON invoices (due_date);
CREATE INDEX receipts_invoice_idx        ON receipts (invoice_id);

COMMIT;
