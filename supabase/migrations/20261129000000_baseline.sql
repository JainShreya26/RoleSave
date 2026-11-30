-- RoleSave database baseline.
--
-- This file replaces the 41 migrations written from 2026-08-23 to 2026-11-22.
-- It is `supabase db dump --local` of a database built from them, with what
-- the dump leaves out: removing the default privileges a fresh database
-- starts with, the client table privileges that were taken away, the storage
-- buckets, and the storage policies. The old migrations are in git history
-- before this file was added.
--
-- A database built from the old migrations already matches this file, apart
-- from an unused inbound-emails bucket left behind by the removed email
-- pipeline. To move such a database onto this baseline without touching its
-- data, see "Databases created before the baseline" in docs/LOCAL_DEVELOPMENT.md.

SET statement_timeout = 0;
SET lock_timeout = 0;
SET idle_in_transaction_session_timeout = 0;
SET client_encoding = 'UTF8';
SET standard_conforming_strings = on;
SELECT pg_catalog.set_config('search_path', '', false);
SET check_function_bodies = false;
SET xmloption = content;
SET client_min_messages = warning;
SET row_security = off;

-- A fresh Supabase database lets anon, authenticated, and service_role use
-- every new table, sequence, and function in public. The old migrations took
-- that away object by object. The GRANT statements below are written for a
-- start with no such defaults, so remove them before anything is created.
-- Otherwise anyone could call internal functions such as
-- claim_capture_attempt. The defaults RoleSave keeps are set again near the end.
ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public"
  REVOKE ALL ON FUNCTIONS FROM PUBLIC, "anon", "authenticated", "service_role";
ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public"
  REVOKE ALL ON SEQUENCES FROM PUBLIC, "anon", "authenticated", "service_role";
ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public"
  REVOKE ALL ON TABLES FROM PUBLIC, "anon", "authenticated", "service_role";


COMMENT ON SCHEMA "public" IS 'standard public schema';



CREATE EXTENSION IF NOT EXISTS "pg_stat_statements" WITH SCHEMA "extensions";






CREATE EXTENSION IF NOT EXISTS "pg_trgm" WITH SCHEMA "public";






CREATE EXTENSION IF NOT EXISTS "pgcrypto" WITH SCHEMA "extensions";






CREATE EXTENSION IF NOT EXISTS "supabase_vault" WITH SCHEMA "vault";






CREATE EXTENSION IF NOT EXISTS "uuid-ossp" WITH SCHEMA "extensions";






CREATE TYPE "public"."application_event_type" AS ENUM (
    'JD_SAVED',
    'MARKED_AS_APPLIED',
    'APPLICATION_WITHDRAWN',
    'GENERAL_UPDATE',
    'MANUAL_CORRECTION'
);


ALTER TYPE "public"."application_event_type" OWNER TO "postgres";


CREATE TYPE "public"."application_source" AS ENUM (
    'EXTENSION',
    'MANUAL'
);


ALTER TYPE "public"."application_source" OWNER TO "postgres";


CREATE TYPE "public"."application_status" AS ENUM (
    'SAVED',
    'APPLIED',
    'ASSESSMENT',
    'INTERVIEW',
    'OFFER',
    'REJECTED',
    'WITHDRAWN',
    'NEEDS_REVIEW'
);


ALTER TYPE "public"."application_status" OWNER TO "postgres";


CREATE TYPE "public"."capture_status" AS ENUM (
    'PENDING',
    'PROCESSING',
    'COMPLETE',
    'FAILED'
);


ALTER TYPE "public"."capture_status" OWNER TO "postgres";


CREATE TYPE "public"."event_source" AS ENUM (
    'EXTENSION',
    'MANUAL',
    'SYSTEM'
);


ALTER TYPE "public"."event_source" OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."_capture_attempt_storage_path"("p_user_id" "uuid", "p_document_id" "uuid", "p_attempt_id" "uuid") RETURNS "text"
    LANGUAGE "sql" IMMUTABLE STRICT
    SET "search_path" TO ''
    AS $$
  select p_user_id::text || '/capture-attempts/' || p_document_id::text || '/' || p_attempt_id::text || '.pdf';
$$;


ALTER FUNCTION "public"."_capture_attempt_storage_path"("p_user_id" "uuid", "p_document_id" "uuid", "p_attempt_id" "uuid") OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."_merge_application_records"("p_keep_application_id" "uuid", "p_merge_application_id" "uuid", "p_user_id" "uuid") RETURNS "uuid"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO ''
    AS $$
declare
  v_keep public.applications%rowtype;
  v_merge public.applications%rowtype;
begin
  if p_keep_application_id = p_merge_application_id then
    return p_keep_application_id;
  end if;

  perform 1
  from public.applications
  where id in (p_keep_application_id, p_merge_application_id)
  order by id
  for update;

  select * into v_keep from public.applications
  where id = p_keep_application_id and user_id = p_user_id;
  select * into v_merge from public.applications
  where id = p_merge_application_id and user_id = p_user_id;

  if v_keep.id is null or v_merge.id is null then
    raise exception 'Both applications must exist and belong to the same user';
  end if;

  update public.capture_jobs set application_id = v_keep.id
  where application_id = v_merge.id;
  update public.documents set application_id = v_keep.id
  where application_id = v_merge.id;
  update public.application_events set application_id = v_keep.id
  where application_id = v_merge.id;
  update public.application_actions set application_id = v_keep.id
  where application_id = v_merge.id;
  update public.application_attachments set application_id = v_keep.id
  where application_id = v_merge.id;

  delete from public.applications where id = v_merge.id;

  update public.applications
  set status = case
        when public.application_status_rank(v_merge.status) > public.application_status_rank(v_keep.status)
          then v_merge.status
        else v_keep.status
      end,
      applied_at = case
        when v_keep.applied_at is null then v_merge.applied_at
        when v_merge.applied_at is null then v_keep.applied_at
        else least(v_keep.applied_at, v_merge.applied_at)
      end,
      original_url = coalesce(v_keep.original_url, v_merge.original_url),
      job_id = coalesce(v_keep.job_id, v_merge.job_id),
      triage_decision = coalesce(v_keep.triage_decision, v_merge.triage_decision),
      triage_reason = case
        when v_keep.triage_decision is not null then v_keep.triage_reason
        else v_merge.triage_reason
      end
  where id = v_keep.id;

  insert into public.application_events (
    application_id, user_id, event_type, event_time, source, evidence,
    previous_status, new_status
  )
  select
    v_keep.id, p_user_id, 'MANUAL_CORRECTION', now(), 'SYSTEM',
    'Exact duplicate application consolidated; linked documents, attachments, actions, and timeline history were preserved.',
    applications.status, applications.status
  from public.applications
  where id = v_keep.id;

  return v_keep.id;
end;
$$;


ALTER FUNCTION "public"."_merge_application_records"("p_keep_application_id" "uuid", "p_merge_application_id" "uuid", "p_user_id" "uuid") OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."application_identity_key"("p_original_url" "text", "p_company" "text", "p_job_id" "text") RETURNS "text"
    LANGUAGE "plpgsql" IMMUTABLE PARALLEL SAFE
    SET "search_path" TO ''
    AS $$
declare
  v_identity record;
  v_url text := nullif(trim(coalesce(p_original_url, '')), '');
  v_company text := public.normalize_company_name(p_company);
  v_job_id text := nullif(lower(trim(coalesce(p_job_id, ''))), '');
  v_posting_url text;
begin
  if v_url is not null and v_url ~* '^https?://' then
    select * into v_identity from public.ats_identity(v_url);

    if v_identity.provider is not null
      and v_identity.tenant is not null
      and v_identity.job_id is not null
    then
      return 'ats:' || v_identity.provider || ':' || v_identity.tenant || ':' || lower(v_identity.job_id);
    end if;

    -- A requisition number outranks the URL because one job can have many URLs.
    if v_job_id ~ '[0-9]' and v_company is not null then
      return 'job:' || v_company || ':' || v_job_id;
    end if;

    v_posting_url := public.normalize_posting_url(v_url);
    if v_posting_url is not null then
      return 'url:' || v_posting_url;
    end if;
  end if;

  -- A requisition number is only unique inside an employer.
  if v_job_id is not null and v_company is not null then
    return 'job:' || v_company || ':' || v_job_id;
  end if;

  return null;
end;
$$;


ALTER FUNCTION "public"."application_identity_key"("p_original_url" "text", "p_company" "text", "p_job_id" "text") OWNER TO "postgres";


COMMENT ON FUNCTION "public"."application_identity_key"("p_original_url" "text", "p_company" "text", "p_job_id" "text") IS 'Stable per-posting identity used to prevent exact duplicate applications.';



CREATE OR REPLACE FUNCTION "public"."application_status_rank"("p_status" "public"."application_status") RETURNS integer
    LANGUAGE "sql" IMMUTABLE PARALLEL SAFE
    SET "search_path" TO ''
    AS $$
  select case p_status
    when 'SAVED' then 0
    when 'NEEDS_REVIEW' then 0
    when 'APPLIED' then 1
    when 'ASSESSMENT' then 2
    when 'INTERVIEW' then 3
    when 'OFFER' then 4
    when 'REJECTED' then 4
    when 'WITHDRAWN' then 4
  end;
$$;


ALTER FUNCTION "public"."application_status_rank"("p_status" "public"."application_status") OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."ats_identity"("p_url" "text") RETURNS TABLE("provider" "text", "tenant" "text", "job_id" "text")
    LANGUAGE "plpgsql" IMMUTABLE PARALLEL SAFE
    SET "search_path" TO ''
    AS $_$
declare
  v_url text := lower(coalesce(p_url, ''));
  v_host text;
  v_path text;
  v_query text;
  v_match text[];
  v_labels text[];
  v_count integer;
  v_index integer;

  -- Boards that put the employer in the first path segment, as in
  -- jobs.gem.com/obin-ai/<id> or apply.workable.com/acme/j/<id>.
  c_path_boards constant text[] := array[
    'greenhouse.io', 'ashbyhq.com', 'lever.co', 'smartrecruiters.com',
    'gem.com', 'workable.com', 'rippling.com', 'jobvite.com', 'dover.com'
  ];
  -- Boards that put the employer in the subdomain, as in
  -- acme.breezy.hr or acme.recruitee.com.
  c_subdomain_boards constant text[] := array[
    'myworkdayjobs.com', 'icims.com', 'breezy.hr', 'teamtailor.com',
    'recruitee.com', 'bamboohr.com', 'applytojob.com'
  ];
  -- Words from vendor routes. As an ID, one would give every page on that route
  -- the same key, and a missed duplicate is safer than a false one.
  c_route_words constant text[] := array[
    'application', 'apply', 'careers', 'departments', 'embed', 'intro', 'job',
    'jobs', 'list', 'login', 'offices', 'search', 'view'
  ];
  v_board text;
