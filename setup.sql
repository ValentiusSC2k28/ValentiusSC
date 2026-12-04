-- ════════════════════════════════════════════════════════════════════════════
-- Hue & Harmony — Supabase setup
-- Run this whole file ONCE in Supabase → SQL Editor → New query → Run.
-- It is safe to run again after an update: it never deletes your data.
-- Everything is prefixed hh_ .
-- ════════════════════════════════════════════════════════════════════════════

create extension if not exists pgcrypto with schema extensions;

create extension if not exists fuzzystrmatch with schema extensions;

-- ─── TABLES ─────────────────────────────────────────────────────────────────
create table if not exists hh_settings (
  key text primary key,
  value jsonb not null default '{}'::jsonb,
  updated_at timestamptz not null default now()
);

-- Live state that admins switch: scoreboard freeze/reveal, hunt start/stop
create table if not exists hh_state (
  key text primary key,
  value jsonb not null default '{}'::jsonb,
  updated_at timestamptz not null default now()
);

create table if not exists hh_teams (
  id serial primary key,
  name text not null,
  color text not null default '#888888',
  motto text not null default '',
  sort int not null default 0,
  active boolean not null default true
);

create table if not exists hh_players (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  name_key text not null unique,
  team_id int references hh_teams(id) on delete set null,
  pin_hash text not null,
  failed_attempts int not null default 0,
  locked_until timestamptz,
  last_seen timestamptz not null default now(),
  created_at timestamptz not null default now()
);

alter table hh_players add column if not exists repick boolean not null default false;

create table if not exists hh_sessions (
  token_hash text primary key,
  player_id uuid not null references hh_players(id) on delete cascade,
  created_at timestamptz not null default now()
);

create table if not exists hh_admins (
  user_id uuid primary key,
  email text not null,
  added_at timestamptz not null default now()
);

create table if not exists hh_points (
  id bigserial primary key,
  team_id int not null references hh_teams(id) on delete cascade,
  player_id uuid references hh_players(id) on delete set null,
  amount int not null,
  reason text not null default '',
  game text not null default '',
  source text not null default 'admin',
  created_by text not null default '',
  undo_of bigint,
  created_at timestamptz not null default now()
);
create index if not exists hh_points_team on hh_points(team_id);
create index if not exists hh_points_player on hh_points(player_id);

create table if not exists hh_games (
  id serial primary key,
  name text not null,
  description text not null default '',
  points jsonb not null default '[30,20,10,5]'::jsonb,
  sort int not null default 0,
  active boolean not null default true
);

create table if not exists hh_activities (
  id serial primary key,
  title text not null,
  details text not null default '',
  time_label text not null default '',
  status text not null default 'upcoming',   -- upcoming | live | done
  visible boolean not null default true,
  sort int not null default 0
);

create table if not exists hh_announcements (
  id bigserial primary key,
  body text not null,
  visible boolean not null default true,
  created_at timestamptz not null default now()
);

-- v6 physical games page: details for players, a link to the schedule, and results per place
alter table hh_games add column if not exists emoji text not null default '';
alter table hh_games add column if not exists tagline text not null default '';
alter table hh_games add column if not exists team_size text not null default '';
alter table hh_games add column if not exists place text not null default '';
alter table hh_games add column if not exists activity_id int references hh_activities(id) on delete set null;
alter table hh_games add column if not exists visible boolean not null default true;      -- shown on the Games page
alter table hh_games add column if not exists show_result boolean not null default true;  -- podium shown on the Games page
alter table hh_points add column if not exists game_id int references hh_games(id) on delete set null;
alter table hh_points add column if not exists place int;


create table if not exists hh_rooms (
  id serial primary key,
  code text not null unique,
  game text not null default 'lms',
  name text not null default 'Room',
  is_public boolean not null default true,
  status text not null default 'lobby',      -- lobby | live | ended | closed
  host_player_id uuid references hh_players(id) on delete set null,
  max_players int not null default 50,
  rules jsonb not null default '{}'::jsonb,
  round int not null default 0,
  winner_player_id uuid references hh_players(id) on delete set null,
  created_at timestamptz not null default now(),
  started_at timestamptz,
  ended_at timestamptz
);

create table if not exists hh_room_players (
  room_id int not null references hh_rooms(id) on delete cascade,
  player_id uuid not null references hh_players(id) on delete cascade,
  joined_at timestamptz not null default now(),
  role text not null default 'player',       -- player | bad
  lives int not null default 3,
  alive boolean not null default true,
  kills int not null default 0,
  last_attack_at timestamptz,
  eliminated_at timestamptz,
  primary key (room_id, player_id)
);

create table if not exists hh_room_events (
  id bigserial primary key,
  room_id int not null references hh_rooms(id) on delete cascade,
  kind text not null default 'info',
  body text not null,
  created_at timestamptz not null default now()
);
create index if not exists hh_room_events_room on hh_room_events(room_id, id);

create table if not exists hh_chat (
  id bigserial primary key,
  room_id int not null references hh_rooms(id) on delete cascade,
  player_id uuid references hh_players(id) on delete set null,
  name text not null,
  team_id int,
  body text not null,
  created_at timestamptz not null default now()
);
create index if not exists hh_chat_room on hh_chat(room_id, id);

-- v4 Last Man Standing: tokens, timed rounds, abilities, nicknames, private notes
alter table hh_rooms add column if not exists turn int not null default 0;              -- timed round inside the current game
alter table hh_rooms add column if not exists turn_ends_at timestamptz;
alter table hh_rooms add column if not exists turn_regulars int not null default 0;     -- regular players standing when the round began
alter table hh_rooms add column if not exists start_tokens int not null default 0;
alter table hh_room_players add column if not exists nickname text not null default '';
alter table hh_room_players add column if not exists tokens int not null default 0;
alter table hh_room_players add column if not exists offer text[] not null default '{}';  -- 2 abilities dealt this round
alter table hh_room_players add column if not exists ability text;                        -- the one picked this round
alter table hh_room_players add column if not exists shield boolean not null default false;
alter table hh_room_players add column if not exists redirect boolean not null default false;
alter table hh_room_players add column if not exists attacked_turn boolean not null default false;
alter table hh_room_players add column if not exists investigated uuid;
alter table hh_room_players add column if not exists investigate_at timestamptz;
alter table hh_room_players add column if not exists attacks int not null default 0;
alter table hh_room_players add column if not exists hits int not null default 0;
alter table hh_room_players add column if not exists bounced int not null default 0;
alter table hh_room_players add column if not exists trades int not null default 0;
alter table hh_room_players add column if not exists abilities_used int not null default 0;
alter table hh_room_players add column if not exists place int;
alter table hh_room_events add column if not exists player_id uuid references hh_players(id) on delete cascade;  -- null = everyone, set = only that player

-- One row per player per finished game, for profiles
create table if not exists hh_lms_results (
  id bigserial primary key,
  room_id int references hh_rooms(id) on delete set null,
  room_name text not null default '',
  game_no int not null default 1,
  player_id uuid not null references hh_players(id) on delete cascade,
  nickname text not null default '',
  role text not null default 'player',
  place int,
  won boolean not null default false,
  attacks int not null default 0,
  hits int not null default 0,
  kills int not null default 0,
  created_at timestamptz not null default now()
);
create index if not exists hh_lms_results_player on hh_lms_results(player_id);

-- Old (v1) treasure hunt objects, replaced by the v2 tables below
drop function if exists hh_hunt_row(int);
drop function if exists hh_hunt_advance(int, uuid);
drop function if exists hh_admin_hunt_routes(text);
drop function if exists hh_admin_hunt_advance(int);
drop table if exists hh_hunt_progress cascade;
drop table if exists hh_hunt_stations cascade;

create table if not exists hh_hunt_steps (
  id serial primary key,
  label text not null default '',            -- admin-only name, e.g. "Lecture theatre"
  sort int not null default 0,
  active boolean not null default true
);

-- v3: one clue + hint per step (shared by every team)
alter table hh_hunt_steps add column if not exists clue text not null default '';
alter table hh_hunt_steps add column if not exists hint text not null default '';
alter table hh_hunt_steps add column if not exists hint_on boolean not null default false;

-- v3: each step has a POOL of codes. Any team on that step may use any free code; once used it is taken.
create table if not exists hh_hunt_codes (
  id serial primary key,
  step_id int not null references hh_hunt_steps(id) on delete cascade,
  slot int not null default 1,               -- "Step 3 · Code 2"
  question text not null default '',         -- shown after scanning this code
  answer text not null default '',           -- the password(s), separated by |
  place text not null default '',            -- admin-only note: where the code is stuck
  active boolean not null default true,
  qr_token text not null unique default encode(extensions.gen_random_bytes(9), 'hex'),
  short_code text not null unique default upper(substr(encode(extensions.gen_random_bytes(4), 'hex'), 1, 6)),
  claimed_by int references hh_teams(id) on delete set null,
  claimed_at timestamptz
);
create index if not exists hh_hunt_codes_step on hh_hunt_codes(step_id);

-- Move v2 per-team cards into the v3 pools, keeping every printed QR code working
do $$
begin
  if to_regclass('public.hh_hunt_cards') is not null then
    if not exists (select 1 from hh_hunt_codes) then
      execute $m$
        update hh_hunt_steps s set clue = c.clue, hint = c.hint, hint_on = c.hint_on
          from (select distinct on (c.step_id) c.step_id, c.clue, c.hint, c.hint_on
                  from hh_hunt_cards c join hh_teams t on t.id = c.team_id order by c.step_id, t.sort, t.id) c
         where c.step_id = s.id and s.clue = '';
        insert into hh_hunt_codes(step_id, slot, question, answer, place, qr_token, short_code)
        select c.step_id, row_number() over (partition by c.step_id order by t.sort, t.id), c.question, c.answer, c.place, c.qr_token, c.short_code
          from hh_hunt_cards c join hh_teams t on t.id = c.team_id;
      $m$;
    end if;
    drop table hh_hunt_cards cascade;
  end if;
end $$;

-- After the last password: who to snap with
create table if not exists hh_hunt_finals (
  team_id int primary key references hh_teams(id) on delete cascade,
  riddle text not null default '',
  hint text not null default '',
  hint_on boolean not null default false
);

create table if not exists hh_hunt_decoys (
  id serial primary key,
  label text not null default '',
  place text not null default '',
  message text not null default '',
  qr_token text not null unique default encode(extensions.gen_random_bytes(9), 'hex'),
  short_code text not null unique default upper(substr(encode(extensions.gen_random_bytes(4), 'hex'), 1, 6)),
  active boolean not null default true
);

create table if not exists hh_hunt_teams (
  team_id int primary key references hh_teams(id) on delete cascade,
  step int not null default 0,               -- clues completed
  stage text not null default 'find',        -- find | question | done
  hint_shown boolean not null default false,
  hints_used int not null default 0,
  wrong_scans int not null default 0,
  locked_until timestamptz,
  navigator_player uuid references hh_players(id) on delete set null,
  navigator_session text,                    -- the Navigator's phone (hash of its sign-in)
  finished_at timestamptz,
  last_message text not null default '',
  updated_at timestamptz not null default now()
);
alter table hh_hunt_teams add column if not exists code_id int references hh_hunt_codes(id) on delete set null;
alter table hh_hunt_teams add column if not exists last_wrong text not null default '';
-- A team mid-question during the upgrade goes back to looking for a code
update hh_hunt_teams set stage = 'find' where stage = 'question' and code_id is null;

-- Complaints about a password marked wrong
create table if not exists hh_hunt_appeals (
  id bigserial primary key,
  team_id int not null references hh_teams(id) on delete cascade,
  step_id int references hh_hunt_steps(id) on delete set null,
  code_id int references hh_hunt_codes(id) on delete set null,
  answer text not null default '',
  player_name text not null default '',
  status text not null default 'pending',    -- pending | accepted | rejected
  reviewed_by text,
  reviewed_at timestamptz,
  created_at timestamptz not null default now()
);

-- ─── OTHER ONLINE GAMES ─────────────────────────────────────────────────────
create table if not exists hh_charades_words (
  id serial primary key,
  word text not null,
  category text not null default '',
  sort int not null default 0,
  used boolean not null default false
);

create table if not exists hh_karaoke_songs (
  id serial primary key,
  title text not null default '',
  artist text not null default '',
  singer text not null default '',          -- name shown on screen
  singer_player uuid references hh_players(id) on delete set null,  -- so the singer can't rate themselves
  team_id int references hh_teams(id) on delete set null,
  lyrics text not null default '',           -- plain text, or LRC with [mm:ss.xx] times for synced lyrics
  sort int not null default 0,
  done boolean not null default false,
  points_given boolean not null default false,
  created_at timestamptz not null default now()
);

create table if not exists hh_karaoke_ratings (
  song_id int not null references hh_karaoke_songs(id) on delete cascade,
  player_id uuid not null references hh_players(id) on delete cascade,
  score int not null check (score between 1 and 10),
  created_at timestamptz not null default now(),
  primary key (song_id, player_id)
);

create table if not exists hh_audit (
  id bigserial primary key,
  actor text not null default '',
  action text not null,
  target text not null default '',
  detail jsonb,
  created_at timestamptz not null default now()
);

-- ─── HELPERS ────────────────────────────────────────────────────────────────
create or replace function hh_is_admin() returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from hh_admins where user_id = auth.uid());
$$;

create or replace function hh_cfg() returns jsonb
language sql stable security definer set search_path = public as $$
  select coalesce((select value from hh_settings where key = 'app'), '{}'::jsonb);
$$;

create or replace function hh_cfg_num(p text[], d numeric) returns numeric
language plpgsql stable security definer set search_path = public as $$
declare v text := hh_cfg() #>> p;
begin
  if v is null or v = '' then return d; end if;
  return v::numeric;
exception when others then return d;
end $$;

create or replace function hh_cfg_bool(p text[], d boolean) returns boolean
language plpgsql stable security definer set search_path = public as $$
declare v text := hh_cfg() #>> p;
begin
  if v is null or v = '' then return d; end if;
  return v::boolean;
exception when others then return d;
end $$;

create or replace function hh_state_get(k text) returns jsonb
language sql stable security definer set search_path = public as $$
  select coalesce((select value from hh_state where key = k), '{}'::jsonb);
$$;

create or replace function hh_hash(t text) returns text
language sql immutable set search_path = public, extensions as $$
  select encode(extensions.digest(t, 'sha256'), 'hex');
$$;

-- The signed-in player for a token, or an error
create or replace function hh_me(p_token text) returns hh_players
language plpgsql security definer set search_path = public, extensions as $$
declare me hh_players;
begin
  select p.* into me from hh_sessions s join hh_players p on p.id = s.player_id
   where s.token_hash = hh_hash(coalesce(p_token, ''));
  if not found then raise exception 'Please sign in again.' using hint = 'AUTH'; end if;
  return me;
end $$;

create or replace function hh_team_totals() returns jsonb
language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_agg(jsonb_build_object('team_id', t.id, 'total', coalesce(s.total, 0)) order by t.sort, t.id), '[]'::jsonb)
    from hh_teams t
    left join (select team_id, sum(amount)::int as total from hh_points group by team_id) s on s.team_id = t.id
   where t.active;
$$;

create or replace function hh_add_points(p_team int, p_player uuid, p_amount int, p_reason text, p_game text, p_source text)
returns void language plpgsql security definer set search_path = public as $$
begin
  if p_team is null or coalesce(p_amount, 0) = 0 then return; end if;
  insert into hh_points(team_id, player_id, amount, reason, game, source, created_by)
  values (p_team, p_player, p_amount, coalesce(p_reason, ''), coalesce(p_game, ''), coalesce(p_source, 'game'), 'game');
end $$;

-- ─── PLAYER SIGN-IN (name + PIN) ────────────────────────────────────────────
create or replace function hh_join(p_name text, p_pin text, p_team int)
returns jsonb language plpgsql security definer set search_path = public, extensions as $$
declare
  v_name text := regexp_replace(trim(coalesce(p_name, '')), '\s+', ' ', 'g');
  v_key text;
  me hh_players;
  v_token text;
  v_max int := hh_cfg_num(array['signin','maxTries'], 5)::int;
  v_lock int := hh_cfg_num(array['signin','lockMinutes'], 5)::int;
