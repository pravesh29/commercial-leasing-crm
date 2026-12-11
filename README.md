# Commercial Leasing CRM (sample)

A sample PostgreSQL data model and reporting pack for an office-leasing brokerage. It covers the whole flow: business development calls, the client's space requirement, proposals, site visits, the signed lease, brokerage invoices and collections.

> **This is a learning and portfolio sample.** All data is generated and fictional ("Client 0001", "Building 01", "BD Exec 1"). The schema was written from scratch for this repository and is not taken from any employer's or client's system.

![Referrals win more office-leasing mandates](docs/win_rate_by_source.svg)

## The flow it models

~~~
BD calls / meetings ──► requirement (mandate) ──► proposals (3-6 buildings)
        ──► site visits ──► signed lease (deal) ──► brokerage invoices
        ──► receipts (full or partial) ──► collections ageing
~~~

| Table | Holds |
|---|---|
| users, clients, buildings | executives, client companies, office buildings with grade and asking rent |
| bd_activities | every call, email and meeting, with its outcome |
| requirements | a client's mandate: size range, budget per sq ft, source, status, lost reason |
| proposals, site_visits | buildings offered and visited for each requirement |
| deals | signed lease: area, rent, term, fee months from client and landlord |
| invoices, receipts | brokerage billed to each side, and what has been received |

## Design decisions

| Decision | Why |
|---|---|
| Funnel derived from proposals, visits and deals | Stages come from things that happened, not from a status field that people forget to update. |
| Fee stored as months of rent per side | Matches how leasing brokerage is agreed; one deal can produce a client invoice and a landlord invoice. |
| Check constraints on status, closed date and lost reason | A lost requirement always has a reason; a won one always has a closing date. |
| Integrity checks in tests/integrity.sql | A deal must be in a building the client visited, events must be in order, invoices must match the agreed fee. CI fails if any check fails. |
| Pinned report date | Every report is reproducible. |

## Reports

| File | Question it answers |
|---|---|
| queries/01_bd_productivity.sql | Which executives turn outreach and meetings into mandates and wins? |
| queries/02_requirement_funnel.sql | Which sources convert, at which step do mandates drop, how long does a win take? |
| queries/03_revenue_by_quarter.sql | Fee earned, invoiced and collected per quarter. |
| queries/04_pipeline_forecast.sql | Weighted fee expected from open mandates, per executive. |
| queries/05_collections_ageing.sql | Outstanding brokerage by client vs landlord, by days overdue. |

### Sample output (synthetic data)

Funnel by source, from 02_requirement_funnel.sql:

| source | requirements | site visited | won | visit to deal % | win rate (closed) % | median days to win |
|---|---:|---:|---:|---:|---:|---:|
| cold_call | 252 | 165 | 35 | 21.2 | 18.1 | 109 |
| existing_client | 33 | 16 | 6 | 37.5 | 31.6 | 107 |
| inbound | 102 | 61 | 17 | 27.9 | 20.2 | 88 |
| referral | 41 | 22 | 12 | 54.5 | 36.4 | 116.5 |

## Run it

Needs PostgreSQL 14+ and Python 3.10+ (standard library only).

~~~bash
createdb leasing_demo
./run_all.sh        # schema, synthetic data, integrity checks, all reports
~~~

GitHub Actions runs the same script against a fresh PostgreSQL 16 on every push.

## Layout

~~~
schema/01_schema.sql      tables, constraints, indexes
data/generate_seed.py     deterministic synthetic data (COPY format)
tests/integrity.sql       data integrity checks
queries/                  five report queries
run_all.sh                build + load + check + report
~~~

## License

MIT
