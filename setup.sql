-- Portfolio database and two-step administrator verification.
-- Run this script in Supabase Dashboard > SQL Editor.
-- Confirm the administrator UUID below matches Authentication > Users.

create extension if not exists pgcrypto;

create table if not exists public.portfolio (
  id integer primary key check (id = 1),
  data jsonb not null,
  updated_at timestamptz not null default now()
);

alter table public.portfolio enable row level security;
grant select on public.portfolio to anon, authenticated;
grant insert, update on public.portfolio to authenticated;

drop policy if exists "Everyone can read" on public.portfolio;
drop policy if exists "Admin can add" on public.portfolio;
drop policy if exists "Admin can change" on public.portfolio;

create policy "Everyone can read"
on public.portfolio
for select
to anon, authenticated
using (true);

-- A password alone is not enough. Writes require the email challenge to be verified
-- for the same Supabase Auth session_id that entered the password.
create table if not exists public.admin_login_challenges (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  session_id uuid,
  token_hash text not null unique,
  created_at timestamptz not null default now(),
  expires_at timestamptz not null,
  used_at timestamptz,
  verified_at timestamptz,
  verified_until timestamptz
);

-- Support an earlier copy of the challenge table if it was created during setup.
alter table public.admin_login_challenges add column if not exists session_id uuid;
alter table public.admin_login_challenges add column if not exists verified_at timestamptz;
alter table public.admin_login_challenges add column if not exists verified_until timestamptz;

create index if not exists admin_login_challenges_user_id_idx
  on public.admin_login_challenges (user_id);
create index if not exists admin_login_challenges_session_id_idx
  on public.admin_login_challenges (session_id);

create table if not exists public.contact_message_rate_limits (
  ip_hash text primary key,
  window_started_at timestamptz not null default now(),
  request_count integer not null default 0 check (request_count >= 0)
);

create index if not exists contact_message_rate_limits_window_started_at_idx
  on public.contact_message_rate_limits (window_started_at);

alter table public.contact_message_rate_limits enable row level security;
revoke all on public.contact_message_rate_limits from public, anon, authenticated;
grant all on public.contact_message_rate_limits to service_role;

create or replace function public.consume_contact_message_rate_limit(p_ip_hash text)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_request_count integer;
begin
  if p_ip_hash is null or length(p_ip_hash) <> 64 then
    raise exception 'Invalid contact rate-limit key';
  end if;

  delete from public.contact_message_rate_limits
  where window_started_at < now() - interval '1 day';

  insert into public.contact_message_rate_limits as rate_limit (
    ip_hash,
    window_started_at,
    request_count
  )
  values (p_ip_hash, now(), 1)
  on conflict (ip_hash) do update
  set window_started_at = case
        when rate_limit.window_started_at <= now() - interval '1 hour' then now()
        else rate_limit.window_started_at
      end,
      request_count = case
        when rate_limit.window_started_at <= now() - interval '1 hour' then 1
        else rate_limit.request_count + 1
      end
  returning request_count into v_request_count;

  return v_request_count <= 5;
end;
$$;

revoke all on function public.consume_contact_message_rate_limit(text) from public, anon, authenticated;
grant execute on function public.consume_contact_message_rate_limit(text) to service_role;

alter table public.admin_login_challenges enable row level security;
revoke all on public.admin_login_challenges from public, anon, authenticated;
grant all on public.admin_login_challenges to service_role;

-- A SECURITY DEFINER helper allows RLS to read the private challenge table safely.
create or replace function public.is_admin_session_verified()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1
    from public.admin_login_challenges c
    where c.user_id = auth.uid()
      and c.session_id::text = auth.jwt()->>'session_id'
      and c.verified_at is not null
      and c.verified_until > now()
  );
$$;

revoke all on function public.is_admin_session_verified() from public, anon;
grant execute on function public.is_admin_session_verified() to authenticated;

create policy "Admin can add"
on public.portfolio
for insert
to authenticated
with check (
  auth.uid() = '52b8c517-90c7-414b-9a2e-ed16312c46ea'::uuid
  and public.is_admin_session_verified()
);

create policy "Admin can change"
on public.portfolio
for update
to authenticated
using (
  auth.uid() = '52b8c517-90c7-414b-9a2e-ed16312c46ea'::uuid
  and public.is_admin_session_verified()
)
with check (
  auth.uid() = '52b8c517-90c7-414b-9a2e-ed16312c46ea'::uuid
  and public.is_admin_session_verified()
);

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values (
  'portfolio-images',
  'portfolio-images',
  true,
  10485760,
  array['image/jpeg', 'image/png', 'image/webp']
)
on conflict (id) do update
set public = excluded.public,
    file_size_limit = excluded.file_size_limit,
    allowed_mime_types = excluded.allowed_mime_types;

drop policy if exists "Verified admin can upload portfolio images" on storage.objects;
create policy "Verified admin can upload portfolio images"
on storage.objects
for insert
to authenticated
with check (
  bucket_id = 'portfolio-images'
  and auth.uid() = '52b8c517-90c7-414b-9a2e-ed16312c46ea'::uuid
  and public.is_admin_session_verified()
);

drop policy if exists "Verified admin can update portfolio images" on storage.objects;
create policy "Verified admin can update portfolio images"
on storage.objects
for update
to authenticated
using (
  bucket_id = 'portfolio-images'
  and auth.uid() = '52b8c517-90c7-414b-9a2e-ed16312c46ea'::uuid
  and public.is_admin_session_verified()
)
with check (
  bucket_id = 'portfolio-images'
  and auth.uid() = '52b8c517-90c7-414b-9a2e-ed16312c46ea'::uuid
  and public.is_admin_session_verified()
);