begin
  if length(v_name) < 2 or length(v_name) > 30 then
    return jsonb_build_object('ok', false, 'error', 'Your name should be 2 to 30 characters.');
  end if;
  if coalesce(p_pin, '') !~ '^[0-9]{4,8}$' then
    return jsonb_build_object('ok', false, 'error', 'Your PIN should be 4 to 8 digits.');
  end if;
  v_key := lower(v_name);
  select * into me from hh_players where name_key = v_key for update;

  if found then
    if me.locked_until is not null and me.locked_until > now() then
      return jsonb_build_object('ok', false, 'error',
        'Too many wrong PINs for this name. Try again in ' || ceil(extract(epoch from me.locked_until - now()) / 60)::int || ' minute(s), or ask an admin.');
    end if;
    if extensions.crypt(p_pin, me.pin_hash) <> me.pin_hash then
      update hh_players set
        locked_until = case when failed_attempts + 1 >= v_max then now() + make_interval(mins => v_lock) else locked_until end,
        failed_attempts = case when failed_attempts + 1 >= v_max then 0 else failed_attempts + 1 end
       where id = me.id;
      return jsonb_build_object('ok', false, 'error',
        'That name is already taken and the PIN does not match. If it is you, check your PIN. If not, add your surname.');
    end if;
    if me.repick then
      -- Admins asked everyone to choose their team again
      if p_team is null or not exists (select 1 from hh_teams where id = p_team and active) then
        return jsonb_build_object('ok', false, 'error', 'Welcome back! Pick your team colour, then tap the button again.');
      end if;
      update hh_players set team_id = p_team, repick = false, failed_attempts = 0, locked_until = null, last_seen = now() where id = me.id;
      me.team_id := p_team;
    else
      update hh_players set failed_attempts = 0, locked_until = null, last_seen = now() where id = me.id;
    end if;
  else
    if not hh_cfg_bool(array['signin','allowNew'], true) then
      return jsonb_build_object('ok', false, 'error', 'New sign-ups are closed. Ask an admin.');
    end if;
    if p_team is null or not exists (select 1 from hh_teams where id = p_team and active) then
      return jsonb_build_object('ok', false, 'error', 'Pick your team.');
    end if;
    insert into hh_players(name, name_key, team_id, pin_hash)
    values (v_name, v_key, p_team, extensions.crypt(p_pin, extensions.gen_salt('bf', 8)))
    returning * into me;
  end if;

  v_token := encode(extensions.gen_random_bytes(24), 'hex');
  insert into hh_sessions(token_hash, player_id) values (hh_hash(v_token), me.id);
  return jsonb_build_object('ok', true, 'token', v_token,
    'player', jsonb_build_object('id', me.id, 'name', me.name, 'team_id', me.team_id));
end $$;

create or replace function hh_signout(p_token text) returns void
language sql security definer set search_path = public, extensions as $$
  delete from hh_sessions where token_hash = hh_hash(coalesce(p_token, ''));
$$;

-- ─── THE MAIN POLL (home, scoreboard, activity centre) ─────────────────────
create or replace function hh_poll(p_token text, p_since_ann bigint default 0)
returns jsonb language plpgsql security definer set search_path = public, extensions as $$
declare
  me hh_players;
  v_me jsonb := null;
  sb jsonb := hh_state_get('scoreboard');
  v_frozen boolean := coalesce((sb->>'frozen')::boolean, false);
  v_reveal_at timestamptz := nullif(sb->>'reveal_at', '')::timestamptz;
  v_live boolean;
  v_totals jsonb;
  v_feed jsonb := '[]'::jsonb;
  v_people jsonb := '[]'::jsonb;
  v_feed_n int := hh_cfg_num(array['scoreboard','feedCount'], 8)::int;
  v_people_n int := hh_cfg_num(array['scoreboard','individualCount'], 10)::int;
begin
  if p_token is not null and p_token <> '' then
    select p.* into me from hh_sessions s join hh_players p on p.id = s.player_id where s.token_hash = hh_hash(p_token);
    if found then
      if me.last_seen < now() - interval '45 seconds' then
        update hh_players set last_seen = now() where id = me.id;
      end if;
      v_me := jsonb_build_object('id', me.id, 'name', me.name, 'team_id', me.team_id,
        'points', (select coalesce(sum(amount), 0) from hh_points where player_id = me.id));
    else
      v_me := jsonb_build_object('signed_out', true);
    end if;
  end if;

  v_live := (not v_frozen) or (v_reveal_at is not null and now() >= v_reveal_at);
  if v_live then
    v_totals := hh_team_totals();
    select coalesce(jsonb_agg(x order by x->>'at' desc), '[]'::jsonb) into v_feed from (
      select jsonb_build_object('id', pt.id, 'team_id', pt.team_id, 'amount', pt.amount, 'reason', pt.reason,
             'game', pt.game, 'name', pl.name, 'at', pt.created_at) as x
        from hh_points pt left join hh_players pl on pl.id = pt.player_id
       order by pt.id desc limit greatest(v_feed_n, 0)) f;
    if hh_cfg_bool(array['scoreboard','showIndividuals'], true) then
      select coalesce(jsonb_agg(x), '[]'::jsonb) into v_people from (
        select jsonb_build_object('id', pl.id, 'name', pl.name, 'team_id', pl.team_id, 'total', sum(pt.amount)::int) as x
          from hh_points pt join hh_players pl on pl.id = pt.player_id
         group by pl.id, pl.name, pl.team_id
        having sum(pt.amount) > 0
         order by sum(pt.amount) desc, pl.name limit greatest(v_people_n, 0)) f;
    end if;
  else
    v_totals := case when hh_cfg_bool(array['scoreboard','showSnapshotWhenFrozen'], true) then coalesce(sb->'snapshot', '[]'::jsonb) else null end;
  end if;

  return jsonb_build_object(
    'now', now(),
    'me', v_me,
    'settings_at', (select updated_at from hh_settings where key = 'app'),
    'teams', (select coalesce(jsonb_agg(jsonb_build_object('id', id, 'name', name, 'color', color, 'motto', motto, 'sort', sort) order by sort, id), '[]'::jsonb) from hh_teams where active),
    'scoreboard', jsonb_build_object('frozen', v_frozen and not v_live, 'totals', v_totals, 'feed', v_feed, 'people', v_people,
                    'reveal_at', v_reveal_at, 'reveal_id', sb->'reveal_id'),
    'activities', (select coalesce(jsonb_agg(jsonb_build_object('id', id, 'title', title, 'details', details, 'time', time_label, 'status', status) order by sort, id), '[]'::jsonb) from hh_activities where visible),
    'announcements', (select coalesce(jsonb_agg(jsonb_build_object('id', id, 'body', body, 'at', created_at) order by id desc), '[]'::jsonb)
                        from (select * from hh_announcements where visible order by id desc limit 5) a),
    'hunt', jsonb_build_object('status', coalesce(hh_state_get('hunt')->>'status', 'off'))
  );
end $$;

-- ─── ADMINS ─────────────────────────────────────────────────────────────────
create or replace function hh_claim_first_admin() returns boolean
language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is null then return false; end if;
  if exists (select 1 from hh_admins) then return hh_is_admin(); end if;
  insert into hh_admins(user_id, email) select id, email from auth.users where id = auth.uid();
  return true;
end $$;

