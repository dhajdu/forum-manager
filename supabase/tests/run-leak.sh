#!/usr/bin/env bash
# Leak suite against LOCAL Supabase only (needs Docker: `supabase start`).
# Resets the local database, builds it from supabase/schema.sql and
# supabase/starter.sql with test values, adds the test seasons, runs
# supabase/tests/leak.test.ts, and resets again afterwards.
set -euo pipefail
cd "$(dirname "$0")/../.."

supabase status >/dev/null 2>&1 || supabase start
supabase db reset --local --no-seed

eval "$(supabase status -o env | sed -nE 's/^(API_URL|ANON_KEY|SERVICE_ROLE_KEY)=/LOCAL_\1=/p')"
case "$LOCAL_API_URL" in
  http://127.0.0.1:*|http://localhost:*) ;;
  *) echo "refusing: $LOCAL_API_URL is not local" >&2; exit 1 ;;
esac

# Leave the shared local database clean for other sessions, pass or fail.
trap 'supabase db reset --local --no-seed >/dev/null 2>&1 || true' EXIT

DB_CONTAINER="supabase_db_$(sed -nE 's/^project_id = "(.*)"/\1/p' supabase/config.toml)"
fill() {
  sed -e 's#__FORUM_NAME__#Leak Test Forum#g; s#__FORUM_SHORT_NAME__#Leak Test#g; s#__FORUM_ORG__#EO#g; s#__CURRENCY__#USD#g' \
      -e 's#__SITE_URL__#http://localhost:3000#g' \
      -e 's#__TIME_ZONE__#UTC#g; s#__DUES_PER_FORUM__#100#g; s#__FINE_LATE__#10#g; s#__FINE_ABSENT__#100#g' "$1"
}
{ fill supabase/schema.sql; cat supabase/tests/fixtures.sql; fill supabase/starter.sql; } \
  | docker exec -i "$DB_CONTAINER" psql -U postgres -d postgres -q -v ON_ERROR_STOP=1 --single-transaction >/dev/null

NEXT_PUBLIC_SUPABASE_URL="$LOCAL_API_URL" \
NEXT_PUBLIC_SUPABASE_ANON_KEY="$LOCAL_ANON_KEY" \
SUPABASE_SERVICE_ROLE_KEY="$LOCAL_SERVICE_ROLE_KEY" \
  npx tsx --test supabase/tests/leak.test.ts