begin
  provider := null;
  tenant := null;
  job_id := null;

  if v_url !~ '^https?://' then
    return next;
    return;
  end if;

  v_host := split_part(split_part(regexp_replace(v_url, '^https?://', ''), '/', 1), '?', 1);
  v_host := regexp_replace(v_host, ':[0-9]+$', '');
  v_path := '/' || coalesce(split_part(split_part(regexp_replace(v_url, '^https?://[^/]*', ''), '?', 1), '#', 1), '');
  v_path := regexp_replace(v_path, '^/+', '/');
  v_query := coalesce(nullif(split_part(v_url, '?', 2), ''), '');

  -- Tenant in the first path segment.
  foreach v_board in array c_path_boards loop
    if v_host = v_board or v_host like ('%.' || v_board) then
      -- The host label and the vendor's name differ for some boards, and the
      -- query-string branch below names the same vendors. Both paths must
      -- agree or one employer appears under two providers.
      provider := case split_part(v_board, '.', 1)
        when 'ashbyhq' then 'ashby'
        else split_part(v_board, '.', 1)
      end;

      -- Greenhouse's embedded form keeps the employer and job in its query, and
      -- they are the same values as in the hosted page's path.
      if v_board = 'greenhouse.io' and v_path ~ '^/embed(/|$)' then
        tenant := (regexp_match(v_query, '(?:^|&)for=([a-z0-9][a-z0-9._-]*)'))[1];
        job_id := (regexp_match(v_query, '(?:^|&)token=([0-9]+)'))[1];
        return next;
        return;
      end if;

      -- SmartRecruiters' one-click form has its own path layout.
      if v_board = 'smartrecruiters.com' and v_path ~ '^/oneclick-ui(/|$)' then
        v_match := regexp_match(v_path, '^/oneclick-ui/company/([a-z0-9][a-z0-9._-]*)/publication/([a-z0-9][a-z0-9-]{2,})');
        if v_match is not null then
          tenant := v_match[1];
          job_id := v_match[2];
        end if;
        return next;
        return;
      end if;

      -- The segment after the tenant is the posting, under whatever noun the
      -- vendor uses ("jobs", "j", "o") or none at all. The noun is a whole
      -- segment, so it cannot match the start of an ID.
      v_match := regexp_match(v_path, '^/([a-z0-9][a-z0-9._-]*)(?:/(?:(?:jobs?|j|o|p)(?:/|$))?)?([a-z0-9][a-z0-9._~-]{2,})?');
      if v_match is not null then
        tenant := v_match[1];
        job_id := v_match[2];
      end if;
      -- A segment that is only a vendor route word is not an employer.
      if tenant in ('jobs', 'job', 'careers', 'search', 'company', 'companies', 'apply', 'embed') then
        tenant := null;
      end if;
      if job_id = any(c_route_words) then
        job_id := null;
      end if;
      return next;
      return;
    end if;
  end loop;

  -- Tenant in the subdomain.
  foreach v_board in array c_subdomain_boards loop
    if v_host like ('%.' || v_board) then
      provider := split_part(v_board, '.', 1);
      if v_board = 'myworkdayjobs.com' then
        provider := 'workday';
      end if;
      tenant := nullif(split_part(v_host, '.', 1), '');
      if tenant in ('www', 'jobs', 'careers', 'apply', 'ats', 'app') then
        tenant := null;
      end if;

      if v_board = 'myworkdayjobs.com' then
        -- The requisition ID trails the title after an underscore, and pages
        -- such as /apply can follow it. The segment before the title is a
        -- location that many jobs share, so there is no fallback to a segment:
        -- with no requisition ID, the URL identifies the posting instead.
        v_match := regexp_match(
          substring(v_path from '/(?:job|details)/(.*)$'),
          '_([a-z0-9-]*[0-9][a-z0-9-]*)(?:/[^_]*)?$'
        );
        if v_match is null then
          v_match := regexp_match(v_path, '_([a-z0-9-]*[0-9][a-z0-9-]*)$');
        end if;
      else
        -- Requisition IDs trail the title after an underscore and always
        -- contain a digit, but may lead with hyphenated letters.
        v_match := regexp_match(v_path, '_([a-z0-9-]*[0-9][a-z0-9-]*)$');
        if v_match is null then
          -- An ID is a whole segment, which rules out a file name like view.php.
          v_match := regexp_match(v_path, '/(?:jobs?|p|o)/([a-z0-9][a-z0-9-]{2,})(?:/|$)');
        end if;
      end if;

      if v_match is not null and not (v_match[1] = any(c_route_words)) then
        job_id := v_match[1];
      end if;
      return next;
      return;
    end if;
  end loop;

  -- Embedded boards on an employer's own domain keep the ATS job ID in the
  -- query string. The tenant is not present, so the host supplies the token.
  v_match := regexp_match(v_query, '(?:^|&)gh_jid=([0-9]+)');
  if v_match is not null then
    provider := 'greenhouse';
    job_id := v_match[1];
  else
    v_match := regexp_match(v_query, '(?:^|&)ashby_jid=([0-9a-f-]{8,})');
    if v_match is not null then
      provider := 'ashby';
      job_id := v_match[1];
    else
      v_match := regexp_match(v_query, '(?:^|&)lever_jid=([0-9a-f-]{8,})');
      if v_match is not null then
        provider := 'lever';
        job_id := v_match[1];
      end if;
    end if;
  end if;

  -- Employer-hosted posting: the registrable label identifies the company.
  -- Take the label below the public suffix rather than the first label, so
  -- "careers.northwind.com" yields "northwind" and not "careers".
  v_labels := string_to_array(v_host, '.');
  v_count := array_length(v_labels, 1);
  if v_count is null or v_count < 2 then
    tenant := null;
  else
    v_index := v_count - 1;
    -- Two-part public suffixes such as "co.uk" push the registrable label
    -- one position further left.
    if char_length(v_labels[v_count]) = 2
      and v_labels[v_count - 1] in ('co', 'com', 'org', 'net', 'gov', 'ac', 'edu')
      and v_count >= 3
    then
      v_index := v_count - 2;
    end if;
    tenant := nullif(regexp_replace(v_labels[v_index], '[^a-z0-9]+', '', 'g'), '');
  end if;

  if tenant is not null and char_length(tenant) < 3 then
    tenant := null;
  end if;

  return next;
end;
$_$;


ALTER FUNCTION "public"."ats_identity"("p_url" "text") OWNER TO "postgres";


COMMENT ON FUNCTION "public"."ats_identity"("p_url" "text") IS 'Extracts the ATS provider, employer tenant, and job ID from a posting URL.';



CREATE OR REPLACE FUNCTION "public"."claim_capture_attempt"() RETURNS TABLE("job_id" "uuid", "attempt_id" "uuid", "application_id" "uuid", "document_id" "uuid", "user_id" "uuid", "temporary_storage_path" "text", "output_storage_path" "text", "company" "text", "job_position" "text", "original_url" "text", "captured_at" timestamp with time zone)
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO ''
    AS $$
declare
  v_now timestamptz := clock_timestamp();
  v_job public.capture_jobs%rowtype;
begin
  -- Recover expired claims under the same job lock used for completion.
  -- The updated_at fallback applies to work in progress before this migration.
  with expired as (
    select j.id
    from public.capture_jobs j
    where j.status = 'PROCESSING'
      and coalesce(j.lease_expires_at, j.updated_at + interval '15 minutes') <= v_now
    order by j.id
    for update skip locked
  ), released as (
    update public.capture_jobs j
    set status = case when j.attempt_count >= 3 then 'FAILED'::public.capture_status else 'PENDING'::public.capture_status end,
        available_at = case when j.attempt_count < 3 then v_now end,
        last_error = case when j.attempt_count >= 3
          then 'Processing lease expired after the maximum number of attempts'
          else 'Processing lease expired; retry queued'
        end,
        attempt_id = null,
        lease_expires_at = null
    from expired e
    where j.id = e.id
    returning j.document_id, j.user_id, j.status
  )
  update public.documents d
  set capture_status = r.status
  from released r
  where d.id = r.document_id and d.user_id = r.user_id;

  select j.* into v_job
  from public.capture_jobs j
  where j.status = 'PENDING' and j.available_at <= v_now
  order by j.available_at, j.created_at, j.id
  limit 1
  for update skip locked;

  if not found then
    return;
  end if;

  update public.capture_jobs j
  set status = 'PROCESSING', attempt_count = j.attempt_count + 1, last_error = null,
      attempt_id = gen_random_uuid(), lease_expires_at = clock_timestamp() + interval '15 minutes'
  where j.id = v_job.id
  returning j.* into v_job;

  update public.documents d
  set capture_status = 'PROCESSING'
  where d.id = v_job.document_id and d.user_id = v_job.user_id;

  return query
  select v_job.id, v_job.attempt_id, v_job.application_id, v_job.document_id, v_job.user_id,
    d.temporary_storage_path,
    public._capture_attempt_storage_path(v_job.user_id, v_job.document_id, v_job.attempt_id),
    a.company, a.position, coalesce(d.original_url, a.original_url), d.captured_at
  from public.documents d
  join public.applications a on a.id = v_job.application_id and a.user_id = v_job.user_id
  where d.id = v_job.document_id and d.user_id = v_job.user_id;
end;
$$;


ALTER FUNCTION "public"."claim_capture_attempt"() OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."complete_capture_attempt"("p_job_id" "uuid", "p_attempt_id" "uuid", "p_file_size_bytes" bigint, "p_checksum_sha256" "text") RETURNS boolean
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO ''
    AS $$
declare
  v_job public.capture_jobs%rowtype;
  v_output_path text;
  v_previous_path text;
  v_application_status public.application_status;
begin
  select * into v_job from public.capture_jobs
  where id = p_job_id and attempt_id = p_attempt_id and status in ('PROCESSING', 'COMPLETE')
  for update;

  if not found then
    return false;
  end if;
  v_output_path := public._capture_attempt_storage_path(v_job.user_id, v_job.document_id, p_attempt_id);

  -- A retry after a lost response confirms the winning attempt and adds no event.
  if v_job.status = 'COMPLETE' then
    return exists (
      select 1 from public.documents
      where id = v_job.document_id and user_id = v_job.user_id
        and capture_status = 'COMPLETE' and storage_path = v_output_path
        and file_size_bytes = p_file_size_bytes and checksum_sha256 = p_checksum_sha256
    );
  end if;

  if v_job.lease_expires_at is null or v_job.lease_expires_at <= clock_timestamp() then
    return false;
  end if;
  if not exists (select 1 from storage.objects where bucket_id = 'job-descriptions' and name = v_output_path) then
    return false;
  end if;

  select d.storage_path into v_previous_path from public.documents d
  where d.id = v_job.document_id and d.user_id = v_job.user_id
  for update;
  if not found then
    return false;
  end if;

  select a.status into v_application_status from public.applications a where a.id = v_job.application_id;

  update public.documents
  set capture_status = 'COMPLETE', storage_path = v_output_path,
      file_size_bytes = p_file_size_bytes, checksum_sha256 = p_checksum_sha256
  where id = v_job.document_id;

  update public.capture_jobs
  set status = 'COMPLETE', completed_at = clock_timestamp(), last_error = null, lease_expires_at = null
  where id = v_job.id;

  -- A job started with the old worker may still have an unpublished PDF at
  -- its previous document key.
  insert into public.capture_storage_deletions (document_id, user_id, bucket_id, storage_path)
  select v_job.document_id, v_job.user_id, 'job-descriptions', v_previous_path
  where v_previous_path <> v_output_path and exists (
    select 1 from storage.objects where bucket_id = 'job-descriptions' and name = v_previous_path
  )
  on conflict (document_id, bucket_id, storage_path) do nothing;

  insert into public.application_events (
    application_id, user_id, event_type, event_time, source, evidence, previous_status, new_status
  ) values (
    v_job.application_id, v_job.user_id, 'JD_SAVED', now(), 'SYSTEM',
    'Job description captured as PDF', v_application_status, v_application_status
  );

  return true;
end;
$$;


ALTER FUNCTION "public"."complete_capture_attempt"("p_job_id" "uuid", "p_attempt_id" "uuid", "p_file_size_bytes" bigint, "p_checksum_sha256" "text") OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."create_capture_session"("p_company" "text", "p_position" "text", "p_original_url" "text", "p_captured_at" timestamp with time zone, "p_idempotency_key" "uuid", "p_job_id" "text" DEFAULT NULL::"text") RETURNS TABLE("job_id" "uuid", "application_id" "uuid", "document_id" "uuid", "temporary_storage_path" "text", "output_storage_path" "text", "capture_status" "public"."capture_status", "application_reused" boolean, "application_company" "text", "application_position" "text")
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO ''
    AS $$
declare
  v_user_id uuid := auth.uid();
  v_job_id uuid;
  v_job_status public.capture_status;
  v_application_id uuid;
  v_document_id uuid;
  v_temporary_storage_path text;
  v_output_storage_path text;
  v_identity_key text;
  v_reused boolean := false;
