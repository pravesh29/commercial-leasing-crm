#!/usr/bin/env python3
"""Generate fully synthetic data for the commercial leasing CRM schema.

Writes PostgreSQL COPY statements to stdout:

    python3 data/generate_seed.py | psql -d leasing_demo

Everything is fictional: clients are "Client 0001", buildings are
"Building 01", people are "BD Exec 1". Nothing refers to a real company,
building or person. The run is deterministic (fixed seed) and uses only
the Python standard library.
"""

from __future__ import annotations

import argparse
import math
import random
import sys
from datetime import date, datetime, timedelta

START = date(2025, 4, 1)
AS_OF = date(2026, 11, 30)

INDUSTRIES = ["Software", "Fintech", "Consulting", "Healthcare", "E-commerce",
              "Manufacturing", "Media", "Logistics", "Education", "Energy"]
MARKETS = ["Central Business District", "North Corridor", "East Park",
           "Airport Road", "Tech Park Zone"]
GRADE_RENT = {"A+": (130, 170), "A": (95, 130), "B": (65, 95)}  # INR per sq ft per month
LOST_REASONS = ["chose another broker", "renewed existing lease", "budget",
                "requirement cancelled", "went direct to landlord", "location"]
DEAL_PROBABILITY = {"referral": 0.45, "existing_client": 0.50,
                    "inbound": 0.35, "cold_call": 0.22}


def esc(value) -> str:
    """Format one value for COPY text format."""
    if value is None:
        return r"\N"
    if isinstance(value, bool):
        return "t" if value else "f"
    return str(value).replace("\\", "\\\\").replace("\t", "\\t").replace("\n", "\\n")


class Copy:
    """Collect rows per table and write them as COPY blocks, in insert order."""

    def __init__(self) -> None:
        self.tables: dict[str, tuple[list[str], list[list]]] = {}

    def add(self, table: str, columns: list[str], row: list) -> None:
        self.tables.setdefault(table, (columns, []))[1].append(row)

    def write(self, out, order: list[str]) -> None:
        out.write("BEGIN;\nSET search_path TO leasing;\n")
        for table in order:
            if table not in self.tables:
                continue
            columns, rows = self.tables[table]
            out.write(f"COPY {table} ({', '.join(columns)}) FROM stdin;\n")
            for row in rows:
                out.write("\t".join(esc(v) for v in row) + "\n")
            out.write("\\.\n")
        out.write("COMMIT;\nANALYZE;\n")


def workdays(start: date, end: date):
    day = start
    while day <= end:
        if day.weekday() < 5:
            yield day
        day += timedelta(days=1)


def at(day: date, rng: random.Random) -> datetime:
    return datetime.combine(day, datetime.min.time()) + timedelta(
        seconds=rng.randint(9 * 3600 + 1800, 19 * 3600))


