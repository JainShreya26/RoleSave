#!/bin/sh
# Applies each migration that has not run yet, each in its own transaction, and
# records it in the same table the Supabase CLI uses. So `supabase db push`
# and this script agree about what has run.
set -eu

export PGHOST="${PGHOST:-db}"
export PGPORT="${PGPORT:-5432}"
export PGUSER="${PGUSER:-postgres}"
export PGDATABASE="${PGDATABASE:-postgres}"
psql="psql --no-psqlrc --quiet -v ON_ERROR_STOP=1"

$psql <<'SQL'
create schema if not exists supabase_migrations;
create table if not exists supabase_migrations.schema_migrations (
  version text not null primary key,
  statements text[],
  name text
);
SQL

applied=0
for file in /rolesave/migrations/*.sql; do
  base="$(basename "$file" .sql)"
  version="${base%%_*}"
  name="$(printf '%s' "${base#*_}" | sed "s/'/''/g")"
  case "$version" in
    *[!0-9]*) echo "Skipping $base: its name does not start with a timestamp." >&2; continue ;;
  esac
  if [ -n "$($psql -tA -c "select 1 from supabase_migrations.schema_migrations where version = '$version'")" ]; then
    continue
  fi
  echo "Applying $base"
  $psql --single-transaction -f "$file" \
    -c "insert into supabase_migrations.schema_migrations (version, name) values ('$version', '$name')"
  applied=$((applied + 1))
done

# PostgREST caches the schema. Tell it to read the new one.
$psql -c "notify pgrst, 'reload schema'"
echo "Database is up to date ($applied new migrations)."