begin
  if v_user_id is null then
    raise exception 'Authentication required';
  end if;

  p_company := trim(p_company);
  p_position := trim(p_position);
  p_original_url := trim(p_original_url);
  p_job_id := nullif(trim(coalesce(p_job_id, '')), '');

  if char_length(p_company) not between 1 and 200 then
    raise exception 'Company must contain 1 to 200 characters';
  end if;
  if char_length(p_position) not between 1 and 300 then
    raise exception 'Position must contain 1 to 300 characters';
  end if;
  if p_original_url !~* '^https?://' then
    raise exception 'Original URL must use HTTP or HTTPS';
  end if;
  if p_captured_at is null then
    raise exception 'Capture time is required';
  end if;
  if p_job_id is not null and char_length(p_job_id) > 100 then
    raise exception 'Job ID must contain at most 100 characters';
  end if;

  v_identity_key := public.application_identity_key(p_original_url, p_company, p_job_id);

  -- Serialize all captures of the same posting, even when separate popup
  -- sessions generated different idempotency keys.
  perform pg_advisory_xact_lock(hashtextextended(
    v_user_id::text || ':' || coalesce(v_identity_key, p_idempotency_key::text), 0
  ));

  select j.id, j.application_id, j.document_id, j.status
  into v_job_id, v_application_id, v_document_id, v_job_status
  from public.capture_jobs j
  where j.user_id = v_user_id and j.idempotency_key = p_idempotency_key
  for update;

  if v_job_id is null then
    v_application_id := public.find_matching_application(v_user_id, p_original_url, p_company, p_job_id);

    if v_application_id is not null then
      v_reused := true;

      perform 1
      from public.applications
      where applications.id = v_application_id
      for update;

      -- Prefer a completed capture; otherwise return the latest recoverable
      -- session. The extension knows how to resume PENDING/FAILED sessions.
      select j.id, j.document_id, j.status
      into v_job_id, v_document_id, v_job_status
      from public.capture_jobs j
      where j.application_id = v_application_id and j.user_id = v_user_id
      order by
        case j.status when 'COMPLETE' then 0 when 'PROCESSING' then 1 when 'PENDING' then 2 else 3 end,
        j.created_at desc
      limit 1
      for update;
    else
      v_application_id := gen_random_uuid();

      insert into public.applications (
        id, user_id, company, company_normalized, position, position_normalized,
        status, source, original_url, job_id
      ) values (
        v_application_id, v_user_id, p_company, '', p_position, '',
        'SAVED', 'EXTENSION', p_original_url, p_job_id
      );
    end if;
  end if;

  if v_job_id is null then
    -- A reused manual application may not have a saved job description yet.
    -- Attach its first capture directly to that existing application.
    v_job_id := gen_random_uuid();
    v_document_id := gen_random_uuid();
    v_temporary_storage_path :=
      v_user_id::text || '/' || v_application_id::text || '/' || v_document_id::text || '.mhtml';
    v_output_storage_path :=
      v_user_id::text || '/' || v_application_id::text || '/job-description-' || v_document_id::text || '.pdf';
    v_job_status := 'PENDING';

    insert into public.documents (
      id, application_id, user_id, storage_path, temporary_storage_path,
      original_url, capture_status, captured_at
    ) values (
      v_document_id, v_application_id, v_user_id, v_output_storage_path,
      v_temporary_storage_path, p_original_url, 'PENDING', p_captured_at
    );

    insert into public.capture_jobs (
      id, user_id, application_id, document_id, idempotency_key, status
    ) values (
      v_job_id, v_user_id, v_application_id, v_document_id, p_idempotency_key, 'PENDING'
    );
  else
    select d.temporary_storage_path, d.storage_path
    into v_temporary_storage_path, v_output_storage_path
    from public.documents d
    where d.id = v_document_id and d.user_id = v_user_id;

    if v_job_status = 'FAILED' then
      if v_temporary_storage_path is null then
        -- The old key may still be awaiting deletion. A recapture gets a new key.
        v_temporary_storage_path := v_user_id::text || '/' || v_application_id::text || '/'
          || v_document_id::text || '-' || gen_random_uuid()::text || '.mhtml';

        update public.documents
        set temporary_storage_path = v_temporary_storage_path
        where documents.id = v_document_id and documents.user_id = v_user_id;
      end if;

      -- Give the client the usual upload window to prepare its returned key.
      update public.capture_jobs set updated_at = now() where id = v_job_id;
    end if;
  end if;

  return query
  select
    v_job_id, v_application_id, v_document_id,
    v_temporary_storage_path, v_output_storage_path,
    v_job_status, v_reused,
    applications.company, applications.position
  from public.applications
  where applications.id = v_application_id;
end;
$$;


ALTER FUNCTION "public"."create_capture_session"("p_company" "text", "p_position" "text", "p_original_url" "text", "p_captured_at" timestamp with time zone, "p_idempotency_key" "uuid", "p_job_id" "text") OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."expire_abandoned_capture_uploads"() RETURNS integer
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO ''
    AS $$
declare
  v_expired integer;
begin
  with expired_jobs as (
    update public.capture_jobs
    set status = 'FAILED',
        last_error = 'The upload did not finish. Save the job again from its page.'
    where status = 'PENDING'
      and available_at is null
      and updated_at < now() - interval '30 minutes'
    returning document_id
  ), expired_documents as (
    update public.documents
    set capture_status = 'FAILED'
    where id in (select document_id from expired_jobs)
    returning id
  )
  select count(*) into v_expired from expired_jobs;

  return v_expired;
end;
$$;


ALTER FUNCTION "public"."expire_abandoned_capture_uploads"() OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."fail_capture_attempt"("p_job_id" "uuid", "p_attempt_id" "uuid", "p_error" "text", "p_retryable" boolean DEFAULT true) RETURNS boolean
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO ''
    AS $$
declare
  v_job public.capture_jobs%rowtype;
  v_status public.capture_status;
begin
  select * into v_job from public.capture_jobs
  where id = p_job_id and attempt_id = p_attempt_id and status = 'PROCESSING'
  for update;

  if not found or v_job.lease_expires_at is null or v_job.lease_expires_at <= clock_timestamp() then
    return false;
  end if;

  v_status := case
    when not coalesce(p_retryable, true) or v_job.attempt_count >= 3 then 'FAILED'
    else 'PENDING'
  end;
  update public.capture_jobs
  set status = v_status,
      available_at = case when v_status = 'PENDING' then clock_timestamp() + case v_job.attempt_count
        when 1 then interval '5 seconds'
        when 2 then interval '30 seconds'
        else interval '5 minutes'
      end end,
      last_error = left(coalesce(p_error, 'Capture failed'), 2000),
      attempt_id = null,
      lease_expires_at = null
  where id = v_job.id;

  update public.documents
  set capture_status = v_status
  where id = v_job.document_id and user_id = v_job.user_id;

  return true;
end;
$$;


ALTER FUNCTION "public"."fail_capture_attempt"("p_job_id" "uuid", "p_attempt_id" "uuid", "p_error" "text", "p_retryable" boolean) OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."fail_capture_upload"("p_job_id" "uuid", "p_error" "text") RETURNS boolean
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO ''
    AS $$
declare
  v_user_id uuid := auth.uid();
  v_document_id uuid;
begin
  if v_user_id is null then
    raise exception 'Authentication required';
  end if;

  select document_id into v_document_id
  from public.capture_jobs
  where id = p_job_id and user_id = v_user_id and status = 'PENDING';

  if v_document_id is null then
    return false;
  end if;

  update public.capture_jobs
  set status = 'FAILED', last_error = left(coalesce(p_error, 'Upload failed'), 2000)
  where id = p_job_id and user_id = v_user_id and status = 'PENDING';

  update public.documents
  set capture_status = 'FAILED'
  where id = v_document_id and user_id = v_user_id;

  return true;
end;
$$;


ALTER FUNCTION "public"."fail_capture_upload"("p_job_id" "uuid", "p_error" "text") OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."finalize_capture_upload"("p_job_id" "uuid") RETURNS boolean
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO ''
    AS $$
declare
  v_user_id uuid := auth.uid();
  v_temporary_storage_path text;
begin
  if v_user_id is null then
    raise exception 'Authentication required';
  end if;

  select documents.temporary_storage_path
  into v_temporary_storage_path
  from public.capture_jobs
  join public.documents on documents.id = capture_jobs.document_id
  where capture_jobs.id = p_job_id
    and capture_jobs.user_id = v_user_id
    and capture_jobs.status = 'PENDING';

  if v_temporary_storage_path is null then
    return false;
  end if;

  if not exists (
    select 1 from storage.objects
    where bucket_id = 'temporary-captures'
      and name = v_temporary_storage_path
      and owner_id = v_user_id::text
  ) then
    raise exception 'Temporary capture upload was not found';
  end if;

  update public.capture_jobs
  set available_at = now(), last_error = null
  where id = p_job_id and user_id = v_user_id and status = 'PENDING';

  return found;
end;
$$;


ALTER FUNCTION "public"."finalize_capture_upload"("p_job_id" "uuid") OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."find_existing_application"("p_original_url" "text", "p_company" "text", "p_job_id" "text" DEFAULT NULL::"text") RETURNS "uuid"
    LANGUAGE "sql" STABLE SECURITY DEFINER
    SET "search_path" TO ''
    AS $$
  select public.find_matching_application(auth.uid(), p_original_url, p_company, p_job_id);
$$;


ALTER FUNCTION "public"."find_existing_application"("p_original_url" "text", "p_company" "text", "p_job_id" "text") OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."find_matching_application"("p_user_id" "uuid", "p_original_url" "text", "p_company" "text", "p_job_id" "text") RETURNS "uuid"
    LANGUAGE "plpgsql" STABLE
    SET "search_path" TO ''
    AS $$
declare
  v_identity_key text := public.application_identity_key(p_original_url, p_company, p_job_id);
  v_posting_url text := public.normalize_posting_url(p_original_url);
  v_job_id text := nullif(lower(trim(coalesce(p_job_id, ''))), '');
  v_match uuid;
  v_candidates uuid[];
begin
  if v_identity_key is not null then
    select applications.id into v_match
    from public.applications
    where applications.user_id = p_user_id
      and applications.identity_key = v_identity_key;

    if v_match is not null then
      return v_match;
    end if;
  end if;

  if v_posting_url is null then
    return null;
  end if;

  select array_agg(candidates.id) into v_candidates
  from (
    select applications.id
    from public.applications
    where applications.user_id = p_user_id
      and public.normalize_posting_url(applications.original_url) = v_posting_url
      and (
        v_job_id is null
        or nullif(lower(trim(coalesce(applications.job_id, ''))), '') is null
        or lower(trim(applications.job_id)) = v_job_id
      )
    limit 2
  ) candidates;

  return case when array_length(v_candidates, 1) = 1 then v_candidates[1] end;
end;
$$;


ALTER FUNCTION "public"."find_matching_application"("p_user_id" "uuid", "p_original_url" "text", "p_company" "text", "p_job_id" "text") OWNER TO "postgres";


COMMENT ON FUNCTION "public"."find_matching_application"("p_user_id" "uuid", "p_original_url" "text", "p_company" "text", "p_job_id" "text") IS 'Finds the role a new save belongs to: by identity key, then by URL when no job ID conflicts.';



CREATE OR REPLACE FUNCTION "public"."mark_application_applied"("p_application_id" "uuid") RETURNS boolean
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO ''
    AS $$
declare
  v_user_id uuid := auth.uid();
  v_application public.applications%rowtype;
  v_applied_at timestamptz;
begin
  if v_user_id is null then
    raise exception 'Authentication required';
  end if;

  select * into v_application
  from public.applications
  where id = p_application_id and user_id = v_user_id
  for update;

  if v_application.id is null then
    return false;
  end if;

  if v_application.status = 'APPLIED' then
    return true;
  end if;

  if v_application.status <> 'SAVED' then
    return false;
  end if;

  v_applied_at := coalesce(v_application.applied_at, now());

  update public.applications
  set status = 'APPLIED', applied_at = v_applied_at
  where id = p_application_id and user_id = v_user_id;

  insert into public.application_events (
    application_id, user_id, event_type, event_time, source, evidence,
    previous_status, new_status
  ) values (
    p_application_id, v_user_id, 'MARKED_AS_APPLIED', v_applied_at, 'EXTENSION',
    'Marked as applied from the browser extension', 'SAVED', 'APPLIED'
  );

  return true;
end;
$$;


ALTER FUNCTION "public"."mark_application_applied"("p_application_id" "uuid") OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."merge_duplicate_applications"("p_keep_application_id" "uuid", "p_merge_application_id" "uuid") RETURNS "uuid"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO ''
    AS $$
