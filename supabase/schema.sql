-- Forum Manager baseline schema.
-- Run once against a new, empty Supabase project, after replacing any of these
-- placeholders that appear (INSTALL.md walks the install assistant through it):
--   __FORUM_NAME__       the forum's full name, for example The Night Owls Forum
--   __TIME_ZONE__        the forum's IANA time zone, for example Europe/Lisbon
--   __DUES_PER_FORUM__   dues per forum meeting, a whole number in the forum's currency
--
-- Schema only. It contains no rows from any forum: no members, meetings,
-- messages, kitty lines, signatures or files. Storage buckets and their
-- access rules are included at the end because they are configuration.

-- Extensions the schema uses. Supabase keeps them in the extensions schema.
create extension if not exists pgcrypto with schema extensions;
create extension if not exists "uuid-ossp" with schema extensions;
create extension if not exists vector with schema extensions;


-- Dumped from production after migration 0041_agenda_comment.sql
--
-- PostgreSQL database dump
--


-- Dumped from database version 17.6
-- Dumped by pg_dump version 17.11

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

--
-- Name: public; Type: SCHEMA; Schema: -; Owner: -
--



--
-- Name: SCHEMA public; Type: COMMENT; Schema: -; Owner: -
--



--
-- Name: admin_preview(uuid); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.admin_preview(member uuid) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'public', 'pg_temp'
    AS $$
declare
  founding boolean;
  active boolean;
begin
  if not public.is_forum_admin() then
    raise exception 'only admins can preview members' using errcode = '42501';
  end if;
  select p.is_founding into founding from public.profiles p where p.id = member;
  active := public.member_is_active(member);
  return jsonb_build_object(
    'active', active,
    'meetings', coalesce((
      select jsonb_agg(jsonb_build_object('id', m.id, 'held_on', m.held_on, 'status', m.status) order by m.held_on)
      from public.meetings m where public.member_can_see_date(member, m.held_on)
    ), '[]'::jsonb),
    'library', coalesce((
      select jsonb_agg(l.slug order by l.sort, l.slug)
      from public.library_docs l
      where active and (l.audience = 'all' or (l.audience = 'founding' and coalesce(founding, false)))
    ), '[]'::jsonb),
    'seasons', coalesce((
      select jsonb_agg(s.id order by s.starts_on)
      from public.seasons s where public.member_can_see_season(member, s.id)
    ), '[]'::jsonb)
  );
end;
$$;


--
-- Name: agenda_parts(text, date); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.agenda_parts(md text, held_on date) RETURNS TABLE(part integer, visible_from date, body text)
    LANGUAGE plpgsql IMMUTABLE
    SET search_path TO 'public', 'pg_temp'
    AS $_$
declare
  founding_only constant date := date '0001-01-01';
  ln text;
  tr text;
  t text;
  m text[];
  state text := 'pre'; -- pre | parking | learnings | stopped | post
  grp date;            -- the current topic group's date
  v date;              -- this line's visible_from
  buf text[] := '{}';
  buf_v date;
  n int := 0;
  mon int;
  y int;
  d int;
  last_day int;
begin
  foreach ln in array string_to_array(coalesce(md, ''), E'\n') loop
    if state in ('pre', 'post') then
      if ln ~* '^##\s+parking lot' then
        state := 'parking';
        grp := founding_only; -- topics before the first group heading have no date
      end if;
      v := null;
    elsif ln ~* '^#{1,2}\s' and ln !~* '^#{1,2}\s+learnings' then
      -- the next section; it may be another Parking Lot
      state := case when ln ~* '^##\s+parking lot' then 'parking' else 'post' end;
      grp := founding_only;
      v := null;
    elsif state = 'stopped' then
      v := founding_only;
    else
      tr := btrim(ln, E' \t\r');
      t := btrim(regexp_replace(replace(ln, '**', ''), '^\s*(--|[-*+])\s*(\[[ xX]\]\s*)?', ''), E' \t\r');
      if tr ~* '^#\s*learnings' then
        state := 'learnings';
        v := null;
      elsif tr ~ '^#\s' then
        state := 'stopped'; -- parseParking stops reading here
        v := founding_only;
      elsif t = '' or t ~* '^(the radar|important\s*\|\s*urgent)$' then
        v := case when state = 'learnings' then null else grp end;
      elsif t ~* '^#?\s*learnings:?$' then
        state := 'learnings';
        v := null;
      elsif state = 'learnings' then
        v := null;
      else
        m := regexp_match(t, '^([A-Za-z]{3,9})\.?\s+(\d{1,2})(st|nd|rd|th)?:?$');
        mon := case lower(left(coalesce(m[1], ''), 3))
          when 'jan' then 1 when 'feb' then 2 when 'mar' then 3 when 'apr' then 4
          when 'may' then 5 when 'jun' then 6 when 'jul' then 7 when 'aug' then 8
          when 'sep' then 9 when 'oct' then 10 when 'nov' then 11 when 'dec' then 12
        end;
        if mon is not null then
          -- "Nov 25" in an agenda held in February is last November
          y := extract(year from held_on)::int - case when mon > extract(month from held_on)::int then 1 else 0 end;
          last_day := extract(day from (make_date(y, mon, 1) + interval '1 month - 1 day'))::int;
          d := least(greatest(m[2]::int, 1), last_day);
          grp := make_date(y, mon, d);
        elsif t ~ '^[A-Z][[:alpha:].''’]*(\s[A-Z][[:alpha:].''’]*)?$' and ln ~ '^\s*\*\*' then
          grp := founding_only; -- a person-grouped Parking Lot (early agendas)
        end if;
        v := grp;
      end if;
    end if;

    if cardinality(buf) > 0 and v is distinct from buf_v then
      n := n + 1;
      part := n; visible_from := buf_v; body := array_to_string(buf, E'\n');
      return next;
      buf := '{}';
    end if;
    buf := buf || ln;
    buf_v := v;
  end loop;
  if cardinality(buf) > 0 then
    n := n + 1;
    part := n; visible_from := buf_v; body := array_to_string(buf, E'\n');
    return next;
  end if;
end;
$_$;


