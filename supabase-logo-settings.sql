-- Run this in Supabase Dashboard > SQL Editor.

insert into storage.buckets (id, name, public)
values ('site-assets', 'site-assets', true)
on conflict (id) do update set public = excluded.public;

create table if not exists public.site_settings (
  id text primary key,
  logo_url text,
  updated_at timestamptz not null default timezone('utc', now())
);

alter table public.site_settings enable row level security;

insert into public.site_settings (id)
values ('main')
on conflict (id) do nothing;

drop policy if exists "Anyone can read site settings" on public.site_settings;
create policy "Anyone can read site settings"
on public.site_settings
for select
to anon, authenticated
using (true);

drop policy if exists "Admins can update site settings" on public.site_settings;
create policy "Admins can update site settings"
on public.site_settings
for all
to authenticated
using (public.is_admin())
with check (public.is_admin());

drop policy if exists "Anyone can view site assets" on storage.objects;
create policy "Anyone can view site assets"
on storage.objects
for select
to anon, authenticated
using (bucket_id = 'site-assets');

drop policy if exists "Admins can manage site assets" on storage.objects;
create policy "Admins can manage site assets"
on storage.objects
for all
to authenticated
using (bucket_id = 'site-assets' and public.is_admin())
with check (bucket_id = 'site-assets' and public.is_admin());

-- LadyPeace administrator authorization
create table if not exists public.admin_users (
  user_id uuid primary key references auth.users(id) on delete cascade
);

insert into public.admin_users (user_id)
select id
from auth.users
where lower(email) = lower('emekapeace36@gmail.com')
on conflict (user_id) do nothing;

create or replace function public.is_admin()
returns boolean
language sql
security definer
stable
set search_path = public, auth
as $$
  select exists (
    select 1
    from public.admin_users
    where user_id = auth.uid()
  );
$$;

grant execute on function public.is_admin() to authenticated;

-- Run this verification query after the setup above:
-- select u.email, u.id as auth_user_id, a.user_id as authorized_admin_id
-- from auth.users u
-- left join public.admin_users a on a.user_id = u.id
-- where lower(u.email) = lower('emekapeace36@gmail.com');