declare
  v_user_id uuid := auth.uid();
begin
  if v_user_id is null then
    raise exception 'Authentication required';
  end if;

  return public._merge_application_records(
    p_keep_application_id,
    p_merge_application_id,
    v_user_id
  );
end;
$$;


ALTER FUNCTION "public"."merge_duplicate_applications"("p_keep_application_id" "uuid", "p_merge_application_id" "uuid") OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."normalize_application_fields"() RETURNS "trigger"
    LANGUAGE "plpgsql"
    SET "search_path" TO ''
    AS $$
declare
  v_identity record;
begin
  new.company := trim(new.company);
  new.position := trim(new.position);
  new.company_normalized := coalesce(
    public.normalize_company_name(new.company),
    lower(regexp_replace(new.company, '\s+', ' ', 'g'))
  );
  new.position_normalized := lower(regexp_replace(new.position, '\s+', ' ', 'g'));

  if new.original_url is not null then
    new.original_domain := lower(split_part(split_part(new.original_url, '://', 2), '/', 1));

    select * into v_identity from public.ats_identity(new.original_url);
    new.ats_provider := v_identity.provider;
    new.ats_tenant := v_identity.tenant;
    new.ats_job_id := v_identity.job_id;
  else
    new.original_domain := null;
    new.ats_provider := null;
    new.ats_tenant := null;
    new.ats_job_id := null;
  end if;

  new.identity_key := public.application_identity_key(new.original_url, new.company, new.job_id);

  return new;
end;
$$;


ALTER FUNCTION "public"."normalize_application_fields"() OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."normalize_company_name"("p_value" "text") RETURNS "text"
    LANGUAGE "sql" IMMUTABLE PARALLEL SAFE
    SET "search_path" TO ''
    AS $$
  select nullif(
    btrim(
      regexp_replace(
        regexp_replace(
          regexp_replace(
            regexp_replace(
              -- Accent folding without depending on the unaccent extension.
              -- The two arguments are position-aligned; keep them the same
              -- length when editing or characters silently map to the wrong
              -- letter.
              translate(
                lower(coalesce(p_value, '')),
                'áàâäãåāçćčéèêëēėęíìîïīıñńóòôöõøōšśúùûüūýÿžźż',
                'aaaaaaaccceeeeeeeiiiiiinnooooooossuuuuuyyzzz'
              ),
              '&', ' and ', 'g'
            ),
            -- Anything that is not a letter or digit is a separator.
            '[^a-z0-9]+', ' ', 'g'
          ),
          -- Legal suffixes and bare TLD fragments carry no identifying signal.
          -- "ai" is deliberately absent: it ends a great many real company
          -- names and stripping it leaves "Obin AI" as "obin".
          '\y(incorporated|inc|llc|ltd|limited|corporation|corp|company|co|plc|'
          || 'holdings|holding|group|gmbh|ag|nv|bv|pty|pvt|spa|sarl|oy|ab|as|'
          || 'n a|na|s a|sa|se|the|com|net|org|io)\y', ' ', 'g'
        ),
        '\s+', ' ', 'g'
      )
    ),
    ''
  );
$$;


ALTER FUNCTION "public"."normalize_company_name"("p_value" "text") OWNER TO "postgres";


COMMENT ON FUNCTION "public"."normalize_company_name"("p_value" "text") IS 'Folds a company display name to a comparable form for matching.';



CREATE OR REPLACE FUNCTION "public"."normalize_posting_url"("p_url" "text") RETURNS "text"
    LANGUAGE "plpgsql" IMMUTABLE PARALLEL SAFE
    SET "search_path" TO ''
    AS $_$
declare
  v_url text := trim(coalesce(p_url, ''));
  v_fragment text;
  v_query text;
  v_host text;
  v_path text;
  v_id text[];
  v_kept text;
begin
  if v_url !~* '^https?://' then
    return null;
  end if;

  v_url := regexp_replace(v_url, '^https?://', '', 'i');

  -- Hash routes name a page. Other fragments mark a scroll position.
  v_fragment := substring(v_url from '#(!?/.*)$');
  v_url := regexp_replace(v_url, '#.*$', '');
  v_query := coalesce(substring(v_url from '\?(.*)$'), '');
  v_url := regexp_replace(v_url, '\?.*$', '');
  v_host := split_part(v_url, '/', 1);
  v_path := regexp_replace(substr(v_url, char_length(v_host) + 1), '/+$', '');
  v_host := regexp_replace(lower(v_host), '^www\.', '');

  if v_host = '' then
    return null;
  end if;

  -- Keep the established aliases for recognized LinkedIn and Indeed job IDs.
  if v_host ~ '(^|\.)linkedin\.com$' then
    v_id := regexp_match(lower(v_path), '^/jobs/view/(?:[^/]*-)?([0-9]+)$');
    if v_id is null then
      v_id := regexp_match(lower(v_query), '(?:^|&)currentjobid=([0-9]+)');
    end if;
    if v_id is not null then
      return 'linkedin.com/jobs/view/' || v_id[1];
    end if;
  elsif v_host ~ '(^|\.)indeed\.[a-z.]+$' then
    v_id := regexp_match(lower(v_query), '(?:^|&)v?jk=([0-9a-f]+)');
    if v_id is not null then
      return 'indeed.com/viewjob?jk=' || v_id[1];
    end if;
  end if;

  -- Canonicalize the order of distinct keys, keeping each repeated key's value
  -- order. Case folding here is only for sorting and recognizing tracking keys.
  select string_agg(parameter, '&' order by parameter_name collate "C", ordinal)
  into v_kept
  from (
    select parameter, ordinal, lower(split_part(parameter, '=', 1)) as parameter_name
    from unnest(string_to_array(v_query, '&')) with ordinality as entries(parameter, ordinal)
    where parameter <> ''
  ) as parameters
  where parameter_name !~ (
    '^(utm_.*|hsa_.*|gclid|gclsrc|dclid|fbclid|msclkid|ttclid|twclid|yclid|igshid|li_fat_id'
    || '|mc_cid|mc_eid|_ga|_gl|_hsenc|_hsmi|gh_src|lever-source|lever-origin|lever-via|ashby_src'
    || '|source|src|sourceid|source_id|referrer|referer|ref_src|refid|trk|trkinfo|trackingid'
    || '|tracking_id|campaign|campaignid|medium|channel|sessionid|jsessionid|lang|locale|hl)$'
    )
    -- A ref such as JR123 can identify the job itself.
    and not (parameter_name = 'ref' and split_part(parameter, '=', 2) !~ '[0-9]');

  return v_host || v_path
    || coalesce('?' || v_kept, '')
    || coalesce('#' || v_fragment, '');
end;
$_$;


ALTER FUNCTION "public"."normalize_posting_url"("p_url" "text") OWNER TO "postgres";


COMMENT ON FUNCTION "public"."normalize_posting_url"("p_url" "text") IS 'Reduces a posting URL to the parts that identify the job, preserving case in generic paths, retained query parameters, and hash routes.';



CREATE OR REPLACE FUNCTION "public"."purge_expired_operational_data"("p_failed_metadata_retention_days" integer DEFAULT 90) RETURNS TABLE("capture_jobs_deleted" bigint)
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO ''
    AS $$
begin
  if p_failed_metadata_retention_days not between 30 and 3650 then
    raise exception 'Failed-job metadata retention must be between 30 and 3650 days';
  end if;

  return query
  with deleted_jobs as (
    delete from public.capture_jobs j
    where j.status = 'FAILED'
      and j.failed_at < now() - make_interval(days => p_failed_metadata_retention_days)
      and j.updated_at < now() - interval '30 minutes'
      and exists (
        select 1 from public.documents d where d.id = j.document_id and d.temporary_storage_path is null
      )
      and not exists (
        select 1 from public.capture_storage_deletions q
        where q.document_id = j.document_id and q.bucket_id = 'temporary-captures'
      )
    returning j.document_id
  ), deleted_documents as (
    delete from public.documents d
    using deleted_jobs j
    where d.id = j.document_id and d.capture_status = 'FAILED' and d.temporary_storage_path is null
    returning d.id, d.user_id, d.storage_path
  ), queued_outputs as (
    -- A conversion may have uploaded a PDF before failing to commit. Keep it
    -- through retries and retire it with the failed document.
    insert into public.capture_storage_deletions (document_id, user_id, bucket_id, storage_path)
    select d.id, d.user_id, 'job-descriptions', d.storage_path
    from deleted_documents d
    where exists (
      select 1 from storage.objects s where s.bucket_id = 'job-descriptions' and s.name = d.storage_path
    )
    on conflict (document_id, bucket_id, storage_path) do nothing
  )
  select count(*) from deleted_jobs;
end;
$$;


ALTER FUNCTION "public"."purge_expired_operational_data"("p_failed_metadata_retention_days" integer) OWNER TO "postgres";


COMMENT ON FUNCTION "public"."purge_expired_operational_data"("p_failed_metadata_retention_days" integer) IS 'Deletes failed capture-job metadata whose private payload has already been removed.';



CREATE OR REPLACE FUNCTION "public"."queue_abandoned_capture_outputs"() RETURNS integer
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO ''
    AS $_$
declare
  v_uuid constant text := '[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}';
  v_count integer;
begin
  -- Find actual files, including uploads that finished after their claim
  -- expired or after an earlier cleanup pass. Until the job releases the
  -- attempt, skip it even if its lease time has passed: a completion
  -- transaction may already hold its lock and be about to publish the file.
  insert into public.capture_storage_deletions (document_id, user_id, bucket_id, storage_path)
  select parts.ids[2]::uuid, parts.ids[1]::uuid, 'job-descriptions', s.name
  from storage.objects s
  cross join lateral regexp_match(
    s.name, '^(' || v_uuid || ')/capture-attempts/(' || v_uuid || ')/(' || v_uuid || ')[.]pdf$'
  ) as parts(ids)
  where s.bucket_id = 'job-descriptions' and parts.ids is not null
    and not exists (
      select 1 from public.documents d where d.storage_path = s.name
    )
    and not exists (
      select 1 from public.capture_jobs j
      where j.document_id = parts.ids[2]::uuid and j.user_id = parts.ids[1]::uuid
        and j.status = 'PROCESSING' and j.attempt_id = parts.ids[3]::uuid
    )
    and not exists (
      select 1 from public.capture_storage_deletions q
      where q.document_id = parts.ids[2]::uuid and q.bucket_id = 'job-descriptions' and q.storage_path = s.name
    )
  order by s.created_at, s.name
  limit 20
  on conflict (document_id, bucket_id, storage_path) do nothing;

  get diagnostics v_count = row_count;
  return v_count;
end;
$_$;


ALTER FUNCTION "public"."queue_abandoned_capture_outputs"() OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."queue_expired_capture_payloads"("p_failed_before" timestamp with time zone) RETURNS integer
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO ''
    AS $$
declare
  v_retired integer;
begin
  -- The replay and upload RPCs lock the same job before reading its path.
  -- Detach the key in that transaction so it can never be replayed after
  -- entering the deletion queue.
  with candidates as (
    select d.id, d.temporary_storage_path
    from public.capture_jobs j
    join public.documents d on d.id = j.document_id and d.user_id = j.user_id
    where j.status = 'FAILED'
      and j.failed_at < p_failed_before
      and j.updated_at < now() - interval '30 minutes'
      and d.temporary_storage_path is not null
    order by j.failed_at, j.id
    limit 20
    for update of j skip locked
  ), retired as (
    update public.documents d
    set temporary_storage_path = null
    from candidates c
    where d.id = c.id and d.temporary_storage_path = c.temporary_storage_path
    returning d.id, d.user_id, c.temporary_storage_path
  )
  insert into public.capture_storage_deletions (document_id, user_id, bucket_id, storage_path)
  select id, user_id, 'temporary-captures', temporary_storage_path
  from retired
  on conflict (document_id, bucket_id, storage_path) do nothing;

  get diagnostics v_retired = row_count;
  return v_retired;
end;
$$;


ALTER FUNCTION "public"."queue_expired_capture_payloads"("p_failed_before" timestamp with time zone) OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."record_extension_save"() RETURNS "trigger"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO ''
    AS $$