def generate(n_clients: int, seed: int) -> Copy:
    rng = random.Random(seed)
    c = Copy()
    c.add("report_settings", ["as_of_date"], [AS_OF])

    # --- people ---------------------------------------------------------------
    users = []
    for role, label, count in [("bd_exec", "BD Exec", 6),
                               ("transaction_manager", "Transaction Manager", 3),
                               ("manager", "Manager", 1)]:
        for i in range(1, count + 1):
            uid = len(users) + 1
            users.append((uid, role))
            c.add("users", ["user_id", "full_name", "role", "joined_on"],
                  [uid, f"{label} {i}", role, START - timedelta(days=rng.randint(60, 1200))])
    bd_execs = [u for u, r in users if r == "bd_exec"]
    # some executives are better at turning meetings into mandates
    skill = {u: rng.uniform(0.7, 1.4) for u in bd_execs}

    # --- clients and buildings ------------------------------------------------
    for cid in range(1, n_clients + 1):
        c.add("clients", ["client_id", "name", "industry", "headcount"],
              [cid, f"Client {cid:04d}", rng.choice(INDUSTRIES),
               int(math.exp(rng.uniform(math.log(20), math.log(5000))))])

    buildings = []  # (id, grade, asking rent)
    for bid in range(1, 31):
        grade = rng.choices(["A+", "A", "B"], weights=[0.25, 0.5, 0.25])[0]
        rent = rng.randint(*GRADE_RENT[grade])
        buildings.append((bid, grade, rent))
        c.add("buildings", ["building_id", "name", "micro_market", "grade", "asking_rent_psf"],
              [bid, f"Building {bid:02d}", rng.choice(MARKETS), grade, rent])

    # --- business development -------------------------------------------------
    leads = []  # (client_id, owner_id, source, created_on)
    for day in workdays(START, AS_OF):
        for u in bd_execs:
            for _ in range(rng.randint(6, 14)):
                client = rng.randint(1, n_clients)
                kind = rng.choices(["call", "email", "meeting"], weights=[0.75, 0.15, 0.10])[0]
                p_req = {"call": 0.004, "email": 0.002, "meeting": 0.09}[kind] * skill[u]
                if rng.random() < p_req:
                    outcome = "requirement"
                    leads.append((client, u, "cold_call", day))
                else:
                    outcome = rng.choices(["no_answer", "not_now", "follow_up"],
                                          weights=[0.45, 0.35, 0.20])[0]
                    if kind == "meeting" and outcome == "no_answer":
                        outcome = "not_now"
                c.add("bd_activities", ["user_id", "client_id", "activity_type", "outcome", "created_at"],
                      [u, client, kind, outcome, at(day, rng)])
        # inbound enquiries and referrals arrive without an outbound touch
        if rng.random() < 0.35:
            leads.append((rng.randint(1, n_clients), rng.choice(bd_execs),
                          rng.choice(["inbound", "inbound", "referral"]), day))

    # --- requirements through to deals -----------------------------------------
    won_clients: set[int] = set()
    deal_id = invoice_id = 0
    leads.sort(key=lambda x: x[3])
    for rid, (client, owner, source, created) in enumerate(leads, start=1):
        if client in won_clients:
            source = "existing_client"
        size_min = int(round(math.exp(rng.uniform(math.log(2500), math.log(60000))), -2))
        size_max = int(round(size_min * rng.uniform(1.1, 1.4), -2))
        grade_wanted = rng.choices(["A+", "A", "B"], weights=[0.2, 0.55, 0.25])[0]
        budget = int(rng.randint(*GRADE_RENT[grade_wanted]) * rng.uniform(0.9, 1.1))
        status, closed_on, lost_reason = "open", None, None
        last_step = created

        options = [b for b in buildings if b[2] <= budget * 1.15] or buildings[:]
        proposed = rng.sample(options, min(len(options), rng.randint(3, 6)))
        visited: list[tuple[int, int, int]] = []
        deal = None

        if rng.random() < 0.85:
            sent = created + timedelta(days=rng.randint(2, 15))
            if sent <= AS_OF:
                last_step = sent
                for b, _, rent in proposed:
                    area = rng.randint(size_min, size_max)
                    quote = int(rent * rng.uniform(0.95, 1.05))
                    c.add("proposals", ["requirement_id", "building_id", "sent_on",
                                        "proposed_area_sqft", "quoted_rent_psf"],
                          [rid, b, sent, area, quote])
                if rng.random() < 0.65:
                    for b in rng.sample(proposed, rng.randint(1, min(4, len(proposed)))):
                        on = sent + timedelta(days=rng.randint(5, 30))
                        if on <= AS_OF:
                            visited.append(b)
                            last_step = max(last_step, on)
                            c.add("site_visits", ["requirement_id", "building_id", "visited_on", "feedback"],
                                  [rid, b[0], on, rng.choice(["shortlisted", "maybe", "rejected"])])
                if visited and rng.random() < DEAL_PROBABILITY[source]:
                    b, grade, rent = rng.choice(visited)
                    signed = last_step + timedelta(days=rng.randint(20, 120))
                    if signed <= AS_OF:
                        deal = (b, rent, signed)

        if deal:
            b, rent, signed = deal
            status, closed_on = "won", signed
            won_clients.add(client)
            deal_id += 1
            area = rng.randint(size_min, size_max)
            rent_psf = int(rent * rng.uniform(0.9, 1.0))
            fee_client = rng.choice([0.0, 0.0, 1.0])
            fee_landlord = rng.choice([1.0, 1.0, 1.5])
            c.add("deals", ["deal_id", "requirement_id", "building_id", "signed_on", "area_sqft",
                            "rent_psf", "lease_term_months", "fee_months_client", "fee_months_landlord"],
                  [deal_id, rid, b, signed, area, rent_psf, rng.choice([36, 60, 108]),
                   fee_client, fee_landlord])
            monthly_rent = area * rent_psf
            for payer, months in [("client", fee_client), ("landlord", fee_landlord)]:
                if months == 0:
                    continue
                inv_date = signed + timedelta(days=rng.randint(10, 45))
                if inv_date > AS_OF:
                    continue
                invoice_id += 1
                amount = int(round(monthly_rent * months, -2))
                due = inv_date + timedelta(days=30)
                c.add("invoices", ["invoice_id", "deal_id", "billed_to", "invoice_date", "due_date", "amount_inr"],
                      [invoice_id, deal_id, payer, inv_date, due, amount])
                if rng.random() < (0.9 if payer == "client" else 0.8):
                    paid_on = due + timedelta(days=int(rng.gauss(8, 25)))
                    paid_on = max(paid_on, inv_date + timedelta(days=3))
                    if paid_on <= AS_OF:
                        part = 1.0 if rng.random() < 0.88 else rng.uniform(0.4, 0.8)
                        c.add("receipts", ["invoice_id", "received_on", "amount_inr"],
                              [invoice_id, paid_on, int(round(amount * part, -2))])
        else:
            age = (AS_OF - last_step).days
            if age > 75 and rng.random() < 0.85:
                status = "lost"
                closed_on = min(AS_OF, last_step + timedelta(days=rng.randint(30, 75)))
                lost_reason = rng.choice(LOST_REASONS)
            elif age > 45 and rng.random() < 0.4:
                status = "on_hold"

        c.add("requirements", ["requirement_id", "client_id", "owner_id", "source", "created_on",
                               "size_min_sqft", "size_max_sqft", "budget_psf", "status",
                               "closed_on", "lost_reason"],
              [rid, client, owner, source, created, size_min, size_max, budget, status,
               closed_on, lost_reason])
    return c


ORDER = ["report_settings", "users", "clients", "buildings", "bd_activities", "requirements",
         "proposals", "site_visits", "deals", "invoices", "receipts"]


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--clients", type=int, default=400, help="number of clients (default 400)")
    parser.add_argument("--seed", type=int, default=7, help="random seed (default 7)")
    args = parser.parse_args()
    generate(args.clients, args.seed).write(sys.stdout, ORDER)


if __name__ == "__main__":
    main()
