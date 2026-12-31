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