--
-- Name: book_checkin_fine(uuid, uuid, date, date, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.book_checkin_fine(p_season uuid, p_user uuid, p_period_start date, p_period_end date, p_note text) RETURNS uuid
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public', 'pg_temp'
    AS $$
declare
  s public.seasons;
  fine bigint;
  booker uuid;
  entry uuid;
begin
  select * into s from public.seasons where id = p_season;
  fine := s.missed_checkin_fine;
  if fine is null or coalesce(s.scoring, '') not in ('goals', 'both') then
    raise exception 'season % has no check-in fine', p_season;
  end if;
  if p_period_start < s.starts_on or p_period_end > s.ends_on or p_period_end >= public.forum_today() then
    raise exception 'period % to % is not a finished period of the season', p_period_start, p_period_end;
  end if;

  insert into public.contest_fines (season_id, user_id, period_start, amount)
  values (p_season, p_user, p_period_start, fine)
  on conflict do nothing;
  if not found then
    return null;
  end if;

  -- the line is recorded by the treasurer, else the first admin, else the member
  select coalesce(
    (select treasurer_id from public.kitty_settings where id),
    (select id from public.profiles where is_admin order by created_at limit 1),
    p_user
  ) into booker;

  insert into public.kitty_entries (entry_on, direction, amount_vnd, category, member_id, note, created_by)
  values (p_period_end, 'in', fine, 'penalty', p_user, left(p_note, 500), booker)
  returning id into entry;

  update public.contest_fines set kitty_entry_id = entry
   where season_id = p_season and user_id = p_user and period_start = p_period_start;
  return entry;
end;
$$;


--
-- Name: can_check_in(uuid, date); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.can_check_in(g uuid, d date) RETURNS boolean
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public', 'pg_temp'
    AS $$
  select public.is_active_member()
     and d = public.forum_today()
     and exists (
       select 1
         from public.goals x
         join public.seasons s on s.id = x.season_id
        where x.id = g
          and x.user_id = auth.uid()
          and public.can_see_season(x.season_id)
          and d between s.starts_on and s.ends_on
     );
$$;


--
-- Name: can_see_date(date); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.can_see_date(d date) RETURNS boolean
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public', 'pg_temp'
    AS $$
  select coalesce(auth.role() = 'service_role', false)
      or public.member_can_see_date(auth.uid(), d);
$$;


--
-- Name: can_see_gallery_object(text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.can_see_gallery_object(object_name text) RETURNS boolean
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public', 'pg_temp'
    AS $$
  select public.is_active_member() and exists (
    select 1 from public.gallery_photos p
    where p.id = public.gallery_object_photo(object_name)
  );
$$;


--
-- Name: can_see_meeting_object(text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.can_see_meeting_object(object_name text) RETURNS boolean
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'public', 'pg_temp'
    AS $_$
declare
  first_folder text := split_part(object_name, '/', 1);
  held date;
begin
  if first_folder !~ '^[0-9a-fA-F-]{36}$' then
    return false;
  end if;
  select m.held_on into held from public.meetings m where m.id = first_folder::uuid;
  return held is not null and public.can_see_date(held);
end;
$_$;


--
-- Name: can_see_season(uuid); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.can_see_season(s uuid) RETURNS boolean
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public', 'pg_temp'
    AS $$
  select coalesce(auth.role() = 'service_role', false)
      or public.member_can_see_season(auth.uid(), s);
$$;


--
-- Name: constitution_version_stamp(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.constitution_version_stamp() RETURNS trigger
    LANGUAGE plpgsql
    SET search_path TO 'public', 'pg_temp'
    AS $$
begin
  new.published_by := auth.uid();
  new.published_at := now();
  return new;
end;
$$;


--
-- Name: default_season_today(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.default_season_today() RETURNS trigger
    LANGUAGE plpgsql
    SET search_path TO 'public', 'pg_temp'
    AS $$
begin
  if new.season_id is null then
    new.season_id := public.season_of(current_date);
  end if;
  return new;
end;
$$;


--
-- Name: forum_message_update(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.forum_message_update() RETURNS trigger
    LANGUAGE plpgsql
    SET search_path TO 'public', 'pg_temp'
    AS $$
begin
  if old.deleted_at is not null then
    -- Only the foreign key clearing reply_to (a parent message was removed).
    if new.reply_to is null and old.reply_to is not null
       and new.body = old.body and new.deleted_at = old.deleted_at
       and new.photo_id is not distinct from old.photo_id then
      return new;
    end if;
    raise exception 'message already deleted' using errcode = '42501';
  end if;
  if new.deleted_at is not null then
    new.deleted_at := now();
    new.body := '';
    new.photo_id := null;
  elsif new.body is distinct from old.body then
    new.edited_at := now();
  end if;
  return new;
end;
$$;


--
-- Name: forum_settings_check(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.forum_settings_check() RETURNS trigger
    LANGUAGE plpgsql
    SET search_path TO 'public', 'pg_temp'
    AS $$
begin
  if not exists (select 1 from pg_timezone_names where name = new.time_zone) then
    raise exception 'unknown time zone: %', new.time_zone;
  end if;
  new.updated_at := now();
  new.updated_by := coalesce(auth.uid(), new.updated_by);
  return new;
end;
$$;


--
-- Name: forum_settings_coaches_check(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.forum_settings_coaches_check() RETURNS trigger
    LANGUAGE plpgsql
    SET search_path TO 'public', 'pg_temp'
    AS $_$
declare
  uuid_re constant text := '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$';
begin
  if exists (
    select 1 from jsonb_each(new.coaches) e
     where jsonb_typeof(e.value) <> 'string'
        or e.key !~ uuid_re
        or (e.value #>> '{}') !~ uuid_re
        or e.key = (e.value #>> '{}')
        or not exists (select 1 from public.profiles p where p.id::text = e.key)
        or not exists (select 1 from public.profiles p where p.id::text = (e.value #>> '{}'))
  ) then
    raise exception 'coaches must map a member''s id to another member''s id (lower-case uuids)' using errcode = '23514';
  end if;
  return new;
end;
$_$;


--
-- Name: forum_settings_sync_dues(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.forum_settings_sync_dues() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public', 'pg_temp'
    AS $$
begin
  if new.dues_per_forum > 0 then
    update public.kitty_settings set dues_vnd = round(new.dues_per_forum)::bigint, updated_at = now()
     where id and dues_vnd is distinct from round(new.dues_per_forum)::bigint;
  end if;
  return new;
end;
$$;


--
-- Name: forum_today(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.forum_today() RETURNS date
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public', 'pg_temp'
    AS $$
  select (now() at time zone coalesce((select time_zone from public.forum_settings where id), 'UTC'))::date;
$$;


--
-- Name: gallery_object_photo(text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.gallery_object_photo(object_name text) RETURNS uuid
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'public', 'pg_temp'
    AS $_$
declare
  folder text := split_part(object_name, '/', 1);
  photo public.gallery_photos;
begin
  if folder !~ '^[0-9a-fA-F-]{36}$' then
    return null;
  end if;
  select * into photo from public.gallery_photos where id = folder::uuid;
  if photo.id is null or object_name not in (photo.original_path, photo.web_path, photo.thumb_path) then
    return null;
  end if;
  return photo.id;
end;
$_$;


--
-- Name: goal_checkin_sync(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.goal_checkin_sync() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public', 'pg_temp'
    AS $$
begin
  if not exists (
    select 1 from public.goal_checkins c
     where c.goal_id = new.goal_id and c.checked_on > new.checked_on
  ) then
    update public.goals g
       set current_value = new.value,
           current_progress = case
             when g.target_value is null or g.target_value <= 0 then g.current_progress
             else greatest(0, least(100, round(new.value / g.target_value * 100)))::int
           end
     where g.id = new.goal_id;
  end if;
  return new;
end;
$$;


--
-- Name: handle_new_user(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.handle_new_user() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
begin
  insert into public.profiles (id, full_name, email)
  values (
    new.id,
    coalesce(new.raw_user_meta_data ->> 'full_name', ''),
    new.email
  )
  on conflict (id) do nothing;
  return new;
end;
$$;


--
-- Name: is_active_member(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.is_active_member() RETURNS boolean
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public', 'pg_temp'
    AS $$ select public.member_is_active(auth.uid()); $$;


--
-- Name: is_forum_admin(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.is_forum_admin() RETURNS boolean
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public', 'pg_temp'
    AS $$
  select public.member_is_active(auth.uid())
     and exists (select 1 from public.profiles where id = auth.uid() and is_admin);
$$;


--
-- Name: is_founding_member(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.is_founding_member() RETURNS boolean
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public', 'pg_temp'
    AS $$
  select public.member_is_active(auth.uid())
     and exists (select 1 from public.profiles where id = auth.uid() and is_founding);
$$;


--
-- Name: is_open_season(uuid); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.is_open_season(s uuid) RETURNS boolean
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public', 'pg_temp'
    AS $$
  select public.can_see_season(s)
     and exists (select 1 from public.seasons x where x.id = s and x.ends_on >= current_date);
$$;


--
-- Name: kitty_balance(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.kitty_balance() RETURNS bigint
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public', 'pg_temp'
    AS $$
  select case when public.is_active_member() or coalesce(auth.role() = 'service_role', false) then
    coalesce(sum(case when direction = 'in' then amount_vnd else -amount_vnd end), 0)::bigint
  end
  from public.kitty_entries
  where voided_at is null;
$$;


--
-- Name: kitty_entry_void(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.kitty_entry_void() RETURNS trigger
    LANGUAGE plpgsql
    SET search_path TO 'public', 'pg_temp'
    AS $$
begin
  if old.voided_at is not null then
    raise exception 'kitty entry already voided';
  end if;
  new.voided_at := now();
  new.voided_by := auth.uid();
  return new;
end;
$$;


--
-- Name: match_meeting_chunks(text, integer, uuid); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.match_meeting_chunks(query text, match_count integer DEFAULT 8, only_meeting uuid DEFAULT NULL::uuid) RETURNS TABLE(id uuid, meeting_id uuid, held_on date, content text, rank double precision)
    LANGUAGE sql STABLE
    SET search_path TO 'public', 'pg_temp'
    AS $$
  with q as (
    select nullif(replace(plainto_tsquery('public.forum_search', coalesce(query, ''))::text, ' & ', ' | '), '')::tsquery as tsq
  )
  select c.id, c.meeting_id, c.held_on, c.content, ts_rank_cd(c.search, q.tsq)::float8 as rank
  from public.meeting_chunks c, q
  where q.tsq is not null
    and c.search @@ q.tsq
    and public.can_see_date(c.held_on)
    and (only_meeting is null or c.meeting_id = only_meeting)
  order by rank desc, c.held_on desc
  limit least(greatest(match_count, 1), 50);
$$;


--
-- Name: meeting_chunk_held_on(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.meeting_chunk_held_on() RETURNS trigger
    LANGUAGE plpgsql
    SET search_path TO 'public', 'pg_temp'
    AS $$
begin
  select m.held_on into new.held_on from public.meetings m where m.id = new.meeting_id;
  return new;
end;
$$;


--
-- Name: meeting_chunk_parking_guard(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.meeting_chunk_parking_guard() RETURNS trigger
    LANGUAGE plpgsql
    SET search_path TO 'public', 'pg_temp'
    AS $$
begin
  if new.visible_from is null and new.content ~* '(^|\n)##\s+parking lot' then
    raise exception 'a Parking Lot chunk needs visible_from (index agendas with lib/chunks.ts)' using errcode = '23514';
  end if;
  return new;
end;
$$;


--
-- Name: meeting_doc_body(uuid); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.meeting_doc_body(doc uuid) RETURNS text
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public', 'pg_temp'
    AS $$
  select case
    when coalesce(auth.role(), '') = 'service_role' or (auth.role() is null and session_user <> 'authenticator') then d.body_md
    when not public.can_see_date(m.held_on) then null
    else public.visible_agenda_md(d.body_md, m.held_on, p.forum_joined_on, coalesce(p.is_founding, false))
  end
  from public.meeting_doc_sources d
  join public.meetings m on m.id = d.meeting_id
  left join public.profiles p on p.id = auth.uid()
  where d.id = doc;
$$;


--
-- Name: meeting_held_on_cascade(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.meeting_held_on_cascade() RETURNS trigger
    LANGUAGE plpgsql
    SET search_path TO 'public', 'pg_temp'
    AS $$
begin
  update public.meeting_chunks set held_on = new.held_on where meeting_id = new.id;
  return new;
end;
$$;


--
-- Name: member_can_see_date(uuid, date); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.member_can_see_date(uid uuid, d date) RETURNS boolean
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public', 'pg_temp'
    AS $$
  select d is not null and exists (
    select 1 from public.profiles p
    where p.id = uid
      and (p.forum_left_on is null or p.forum_left_on > current_date)
      and (p.is_founding or (p.forum_joined_on is not null and d >= p.forum_joined_on))
  );
$$;


--
-- Name: member_can_see_season(uuid, uuid); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.member_can_see_season(uid uuid, s uuid) RETURNS boolean
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public', 'pg_temp'
    AS $$
  select public.member_is_active(uid) and exists (
    select 1
    from public.seasons x
    join public.profiles p on p.id = uid
    where x.id = s
      and (p.is_founding or (p.forum_joined_on is not null and p.forum_joined_on <= x.ends_on))
  );
$$;


--
-- Name: member_is_active(uuid); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.member_is_active(uid uuid) RETURNS boolean
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public', 'pg_temp'
    AS $$
  select exists (
    select 1 from public.profiles p
    where p.id = uid
      and (p.is_founding or p.forum_joined_on is not null)
      and (p.forum_left_on is null or p.forum_left_on > current_date)
  );
$$;


--
-- Name: owns_gallery_object(text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.owns_gallery_object(object_name text) RETURNS boolean
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public', 'pg_temp'
    AS $$
  select public.is_active_member() and exists (
    select 1 from public.gallery_photos p
    where p.id = public.gallery_object_photo(object_name)
      and (p.uploaded_by = auth.uid() or public.is_forum_admin())
  );
$$;


--
-- Name: season_of(date); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.season_of(d date) RETURNS uuid
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public', 'pg_temp'
    AS $$
  select id from public.seasons where starts_on <= d order by starts_on desc limit 1;
$$;


--
-- Name: set_meeting_agenda(uuid, jsonb); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.set_meeting_agenda(p_meeting uuid, p_items jsonb) RETURNS void
    LANGUAGE plpgsql
    SET search_path TO 'public', 'pg_temp'
    AS $$
begin
  if not public.is_forum_admin() then
    raise exception 'only a forum admin can change the agenda' using errcode = '42501';
  end if;
  delete from public.meeting_agenda_items where meeting_id = p_meeting;
  insert into public.meeting_agenda_items (meeting_id, position, day, starts_at, minutes, kind, title, owner_id, details)
  select p_meeting, t.ord::int, nullif(t.i->>'day', '')::date, nullif(t.i->>'starts_at', '')::time,
         nullif(t.i->>'minutes', '')::int, t.i->>'kind', t.i->>'title',
         nullif(t.i->>'owner_id', '')::uuid, nullif(t.i->>'details', '')
    from jsonb_array_elements(p_items) with ordinality as t(i, ord);
end;
$$;


--
-- Name: set_member_access(uuid, date, date, boolean, boolean); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.set_member_access(member uuid, joined_on date, left_on date, founding boolean, admin boolean) RETURNS void
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public', 'pg_temp'
    AS $$
begin
  if not public.is_forum_admin() then
    raise exception 'only admins can change member access' using errcode = '42501';
  end if;
  update public.profiles
     set forum_joined_on = joined_on,
         forum_left_on   = left_on,
         is_founding     = founding,
         is_admin        = admin
   where id = member;
  if not found then
    raise exception 'no such member';
  end if;
end;
$$;


--
-- Name: touch_last_seen(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.touch_last_seen() RETURNS timestamp with time zone
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public', 'pg_temp'
    AS $$
declare
  previous timestamptz;
begin
  select last_seen_at into previous from public.profiles where id = auth.uid();
  update public.profiles set last_seen_at = now() where id = auth.uid();
  return previous;
end;
$$;


--
-- Name: visible_agenda_md(text, date, date, boolean); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.visible_agenda_md(md text, held_on date, joined_on date, founding boolean) RETURNS text
    LANGUAGE sql IMMUTABLE
    SET search_path TO 'public', 'pg_temp'
    AS $$
  select case when founding then md else coalesce((
    select string_agg(p.body, E'\n' order by p.part)
      from public.agenda_parts(md, held_on) p
     where p.visible_from is null or (joined_on is not null and p.visible_from >= joined_on)
  ), '') end;
$$;


--
-- Name: forum_simple_en; Type: TEXT SEARCH DICTIONARY; Schema: public; Owner: -
--

CREATE TEXT SEARCH DICTIONARY public.forum_simple_en (
    TEMPLATE = pg_catalog.simple,
    stopwords = 'english' );


--
-- Name: forum_search; Type: TEXT SEARCH CONFIGURATION; Schema: public; Owner: -
--

CREATE TEXT SEARCH CONFIGURATION public.forum_search (
    PARSER = pg_catalog."default" );

ALTER TEXT SEARCH CONFIGURATION public.forum_search
    ADD MAPPING FOR asciiword WITH public.forum_simple_en;

ALTER TEXT SEARCH CONFIGURATION public.forum_search
    ADD MAPPING FOR word WITH public.forum_simple_en;

ALTER TEXT SEARCH CONFIGURATION public.forum_search
    ADD MAPPING FOR numword WITH public.forum_simple_en;

ALTER TEXT SEARCH CONFIGURATION public.forum_search
    ADD MAPPING FOR email WITH simple;

ALTER TEXT SEARCH CONFIGURATION public.forum_search
    ADD MAPPING FOR url WITH simple;

ALTER TEXT SEARCH CONFIGURATION public.forum_search
    ADD MAPPING FOR host WITH simple;

ALTER TEXT SEARCH CONFIGURATION public.forum_search
    ADD MAPPING FOR sfloat WITH simple;

ALTER TEXT SEARCH CONFIGURATION public.forum_search
    ADD MAPPING FOR version WITH simple;

ALTER TEXT SEARCH CONFIGURATION public.forum_search
    ADD MAPPING FOR hword_numpart WITH public.forum_simple_en;

ALTER TEXT SEARCH CONFIGURATION public.forum_search
    ADD MAPPING FOR hword_part WITH public.forum_simple_en;

ALTER TEXT SEARCH CONFIGURATION public.forum_search
    ADD MAPPING FOR hword_asciipart WITH public.forum_simple_en;

ALTER TEXT SEARCH CONFIGURATION public.forum_search
    ADD MAPPING FOR numhword WITH public.forum_simple_en;

ALTER TEXT SEARCH CONFIGURATION public.forum_search
    ADD MAPPING FOR asciihword WITH public.forum_simple_en;

ALTER TEXT SEARCH CONFIGURATION public.forum_search
    ADD MAPPING FOR hword WITH public.forum_simple_en;

ALTER TEXT SEARCH CONFIGURATION public.forum_search
    ADD MAPPING FOR url_path WITH simple;

ALTER TEXT SEARCH CONFIGURATION public.forum_search
    ADD MAPPING FOR file WITH simple;

ALTER TEXT SEARCH CONFIGURATION public.forum_search
    ADD MAPPING FOR "float" WITH simple;

ALTER TEXT SEARCH CONFIGURATION public.forum_search
    ADD MAPPING FOR "int" WITH simple;

ALTER TEXT SEARCH CONFIGURATION public.forum_search
    ADD MAPPING FOR uint WITH simple;


SET default_tablespace = '';

SET default_table_access_method = heap;

--
-- Name: chat_messages; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.chat_messages (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    user_id uuid NOT NULL,
    role text NOT NULL,
    content text NOT NULL,
    cited_meeting_ids uuid[] DEFAULT '{}'::uuid[] NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    conversation_id uuid DEFAULT gen_random_uuid() NOT NULL,
    CONSTRAINT chat_messages_role_check CHECK ((role = ANY (ARRAY['user'::text, 'assistant'::text])))
);


--
-- Name: chat_reports; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.chat_reports (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    message_id uuid,
    reporter_id uuid,
    author_id uuid,
    body text DEFAULT ''::text NOT NULL,
    reason text,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    resolved_at timestamp with time zone,
    resolved_by uuid,
    CONSTRAINT chat_reports_body_check CHECK ((char_length(body) <= 4000)),
    CONSTRAINT chat_reports_reason_check CHECK (((reason IS NULL) OR (char_length(reason) <= 500)))
);


--
-- Name: TABLE chat_reports; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON TABLE public.chat_reports IS 'Reported chat messages. Written by the server with the service role; read by forum admins.';


--
-- Name: COLUMN chat_reports.body; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.chat_reports.body IS 'The message text when it was reported.';


--
-- Name: coaching_notes; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.coaching_notes (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    goal_id uuid NOT NULL,
    author_id uuid NOT NULL,
    body text NOT NULL,
    session_month text,
    created_at timestamp with time zone DEFAULT now() NOT NULL
);


--
-- Name: constitution_signatures; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.constitution_signatures (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    version_id uuid NOT NULL,
    user_id uuid DEFAULT auth.uid() NOT NULL,
    typed_name text NOT NULL,
    consent text NOT NULL,
    sha256_shown text NOT NULL,
    ip text,
    user_agent text,
    signed_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT constitution_signatures_consent_check CHECK (((char_length(consent) >= 10) AND (char_length(consent) <= 500))),
    CONSTRAINT constitution_signatures_ip_check CHECK (((ip IS NULL) OR (char_length(ip) <= 100))),
    CONSTRAINT constitution_signatures_sha256_shown_check CHECK ((sha256_shown ~ '^[0-9a-f]{64}$'::text)),
    CONSTRAINT constitution_signatures_typed_name_check CHECK (((char_length(typed_name) >= 2) AND (char_length(typed_name) <= 120))),
    CONSTRAINT constitution_signatures_user_agent_check CHECK (((user_agent IS NULL) OR (char_length(user_agent) <= 500)))
);


--
-- Name: constitution_versions; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.constitution_versions (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    version integer NOT NULL,
    body_md text NOT NULL,
    sha256 text NOT NULL,
    change_note text,
    published_by uuid,
    published_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT constitution_versions_body_md_check CHECK (((char_length(body_md) >= 1) AND (char_length(body_md) <= 100000))),
    CONSTRAINT constitution_versions_change_note_check CHECK (((change_note IS NULL) OR (char_length(change_note) <= 2000))),
    CONSTRAINT constitution_versions_sha256_check CHECK ((sha256 ~ '^[0-9a-f]{64}$'::text)),
    CONSTRAINT constitution_versions_version_check CHECK ((version > 0))
);


--
-- Name: contest_fines; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.contest_fines (
    season_id uuid NOT NULL,
    user_id uuid NOT NULL,
    period_start date NOT NULL,
    amount bigint NOT NULL,
    kitty_entry_id uuid,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT contest_fines_amount_check CHECK ((amount > 0))
);


--
-- Name: TABLE contest_fines; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON TABLE public.contest_fines IS 'Missed check-in fines already booked to the kitty, so the cron never books one twice.';


--
-- Name: forum_messages; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.forum_messages (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    author_id uuid DEFAULT auth.uid() NOT NULL,
    body text NOT NULL,
    photo_id uuid,
    reply_to uuid,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    sent_on date DEFAULT public.forum_today() NOT NULL,
    edited_at timestamp with time zone,
    deleted_at timestamp with time zone,
    notified_at timestamp with time zone,
    CONSTRAINT forum_messages_check CHECK ((((deleted_at IS NULL) AND ((char_length(body) >= 1) AND (char_length(body) <= 4000))) OR ((deleted_at IS NOT NULL) AND (body = ''::text))))
);


--
-- Name: COLUMN forum_messages.sent_on; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.forum_messages.sent_on IS 'Day the message was sent, forum time. The access rule reads this (can_see_date).';


--
-- Name: forum_read_marks; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.forum_read_marks (
    user_id uuid DEFAULT auth.uid() NOT NULL,
    last_read_at timestamp with time zone DEFAULT now() NOT NULL
);


--
-- Name: forum_roles; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.forum_roles (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    year integer NOT NULL,
    role text NOT NULL,
    member_id uuid NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT forum_roles_role_check CHECK ((role = ANY (ARRAY['moderator'::text, 'moderator_elect'::text, 'treasurer'::text, 'retreat_planner'::text]))),
    CONSTRAINT forum_roles_year_check CHECK (((year >= 2025) AND (year <= 2100)))
);


--
-- Name: forum_settings; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.forum_settings (
    id boolean DEFAULT true NOT NULL,
    name text NOT NULL,
    short_name text NOT NULL,
    organisation text DEFAULT 'EO'::text NOT NULL,
    currency text DEFAULT 'USD'::text NOT NULL,
    dues_per_forum numeric DEFAULT 0 NOT NULL,
    time_zone text DEFAULT 'UTC'::text NOT NULL,
    site_url text NOT NULL,
    whoop_enabled boolean DEFAULT false NOT NULL,
    coaches jsonb DEFAULT '{}'::jsonb NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_by uuid,
    CONSTRAINT forum_settings_coaches_check CHECK ((jsonb_typeof(coaches) = 'object'::text)),
    CONSTRAINT forum_settings_currency_check CHECK ((currency ~ '^[A-Z]{3}$'::text)),
    CONSTRAINT forum_settings_dues_per_forum_check CHECK (((dues_per_forum >= (0)::numeric) AND (dues_per_forum < ('1000000000000'::bigint)::numeric))),
    CONSTRAINT forum_settings_id_check CHECK (id),
    CONSTRAINT forum_settings_name_check CHECK (((char_length(name) >= 1) AND (char_length(name) <= 80))),
    CONSTRAINT forum_settings_organisation_check CHECK ((organisation = ANY (ARRAY['EO'::text, 'YPO'::text, 'other'::text]))),
    CONSTRAINT forum_settings_short_name_check CHECK (((char_length(short_name) >= 1) AND (char_length(short_name) <= 40))),
    CONSTRAINT forum_settings_site_url_check CHECK ((site_url ~ '^https?://[^\s/]+$'::text))
);


--
-- Name: TABLE forum_settings; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON TABLE public.forum_settings IS 'One row: the forum''s name, organisation, currency, dues per forum, time zone, site and feature switches.';


--
-- Name: COLUMN forum_settings.coaches; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.forum_settings.coaches IS 'Contest coach roster: rider profile id → coach profile id. Admins only. Never keyed by name.';


--
-- Name: gallery_photos; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.gallery_photos (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    uploaded_by uuid DEFAULT auth.uid() NOT NULL,
    taken_on date NOT NULL,
    meeting_id uuid,
    caption text,
    original_path text NOT NULL,
    web_path text NOT NULL,
    thumb_path text NOT NULL,
    width integer,
    height integer,
    bytes bigint,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT gallery_photos_bytes_check CHECK (((bytes IS NULL) OR ((bytes > 0) AND (bytes <= 15728640)))),
    CONSTRAINT gallery_photos_caption_check CHECK (((caption IS NULL) OR (char_length(caption) <= 500))),
    CONSTRAINT gallery_photos_check CHECK ((original_path ~ (('^'::text || (id)::text) || '/original\.(jpe?g|png|webp|heic|heif)$'::text))),
    CONSTRAINT gallery_photos_check1 CHECK ((web_path = ((id)::text || '/web.webp'::text))),
    CONSTRAINT gallery_photos_check2 CHECK ((thumb_path = ((id)::text || '/thumb.webp'::text))),
    CONSTRAINT gallery_photos_height_check CHECK (((height IS NULL) OR (height > 0))),
    CONSTRAINT gallery_photos_width_check CHECK (((width IS NULL) OR (width > 0)))
);


--
-- Name: goal_checkins; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.goal_checkins (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    goal_id uuid NOT NULL,
    user_id uuid DEFAULT auth.uid() NOT NULL,
    checked_on date DEFAULT public.forum_today() NOT NULL,
    value numeric NOT NULL,
    note text,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT goal_checkins_note_check CHECK (((note IS NULL) OR (char_length(note) <= 500))),
    CONSTRAINT goal_checkins_value_check CHECK (((value > '-1000000000000000'::numeric) AND (value < '1000000000000000'::numeric)))
);


--
-- Name: TABLE goal_checkins; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON TABLE public.goal_checkins IS 'A member''s check-in on their contest goal: the measure value on a day and a note.';


--
-- Name: goal_progress; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.goal_progress (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    goal_id uuid NOT NULL,
    progress integer NOT NULL,
    status text NOT NULL,
    note text,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT goal_progress_progress_check CHECK (((progress >= 0) AND (progress <= 100))),
    CONSTRAINT goal_progress_status_check CHECK ((status = ANY (ARRAY['on_track'::text, 'at_risk'::text, 'behind'::text, 'hit'::text])))
);


--
-- Name: goals; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.goals (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    user_id uuid NOT NULL,
    title text NOT NULL,
    measure text,
    target_date date,
    coach_id uuid,
    locked boolean DEFAULT true NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    current_progress integer DEFAULT 0 NOT NULL,
    current_status text DEFAULT 'on_track'::text NOT NULL,
    unit text,
    target_value numeric,
    current_value numeric DEFAULT 0 NOT NULL,
    season_id uuid DEFAULT public.season_of(CURRENT_DATE) NOT NULL,
    CONSTRAINT goals_current_status_check CHECK ((current_status = ANY (ARRAY['on_track'::text, 'at_risk'::text, 'behind'::text, 'hit'::text])))
);


--
-- Name: journal_analyses; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.journal_analyses (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    user_id uuid NOT NULL,
    week_of date NOT NULL,
    headline text NOT NULL,
    insights jsonb NOT NULL,
    suggestion text NOT NULL,
    model text NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL
);


--
-- Name: kitty_entries; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.kitty_entries (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    entry_on date DEFAULT public.forum_today() NOT NULL,
    direction text NOT NULL,
    amount_vnd bigint NOT NULL,
    category text DEFAULT 'other'::text NOT NULL,
    member_id uuid,
    meeting_id uuid,
    note text,
    created_by uuid DEFAULT auth.uid(),
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    voided_at timestamp with time zone,
    voided_by uuid,
    CONSTRAINT kitty_entries_amount_vnd_check CHECK (((amount_vnd > 0) AND (amount_vnd < '1000000000000'::bigint))),
    CONSTRAINT kitty_entries_category_check CHECK ((category = ANY (ARRAY['dues'::text, 'fine'::text, 'penalty'::text, 'retreat'::text, 'forum_away'::text, 'after_forum'::text, 'space_rental'::text, 'other'::text]))),
    CONSTRAINT kitty_entries_category_direction_check CHECK ((((direction = 'in'::text) AND (category = ANY (ARRAY['dues'::text, 'fine'::text, 'penalty'::text, 'other'::text]))) OR ((direction = 'out'::text) AND (category = ANY (ARRAY['retreat'::text, 'forum_away'::text, 'after_forum'::text, 'space_rental'::text, 'other'::text]))))),
    CONSTRAINT kitty_entries_direction_check CHECK ((direction = ANY (ARRAY['in'::text, 'out'::text]))),
    CONSTRAINT kitty_entries_note_check CHECK (((note IS NULL) OR (char_length(note) <= 500)))
);


--
-- Name: TABLE kitty_entries; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON TABLE public.kitty_entries IS 'Forum kitty ledger. Add or void only; a voided line stays for the record.';


--
-- Name: kitty_settings; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.kitty_settings (
    id boolean DEFAULT true NOT NULL,
    treasurer_id uuid,
    dues_vnd bigint DEFAULT __DUES_PER_FORUM__ NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT kitty_settings_dues_vnd_check CHECK ((dues_vnd > 0)),
    CONSTRAINT kitty_settings_id_check CHECK (id)
);


--
-- Name: library_docs; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.library_docs (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    slug text NOT NULL,
    title text NOT NULL,
    body_md text,
    file_path text,
    audience text,
    sort integer DEFAULT 0 NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT library_docs_audience_check CHECK ((audience = ANY (ARRAY['all'::text, 'founding'::text])))
);


--
-- Name: meeting_agenda_items; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.meeting_agenda_items (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    meeting_id uuid NOT NULL,
    "position" integer NOT NULL,
    day date,
    starts_at time without time zone,
    minutes integer,
    kind text NOT NULL,
    title text NOT NULL,
    owner_id uuid,
    details text,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT meeting_agenda_items_details_check CHECK (((details IS NULL) OR (length(details) <= 4000))),
    CONSTRAINT meeting_agenda_items_kind_check CHECK ((kind = ANY (ARRAY['arrival'::text, 'welcome'::text, 'starters'::text, 'merps'::text, 'updates'::text, 'goals'::text, 'presentation'::text, 'lifeline'::text, 'activity'::text, 'guest'::text, 'break'::text, 'housekeeping'::text, 'close'::text, 'travel'::text, 'hotel'::text, 'meal'::text, 'sight'::text, 'free'::text, 'other'::text]))),
    CONSTRAINT meeting_agenda_items_minutes_check CHECK (((minutes IS NULL) OR ((minutes >= 0) AND (minutes <= 1440)))),
    CONSTRAINT meeting_agenda_items_title_check CHECK (((length(title) >= 1) AND (length(title) <= 300)))
);


--
-- Name: meeting_chunks; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.meeting_chunks (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    meeting_id uuid NOT NULL,
    held_on date NOT NULL,
    content text NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    search tsvector GENERATED ALWAYS AS (to_tsvector('public.forum_search'::regconfig, COALESCE(content, ''::text))) STORED,
    visible_from date
);


--
-- Name: COLUMN meeting_chunks.visible_from; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.meeting_chunks.visible_from IS 'For a Parking Lot chunk, its topic group''s date (0001-01-01: founding members only). Null for other agenda text.';


--
-- Name: meeting_doc_sources; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.meeting_doc_sources (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    meeting_id uuid NOT NULL,
    title text DEFAULT ''::text NOT NULL,
    body_md text DEFAULT ''::text NOT NULL,
    source_updated_at timestamp with time zone,
    created_at timestamp with time zone DEFAULT now() NOT NULL
);


--
-- Name: TABLE meeting_doc_sources; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON TABLE public.meeting_doc_sources IS 'Agenda text, whole: an import or the agenda editor (forum admins) writes it. Members read it through the meeting_docs view, never directly.';


--
-- Name: meeting_docs; Type: VIEW; Schema: public; Owner: -
--

CREATE VIEW public.meeting_docs WITH (security_invoker='true') AS
 SELECT id,
    meeting_id,
    title,
    public.meeting_doc_body(id) AS body_md,
    source_updated_at,
    created_at
   FROM public.meeting_doc_sources d;


--
-- Name: VIEW meeting_docs; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON VIEW public.meeting_docs IS 'Agenda text as the signed-in member may read it: Parking Lot topics dated before their first forum are left out. Read-only for members; imports write meeting_doc_sources.';


--
-- Name: meeting_planners; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.meeting_planners (
    meeting_id uuid NOT NULL,
    member_id uuid NOT NULL
);


--
-- Name: meeting_presentations; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.meeting_presentations (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    meeting_id uuid NOT NULL,
    presenter_id uuid NOT NULL,
    coach_id uuid,
    kind text DEFAULT 'planned'::text NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT meeting_presentations_check CHECK (((coach_id IS NULL) OR (coach_id <> presenter_id))),
    CONSTRAINT meeting_presentations_kind_check CHECK ((kind = ANY (ARRAY['planned'::text, 'live'::text])))
);


--
-- Name: meetings; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.meetings (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    held_on date NOT NULL,
    starts_at timestamp with time zone,
    place text,
    title text,
    kind text DEFAULT 'forum'::text NOT NULL,
    status text DEFAULT 'planned'::text NOT NULL,
    lark_node_token text,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    ends_on date,
    address text,
    host_id uuid,
    theme text,
    after_activity text,
    conversation_starters text[],
    CONSTRAINT meetings_ends_on_check CHECK (((ends_on IS NULL) OR (ends_on >= held_on))),
    CONSTRAINT meetings_kind_check CHECK ((kind = ANY (ARRAY['forum'::text, 'away'::text, 'retreat'::text, 'kickoff'::text, 'social'::text]))),
    CONSTRAINT meetings_status_check CHECK ((status = ANY (ARRAY['planned'::text, 'held'::text])))
);


--
-- Name: member_blocks; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.member_blocks (
    blocker_id uuid DEFAULT auth.uid() NOT NULL,
    blocked_id uuid NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT member_blocks_check CHECK ((blocker_id <> blocked_id))
);


--
-- Name: TABLE member_blocks; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON TABLE public.member_blocks IS 'Members a member has blocked. The blocker''s apps hide the blocked member''s chat messages. Owner only.';


--
-- Name: penalties; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.penalties (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    user_id uuid NOT NULL,
    kind text NOT NULL,
    amount_m integer NOT NULL,
    reason text,
    period text,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    season_id uuid,
    amount bigint,
    CONSTRAINT penalties_kind_check CHECK ((kind = ANY (ARRAY['placement'::text, 'missed_goal'::text, 'coach_share'::text])))
);


--
-- Name: personal_goals; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.personal_goals (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    user_id uuid NOT NULL,
    title text NOT NULL,
    unit text,
    target_value numeric,
    current_value numeric DEFAULT 0 NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    season_id uuid
);


--
-- Name: profiles; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.profiles (
    id uuid NOT NULL,
    full_name text DEFAULT ''::text NOT NULL,
    email text,
    avatar_url text,
    is_coach boolean DEFAULT false NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    forum_joined_on date,
    forum_left_on date,
    is_admin boolean DEFAULT false NOT NULL,
    is_founding boolean DEFAULT false NOT NULL,
    last_seen_at timestamp with time zone
);


--
-- Name: COLUMN profiles.forum_joined_on; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.profiles.forum_joined_on IS 'Date of the member''s first forum. Null means no access. Only admins change it (set_member_access).';


--
-- Name: COLUMN profiles.forum_left_on; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.profiles.forum_left_on IS 'Set when a member leaves. From this date the member sees nothing.';


--
-- Name: push_devices; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.push_devices (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    user_id uuid NOT NULL,
    platform text NOT NULL,
    expo_token text NOT NULL,
    app_version text,
    last_seen_at timestamp with time zone DEFAULT now() NOT NULL,
    revoked_at timestamp with time zone,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT push_devices_platform_check CHECK ((platform = ANY (ARRAY['ios'::text, 'android'::text])))
);


--
-- Name: seasons; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.seasons (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    slug text NOT NULL,
    name text NOT NULL,
    starts_on date NOT NULL,
    ends_on date NOT NULL,
    metric text,
    ladder jsonb,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    contest_name text,
    scoring text,
    checkin_days integer DEFAULT 7 NOT NULL,
    points_checkin integer DEFAULT 10 NOT NULL,
    points_progress integer DEFAULT 50 NOT NULL,
    points_streak integer DEFAULT 10 NOT NULL,
    points_goal integer DEFAULT 100 NOT NULL,
    missed_checkin_fine bigint,
    missed_goal_fine bigint,
    coach_share_fine bigint,
    CONSTRAINT seasons_check CHECK ((ends_on >= starts_on)),
    CONSTRAINT seasons_checkin_days_check CHECK ((checkin_days = ANY (ARRAY[7, 14, 28]))),
    CONSTRAINT seasons_coach_share_fine_check CHECK (((coach_share_fine IS NULL) OR ((coach_share_fine > 0) AND (coach_share_fine < '1000000000000'::bigint)))),
    CONSTRAINT seasons_contest_name_check CHECK (((contest_name IS NULL) OR ((char_length(contest_name) >= 1) AND (char_length(contest_name) <= 60)))),
    CONSTRAINT seasons_missed_checkin_fine_check CHECK (((missed_checkin_fine IS NULL) OR ((missed_checkin_fine > 0) AND (missed_checkin_fine < '1000000000000'::bigint)))),
    CONSTRAINT seasons_missed_goal_fine_check CHECK (((missed_goal_fine IS NULL) OR ((missed_goal_fine > 0) AND (missed_goal_fine < '1000000000000'::bigint)))),
    CONSTRAINT seasons_points_checkin_check CHECK (((points_checkin >= 0) AND (points_checkin <= 1000))),
    CONSTRAINT seasons_points_goal_check CHECK (((points_goal >= 0) AND (points_goal <= 10000))),
    CONSTRAINT seasons_points_progress_check CHECK (((points_progress >= 0) AND (points_progress <= 1000))),
    CONSTRAINT seasons_points_streak_check CHECK (((points_streak >= 0) AND (points_streak <= 1000))),
    CONSTRAINT seasons_scoring_check CHECK (((scoring IS NULL) OR (scoring = ANY (ARRAY['goals'::text, 'whoop'::text, 'both'::text]))))
);


--
-- Name: COLUMN seasons.ladder; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.seasons.ladder IS 'Placement stakes, whole units of the forum currency: 1st pays ladder[0], and so on.';


--
-- Name: COLUMN seasons.scoring; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.seasons.scoring IS 'Contest scoring: goals (check-ins), whoop (WHOOP race) or both. Null: no contest picked.';


--
-- Name: whoop_days; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.whoop_days (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    user_id uuid NOT NULL,
    day date NOT NULL,
    score numeric,
    recovery numeric,
    strain numeric,
    resting_hr numeric,
    hrv numeric,
    missed boolean DEFAULT false NOT NULL,
    upload_id uuid,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    sleep numeric
);


--
-- Name: season_standings; Type: VIEW; Schema: public; Owner: -
--

CREATE VIEW public.season_standings WITH (security_invoker='true') AS
 WITH riders AS (
         SELECT s.id AS season_id,
            s.starts_on,
            s.ends_on,
            p.id AS user_id,
            p.full_name
           FROM (public.seasons s
             JOIN public.profiles p ON ((p.is_founding OR ((p.forum_joined_on IS NOT NULL) AND (p.forum_joined_on <= s.ends_on)))))
          WHERE public.can_see_season(s.id)
        ), scored AS (
         SELECT whoop_days.user_id,
            whoop_days.day,
            whoop_days.score
           FROM public.whoop_days
          WHERE (whoop_days.score IS NOT NULL)
        ), agg AS (
         SELECT r.season_id,
            r.starts_on,
            r.ends_on,
            r.user_id,
            COALESCE(NULLIF(r.full_name, ''::text), 'Rider'::text) AS full_name,
            avg(c.score) FILTER (WHERE ((c.day >= r.starts_on) AND (c.day <= r.ends_on))) AS contest_avg,
            count(c.day) FILTER (WHERE ((c.day >= r.starts_on) AND (c.day <= r.ends_on))) AS contest_days,
            max(c.day) FILTER (WHERE ((c.day >= r.starts_on) AND (c.day <= r.ends_on))) AS contest_last,
            avg(c.score) AS all_avg,
            count(c.day) AS all_days,
            max(c.day) AS last_day
           FROM (riders r
             LEFT JOIN scored c ON ((c.user_id = r.user_id)))
          GROUP BY r.season_id, r.starts_on, r.ends_on, r.user_id, r.full_name
        )
 SELECT user_id,
    full_name,
    (round(COALESCE(contest_avg, (0)::numeric), 1))::double precision AS contest_avg,
    (contest_days)::integer AS contest_days,
    (
        CASE
            WHEN (contest_last IS NULL) THEN (0)::bigint
            ELSE (((contest_last - starts_on) + 1) - contest_days)
        END)::integer AS contest_missed,
    (round(COALESCE(all_avg, (0)::numeric), 1))::double precision AS all_avg,
    (all_days)::integer AS all_days,
    last_day,
    ( SELECT max(w.day) AS max
           FROM public.whoop_days w
          WHERE (w.user_id = a.user_id)) AS last_data_day,
    season_id
   FROM agg a;


--
-- Name: race_standings; Type: VIEW; Schema: public; Owner: -
--

CREATE VIEW public.race_standings WITH (security_invoker='true') AS
 SELECT user_id,
    full_name,
    contest_avg,
    contest_days,
    contest_missed,
    all_avg,
    all_days,
    last_day,
    last_data_day,
    season_id
   FROM public.season_standings
  WHERE (season_id = public.season_of(CURRENT_DATE));


--
-- Name: season_goal_board; Type: VIEW; Schema: public; Owner: -
--

CREATE VIEW public.season_goal_board WITH (security_invoker='true') AS
 SELECT g.season_id,
    g.id AS goal_id,
    g.user_id,
    COALESCE(NULLIF(p.full_name, ''::text), 'Rider'::text) AS full_name,
    g.title,
    g.unit,
    (g.target_value)::double precision AS target_value,
    (g.current_value)::double precision AS current_value,
    g.current_status,
    g.created_at AS goal_set_at,
    p.forum_joined_on,
    p.forum_left_on,
    COALESCE(( SELECT jsonb_agg(jsonb_build_object('on', c.checked_on, 'value', (c.value)::double precision) ORDER BY c.checked_on) AS jsonb_agg
           FROM public.goal_checkins c
          WHERE (c.goal_id = g.id)), '[]'::jsonb) AS checkins
   FROM (public.goals g
     JOIN public.profiles p ON ((p.id = g.user_id)));


--
-- Name: signup_attempts; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.signup_attempts (
    id bigint NOT NULL,
    ip text NOT NULL,
    ok boolean NOT NULL,
    at timestamp with time zone DEFAULT now() NOT NULL
);

ALTER TABLE ONLY public.signup_attempts FORCE ROW LEVEL SECURITY;


--
-- Name: TABLE signup_attempts; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON TABLE public.signup_attempts IS 'Access-code sign-up attempts, for the rate limit in lib/signup.ts. Service role only; rows older than a day are deleted.';


--
-- Name: signup_attempts_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

ALTER TABLE public.signup_attempts ALTER COLUMN id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME public.signup_attempts_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);


--
-- Name: standings_snapshots; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.standings_snapshots (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    day date NOT NULL,
    data jsonb NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL
);


--
-- Name: uploads; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.uploads (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    user_id uuid NOT NULL,
    file_path text NOT NULL,
    file_name text NOT NULL,
    status text DEFAULT 'uploaded'::text NOT NULL,
    rows_ingested integer,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT uploads_status_check CHECK ((status = ANY (ARRAY['uploaded'::text, 'processing'::text, 'parsed'::text, 'error'::text])))
);


--
-- Name: whoop_connections; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.whoop_connections (
    user_id uuid NOT NULL,
    whoop_user_id bigint,
    status text DEFAULT 'connected'::text NOT NULL,
    access_token_enc text,
    refresh_token_enc text,
    token_expires_at timestamp with time zone,
    scopes text,
    connected_at timestamp with time zone,
    last_sync_at timestamp with time zone,
    last_error text,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT whoop_connections_status_check CHECK ((status = ANY (ARRAY['connected'::text, 'disconnected'::text, 'revoked'::text])))
);

ALTER TABLE ONLY public.whoop_connections FORCE ROW LEVEL SECURITY;


--
-- Name: TABLE whoop_connections; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON TABLE public.whoop_connections IS 'WHOOP OAuth link per member. access_token_enc and refresh_token_enc are AES-256-GCM ciphertext; the key is an environment variable, not a column.';


--
-- Name: COLUMN whoop_connections.access_token_enc; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.whoop_connections.access_token_enc IS 'AES-256-GCM ciphertext of the WHOOP access token. Browser roles cannot select it.';


--
-- Name: COLUMN whoop_connections.refresh_token_enc; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.whoop_connections.refresh_token_enc IS 'AES-256-GCM ciphertext of the WHOOP refresh token. WHOOP rotates this on every refresh; always overwrite it.';


--
-- Name: whoop_connection_status; Type: VIEW; Schema: public; Owner: -
--

CREATE VIEW public.whoop_connection_status WITH (security_invoker='true') AS
 SELECT user_id,
    whoop_user_id,
    status,
    scopes,
    connected_at,
    last_sync_at,
    last_error,
    updated_at
   FROM public.whoop_connections;


--
-- Name: VIEW whoop_connection_status; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON VIEW public.whoop_connection_status IS 'Member-visible WHOOP link status. Tokens are not in this view.';


--
-- Name: whoop_journal; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.whoop_journal (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    user_id uuid NOT NULL,
    day date NOT NULL,
    question text NOT NULL,
    answered_yes boolean,
    notes text,
    upload_id uuid,
    created_at timestamp with time zone DEFAULT now() NOT NULL
);


--
-- Name: whoop_oauth_states; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.whoop_oauth_states (
    state text NOT NULL,
    user_id uuid NOT NULL,
    expires_at timestamp with time zone DEFAULT (now() + '00:10:00'::interval) NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT whoop_oauth_states_state_check CHECK ((state ~ '^[A-Za-z0-9]{8}$'::text))
);

ALTER TABLE ONLY public.whoop_oauth_states FORCE ROW LEVEL SECURITY;


--
-- Name: chat_messages chat_messages_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.chat_messages
    ADD CONSTRAINT chat_messages_pkey PRIMARY KEY (id);


--
-- Name: chat_reports chat_reports_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.chat_reports
    ADD CONSTRAINT chat_reports_pkey PRIMARY KEY (id);


--
-- Name: coaching_notes coaching_notes_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.coaching_notes
    ADD CONSTRAINT coaching_notes_pkey PRIMARY KEY (id);


--
-- Name: constitution_signatures constitution_signatures_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.constitution_signatures
    ADD CONSTRAINT constitution_signatures_pkey PRIMARY KEY (id);


--
-- Name: constitution_signatures constitution_signatures_version_id_user_id_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.constitution_signatures
    ADD CONSTRAINT constitution_signatures_version_id_user_id_key UNIQUE (version_id, user_id);


--
-- Name: constitution_versions constitution_versions_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.constitution_versions
    ADD CONSTRAINT constitution_versions_pkey PRIMARY KEY (id);


--
-- Name: constitution_versions constitution_versions_version_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.constitution_versions
    ADD CONSTRAINT constitution_versions_version_key UNIQUE (version);


--
-- Name: contest_fines contest_fines_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.contest_fines
    ADD CONSTRAINT contest_fines_pkey PRIMARY KEY (season_id, user_id, period_start);


--
-- Name: forum_messages forum_messages_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.forum_messages
    ADD CONSTRAINT forum_messages_pkey PRIMARY KEY (id);


--
-- Name: forum_read_marks forum_read_marks_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.forum_read_marks
    ADD CONSTRAINT forum_read_marks_pkey PRIMARY KEY (user_id);


--
-- Name: forum_roles forum_roles_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.forum_roles
    ADD CONSTRAINT forum_roles_pkey PRIMARY KEY (id);


--
-- Name: forum_roles forum_roles_year_role_member_id_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.forum_roles
    ADD CONSTRAINT forum_roles_year_role_member_id_key UNIQUE (year, role, member_id);


--
-- Name: forum_settings forum_settings_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.forum_settings
    ADD CONSTRAINT forum_settings_pkey PRIMARY KEY (id);


--
-- Name: gallery_photos gallery_photos_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.gallery_photos
    ADD CONSTRAINT gallery_photos_pkey PRIMARY KEY (id);


--
-- Name: goal_checkins goal_checkins_goal_id_checked_on_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.goal_checkins
    ADD CONSTRAINT goal_checkins_goal_id_checked_on_key UNIQUE (goal_id, checked_on);


--
-- Name: goal_checkins goal_checkins_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.goal_checkins
    ADD CONSTRAINT goal_checkins_pkey PRIMARY KEY (id);


--
-- Name: goal_progress goal_progress_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.goal_progress
    ADD CONSTRAINT goal_progress_pkey PRIMARY KEY (id);


--
-- Name: goals goals_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.goals
    ADD CONSTRAINT goals_pkey PRIMARY KEY (id);


--
-- Name: goals goals_user_season_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.goals
    ADD CONSTRAINT goals_user_season_key UNIQUE (user_id, season_id);


--
-- Name: journal_analyses journal_analyses_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.journal_analyses
    ADD CONSTRAINT journal_analyses_pkey PRIMARY KEY (id);


--
-- Name: journal_analyses journal_analyses_user_id_week_of_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.journal_analyses
    ADD CONSTRAINT journal_analyses_user_id_week_of_key UNIQUE (user_id, week_of);


--
-- Name: kitty_entries kitty_entries_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.kitty_entries
    ADD CONSTRAINT kitty_entries_pkey PRIMARY KEY (id);


--
-- Name: kitty_settings kitty_settings_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.kitty_settings
    ADD CONSTRAINT kitty_settings_pkey PRIMARY KEY (id);


--
-- Name: library_docs library_docs_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.library_docs
    ADD CONSTRAINT library_docs_pkey PRIMARY KEY (id);


--
-- Name: library_docs library_docs_slug_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.library_docs
    ADD CONSTRAINT library_docs_slug_key UNIQUE (slug);


--
-- Name: meeting_agenda_items meeting_agenda_items_meeting_id_position_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.meeting_agenda_items
    ADD CONSTRAINT meeting_agenda_items_meeting_id_position_key UNIQUE (meeting_id, "position");


--
-- Name: meeting_agenda_items meeting_agenda_items_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.meeting_agenda_items
    ADD CONSTRAINT meeting_agenda_items_pkey PRIMARY KEY (id);


--
-- Name: meeting_chunks meeting_chunks_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.meeting_chunks
    ADD CONSTRAINT meeting_chunks_pkey PRIMARY KEY (id);


--
-- Name: meeting_doc_sources meeting_docs_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.meeting_doc_sources
    ADD CONSTRAINT meeting_docs_pkey PRIMARY KEY (id);


--
-- Name: meeting_planners meeting_planners_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.meeting_planners
    ADD CONSTRAINT meeting_planners_pkey PRIMARY KEY (meeting_id, member_id);


--
-- Name: meeting_presentations meeting_presentations_meeting_id_presenter_id_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.meeting_presentations
    ADD CONSTRAINT meeting_presentations_meeting_id_presenter_id_key UNIQUE (meeting_id, presenter_id);


--
-- Name: meeting_presentations meeting_presentations_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.meeting_presentations
    ADD CONSTRAINT meeting_presentations_pkey PRIMARY KEY (id);


--
-- Name: meetings meetings_lark_node_token_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.meetings
    ADD CONSTRAINT meetings_lark_node_token_key UNIQUE (lark_node_token);


--
-- Name: meetings meetings_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.meetings
    ADD CONSTRAINT meetings_pkey PRIMARY KEY (id);


--
-- Name: member_blocks member_blocks_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.member_blocks
    ADD CONSTRAINT member_blocks_pkey PRIMARY KEY (blocker_id, blocked_id);


--
-- Name: penalties penalties_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.penalties
    ADD CONSTRAINT penalties_pkey PRIMARY KEY (id);


--
-- Name: personal_goals personal_goals_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.personal_goals
    ADD CONSTRAINT personal_goals_pkey PRIMARY KEY (id);


--
-- Name: profiles profiles_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.profiles
    ADD CONSTRAINT profiles_pkey PRIMARY KEY (id);


--
-- Name: push_devices push_devices_expo_token_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.push_devices
    ADD CONSTRAINT push_devices_expo_token_key UNIQUE (expo_token);


--
-- Name: push_devices push_devices_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.push_devices
    ADD CONSTRAINT push_devices_pkey PRIMARY KEY (id);


--
-- Name: seasons seasons_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.seasons
    ADD CONSTRAINT seasons_pkey PRIMARY KEY (id);


--
-- Name: seasons seasons_slug_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.seasons
    ADD CONSTRAINT seasons_slug_key UNIQUE (slug);


--
-- Name: signup_attempts signup_attempts_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.signup_attempts
    ADD CONSTRAINT signup_attempts_pkey PRIMARY KEY (id);


--
-- Name: standings_snapshots standings_snapshots_day_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.standings_snapshots
    ADD CONSTRAINT standings_snapshots_day_key UNIQUE (day);


--
-- Name: standings_snapshots standings_snapshots_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.standings_snapshots
    ADD CONSTRAINT standings_snapshots_pkey PRIMARY KEY (id);


--
-- Name: uploads uploads_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.uploads
    ADD CONSTRAINT uploads_pkey PRIMARY KEY (id);


--
-- Name: whoop_connections whoop_connections_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.whoop_connections
    ADD CONSTRAINT whoop_connections_pkey PRIMARY KEY (user_id);


--
-- Name: whoop_days whoop_days_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.whoop_days
    ADD CONSTRAINT whoop_days_pkey PRIMARY KEY (id);


--
-- Name: whoop_days whoop_days_user_id_day_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.whoop_days
    ADD CONSTRAINT whoop_days_user_id_day_key UNIQUE (user_id, day);


--
-- Name: whoop_journal whoop_journal_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.whoop_journal
    ADD CONSTRAINT whoop_journal_pkey PRIMARY KEY (id);


--
-- Name: whoop_journal whoop_journal_user_id_day_question_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.whoop_journal
    ADD CONSTRAINT whoop_journal_user_id_day_question_key UNIQUE (user_id, day, question);


--
-- Name: whoop_oauth_states whoop_oauth_states_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.whoop_oauth_states
    ADD CONSTRAINT whoop_oauth_states_pkey PRIMARY KEY (state);


--
-- Name: chat_messages_conversation_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX chat_messages_conversation_idx ON public.chat_messages USING btree (user_id, conversation_id, created_at);


--
-- Name: chat_messages_user_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX chat_messages_user_idx ON public.chat_messages USING btree (user_id, created_at DESC);


--
-- Name: chat_reports_created_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX chat_reports_created_idx ON public.chat_reports USING btree (created_at DESC);


--
-- Name: constitution_signatures_user_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX constitution_signatures_user_idx ON public.constitution_signatures USING btree (user_id);


--
-- Name: forum_messages_created_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX forum_messages_created_idx ON public.forum_messages USING btree (created_at DESC);


--
-- Name: gallery_photos_meeting_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX gallery_photos_meeting_idx ON public.gallery_photos USING btree (meeting_id);


--
-- Name: gallery_photos_taken_on_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX gallery_photos_taken_on_idx ON public.gallery_photos USING btree (taken_on DESC);


--
-- Name: goal_checkins_user_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX goal_checkins_user_idx ON public.goal_checkins USING btree (user_id, checked_on DESC);


--
-- Name: goal_progress_goal_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX goal_progress_goal_idx ON public.goal_progress USING btree (goal_id, created_at DESC);


--
-- Name: goals_season_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX goals_season_idx ON public.goals USING btree (season_id);


--
-- Name: kitty_entries_on_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX kitty_entries_on_idx ON public.kitty_entries USING btree (entry_on DESC, created_at DESC);


--
-- Name: meeting_chunks_held_on_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX meeting_chunks_held_on_idx ON public.meeting_chunks USING btree (held_on);


--
-- Name: meeting_chunks_meeting_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX meeting_chunks_meeting_idx ON public.meeting_chunks USING btree (meeting_id);


--
-- Name: meeting_chunks_search_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX meeting_chunks_search_idx ON public.meeting_chunks USING gin (search);


--
-- Name: meeting_docs_meeting_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX meeting_docs_meeting_idx ON public.meeting_doc_sources USING btree (meeting_id);


--
-- Name: meeting_presentations_meeting_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX meeting_presentations_meeting_idx ON public.meeting_presentations USING btree (meeting_id);


--
-- Name: meetings_held_on_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX meetings_held_on_idx ON public.meetings USING btree (held_on);


--
-- Name: member_blocks_blocked_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX member_blocks_blocked_idx ON public.member_blocks USING btree (blocked_id);


--
-- Name: penalties_season_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX penalties_season_idx ON public.penalties USING btree (season_id);


--
-- Name: personal_goals_user_season_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX personal_goals_user_season_idx ON public.personal_goals USING btree (user_id, season_id);


--
-- Name: push_devices_user_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX push_devices_user_idx ON public.push_devices USING btree (user_id);


--
-- Name: signup_attempts_at_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX signup_attempts_at_idx ON public.signup_attempts USING btree (at);


--
-- Name: signup_attempts_ip_at_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX signup_attempts_ip_at_idx ON public.signup_attempts USING btree (ip, at);


--
-- Name: whoop_connections_one_live_whoop_user; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX whoop_connections_one_live_whoop_user ON public.whoop_connections USING btree (whoop_user_id) WHERE ((status = 'connected'::text) AND (whoop_user_id IS NOT NULL));


--
-- Name: whoop_connections_whoop_user_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX whoop_connections_whoop_user_idx ON public.whoop_connections USING btree (whoop_user_id);


--
-- Name: whoop_days_user_day_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX whoop_days_user_day_idx ON public.whoop_days USING btree (user_id, day);


--
-- Name: whoop_journal_user_day_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX whoop_journal_user_day_idx ON public.whoop_journal USING btree (user_id, day);


--
-- Name: constitution_versions constitution_version_stamp; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER constitution_version_stamp BEFORE INSERT ON public.constitution_versions FOR EACH ROW WHEN ((auth.uid() IS NOT NULL)) EXECUTE FUNCTION public.constitution_version_stamp();


--
-- Name: forum_messages forum_messages_update; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER forum_messages_update BEFORE UPDATE ON public.forum_messages FOR EACH ROW EXECUTE FUNCTION public.forum_message_update();


--
-- Name: forum_settings forum_settings_check; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER forum_settings_check BEFORE INSERT OR UPDATE ON public.forum_settings FOR EACH ROW EXECUTE FUNCTION public.forum_settings_check();


--
-- Name: forum_settings forum_settings_coaches_check; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER forum_settings_coaches_check BEFORE INSERT OR UPDATE OF coaches ON public.forum_settings FOR EACH ROW EXECUTE FUNCTION public.forum_settings_coaches_check();


--
-- Name: forum_settings forum_settings_sync_dues; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER forum_settings_sync_dues AFTER UPDATE OF dues_per_forum ON public.forum_settings FOR EACH ROW EXECUTE FUNCTION public.forum_settings_sync_dues();


--
-- Name: goal_checkins goal_checkin_sync; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER goal_checkin_sync AFTER INSERT OR UPDATE OF value ON public.goal_checkins FOR EACH ROW EXECUTE FUNCTION public.goal_checkin_sync();


--
-- Name: goals goals_default_season; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER goals_default_season BEFORE INSERT ON public.goals FOR EACH ROW EXECUTE FUNCTION public.default_season_today();


--
-- Name: kitty_entries kitty_entry_void; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER kitty_entry_void BEFORE UPDATE ON public.kitty_entries FOR EACH ROW EXECUTE FUNCTION public.kitty_entry_void();


--
-- Name: meeting_chunks meeting_chunks_held_on; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER meeting_chunks_held_on BEFORE INSERT OR UPDATE ON public.meeting_chunks FOR EACH ROW EXECUTE FUNCTION public.meeting_chunk_held_on();


--
-- Name: meeting_chunks meeting_chunks_parking_guard; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER meeting_chunks_parking_guard BEFORE INSERT OR UPDATE ON public.meeting_chunks FOR EACH ROW EXECUTE FUNCTION public.meeting_chunk_parking_guard();


--
-- Name: meetings meetings_held_on_cascade; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER meetings_held_on_cascade AFTER UPDATE OF held_on ON public.meetings FOR EACH ROW WHEN ((old.held_on IS DISTINCT FROM new.held_on)) EXECUTE FUNCTION public.meeting_held_on_cascade();


--
-- Name: penalties penalties_default_season; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER penalties_default_season BEFORE INSERT ON public.penalties FOR EACH ROW EXECUTE FUNCTION public.default_season_today();


--
-- Name: chat_messages chat_messages_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.chat_messages
    ADD CONSTRAINT chat_messages_user_id_fkey FOREIGN KEY (user_id) REFERENCES public.profiles(id) ON DELETE CASCADE;


--
-- Name: chat_reports chat_reports_author_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.chat_reports
    ADD CONSTRAINT chat_reports_author_id_fkey FOREIGN KEY (author_id) REFERENCES public.profiles(id) ON DELETE SET NULL;


--
-- Name: chat_reports chat_reports_message_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.chat_reports
    ADD CONSTRAINT chat_reports_message_id_fkey FOREIGN KEY (message_id) REFERENCES public.forum_messages(id) ON DELETE SET NULL;


--
-- Name: chat_reports chat_reports_reporter_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.chat_reports
    ADD CONSTRAINT chat_reports_reporter_id_fkey FOREIGN KEY (reporter_id) REFERENCES public.profiles(id) ON DELETE SET NULL;


--
-- Name: chat_reports chat_reports_resolved_by_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.chat_reports
    ADD CONSTRAINT chat_reports_resolved_by_fkey FOREIGN KEY (resolved_by) REFERENCES public.profiles(id) ON DELETE SET NULL;


--
-- Name: coaching_notes coaching_notes_author_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.coaching_notes
    ADD CONSTRAINT coaching_notes_author_id_fkey FOREIGN KEY (author_id) REFERENCES public.profiles(id) ON DELETE CASCADE;


--
-- Name: coaching_notes coaching_notes_goal_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.coaching_notes
    ADD CONSTRAINT coaching_notes_goal_id_fkey FOREIGN KEY (goal_id) REFERENCES public.goals(id) ON DELETE CASCADE;


--
-- Name: constitution_signatures constitution_signatures_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.constitution_signatures
    ADD CONSTRAINT constitution_signatures_user_id_fkey FOREIGN KEY (user_id) REFERENCES public.profiles(id) ON DELETE CASCADE;


--
-- Name: constitution_signatures constitution_signatures_version_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.constitution_signatures
    ADD CONSTRAINT constitution_signatures_version_id_fkey FOREIGN KEY (version_id) REFERENCES public.constitution_versions(id) ON DELETE RESTRICT;


--
-- Name: constitution_versions constitution_versions_published_by_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.constitution_versions
    ADD CONSTRAINT constitution_versions_published_by_fkey FOREIGN KEY (published_by) REFERENCES public.profiles(id) ON DELETE SET NULL;


--
-- Name: contest_fines contest_fines_kitty_entry_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.contest_fines
    ADD CONSTRAINT contest_fines_kitty_entry_id_fkey FOREIGN KEY (kitty_entry_id) REFERENCES public.kitty_entries(id) ON DELETE SET NULL;


--
-- Name: contest_fines contest_fines_season_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.contest_fines
    ADD CONSTRAINT contest_fines_season_id_fkey FOREIGN KEY (season_id) REFERENCES public.seasons(id) ON DELETE CASCADE;


--
-- Name: contest_fines contest_fines_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.contest_fines
    ADD CONSTRAINT contest_fines_user_id_fkey FOREIGN KEY (user_id) REFERENCES public.profiles(id) ON DELETE CASCADE;


--
-- Name: forum_messages forum_messages_author_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.forum_messages
    ADD CONSTRAINT forum_messages_author_id_fkey FOREIGN KEY (author_id) REFERENCES public.profiles(id) ON DELETE CASCADE;


--
-- Name: forum_messages forum_messages_photo_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.forum_messages
    ADD CONSTRAINT forum_messages_photo_id_fkey FOREIGN KEY (photo_id) REFERENCES public.gallery_photos(id) ON DELETE SET NULL;


--
-- Name: forum_messages forum_messages_reply_to_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.forum_messages
    ADD CONSTRAINT forum_messages_reply_to_fkey FOREIGN KEY (reply_to) REFERENCES public.forum_messages(id) ON DELETE SET NULL;


--
-- Name: forum_read_marks forum_read_marks_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.forum_read_marks
    ADD CONSTRAINT forum_read_marks_user_id_fkey FOREIGN KEY (user_id) REFERENCES public.profiles(id) ON DELETE CASCADE;


--
-- Name: forum_roles forum_roles_member_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.forum_roles
    ADD CONSTRAINT forum_roles_member_id_fkey FOREIGN KEY (member_id) REFERENCES public.profiles(id) ON DELETE CASCADE;


--
-- Name: forum_settings forum_settings_updated_by_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.forum_settings
    ADD CONSTRAINT forum_settings_updated_by_fkey FOREIGN KEY (updated_by) REFERENCES public.profiles(id) ON DELETE SET NULL;


--
-- Name: gallery_photos gallery_photos_meeting_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.gallery_photos
    ADD CONSTRAINT gallery_photos_meeting_id_fkey FOREIGN KEY (meeting_id) REFERENCES public.meetings(id) ON DELETE SET NULL;


--
-- Name: gallery_photos gallery_photos_uploaded_by_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.gallery_photos
    ADD CONSTRAINT gallery_photos_uploaded_by_fkey FOREIGN KEY (uploaded_by) REFERENCES public.profiles(id) ON DELETE CASCADE;


--
-- Name: goal_checkins goal_checkins_goal_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.goal_checkins
    ADD CONSTRAINT goal_checkins_goal_id_fkey FOREIGN KEY (goal_id) REFERENCES public.goals(id) ON DELETE CASCADE;


--
-- Name: goal_checkins goal_checkins_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.goal_checkins
    ADD CONSTRAINT goal_checkins_user_id_fkey FOREIGN KEY (user_id) REFERENCES public.profiles(id) ON DELETE CASCADE;


--
-- Name: goal_progress goal_progress_goal_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.goal_progress
    ADD CONSTRAINT goal_progress_goal_id_fkey FOREIGN KEY (goal_id) REFERENCES public.goals(id) ON DELETE CASCADE;


--
-- Name: goals goals_coach_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.goals
    ADD CONSTRAINT goals_coach_id_fkey FOREIGN KEY (coach_id) REFERENCES public.profiles(id) ON DELETE SET NULL;


--
-- Name: goals goals_season_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.goals
    ADD CONSTRAINT goals_season_id_fkey FOREIGN KEY (season_id) REFERENCES public.seasons(id);


--
-- Name: goals goals_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.goals
    ADD CONSTRAINT goals_user_id_fkey FOREIGN KEY (user_id) REFERENCES public.profiles(id) ON DELETE CASCADE;


--
-- Name: journal_analyses journal_analyses_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.journal_analyses
    ADD CONSTRAINT journal_analyses_user_id_fkey FOREIGN KEY (user_id) REFERENCES public.profiles(id) ON DELETE CASCADE;


--
-- Name: kitty_entries kitty_entries_created_by_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.kitty_entries
    ADD CONSTRAINT kitty_entries_created_by_fkey FOREIGN KEY (created_by) REFERENCES public.profiles(id) ON DELETE SET NULL;


--
-- Name: kitty_entries kitty_entries_meeting_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.kitty_entries
    ADD CONSTRAINT kitty_entries_meeting_id_fkey FOREIGN KEY (meeting_id) REFERENCES public.meetings(id) ON DELETE SET NULL;


--
-- Name: kitty_entries kitty_entries_member_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.kitty_entries
    ADD CONSTRAINT kitty_entries_member_id_fkey FOREIGN KEY (member_id) REFERENCES public.profiles(id) ON DELETE SET NULL;


--
-- Name: kitty_entries kitty_entries_voided_by_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.kitty_entries
    ADD CONSTRAINT kitty_entries_voided_by_fkey FOREIGN KEY (voided_by) REFERENCES public.profiles(id) ON DELETE SET NULL;


--
-- Name: kitty_settings kitty_settings_treasurer_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.kitty_settings
    ADD CONSTRAINT kitty_settings_treasurer_id_fkey FOREIGN KEY (treasurer_id) REFERENCES public.profiles(id) ON DELETE SET NULL;


--
-- Name: meeting_agenda_items meeting_agenda_items_meeting_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.meeting_agenda_items
    ADD CONSTRAINT meeting_agenda_items_meeting_id_fkey FOREIGN KEY (meeting_id) REFERENCES public.meetings(id) ON DELETE CASCADE;


--
-- Name: meeting_agenda_items meeting_agenda_items_owner_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.meeting_agenda_items
    ADD CONSTRAINT meeting_agenda_items_owner_id_fkey FOREIGN KEY (owner_id) REFERENCES public.profiles(id) ON DELETE SET NULL;


--
-- Name: meeting_chunks meeting_chunks_meeting_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.meeting_chunks
    ADD CONSTRAINT meeting_chunks_meeting_id_fkey FOREIGN KEY (meeting_id) REFERENCES public.meetings(id) ON DELETE CASCADE;


--
-- Name: meeting_doc_sources meeting_docs_meeting_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.meeting_doc_sources
    ADD CONSTRAINT meeting_docs_meeting_id_fkey FOREIGN KEY (meeting_id) REFERENCES public.meetings(id) ON DELETE CASCADE;


--
-- Name: meeting_planners meeting_planners_meeting_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.meeting_planners
    ADD CONSTRAINT meeting_planners_meeting_id_fkey FOREIGN KEY (meeting_id) REFERENCES public.meetings(id) ON DELETE CASCADE;


--
-- Name: meeting_planners meeting_planners_member_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.meeting_planners
    ADD CONSTRAINT meeting_planners_member_id_fkey FOREIGN KEY (member_id) REFERENCES public.profiles(id) ON DELETE CASCADE;


--
-- Name: meeting_presentations meeting_presentations_coach_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.meeting_presentations
    ADD CONSTRAINT meeting_presentations_coach_id_fkey FOREIGN KEY (coach_id) REFERENCES public.profiles(id) ON DELETE SET NULL;


--
-- Name: meeting_presentations meeting_presentations_meeting_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.meeting_presentations
    ADD CONSTRAINT meeting_presentations_meeting_id_fkey FOREIGN KEY (meeting_id) REFERENCES public.meetings(id) ON DELETE CASCADE;


--
-- Name: meeting_presentations meeting_presentations_presenter_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.meeting_presentations
    ADD CONSTRAINT meeting_presentations_presenter_id_fkey FOREIGN KEY (presenter_id) REFERENCES public.profiles(id) ON DELETE CASCADE;


--
-- Name: meetings meetings_host_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.meetings
    ADD CONSTRAINT meetings_host_id_fkey FOREIGN KEY (host_id) REFERENCES public.profiles(id) ON DELETE SET NULL;


--
-- Name: member_blocks member_blocks_blocked_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.member_blocks
    ADD CONSTRAINT member_blocks_blocked_id_fkey FOREIGN KEY (blocked_id) REFERENCES public.profiles(id) ON DELETE CASCADE;


--
-- Name: member_blocks member_blocks_blocker_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.member_blocks
    ADD CONSTRAINT member_blocks_blocker_id_fkey FOREIGN KEY (blocker_id) REFERENCES public.profiles(id) ON DELETE CASCADE;


--
-- Name: penalties penalties_season_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.penalties
    ADD CONSTRAINT penalties_season_id_fkey FOREIGN KEY (season_id) REFERENCES public.seasons(id);


--
-- Name: penalties penalties_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.penalties
    ADD CONSTRAINT penalties_user_id_fkey FOREIGN KEY (user_id) REFERENCES public.profiles(id) ON DELETE CASCADE;


--
-- Name: personal_goals personal_goals_season_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.personal_goals
    ADD CONSTRAINT personal_goals_season_id_fkey FOREIGN KEY (season_id) REFERENCES public.seasons(id);


--
-- Name: personal_goals personal_goals_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.personal_goals
    ADD CONSTRAINT personal_goals_user_id_fkey FOREIGN KEY (user_id) REFERENCES public.profiles(id) ON DELETE CASCADE;


--
-- Name: profiles profiles_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.profiles
    ADD CONSTRAINT profiles_id_fkey FOREIGN KEY (id) REFERENCES auth.users(id) ON DELETE CASCADE;


--
-- Name: push_devices push_devices_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.push_devices
    ADD CONSTRAINT push_devices_user_id_fkey FOREIGN KEY (user_id) REFERENCES public.profiles(id) ON DELETE CASCADE;


--
-- Name: uploads uploads_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.uploads
    ADD CONSTRAINT uploads_user_id_fkey FOREIGN KEY (user_id) REFERENCES public.profiles(id) ON DELETE CASCADE;


--
-- Name: whoop_connections whoop_connections_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.whoop_connections
    ADD CONSTRAINT whoop_connections_user_id_fkey FOREIGN KEY (user_id) REFERENCES public.profiles(id) ON DELETE CASCADE;


--
-- Name: whoop_days whoop_days_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.whoop_days
    ADD CONSTRAINT whoop_days_user_id_fkey FOREIGN KEY (user_id) REFERENCES public.profiles(id) ON DELETE CASCADE;


--
-- Name: whoop_journal whoop_journal_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.whoop_journal
    ADD CONSTRAINT whoop_journal_user_id_fkey FOREIGN KEY (user_id) REFERENCES public.profiles(id) ON DELETE CASCADE;


--
-- Name: whoop_oauth_states whoop_oauth_states_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.whoop_oauth_states
    ADD CONSTRAINT whoop_oauth_states_user_id_fkey FOREIGN KEY (user_id) REFERENCES public.profiles(id) ON DELETE CASCADE;


--
-- Name: meeting_doc_sources agenda docs admin delete; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "agenda docs admin delete" ON public.meeting_doc_sources FOR DELETE TO authenticated USING (public.is_forum_admin());


--
-- Name: meeting_doc_sources agenda docs admin insert; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "agenda docs admin insert" ON public.meeting_doc_sources FOR INSERT TO authenticated WITH CHECK ((public.is_forum_admin() AND (EXISTS ( SELECT 1
   FROM public.meetings m
  WHERE ((m.id = meeting_doc_sources.meeting_id) AND public.can_see_date(m.held_on))))));


--
-- Name: meeting_doc_sources agenda docs admin update; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "agenda docs admin update" ON public.meeting_doc_sources FOR UPDATE TO authenticated USING (public.is_forum_admin()) WITH CHECK ((public.is_forum_admin() AND (EXISTS ( SELECT 1
   FROM public.meetings m
  WHERE ((m.id = meeting_doc_sources.meeting_id) AND public.can_see_date(m.held_on))))));


--
-- Name: meeting_agenda_items agenda items admin delete; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "agenda items admin delete" ON public.meeting_agenda_items FOR DELETE TO authenticated USING (public.is_forum_admin());


--
-- Name: meeting_agenda_items agenda items admin insert; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "agenda items admin insert" ON public.meeting_agenda_items FOR INSERT TO authenticated WITH CHECK (public.is_forum_admin());


--
-- Name: meeting_agenda_items agenda items admin update; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "agenda items admin update" ON public.meeting_agenda_items FOR UPDATE TO authenticated USING (public.is_forum_admin()) WITH CHECK (public.is_forum_admin());


--
-- Name: meeting_agenda_items agenda items from join date; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "agenda items from join date" ON public.meeting_agenda_items FOR SELECT TO authenticated USING ((EXISTS ( SELECT 1
   FROM public.meetings m
  WHERE ((m.id = meeting_agenda_items.meeting_id) AND public.can_see_date(m.held_on)))));


--
-- Name: member_blocks blocks own add; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "blocks own add" ON public.member_blocks FOR INSERT TO authenticated WITH CHECK (((blocker_id = ( SELECT auth.uid() AS uid)) AND public.is_active_member()));


--
-- Name: member_blocks blocks own read; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "blocks own read" ON public.member_blocks FOR SELECT TO authenticated USING ((blocker_id = ( SELECT auth.uid() AS uid)));


--
-- Name: member_blocks blocks own remove; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "blocks own remove" ON public.member_blocks FOR DELETE TO authenticated USING ((blocker_id = ( SELECT auth.uid() AS uid)));


--
-- Name: forum_messages chat admin delete; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "chat admin delete" ON public.forum_messages FOR UPDATE TO authenticated USING ((public.is_forum_admin() AND (deleted_at IS NULL) AND public.can_see_date(sent_on))) WITH CHECK ((public.is_forum_admin() AND (deleted_at IS NOT NULL)));


--
-- Name: forum_messages chat edit own; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "chat edit own" ON public.forum_messages FOR UPDATE TO authenticated USING (((author_id = ( SELECT auth.uid() AS uid)) AND public.is_active_member() AND (deleted_at IS NULL))) WITH CHECK ((author_id = ( SELECT auth.uid() AS uid)));


--
-- Name: forum_messages chat for members; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "chat for members" ON public.forum_messages FOR SELECT TO authenticated USING (public.is_active_member());


--
-- Name: chat_messages chat own delete; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "chat own delete" ON public.chat_messages FOR DELETE TO authenticated USING ((user_id = ( SELECT auth.uid() AS uid)));


--
-- Name: chat_messages chat own insert; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "chat own insert" ON public.chat_messages FOR INSERT TO authenticated WITH CHECK (((user_id = ( SELECT auth.uid() AS uid)) AND public.is_active_member()));


--
-- Name: chat_messages chat own read; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "chat own read" ON public.chat_messages FOR SELECT TO authenticated USING (((user_id = ( SELECT auth.uid() AS uid)) AND public.is_active_member()));


--
-- Name: forum_messages chat post as yourself; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "chat post as yourself" ON public.forum_messages FOR INSERT TO authenticated WITH CHECK (((author_id = ( SELECT auth.uid() AS uid)) AND public.is_active_member() AND public.can_see_date(sent_on) AND ((photo_id IS NULL) OR (EXISTS ( SELECT 1
   FROM public.gallery_photos p
  WHERE (p.id = forum_messages.photo_id)))) AND ((reply_to IS NULL) OR (EXISTS ( SELECT 1
   FROM public.forum_messages m
  WHERE (m.id = forum_messages.reply_to))))));


--
-- Name: chat_reports chat reports for admins; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "chat reports for admins" ON public.chat_reports FOR SELECT TO authenticated USING (public.is_forum_admin());


--
-- Name: chat_messages; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.chat_messages ENABLE ROW LEVEL SECURITY;

--
-- Name: chat_reports; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.chat_reports ENABLE ROW LEVEL SECURITY;

--
-- Name: goal_checkins checkins add own; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "checkins add own" ON public.goal_checkins FOR INSERT TO authenticated WITH CHECK (((user_id = ( SELECT auth.uid() AS uid)) AND public.can_check_in(goal_id, checked_on)));


--
-- Name: goal_checkins checkins edit own today; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "checkins edit own today" ON public.goal_checkins FOR UPDATE TO authenticated USING (((user_id = ( SELECT auth.uid() AS uid)) AND public.can_check_in(goal_id, checked_on))) WITH CHECK (((user_id = ( SELECT auth.uid() AS uid)) AND public.can_check_in(goal_id, checked_on)));


--
-- Name: goal_checkins checkins in visible seasons; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "checkins in visible seasons" ON public.goal_checkins FOR SELECT TO authenticated USING ((public.is_active_member() AND (EXISTS ( SELECT 1
   FROM public.goals g
  WHERE ((g.id = goal_checkins.goal_id) AND public.can_see_season(g.season_id))))));


--
-- Name: meeting_chunks chunks from join date; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "chunks from join date" ON public.meeting_chunks FOR SELECT TO authenticated USING ((public.can_see_date(held_on) AND ((visible_from IS NULL) OR public.can_see_date(visible_from))));


--
-- Name: coaching_notes; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.coaching_notes ENABLE ROW LEVEL SECURITY;

--
-- Name: constitution_versions constitution admin publish; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "constitution admin publish" ON public.constitution_versions FOR INSERT TO authenticated WITH CHECK ((public.is_forum_admin() AND (version = (COALESCE(( SELECT max(v.version) AS max
   FROM public.constitution_versions v), 0) + 1))));


--
-- Name: constitution_versions constitution read; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "constitution read" ON public.constitution_versions FOR SELECT TO authenticated USING (public.is_active_member());


--
-- Name: constitution_signatures constitution sign as yourself; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "constitution sign as yourself" ON public.constitution_signatures FOR INSERT TO authenticated WITH CHECK (((user_id = ( SELECT auth.uid() AS uid)) AND public.is_active_member() AND (EXISTS ( SELECT 1
   FROM public.constitution_versions v
  WHERE ((v.id = constitution_signatures.version_id) AND (v.sha256 = constitution_signatures.sha256_shown) AND (v.version = ( SELECT max(x.version) AS max
           FROM public.constitution_versions x)))))));


--
-- Name: constitution_signatures constitution signatures read; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "constitution signatures read" ON public.constitution_signatures FOR SELECT TO authenticated USING (public.is_active_member());


--
-- Name: constitution_signatures; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.constitution_signatures ENABLE ROW LEVEL SECURITY;

--
-- Name: constitution_versions; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.constitution_versions ENABLE ROW LEVEL SECURITY;

--
-- Name: contest_fines; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.contest_fines ENABLE ROW LEVEL SECURITY;

--
-- Name: meeting_doc_sources docs from join date; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "docs from join date" ON public.meeting_doc_sources FOR SELECT TO authenticated USING ((EXISTS ( SELECT 1
   FROM public.meetings m
  WHERE ((m.id = meeting_doc_sources.meeting_id) AND public.can_see_date(m.held_on)))));


--
-- Name: contest_fines fines in visible seasons; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "fines in visible seasons" ON public.contest_fines FOR SELECT TO authenticated USING ((public.is_active_member() AND public.can_see_season(season_id)));


--
-- Name: forum_settings forum settings admin; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "forum settings admin" ON public.forum_settings FOR UPDATE TO authenticated USING (public.is_forum_admin()) WITH CHECK (public.is_forum_admin());


--
-- Name: forum_settings forum settings read; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "forum settings read" ON public.forum_settings FOR SELECT TO authenticated USING (public.is_active_member());


--
-- Name: forum_messages; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.forum_messages ENABLE ROW LEVEL SECURITY;

--
-- Name: forum_read_marks; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.forum_read_marks ENABLE ROW LEVEL SECURITY;

--
-- Name: forum_roles; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.forum_roles ENABLE ROW LEVEL SECURITY;

--
-- Name: forum_settings; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.forum_settings ENABLE ROW LEVEL SECURITY;

--
-- Name: gallery_photos gallery delete own or admin; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "gallery delete own or admin" ON public.gallery_photos FOR DELETE TO authenticated USING ((((uploaded_by = ( SELECT auth.uid() AS uid)) OR public.is_forum_admin()) AND public.is_active_member()));


--
-- Name: gallery_photos gallery for members; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "gallery for members" ON public.gallery_photos FOR SELECT TO authenticated USING (public.is_active_member());


--
-- Name: gallery_photos gallery insert own; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "gallery insert own" ON public.gallery_photos FOR INSERT TO authenticated WITH CHECK (((uploaded_by = ( SELECT auth.uid() AS uid)) AND public.is_active_member() AND public.can_see_date(taken_on) AND ((meeting_id IS NULL) OR (EXISTS ( SELECT 1
   FROM public.meetings m
  WHERE (m.id = gallery_photos.meeting_id))))));


--
-- Name: gallery_photos gallery update own or admin; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "gallery update own or admin" ON public.gallery_photos FOR UPDATE TO authenticated USING ((((uploaded_by = ( SELECT auth.uid() AS uid)) OR public.is_forum_admin()) AND public.can_see_date(taken_on))) WITH CHECK ((((uploaded_by = ( SELECT auth.uid() AS uid)) OR public.is_forum_admin()) AND public.can_see_date(taken_on) AND ((meeting_id IS NULL) OR (EXISTS ( SELECT 1
   FROM public.meetings m
  WHERE (m.id = gallery_photos.meeting_id))))));


--
-- Name: gallery_photos; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.gallery_photos ENABLE ROW LEVEL SECURITY;

--
-- Name: goal_checkins; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.goal_checkins ENABLE ROW LEVEL SECURITY;

--
-- Name: goal_progress; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.goal_progress ENABLE ROW LEVEL SECURITY;

--
-- Name: goals; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.goals ENABLE ROW LEVEL SECURITY;

--
-- Name: goals goals in visible seasons; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "goals in visible seasons" ON public.goals FOR SELECT TO authenticated USING ((public.is_active_member() AND public.can_see_season(season_id)));


--
-- Name: goals goals insert own; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "goals insert own" ON public.goals FOR INSERT TO authenticated WITH CHECK (((user_id = ( SELECT auth.uid() AS uid)) AND public.is_active_member() AND public.can_see_season(season_id)));


--
-- Name: goals goals update own; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "goals update own" ON public.goals FOR UPDATE TO authenticated USING (((user_id = ( SELECT auth.uid() AS uid)) AND public.is_active_member() AND public.can_see_season(season_id))) WITH CHECK (((user_id = ( SELECT auth.uid() AS uid)) AND public.can_see_season(season_id)));


--
-- Name: journal_analyses journal analyses read own; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "journal analyses read own" ON public.journal_analyses FOR SELECT TO authenticated USING (((user_id = ( SELECT auth.uid() AS uid)) AND public.is_active_member()));


--
-- Name: whoop_journal journal own; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "journal own" ON public.whoop_journal TO authenticated USING (((user_id = ( SELECT auth.uid() AS uid)) AND public.is_active_member())) WITH CHECK (((user_id = ( SELECT auth.uid() AS uid)) AND public.is_active_member()));


--
-- Name: journal_analyses; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.journal_analyses ENABLE ROW LEVEL SECURITY;

--
-- Name: kitty_entries kitty add as yourself; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "kitty add as yourself" ON public.kitty_entries FOR INSERT TO authenticated WITH CHECK (((created_by = ( SELECT auth.uid() AS uid)) AND (voided_at IS NULL) AND public.is_active_member() AND public.can_see_date(entry_on)));


--
-- Name: kitty_entries kitty read for members; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "kitty read for members" ON public.kitty_entries FOR SELECT TO authenticated USING (public.is_active_member());


--
-- Name: kitty_settings kitty settings admin; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "kitty settings admin" ON public.kitty_settings FOR UPDATE TO authenticated USING (public.is_forum_admin()) WITH CHECK (public.is_forum_admin());


--
-- Name: kitty_settings kitty settings read; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "kitty settings read" ON public.kitty_settings FOR SELECT TO authenticated USING (public.is_active_member());


--
-- Name: kitty_entries kitty void; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "kitty void" ON public.kitty_entries FOR UPDATE TO authenticated USING ((public.is_active_member() AND (voided_at IS NULL) AND public.can_see_date(entry_on))) WITH CHECK ((voided_at IS NOT NULL));


--
-- Name: kitty_entries; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.kitty_entries ENABLE ROW LEVEL SECURITY;

--
-- Name: kitty_settings; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.kitty_settings ENABLE ROW LEVEL SECURITY;

--
-- Name: library_docs library admin delete; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "library admin delete" ON public.library_docs FOR DELETE TO authenticated USING (public.is_forum_admin());


--
-- Name: library_docs library admin insert; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "library admin insert" ON public.library_docs FOR INSERT TO authenticated WITH CHECK (public.is_forum_admin());


--
-- Name: library_docs library admin update; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "library admin update" ON public.library_docs FOR UPDATE TO authenticated USING (public.is_forum_admin()) WITH CHECK (public.is_forum_admin());


--
-- Name: library_docs library by audience; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "library by audience" ON public.library_docs FOR SELECT TO authenticated USING ((public.is_active_member() AND ((audience = 'all'::text) OR ((audience = 'founding'::text) AND public.is_founding_member()))));


--
-- Name: library_docs; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.library_docs ENABLE ROW LEVEL SECURITY;

--
-- Name: meeting_agenda_items; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.meeting_agenda_items ENABLE ROW LEVEL SECURITY;

--
-- Name: meeting_chunks; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.meeting_chunks ENABLE ROW LEVEL SECURITY;

--
-- Name: meeting_doc_sources; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.meeting_doc_sources ENABLE ROW LEVEL SECURITY;

--
-- Name: meeting_planners; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.meeting_planners ENABLE ROW LEVEL SECURITY;

--
-- Name: meeting_presentations; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.meeting_presentations ENABLE ROW LEVEL SECURITY;

--
-- Name: meetings; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.meetings ENABLE ROW LEVEL SECURITY;

--
-- Name: meetings meetings admin delete; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "meetings admin delete" ON public.meetings FOR DELETE TO authenticated USING (public.is_forum_admin());


--
-- Name: meetings meetings admin insert; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "meetings admin insert" ON public.meetings FOR INSERT TO authenticated WITH CHECK (public.is_forum_admin());


--
-- Name: meetings meetings admin update; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "meetings admin update" ON public.meetings FOR UPDATE TO authenticated USING (public.is_forum_admin()) WITH CHECK (public.is_forum_admin());


--
-- Name: meetings meetings from join date; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "meetings from join date" ON public.meetings FOR SELECT TO authenticated USING (public.can_see_date(held_on));


--
-- Name: member_blocks; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.member_blocks ENABLE ROW LEVEL SECURITY;

--
-- Name: coaching_notes notes insert as author; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "notes insert as author" ON public.coaching_notes FOR INSERT TO authenticated WITH CHECK (((author_id = ( SELECT auth.uid() AS uid)) AND public.is_active_member() AND (EXISTS ( SELECT 1
   FROM public.goals g
  WHERE ((g.id = coaching_notes.goal_id) AND public.can_see_season(g.season_id) AND ((g.user_id = ( SELECT auth.uid() AS uid)) OR (g.coach_id = ( SELECT auth.uid() AS uid))))))));


--
-- Name: coaching_notes notes read own or coach; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "notes read own or coach" ON public.coaching_notes FOR SELECT TO authenticated USING ((public.is_active_member() AND public.can_see_date((created_at)::date) AND (EXISTS ( SELECT 1
   FROM public.goals g
  WHERE ((g.id = coaching_notes.goal_id) AND public.can_see_season(g.season_id) AND ((g.user_id = ( SELECT auth.uid() AS uid)) OR (g.coach_id = ( SELECT auth.uid() AS uid)) OR public.is_forum_admin()))))));


--
-- Name: penalties; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.penalties ENABLE ROW LEVEL SECURITY;

--
-- Name: penalties penalties in visible seasons; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "penalties in visible seasons" ON public.penalties FOR SELECT TO authenticated USING ((public.is_active_member() AND public.can_see_season(season_id)));


--
-- Name: personal_goals personal add own; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "personal add own" ON public.personal_goals FOR INSERT TO authenticated WITH CHECK (((user_id = ( SELECT auth.uid() AS uid)) AND public.is_active_member() AND (season_id IS NOT NULL) AND public.is_open_season(season_id)));


--
-- Name: personal_goals personal delete own; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "personal delete own" ON public.personal_goals FOR DELETE TO authenticated USING (((user_id = ( SELECT auth.uid() AS uid)) AND public.is_active_member()));


--
-- Name: personal_goals personal edit own; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "personal edit own" ON public.personal_goals FOR UPDATE TO authenticated USING (((user_id = ( SELECT auth.uid() AS uid)) AND public.is_active_member())) WITH CHECK (((user_id = ( SELECT auth.uid() AS uid)) AND ((season_id IS NULL) OR public.can_see_season(season_id))));


--
-- Name: personal_goals personal read own; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "personal read own" ON public.personal_goals FOR SELECT TO authenticated USING (((user_id = ( SELECT auth.uid() AS uid)) AND public.is_active_member()));


--
-- Name: personal_goals; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.personal_goals ENABLE ROW LEVEL SECURITY;

--
-- Name: meeting_planners planners admin delete; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "planners admin delete" ON public.meeting_planners FOR DELETE TO authenticated USING (public.is_forum_admin());


--
-- Name: meeting_planners planners admin insert; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "planners admin insert" ON public.meeting_planners FOR INSERT TO authenticated WITH CHECK (public.is_forum_admin());


--
-- Name: meeting_planners planners from join date; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "planners from join date" ON public.meeting_planners FOR SELECT TO authenticated USING ((EXISTS ( SELECT 1
   FROM public.meetings m
  WHERE ((m.id = meeting_planners.meeting_id) AND public.can_see_date(m.held_on)))));


--
-- Name: meeting_presentations presentations admin delete; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "presentations admin delete" ON public.meeting_presentations FOR DELETE TO authenticated USING (public.is_forum_admin());


--
-- Name: meeting_presentations presentations admin insert; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "presentations admin insert" ON public.meeting_presentations FOR INSERT TO authenticated WITH CHECK (public.is_forum_admin());


--
-- Name: meeting_presentations presentations admin update; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "presentations admin update" ON public.meeting_presentations FOR UPDATE TO authenticated USING (public.is_forum_admin()) WITH CHECK (public.is_forum_admin());


--
-- Name: meeting_presentations presentations from join date; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "presentations from join date" ON public.meeting_presentations FOR SELECT TO authenticated USING ((EXISTS ( SELECT 1
   FROM public.meetings m
  WHERE ((m.id = meeting_presentations.meeting_id) AND public.can_see_date(m.held_on)))));


--
-- Name: profiles; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.profiles ENABLE ROW LEVEL SECURITY;

--
-- Name: profiles profiles read; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "profiles read" ON public.profiles FOR SELECT TO authenticated USING (((id = ( SELECT auth.uid() AS uid)) OR public.is_active_member()));


--
-- Name: profiles profiles update own; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "profiles update own" ON public.profiles FOR UPDATE TO authenticated USING ((id = ( SELECT auth.uid() AS uid))) WITH CHECK ((id = ( SELECT auth.uid() AS uid)));


--
-- Name: goal_progress progress insert own; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "progress insert own" ON public.goal_progress FOR INSERT TO authenticated WITH CHECK ((public.is_active_member() AND (EXISTS ( SELECT 1
   FROM public.goals g
  WHERE ((g.id = goal_progress.goal_id) AND (g.user_id = ( SELECT auth.uid() AS uid)) AND public.can_see_season(g.season_id))))));


--
-- Name: goal_progress progress read own or coach; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "progress read own or coach" ON public.goal_progress FOR SELECT TO authenticated USING ((public.is_active_member() AND (EXISTS ( SELECT 1
   FROM public.goals g
  WHERE ((g.id = goal_progress.goal_id) AND public.can_see_season(g.season_id) AND ((g.user_id = ( SELECT auth.uid() AS uid)) OR (g.coach_id = ( SELECT auth.uid() AS uid)) OR public.is_forum_admin()))))));


--
-- Name: push_devices push devices own delete; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "push devices own delete" ON public.push_devices FOR DELETE TO authenticated USING ((user_id = ( SELECT auth.uid() AS uid)));


--
-- Name: push_devices push devices own insert; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "push devices own insert" ON public.push_devices FOR INSERT TO authenticated WITH CHECK (((user_id = ( SELECT auth.uid() AS uid)) AND public.is_active_member()));


--
-- Name: push_devices push devices own read; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "push devices own read" ON public.push_devices FOR SELECT TO authenticated USING (((user_id = ( SELECT auth.uid() AS uid)) AND public.is_active_member()));


--
-- Name: push_devices push devices own update; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "push devices own update" ON public.push_devices FOR UPDATE TO authenticated USING (((user_id = ( SELECT auth.uid() AS uid)) AND public.is_active_member())) WITH CHECK ((user_id = ( SELECT auth.uid() AS uid)));


--
-- Name: push_devices; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.push_devices ENABLE ROW LEVEL SECURITY;

--
-- Name: forum_read_marks read marks own; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "read marks own" ON public.forum_read_marks TO authenticated USING (((user_id = ( SELECT auth.uid() AS uid)) AND public.is_active_member())) WITH CHECK (((user_id = ( SELECT auth.uid() AS uid)) AND public.is_active_member()));


--
-- Name: forum_roles roles admin delete; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "roles admin delete" ON public.forum_roles FOR DELETE TO authenticated USING (public.is_forum_admin());


--
-- Name: forum_roles roles admin insert; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "roles admin insert" ON public.forum_roles FOR INSERT TO authenticated WITH CHECK (public.is_forum_admin());


--
-- Name: forum_roles roles admin update; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "roles admin update" ON public.forum_roles FOR UPDATE TO authenticated USING (public.is_forum_admin()) WITH CHECK (public.is_forum_admin());


--
-- Name: forum_roles roles for active members; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "roles for active members" ON public.forum_roles FOR SELECT TO authenticated USING (public.is_active_member());


--
-- Name: seasons; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.seasons ENABLE ROW LEVEL SECURITY;

--
-- Name: seasons seasons admin insert; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "seasons admin insert" ON public.seasons FOR INSERT TO authenticated WITH CHECK (public.is_forum_admin());


--
-- Name: seasons seasons admin update; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "seasons admin update" ON public.seasons FOR UPDATE TO authenticated USING (public.is_forum_admin()) WITH CHECK (public.is_forum_admin());


--
-- Name: seasons seasons visible; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "seasons visible" ON public.seasons FOR SELECT TO authenticated USING (public.can_see_season(id));


--
-- Name: signup_attempts; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.signup_attempts ENABLE ROW LEVEL SECURITY;

--
-- Name: standings_snapshots snapshots in visible seasons; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "snapshots in visible seasons" ON public.standings_snapshots FOR SELECT TO authenticated USING ((public.is_active_member() AND public.can_see_season(public.season_of(day))));


--
-- Name: standings_snapshots; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.standings_snapshots ENABLE ROW LEVEL SECURITY;

--
-- Name: uploads; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.uploads ENABLE ROW LEVEL SECURITY;

--
-- Name: uploads uploads own; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "uploads own" ON public.uploads TO authenticated USING (((user_id = ( SELECT auth.uid() AS uid)) AND public.is_active_member())) WITH CHECK (((user_id = ( SELECT auth.uid() AS uid)) AND public.is_active_member()));


--
-- Name: whoop_connections whoop connection read own; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "whoop connection read own" ON public.whoop_connections FOR SELECT TO authenticated USING (((( SELECT auth.uid() AS uid) = user_id) AND public.is_active_member()));


--
-- Name: whoop_days whoop delete own; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "whoop delete own" ON public.whoop_days FOR DELETE TO authenticated USING (((user_id = ( SELECT auth.uid() AS uid)) AND public.is_active_member()));


--
-- Name: whoop_days whoop insert own; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "whoop insert own" ON public.whoop_days FOR INSERT TO authenticated WITH CHECK (((user_id = ( SELECT auth.uid() AS uid)) AND public.is_active_member()));


--
-- Name: whoop_days whoop read; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "whoop read" ON public.whoop_days FOR SELECT TO authenticated USING ((public.is_active_member() AND ((user_id = ( SELECT auth.uid() AS uid)) OR public.can_see_season(public.season_of(day)))));


--
-- Name: whoop_days whoop update own; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "whoop update own" ON public.whoop_days FOR UPDATE TO authenticated USING (((user_id = ( SELECT auth.uid() AS uid)) AND public.is_active_member())) WITH CHECK ((user_id = ( SELECT auth.uid() AS uid)));


--
-- Name: whoop_connections; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.whoop_connections ENABLE ROW LEVEL SECURITY;

--
-- Name: whoop_days; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.whoop_days ENABLE ROW LEVEL SECURITY;

--
-- Name: whoop_journal; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.whoop_journal ENABLE ROW LEVEL SECURITY;

--
-- Name: whoop_oauth_states; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.whoop_oauth_states ENABLE ROW LEVEL SECURITY;

--
-- Start every public object closed to anon and authenticated.
--
-- On Supabase, tables, sequences and functions that postgres creates in public
-- get ALL (or EXECUTE) for anon and authenticated by default. pg_dump writes
-- the GRANTs below only as differences from the built-in owner-only default,
-- so without this block those wide defaults would survive the install, and
-- members could, for example, update profiles.is_admin. After this block the
-- GRANTs below rebuild exactly the privileges of the source database.
-- PUBLIC is left alone: functions that should not be callable by everyone
-- carry their own REVOKE ... FROM PUBLIC below.
--

REVOKE ALL ON ALL TABLES IN SCHEMA public FROM anon, authenticated;
REVOKE ALL ON ALL SEQUENCES IN SCHEMA public FROM anon, authenticated;
REVOKE ALL ON ALL FUNCTIONS IN SCHEMA public FROM anon, authenticated;

--
-- Name: SCHEMA public; Type: ACL; Schema: -; Owner: -
--

GRANT USAGE ON SCHEMA public TO postgres;
GRANT USAGE ON SCHEMA public TO anon;
GRANT USAGE ON SCHEMA public TO authenticated;
GRANT USAGE ON SCHEMA public TO service_role;


--
-- Name: FUNCTION admin_preview(member uuid); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.admin_preview(member uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION public.admin_preview(member uuid) TO authenticated;
GRANT ALL ON FUNCTION public.admin_preview(member uuid) TO service_role;


--
-- Name: FUNCTION agenda_parts(md text, held_on date); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.agenda_parts(md text, held_on date) FROM PUBLIC;
GRANT ALL ON FUNCTION public.agenda_parts(md text, held_on date) TO service_role;


--
-- Name: FUNCTION book_checkin_fine(p_season uuid, p_user uuid, p_period_start date, p_period_end date, p_note text); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.book_checkin_fine(p_season uuid, p_user uuid, p_period_start date, p_period_end date, p_note text) FROM PUBLIC;
GRANT ALL ON FUNCTION public.book_checkin_fine(p_season uuid, p_user uuid, p_period_start date, p_period_end date, p_note text) TO service_role;


--
-- Name: FUNCTION can_check_in(g uuid, d date); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.can_check_in(g uuid, d date) FROM PUBLIC;
GRANT ALL ON FUNCTION public.can_check_in(g uuid, d date) TO authenticated;
GRANT ALL ON FUNCTION public.can_check_in(g uuid, d date) TO service_role;


--
-- Name: FUNCTION can_see_date(d date); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.can_see_date(d date) FROM PUBLIC;
GRANT ALL ON FUNCTION public.can_see_date(d date) TO authenticated;
GRANT ALL ON FUNCTION public.can_see_date(d date) TO service_role;


--
-- Name: FUNCTION can_see_gallery_object(object_name text); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.can_see_gallery_object(object_name text) FROM PUBLIC;
GRANT ALL ON FUNCTION public.can_see_gallery_object(object_name text) TO authenticated;
GRANT ALL ON FUNCTION public.can_see_gallery_object(object_name text) TO service_role;


--
-- Name: FUNCTION can_see_meeting_object(object_name text); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.can_see_meeting_object(object_name text) FROM PUBLIC;
GRANT ALL ON FUNCTION public.can_see_meeting_object(object_name text) TO authenticated;
GRANT ALL ON FUNCTION public.can_see_meeting_object(object_name text) TO service_role;


--
-- Name: FUNCTION can_see_season(s uuid); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.can_see_season(s uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION public.can_see_season(s uuid) TO authenticated;
GRANT ALL ON FUNCTION public.can_see_season(s uuid) TO service_role;


--
-- Name: FUNCTION constitution_version_stamp(); Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON FUNCTION public.constitution_version_stamp() TO anon;
GRANT ALL ON FUNCTION public.constitution_version_stamp() TO authenticated;
GRANT ALL ON FUNCTION public.constitution_version_stamp() TO service_role;


--
-- Name: FUNCTION default_season_today(); Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON FUNCTION public.default_season_today() TO anon;
GRANT ALL ON FUNCTION public.default_season_today() TO authenticated;
GRANT ALL ON FUNCTION public.default_season_today() TO service_role;


--
-- Name: FUNCTION forum_message_update(); Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON FUNCTION public.forum_message_update() TO anon;
GRANT ALL ON FUNCTION public.forum_message_update() TO authenticated;
GRANT ALL ON FUNCTION public.forum_message_update() TO service_role;


--
-- Name: FUNCTION forum_settings_check(); Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON FUNCTION public.forum_settings_check() TO anon;
GRANT ALL ON FUNCTION public.forum_settings_check() TO authenticated;
GRANT ALL ON FUNCTION public.forum_settings_check() TO service_role;


--
-- Name: FUNCTION forum_settings_coaches_check(); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.forum_settings_coaches_check() FROM PUBLIC;
GRANT ALL ON FUNCTION public.forum_settings_coaches_check() TO service_role;


--
-- Name: FUNCTION forum_settings_sync_dues(); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.forum_settings_sync_dues() FROM PUBLIC;
GRANT ALL ON FUNCTION public.forum_settings_sync_dues() TO service_role;


--
-- Name: FUNCTION forum_today(); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.forum_today() FROM PUBLIC;
GRANT ALL ON FUNCTION public.forum_today() TO authenticated;
GRANT ALL ON FUNCTION public.forum_today() TO service_role;


--
-- Name: FUNCTION gallery_object_photo(object_name text); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.gallery_object_photo(object_name text) FROM PUBLIC;
GRANT ALL ON FUNCTION public.gallery_object_photo(object_name text) TO authenticated;
GRANT ALL ON FUNCTION public.gallery_object_photo(object_name text) TO service_role;


--
-- Name: FUNCTION goal_checkin_sync(); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.goal_checkin_sync() FROM PUBLIC;
GRANT ALL ON FUNCTION public.goal_checkin_sync() TO service_role;


--
-- Name: FUNCTION handle_new_user(); Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON FUNCTION public.handle_new_user() TO anon;
GRANT ALL ON FUNCTION public.handle_new_user() TO authenticated;
GRANT ALL ON FUNCTION public.handle_new_user() TO service_role;


--
-- Name: FUNCTION is_active_member(); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.is_active_member() FROM PUBLIC;
GRANT ALL ON FUNCTION public.is_active_member() TO authenticated;
GRANT ALL ON FUNCTION public.is_active_member() TO service_role;


--
-- Name: FUNCTION is_forum_admin(); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.is_forum_admin() FROM PUBLIC;
GRANT ALL ON FUNCTION public.is_forum_admin() TO authenticated;
GRANT ALL ON FUNCTION public.is_forum_admin() TO service_role;


--
-- Name: FUNCTION is_founding_member(); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.is_founding_member() FROM PUBLIC;
GRANT ALL ON FUNCTION public.is_founding_member() TO authenticated;
GRANT ALL ON FUNCTION public.is_founding_member() TO service_role;


--
-- Name: FUNCTION is_open_season(s uuid); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.is_open_season(s uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION public.is_open_season(s uuid) TO authenticated;
GRANT ALL ON FUNCTION public.is_open_season(s uuid) TO service_role;


--
-- Name: FUNCTION kitty_balance(); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.kitty_balance() FROM PUBLIC;
GRANT ALL ON FUNCTION public.kitty_balance() TO authenticated;
GRANT ALL ON FUNCTION public.kitty_balance() TO service_role;


--
-- Name: FUNCTION kitty_entry_void(); Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON FUNCTION public.kitty_entry_void() TO anon;
GRANT ALL ON FUNCTION public.kitty_entry_void() TO authenticated;
GRANT ALL ON FUNCTION public.kitty_entry_void() TO service_role;


--
-- Name: FUNCTION match_meeting_chunks(query text, match_count integer, only_meeting uuid); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.match_meeting_chunks(query text, match_count integer, only_meeting uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION public.match_meeting_chunks(query text, match_count integer, only_meeting uuid) TO authenticated;
GRANT ALL ON FUNCTION public.match_meeting_chunks(query text, match_count integer, only_meeting uuid) TO service_role;


--
-- Name: FUNCTION meeting_chunk_held_on(); Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON FUNCTION public.meeting_chunk_held_on() TO anon;
GRANT ALL ON FUNCTION public.meeting_chunk_held_on() TO authenticated;
GRANT ALL ON FUNCTION public.meeting_chunk_held_on() TO service_role;


--
-- Name: FUNCTION meeting_chunk_parking_guard(); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.meeting_chunk_parking_guard() FROM PUBLIC;
GRANT ALL ON FUNCTION public.meeting_chunk_parking_guard() TO service_role;


--
-- Name: FUNCTION meeting_doc_body(doc uuid); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.meeting_doc_body(doc uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION public.meeting_doc_body(doc uuid) TO authenticated;
GRANT ALL ON FUNCTION public.meeting_doc_body(doc uuid) TO service_role;


--
-- Name: FUNCTION meeting_held_on_cascade(); Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON FUNCTION public.meeting_held_on_cascade() TO anon;
GRANT ALL ON FUNCTION public.meeting_held_on_cascade() TO authenticated;
GRANT ALL ON FUNCTION public.meeting_held_on_cascade() TO service_role;


--
-- Name: FUNCTION member_can_see_date(uid uuid, d date); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.member_can_see_date(uid uuid, d date) FROM PUBLIC;
GRANT ALL ON FUNCTION public.member_can_see_date(uid uuid, d date) TO service_role;


--
-- Name: FUNCTION member_can_see_season(uid uuid, s uuid); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.member_can_see_season(uid uuid, s uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION public.member_can_see_season(uid uuid, s uuid) TO service_role;


--
-- Name: FUNCTION member_is_active(uid uuid); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.member_is_active(uid uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION public.member_is_active(uid uuid) TO service_role;


--
-- Name: FUNCTION owns_gallery_object(object_name text); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.owns_gallery_object(object_name text) FROM PUBLIC;
GRANT ALL ON FUNCTION public.owns_gallery_object(object_name text) TO authenticated;
GRANT ALL ON FUNCTION public.owns_gallery_object(object_name text) TO service_role;


--
-- Name: FUNCTION season_of(d date); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.season_of(d date) FROM PUBLIC;
GRANT ALL ON FUNCTION public.season_of(d date) TO authenticated;
GRANT ALL ON FUNCTION public.season_of(d date) TO service_role;


--
-- Name: FUNCTION set_meeting_agenda(p_meeting uuid, p_items jsonb); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.set_meeting_agenda(p_meeting uuid, p_items jsonb) FROM PUBLIC;
GRANT ALL ON FUNCTION public.set_meeting_agenda(p_meeting uuid, p_items jsonb) TO authenticated;
GRANT ALL ON FUNCTION public.set_meeting_agenda(p_meeting uuid, p_items jsonb) TO service_role;


--
-- Name: FUNCTION set_member_access(member uuid, joined_on date, left_on date, founding boolean, admin boolean); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.set_member_access(member uuid, joined_on date, left_on date, founding boolean, admin boolean) FROM PUBLIC;
GRANT ALL ON FUNCTION public.set_member_access(member uuid, joined_on date, left_on date, founding boolean, admin boolean) TO authenticated;
GRANT ALL ON FUNCTION public.set_member_access(member uuid, joined_on date, left_on date, founding boolean, admin boolean) TO service_role;


--
-- Name: FUNCTION touch_last_seen(); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.touch_last_seen() FROM PUBLIC;
GRANT ALL ON FUNCTION public.touch_last_seen() TO authenticated;
GRANT ALL ON FUNCTION public.touch_last_seen() TO service_role;


--
-- Name: FUNCTION visible_agenda_md(md text, held_on date, joined_on date, founding boolean); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.visible_agenda_md(md text, held_on date, joined_on date, founding boolean) FROM PUBLIC;
GRANT ALL ON FUNCTION public.visible_agenda_md(md text, held_on date, joined_on date, founding boolean) TO service_role;


--
-- Name: TABLE chat_messages; Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON TABLE public.chat_messages TO anon;
GRANT ALL ON TABLE public.chat_messages TO authenticated;
GRANT ALL ON TABLE public.chat_messages TO service_role;


--
-- Name: TABLE chat_reports; Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON TABLE public.chat_reports TO service_role;
GRANT SELECT ON TABLE public.chat_reports TO authenticated;


--
-- Name: TABLE coaching_notes; Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON TABLE public.coaching_notes TO anon;
GRANT ALL ON TABLE public.coaching_notes TO authenticated;
GRANT ALL ON TABLE public.coaching_notes TO service_role;


--
-- Name: TABLE constitution_signatures; Type: ACL; Schema: public; Owner: -
--

GRANT REFERENCES,TRIGGER,TRUNCATE,MAINTAIN ON TABLE public.constitution_signatures TO anon;
GRANT REFERENCES,TRIGGER,TRUNCATE,MAINTAIN ON TABLE public.constitution_signatures TO authenticated;
GRANT ALL ON TABLE public.constitution_signatures TO service_role;


--
-- Name: COLUMN constitution_signatures.id; Type: ACL; Schema: public; Owner: -
--

GRANT SELECT(id) ON TABLE public.constitution_signatures TO authenticated;


--
-- Name: COLUMN constitution_signatures.version_id; Type: ACL; Schema: public; Owner: -
--

GRANT SELECT(version_id),INSERT(version_id) ON TABLE public.constitution_signatures TO authenticated;


--
-- Name: COLUMN constitution_signatures.user_id; Type: ACL; Schema: public; Owner: -
--

GRANT SELECT(user_id) ON TABLE public.constitution_signatures TO authenticated;


--
-- Name: COLUMN constitution_signatures.typed_name; Type: ACL; Schema: public; Owner: -
--

GRANT SELECT(typed_name),INSERT(typed_name) ON TABLE public.constitution_signatures TO authenticated;


--
-- Name: COLUMN constitution_signatures.consent; Type: ACL; Schema: public; Owner: -
--

GRANT SELECT(consent),INSERT(consent) ON TABLE public.constitution_signatures TO authenticated;


--
-- Name: COLUMN constitution_signatures.sha256_shown; Type: ACL; Schema: public; Owner: -
--

GRANT SELECT(sha256_shown),INSERT(sha256_shown) ON TABLE public.constitution_signatures TO authenticated;


--
-- Name: COLUMN constitution_signatures.ip; Type: ACL; Schema: public; Owner: -
--

GRANT INSERT(ip) ON TABLE public.constitution_signatures TO authenticated;


--
-- Name: COLUMN constitution_signatures.user_agent; Type: ACL; Schema: public; Owner: -
--

GRANT INSERT(user_agent) ON TABLE public.constitution_signatures TO authenticated;


--
-- Name: COLUMN constitution_signatures.signed_at; Type: ACL; Schema: public; Owner: -
--

GRANT SELECT(signed_at) ON TABLE public.constitution_signatures TO authenticated;


--
-- Name: TABLE constitution_versions; Type: ACL; Schema: public; Owner: -
--

GRANT SELECT,REFERENCES,TRIGGER,TRUNCATE,MAINTAIN ON TABLE public.constitution_versions TO anon;
GRANT SELECT,REFERENCES,TRIGGER,TRUNCATE,MAINTAIN ON TABLE public.constitution_versions TO authenticated;
GRANT ALL ON TABLE public.constitution_versions TO service_role;


--
-- Name: COLUMN constitution_versions.version; Type: ACL; Schema: public; Owner: -
--

GRANT INSERT(version) ON TABLE public.constitution_versions TO authenticated;


--
-- Name: COLUMN constitution_versions.body_md; Type: ACL; Schema: public; Owner: -
--

GRANT INSERT(body_md) ON TABLE public.constitution_versions TO authenticated;


--
-- Name: COLUMN constitution_versions.sha256; Type: ACL; Schema: public; Owner: -
--

GRANT INSERT(sha256) ON TABLE public.constitution_versions TO authenticated;


--
-- Name: COLUMN constitution_versions.change_note; Type: ACL; Schema: public; Owner: -
--

GRANT INSERT(change_note) ON TABLE public.constitution_versions TO authenticated;


--
-- Name: TABLE contest_fines; Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON TABLE public.contest_fines TO service_role;
GRANT SELECT ON TABLE public.contest_fines TO authenticated;


--
-- Name: TABLE forum_messages; Type: ACL; Schema: public; Owner: -
--

GRANT SELECT,REFERENCES,DELETE,TRIGGER,TRUNCATE,MAINTAIN ON TABLE public.forum_messages TO anon;
GRANT SELECT,REFERENCES,DELETE,TRIGGER,TRUNCATE,MAINTAIN ON TABLE public.forum_messages TO authenticated;
GRANT ALL ON TABLE public.forum_messages TO service_role;


--
-- Name: COLUMN forum_messages.body; Type: ACL; Schema: public; Owner: -
--

GRANT INSERT(body),UPDATE(body) ON TABLE public.forum_messages TO authenticated;


--
-- Name: COLUMN forum_messages.photo_id; Type: ACL; Schema: public; Owner: -
--

GRANT INSERT(photo_id) ON TABLE public.forum_messages TO authenticated;


--
-- Name: COLUMN forum_messages.reply_to; Type: ACL; Schema: public; Owner: -
--

GRANT INSERT(reply_to) ON TABLE public.forum_messages TO authenticated;


--
-- Name: COLUMN forum_messages.deleted_at; Type: ACL; Schema: public; Owner: -
--

GRANT UPDATE(deleted_at) ON TABLE public.forum_messages TO authenticated;


--
-- Name: TABLE forum_read_marks; Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON TABLE public.forum_read_marks TO anon;
GRANT ALL ON TABLE public.forum_read_marks TO authenticated;
GRANT ALL ON TABLE public.forum_read_marks TO service_role;


--
-- Name: TABLE forum_roles; Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON TABLE public.forum_roles TO anon;
GRANT ALL ON TABLE public.forum_roles TO authenticated;
GRANT ALL ON TABLE public.forum_roles TO service_role;


--
-- Name: TABLE forum_settings; Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON TABLE public.forum_settings TO service_role;
GRANT SELECT ON TABLE public.forum_settings TO authenticated;


--
-- Name: COLUMN forum_settings.name; Type: ACL; Schema: public; Owner: -
--

GRANT UPDATE(name) ON TABLE public.forum_settings TO authenticated;


--
-- Name: COLUMN forum_settings.short_name; Type: ACL; Schema: public; Owner: -
--

GRANT UPDATE(short_name) ON TABLE public.forum_settings TO authenticated;


--
-- Name: COLUMN forum_settings.organisation; Type: ACL; Schema: public; Owner: -
--

GRANT UPDATE(organisation) ON TABLE public.forum_settings TO authenticated;


--
-- Name: COLUMN forum_settings.currency; Type: ACL; Schema: public; Owner: -
--

GRANT UPDATE(currency) ON TABLE public.forum_settings TO authenticated;


--
-- Name: COLUMN forum_settings.dues_per_forum; Type: ACL; Schema: public; Owner: -
--

GRANT UPDATE(dues_per_forum) ON TABLE public.forum_settings TO authenticated;


--
-- Name: COLUMN forum_settings.time_zone; Type: ACL; Schema: public; Owner: -
--

GRANT UPDATE(time_zone) ON TABLE public.forum_settings TO authenticated;


--
-- Name: COLUMN forum_settings.site_url; Type: ACL; Schema: public; Owner: -
--

GRANT UPDATE(site_url) ON TABLE public.forum_settings TO authenticated;


--
-- Name: COLUMN forum_settings.whoop_enabled; Type: ACL; Schema: public; Owner: -
--

GRANT UPDATE(whoop_enabled) ON TABLE public.forum_settings TO authenticated;


--
-- Name: COLUMN forum_settings.coaches; Type: ACL; Schema: public; Owner: -
--

GRANT UPDATE(coaches) ON TABLE public.forum_settings TO authenticated;


--
-- Name: TABLE gallery_photos; Type: ACL; Schema: public; Owner: -
--

GRANT SELECT,INSERT,REFERENCES,DELETE,TRIGGER,TRUNCATE,MAINTAIN ON TABLE public.gallery_photos TO anon;
GRANT SELECT,INSERT,REFERENCES,DELETE,TRIGGER,TRUNCATE,MAINTAIN ON TABLE public.gallery_photos TO authenticated;
GRANT ALL ON TABLE public.gallery_photos TO service_role;


--
-- Name: COLUMN gallery_photos.taken_on; Type: ACL; Schema: public; Owner: -
--

GRANT UPDATE(taken_on) ON TABLE public.gallery_photos TO authenticated;


--
-- Name: COLUMN gallery_photos.meeting_id; Type: ACL; Schema: public; Owner: -
--

GRANT UPDATE(meeting_id) ON TABLE public.gallery_photos TO authenticated;


--
-- Name: COLUMN gallery_photos.caption; Type: ACL; Schema: public; Owner: -
--

GRANT UPDATE(caption) ON TABLE public.gallery_photos TO authenticated;


--
-- Name: TABLE goal_checkins; Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON TABLE public.goal_checkins TO service_role;
GRANT SELECT ON TABLE public.goal_checkins TO authenticated;


--
-- Name: COLUMN goal_checkins.goal_id; Type: ACL; Schema: public; Owner: -
--

GRANT INSERT(goal_id) ON TABLE public.goal_checkins TO authenticated;


--
-- Name: COLUMN goal_checkins.user_id; Type: ACL; Schema: public; Owner: -
--

GRANT INSERT(user_id) ON TABLE public.goal_checkins TO authenticated;


--
-- Name: COLUMN goal_checkins.checked_on; Type: ACL; Schema: public; Owner: -
--

GRANT INSERT(checked_on) ON TABLE public.goal_checkins TO authenticated;


--
-- Name: COLUMN goal_checkins.value; Type: ACL; Schema: public; Owner: -
--

GRANT INSERT(value),UPDATE(value) ON TABLE public.goal_checkins TO authenticated;


--
-- Name: COLUMN goal_checkins.note; Type: ACL; Schema: public; Owner: -
--

GRANT INSERT(note),UPDATE(note) ON TABLE public.goal_checkins TO authenticated;


--
-- Name: TABLE goal_progress; Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON TABLE public.goal_progress TO anon;
GRANT ALL ON TABLE public.goal_progress TO authenticated;
GRANT ALL ON TABLE public.goal_progress TO service_role;


--
-- Name: TABLE goals; Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON TABLE public.goals TO anon;
GRANT ALL ON TABLE public.goals TO authenticated;
GRANT ALL ON TABLE public.goals TO service_role;


--
-- Name: TABLE journal_analyses; Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON TABLE public.journal_analyses TO anon;
GRANT ALL ON TABLE public.journal_analyses TO authenticated;
GRANT ALL ON TABLE public.journal_analyses TO service_role;


--
-- Name: TABLE kitty_entries; Type: ACL; Schema: public; Owner: -
--

GRANT SELECT,REFERENCES,TRIGGER,TRUNCATE,MAINTAIN ON TABLE public.kitty_entries TO anon;
GRANT SELECT,REFERENCES,TRIGGER,TRUNCATE,MAINTAIN ON TABLE public.kitty_entries TO authenticated;
GRANT ALL ON TABLE public.kitty_entries TO service_role;


--
-- Name: COLUMN kitty_entries.entry_on; Type: ACL; Schema: public; Owner: -
--

GRANT INSERT(entry_on) ON TABLE public.kitty_entries TO authenticated;


--
-- Name: COLUMN kitty_entries.direction; Type: ACL; Schema: public; Owner: -
--

GRANT INSERT(direction) ON TABLE public.kitty_entries TO authenticated;


--
-- Name: COLUMN kitty_entries.amount_vnd; Type: ACL; Schema: public; Owner: -
--

GRANT INSERT(amount_vnd) ON TABLE public.kitty_entries TO authenticated;


--
-- Name: COLUMN kitty_entries.category; Type: ACL; Schema: public; Owner: -
--

GRANT INSERT(category) ON TABLE public.kitty_entries TO authenticated;


--
-- Name: COLUMN kitty_entries.member_id; Type: ACL; Schema: public; Owner: -
--

GRANT INSERT(member_id) ON TABLE public.kitty_entries TO authenticated;


--
-- Name: COLUMN kitty_entries.meeting_id; Type: ACL; Schema: public; Owner: -
--

GRANT INSERT(meeting_id) ON TABLE public.kitty_entries TO authenticated;


--
-- Name: COLUMN kitty_entries.note; Type: ACL; Schema: public; Owner: -
--

GRANT INSERT(note) ON TABLE public.kitty_entries TO authenticated;


--
-- Name: COLUMN kitty_entries.voided_at; Type: ACL; Schema: public; Owner: -
--

GRANT UPDATE(voided_at) ON TABLE public.kitty_entries TO authenticated;


--
-- Name: TABLE kitty_settings; Type: ACL; Schema: public; Owner: -
--

GRANT SELECT,REFERENCES,TRIGGER,TRUNCATE,MAINTAIN ON TABLE public.kitty_settings TO anon;
GRANT SELECT,REFERENCES,TRIGGER,TRUNCATE,MAINTAIN ON TABLE public.kitty_settings TO authenticated;
GRANT ALL ON TABLE public.kitty_settings TO service_role;


--
-- Name: COLUMN kitty_settings.treasurer_id; Type: ACL; Schema: public; Owner: -
--

GRANT UPDATE(treasurer_id) ON TABLE public.kitty_settings TO authenticated;


--
-- Name: COLUMN kitty_settings.dues_vnd; Type: ACL; Schema: public; Owner: -
--

GRANT UPDATE(dues_vnd) ON TABLE public.kitty_settings TO authenticated;


--
-- Name: TABLE library_docs; Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON TABLE public.library_docs TO anon;
GRANT ALL ON TABLE public.library_docs TO authenticated;
GRANT ALL ON TABLE public.library_docs TO service_role;


--
-- Name: TABLE meeting_agenda_items; Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON TABLE public.meeting_agenda_items TO anon;
GRANT ALL ON TABLE public.meeting_agenda_items TO authenticated;
GRANT ALL ON TABLE public.meeting_agenda_items TO service_role;


--
-- Name: TABLE meeting_chunks; Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON TABLE public.meeting_chunks TO anon;
GRANT ALL ON TABLE public.meeting_chunks TO authenticated;
GRANT ALL ON TABLE public.meeting_chunks TO service_role;


--
-- Name: TABLE meeting_doc_sources; Type: ACL; Schema: public; Owner: -
--

GRANT DELETE,MAINTAIN ON TABLE public.meeting_doc_sources TO authenticated;
GRANT ALL ON TABLE public.meeting_doc_sources TO service_role;


--
-- Name: COLUMN meeting_doc_sources.id; Type: ACL; Schema: public; Owner: -
--

GRANT SELECT(id) ON TABLE public.meeting_doc_sources TO authenticated;


--
-- Name: COLUMN meeting_doc_sources.meeting_id; Type: ACL; Schema: public; Owner: -
--

GRANT SELECT(meeting_id),INSERT(meeting_id) ON TABLE public.meeting_doc_sources TO authenticated;


--
-- Name: COLUMN meeting_doc_sources.title; Type: ACL; Schema: public; Owner: -
--

GRANT SELECT(title),INSERT(title),UPDATE(title) ON TABLE public.meeting_doc_sources TO authenticated;


--
-- Name: COLUMN meeting_doc_sources.body_md; Type: ACL; Schema: public; Owner: -
--

GRANT INSERT(body_md),UPDATE(body_md) ON TABLE public.meeting_doc_sources TO authenticated;


--
-- Name: COLUMN meeting_doc_sources.source_updated_at; Type: ACL; Schema: public; Owner: -
--

GRANT SELECT(source_updated_at),INSERT(source_updated_at),UPDATE(source_updated_at) ON TABLE public.meeting_doc_sources TO authenticated;


--
-- Name: COLUMN meeting_doc_sources.created_at; Type: ACL; Schema: public; Owner: -
--

GRANT SELECT(created_at) ON TABLE public.meeting_doc_sources TO authenticated;


--
-- Name: TABLE meeting_docs; Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON TABLE public.meeting_docs TO service_role;
GRANT SELECT ON TABLE public.meeting_docs TO authenticated;


--
-- Name: TABLE meeting_planners; Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON TABLE public.meeting_planners TO anon;
GRANT ALL ON TABLE public.meeting_planners TO authenticated;
GRANT ALL ON TABLE public.meeting_planners TO service_role;


--
-- Name: TABLE meeting_presentations; Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON TABLE public.meeting_presentations TO anon;
GRANT ALL ON TABLE public.meeting_presentations TO authenticated;
GRANT ALL ON TABLE public.meeting_presentations TO service_role;


--
-- Name: TABLE meetings; Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON TABLE public.meetings TO anon;
GRANT ALL ON TABLE public.meetings TO authenticated;
GRANT ALL ON TABLE public.meetings TO service_role;


--
-- Name: TABLE member_blocks; Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON TABLE public.member_blocks TO service_role;
GRANT SELECT,DELETE ON TABLE public.member_blocks TO authenticated;


--
-- Name: COLUMN member_blocks.blocked_id; Type: ACL; Schema: public; Owner: -
--

GRANT INSERT(blocked_id) ON TABLE public.member_blocks TO authenticated;


--
-- Name: TABLE penalties; Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON TABLE public.penalties TO anon;
GRANT ALL ON TABLE public.penalties TO authenticated;
GRANT ALL ON TABLE public.penalties TO service_role;


--
-- Name: TABLE personal_goals; Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON TABLE public.personal_goals TO anon;
GRANT ALL ON TABLE public.personal_goals TO authenticated;
GRANT ALL ON TABLE public.personal_goals TO service_role;


--
-- Name: TABLE profiles; Type: ACL; Schema: public; Owner: -
--

GRANT REFERENCES,TRIGGER,TRUNCATE,MAINTAIN ON TABLE public.profiles TO anon;
GRANT REFERENCES,TRIGGER,TRUNCATE,MAINTAIN ON TABLE public.profiles TO authenticated;
GRANT ALL ON TABLE public.profiles TO service_role;


--
-- Name: COLUMN profiles.id; Type: ACL; Schema: public; Owner: -
--

GRANT SELECT(id) ON TABLE public.profiles TO authenticated;


--
-- Name: COLUMN profiles.full_name; Type: ACL; Schema: public; Owner: -
--

GRANT SELECT(full_name),UPDATE(full_name) ON TABLE public.profiles TO authenticated;


--
-- Name: COLUMN profiles.avatar_url; Type: ACL; Schema: public; Owner: -
--

GRANT SELECT(avatar_url),UPDATE(avatar_url) ON TABLE public.profiles TO authenticated;


--
-- Name: COLUMN profiles.is_coach; Type: ACL; Schema: public; Owner: -
--

GRANT SELECT(is_coach) ON TABLE public.profiles TO authenticated;


--
-- Name: COLUMN profiles.created_at; Type: ACL; Schema: public; Owner: -
--

GRANT SELECT(created_at) ON TABLE public.profiles TO authenticated;


--
-- Name: COLUMN profiles.forum_joined_on; Type: ACL; Schema: public; Owner: -
--

GRANT SELECT(forum_joined_on) ON TABLE public.profiles TO authenticated;


--
-- Name: COLUMN profiles.forum_left_on; Type: ACL; Schema: public; Owner: -
--

GRANT SELECT(forum_left_on) ON TABLE public.profiles TO authenticated;


--
-- Name: COLUMN profiles.is_admin; Type: ACL; Schema: public; Owner: -
--

GRANT SELECT(is_admin) ON TABLE public.profiles TO authenticated;


--
-- Name: COLUMN profiles.is_founding; Type: ACL; Schema: public; Owner: -
--

GRANT SELECT(is_founding) ON TABLE public.profiles TO authenticated;


--
-- Name: TABLE push_devices; Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON TABLE public.push_devices TO anon;
GRANT ALL ON TABLE public.push_devices TO authenticated;
GRANT ALL ON TABLE public.push_devices TO service_role;


--
-- Name: TABLE seasons; Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON TABLE public.seasons TO anon;
GRANT ALL ON TABLE public.seasons TO authenticated;
GRANT ALL ON TABLE public.seasons TO service_role;


--
-- Name: TABLE whoop_days; Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON TABLE public.whoop_days TO anon;
GRANT ALL ON TABLE public.whoop_days TO authenticated;
GRANT ALL ON TABLE public.whoop_days TO service_role;


--
-- Name: TABLE season_standings; Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON TABLE public.season_standings TO anon;
GRANT ALL ON TABLE public.season_standings TO authenticated;
GRANT ALL ON TABLE public.season_standings TO service_role;


--
-- Name: TABLE race_standings; Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON TABLE public.race_standings TO anon;
GRANT ALL ON TABLE public.race_standings TO authenticated;
GRANT ALL ON TABLE public.race_standings TO service_role;


--
-- Name: TABLE season_goal_board; Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON TABLE public.season_goal_board TO anon;
GRANT ALL ON TABLE public.season_goal_board TO authenticated;
GRANT ALL ON TABLE public.season_goal_board TO service_role;


--
-- Name: TABLE signup_attempts; Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON TABLE public.signup_attempts TO service_role;


--
-- Name: SEQUENCE signup_attempts_id_seq; Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON SEQUENCE public.signup_attempts_id_seq TO anon;
GRANT ALL ON SEQUENCE public.signup_attempts_id_seq TO authenticated;
GRANT ALL ON SEQUENCE public.signup_attempts_id_seq TO service_role;


--
-- Name: TABLE standings_snapshots; Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON TABLE public.standings_snapshots TO anon;
GRANT ALL ON TABLE public.standings_snapshots TO authenticated;
GRANT ALL ON TABLE public.standings_snapshots TO service_role;


--
-- Name: TABLE uploads; Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON TABLE public.uploads TO anon;
GRANT ALL ON TABLE public.uploads TO authenticated;
GRANT ALL ON TABLE public.uploads TO service_role;


--
-- Name: TABLE whoop_connections; Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON TABLE public.whoop_connections TO service_role;


--
-- Name: COLUMN whoop_connections.user_id; Type: ACL; Schema: public; Owner: -
--

GRANT SELECT(user_id) ON TABLE public.whoop_connections TO authenticated;


--
-- Name: COLUMN whoop_connections.whoop_user_id; Type: ACL; Schema: public; Owner: -
--

GRANT SELECT(whoop_user_id) ON TABLE public.whoop_connections TO authenticated;


--
-- Name: COLUMN whoop_connections.status; Type: ACL; Schema: public; Owner: -
--

GRANT SELECT(status) ON TABLE public.whoop_connections TO authenticated;


--
-- Name: COLUMN whoop_connections.scopes; Type: ACL; Schema: public; Owner: -
--

GRANT SELECT(scopes) ON TABLE public.whoop_connections TO authenticated;


--
-- Name: COLUMN whoop_connections.connected_at; Type: ACL; Schema: public; Owner: -
--

GRANT SELECT(connected_at) ON TABLE public.whoop_connections TO authenticated;


--
-- Name: COLUMN whoop_connections.last_sync_at; Type: ACL; Schema: public; Owner: -
--

GRANT SELECT(last_sync_at) ON TABLE public.whoop_connections TO authenticated;


--
-- Name: COLUMN whoop_connections.last_error; Type: ACL; Schema: public; Owner: -
--

GRANT SELECT(last_error) ON TABLE public.whoop_connections TO authenticated;


--
-- Name: COLUMN whoop_connections.updated_at; Type: ACL; Schema: public; Owner: -
--

GRANT SELECT(updated_at) ON TABLE public.whoop_connections TO authenticated;


--
-- Name: TABLE whoop_connection_status; Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON TABLE public.whoop_connection_status TO authenticated;
GRANT ALL ON TABLE public.whoop_connection_status TO service_role;


--
-- Name: TABLE whoop_journal; Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON TABLE public.whoop_journal TO anon;
GRANT ALL ON TABLE public.whoop_journal TO authenticated;
GRANT ALL ON TABLE public.whoop_journal TO service_role;


--
-- Name: TABLE whoop_oauth_states; Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON TABLE public.whoop_oauth_states TO service_role;


--
-- Name: DEFAULT PRIVILEGES FOR SEQUENCES; Type: DEFAULT ACL; Schema: public; Owner: -
--



--
-- Name: DEFAULT PRIVILEGES FOR SEQUENCES; Type: DEFAULT ACL; Schema: public; Owner: -
--



--
-- Name: DEFAULT PRIVILEGES FOR FUNCTIONS; Type: DEFAULT ACL; Schema: public; Owner: -
--



--
-- Name: DEFAULT PRIVILEGES FOR FUNCTIONS; Type: DEFAULT ACL; Schema: public; Owner: -
--



--
-- Name: DEFAULT PRIVILEGES FOR TABLES; Type: DEFAULT ACL; Schema: public; Owner: -
--



--
-- Name: DEFAULT PRIVILEGES FOR TABLES; Type: DEFAULT ACL; Schema: public; Owner: -
--



--
-- PostgreSQL database dump complete
--



--
-- Outside the public schema
--

-- Signup trigger on auth.users
drop trigger if exists on_auth_user_created on auth.users;
CREATE TRIGGER on_auth_user_created AFTER INSERT ON auth.users FOR EACH ROW EXECUTE FUNCTION public.handle_new_user();

-- Realtime
do $$ begin alter publication supabase_realtime add table public.forum_messages; exception when duplicate_object then null; end $$;

-- Storage buckets (configuration only; no files)
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types) values ('avatars', 'avatars', 't', '15728640', '{image/jpeg,image/png,image/webp,image/heic,image/heif}') on conflict (id) do nothing;
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types) values ('forum-resources', 'forum-resources', 'f', '20971520', '{application/pdf,image/png,image/webp,image/jpeg}') on conflict (id) do nothing;
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types) values ('gallery', 'gallery', 'f', '15728640', '{image/jpeg,image/png,image/webp,image/heic,image/heif}') on conflict (id) do nothing;
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types) values ('meeting-files', 'meeting-files', 'f', NULL, NULL) on conflict (id) do nothing;
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types) values ('whoop', 'whoop', 'f', NULL, NULL) on conflict (id) do nothing;

-- Storage policies
drop policy if exists "avatars read own" on storage.objects;
create policy "avatars read own" on storage.objects as permissive for select to authenticated
  using (((bucket_id = 'avatars'::text) AND ((storage.foldername(name))[1] = (auth.uid())::text)));
drop policy if exists "avatars update own" on storage.objects;
create policy "avatars update own" on storage.objects as permissive for update to authenticated
  using (((bucket_id = 'avatars'::text) AND ((storage.foldername(name))[1] = (auth.uid())::text)));
drop policy if exists "avatars write own" on storage.objects;
create policy "avatars write own" on storage.objects as permissive for insert to authenticated
  with check (((bucket_id = 'avatars'::text) AND ((storage.foldername(name))[1] = (auth.uid())::text)));
drop policy if exists "forum resources read" on storage.objects;
create policy "forum resources read" on storage.objects as permissive for select to authenticated
  using (((bucket_id = 'forum-resources'::text) AND public.is_active_member()));
drop policy if exists "gallery files delete by owner or admin" on storage.objects;
create policy "gallery files delete by owner or admin" on storage.objects as permissive for delete to authenticated
  using (((bucket_id = 'gallery'::text) AND public.owns_gallery_object(name)));
drop policy if exists "gallery files upload by uploader" on storage.objects;
create policy "gallery files upload by uploader" on storage.objects as permissive for insert to authenticated
  with check (((bucket_id = 'gallery'::text) AND public.is_active_member() AND (EXISTS ( SELECT 1
   FROM public.gallery_photos p
  WHERE ((p.id = public.gallery_object_photo(objects.name)) AND (p.uploaded_by = auth.uid()))))));
drop policy if exists "gallery files visible with photo" on storage.objects;
create policy "gallery files visible with photo" on storage.objects as permissive for select to authenticated
  using (((bucket_id = 'gallery'::text) AND public.can_see_gallery_object(name)));
drop policy if exists "meeting files admin delete" on storage.objects;
create policy "meeting files admin delete" on storage.objects as permissive for delete to authenticated
  using (((bucket_id = 'meeting-files'::text) AND public.is_forum_admin()));
drop policy if exists "meeting files admin insert" on storage.objects;
create policy "meeting files admin insert" on storage.objects as permissive for insert to authenticated
  with check (((bucket_id = 'meeting-files'::text) AND public.is_forum_admin()));
drop policy if exists "meeting files admin update" on storage.objects;
create policy "meeting files admin update" on storage.objects as permissive for update to authenticated
  using (((bucket_id = 'meeting-files'::text) AND public.is_forum_admin()));
drop policy if exists "meeting files from join date" on storage.objects;
create policy "meeting files from join date" on storage.objects as permissive for select to authenticated
  using (((bucket_id = 'meeting-files'::text) AND public.can_see_meeting_object(name)));
drop policy if exists "whoop delete own folder" on storage.objects;
create policy "whoop delete own folder" on storage.objects as permissive for delete to authenticated
  using (((bucket_id = 'whoop'::text) AND ((storage.foldername(name))[1] = (auth.uid())::text) AND public.is_active_member()));
drop policy if exists "whoop read own folder" on storage.objects;
create policy "whoop read own folder" on storage.objects as permissive for select to authenticated
  using (((bucket_id = 'whoop'::text) AND ((storage.foldername(name))[1] = (auth.uid())::text) AND public.is_active_member()));
drop policy if exists "whoop upload own folder" on storage.objects;
create policy "whoop upload own folder" on storage.objects as permissive for insert to authenticated
  with check (((bucket_id = 'whoop'::text) AND ((storage.foldername(name))[1] = (auth.uid())::text) AND public.is_active_member()));