begin
  insert into public.application_events (
    application_id, user_id, event_type, event_time, source, evidence, new_status
  ) values (
    new.id, new.user_id, 'GENERAL_UPDATE', new.created_at, 'EXTENSION',
    'Saved from the browser extension', new.status
  );
  return null;
end;
$$;


ALTER FUNCTION "public"."record_extension_save"() OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."retry_capture_upload"("p_job_id" "uuid") RETURNS boolean
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO ''
    AS $$
declare
  v_user_id uuid := auth.uid();
  v_job public.capture_jobs%rowtype;
begin
  if v_user_id is null then
    raise exception 'Authentication required';
  end if;

  select * into v_job from public.capture_jobs
  where id = p_job_id and user_id = v_user_id
  for update;

  if not found or (
    v_job.status <> 'FAILED' and (v_job.status <> 'PENDING' or v_job.available_at is not null)
  ) then
    return false;
  end if;

  if not exists (
    select 1 from public.documents
    where id = v_job.document_id and user_id = v_user_id and temporary_storage_path is not null
  ) then
    raise exception 'The temporary capture expired. Save the page again to start a new upload.';
  end if;

  update public.capture_jobs
  set status = 'PENDING', available_at = null, completed_at = null,
      last_error = null, attempt_count = 0
  where id = v_job.id;

  if v_job.status = 'FAILED' then
    update public.documents
    set capture_status = 'PENDING', file_size_bytes = null, checksum_sha256 = null
    where id = v_job.document_id;
  end if;

  return true;
end;
$$;


ALTER FUNCTION "public"."retry_capture_upload"("p_job_id" "uuid") OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."retry_failed_capture"("p_document_id" "uuid") RETURNS boolean
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO ''
    AS $$
declare
  v_user_id uuid := auth.uid();
  v_job_id uuid;
  v_temporary_storage_path text;
begin
  if v_user_id is null then
    raise exception 'Authentication required';
  end if;

  select j.id into v_job_id
  from public.capture_jobs j
  where j.document_id = p_document_id and j.user_id = v_user_id and j.status = 'FAILED'
  for update;

  if not found then
    return false;
  end if;

  -- Read the document after taking the job lock. Retention may have detached
  -- the path while replay was waiting for that lock.
  select d.temporary_storage_path into v_temporary_storage_path
  from public.documents d
  where d.id = p_document_id and d.user_id = v_user_id;

  if v_temporary_storage_path is null or not exists (
    select 1 from storage.objects
    where bucket_id = 'temporary-captures'
      and name = v_temporary_storage_path
      and owner_id = v_user_id::text
  ) then
    return false;
  end if;

  update public.capture_jobs
  set status = 'PENDING', available_at = now(), completed_at = null,
      last_error = null, attempt_count = 0
  where id = v_job_id;

  update public.documents
  set capture_status = 'PENDING', file_size_bytes = null, checksum_sha256 = null
  where id = p_document_id;

  return true;
end;
$$;


ALTER FUNCTION "public"."retry_failed_capture"("p_document_id" "uuid") OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."set_job_failed_at"() RETURNS "trigger"
    LANGUAGE "plpgsql"
    SET "search_path" TO ''
    AS $$
begin
  if new.status::text = 'FAILED' then
    if tg_op = 'INSERT' or old.status::text <> 'FAILED' then
      new.failed_at := coalesce(new.failed_at, now());
    end if;
  else
    new.failed_at := null;
  end if;
  return new;
end;
$$;


ALTER FUNCTION "public"."set_job_failed_at"() OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."set_updated_at"() RETURNS "trigger"
    LANGUAGE "plpgsql"
    SET "search_path" TO ''
    AS $$
begin
  new.updated_at := now();
  return new;
end;
$$;


ALTER FUNCTION "public"."set_updated_at"() OWNER TO "postgres";

SET default_tablespace = '';

SET default_table_access_method = "heap";


CREATE TABLE IF NOT EXISTS "public"."application_actions" (
    "id" "uuid" DEFAULT "gen_random_uuid"() NOT NULL,
    "application_id" "uuid" NOT NULL,
    "user_id" "uuid" NOT NULL,
    "title" "text" NOT NULL,
    "due_at" timestamp with time zone NOT NULL,
    "remind_at" timestamp with time zone,
    "completed_at" timestamp with time zone,
    "created_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    "updated_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    CONSTRAINT "application_actions_check" CHECK ((("remind_at" IS NULL) OR ("remind_at" <= "due_at"))),
    CONSTRAINT "application_actions_title_check" CHECK ((("char_length"(TRIM(BOTH FROM "title")) >= 1) AND ("char_length"(TRIM(BOTH FROM "title")) <= 200)))
);


ALTER TABLE "public"."application_actions" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."application_attachments" (
    "id" "uuid" DEFAULT "gen_random_uuid"() NOT NULL,
    "application_id" "uuid" NOT NULL,
    "user_id" "uuid" NOT NULL,
    "file_name" "text" NOT NULL,
    "mime_type" "text" NOT NULL,
    "file_size_bytes" bigint NOT NULL,
    "storage_path" "text" NOT NULL,
    "created_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    CONSTRAINT "application_attachments_check" CHECK (("storage_path" ~~ (("user_id")::"text" || '/%'::"text"))),
    CONSTRAINT "application_attachments_file_name_check" CHECK ((("char_length"("file_name") >= 1) AND ("char_length"("file_name") <= 255))),
    CONSTRAINT "application_attachments_file_size_bytes_check" CHECK ((("file_size_bytes" >= 1) AND ("file_size_bytes" <= 6291456))),
    CONSTRAINT "application_attachments_mime_type_check" CHECK (("mime_type" = ANY (ARRAY['application/pdf'::"text", 'application/vnd.openxmlformats-officedocument.wordprocessingml.document'::"text"])))
);


ALTER TABLE "public"."application_attachments" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."application_events" (
    "id" "uuid" DEFAULT "gen_random_uuid"() NOT NULL,
    "application_id" "uuid" NOT NULL,
    "user_id" "uuid" NOT NULL,
    "event_type" "public"."application_event_type" NOT NULL,
    "event_time" timestamp with time zone NOT NULL,
    "source" "public"."event_source" NOT NULL,
    "confidence" numeric,
    "evidence" "text",
    "provider_message_id" "text",
    "previous_status" "public"."application_status",
    "new_status" "public"."application_status",
    "created_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    CONSTRAINT "application_events_confidence_check" CHECK ((("confidence" >= (0)::numeric) AND ("confidence" <= (1)::numeric)))
);


ALTER TABLE "public"."application_events" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."applications" (
    "id" "uuid" DEFAULT "gen_random_uuid"() NOT NULL,
    "user_id" "uuid" NOT NULL,
    "company" "text" NOT NULL,
    "company_normalized" "text" NOT NULL,
    "position" "text" NOT NULL,
    "position_normalized" "text" NOT NULL,
    "status" "public"."application_status" NOT NULL,
    "source" "public"."application_source" NOT NULL,
    "original_url" "text",
    "original_domain" "text",
    "job_id" "text",
    "applied_at" timestamp with time zone,
    "created_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    "updated_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    "ats_provider" "text",
    "ats_tenant" "text",
    "ats_job_id" "text",
    "identity_key" "text",
    "triage_decision" "text",
    "triage_reason" "text",
    CONSTRAINT "applications_company_check" CHECK ((("char_length"("company") >= 1) AND ("char_length"("company") <= 200))),
    CONSTRAINT "applications_position_check" CHECK ((("char_length"("position") >= 1) AND ("char_length"("position") <= 300))),
    CONSTRAINT "applications_saved_has_no_applied_date" CHECK ((("status" <> 'SAVED'::"public"."application_status") OR ("applied_at" IS NULL))),
    CONSTRAINT "applications_triage_decision_check" CHECK (("triage_decision" = ANY (ARRAY['PURSUE'::"text", 'MAYBE'::"text", 'PASS'::"text"]))),
    CONSTRAINT "applications_triage_reason_check" CHECK ((("triage_reason" IS NULL) OR ("char_length"("triage_reason") <= 500)))
);


ALTER TABLE "public"."applications" OWNER TO "postgres";


COMMENT ON COLUMN "public"."applications"."ats_tenant" IS 'Employer identifier inside the ATS, derived from original_url.';



COMMENT ON COLUMN "public"."applications"."ats_job_id" IS 'Job or requisition ID derived from original_url. Distinct from job_id, which is user or page supplied.';



COMMENT ON COLUMN "public"."applications"."identity_key" IS 'Trigger-derived posting identity. Unique per user when sufficient URL or requisition evidence exists.';



CREATE TABLE IF NOT EXISTS "public"."capture_jobs" (
    "id" "uuid" DEFAULT "gen_random_uuid"() NOT NULL,
    "user_id" "uuid" NOT NULL,
    "application_id" "uuid" NOT NULL,
    "document_id" "uuid" NOT NULL,
    "idempotency_key" "uuid" NOT NULL,
    "status" "public"."capture_status" DEFAULT 'PENDING'::"public"."capture_status" NOT NULL,
    "attempt_count" integer DEFAULT 0 NOT NULL,
    "available_at" timestamp with time zone,
    "last_error" "text",
    "completed_at" timestamp with time zone,
    "created_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    "updated_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    "failed_at" timestamp with time zone,
    "attempt_id" "uuid",
    "lease_expires_at" timestamp with time zone,
    CONSTRAINT "capture_jobs_attempt_count_check" CHECK (("attempt_count" >= 0))
);


ALTER TABLE "public"."capture_jobs" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."capture_storage_deletions" (
    "id" "uuid" DEFAULT "gen_random_uuid"() NOT NULL,
    "document_id" "uuid" NOT NULL,
    "user_id" "uuid" NOT NULL,
    "bucket_id" "text" NOT NULL,
    "storage_path" "text" NOT NULL,
    "available_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    CONSTRAINT "capture_storage_deletions_bucket_id_check" CHECK (("bucket_id" = ANY (ARRAY['temporary-captures'::"text", 'job-descriptions'::"text"])))
);


ALTER TABLE "public"."capture_storage_deletions" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."documents" (
    "id" "uuid" DEFAULT "gen_random_uuid"() NOT NULL,
    "application_id" "uuid" NOT NULL,
    "user_id" "uuid" NOT NULL,
    "document_type" "text" DEFAULT 'JOB_DESCRIPTION'::"text" NOT NULL,
    "storage_path" "text" NOT NULL,
    "temporary_storage_path" "text",
    "original_url" "text",
    "mime_type" "text" DEFAULT 'application/pdf'::"text" NOT NULL,
    "file_size_bytes" bigint,
    "checksum_sha256" "text",
    "capture_status" "public"."capture_status" NOT NULL,
    "captured_at" timestamp with time zone,
    "created_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    CONSTRAINT "documents_document_type_check" CHECK (("document_type" = 'JOB_DESCRIPTION'::"text")),
    CONSTRAINT "documents_file_size_bytes_check" CHECK ((("file_size_bytes" IS NULL) OR ("file_size_bytes" >= 0)))
);


ALTER TABLE "public"."documents" OWNER TO "postgres";


ALTER TABLE ONLY "public"."application_actions"
    ADD CONSTRAINT "application_actions_pkey" PRIMARY KEY ("id");



ALTER TABLE ONLY "public"."application_attachments"
    ADD CONSTRAINT "application_attachments_pkey" PRIMARY KEY ("id");



ALTER TABLE ONLY "public"."application_attachments"
    ADD CONSTRAINT "application_attachments_storage_path_key" UNIQUE ("storage_path");



ALTER TABLE ONLY "public"."application_events"
    ADD CONSTRAINT "application_events_pkey" PRIMARY KEY ("id");



ALTER TABLE ONLY "public"."applications"
    ADD CONSTRAINT "applications_pkey" PRIMARY KEY ("id");



ALTER TABLE ONLY "public"."capture_jobs"
    ADD CONSTRAINT "capture_jobs_document_id_key" UNIQUE ("document_id");



ALTER TABLE ONLY "public"."capture_jobs"
    ADD CONSTRAINT "capture_jobs_pkey" PRIMARY KEY ("id");