create or replace function hh_admin_add(p_email text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_id uuid; v_email text; v_max int := hh_cfg_num(array['admins','max'], 5)::int;
begin
  if not hh_is_admin() then raise exception 'Only admins can do that.'; end if;
  if (select count(*) from hh_admins) >= v_max then
    raise exception 'The admin limit (%) is reached. Remove one first, or raise the limit in Settings.', v_max;
  end if;
  select id, email into v_id, v_email from auth.users where lower(email) = lower(trim(p_email)) limit 1;
  if v_id is null then
    raise exception 'No account uses that email yet. Ask them to open the site, tap "Admin" and create an account first.';
  end if;
  insert into hh_admins(user_id, email) values (v_id, v_email) on conflict (user_id) do nothing;
  return jsonb_build_object('user_id', v_id, 'email', v_email);
end $$;

create or replace function hh_admin_remove(p_user uuid) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not hh_is_admin() then raise exception 'Only admins can do that.'; end if;
  if (select count(*) from hh_admins) <= 1 then raise exception 'You cannot remove the last admin.'; end if;
  delete from hh_admins where user_id = p_user;
end $$;

create or replace function hh_admin_reset_pin(p_player uuid, p_pin text) returns void
language plpgsql security definer set search_path = public, extensions as $$
begin
  if not hh_is_admin() then raise exception 'Only admins can do that.'; end if;
  if coalesce(p_pin, '') !~ '^[0-9]{4,8}$' then raise exception 'The PIN should be 4 to 8 digits.'; end if;
  update hh_players set pin_hash = extensions.crypt(p_pin, extensions.gen_salt('bf', 8)), failed_attempts = 0, locked_until = null where id = p_player;
  delete from hh_sessions where player_id = p_player;
end $$;

create or replace function hh_admin_freeze(p_on boolean) returns void
language plpgsql security definer set search_path = public as $$
declare sb jsonb := hh_state_get('scoreboard');
begin
  if not hh_is_admin() then raise exception 'Only admins can do that.'; end if;
  if p_on then
    sb := sb || jsonb_build_object('frozen', true, 'snapshot', hh_team_totals(), 'reveal_at', null);
  else
    sb := sb || jsonb_build_object('frozen', false, 'reveal_at', null);
  end if;
  insert into hh_state(key, value, updated_at) values ('scoreboard', sb, now())
  on conflict (key) do update set value = excluded.value, updated_at = now();
end $$;

-- Starts the synchronised winner reveal p_seconds from now
create or replace function hh_admin_reveal(p_seconds int) returns timestamptz
language plpgsql security definer set search_path = public as $$
declare sb jsonb := hh_state_get('scoreboard'); v_at timestamptz := now() + make_interval(secs => greatest(coalesce(p_seconds, 10), 3));
begin
  if not hh_is_admin() then raise exception 'Only admins can do that.'; end if;
  if not coalesce((sb->>'frozen')::boolean, false) then
    sb := sb || jsonb_build_object('frozen', true, 'snapshot', hh_team_totals());
  end if;
  sb := sb || jsonb_build_object('reveal_at', v_at, 'reveal_id', coalesce((sb->>'reveal_id')::int, 0) + 1);
  insert into hh_state(key, value, updated_at) values ('scoreboard', sb, now())
  on conflict (key) do update set value = excluded.value, updated_at = now();
  return v_at;
end $$;

create or replace function hh_admin_overview() returns jsonb
language plpgsql security definer set search_path = public as $$
begin
  if not hh_is_admin() then raise exception 'Only admins can do that.'; end if;
  return jsonb_build_object(
    'now', now(),
    'players', (select count(*) from hh_players),
    'online', (select count(*) from hh_players where last_seen > now() - interval '90 seconds'),
    'teams', (select coalesce(jsonb_agg(jsonb_build_object('team_id', t.id, 'players', (select count(*) from hh_players p where p.team_id = t.id),
                 'online', (select count(*) from hh_players p where p.team_id = t.id and p.last_seen > now() - interval '90 seconds')) order by t.sort, t.id), '[]'::jsonb) from hh_teams t where t.active),
    'totals', hh_team_totals(),
    'rooms', (select coalesce(jsonb_agg(jsonb_build_object('code', r.code, 'name', r.name, 'status', r.status, 'is_public', r.is_public,
                 'players', (select count(*) from hh_room_players rp where rp.room_id = r.id),
                 'alive', (select count(*) from hh_room_players rp where rp.room_id = r.id and rp.alive and rp.role = 'player')) order by r.id desc), '[]'::jsonb)
                from hh_rooms r where r.status in ('lobby', 'live') or r.ended_at > now() - interval '30 minutes'),
    'hunt', (select coalesce(jsonb_agg(jsonb_build_object('team_id', h.team_id, 'step', h.step, 'total', coalesce(array_length(hh_hunt_order(), 1), 0),
                 'stage', h.stage, 'hints', h.hints_used, 'wrong', h.wrong_scans, 'locked_until', h.locked_until,
                 'code', (select slot from hh_hunt_codes where id = h.code_id),
                 'navigator', (select name from hh_players where id = h.navigator_player))), '[]'::jsonb) from hh_hunt_teams h),
    'hunt_state', hh_state_get('hunt'),
    'scoreboard', hh_state_get('scoreboard'),
    'log', (select coalesce(jsonb_agg(x), '[]'::jsonb) from (
              select jsonb_build_object('at', at, 'text', txt) as x from (
                select created_at as at, actor || ': ' || action || ' ' || target as txt from hh_audit
                union all
                select e.created_at, '[' || r.code || '] ' || e.body from hh_room_events e join hh_rooms r on r.id = e.room_id
                union all
                select created_at, 'Points ' || case when amount > 0 then '+' else '' end || amount || ' to ' ||
                       (select name from hh_teams where id = team_id) || coalesce(' (' || nullif(reason, '') || ')', '') from hh_points where source <> 'admin'
              ) u order by at desc limit 40) l)
  );
end $$;

-- Wipe parts of the event. p_what: points | rooms | hunt | charades | karaoke | players | announcements
create or replace function hh_admin_reset(p_what text) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not hh_is_admin() then raise exception 'Only admins can do that.'; end if;
  if p_what = 'points' then
    delete from hh_points where true;
    delete from hh_state where key = 'scoreboard';
  elsif p_what = 'rooms' then delete from hh_rooms where true;
  elsif p_what = 'hunt' then
    update hh_hunt_teams set step = 0, stage = 'find', hint_shown = false, hints_used = 0, wrong_scans = 0, locked_until = null,
      navigator_player = null, navigator_session = null, finished_at = null, last_message = '', code_id = null, last_wrong = '', updated_at = now() where true;
    update hh_hunt_codes set claimed_by = null, claimed_at = null where true;
    delete from hh_hunt_appeals where true;
    delete from hh_state where key = 'hunt';
  elsif p_what = 'charades' then
    update hh_charades_words set used = false where true;
    delete from hh_state where key = 'charades';
  elsif p_what = 'karaoke' then
    delete from hh_karaoke_ratings where true;
    update hh_karaoke_songs set done = false, points_given = false where true;
    delete from hh_state where key = 'karaoke';
  elsif p_what = 'players' then delete from hh_players where true;
  elsif p_what = 'announcements' then delete from hh_announcements where true;
  else raise exception 'Unknown reset: %', p_what;
  end if;
  insert into hh_audit(actor, action, target) values ((select email from hh_admins where user_id = auth.uid()), 'reset', p_what);
end $$;

drop function if exists hh_room_finish(int);

-- ─── LAST MAN STANDING (v4) ─────────────────────────────────────────────────
-- Everyone has attack tokens (1 token = 1 life off someone). Rounds are timed; each
-- round gives +1 token and deals every regular player 2 of Shield / Redirect /
-- Supply drop to pick 1 from. Attacking a bad egg or a Redirect bounces back, and the
-- attacker cannot tell which. Other players' lives are never shown. The feed names
-- whoever is on the receiving end and calls the doer "someone".
create or replace function hh_lms_rules(p_rules jsonb) returns jsonb
language sql stable security definer set search_path = public as $$
  select jsonb_build_object('lives', 3, 'bad_eggs', 0, 'bad_ratio', 8, 'cooldown', 0,
                            'show_bad_count', true, 'chat', true, 'ghost_chat', false, 'late_join', false,
                            'win_points', 50, 'kill_points', 0, 'backfire_points', 0, 'reveal_roles_at_end', true,
                            'bad_lives', 0, 'round_seconds', 60, 'tokens_start', 0, 'tokens_min', 4, 'tokens_max', 10,
                            'tokens_per_round', 1, 'trade_cost', 3, 'supply_tokens', 2, 'investigate_delay', 60,
                            'abilities', true, 'no_hiding', true, 'no_hiding_at', 3, 'nicknames', false)
         || coalesce(hh_cfg() #> '{lms,defaults}', '{}'::jsonb)
         || coalesce(p_rules, '{}'::jsonb);
$$;

create or replace function hh_room_code() returns text
language plpgsql volatile set search_path = public as $$
declare a text := 'ABCDEFGHJKLMNPQRSTUVWXYZ'; c text; i int;
begin
  loop
    c := '';
    for i in 1..4 loop c := c || substr(a, 1 + floor(random() * length(a))::int, 1); end loop;
    exit when not exists (select 1 from hh_rooms where code = c);
  end loop;
  return c;
end $$;

-- Public feed line (p_player null) or a private note for one player
create or replace function hh_room_event(p_room int, p_kind text, p_body text) returns void
language sql security definer set search_path = public as $$
  insert into hh_room_events(room_id, kind, body) values (p_room, p_kind, p_body);
$$;
create or replace function hh_room_note(p_room int, p_player uuid, p_kind text, p_body text) returns void
language sql security definer set search_path = public as $$
  insert into hh_room_events(room_id, kind, body, player_id) values (p_room, p_kind, p_body, p_player);
$$;

-- The name shown inside a room: the nickname when the room uses nicknames
create or replace function hh_rp_name(p_room int, p_player uuid) returns text
language sql stable security definer set search_path = public as $$
  select case when coalesce((r.rules->>'nicknames')::boolean, false) and rp.nickname <> '' then rp.nickname else p.name end
    from hh_room_players rp join hh_players p on p.id = rp.player_id join hh_rooms r on r.id = rp.room_id
   where rp.room_id = p_room and rp.player_id = p_player;
$$;

create or replace function hh_lms_start_tokens(p_rules jsonb, p_players int) returns int
language sql immutable set search_path = public as $$
  select case when coalesce((p_rules->>'tokens_start')::int, 0) > 0 then (p_rules->>'tokens_start')::int
              else least(greatest(ceil(p_players / 2.0)::int, coalesce((p_rules->>'tokens_min')::int, 4)), coalesce((p_rules->>'tokens_max')::int, 10)) end;
$$;

-- Knock a player out
create or replace function hh_room_ko(p_room int, p_player uuid) returns void
language plpgsql security definer set search_path = public as $$
begin
  update hh_room_players set alive = false, lives = 0, eliminated_at = now(), shield = false, redirect = false
   where room_id = p_room and player_id = p_player and alive;
  if found then
    perform hh_room_event(p_room, 'out', hh_rp_name(p_room, p_player) || ' is out!');
    perform hh_room_note(p_room, p_player, 'me-bad', 'You are out of this game. You can keep watching.');
  end if;
end $$;

-- Ends the game when one regular player (or none) is left. Records results for profiles.
create or replace function hh_room_end_game(p_room int, p_force boolean default false) returns void
language plpgsql security definer set search_path = public as $$
declare r hh_rooms; n int; w uuid; wteam int;
begin
  select * into r from hh_rooms where id = p_room;
  if r.status <> 'live' then return; end if;
  select count(*) into n from hh_room_players where room_id = p_room and role = 'player' and alive;
  if n > 1 and not p_force then return; end if;
  if n = 1 then
    select rp.player_id, p.team_id into w, wteam from hh_room_players rp join hh_players p on p.id = rp.player_id
     where rp.room_id = p_room and rp.role = 'player' and rp.alive limit 1;
  end if;
  update hh_rooms set status = 'ended', ended_at = now(), winner_player_id = w, turn_ends_at = null where id = p_room;
  -- Places: the winner first, then everyone else by how long they lasted
  with ordered as (
    select player_id, row_number() over (order by (player_id = w) desc nulls last, alive desc, eliminated_at desc nulls first) as pl
      from hh_room_players where room_id = p_room and role = 'player')
  update hh_room_players rp set place = o.pl from ordered o where rp.room_id = p_room and rp.player_id = o.player_id;
  insert into hh_lms_results(room_id, room_name, game_no, player_id, nickname, role, place, won, attacks, hits, kills)
  select p_room, r.name, r.round, rp.player_id, rp.nickname, rp.role, rp.place, coalesce(rp.player_id = w, false), rp.attacks, rp.hits, rp.kills
    from hh_room_players rp where rp.room_id = p_room;
  if w is not null then
    perform hh_room_event(p_room, 'win', hh_rp_name(p_room, w) || ' is the last one standing and wins!');
    perform hh_add_points(wteam, w, coalesce((r.rules->>'win_points')::int, 0), 'Last Man Standing winner', 'Last Man Standing', 'lms');
  elsif not p_force then
    perform hh_room_event(p_room, 'win', 'Nobody is left standing. No winner this game.');
  end if;
end $$;

-- Starts a new timed round: +tokens, fresh abilities, no-hiding warning
create or replace function hh_room_new_turn(p_room int, p_prev_end timestamptz, p_first boolean) returns void
language plpgsql security definer set search_path = public as $$
declare r hh_rooms; v_secs int; v_regs int; v_end timestamptz; v_per int; v_hide int; v_msg text;
begin
  select * into r from hh_rooms where id = p_room;
  v_secs := least(greatest(coalesce((r.rules->>'round_seconds')::int, 60), 15), 600);
  v_end := case when p_prev_end is not null and p_prev_end + make_interval(secs => v_secs) > now() then p_prev_end + make_interval(secs => v_secs)
                else now() + make_interval(secs => v_secs) end;
  select count(*) into v_regs from hh_room_players where room_id = p_room and role = 'player' and alive;
  update hh_rooms set turn = case when p_first then 1 else turn + 1 end, turn_ends_at = v_end, turn_regulars = v_regs where id = p_room
  returning * into r;
  v_per := greatest(coalesce((r.rules->>'tokens_per_round')::int, 1), 0);
  if not p_first and v_per > 0 then
    update hh_room_players set tokens = tokens + v_per where room_id = p_room and alive;
  end if;
  update hh_room_players rp set ability = null, shield = false, redirect = false, attacked_turn = false,
         offer = case when coalesce((r.rules->>'abilities')::boolean, true) and rp.role = 'player' and rp.alive
                      then (select array_agg(x) from (select x from unnest(array['shield', 'redirect', 'supply']) x
                                                       where rp.player_id is not null order by random() limit 2) s)
                      else '{}' end
   where rp.room_id = p_room;
  v_hide := coalesce((r.rules->>'no_hiding_at')::int, 3);
  v_msg := 'Round ' || r.turn || ' (' || v_secs || 's).' || case when not p_first and v_per > 0 then ' Everyone gets +' || v_per || ' token' || case when v_per = 1 then '' else 's' end || '.' else '' end;
  if coalesce((r.rules->>'no_hiding')::boolean, true) and v_regs between 2 and v_hide then
    v_msg := v_msg || ' Only ' || v_regs || ' left: NO HIDING! Attack this round or lose a life.';
  end if;
  perform hh_room_event(p_room, 'round', v_msg);
end $$;

-- Ends the current round: the no-hiding rule, then clears this round's abilities
create or replace function hh_room_end_turn(p_room int) returns void
language plpgsql security definer set search_path = public as $$
declare r hh_rooms; v_spare uuid; x record;
begin
  select * into r from hh_rooms where id = p_room;
  if coalesce((r.rules->>'no_hiding')::boolean, true) and r.turn_regulars between 2 and coalesce((r.rules->>'no_hiding_at')::int, 3)
     and exists (select 1 from hh_room_players where room_id = p_room and role = 'player' and alive and not attacked_turn) then
    -- If the rule would knock out every regular player still standing, the one who attacked most recently survives
    if not exists (select 1 from hh_room_players where room_id = p_room and role = 'player' and alive and (attacked_turn or lives > 1)) then
      select player_id into v_spare from hh_room_players where room_id = p_room and role = 'player' and alive
       order by last_attack_at desc nulls last, random() limit 1;
    end if;
    for x in select player_id from hh_room_players where room_id = p_room and role = 'player' and alive and not attacked_turn
              and player_id is distinct from v_spare loop
      update hh_room_players set lives = lives - 1 where room_id = p_room and player_id = x.player_id;
      perform hh_room_event(p_room, 'hide', hh_rp_name(p_room, x.player_id) || ' did not attack and lost a life.');
      perform hh_room_note(p_room, x.player_id, 'me-bad', 'You did not attack this round: −1 life.');
      if (select lives from hh_room_players where room_id = p_room and player_id = x.player_id) <= 0 then
        perform hh_room_ko(p_room, x.player_id);
      end if;
    end loop;
    if v_spare is not null then
      perform hh_room_note(p_room, v_spare, 'me', 'You did not attack, but you attacked most recently, so you survive.');
    end if;
    perform hh_room_end_game(p_room);
  end if;
  update hh_room_players set shield = false, redirect = false, ability = null, offer = '{}', attacked_turn = false where room_id = p_room;
end $$;

-- Moves the game on when a round's time is up. Every room action and poll calls this.
create or replace function hh_room_tick(p_room int) returns void
language plpgsql security definer set search_path = public as $$
declare r hh_rooms;
begin
  select * into r from hh_rooms where id = p_room;
  if r.status <> 'live' or r.turn_ends_at is null or r.turn_ends_at > now() then return; end if;
  select * into r from hh_rooms where id = p_room for update;
  if r.status <> 'live' or r.turn_ends_at is null or r.turn_ends_at > now() then return; end if;
  perform hh_room_end_turn(p_room);
  select * into r from hh_rooms where id = p_room;
  if r.status = 'live' then perform hh_room_new_turn(p_room, r.turn_ends_at, false); end if;
end $$;

-- Creates a room. p_token null = an admin creating it (no host).
create or replace function hh_room_create(p_token text, p_name text, p_public boolean, p_max int, p_rules jsonb)
returns jsonb language plpgsql security definer set search_path = public, extensions as $$
declare me hh_players; r hh_rooms; v_cap int := hh_cfg_num(array['lms','maxPlayers'], 50)::int; v_rules jsonb;
begin
  if p_token is null then
    if not hh_is_admin() then raise exception 'Only admins can do that.'; end if;
  else
    me := hh_me(p_token);
    if not hh_cfg_bool(array['lms','enabled'], true) then raise exception 'Last Man Standing is closed right now.'; end if;
    if not hh_cfg_bool(array['lms','playersCanCreate'], true) then raise exception 'Only admins can create rooms right now.'; end if;
  end if;
  v_rules := case when p_token is null or hh_cfg_bool(array['lms','playersCanSetRules'], true) then hh_lms_rules(p_rules) else hh_lms_rules(null) end;
  insert into hh_rooms(code, name, is_public, host_player_id, max_players, rules)
  values (hh_room_code(), coalesce(nullif(trim(p_name), ''), 'Last Man Standing'), coalesce(p_public, true),
          case when p_token is null then null else me.id end,
          least(greatest(coalesce(p_max, v_cap), 3), v_cap), v_rules)
  returning * into r;
  if p_token is not null then
    delete from hh_room_players rp using hh_rooms x where x.id = rp.room_id and rp.player_id = me.id and x.status = 'lobby';
    insert into hh_room_players(room_id, player_id) values (r.id, me.id);
  end if;
  perform hh_room_event(r.id, 'info', 'Room created' || coalesce(' by ' || me.name, '') || '.' ||
    case when coalesce((v_rules->>'nicknames')::boolean, false) then ' Nicknames are on: choose yours before the game starts.' else '' end);
  return jsonb_build_object('code', r.code);
end $$;

create or replace function hh_room_list(p_token text) returns jsonb
language plpgsql security definer set search_path = public, extensions as $$
declare me hh_players;
begin
  me := hh_me(p_token);
  return (select coalesce(jsonb_agg(jsonb_build_object('code', r.code, 'name', r.name, 'status', r.status, 'is_public', r.is_public,
            'max', r.max_players, 'host', (select name from hh_players where id = r.host_player_id),
            'nicknames', coalesce((r.rules->>'nicknames')::boolean, false),
            'count', (select count(*) from hh_room_players rp where rp.room_id = r.id),
            'mine', exists (select 1 from hh_room_players rp where rp.room_id = r.id and rp.player_id = me.id)) order by r.id desc), '[]'::jsonb)
            from hh_rooms r
           where r.status in ('lobby', 'live')
             and (r.is_public or exists (select 1 from hh_room_players rp where rp.room_id = r.id and rp.player_id = me.id)));
end $$;

create or replace function hh_room_join(p_token text, p_code text) returns jsonb
language plpgsql security definer set search_path = public, extensions as $$
declare me hh_players; r hh_rooms; n int;
begin
  me := hh_me(p_token);
  select * into r from hh_rooms where code = upper(trim(p_code)) for update;
  if not found or r.status not in ('lobby', 'live') then raise exception 'No open room has that code.'; end if;
  if exists (select 1 from hh_room_players where room_id = r.id and player_id = me.id) then
    return jsonb_build_object('code', r.code);
  end if;
  if r.status = 'live' and (not coalesce((r.rules->>'late_join')::boolean, false) or coalesce((r.rules->>'nicknames')::boolean, false)) then
    raise exception 'That game has already started. Wait for the next one.';
  end if;
  select count(*) into n from hh_room_players where room_id = r.id;
  if n >= r.max_players then raise exception 'That room is full (% players).', r.max_players; end if;
  delete from hh_room_players rp using hh_rooms x where x.id = rp.room_id and rp.player_id = me.id and x.status = 'lobby';
  insert into hh_room_players(room_id, player_id, lives, alive, tokens)
  values (r.id, me.id, coalesce((r.rules->>'lives')::int, 3), true, case when r.status = 'live' then r.start_tokens else 0 end);
  -- With nicknames, the join is announced once the player has chosen one
  if not coalesce((r.rules->>'nicknames')::boolean, false) then perform hh_room_event(r.id, 'join', me.name || ' joined.'); end if;
  return jsonb_build_object('code', r.code);
end $$;

-- Choose or change your nickname (lobby only)
create or replace function hh_room_nick(p_token text, p_code text, p_nick text) returns jsonb
language plpgsql security definer set search_path = public, extensions as $$
declare me hh_players; r hh_rooms; v text := regexp_replace(trim(coalesce(p_nick, '')), '\s+', ' ', 'g'); v_old text;
begin
  me := hh_me(p_token);
  select * into r from hh_rooms where code = upper(trim(p_code)) for update;
  if not found then raise exception 'Room not found.'; end if;
  if r.status <> 'lobby' then raise exception 'Nicknames can only be changed before the game starts.'; end if;
  if not exists (select 1 from hh_room_players where room_id = r.id and player_id = me.id) then raise exception 'Join the room first.'; end if;
  if length(v) < 2 or length(v) > 20 then raise exception 'Your nickname should be 2 to 20 characters.'; end if;
  if exists (select 1 from hh_room_players rp join hh_players p on p.id = rp.player_id
              where rp.room_id = r.id and rp.player_id <> me.id and (lower(rp.nickname) = lower(v) or p.name_key = lower(v))) then
    raise exception 'Someone in this room already uses that name. Pick another.';
  end if;
  select nickname into v_old from hh_room_players where room_id = r.id and player_id = me.id;
  update hh_room_players set nickname = v where room_id = r.id and player_id = me.id;
  if v_old = '' then perform hh_room_event(r.id, 'join', v || ' joined.'); end if;
  return jsonb_build_object('ok', true, 'nickname', v);
end $$;

create or replace function hh_room_leave(p_token text, p_code text) returns void
language plpgsql security definer set search_path = public, extensions as $$
declare me hh_players; r hh_rooms; rp hh_room_players;
begin
  me := hh_me(p_token);
  select * into r from hh_rooms where code = upper(trim(p_code)) for update;
  if not found then return; end if;
  select * into rp from hh_room_players where room_id = r.id and player_id = me.id;
  if not found then return; end if;
  if r.status = 'live' and rp.alive then
    perform hh_room_event(r.id, 'out', hh_rp_name(r.id, me.id) || ' left the game.');
    update hh_room_players set alive = false, lives = 0, eliminated_at = now() where room_id = r.id and player_id = me.id;
    perform hh_room_end_game(r.id);
  elsif r.status <> 'live' then
    perform hh_room_event(r.id, 'leave', case when coalesce((r.rules->>'nicknames')::boolean, false) and rp.nickname = '' then 'A player left the room.' else hh_rp_name(r.id, me.id) || ' left the room.' end);
    delete from hh_room_players where room_id = r.id and player_id = me.id;
    if r.host_player_id = me.id then
      update hh_rooms set host_player_id = (select player_id from hh_room_players where room_id = r.id order by joined_at limit 1) where id = r.id;
    end if;
    if not exists (select 1 from hh_room_players where room_id = r.id) and r.host_player_id is not null then
      update hh_rooms set status = 'closed', ended_at = now() where id = r.id;
    end if;
  end if;
end $$;

-- Deals roles and tokens, then starts round 1. Called by the host (token) or an admin (token null).
create or replace function hh_room_start(p_token text, p_code text) returns void
language plpgsql security definer set search_path = public, extensions as $$
declare me hh_players; r hh_rooms; n int; bad int; v_min int := hh_cfg_num(array['lms','minPlayers'], 3)::int; v_tok int; v_missing int;
begin
  select * into r from hh_rooms where code = upper(trim(p_code)) for update;
  if not found then raise exception 'Room not found.'; end if;
  if p_token is null then
    if not hh_is_admin() then raise exception 'Only admins can do that.'; end if;
  else
    me := hh_me(p_token);
    if r.host_player_id is distinct from me.id and not hh_is_admin() then raise exception 'Only the moderator can start the game.'; end if;
  end if;
  if r.status not in ('lobby', 'ended') then raise exception 'This game is already running.'; end if;
  select count(*) into n from hh_room_players where room_id = r.id;
  if n < v_min then raise exception 'You need at least % players to start.', v_min; end if;
  -- Players who have not chosen a nickname by now simply play under their sign-in name
  bad := coalesce((r.rules->>'bad_eggs')::int, 0);
  if bad <= 0 then bad := greatest(1, floor(n / greatest(coalesce((r.rules->>'bad_ratio')::numeric, 8), 1))::int); end if;
  if n - bad < 2 then bad := greatest(n - 2, 0); end if;
  v_tok := hh_lms_start_tokens(r.rules, n);
  with ranked as (select player_id, row_number() over (order by random()) as rn from hh_room_players where room_id = r.id)
  update hh_room_players rp set role = case when ranked.rn <= bad then 'bad' else 'player' end,
         lives = case when ranked.rn <= bad then greatest(coalesce((r.rules->>'bad_lives')::int, 0), 0) else coalesce((r.rules->>'lives')::int, 3) end,
         alive = true, kills = 0, last_attack_at = null, eliminated_at = null, tokens = v_tok, offer = '{}', ability = null,
         shield = false, redirect = false, attacked_turn = false, investigated = null, investigate_at = null,
         attacks = 0, hits = 0, bounced = 0, trades = 0, abilities_used = 0, place = null
    from ranked where rp.room_id = r.id and rp.player_id = ranked.player_id;
  update hh_rooms set status = 'live', started_at = now(), ended_at = null, winner_player_id = null, round = round + 1, start_tokens = v_tok
   where id = r.id returning * into r;
  perform hh_room_event(r.id, 'start', 'Game ' || r.round || ' has started with ' || n || ' players' ||
    case when coalesce((r.rules->>'show_bad_count')::boolean, true) then ' and ' || bad || ' bad egg' || case when bad = 1 then '' else 's' end else '' end ||
    '. Everyone has ' || v_tok || ' attack tokens. Good luck!');
  perform hh_room_new_turn(r.id, null, true);
end $$;

create or replace function hh_room_attack(p_token text, p_code text, p_target uuid) returns jsonb
language plpgsql security definer set search_path = public, extensions as $$
declare me hh_players; r hh_rooms; a hh_room_players; t hh_room_players; v_cd numeric; v_bounce boolean := false;
        v_unlimited_bad boolean; v_tname text;
begin
  me := hh_me(p_token);
  select * into r from hh_rooms where code = upper(trim(p_code));
  if not found then raise exception 'Room not found.'; end if;
  perform hh_room_tick(r.id);
  select * into r from hh_rooms where id = r.id for update;
  if r.status <> 'live' then raise exception 'The game is not running.'; end if;
  select * into a from hh_room_players where room_id = r.id and player_id = me.id;
  if not found then raise exception 'You are not in this room.'; end if;
  if not a.alive then raise exception 'You are out of this game.'; end if;
  if p_target = me.id then raise exception 'You cannot attack yourself.'; end if;
  select * into t from hh_room_players where room_id = r.id and player_id = p_target;
  if not found then raise exception 'That player is not in this room.'; end if;
  if not t.alive then raise exception 'That player is already out. Your token was not used.'; end if;
  if a.tokens <= 0 then raise exception 'You have no attack tokens left. You get more at the start of the next round.'; end if;
  v_cd := greatest(coalesce((r.rules->>'cooldown')::numeric, 0), 1);
  if a.last_attack_at is not null and a.last_attack_at > now() - make_interval(secs => v_cd) then
    raise exception 'Wait % more second(s) before attacking again.', ceil(extract(epoch from a.last_attack_at + make_interval(secs => v_cd) - now()));
  end if;
  v_unlimited_bad := coalesce((r.rules->>'bad_lives')::int, 0) <= 0;
  v_tname := hh_rp_name(r.id, p_target);
  update hh_room_players set tokens = tokens - 1, attacks = attacks + 1, attacked_turn = true, last_attack_at = now()
   where room_id = r.id and player_id = me.id;
  perform hh_room_event(r.id, 'attack', 'Someone attacked ' || v_tname || '.');

  if t.role = 'bad' then
    v_bounce := true;
    perform hh_room_note(r.id, p_target, 'me', 'Someone attacked you. It bounced back to them.');
    perform hh_add_points((select team_id from hh_players where id = p_target), p_target,
      coalesce((r.rules->>'backfire_points')::int, 0), 'Backfire in Last Man Standing', 'Last Man Standing', 'lms');
    if not v_unlimited_bad then
      update hh_room_players set lives = lives - 1 where room_id = r.id and player_id = p_target returning * into t;
      perform hh_room_note(r.id, p_target, 'me-bad', 'You lost a life (' || greatest(t.lives, 0) || ' left).');
      if t.lives <= 0 then perform hh_room_ko(r.id, p_target); end if;
    end if;
  elsif t.redirect then
    v_bounce := true;
    update hh_room_players set redirect = false where room_id = r.id and player_id = p_target;
    perform hh_room_note(r.id, p_target, 'me-good', 'Your Redirect sent an attack back to the attacker.');
  elsif t.shield then
    update hh_room_players set shield = false where room_id = r.id and player_id = p_target;
    perform hh_room_note(r.id, p_target, 'me-good', 'Your Shield blocked an attack.');
  else
    update hh_room_players set lives = lives - 1 where room_id = r.id and player_id = p_target returning * into t;
    update hh_room_players set hits = hits + 1 where room_id = r.id and player_id = me.id;
    if t.lives <= 0 then
      update hh_room_players set kills = kills + 1 where room_id = r.id and player_id = me.id;
      perform hh_add_points(me.team_id, me.id, coalesce((r.rules->>'kill_points')::int, 0), 'Knock-out in Last Man Standing', 'Last Man Standing', 'lms');
      perform hh_room_ko(r.id, p_target);
    else
      perform hh_room_note(r.id, p_target, 'me-bad', 'Someone attacked you: −1 life (' || t.lives || ' left).');
    end if;
  end if;

  if v_bounce then
    update hh_room_players set bounced = bounced + 1 where room_id = r.id and player_id = me.id;
    if not (a.role = 'bad' and v_unlimited_bad) then
      update hh_room_players set lives = lives - 1 where room_id = r.id and player_id = me.id returning * into a;
      if a.lives <= 0 then perform hh_room_ko(r.id, me.id); end if;
    end if;
  end if;
  perform hh_room_end_game(r.id);
  select * into a from hh_room_players where room_id = r.id and player_id = me.id;
  return jsonb_build_object('result', case when v_bounce then 'bounced' else 'sent' end,
    'message', case when v_bounce then 'Your attack bounced back. −1 life.' else 'Attack sent.' end,
    'tokens', a.tokens, 'lives', a.lives, 'alive', a.alive);
end $$;

-- Pick this round's ability: shield | redirect | supply
create or replace function hh_room_ability(p_token text, p_code text, p_pick text) returns jsonb
language plpgsql security definer set search_path = public, extensions as $$
declare me hh_players; r hh_rooms; a hh_room_players; v_n int; v_msg text;
begin
  me := hh_me(p_token);
  select * into r from hh_rooms where code = upper(trim(p_code));
  if not found then raise exception 'Room not found.'; end if;
  perform hh_room_tick(r.id);
  select * into r from hh_rooms where id = r.id for update;
  if r.status <> 'live' then raise exception 'The game is not running.'; end if;
  select * into a from hh_room_players where room_id = r.id and player_id = me.id;
  if not found or not a.alive then raise exception 'You are not playing right now.'; end if;
  if a.ability is not null then raise exception 'You already used your ability this round.'; end if;
  if not (p_pick = any(a.offer)) then raise exception 'That ability is not one of your two this round.'; end if;
  update hh_room_players set ability = p_pick, abilities_used = abilities_used + 1,
         shield = shield or p_pick = 'shield', redirect = redirect or p_pick = 'redirect',
         tokens = tokens + case when p_pick = 'supply' then greatest(coalesce((r.rules->>'supply_tokens')::int, 2), 0) else 0 end
   where room_id = r.id and player_id = me.id;
  v_n := greatest(coalesce((r.rules->>'supply_tokens')::int, 2), 0);
  perform hh_room_event(r.id, 'ability', case p_pick when 'shield' then 'Someone used a Shield.' when 'redirect' then 'Someone used a Redirect.' else 'Someone called in a supply drop.' end);
  v_msg := case p_pick when 'shield' then 'Shield is up. It blocks the first attack on you this round.'
                       when 'redirect' then 'Redirect is ready. The first attack on you this round bounces back to the attacker.'
                       else 'Supply drop! +' || v_n || ' tokens.' end;
  return jsonb_build_object('ok', true, 'message', v_msg);
end $$;

-- Investigate: once per game, learn whether a player is a bad egg (result after a delay)
create or replace function hh_room_investigate(p_token text, p_code text, p_target uuid) returns jsonb
language plpgsql security definer set search_path = public, extensions as $$
declare me hh_players; r hh_rooms; a hh_room_players; v_delay int;
begin
  me := hh_me(p_token);
  select * into r from hh_rooms where code = upper(trim(p_code));
  if not found then raise exception 'Room not found.'; end if;
  perform hh_room_tick(r.id);
  select * into r from hh_rooms where id = r.id for update;
  if r.status <> 'live' then raise exception 'The game is not running.'; end if;
  select * into a from hh_room_players where room_id = r.id and player_id = me.id;
  if not found or not a.alive then raise exception 'You are not playing right now.'; end if;
  if a.role = 'bad' then raise exception 'Bad eggs cannot investigate.'; end if;
  if a.investigate_at is not null then raise exception 'You have already used your investigation this game.'; end if;
  if p_target = me.id then raise exception 'Pick someone else.'; end if;
  if not exists (select 1 from hh_room_players where room_id = r.id and player_id = p_target and alive) then raise exception 'Pick a player who is still in.'; end if;
  v_delay := greatest(coalesce((r.rules->>'investigate_delay')::int, 60), 0);
  update hh_room_players set investigated = p_target, investigate_at = now() where room_id = r.id and player_id = me.id;
  perform hh_room_event(r.id, 'ability', 'Someone used Investigate.');
  return jsonb_build_object('ok', true, 'message', 'Investigating ' || hh_rp_name(r.id, p_target) || '. Your result arrives in ' || v_delay || ' seconds.');
end $$;

-- Trade tokens for a life, as often as you can afford it
create or replace function hh_room_trade(p_token text, p_code text) returns jsonb
language plpgsql security definer set search_path = public, extensions as $$
declare me hh_players; r hh_rooms; a hh_room_players; v_cost int;
begin
  me := hh_me(p_token);
  select * into r from hh_rooms where code = upper(trim(p_code));
  if not found then raise exception 'Room not found.'; end if;
  perform hh_room_tick(r.id);
  select * into r from hh_rooms where id = r.id for update;
  if r.status <> 'live' then raise exception 'The game is not running.'; end if;
  select * into a from hh_room_players where room_id = r.id and player_id = me.id;
  if not found or not a.alive then raise exception 'You are not playing right now.'; end if;
  v_cost := greatest(coalesce((r.rules->>'trade_cost')::int, 3), 1);
  if a.tokens < v_cost then raise exception 'You need % tokens to trade for a life.', v_cost; end if;
  update hh_room_players set tokens = tokens - v_cost, lives = lives + 1, trades = trades + 1 where room_id = r.id and player_id = me.id returning * into a;
  perform hh_room_event(r.id, 'ability', 'Someone traded tokens for a life.');
  return jsonb_build_object('ok', true, 'message', 'Traded ' || v_cost || ' tokens for 1 life.', 'tokens', a.tokens, 'lives', a.lives);
end $$;

-- Moderator or admin: end without a winner, back to the lobby, close, or switch nicknames (lobby)
create or replace function hh_room_control(p_token text, p_code text, p_action text) returns void
language plpgsql security definer set search_path = public, extensions as $$
declare me hh_players; r hh_rooms;
begin
  select * into r from hh_rooms where code = upper(trim(p_code)) for update;
  if not found then raise exception 'Room not found.'; end if;
  if p_token is null then
    if not hh_is_admin() then raise exception 'Only admins can do that.'; end if;
  else
    me := hh_me(p_token);
    if r.host_player_id is distinct from me.id and not hh_is_admin() then raise exception 'Only the moderator can do that.'; end if;
  end if;
  if p_action = 'end' then
    if r.status = 'live' then
      perform hh_room_end_game(r.id, true);
      update hh_rooms set winner_player_id = null where id = r.id;
      perform hh_room_event(r.id, 'win', 'The moderator ended this game. No winner.');
    end if;
  elsif p_action = 'again' then
    update hh_rooms set status = 'lobby', winner_player_id = null, started_at = null, ended_at = null, turn = 0, turn_ends_at = null where id = r.id;
    update hh_room_players set role = 'player', lives = coalesce((r.rules->>'lives')::int, 3), alive = true, kills = 0, tokens = 0,
           last_attack_at = null, eliminated_at = null, offer = '{}', ability = null, shield = false, redirect = false,
           attacked_turn = false, investigated = null, investigate_at = null, place = null where room_id = r.id;
    perform hh_room_event(r.id, 'info', 'Back in the lobby. Waiting for the moderator to start the next game.');
  elsif p_action in ('nicknames_on', 'nicknames_off') then
    if r.status <> 'lobby' then raise exception 'Change this before the game starts.'; end if;
    update hh_rooms set rules = rules || jsonb_build_object('nicknames', p_action = 'nicknames_on') where id = r.id;
    perform hh_room_event(r.id, 'info', case when p_action = 'nicknames_on' then 'Nicknames are on. Choose yours before the game starts.' else 'Nicknames are off. Real names will be used.' end);
  elsif p_action = 'close' then
    update hh_rooms set status = 'closed', ended_at = now(), turn_ends_at = null where id = r.id;
    perform hh_room_event(r.id, 'info', 'This room has been closed.');
  else raise exception 'Unknown action.';
  end if;
end $$;

create or replace function hh_room_poll(p_token text, p_code text, p_since_event bigint, p_since_chat bigint)
returns jsonb language plpgsql security definer set search_path = public, extensions as $$
declare me hh_players; r hh_rooms; mine hh_room_players; v_in boolean; v_cd numeric; v_nick boolean; v_hide_names boolean;
        v_delay int; v_inv jsonb := null;
begin
  me := hh_me(p_token);
  select * into r from hh_rooms where code = upper(trim(p_code));
  if not found then raise exception 'Room not found.'; end if;
  perform hh_room_tick(r.id);
  select * into r from hh_rooms where id = r.id;
  select * into mine from hh_room_players where room_id = r.id and player_id = me.id;
  v_in := found;
  v_cd := coalesce((r.rules->>'cooldown')::numeric, 0);
  v_nick := coalesce((r.rules->>'nicknames')::boolean, false);
  v_hide_names := v_nick;   -- with nicknames, team colours stay hidden (they could give people away)
  v_delay := greatest(coalesce((r.rules->>'investigate_delay')::int, 60), 0);
  if v_in and mine.investigate_at is not null then
    v_inv := jsonb_build_object('target', hh_rp_name(r.id, mine.investigated),
      'ready_at', mine.investigate_at + make_interval(secs => v_delay),
      'bad', case when now() >= mine.investigate_at + make_interval(secs => v_delay) or r.status = 'ended'
                  then (select role = 'bad' from hh_room_players where room_id = r.id and player_id = mine.investigated) else null end);
  end if;
  return jsonb_build_object(
    'now', now(),
    'room', jsonb_build_object('code', r.code, 'name', r.name, 'status', r.status, 'is_public', r.is_public, 'max', r.max_players,
              'game', r.round, 'turn', r.turn, 'turn_ends_at', r.turn_ends_at, 'start_tokens', r.start_tokens,
              'no_hiding', r.status = 'live' and coalesce((r.rules->>'no_hiding')::boolean, true)
                           and r.turn_regulars between 2 and coalesce((r.rules->>'no_hiding_at')::int, 3),
              'rules', r.rules, 'host_id', r.host_player_id,
              'host', (select name from hh_players where id = r.host_player_id),
              'winner', case when r.winner_player_id is null then null else hh_rp_name(r.id, r.winner_player_id) end,
              'winner_real', null),
    'me', case when v_in then jsonb_build_object('in', true, 'role', mine.role, 'lives', mine.lives, 'alive', mine.alive,
              'tokens', mine.tokens, 'nickname', mine.nickname, 'offer', to_jsonb(mine.offer), 'ability', mine.ability,
              'shield', mine.shield, 'redirect', mine.redirect, 'attacked_turn', mine.attacked_turn,
              'investigate', v_inv, 'kills', mine.kills, 'is_host', r.host_player_id = me.id,
              'next_attack_at', case when mine.last_attack_at is null then null else mine.last_attack_at + make_interval(secs => greatest(v_cd, 1)) end)
              else jsonb_build_object('in', false, 'is_host', false) end,
    'players', (select coalesce(jsonb_agg(jsonb_build_object('id', p.id,
                  'name', case when v_nick and rp.nickname <> '' then rp.nickname when v_nick and r.status = 'lobby' then '(choosing a nickname)' else p.name end,
                  'has_nick', rp.nickname <> '',
                  'team_id', case when v_hide_names then null else p.team_id end,
                  'alive', rp.alive,
                  'role', case when r.status = 'ended' and coalesce((r.rules->>'reveal_roles_at_end')::boolean, true) then rp.role else null end)
                  order by rp.alive desc, lower(case when v_nick and rp.nickname <> '' then rp.nickname else p.name end)), '[]'::jsonb)
                  from hh_room_players rp join hh_players p on p.id = rp.player_id where rp.room_id = r.id),
    'results', case when r.status = 'ended' then (select coalesce(jsonb_agg(jsonb_build_object(
                  'name', case when v_nick and rp.nickname <> '' then rp.nickname else p.name end,
                  'team_id', case when v_nick then null else p.team_id end, 'role', case when coalesce((r.rules->>'reveal_roles_at_end')::boolean, true) then rp.role else null end,
                  'place', rp.place, 'attacks', rp.attacks, 'hits', rp.hits, 'kills', rp.kills, 'bounced', rp.bounced,
                  'trades', rp.trades, 'abilities', rp.abilities_used, 'alive', rp.alive)
                  order by rp.place nulls last, rp.role, p.name), '[]'::jsonb)
                  from hh_room_players rp join hh_players p on p.id = rp.player_id where rp.room_id = r.id) else null end,
    'events', (select coalesce(jsonb_agg(jsonb_build_object('id', id, 'kind', kind, 'body', body, 'at', created_at, 'private', player_id is not null) order by id), '[]'::jsonb)
                 from (select * from hh_room_events where room_id = r.id and id > coalesce(p_since_event, 0)
                         and (player_id is null or player_id = me.id) order by id desc limit 60) e),
    'chat', case when v_in then (select coalesce(jsonb_agg(jsonb_build_object('id', id, 'name', name, 'team_id', case when v_hide_names then null else team_id end,
                 'body', body, 'at', created_at, 'mine', player_id = me.id) order by id), '[]'::jsonb)
                 from (select * from hh_chat where room_id = r.id and id > coalesce(p_since_chat, 0) order by id desc limit 60) c) else '[]'::jsonb end
  );
end $$;

create or replace function hh_chat_send(p_token text, p_code text, p_body text) returns void
language plpgsql security definer set search_path = public, extensions as $$
declare me hh_players; r hh_rooms; mine hh_room_players; v_gap numeric := hh_cfg_num(array['lms','chatGapSeconds'], 2);
        v_body text := left(trim(coalesce(p_body, '')), 300);
begin
  me := hh_me(p_token);
  if v_body = '' then return; end if;
  select * into r from hh_rooms where code = upper(trim(p_code));
  if not found then raise exception 'Room not found.'; end if;
  if not coalesce((r.rules->>'chat')::boolean, true) then raise exception 'Chat is off in this room.'; end if;
  select * into mine from hh_room_players where room_id = r.id and player_id = me.id;
  if not found then raise exception 'Join the room to chat.'; end if;
  if coalesce((r.rules->>'nicknames')::boolean, false) and mine.nickname = '' then raise exception 'Choose your nickname first.'; end if;
  if r.status = 'live' and not mine.alive and not coalesce((r.rules->>'ghost_chat')::boolean, false) then
    raise exception 'You are out, so you can read the chat but not send.';
  end if;
  if exists (select 1 from hh_chat where room_id = r.id and player_id = me.id and created_at > now() - make_interval(secs => v_gap)) then
    raise exception 'Slow down a little.';
  end if;
  insert into hh_chat(room_id, player_id, name, team_id, body) values (r.id, me.id, hh_rp_name(r.id, me.id), me.team_id, v_body);
end $$;

-- Admin view of a room: every role, life, token and nickname
create or replace function hh_admin_room_view(p_code text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare r hh_rooms;
begin
  if not hh_is_admin() then raise exception 'Only admins can do that.'; end if;
  select * into r from hh_rooms where code = upper(trim(p_code));
  if not found then raise exception 'Room not found.'; end if;
  perform hh_room_tick(r.id);
  select * into r from hh_rooms where id = r.id;
  return jsonb_build_object('room', to_jsonb(r), 'now', now(),
    'players', (select coalesce(jsonb_agg(jsonb_build_object('id', p.id, 'name', p.name, 'nickname', rp.nickname, 'team_id', p.team_id, 'role', rp.role,
                 'lives', rp.lives, 'tokens', rp.tokens, 'alive', rp.alive, 'kills', rp.kills, 'ability', rp.ability,
                 'shield', rp.shield, 'redirect', rp.redirect, 'attacked', rp.attacked_turn) order by rp.role, rp.alive desc, p.name), '[]'::jsonb)
                 from hh_room_players rp join hh_players p on p.id = rp.player_id where rp.room_id = r.id),
    'events', (select coalesce(jsonb_agg(jsonb_build_object('body', case when e.player_id is null then e.body
                 else '(to ' || coalesce((select name from hh_players where id = e.player_id), '?') || ') ' || e.body end, 'at', e.created_at) order by e.id desc), '[]'::jsonb)
                 from (select * from hh_room_events where room_id = r.id order by id desc limit 40) e));
end $$;


-- ─── PHYSICAL GAMES PAGE ────────────────────────────────────────────────────
-- Every visible game in the day's order, with its schedule status and (if shown) its podium
create or replace function hh_physical_games(p_token text) returns jsonb
language plpgsql security definer set search_path = public, extensions as $$
declare me hh_players; v_show boolean := hh_cfg_bool(array['gamesPage','showResults'], true);
begin
  me := hh_me(p_token);
  return (select coalesce(jsonb_agg(jsonb_build_object('id', g.id, 'name', g.name, 'emoji', g.emoji, 'tagline', g.tagline,
            'rules', g.description, 'team_size', g.team_size, 'place', g.place, 'points', g.points,
            'time', a.time_label, 'status', case when a.id is null then 'upcoming' else a.status end, 'activity_id', a.id,
            'result_hidden', not (v_show and g.show_result) and exists (select 1 from hh_points x where x.game_id = g.id),
            'result', case when v_show and g.show_result then (
                select coalesce(jsonb_agg(jsonb_build_object('place', r.place, 'team_id', r.team_id, 'points', r.pts) order by r.place, r.pts desc), '[]'::jsonb)
                  from (select x.place, x.team_id, sum(x.amount)::int pts from hh_points x
                         where x.game_id = g.id and x.place is not null
                           and not exists (select 1 from hh_points u where u.undo_of = x.id)
                         group by x.place, x.team_id) r) else '[]'::jsonb end)
          order by coalesce(a.sort, 1000000), g.sort, g.id), '[]'::jsonb)
          from hh_games g left join hh_activities a on a.id = g.activity_id and a.visible
         where g.active and g.visible);
end $$;

-- Saves (or replaces) a game's result. p_rows: [{"team": 1, "place": 1, "points": 30}, ...]; two teams may share a place.
create or replace function hh_admin_game_result(p_game int, p_rows jsonb) returns text
language plpgsql security definer set search_path = public as $$
declare g hh_games; x jsonb; v_by text := (select email from hh_admins where user_id = auth.uid()); n int := 0;
begin
  if not hh_is_admin() then raise exception 'Only admins can do that.'; end if;
  select * into g from hh_games where id = p_game;
  if not found then raise exception 'Game not found.'; end if;
  -- Replace any earlier result for this game (undone rows and their undos go too)
  delete from hh_points where undo_of in (select id from hh_points where game_id = p_game and place is not null);
  delete from hh_points where game_id = p_game and place is not null;
  for x in select * from jsonb_array_elements(coalesce(p_rows, '[]'::jsonb)) loop
    if coalesce((x->>'team')::int, 0) > 0 and coalesce((x->>'place')::int, 0) > 0 then
      insert into hh_points(team_id, amount, game, game_id, place, reason, source, created_by)
      values ((x->>'team')::int, coalesce((x->>'points')::int, 0), g.name, g.id, (x->>'place')::int,
              case (x->>'place')::int when 1 then '1st' when 2 then '2nd' when 3 then '3rd' else (x->>'place') || 'th' end || ' place',
              'admin', coalesce(v_by, 'admin'));
      n := n + 1;
    end if;
  end loop;
  insert into hh_audit(actor, action, target) values (coalesce(v_by, 'admin'), case when n = 0 then 'cleared result' else 'saved result' end, g.name);
  return case when n = 0 then 'Result cleared.' else g.name || ' result saved.' end;
end $$;

-- ─── PROFILE ────────────────────────────────────────────────────────────────
create or replace function hh_profile(p_token text) returns jsonb
language plpgsql security definer set search_path = public, extensions as $$
declare me hh_players; v_pts int; v_rank int; v_order int[] := hh_hunt_order(); ch jsonb := hh_state_get('charades'); k jsonb := hh_state_get('karaoke');
begin
  me := hh_me(p_token);
  select coalesce(sum(amount), 0) into v_pts from hh_points where player_id = me.id;
  select 1 + count(*) into v_rank from (select player_id, sum(amount) s from hh_points where player_id is not null group by player_id) x where x.s > v_pts;
  return jsonb_build_object('now', now(), 'name', me.name, 'team_id', me.team_id, 'joined', me.created_at,
    'points', v_pts, 'rank', case when v_pts > 0 then v_rank else null end,
    'by_game', (select coalesce(jsonb_agg(jsonb_build_object('game', g, 'points', s) order by s desc), '[]'::jsonb)
                  from (select coalesce(nullif(game, ''), 'Other') g, sum(amount)::int s from hh_points where player_id = me.id group by 1) x),
    'lms', jsonb_build_object('played', (select count(*) from hh_lms_results where player_id = me.id),
                              'won', (select count(*) from hh_lms_results where player_id = me.id and won),
                              'knockouts', (select coalesce(sum(kills), 0) from hh_lms_results where player_id = me.id),
                              'recent', (select coalesce(jsonb_agg(jsonb_build_object('room', room_name, 'place', place, 'won', won, 'role', role, 'at', created_at) order by id desc), '[]'::jsonb)
                                           from (select * from hh_lms_results where player_id = me.id order by id desc limit 5) x)),
    'hunt', (select jsonb_build_object('step', least(h.step, coalesce(array_length(v_order, 1), 0)), 'total', coalesce(array_length(v_order, 1), 0),
                    'done', h.stage = 'done', 'status', coalesce(hh_state_get('hunt')->>'status', 'off'))
               from hh_hunt_teams h where h.team_id = me.team_id),
    'karaoke', (select jsonb_build_object('songs', count(*), 'titles', coalesce(jsonb_agg(s.title) filter (where s.done), '[]'::jsonb),
                       'avg', (select round(avg(r.score)::numeric, 1) from hh_karaoke_ratings r join hh_karaoke_songs s2 on s2.id = r.song_id where s2.singer_player = me.id))
                  from hh_karaoke_songs s where s.singer_player = me.id),
    'now_on', jsonb_build_object(
        'activities', (select coalesce(jsonb_agg(title order by sort, id), '[]'::jsonb) from hh_activities where visible and status = 'live'),
        'hunt', coalesce(hh_state_get('hunt')->>'status', 'off') = 'live',
        'charades', coalesce(ch->>'status', '') in ('ready', 'live', 'paused'),
        'karaoke', (select jsonb_build_object('singer', singer, 'title', title) from hh_karaoke_songs where id = (k->>'song_id')::int),
        'rooms', (select coalesce(jsonb_agg(jsonb_build_object('code', r.code, 'name', r.name, 'status', r.status)), '[]'::jsonb)
                    from hh_rooms r join hh_room_players rp on rp.room_id = r.id where rp.player_id = me.id and r.status in ('lobby', 'live'))));
end $$;

-- Change your PIN without signing out (names can only be changed by admins)
create or replace function hh_profile_update(p_token text, p_name text, p_pin_old text, p_pin_new text) returns jsonb
language plpgsql security definer set search_path = public, extensions as $$
declare me hh_players; v_name text := regexp_replace(trim(coalesce(p_name, '')), '\s+', ' ', 'g'); v_old text;
begin
  me := hh_me(p_token);
  v_old := me.name;
  if v_name <> '' and lower(v_name) <> lower(me.name) then
    raise exception 'Names can only be changed by an admin.';
  end if;
  if coalesce(p_pin_new, '') <> '' then
    if coalesce(p_pin_new, '') !~ '^[0-9]{4,8}$' then raise exception 'Your new PIN should be 4 to 8 digits.'; end if;
    if extensions.crypt(coalesce(p_pin_old, ''), me.pin_hash) <> me.pin_hash then raise exception 'Your current PIN is not right.'; end if;
    update hh_players set pin_hash = extensions.crypt(p_pin_new, extensions.gen_salt('bf', 8)) where id = me.id;
    insert into hh_audit(actor, action, target) values ('player: ' || coalesce(nullif(v_name, ''), v_old), 'changed PIN', '');
  end if;
  select * into me from hh_players where id = me.id;
  return jsonb_build_object('ok', true, 'player', jsonb_build_object('id', me.id, 'name', me.name, 'team_id', me.team_id));
end $$;

-- ─── TREASURE HUNT (v3: shared code pools, Navigator phone, complaints) ─────
-- Each step has one clue/hint for everyone and a POOL of codes (one per team by
-- default). Any team on that step may claim any free code; a claimed code is
-- "taken" for the other teams. Each code has its own question and password.
create or replace function hh_hunt_order() returns int[]
language sql stable security definer set search_path = public as $$
  select coalesce(array_agg(id order by sort, id), '{}') from hh_hunt_steps where active;
$$;

-- New steps get one code per active team; every team gets a final riddle and progress row
create or replace function hh_hunt_fill() returns void
language plpgsql security definer set search_path = public as $$
begin
  insert into hh_hunt_codes(step_id, slot)
  select s.id, g from hh_hunt_steps s
  cross join generate_series(1, greatest((select count(*) from hh_teams where active), 1)::int) g
  where not exists (select 1 from hh_hunt_codes c where c.step_id = s.id);
  insert into hh_hunt_finals(team_id) select id from hh_teams on conflict (team_id) do nothing;
  insert into hh_hunt_teams(team_id) select id from hh_teams on conflict (team_id) do nothing;
end $$;

create or replace function hh_hunt_fill_trg() returns trigger
language plpgsql security definer set search_path = public as $$
begin perform hh_hunt_fill(); return null; end $$;

create or replace function hh_players_team_trg() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.team_id is distinct from old.team_id then
    update hh_hunt_teams set navigator_player = null, navigator_session = null where navigator_player = new.id;
  end if;
  return new;
end $$;

create or replace function hh_hunt_team(p_team int) returns hh_hunt_teams
language plpgsql security definer set search_path = public as $$
declare h hh_hunt_teams;
begin
  insert into hh_hunt_teams(team_id) values (p_team) on conflict (team_id) do nothing;
  select * into h from hh_hunt_teams where team_id = p_team for update;
  return h;
end $$;

create or replace function hh_hunt_nav_name() returns text
language sql stable security definer set search_path = public as $$
  select coalesce(nullif(hh_cfg() #>> '{hunt,navigatorName}', ''), 'Navigator');
$$;

create or replace function hh_hunt_require_nav(p_token text, me hh_players, h hh_hunt_teams) returns void
language plpgsql security definer set search_path = public, extensions as $$
declare v_nav text := hh_hunt_nav_name();
begin
  if h.navigator_player is null then
    raise exception 'Your team needs a % first. Tap "Be our %".', v_nav, v_nav;
  end if;
  if h.navigator_player <> me.id then
    raise exception 'Only your team''s % (%) can do this.', v_nav, (select name from hh_players where id = h.navigator_player);
  end if;
  if h.navigator_session is null then
    update hh_hunt_teams set navigator_session = hh_hash(p_token) where team_id = h.team_id;
  elsif h.navigator_session <> hh_hash(p_token) then
    raise exception 'You are the % on another phone. Tap "Use this phone" to move it here.', v_nav;
  end if;
end $$;

create or replace function hh_hunt_started(s jsonb) returns boolean
language sql stable set search_path = public as $$
  select coalesce(s->>'status', 'off') = 'live' and (s->>'starts_at' is null or now() >= (s->>'starts_at')::timestamptz);
$$;

-- Moves a team to its next clue (or to the finish). Returns true when the team has finished.
create or replace function hh_hunt_next(p_team int, p_msg text) returns boolean
language plpgsql security definer set search_path = public as $$
declare h hh_hunt_teams; v_total int := coalesce(array_length(hh_hunt_order(), 1), 0);
begin
  h := hh_hunt_team(p_team);
  if h.step + 1 >= v_total then
    update hh_hunt_teams set step = v_total, stage = 'done', hint_shown = false, locked_until = null, code_id = null, last_wrong = '',
           finished_at = coalesce(finished_at, now()), last_message = coalesce(p_msg, 'All clues found!'), updated_at = now() where team_id = p_team;
    return true;
  end if;
  update hh_hunt_teams set step = least(step, v_total) + 1, stage = 'find', hint_shown = false, locked_until = null, code_id = null, last_wrong = '',
         last_message = coalesce(p_msg, 'Clue ' || (least(step, v_total) + 2) || ' unlocked!'), updated_at = now() where team_id = p_team;
  return false;
end $$;

-- Become the Navigator (or move the role to this phone if you already are)
create or replace function hh_hunt_claim(p_token text) returns jsonb
language plpgsql security definer set search_path = public, extensions as $$
declare me hh_players; h hh_hunt_teams; v_nav text := hh_hunt_nav_name();
begin
  me := hh_me(p_token);
  if me.team_id is null then raise exception 'You are not on a team yet.'; end if;
  h := hh_hunt_team(me.team_id);
  if h.navigator_player is not null and h.navigator_player <> me.id then
    raise exception '% is already your team''s %.', (select name from hh_players where id = h.navigator_player), v_nav;
  end if;
  update hh_hunt_teams set navigator_player = me.id, navigator_session = hh_hash(p_token),
         last_message = me.name || ' is the team''s ' || v_nav || '.', updated_at = now()
   where team_id = me.team_id;
  return jsonb_build_object('ok', true, 'message', 'You are now your team''s ' || v_nav || '. Only this phone can scan, answer and use hints.');
end $$;

create or replace function hh_hunt_view(p_token text) returns jsonb
language plpgsql security definer set search_path = public, extensions as $$
declare me hh_players; h hh_hunt_teams; s jsonb := hh_state_get('hunt'); v_started boolean; v_order int[]; v_total int;
        st hh_hunt_steps; cd hh_hunt_codes; f hh_hunt_finals; v_is_nav boolean; v_appeal text; v_free int;
begin
  me := hh_me(p_token);
  insert into hh_hunt_teams(team_id) values (me.team_id) on conflict (team_id) do nothing;
  select * into h from hh_hunt_teams where team_id = me.team_id;
  if h.stage = 'question' and h.code_id is null then
    update hh_hunt_teams set stage = 'find' where team_id = me.team_id returning * into h;
  end if;
  v_order := hh_hunt_order(); v_total := coalesce(array_length(v_order, 1), 0);
  v_started := hh_hunt_started(s);
  if v_started and h.stage <> 'done' and h.step < v_total then
    select * into st from hh_hunt_steps where id = v_order[h.step + 1];
    select count(*) into v_free from hh_hunt_codes where step_id = st.id and active and claimed_by is null;
    if h.stage = 'question' and h.code_id is not null then select * into cd from hh_hunt_codes where id = h.code_id; end if;
  end if;
  if h.stage = 'done' then select * into f from hh_hunt_finals where team_id = me.team_id; end if;
  if h.code_id is not null then
    select status into v_appeal from hh_hunt_appeals where team_id = me.team_id and code_id = h.code_id order by id desc limit 1;
  end if;
  v_is_nav := h.navigator_player is not null and h.navigator_player = me.id;
  return jsonb_build_object(
    'now', now(), 'state', s, 'started', v_started, 'team_id', me.team_id, 'nav_name', hh_hunt_nav_name(),
    'navigator', case when h.navigator_player is null then null else jsonb_build_object(
        'name', (select name from hh_players where id = h.navigator_player), 'is_me', v_is_nav,
        'this_phone', v_is_nav and (h.navigator_session is null or h.navigator_session = hh_hash(p_token))) end,
    'step', least(h.step, v_total), 'total', v_total, 'stage', h.stage, 'done', h.stage = 'done',
    'locked_until', h.locked_until, 'hints_used', h.hints_used, 'wrong_scans', h.wrong_scans, 'message', h.last_message,
    'clue', case when st.id is null then null else jsonb_build_object(
        'text', st.clue,
        'question', case when h.stage = 'question' then cd.question else null end,
        'hint', case when h.hint_shown and h.stage = 'find' then st.hint else null end,
        'has_hint', h.stage = 'find' and st.hint_on and st.hint <> '' and not h.hint_shown,
        'free_codes', v_free) end,
    'last_wrong', case when h.stage = 'question' then nullif(h.last_wrong, '') else null end,
    'appeal', v_appeal,
    'final', case when h.stage = 'done' then jsonb_build_object(
        'riddle', coalesce(f.riddle, ''),
        'hint', case when h.hint_shown then f.hint else null end,
        'has_hint', coalesce(f.hint_on, false) and coalesce(f.hint, '') <> '' and not h.hint_shown) else null end,
    'hint_cost', hh_cfg_num(array['hunt','hintCost'], 10),
    'race', case when hh_cfg_bool(array['hunt','showRace'], true) then
        (select coalesce(jsonb_agg(jsonb_build_object('team_id', t.id, 'step', least(coalesce(x.step, 0), v_total), 'total', v_total,
                 'done', coalesce(x.stage, '') = 'done') order by t.sort, t.id), '[]'::jsonb)
           from hh_teams t left join hh_hunt_teams x on x.team_id = t.id where t.active) else null end
  );
end $$;

create or replace function hh_hunt_scan(p_token text, p_code text) returns jsonb
language plpgsql security definer set search_path = public, extensions as $$
declare me hh_players; h hh_hunt_teams; s jsonb := hh_state_get('hunt'); v_code text := trim(coalesce(p_code, ''));
        v_order int[]; v_total int; c hh_hunt_codes; d hh_hunt_decoys; v_pen int; v_msg text;
begin
  me := hh_me(p_token);
  if not hh_hunt_started(s) then raise exception 'The treasure hunt has not started yet.'; end if;
  h := hh_hunt_team(me.team_id);
  perform hh_hunt_require_nav(p_token, me, h);
  if h.stage = 'done' then
    return jsonb_build_object('ok', false, 'message', 'Your team has found every clue. Go find your person!');
  end if;
  if v_code ~ '[?&]s=' then v_code := substring(v_code from '[?&]s=([A-Za-z0-9]+)'); end if;
  v_code := coalesce(v_code, '');

  select * into d from hh_hunt_decoys where active and (qr_token = lower(v_code) or short_code = upper(v_code)) limit 1;
  if found then
    v_pen := abs(hh_cfg_num(array['hunt','decoyPenalty'], 10)::int);
    perform hh_add_points(me.team_id, null, -v_pen, 'Treasure hunt: decoy QR code', 'Treasure Hunt', 'hunt');
    v_msg := coalesce(nullif(d.message, ''), 'Decoy! That is not the clue you are looking for.') ||
             case when v_pen > 0 then ' −' || v_pen || ' points.' else '' end;
    update hh_hunt_teams set wrong_scans = wrong_scans + 1, last_message = v_msg, updated_at = now() where team_id = me.team_id;
    return jsonb_build_object('ok', false, 'penalty', v_pen, 'message', v_msg);
  end if;

  select * into c from hh_hunt_codes where qr_token = lower(v_code) or short_code = upper(v_code) limit 1 for update;
  if not found then
    return jsonb_build_object('ok', false, 'message', 'That code was not recognised. Check it and try again.');
  end if;
  v_order := hh_hunt_order(); v_total := coalesce(array_length(v_order, 1), 0);
  if c.active and h.step < v_total and c.step_id = v_order[h.step + 1] then
    if h.stage = 'question' then
      if c.id = h.code_id then
        return jsonb_build_object('ok', true, 'message', 'You already scanned this one. Answer the question.');
      end if;
      return jsonb_build_object('ok', false, 'message', 'Your team already has a question for this clue. Answer it first.');
    end if;
    if c.claimed_by is not null and c.claimed_by <> me.team_id then
      return jsonb_build_object('ok', false, 'taken', true, 'message', 'Another team already used this code. Find another one nearby!');
    end if;
    update hh_hunt_codes set claimed_by = me.team_id, claimed_at = coalesce(claimed_at, now()) where id = c.id;
    update hh_hunt_teams set stage = 'question', code_id = c.id, last_wrong = '',
           last_message = 'Clue ' || (h.step + 1) || ' found!', updated_at = now() where team_id = me.team_id;
    return jsonb_build_object('ok', true, 'message', 'Clue found! Answer the question to unlock your next clue.');
  end if;

  v_pen := abs(hh_cfg_num(array['hunt','wrongScanPenalty'], 10)::int);
  perform hh_add_points(me.team_id, null, -v_pen, 'Treasure hunt: wrong QR code', 'Treasure Hunt', 'hunt');
  v_msg := 'That is not the clue you are looking for.' || case when v_pen > 0 then ' −' || v_pen || ' points.' else '' end;
  update hh_hunt_teams set wrong_scans = wrong_scans + 1, last_message = v_msg, updated_at = now() where team_id = me.team_id;
  return jsonb_build_object('ok', false, 'penalty', v_pen, 'message', v_msg);
end $$;

create or replace function hh_norm(t text) returns text language sql immutable set search_path = public as $$
  select regexp_replace(lower(coalesce(t, '')), '[^a-z0-9]+', '', 'g');
$$;

-- True when p_given matches one of the accepted answers (| separated), allowing small typos if switched on
create or replace function hh_answer_ok(p_accepted text, p_given text, p_tol int) returns boolean
language plpgsql immutable set search_path = public, extensions as $$
declare a text; g text := left(hh_norm(p_given), 250); n text;
begin
  foreach a in array string_to_array(coalesce(p_accepted, ''), '|') loop
    n := left(hh_norm(a), 250);
    if n = '' then continue; end if;
    if n = g then return true; end if;
    if p_tol > 0 and length(n) >= 5 and extensions.levenshtein(n, g) <= p_tol then return true; end if;
  end loop;
  return false;
end $$;

create or replace function hh_hunt_answer(p_token text, p_answer text) returns jsonb
language plpgsql security definer set search_path = public, extensions as $$
declare me hh_players; h hh_hunt_teams; c hh_hunt_codes; any_set boolean; v_done boolean;
        v_lock int := hh_cfg_num(array['hunt','wrongAnswerLockSeconds'], 30)::int; v_until timestamptz;
        v_tol int := least(greatest(hh_cfg_num(array['hunt','typoTolerance'], 1)::int, 0), 3);
begin
  me := hh_me(p_token);
  if not hh_hunt_started(hh_state_get('hunt')) then raise exception 'The treasure hunt is not running.'; end if;
  h := hh_hunt_team(me.team_id);
  perform hh_hunt_require_nav(p_token, me, h);
  if h.stage <> 'question' or h.code_id is null then return jsonb_build_object('ok', false, 'message', 'Scan your clue''s QR code first.'); end if;
  if h.locked_until is not null and h.locked_until > now() then
    return jsonb_build_object('ok', false, 'locked_until', h.locked_until,
      'message', 'Wait ' || ceil(extract(epoch from h.locked_until - now()))::int || ' more second(s) before trying again.');
  end if;
  select * into c from hh_hunt_codes where id = h.code_id;
  select exists (select 1 from unnest(string_to_array(coalesce(c.answer, ''), '|')) a where hh_norm(a) <> '') into any_set;
  if any_set and not hh_answer_ok(c.answer, p_answer, v_tol) then
    v_until := now() + make_interval(secs => greatest(v_lock, 0));
    update hh_hunt_teams set locked_until = v_until, last_wrong = left(coalesce(p_answer, ''), 200),
           last_message = 'Wrong password.', updated_at = now() where team_id = me.team_id;
    return jsonb_build_object('ok', false, 'locked_until', v_until, 'can_complain', true,
      'message', 'Wrong password.' || case when v_lock > 0 then ' Try again in ' || v_lock || ' seconds.' else '' end);
  end if;
  v_done := hh_hunt_next(me.team_id, null);
  if v_done then
    return jsonb_build_object('ok', true, 'done', true, 'message', 'Correct! That was the last clue. Now find your person!');
  end if;
  return jsonb_build_object('ok', true, 'message', 'Correct! Your next clue is unlocked.');
end $$;

-- The Navigator disputes a password that was marked wrong
create or replace function hh_hunt_complain(p_token text) returns jsonb
language plpgsql security definer set search_path = public, extensions as $$
declare me hh_players; h hh_hunt_teams; v_order int[];
begin
  me := hh_me(p_token);
  h := hh_hunt_team(me.team_id);
  perform hh_hunt_require_nav(p_token, me, h);
  if h.stage <> 'question' or h.code_id is null or h.last_wrong = '' then
    raise exception 'There is no wrong answer to complain about.';
  end if;
  if exists (select 1 from hh_hunt_appeals where team_id = me.team_id and code_id = h.code_id and status = 'pending') then
    raise exception 'Your complaint is already with the admins.';
  end if;
  if exists (select 1 from hh_hunt_appeals where team_id = me.team_id and code_id = h.code_id and status = 'rejected' and answer = h.last_wrong) then
    raise exception 'The admins already checked that answer.';
  end if;
  v_order := hh_hunt_order();
  insert into hh_hunt_appeals(team_id, step_id, code_id, answer, player_name)
  values (me.team_id, v_order[h.step + 1], h.code_id, h.last_wrong, me.name);
  update hh_hunt_teams set last_message = 'Complaint sent. An admin will check your answer.', updated_at = now() where team_id = me.team_id;
  return jsonb_build_object('ok', true, 'message', 'Complaint sent. An admin will check your answer. You can still try again after the wait.');
end $$;

create or replace function hh_hunt_hint(p_token text) returns jsonb
language plpgsql security definer set search_path = public, extensions as $$
declare me hh_players; h hh_hunt_teams; st hh_hunt_steps; f hh_hunt_finals; v_order int[]; v_ok boolean := false;
        v_cost int := abs(hh_cfg_num(array['hunt','hintCost'], 10)::int);
begin
  me := hh_me(p_token);
  h := hh_hunt_team(me.team_id);
  perform hh_hunt_require_nav(p_token, me, h);
  if h.hint_shown then return jsonb_build_object('ok', true); end if;
  if h.stage = 'find' then
    v_order := hh_hunt_order();
    select * into st from hh_hunt_steps where id = v_order[h.step + 1];
    v_ok := coalesce(st.hint_on, false) and coalesce(st.hint, '') <> '';
  elsif h.stage = 'done' then
    select * into f from hh_hunt_finals where team_id = me.team_id;
    v_ok := coalesce(f.hint_on, false) and coalesce(f.hint, '') <> '';
  else
    raise exception 'Hints are only for clues, not for passwords.';
  end if;
  if not v_ok then raise exception 'No hint is available for this clue.'; end if;
  update hh_hunt_teams set hint_shown = true, hints_used = hints_used + 1, last_message = me.name || ' used a hint.', updated_at = now()
   where team_id = me.team_id;
  perform hh_add_points(me.team_id, null, -v_cost, 'Treasure hunt hint', 'Treasure Hunt', 'hunt');
  return jsonb_build_object('ok', true);
end $$;

create or replace function hh_admin_hunt_state(p_status text, p_delay int, p_minutes int) returns void
language plpgsql security definer set search_path = public as $$
declare v jsonb; v_start timestamptz := now() + make_interval(secs => greatest(coalesce(p_delay, 0), 0));
begin
  if not hh_is_admin() then raise exception 'Only admins can do that.'; end if;
  perform hh_hunt_fill();
  if p_status = 'live' then
    v := jsonb_build_object('status', 'live', 'starts_at', v_start,
           'ends_at', case when coalesce(p_minutes, 0) > 0 then v_start + make_interval(mins => p_minutes) else null end);
  elsif p_status = 'resume' then
    v := hh_state_get('hunt') || jsonb_build_object('status', 'live');
  else
    v := hh_state_get('hunt') || jsonb_build_object('status', p_status);
  end if;
  insert into hh_state(key, value, updated_at) values ('hunt', v, now())
  on conflict (key) do update set value = excluded.value, updated_at = now();
end $$;

-- Admin controls for one team: advance | back | scanned | unlock | clear_nav | set_nav | reset
create or replace function hh_admin_hunt_team(p_team int, p_action text, p_player uuid default null) returns text
language plpgsql security definer set search_path = public as $$
declare h hh_hunt_teams; v_order int[] := hh_hunt_order(); v_total int; v_code int;
begin
  if not hh_is_admin() then raise exception 'Only admins can do that.'; end if;
  v_total := coalesce(array_length(v_order, 1), 0);
  h := hh_hunt_team(p_team);
  if p_action = 'advance' then
    perform hh_hunt_next(p_team, 'An admin moved your team on.');
  elsif p_action = 'back' then
    update hh_hunt_teams set step = greatest(least(step, v_total) - 1, 0), stage = 'find', code_id = null, last_wrong = '',
           hint_shown = false, locked_until = null, finished_at = null, updated_at = now() where team_id = p_team;
  elsif p_action = 'scanned' then
    if h.stage <> 'find' or h.step >= v_total then raise exception 'That team is not looking for a code right now.'; end if;
    select id into v_code from hh_hunt_codes where step_id = v_order[h.step + 1] and active and (claimed_by is null or claimed_by = p_team)
     order by (claimed_by = p_team) desc nulls last, slot limit 1 for update;
    if v_code is null then raise exception 'Every code at this step is taken. Add another code to the step first.'; end if;
    update hh_hunt_codes set claimed_by = p_team, claimed_at = coalesce(claimed_at, now()) where id = v_code;
    update hh_hunt_teams set stage = 'question', code_id = v_code, last_wrong = '', updated_at = now() where team_id = p_team;
  elsif p_action = 'unlock' then
    update hh_hunt_teams set locked_until = null, updated_at = now() where team_id = p_team;
  elsif p_action = 'clear_nav' then
    update hh_hunt_teams set navigator_player = null, navigator_session = null, updated_at = now() where team_id = p_team;
  elsif p_action = 'set_nav' then
    if not exists (select 1 from hh_players where id = p_player and team_id = p_team) then raise exception 'That player is not on this team.'; end if;
    update hh_hunt_teams set navigator_player = p_player, navigator_session = null, updated_at = now(),
           last_message = (select name from hh_players where id = p_player) || ' is the team''s ' || hh_hunt_nav_name() || '.' where team_id = p_team;
  elsif p_action = 'reset' then
    update hh_hunt_codes set claimed_by = null, claimed_at = null where claimed_by = p_team;
    update hh_hunt_teams set step = 0, stage = 'find', code_id = null, last_wrong = '', hint_shown = false, hints_used = 0, wrong_scans = 0,
           locked_until = null, finished_at = null, last_message = '', updated_at = now() where team_id = p_team;
  else raise exception 'Unknown action.';
  end if;
  insert into hh_audit(actor, action, target) values ((select email from hh_admins where user_id = auth.uid()), 'hunt ' || p_action,
    coalesce((select name from hh_teams where id = p_team), '?'));
  return 'Done.';
end $$;

-- Admin decides a complaint. Accept = the team moves on straight away.
create or replace function hh_admin_appeal(p_id bigint, p_accept boolean) returns text
language plpgsql security definer set search_path = public as $$
declare a hh_hunt_appeals; h hh_hunt_teams; v_msg text;
begin
  if not hh_is_admin() then raise exception 'Only admins can do that.'; end if;
  select * into a from hh_hunt_appeals where id = p_id for update;
  if not found then raise exception 'Complaint not found.'; end if;
  if a.status <> 'pending' then return 'Someone already reviewed this complaint.'; end if;
  update hh_hunt_appeals set status = case when p_accept then 'accepted' else 'rejected' end,
         reviewed_by = (select email from hh_admins where user_id = auth.uid()), reviewed_at = now() where id = p_id;
  h := hh_hunt_team(a.team_id);
  if p_accept then
    if h.stage = 'question' and h.code_id = a.code_id then
      perform hh_hunt_next(a.team_id, 'An admin accepted your answer. Next clue unlocked!');
      v_msg := 'Accepted. The team has moved on.';
    else
      v_msg := 'Accepted, but the team had already moved on.';
    end if;
  else
    if h.code_id = a.code_id then
      update hh_hunt_teams set last_message = 'An admin checked your complaint: that answer was not accepted.', updated_at = now() where team_id = a.team_id;
    end if;
    v_msg := 'Rejected.';
  end if;
  insert into hh_audit(actor, action, target) values ((select email from hh_admins where user_id = auth.uid()),
    case when p_accept then 'accepted complaint' else 'rejected complaint' end,
    coalesce((select name from hh_teams where id = a.team_id), '?') || ': "' || left(a.answer, 40) || '"');
  return v_msg;
end $$;

-- Everything admins must act on, for the alert bar on any screen
create or replace function hh_admin_alerts() returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_order int[] := hh_hunt_order();
begin
  if not hh_is_admin() then return jsonb_build_object('admin', false); end if;
  return jsonb_build_object('admin', true, 'appeals', (select coalesce(jsonb_agg(jsonb_build_object(
      'id', a.id, 'team_id', a.team_id, 'team', t.name, 'color', t.color, 'player', a.player_name, 'answer', a.answer,
      'step', array_position(v_order, a.step_id), 'question', c.question, 'accepted', c.answer, 'at', a.created_at) order by a.id), '[]'::jsonb)
    from hh_hunt_appeals a join hh_teams t on t.id = a.team_id left join hh_hunt_codes c on c.id = a.code_id
   where a.status = 'pending'));
end $$;

-- ─── TEAM PAGES & SIGN-OUT CONTROLS ────────────────────────────────────────
create or replace function hh_team_members(p_token text, p_team int) returns jsonb
language plpgsql security definer set search_path = public, extensions as $$
declare me hh_players; v_secs int := hh_cfg_num(array['teamPage','onlineSeconds'], 90)::int;
begin
  me := hh_me(p_token);
  return jsonb_build_object('now', now(), 'team_id', p_team,
    'members', (select coalesce(jsonb_agg(jsonb_build_object('name', name, 'last_seen', last_seen,
                  'online', last_seen > now() - make_interval(secs => v_secs), 'me', id = me.id)
                  order by (last_seen > now() - make_interval(secs => v_secs)) desc, lower(name)), '[]'::jsonb)
                  from hh_players where team_id = p_team));
end $$;

create or replace function hh_admin_logout(p_player uuid, p_repick boolean) returns int
language plpgsql security definer set search_path = public as $$
declare n int;
begin
  if not hh_is_admin() then raise exception 'Only admins can do that.'; end if;
  if p_player is null then
    select count(distinct player_id) into n from hh_sessions;
    delete from hh_sessions where true;
    if p_repick then update hh_players set repick = true where true; end if;
    update hh_hunt_teams set navigator_session = null where true;
  else
    select count(*) into n from hh_sessions where player_id = p_player;
    delete from hh_sessions where player_id = p_player;
    if p_repick then update hh_players set repick = true where id = p_player; end if;
    update hh_hunt_teams set navigator_session = null where navigator_player = p_player;
  end if;
  insert into hh_audit(actor, action, target) values ((select email from hh_admins where user_id = auth.uid()),
    'logout' || case when p_repick then ' + re-pick teams' else '' end, coalesce((select name from hh_players where id = p_player), 'everyone'));
  return n;
end $$;

-- ─── CHARADES (heads-up) ────────────────────────────────────────────────────
-- One phone (the actor's) goes on the guesser's forehead, facing the actor. Head down = correct
-- (+points to the guessing team), head up = pass (free). Other teams see the word on their own
-- phones; the guessing team sees "no peeking". State lives in hh_state 'charades' (word ids only,
-- never the words, because hh_state is readable by everyone):
--   status idle|ready|live|paused|over, team, actor, guesser, seconds, points, starts_at, ends_at,
--   remaining (when paused), queue [word ids], idx (current position), log [{id, ok}], correct, passes
create or replace function hh_charades_state() returns jsonb
language plpgsql security definer set search_path = public as $$
declare s jsonb := hh_state_get('charades');
begin
  -- A running round ends by itself a few seconds after its time is up
  if s->>'status' = 'live' and (s->>'ends_at')::timestamptz + interval '3 seconds' < now() then
    s := s || jsonb_build_object('status', 'over');
    update hh_state set value = s, updated_at = now() where key = 'charades' and value->>'status' = 'live';
  end if;
  return s;
end $$;

create or replace function hh_charades_word(p_id int) returns text
language sql stable security definer set search_path = public as $$ select word from hh_charades_words where id = p_id $$;

create or replace function hh_charades_view(p_token text) returns jsonb
language plpgsql security definer set search_path = public, extensions as $$
declare me hh_players; s jsonb; v_team int; v_actor boolean; v_hide boolean; v_cur int;
begin
  me := hh_me(p_token);
  s := hh_charades_state();
  v_team := (s->>'team')::int;
  v_actor := (s->>'actor') is not null and (s->>'actor')::uuid = me.id;
  v_hide := v_team is not distinct from me.team_id and not v_actor;
  v_cur := (s->'queue'->>(coalesce((s->>'idx')::int, 0)))::int;
  return jsonb_build_object('now', now(),
    'status', coalesce(s->>'status', 'idle'), 'team', v_team,
    'actor', (select name from hh_players where id = (s->>'actor')::uuid),
    'guesser', (select name from hh_players where id = (s->>'guesser')::uuid),
    'is_actor', v_actor, 'is_guesser', (s->>'guesser') is not null and (s->>'guesser')::uuid = me.id, 'hidden', v_hide,
    'seconds', (s->>'seconds')::int, 'points', (s->>'points')::int,
    'starts_at', s->>'starts_at', 'ends_at', s->>'ends_at', 'remaining', (s->>'remaining')::numeric,
    'correct', coalesce((s->>'correct')::int, 0), 'passes', coalesce((s->>'passes')::int, 0), 'idx', coalesce((s->>'idx')::int, 0),
    'word', case when not v_hide and s->>'status' in ('live', 'paused') then hh_charades_word(v_cur) else null end,
    -- The actor's phone gets the whole queue so it never waits for the network between words
    'queue', case when v_actor and s->>'status' in ('live', 'paused') then
        (select coalesce(jsonb_agg(jsonb_build_object('id', q.id::int, 'word', hh_charades_word(q.id::int)) order by q.n), '[]'::jsonb)
           from jsonb_array_elements_text(coalesce(s->'queue', '[]'::jsonb)) with ordinality q(id, n)) else null end,
    'log', case when s->>'status' = 'over' or v_actor or (not v_hide and s->>'status' in ('live', 'paused')) then
        (select coalesce(jsonb_agg(jsonb_build_object('word', hh_charades_word((l->>'id')::int), 'ok', (l->>'ok')::boolean) order by n), '[]'::jsonb)
           from jsonb_array_elements(coalesce(s->'log', '[]'::jsonb)) with ordinality x(l, n)) else null end);
end $$;

-- The actor taps "Start" on the game phone: 3-second countdown, then the clock runs
create or replace function hh_charades_go(p_token text) returns jsonb
language plpgsql security definer set search_path = public, extensions as $$
declare me hh_players; s jsonb; v_queue jsonb;
begin
  me := hh_me(p_token);
  select value into s from hh_state where key = 'charades' for update;
  if s is null or s->>'status' <> 'ready' then raise exception 'The round is not ready. Ask an admin to tap "Get ready".'; end if;
  if (s->>'actor')::uuid <> me.id then raise exception 'Only the actor''s phone can start the round.'; end if;
  select coalesce(jsonb_agg(id order by sort, id), '[]'::jsonb) into v_queue
    from (select id, sort from hh_charades_words where not used order by sort, id limit 80) w;
  if jsonb_array_length(v_queue) = 0 then raise exception 'No words left. An admin needs to add words or tap "Use all words again".'; end if;
  s := s || jsonb_build_object('status', 'live', 'starts_at', now() + interval '3 seconds',
         'ends_at', now() + interval '3 seconds' + make_interval(secs => coalesce((s->>'seconds')::int, 60)),
         'queue', v_queue, 'idx', 0, 'log', '[]'::jsonb, 'correct', 0, 'passes', 0);
  update hh_charades_words set used = true where id = (v_queue->>0)::int;
  update hh_state set value = s, updated_at = now() where key = 'charades';
  return hh_charades_view(p_token);
end $$;

-- Head down (correct) or head up (pass) on word number p_idx. Repeats of the same tilt are ignored.
create or replace function hh_charades_mark(p_token text, p_idx int, p_ok boolean) returns jsonb
language plpgsql security definer set search_path = public, extensions as $$
declare me hh_players; s jsonb; v_idx int; v_id int; v_next int; v_pts int;
begin
  me := hh_me(p_token);
  select value into s from hh_state where key = 'charades' for update;
  if s is null or s->>'status' <> 'live' then return jsonb_build_object('ok', false, 'message', 'The round is not running.'); end if;
  if (s->>'actor')::uuid <> me.id then raise exception 'Only the actor''s phone can do that.'; end if;
  v_idx := coalesce((s->>'idx')::int, 0);
  if p_idx <> v_idx then return jsonb_build_object('ok', true, 'idx', v_idx); end if;          -- already counted
  if now() > (s->>'ends_at')::timestamptz + interval '3 seconds' then return jsonb_build_object('ok', false, 'message', 'Time is up.'); end if;
  v_id := (s->'queue'->>v_idx)::int;
  s := s || jsonb_build_object('log', coalesce(s->'log', '[]'::jsonb) || jsonb_build_array(jsonb_build_object('id', v_id, 'ok', p_ok)),
                               'idx', v_idx + 1,
                               'correct', coalesce((s->>'correct')::int, 0) + case when p_ok then 1 else 0 end,
                               'passes', coalesce((s->>'passes')::int, 0) + case when p_ok then 0 else 1 end);
  v_next := (s->'queue'->>(v_idx + 1))::int;
  if v_next is null then s := s || jsonb_build_object('status', 'over');
  else update hh_charades_words set used = true where id = v_next; end if;
  update hh_state set value = s, updated_at = now() where key = 'charades';
  if p_ok then
    v_pts := coalesce((s->>'points')::int, 10);
    perform hh_add_points((s->>'team')::int, null, v_pts, 'Charades: guessed "' || coalesce(hh_charades_word(v_id), '') || '"', 'Charades', 'charades');
  end if;
  return jsonb_build_object('ok', true, 'idx', v_idx + 1);
end $$;

-- Admin controls: setup {team, actor, guesser, seconds, points} | ready | pause | resume | end | clear | reset_used
create or replace function hh_admin_charades(p_action text, p_value text default null) returns jsonb
language plpgsql security definer set search_path = public as $$
declare s jsonb := hh_charades_state(); v jsonb; v_left numeric;
begin
  if not hh_is_admin() then raise exception 'Only admins can do that.'; end if;
  if p_action = 'setup' then
    if s->>'status' in ('live', 'paused') then raise exception 'End the current round first.'; end if;
    v := coalesce(p_value, '{}')::jsonb;
    s := jsonb_build_object('status', 'idle', 'team', nullif(v->>'team', '')::int, 'actor', nullif(v->>'actor', ''), 'guesser', nullif(v->>'guesser', ''),
           'seconds', least(greatest(coalesce(nullif(v->>'seconds', '')::int, 60), 10), 600), 'points', coalesce(nullif(v->>'points', '')::int, 10));
  elsif p_action = 'ready' then
    if s->>'team' is null or s->>'actor' is null then raise exception 'Pick the team and the actor first.'; end if;
    if s->>'status' in ('live', 'paused') then raise exception 'A round is already running.'; end if;
    s := s || jsonb_build_object('status', 'ready', 'log', '[]'::jsonb, 'correct', 0, 'passes', 0, 'idx', 0) - 'queue' - 'starts_at' - 'ends_at';
  elsif p_action = 'pause' then
    if s->>'status' <> 'live' then raise exception 'No round is running.'; end if;
    v_left := greatest(extract(epoch from (s->>'ends_at')::timestamptz - greatest(now(), (s->>'starts_at')::timestamptz)), 0);
    s := s || jsonb_build_object('status', 'paused', 'remaining', round(v_left, 1));
  elsif p_action = 'resume' then
    if s->>'status' <> 'paused' then raise exception 'The round is not paused.'; end if;
    s := (s || jsonb_build_object('status', 'live', 'starts_at', now(), 'ends_at', now() + make_interval(secs => coalesce((s->>'remaining')::numeric, 0)::double precision))) - 'remaining';
  elsif p_action = 'end' then
    s := s || jsonb_build_object('status', 'over');
  elsif p_action = 'clear' then
    s := jsonb_build_object('status', 'idle', 'team', s->'team', 'actor', s->'actor', 'guesser', s->'guesser', 'seconds', s->'seconds', 'points', s->'points');
  elsif p_action = 'reset_used' then
    update hh_charades_words set used = false where true;
  else raise exception 'Unknown action.';
  end if;
  insert into hh_state(key, value, updated_at) values ('charades', s, now())
  on conflict (key) do update set value = excluded.value, updated_at = now();
  return s;
end $$;

-- ─── KARAOKE ────────────────────────────────────────────────────────────────
-- State (hh_state 'karaoke'): song_id (now singing), started_at (synced lyrics clock), offset_ms, rating_song.
create or replace function hh_karaoke_view(p_token text, p_have int) returns jsonb
language plpgsql security definer set search_path = public, extensions as $$
declare me hh_players; s jsonb := hh_state_get('karaoke'); v_song int := (s->>'song_id')::int; v_rate int := (s->>'rating_song')::int;
begin
  me := hh_me(p_token);
  return jsonb_build_object('now', now(), 'state', s,
    'songs', (select coalesce(jsonb_agg(jsonb_build_object('id', k.id, 'title', k.title, 'artist', k.artist, 'singer', k.singer,
                'team_id', k.team_id, 'done', k.done, 'synced', k.lyrics ~ '\[\d+:\d+',
                'avg', (select round(avg(score)::numeric, 1) from hh_karaoke_ratings r where r.song_id = k.id),
                'votes', (select count(*) from hh_karaoke_ratings r where r.song_id = k.id),
                'mine', (select score from hh_karaoke_ratings r where r.song_id = k.id and r.player_id = me.id),
                'is_singer', k.singer_player = me.id) order by k.sort, k.id), '[]'::jsonb) from hh_karaoke_songs k),
    'lyrics', case when v_song is not null and v_song is distinct from p_have then (select lyrics from hh_karaoke_songs where id = v_song) else null end,
    'can_rate', v_rate is not null and not exists (select 1 from hh_karaoke_songs where id = v_rate and singer_player = me.id));
end $$;

create or replace function hh_karaoke_rate(p_token text, p_song int, p_score int) returns jsonb
language plpgsql security definer set search_path = public, extensions as $$
declare me hh_players; s jsonb := hh_state_get('karaoke');
begin
  me := hh_me(p_token);
  if (s->>'rating_song')::int is distinct from p_song then raise exception 'Rating is closed for this song.'; end if;
  if p_score is null or p_score < 1 or p_score > 10 then raise exception 'Pick a score from 1 to 10.'; end if;
  if exists (select 1 from hh_karaoke_songs where id = p_song and singer_player = me.id) then raise exception 'You cannot rate your own song.'; end if;
  insert into hh_karaoke_ratings(song_id, player_id, score) values (p_song, me.id, p_score)
  on conflict (song_id, player_id) do update set score = excluded.score, created_at = now();
  return jsonb_build_object('ok', true);
end $$;

-- Admin controls: now <song> | start | stop | nudge <ms> | rate_open <song> | rate_close | done <song> | clear | award <song>
create or replace function hh_admin_karaoke(p_action text, p_value numeric default null) returns text
language plpgsql security definer set search_path = public as $$
declare s jsonb := hh_state_get('karaoke'); k hh_karaoke_songs; v_avg numeric; v_pts int;
begin
  if not hh_is_admin() then raise exception 'Only admins can do that.'; end if;
  if p_action = 'now' then
    s := jsonb_strip_nulls(jsonb_build_object('song_id', p_value::int, 'offset_ms', 0, 'rating_song', s->'rating_song'));
  elsif p_action = 'start' then s := s || jsonb_build_object('started_at', now());
  elsif p_action = 'stop' then s := s - 'started_at';
  elsif p_action = 'nudge' then s := s || jsonb_build_object('offset_ms', coalesce((s->>'offset_ms')::int, 0) + coalesce(p_value, 0)::int);
  elsif p_action = 'rate_open' then s := s || jsonb_build_object('rating_song', p_value::int);
  elsif p_action = 'rate_close' then s := s - 'rating_song';
  elsif p_action = 'done' then
    update hh_karaoke_songs set done = true where id = p_value::int;
    s := (s - 'started_at') || jsonb_build_object('rating_song', p_value::int);
  elsif p_action = 'clear' then s := '{}'::jsonb;
  elsif p_action = 'award' then
    select * into k from hh_karaoke_songs where id = p_value::int;
    if k.team_id is null then raise exception 'Give the song a team first.'; end if;
    if not hh_cfg_bool(array['karaoke','ratingPoints'], false) then raise exception 'Points from ratings are switched off in Admin → Karaoke.'; end if;
    if k.points_given then raise exception 'Points were already given for this song.'; end if;
    select avg(score) into v_avg from hh_karaoke_ratings where song_id = k.id;
    if v_avg is null then raise exception 'No ratings yet.'; end if;
    v_pts := round(v_avg * hh_cfg_num(array['karaoke','pointsPerRatingPoint'], 1))::int;
    perform hh_add_points(k.team_id, k.singer_player, v_pts, 'Karaoke: ' || k.title || ' (' || round(v_avg, 1) || '/10)', 'Karaoke', 'karaoke');
    update hh_karaoke_songs set points_given = true where id = k.id;
    return v_pts || ' points given.';
  else raise exception 'Unknown action.';
  end if;
  insert into hh_state(key, value, updated_at) values ('karaoke', s, now())
  on conflict (key) do update set value = excluded.value, updated_at = now();
  return 'Done.';
end $$;


-- ─── AUDIT LOG (every admin change) ─────────────────────────────────────────
create or replace function hh_audit_trg() returns trigger
language plpgsql security definer set search_path = public as $$
declare v_actor text; v_row jsonb; v_target text;
begin
  select email into v_actor from hh_admins where user_id = auth.uid();
  if v_actor is null then return coalesce(new, old); end if;
  v_row := to_jsonb(coalesce(new, old));
  v_target := tg_table_name || coalesce(' #' || (v_row->>'id'), '') ||
              coalesce(' "' || left(coalesce(v_row->>'name', v_row->>'title', v_row->>'reason', v_row->>'key', v_row->>'body'), 40) || '"', '');
  if tg_table_name = 'hh_points' and tg_op = 'INSERT' then
    v_target := (case when new.amount > 0 then '+' else '' end) || new.amount || ' to ' || coalesce((select name from hh_teams where id = new.team_id), '?') ||
                coalesce(' (' || nullif(new.reason, '') || ')', '');
  end if;
  insert into hh_audit(actor, action, target, detail)
  values (v_actor, lower(tg_op), v_target, case when tg_table_name in ('hh_settings', 'hh_players') then null else v_row end);
  return coalesce(new, old);
end $$;

create or replace function hh_points_bi() returns trigger
language plpgsql security definer set search_path = public as $$
declare v_actor text;
begin
  select email into v_actor from hh_admins where user_id = auth.uid();
  if v_actor is not null and coalesce(new.created_by, '') in ('', 'admin') then new.created_by := v_actor; end if;
  return new;
end $$;

create or replace function hh_touch() returns trigger language plpgsql set search_path = public as $$
begin new.updated_at := now(); return new; end $$;

do $$
declare t text;
begin
  foreach t in array array['hh_settings','hh_state','hh_teams','hh_games','hh_activities','hh_announcements','hh_points','hh_players','hh_admins','hh_rooms',
                           'hh_hunt_steps','hh_hunt_codes','hh_hunt_finals','hh_hunt_decoys','hh_charades_words','hh_karaoke_songs']
  loop
    execute format('drop trigger if exists hh_audit on %I', t);
    execute format('create trigger hh_audit after insert or update or delete on %I for each row execute function hh_audit_trg()', t);
  end loop;
end $$;
drop trigger if exists hh_hunt_fill on hh_hunt_steps;
create trigger hh_hunt_fill after insert on hh_hunt_steps for each statement execute function hh_hunt_fill_trg();
drop trigger if exists hh_hunt_fill on hh_teams;
create trigger hh_hunt_fill after insert on hh_teams for each statement execute function hh_hunt_fill_trg();
drop trigger if exists hh_team_change on hh_players;
create trigger hh_team_change after update of team_id on hh_players for each row execute function hh_players_team_trg();
drop trigger if exists hh_points_bi on hh_points;
create trigger hh_points_bi before insert on hh_points for each row execute function hh_points_bi();
drop trigger if exists hh_touch on hh_settings;
create trigger hh_touch before update on hh_settings for each row execute function hh_touch();

-- ─── SECURITY RULES ─────────────────────────────────────────────────────────
do $$
declare t text;
begin
  foreach t in array array['hh_settings','hh_state','hh_teams','hh_players','hh_sessions','hh_admins','hh_points','hh_games','hh_activities',
                           'hh_announcements','hh_rooms','hh_room_players','hh_room_events','hh_chat','hh_hunt_steps','hh_hunt_codes','hh_hunt_finals','hh_hunt_decoys','hh_hunt_teams','hh_audit',
                           'hh_hunt_appeals','hh_charades_words','hh_karaoke_songs','hh_karaoke_ratings','hh_lms_results']
  loop
    execute format('alter table %I enable row level security', t);
    execute format('grant select, insert, update, delete on %I to anon, authenticated', t);
    execute format('drop policy if exists hh_admin_all on %I', t);
    execute format('create policy hh_admin_all on %I for all to authenticated using (hh_is_admin()) with check (hh_is_admin())', t);
  end loop;
  -- Public read for what everyone may see
  foreach t in array array['hh_settings','hh_state','hh_teams','hh_games'] loop
    execute format('drop policy if exists hh_public_read on %I', t);
    execute format('create policy hh_public_read on %I for select to anon, authenticated using (true)', t);
  end loop;
end $$;
drop policy if exists hh_public_read on hh_activities;
create policy hh_public_read on hh_activities for select to anon, authenticated using (visible);
drop policy if exists hh_public_read on hh_announcements;
create policy hh_public_read on hh_announcements for select to anon, authenticated using (visible);

grant usage, select on all sequences in schema public to authenticated;
grant execute on all functions in schema public to anon, authenticated;
-- Internal helpers: only the game functions may call these
do $$
declare f text;
begin
  foreach f in array array['hh_me(text)','hh_add_points(integer,uuid,integer,text,text,text)',
    'hh_room_event(integer,text,text)','hh_audit_trg()','hh_points_bi()',
    'hh_room_note(integer,uuid,text,text)','hh_rp_name(integer,uuid)','hh_lms_start_tokens(jsonb,integer)','hh_room_ko(integer,uuid)',
    'hh_room_end_game(integer,boolean)','hh_room_new_turn(integer,timestamp with time zone,boolean)','hh_room_end_turn(integer)','hh_room_tick(integer)',
    'hh_hunt_order()','hh_hunt_fill()','hh_hunt_fill_trg()','hh_players_team_trg()','hh_hunt_team(integer)','hh_hunt_nav_name()',
    'hh_hunt_require_nav(text,hh_players,hh_hunt_teams)','hh_hunt_started(jsonb)','hh_charades_word(integer)','hh_charades_state()','hh_hunt_next(integer,text)','hh_answer_ok(text,text,integer)',
    'hh_team_totals()','hh_cfg()','hh_cfg_num(text[],numeric)','hh_cfg_bool(text[],boolean)','hh_state_get(text)','hh_lms_rules(jsonb)']
  loop
    execute format('revoke execute on function %s from public, anon, authenticated', f);
  end loop;
end $$;

-- ─── STARTING DATA (only added when empty) ──────────────────────────────────
insert into hh_settings(key, value) values ('app', '{}'::jsonb) on conflict (key) do nothing;

insert into hh_teams(name, color, motto, sort)
select * from (values ('Red', '#E23B3B', '', 1), ('Green', '#1E9E4A', '', 2), ('Blue', '#2F7BEA', '', 3), ('Purple', '#8B46E0', '', 4), ('Pink', '#F4A6C8', '', 5)) v(name, color, motto, sort)
where not exists (select 1 from hh_teams);

insert into hh_games(name, description, points, sort, emoji, tagline)
select * from (values ('Tug of war', '', '[40,30,20,10]'::jsonb, 1, '🪢', 'One rope. Pure pride.'), ('Relay race', '', '[30,20,10,5]'::jsonb, 2, '🏃', 'Pass the baton, not the blame.')) v(name, description, points, sort, emoji, tagline)
where not exists (select 1 from hh_games);

insert into hh_activities(title, details, time_label, status, sort)
select * from (values ('Arrival and sign-in', 'Open the site, pick your team and set your PIN.', '', 'live', 1),
                      ('Games', '', '', 'upcoming', 2), ('Winner reveal', '', '', 'upcoming', 3)) v(title, details, time_label, status, sort)
where not exists (select 1 from hh_activities);

-- One-time: add the Pink team to databases set up before it existed
do $$
begin
  if not exists (select 1 from hh_state where key = 'migr_pink') then
    insert into hh_teams(name, color, motto, sort)
    select 'Pink', '#F4A6C8', '', coalesce(max(sort), 0) + 1 from hh_teams having not bool_or(lower(name) = 'pink') or count(*) = 0;
    insert into hh_state(key, value) values ('migr_pink', '{}'::jsonb);
  end if;
end $$;

-- Sample treasure hunt (8 steps) so the admin editor has something to edit. Only added when there are no steps yet.
do $$
begin
  if not exists (select 1 from hh_hunt_steps) then
    insert into hh_hunt_steps(label, sort) select 'Step ' || g, g from generate_series(1, 8) g;
    update hh_hunt_steps set clue = 'Sample clue ' || sort || '. Replace it in Admin → Treasure hunt.', hint = 'Sample hint ' || sort || '.', hint_on = true where true;
    update hh_hunt_codes c set question = 'Sample question (step ' || s.sort || ', code ' || c.slot || '): type the password "test".', answer = 'test'
      from hh_hunt_steps s where s.id = c.step_id;
    update hh_hunt_finals f set riddle = 'Sample final riddle for Team ' || t.name || ': describe your committee member here.',
      hint = 'Sample final hint.', hint_on = true from hh_teams t where t.id = f.team_id;
    insert into hh_hunt_decoys(label, message) values ('Decoy 1', ''), ('Decoy 2', '');
  end if;
end $$;

select 'Hue & Harmony setup complete' as result;
