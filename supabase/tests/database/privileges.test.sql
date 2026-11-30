-- Pins which roles can call each function and use each table. A fresh
-- Supabase database grants anon and authenticated everything new in public, so
-- a migration that forgets to take that away fails here instead of letting
-- anyone call an internal function. When you add a function or table, add its
-- row with the access it should have.
begin;
create extension if not exists pgtap with schema extensions;
set local search_path = public, extensions;
select plan(3);

select results_eq(
  $$
    select (p.proname || '(' || oidvectortypes(p.proargtypes) || ')') collate "default",
      has_function_privilege('anon', p.oid, 'execute'),
      has_function_privilege('authenticated', p.oid, 'execute'),
      has_function_privilege('service_role', p.oid, 'execute')
    from pg_proc p
    where p.pronamespace = 'public'::regnamespace
      -- pg_trgm keeps its own functions in public.
      and not exists (
        select 1 from pg_depend d
        where d.classid = 'pg_proc'::regclass and d.objid = p.oid and d.deptype = 'e'
      )
    order by p.proname, oidvectortypes(p.proargtypes)
  $$,
  $$ values
    ('_capture_attempt_storage_path(uuid, uuid, uuid)', false, false, false),
    ('_merge_application_records(uuid, uuid, uuid)', false, false, false),
    ('application_identity_key(text, text, text)', true, true, true),
    ('application_status_rank(application_status)', true, true, true),
    ('ats_identity(text)', true, true, true),
    ('claim_capture_attempt()', false, false, true),
    ('complete_capture_attempt(uuid, uuid, bigint, text)', false, false, true),
    ('create_capture_session(text, text, text, timestamp with time zone, uuid, text)', false, true, false),
    ('expire_abandoned_capture_uploads()', false, false, true),
    ('fail_capture_attempt(uuid, uuid, text, boolean)', false, false, true),
    ('fail_capture_upload(uuid, text)', false, true, false),
    ('finalize_capture_upload(uuid)', false, true, false),
    ('find_existing_application(text, text, text)', false, true, false),
    ('find_matching_application(uuid, text, text, text)', false, false, false),
    ('mark_application_applied(uuid)', false, true, false),
    ('merge_duplicate_applications(uuid, uuid)', false, true, false),
    ('normalize_application_fields()', true, true, true),
    ('normalize_company_name(text)', true, true, true),
    ('normalize_posting_url(text)', true, true, true),
    ('purge_expired_operational_data(integer)', false, false, true),
    ('queue_abandoned_capture_outputs()', false, false, true),
    ('queue_expired_capture_payloads(timestamp with time zone)', false, false, true),
    ('record_extension_save()', false, false, false),
    ('retry_capture_upload(uuid)', false, true, false),
    ('retry_failed_capture(uuid)', false, true, false),
    ('set_job_failed_at()', false, false, false),
    ('set_updated_at()', true, true, true)
  $$,
  'each function can be called only by the roles listed (anon, authenticated, service_role)'
);

select results_eq(
  $$
    select c.relname::text collate "default", r.role,
      array_to_string(array(
        select privilege
        from unnest(array['SELECT', 'INSERT', 'UPDATE', 'DELETE', 'TRUNCATE', 'REFERENCES', 'TRIGGER']) privilege
        where has_table_privilege(r.role, c.oid, privilege)
      ), ',')
    from pg_class c
    cross join (values ('anon'), ('authenticated')) r(role)
    where c.relnamespace = 'public'::regnamespace and c.relkind in ('r', 'v', 'm', 'p')
    order by c.relname, r.role
  $$,
  $$ values
    ('application_actions', 'anon', ''),
    ('application_actions', 'authenticated', 'SELECT,INSERT,UPDATE,DELETE'),
    ('application_attachments', 'anon', ''),
    ('application_attachments', 'authenticated', 'SELECT,INSERT,DELETE'),
    ('application_events', 'anon', ''),
    ('application_events', 'authenticated', 'SELECT,INSERT'),
    ('applications', 'anon', ''),
    ('applications', 'authenticated', 'SELECT,INSERT,UPDATE,DELETE'),
    ('capture_jobs', 'anon', ''),
    ('capture_jobs', 'authenticated', 'SELECT'),
    ('capture_storage_deletions', 'anon', ''),
    ('capture_storage_deletions', 'authenticated', ''),
    ('documents', 'anon', ''),
    ('documents', 'authenticated', 'SELECT')
  $$,
  'clients get only the table operations the app uses'
);

-- A table added by a later migration starts with no client access at all.
create table public.rolesave_privilege_probe (id int);
select is(
  array(
    select role || ':' || privilege
    from unnest(array['anon', 'authenticated']) role,
      unnest(array['SELECT', 'INSERT', 'UPDATE', 'DELETE', 'TRUNCATE']) privilege
    where has_table_privilege(role, 'public.rolesave_privilege_probe', privilege)
  ),
  array[]::text[],
  'a new table is closed to clients until a migration grants access'
);

select * from finish();
rollback;