ALTER TABLE ONLY "public"."capture_jobs"
    ADD CONSTRAINT "capture_jobs_user_id_idempotency_key_key" UNIQUE ("user_id", "idempotency_key");



ALTER TABLE ONLY "public"."capture_storage_deletions"
    ADD CONSTRAINT "capture_storage_deletions_document_id_bucket_id_storage_pat_key" UNIQUE ("document_id", "bucket_id", "storage_path");



ALTER TABLE ONLY "public"."capture_storage_deletions"
    ADD CONSTRAINT "capture_storage_deletions_pkey" PRIMARY KEY ("id");



ALTER TABLE ONLY "public"."documents"
    ADD CONSTRAINT "documents_pkey" PRIMARY KEY ("id");



ALTER TABLE ONLY "public"."documents"
    ADD CONSTRAINT "documents_storage_path_key" UNIQUE ("storage_path");



CREATE INDEX "application_actions_application_idx" ON "public"."application_actions" USING "btree" ("application_id", "due_at");



CREATE INDEX "application_actions_user_open_idx" ON "public"."application_actions" USING "btree" ("user_id", "due_at") WHERE ("completed_at" IS NULL);



CREATE INDEX "application_attachments_application_idx" ON "public"."application_attachments" USING "btree" ("application_id", "created_at" DESC);



CREATE INDEX "application_events_application_time_idx" ON "public"."application_events" USING "btree" ("application_id", "event_time" DESC);



CREATE INDEX "applications_company_trgm_idx" ON "public"."applications" USING "gin" ("company_normalized" "public"."gin_trgm_ops");



CREATE INDEX "applications_user_ats_idx" ON "public"."applications" USING "btree" ("user_id", "ats_provider", "ats_tenant") WHERE ("ats_tenant" IS NOT NULL);



CREATE UNIQUE INDEX "applications_user_identity_idx" ON "public"."applications" USING "btree" ("user_id", "identity_key") WHERE ("identity_key" IS NOT NULL);



CREATE INDEX "applications_user_posting_url_idx" ON "public"."applications" USING "btree" ("user_id", "public"."normalize_posting_url"("original_url"));



CREATE INDEX "applications_user_status_idx" ON "public"."applications" USING "btree" ("user_id", "status");



CREATE INDEX "capture_jobs_failed_retention_idx" ON "public"."capture_jobs" USING "btree" ("failed_at") WHERE ("status" = 'FAILED'::"public"."capture_status");



CREATE INDEX "capture_jobs_ready_idx" ON "public"."capture_jobs" USING "btree" ("status", "available_at", "created_at") WHERE (("status" = 'PENDING'::"public"."capture_status") AND ("available_at" IS NOT NULL));



CREATE INDEX "capture_storage_deletions_available_idx" ON "public"."capture_storage_deletions" USING "btree" ("available_at", "id");



CREATE INDEX "documents_application_idx" ON "public"."documents" USING "btree" ("application_id");



CREATE OR REPLACE TRIGGER "application_actions_set_updated_at" BEFORE UPDATE ON "public"."application_actions" FOR EACH ROW EXECUTE FUNCTION "public"."set_updated_at"();



CREATE OR REPLACE TRIGGER "applications_normalize_before_write" BEFORE INSERT OR UPDATE OF "company", "position", "original_url", "job_id" ON "public"."applications" FOR EACH ROW EXECUTE FUNCTION "public"."normalize_application_fields"();



CREATE OR REPLACE TRIGGER "applications_record_extension_save" AFTER INSERT ON "public"."applications" FOR EACH ROW WHEN (("new"."source" = 'EXTENSION'::"public"."application_source")) EXECUTE FUNCTION "public"."record_extension_save"();



CREATE OR REPLACE TRIGGER "applications_set_updated_at" BEFORE UPDATE ON "public"."applications" FOR EACH ROW EXECUTE FUNCTION "public"."set_updated_at"();



CREATE OR REPLACE TRIGGER "capture_jobs_set_failed_at" BEFORE INSERT OR UPDATE OF "status" ON "public"."capture_jobs" FOR EACH ROW EXECUTE FUNCTION "public"."set_job_failed_at"();



CREATE OR REPLACE TRIGGER "capture_jobs_set_updated_at" BEFORE UPDATE ON "public"."capture_jobs" FOR EACH ROW EXECUTE FUNCTION "public"."set_updated_at"();



ALTER TABLE ONLY "public"."application_actions"
    ADD CONSTRAINT "application_actions_application_id_fkey" FOREIGN KEY ("application_id") REFERENCES "public"."applications"("id") ON DELETE CASCADE;



ALTER TABLE ONLY "public"."application_actions"
    ADD CONSTRAINT "application_actions_user_id_fkey" FOREIGN KEY ("user_id") REFERENCES "auth"."users"("id") ON DELETE CASCADE;



ALTER TABLE ONLY "public"."application_attachments"
    ADD CONSTRAINT "application_attachments_application_id_fkey" FOREIGN KEY ("application_id") REFERENCES "public"."applications"("id") ON DELETE CASCADE;



ALTER TABLE ONLY "public"."application_attachments"
    ADD CONSTRAINT "application_attachments_user_id_fkey" FOREIGN KEY ("user_id") REFERENCES "auth"."users"("id") ON DELETE CASCADE;



ALTER TABLE ONLY "public"."application_events"
    ADD CONSTRAINT "application_events_application_id_fkey" FOREIGN KEY ("application_id") REFERENCES "public"."applications"("id") ON DELETE CASCADE;



ALTER TABLE ONLY "public"."application_events"
    ADD CONSTRAINT "application_events_user_id_fkey" FOREIGN KEY ("user_id") REFERENCES "auth"."users"("id") ON DELETE CASCADE;



ALTER TABLE ONLY "public"."applications"
    ADD CONSTRAINT "applications_user_id_fkey" FOREIGN KEY ("user_id") REFERENCES "auth"."users"("id") ON DELETE CASCADE;



ALTER TABLE ONLY "public"."capture_jobs"
    ADD CONSTRAINT "capture_jobs_application_id_fkey" FOREIGN KEY ("application_id") REFERENCES "public"."applications"("id") ON DELETE CASCADE;



ALTER TABLE ONLY "public"."capture_jobs"
    ADD CONSTRAINT "capture_jobs_document_id_fkey" FOREIGN KEY ("document_id") REFERENCES "public"."documents"("id") ON DELETE CASCADE;



ALTER TABLE ONLY "public"."capture_jobs"
    ADD CONSTRAINT "capture_jobs_user_id_fkey" FOREIGN KEY ("user_id") REFERENCES "auth"."users"("id") ON DELETE CASCADE;



ALTER TABLE ONLY "public"."documents"
    ADD CONSTRAINT "documents_application_id_fkey" FOREIGN KEY ("application_id") REFERENCES "public"."applications"("id") ON DELETE CASCADE;



ALTER TABLE ONLY "public"."documents"
    ADD CONSTRAINT "documents_user_id_fkey" FOREIGN KEY ("user_id") REFERENCES "auth"."users"("id") ON DELETE CASCADE;



ALTER TABLE "public"."application_actions" ENABLE ROW LEVEL SECURITY;


CREATE POLICY "application_actions_delete_own" ON "public"."application_actions" FOR DELETE TO "authenticated" USING ((( SELECT "auth"."uid"() AS "uid") = "user_id"));



CREATE POLICY "application_actions_insert_own" ON "public"."application_actions" FOR INSERT TO "authenticated" WITH CHECK (((( SELECT "auth"."uid"() AS "uid") = "user_id") AND (EXISTS ( SELECT 1
   FROM "public"."applications"
  WHERE (("applications"."id" = "application_actions"."application_id") AND ("applications"."user_id" = ( SELECT "auth"."uid"() AS "uid")))))));



CREATE POLICY "application_actions_select_own" ON "public"."application_actions" FOR SELECT TO "authenticated" USING ((( SELECT "auth"."uid"() AS "uid") = "user_id"));



CREATE POLICY "application_actions_update_own" ON "public"."application_actions" FOR UPDATE TO "authenticated" USING ((( SELECT "auth"."uid"() AS "uid") = "user_id")) WITH CHECK (((( SELECT "auth"."uid"() AS "uid") = "user_id") AND (EXISTS ( SELECT 1
   FROM "public"."applications"
  WHERE (("applications"."id" = "application_actions"."application_id") AND ("applications"."user_id" = ( SELECT "auth"."uid"() AS "uid")))))));



ALTER TABLE "public"."application_attachments" ENABLE ROW LEVEL SECURITY;


CREATE POLICY "application_attachments_delete_own" ON "public"."application_attachments" FOR DELETE TO "authenticated" USING ((( SELECT "auth"."uid"() AS "uid") = "user_id"));



CREATE POLICY "application_attachments_insert_own" ON "public"."application_attachments" FOR INSERT TO "authenticated" WITH CHECK (((( SELECT "auth"."uid"() AS "uid") = "user_id") AND (EXISTS ( SELECT 1
   FROM "public"."applications"
  WHERE (("applications"."id" = "application_attachments"."application_id") AND ("applications"."user_id" = ( SELECT "auth"."uid"() AS "uid")))))));



CREATE POLICY "application_attachments_select_own" ON "public"."application_attachments" FOR SELECT TO "authenticated" USING ((( SELECT "auth"."uid"() AS "uid") = "user_id"));



ALTER TABLE "public"."application_events" ENABLE ROW LEVEL SECURITY;


CREATE POLICY "application_events_insert_own" ON "public"."application_events" FOR INSERT TO "authenticated" WITH CHECK (((( SELECT "auth"."uid"() AS "uid") = "user_id") AND (EXISTS ( SELECT 1
   FROM "public"."applications"
  WHERE (("applications"."id" = "application_events"."application_id") AND ("applications"."user_id" = ( SELECT "auth"."uid"() AS "uid")))))));



CREATE POLICY "application_events_select_own" ON "public"."application_events" FOR SELECT TO "authenticated" USING ((( SELECT "auth"."uid"() AS "uid") = "user_id"));



ALTER TABLE "public"."applications" ENABLE ROW LEVEL SECURITY;


CREATE POLICY "applications_delete_own" ON "public"."applications" FOR DELETE TO "authenticated" USING ((( SELECT "auth"."uid"() AS "uid") = "user_id"));



CREATE POLICY "applications_insert_own" ON "public"."applications" FOR INSERT TO "authenticated" WITH CHECK ((( SELECT "auth"."uid"() AS "uid") = "user_id"));



CREATE POLICY "applications_select_own" ON "public"."applications" FOR SELECT TO "authenticated" USING ((( SELECT "auth"."uid"() AS "uid") = "user_id"));



CREATE POLICY "applications_update_own" ON "public"."applications" FOR UPDATE TO "authenticated" USING ((( SELECT "auth"."uid"() AS "uid") = "user_id")) WITH CHECK ((( SELECT "auth"."uid"() AS "uid") = "user_id"));



ALTER TABLE "public"."capture_jobs" ENABLE ROW LEVEL SECURITY;


CREATE POLICY "capture_jobs_select_own" ON "public"."capture_jobs" FOR SELECT TO "authenticated" USING ((( SELECT "auth"."uid"() AS "uid") = "user_id"));



ALTER TABLE "public"."capture_storage_deletions" ENABLE ROW LEVEL SECURITY;


ALTER TABLE "public"."documents" ENABLE ROW LEVEL SECURITY;


CREATE POLICY "documents_select_own" ON "public"."documents" FOR SELECT TO "authenticated" USING ((( SELECT "auth"."uid"() AS "uid") = "user_id"));





ALTER PUBLICATION "supabase_realtime" OWNER TO "postgres";


GRANT USAGE ON SCHEMA "public" TO "postgres";
GRANT USAGE ON SCHEMA "public" TO "anon";
GRANT USAGE ON SCHEMA "public" TO "authenticated";
GRANT USAGE ON SCHEMA "public" TO "service_role";



GRANT ALL ON TYPE "public"."application_event_type" TO "authenticated";



GRANT ALL ON TYPE "public"."application_source" TO "authenticated";



GRANT ALL ON TYPE "public"."application_status" TO "authenticated";



