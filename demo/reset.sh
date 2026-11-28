#!/usr/bin/env bash
# Resets the public demo forum, The Night Owls Forum, to its fictional data.
#
#   bash demo/reset.sh
#
# For the demo only. It refuses to run unless .env.local points at the demo's
# own Supabase project (DEMO_REF below) and the database holds the Night Owls
# forum and no real members. Never point it at a real forum.
#
# Reads from .env.local:
#   NEXT_PUBLIC_SUPABASE_URL    must be https://<DEMO_REF>.supabase.co
#   SUPABASE_SERVICE_ROLE_KEY   creates the eight fictional sign-ins
#   SUPABASE_DB_PASSWORD        the demo database's password
#   NEXT_PUBLIC_DEMO_LOGIN      "email|password" of the shared demo sign-in (also set in Vercel)
# PSQL overrides the psql command, for example
#   PSQL="docker exec -i -e PGPASSWORD -e PGSSLMODE supabase_db_forum-manager psql"
# Nothing secret is printed.
set -euo pipefail

DEMO_REF="kjngmgyokzmtekcwgztf"
DB_HOST="aws-1-ap-southeast-1.pooler.supabase.com"   # Session pooler of the demo project
HERE="$(cd "$(dirname "$0")" && pwd)"
ENV_FILE="${ENV_FILE:-$HERE/../.env.local}"

val() { grep -E "^$1=" "$ENV_FILE" | head -1 | cut -d= -f2- | sed -E 's/^"//; s/"$//'; }
fail() { echo "demo reset stopped: $*" >&2; exit 1; }

[ -f "$ENV_FILE" ] || fail "no $ENV_FILE"
URL="$(val NEXT_PUBLIC_SUPABASE_URL)"
KEY="$(val SUPABASE_SERVICE_ROLE_KEY)"
DEMO_LOGIN="$(val NEXT_PUBLIC_DEMO_LOGIN)"
[ "$URL" = "https://$DEMO_REF.supabase.co" ] || fail "NEXT_PUBLIC_SUPABASE_URL is not the demo project ($DEMO_REF)"
[ -n "$KEY" ] || fail "SUPABASE_SERVICE_ROLE_KEY is not set"
DEMO_EMAIL="${DEMO_LOGIN%%|*}"; DEMO_PASSWORD="${DEMO_LOGIN#*|}"
[ -n "$DEMO_EMAIL" ] && [ -n "$DEMO_PASSWORD" ] && [ "$DEMO_EMAIL" != "$DEMO_LOGIN" ] || fail "NEXT_PUBLIC_DEMO_LOGIN must be email|password"

export PGPASSWORD="$(val SUPABASE_DB_PASSWORD)" PGSSLMODE=require
[ -n "$PGPASSWORD" ] || fail "SUPABASE_DB_PASSWORD is not set"
read -r -a PSQL_CMD <<< "${PSQL:-psql}"
db() { "${PSQL_CMD[@]}" "host=$DB_HOST port=5432 user=postgres.$DEMO_REF dbname=postgres" -qAt -v ON_ERROR_STOP=1 "$@"; }

# 1. Check it is the demo forum, then unlock the demo sign-in so it can be reset.
db <<'SQL'
set client_min_messages = warning;
do $$ begin
  if (select count(*) from public.forum_settings where name = 'The Night Owls Forum') <> 1 then
    raise exception 'not the Night Owls demo forum';
  end if;
end $$;
drop trigger if exists demo_lock on auth.users;
SQL

# 2. The eight fictional sign-ins, with fixed ids. Only Leo's password is known
#    (the shared demo sign-in); the others get a random one when created. A
#    password change signs that account out everywhere, so existing sign-ins
#    keep theirs, and Leo's is only reset when it no longer works.
MEMBERS=(
  "0a1e0000-0000-4000-8000-000000000001|amara.okafor@example.com|Amara Okafor"
  "0a1e0000-0000-4000-8000-000000000002|mateo.reyes@example.com|Mateo Reyes"
  "0a1e0000-0000-4000-8000-000000000003|meilin.tan@example.com|Mei Lin Tan"
  "0a1e0000-0000-4000-8000-000000000004|rohan.mehta@example.com|Rohan Mehta"
  "0a1e0000-0000-4000-8000-000000000005|sofia.lindqvist@example.com|Sofia Lindqvist"
  "0a1e0000-0000-4000-8000-000000000006|kwame.mensah@example.com|Kwame Mensah"
  "0a1e0000-0000-4000-8000-000000000007|$DEMO_EMAIL|Leo Marchetti"
  "0a1e0000-0000-4000-8000-000000000008|hana.sato@example.com|Hana Sato"
)
api() { # api <method> <path> [json]
  curl -sS -o /dev/null -w '%{http_code}' -X "$1" "$URL/auth/v1/admin/$2" \
    -H "apikey: $KEY" -H "Authorization: Bearer $KEY" -H "Content-Type: application/json" ${3:+--data "$3"}
}
json() { ID="$1" EMAIL="$2" NAME="$3" PW="${4:-}" python3 -c 'import json,os
b={"id":os.environ["ID"],"email":os.environ["EMAIL"],"email_confirm":True,"user_metadata":{"full_name":os.environ["NAME"]}}
if os.environ["PW"]: b["password"]=os.environ["PW"]
print(json.dumps(b))'; }
DEMO_WORKS="$(curl -sS -o /dev/null -w '%{http_code}' "$URL/auth/v1/token?grant_type=password" -H "apikey: $KEY" \
  -H "Content-Type: application/json" --data "$(EMAIL="$DEMO_EMAIL" PW="$DEMO_PASSWORD" python3 -c 'import json,os; print(json.dumps({"email":os.environ["EMAIL"],"password":os.environ["PW"]}))')")"
for m in "${MEMBERS[@]}"; do
  IFS='|' read -r id email name <<< "$m"
  if [ "$id" = "0a1e0000-0000-4000-8000-000000000007" ]; then pw="$DEMO_PASSWORD"; else pw="$(openssl rand -base64 24)"; fi
  keep=""; [ "$id" = "0a1e0000-0000-4000-8000-000000000007" ] && [ "$DEMO_WORKS" != 200 ] && keep="$pw"
  code="$(api PUT "users/$id" "$(json "$id" "$email" "$name" "$keep")")"
  [ "$code" = 200 ] || code="$(api POST users "$(json "$id" "$email" "$name" "$pw")")"
  [ "$code" = 200 ] || fail "could not set the sign-in for $name (HTTP $code)"
done
echo "1/2 sign-ins ready"

# 3. The forum's data, and the read-only lock on the demo sign-in.
db < "$HERE/seed.sql"
echo "2/2 demo data loaded"
