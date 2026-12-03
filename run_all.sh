#!/usr/bin/env bash
# Build the database from scratch, load the synthetic data, run the
# integrity checks and every report.
#
#   ./run_all.sh                     # uses database "leasing_demo"
#   PGDATABASE=mydb ./run_all.sh     # or any libpq connection settings
set -eo pipefail

cd "$(dirname "$0")"
if [ -z "$PGDATABASE" ]; then
    export PGDATABASE=leasing_demo
fi

run_psql() {
    psql -X -q -v ON_ERROR_STOP=1 -P pager=off "$@"
}

echo "Creating schema..."
run_psql -f schema/01_schema.sql

echo "Loading synthetic data..."
python3 data/generate_seed.py | run_psql

echo "Checking data integrity..."
run_psql -f tests/integrity.sql

for report in queries/*.sql; do
    echo
    echo "=== $report"
    run_psql -f "$report"
done