GRANT ALL ON TYPE "public"."capture_status" TO "authenticated";



GRANT ALL ON TYPE "public"."event_source" TO "authenticated";



GRANT ALL ON FUNCTION "public"."gtrgm_in"("cstring") TO "postgres";
GRANT ALL ON FUNCTION "public"."gtrgm_in"("cstring") TO "anon";
GRANT ALL ON FUNCTION "public"."gtrgm_in"("cstring") TO "authenticated";
GRANT ALL ON FUNCTION "public"."gtrgm_in"("cstring") TO "service_role";



GRANT ALL ON FUNCTION "public"."gtrgm_out"("public"."gtrgm") TO "postgres";
GRANT ALL ON FUNCTION "public"."gtrgm_out"("public"."gtrgm") TO "anon";
GRANT ALL ON FUNCTION "public"."gtrgm_out"("public"."gtrgm") TO "authenticated";
GRANT ALL ON FUNCTION "public"."gtrgm_out"("public"."gtrgm") TO "service_role";






















































































































































REVOKE ALL ON FUNCTION "public"."_capture_attempt_storage_path"("p_user_id" "uuid", "p_document_id" "uuid", "p_attempt_id" "uuid") FROM PUBLIC;



REVOKE ALL ON FUNCTION "public"."_merge_application_records"("p_keep_application_id" "uuid", "p_merge_application_id" "uuid", "p_user_id" "uuid") FROM PUBLIC;



REVOKE ALL ON FUNCTION "public"."claim_capture_attempt"() FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."claim_capture_attempt"() TO "service_role";



REVOKE ALL ON FUNCTION "public"."complete_capture_attempt"("p_job_id" "uuid", "p_attempt_id" "uuid", "p_file_size_bytes" bigint, "p_checksum_sha256" "text") FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."complete_capture_attempt"("p_job_id" "uuid", "p_attempt_id" "uuid", "p_file_size_bytes" bigint, "p_checksum_sha256" "text") TO "service_role";



REVOKE ALL ON FUNCTION "public"."create_capture_session"("p_company" "text", "p_position" "text", "p_original_url" "text", "p_captured_at" timestamp with time zone, "p_idempotency_key" "uuid", "p_job_id" "text") FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."create_capture_session"("p_company" "text", "p_position" "text", "p_original_url" "text", "p_captured_at" timestamp with time zone, "p_idempotency_key" "uuid", "p_job_id" "text") TO "authenticated";



REVOKE ALL ON FUNCTION "public"."expire_abandoned_capture_uploads"() FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."expire_abandoned_capture_uploads"() TO "service_role";



REVOKE ALL ON FUNCTION "public"."fail_capture_attempt"("p_job_id" "uuid", "p_attempt_id" "uuid", "p_error" "text", "p_retryable" boolean) FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."fail_capture_attempt"("p_job_id" "uuid", "p_attempt_id" "uuid", "p_error" "text", "p_retryable" boolean) TO "service_role";



REVOKE ALL ON FUNCTION "public"."fail_capture_upload"("p_job_id" "uuid", "p_error" "text") FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."fail_capture_upload"("p_job_id" "uuid", "p_error" "text") TO "authenticated";



REVOKE ALL ON FUNCTION "public"."finalize_capture_upload"("p_job_id" "uuid") FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."finalize_capture_upload"("p_job_id" "uuid") TO "authenticated";



REVOKE ALL ON FUNCTION "public"."find_existing_application"("p_original_url" "text", "p_company" "text", "p_job_id" "text") FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."find_existing_application"("p_original_url" "text", "p_company" "text", "p_job_id" "text") TO "authenticated";



REVOKE ALL ON FUNCTION "public"."find_matching_application"("p_user_id" "uuid", "p_original_url" "text", "p_company" "text", "p_job_id" "text") FROM PUBLIC;



GRANT ALL ON FUNCTION "public"."gin_extract_query_trgm"("text", "internal", smallint, "internal", "internal", "internal", "internal") TO "postgres";
GRANT ALL ON FUNCTION "public"."gin_extract_query_trgm"("text", "internal", smallint, "internal", "internal", "internal", "internal") TO "anon";
GRANT ALL ON FUNCTION "public"."gin_extract_query_trgm"("text", "internal", smallint, "internal", "internal", "internal", "internal") TO "authenticated";
GRANT ALL ON FUNCTION "public"."gin_extract_query_trgm"("text", "internal", smallint, "internal", "internal", "internal", "internal") TO "service_role";



GRANT ALL ON FUNCTION "public"."gin_extract_value_trgm"("text", "internal") TO "postgres";
GRANT ALL ON FUNCTION "public"."gin_extract_value_trgm"("text", "internal") TO "anon";
GRANT ALL ON FUNCTION "public"."gin_extract_value_trgm"("text", "internal") TO "authenticated";
GRANT ALL ON FUNCTION "public"."gin_extract_value_trgm"("text", "internal") TO "service_role";



GRANT ALL ON FUNCTION "public"."gin_trgm_consistent"("internal", smallint, "text", integer, "internal", "internal", "internal", "internal") TO "postgres";
GRANT ALL ON FUNCTION "public"."gin_trgm_consistent"("internal", smallint, "text", integer, "internal", "internal", "internal", "internal") TO "anon";
GRANT ALL ON FUNCTION "public"."gin_trgm_consistent"("internal", smallint, "text", integer, "internal", "internal", "internal", "internal") TO "authenticated";
GRANT ALL ON FUNCTION "public"."gin_trgm_consistent"("internal", smallint, "text", integer, "internal", "internal", "internal", "internal") TO "service_role";



GRANT ALL ON FUNCTION "public"."gin_trgm_triconsistent"("internal", smallint, "text", integer, "internal", "internal", "internal") TO "postgres";
GRANT ALL ON FUNCTION "public"."gin_trgm_triconsistent"("internal", smallint, "text", integer, "internal", "internal", "internal") TO "anon";
GRANT ALL ON FUNCTION "public"."gin_trgm_triconsistent"("internal", smallint, "text", integer, "internal", "internal", "internal") TO "authenticated";
GRANT ALL ON FUNCTION "public"."gin_trgm_triconsistent"("internal", smallint, "text", integer, "internal", "internal", "internal") TO "service_role";



GRANT ALL ON FUNCTION "public"."gtrgm_compress"("internal") TO "postgres";
GRANT ALL ON FUNCTION "public"."gtrgm_compress"("internal") TO "anon";
GRANT ALL ON FUNCTION "public"."gtrgm_compress"("internal") TO "authenticated";
GRANT ALL ON FUNCTION "public"."gtrgm_compress"("internal") TO "service_role";



GRANT ALL ON FUNCTION "public"."gtrgm_consistent"("internal", "text", smallint, "oid", "internal") TO "postgres";
GRANT ALL ON FUNCTION "public"."gtrgm_consistent"("internal", "text", smallint, "oid", "internal") TO "anon";
GRANT ALL ON FUNCTION "public"."gtrgm_consistent"("internal", "text", smallint, "oid", "internal") TO "authenticated";
GRANT ALL ON FUNCTION "public"."gtrgm_consistent"("internal", "text", smallint, "oid", "internal") TO "service_role";



GRANT ALL ON FUNCTION "public"."gtrgm_decompress"("internal") TO "postgres";
GRANT ALL ON FUNCTION "public"."gtrgm_decompress"("internal") TO "anon";
GRANT ALL ON FUNCTION "public"."gtrgm_decompress"("internal") TO "authenticated";
GRANT ALL ON FUNCTION "public"."gtrgm_decompress"("internal") TO "service_role";



GRANT ALL ON FUNCTION "public"."gtrgm_distance"("internal", "text", smallint, "oid", "internal") TO "postgres";
GRANT ALL ON FUNCTION "public"."gtrgm_distance"("internal", "text", smallint, "oid", "internal") TO "anon";
GRANT ALL ON FUNCTION "public"."gtrgm_distance"("internal", "text", smallint, "oid", "internal") TO "authenticated";
GRANT ALL ON FUNCTION "public"."gtrgm_distance"("internal", "text", smallint, "oid", "internal") TO "service_role";



GRANT ALL ON FUNCTION "public"."gtrgm_options"("internal") TO "postgres";
GRANT ALL ON FUNCTION "public"."gtrgm_options"("internal") TO "anon";
GRANT ALL ON FUNCTION "public"."gtrgm_options"("internal") TO "authenticated";
GRANT ALL ON FUNCTION "public"."gtrgm_options"("internal") TO "service_role";



GRANT ALL ON FUNCTION "public"."gtrgm_penalty"("internal", "internal", "internal") TO "postgres";
GRANT ALL ON FUNCTION "public"."gtrgm_penalty"("internal", "internal", "internal") TO "anon";
GRANT ALL ON FUNCTION "public"."gtrgm_penalty"("internal", "internal", "internal") TO "authenticated";
GRANT ALL ON FUNCTION "public"."gtrgm_penalty"("internal", "internal", "internal") TO "service_role";



GRANT ALL ON FUNCTION "public"."gtrgm_picksplit"("internal", "internal") TO "postgres";
GRANT ALL ON FUNCTION "public"."gtrgm_picksplit"("internal", "internal") TO "anon";
GRANT ALL ON FUNCTION "public"."gtrgm_picksplit"("internal", "internal") TO "authenticated";
GRANT ALL ON FUNCTION "public"."gtrgm_picksplit"("internal", "internal") TO "service_role";



GRANT ALL ON FUNCTION "public"."gtrgm_same"("public"."gtrgm", "public"."gtrgm", "internal") TO "postgres";
GRANT ALL ON FUNCTION "public"."gtrgm_same"("public"."gtrgm", "public"."gtrgm", "internal") TO "anon";
GRANT ALL ON FUNCTION "public"."gtrgm_same"("public"."gtrgm", "public"."gtrgm", "internal") TO "authenticated";
GRANT ALL ON FUNCTION "public"."gtrgm_same"("public"."gtrgm", "public"."gtrgm", "internal") TO "service_role";



GRANT ALL ON FUNCTION "public"."gtrgm_union"("internal", "internal") TO "postgres";
GRANT ALL ON FUNCTION "public"."gtrgm_union"("internal", "internal") TO "anon";
GRANT ALL ON FUNCTION "public"."gtrgm_union"("internal", "internal") TO "authenticated";
GRANT ALL ON FUNCTION "public"."gtrgm_union"("internal", "internal") TO "service_role";



REVOKE ALL ON FUNCTION "public"."mark_application_applied"("p_application_id" "uuid") FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."mark_application_applied"("p_application_id" "uuid") TO "authenticated";



REVOKE ALL ON FUNCTION "public"."merge_duplicate_applications"("p_keep_application_id" "uuid", "p_merge_application_id" "uuid") FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."merge_duplicate_applications"("p_keep_application_id" "uuid", "p_merge_application_id" "uuid") TO "authenticated";



REVOKE ALL ON FUNCTION "public"."purge_expired_operational_data"("p_failed_metadata_retention_days" integer) FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."purge_expired_operational_data"("p_failed_metadata_retention_days" integer) TO "service_role";



REVOKE ALL ON FUNCTION "public"."queue_abandoned_capture_outputs"() FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."queue_abandoned_capture_outputs"() TO "service_role";



REVOKE ALL ON FUNCTION "public"."queue_expired_capture_payloads"("p_failed_before" timestamp with time zone) FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."queue_expired_capture_payloads"("p_failed_before" timestamp with time zone) TO "service_role";



REVOKE ALL ON FUNCTION "public"."record_extension_save"() FROM PUBLIC;



REVOKE ALL ON FUNCTION "public"."retry_capture_upload"("p_job_id" "uuid") FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."retry_capture_upload"("p_job_id" "uuid") TO "authenticated";



REVOKE ALL ON FUNCTION "public"."retry_failed_capture"("p_document_id" "uuid") FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."retry_failed_capture"("p_document_id" "uuid") TO "authenticated";



REVOKE ALL ON FUNCTION "public"."set_job_failed_at"() FROM PUBLIC;



GRANT ALL ON FUNCTION "public"."set_limit"(real) TO "postgres";
GRANT ALL ON FUNCTION "public"."set_limit"(real) TO "anon";
GRANT ALL ON FUNCTION "public"."set_limit"(real) TO "authenticated";
GRANT ALL ON FUNCTION "public"."set_limit"(real) TO "service_role";



GRANT ALL ON FUNCTION "public"."show_limit"() TO "postgres";
GRANT ALL ON FUNCTION "public"."show_limit"() TO "anon";
GRANT ALL ON FUNCTION "public"."show_limit"() TO "authenticated";
GRANT ALL ON FUNCTION "public"."show_limit"() TO "service_role";



GRANT ALL ON FUNCTION "public"."show_trgm"("text") TO "postgres";
GRANT ALL ON FUNCTION "public"."show_trgm"("text") TO "anon";
GRANT ALL ON FUNCTION "public"."show_trgm"("text") TO "authenticated";
GRANT ALL ON FUNCTION "public"."show_trgm"("text") TO "service_role";



GRANT ALL ON FUNCTION "public"."similarity"("text", "text") TO "postgres";
GRANT ALL ON FUNCTION "public"."similarity"("text", "text") TO "anon";
GRANT ALL ON FUNCTION "public"."similarity"("text", "text") TO "authenticated";
GRANT ALL ON FUNCTION "public"."similarity"("text", "text") TO "service_role";



GRANT ALL ON FUNCTION "public"."similarity_dist"("text", "text") TO "postgres";
GRANT ALL ON FUNCTION "public"."similarity_dist"("text", "text") TO "anon";
GRANT ALL ON FUNCTION "public"."similarity_dist"("text", "text") TO "authenticated";
GRANT ALL ON FUNCTION "public"."similarity_dist"("text", "text") TO "service_role";



GRANT ALL ON FUNCTION "public"."similarity_op"("text", "text") TO "postgres";
GRANT ALL ON FUNCTION "public"."similarity_op"("text", "text") TO "anon";
GRANT ALL ON FUNCTION "public"."similarity_op"("text", "text") TO "authenticated";
GRANT ALL ON FUNCTION "public"."similarity_op"("text", "text") TO "service_role";



GRANT ALL ON FUNCTION "public"."strict_word_similarity"("text", "text") TO "postgres";
GRANT ALL ON FUNCTION "public"."strict_word_similarity"("text", "text") TO "anon";
GRANT ALL ON FUNCTION "public"."strict_word_similarity"("text", "text") TO "authenticated";
GRANT ALL ON FUNCTION "public"."strict_word_similarity"("text", "text") TO "service_role";



GRANT ALL ON FUNCTION "public"."strict_word_similarity_commutator_op"("text", "text") TO "postgres";
GRANT ALL ON FUNCTION "public"."strict_word_similarity_commutator_op"("text", "text") TO "anon";
GRANT ALL ON FUNCTION "public"."strict_word_similarity_commutator_op"("text", "text") TO "authenticated";
GRANT ALL ON FUNCTION "public"."strict_word_similarity_commutator_op"("text", "text") TO "service_role";



GRANT ALL ON FUNCTION "public"."strict_word_similarity_dist_commutator_op"("text", "text") TO "postgres";
GRANT ALL ON FUNCTION "public"."strict_word_similarity_dist_commutator_op"("text", "text") TO "anon";
GRANT ALL ON FUNCTION "public"."strict_word_similarity_dist_commutator_op"("text", "text") TO "authenticated";
GRANT ALL ON FUNCTION "public"."strict_word_similarity_dist_commutator_op"("text", "text") TO "service_role";



GRANT ALL ON FUNCTION "public"."strict_word_similarity_dist_op"("text", "text") TO "postgres";
GRANT ALL ON FUNCTION "public"."strict_word_similarity_dist_op"("text", "text") TO "anon";
GRANT ALL ON FUNCTION "public"."strict_word_similarity_dist_op"("text", "text") TO "authenticated";
GRANT ALL ON FUNCTION "public"."strict_word_similarity_dist_op"("text", "text") TO "service_role";



GRANT ALL ON FUNCTION "public"."strict_word_similarity_op"("text", "text") TO "postgres";
GRANT ALL ON FUNCTION "public"."strict_word_similarity_op"("text", "text") TO "anon";
GRANT ALL ON FUNCTION "public"."strict_word_similarity_op"("text", "text") TO "authenticated";
GRANT ALL ON FUNCTION "public"."strict_word_similarity_op"("text", "text") TO "service_role";



GRANT ALL ON FUNCTION "public"."word_similarity"("text", "text") TO "postgres";
GRANT ALL ON FUNCTION "public"."word_similarity"("text", "text") TO "anon";
GRANT ALL ON FUNCTION "public"."word_similarity"("text", "text") TO "authenticated";
GRANT ALL ON FUNCTION "public"."word_similarity"("text", "text") TO "service_role";



GRANT ALL ON FUNCTION "public"."word_similarity_commutator_op"("text", "text") TO "postgres";
GRANT ALL ON FUNCTION "public"."word_similarity_commutator_op"("text", "text") TO "anon";
GRANT ALL ON FUNCTION "public"."word_similarity_commutator_op"("text", "text") TO "authenticated";
GRANT ALL ON FUNCTION "public"."word_similarity_commutator_op"("text", "text") TO "service_role";



GRANT ALL ON FUNCTION "public"."word_similarity_dist_commutator_op"("text", "text") TO "postgres";
GRANT ALL ON FUNCTION "public"."word_similarity_dist_commutator_op"("text", "text") TO "anon";
GRANT ALL ON FUNCTION "public"."word_similarity_dist_commutator_op"("text", "text") TO "authenticated";
GRANT ALL ON FUNCTION "public"."word_similarity_dist_commutator_op"("text", "text") TO "service_role";



GRANT ALL ON FUNCTION "public"."word_similarity_dist_op"("text", "text") TO "postgres";
GRANT ALL ON FUNCTION "public"."word_similarity_dist_op"("text", "text") TO "anon";
GRANT ALL ON FUNCTION "public"."word_similarity_dist_op"("text", "text") TO "authenticated";
GRANT ALL ON FUNCTION "public"."word_similarity_dist_op"("text", "text") TO "service_role";



GRANT ALL ON FUNCTION "public"."word_similarity_op"("text", "text") TO "postgres";
GRANT ALL ON FUNCTION "public"."word_similarity_op"("text", "text") TO "anon";
GRANT ALL ON FUNCTION "public"."word_similarity_op"("text", "text") TO "authenticated";
GRANT ALL ON FUNCTION "public"."word_similarity_op"("text", "text") TO "service_role";


















GRANT REFERENCES,TRIGGER,TRUNCATE,MAINTAIN ON TABLE "public"."application_actions" TO "service_role";
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE "public"."application_actions" TO "authenticated";



GRANT REFERENCES,TRIGGER,TRUNCATE,MAINTAIN ON TABLE "public"."application_attachments" TO "service_role";
GRANT SELECT,INSERT,DELETE ON TABLE "public"."application_attachments" TO "authenticated";



GRANT REFERENCES,TRIGGER,TRUNCATE,MAINTAIN ON TABLE "public"."application_events" TO "service_role";
GRANT SELECT,INSERT ON TABLE "public"."application_events" TO "authenticated";



GRANT SELECT,REFERENCES,TRIGGER,TRUNCATE,MAINTAIN ON TABLE "public"."applications" TO "service_role";
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE "public"."applications" TO "authenticated";



GRANT SELECT,INSERT,REFERENCES,TRIGGER,TRUNCATE,MAINTAIN ON TABLE "public"."capture_jobs" TO "service_role";
GRANT SELECT ON TABLE "public"."capture_jobs" TO "authenticated";



GRANT SELECT,REFERENCES,DELETE,TRIGGER,TRUNCATE,MAINTAIN,UPDATE ON TABLE "public"."capture_storage_deletions" TO "service_role";



GRANT SELECT,REFERENCES,TRIGGER,TRUNCATE,MAINTAIN,UPDATE ON TABLE "public"."documents" TO "service_role";
GRANT SELECT ON TABLE "public"."documents" TO "authenticated";









ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT ALL ON SEQUENCES TO "postgres";
ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT UPDATE ON SEQUENCES TO "anon";
ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT UPDATE ON SEQUENCES TO "authenticated";
ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT UPDATE ON SEQUENCES TO "service_role";






ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT ALL ON FUNCTIONS TO "postgres";






ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT ALL ON TABLES TO "postgres";
ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT REFERENCES,TRIGGER,TRUNCATE,MAINTAIN ON TABLES TO "service_role";

-- ---------------------------------------------------------------------------
-- Client table privileges
--
-- `supabase db dump` writes only GRANT statements, so on a fresh database the
-- tables above would keep Supabase's default grants, which include
-- table-level operations such as TRUNCATE. Row-level security only controls
-- operations that access rows, so take those away and grant only what the
-- app needs.
-- ---------------------------------------------------------------------------

revoke all privileges on table
  public.applications,
  public.application_events,
  public.documents,
  public.capture_jobs,
  public.application_actions,
  public.application_attachments,
  public.capture_storage_deletions
from public, anon, authenticated;

grant select, insert, update, delete on table
  public.applications, public.application_actions to authenticated;
grant select, insert on table public.application_events to authenticated;
grant select, insert, delete on table public.application_attachments to authenticated;
grant select on table public.documents, public.capture_jobs to authenticated;

-- Require explicit access for future tables created by the migration role.
alter default privileges in schema public
  revoke all privileges on tables from public, anon, authenticated;

-- ---------------------------------------------------------------------------
-- Storage
--
-- `supabase db dump` leaves out the storage schema, so its buckets and the
-- policies on storage.objects are written out here. Every object lives under
-- a folder named after its owner's user ID.
-- ---------------------------------------------------------------------------

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values
  ('temporary-captures', 'temporary-captures', false, 26214400,
    array['application/octet-stream', 'multipart/related', 'message/rfc822']),
  ('job-descriptions', 'job-descriptions', false, 26214400,
    array['application/pdf']),
  ('application-attachments', 'application-attachments', false, 6291456,
    array['application/pdf', 'application/vnd.openxmlformats-officedocument.wordprocessingml.document'])
on conflict (id) do update set
  public = excluded.public,
  file_size_limit = excluded.file_size_limit,
  allowed_mime_types = excluded.allowed_mime_types;

CREATE POLICY application_attachments_storage_delete_own ON storage.objects FOR DELETE TO authenticated USING (((bucket_id = 'application-attachments'::text) AND ((storage.foldername(name))[1] = (( SELECT auth.uid() AS uid))::text)));

CREATE POLICY application_attachments_storage_insert_own ON storage.objects FOR INSERT TO authenticated WITH CHECK (((bucket_id = 'application-attachments'::text) AND ((storage.foldername(name))[1] = (( SELECT auth.uid() AS uid))::text)));

CREATE POLICY application_attachments_storage_select_own ON storage.objects FOR SELECT TO authenticated USING (((bucket_id = 'application-attachments'::text) AND ((storage.foldername(name))[1] = (( SELECT auth.uid() AS uid))::text)));

CREATE POLICY job_descriptions_delete_own ON storage.objects FOR DELETE TO authenticated USING (((bucket_id = 'job-descriptions'::text) AND ((storage.foldername(name))[1] = (( SELECT auth.uid() AS uid))::text)));

CREATE POLICY job_descriptions_select_own ON storage.objects FOR SELECT TO authenticated USING (((bucket_id = 'job-descriptions'::text) AND ((storage.foldername(name))[1] = (( SELECT auth.uid() AS uid))::text)));

CREATE POLICY temporary_captures_delete_own ON storage.objects FOR DELETE TO authenticated USING (((bucket_id = 'temporary-captures'::text) AND ((storage.foldername(name))[1] = (( SELECT auth.uid() AS uid))::text)));

CREATE POLICY temporary_captures_insert_own ON storage.objects FOR INSERT TO authenticated WITH CHECK (((bucket_id = 'temporary-captures'::text) AND ((storage.foldername(name))[1] = (( SELECT auth.uid() AS uid))::text)));

CREATE POLICY temporary_captures_select_own ON storage.objects FOR SELECT TO authenticated USING (((bucket_id = 'temporary-captures'::text) AND ((storage.foldername(name))[1] = (( SELECT auth.uid() AS uid))::text)));
