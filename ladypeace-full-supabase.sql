-- Run this entire file once in Supabase Dashboard > SQL Editor
-- for the LadyPeace Supabase project.

create table if not exists public.products (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  description text,
  category text not null,
  price numeric(12,2) not null default 0,
  quantity integer not null default 0,
  image_url text,
  is_available boolean not null default true,
  created_at timestamptz not null default timezone('utc', now()),
  updated_at timestamptz not null default timezone('utc', now())
);

create table if not exists public.orders (
  id uuid primary key default gen_random_uuid(),
  customer_name text not null,
  customer_phone text not null,
  delivery_address text not null,
  notes text,
  items jsonb not null default '[]'::jsonb,
  total numeric(12,2) not null default 0,
  status text not null default 'New',
  created_at timestamptz not null default timezone('utc', now()),
  updated_at timestamptz not null default timezone('utc', now())
);

create table if not exists public.reviews (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  rating integer not null check (rating between 1 and 5),
  review text not null,
  status text not null default 'Approved',
  owner_reply text,
  owner_reply_at timestamptz,
  created_at timestamptz not null default timezone('utc', now())
);

create table if not exists public.messages (
  id uuid primary key default gen_random_uuid(),
  name text,
  email text,
  subject text,
  message text not null,
  status text not null default 'New message',
  created_at timestamptz not null default timezone('utc', now())
);

create table if not exists public.site_settings (
  id text primary key,
  logo_url text,
  updated_at timestamptz not null default timezone('utc', now())
);

create table if not exists public.admin_users (
  user_id uuid primary key references auth.users(id) on delete cascade
);

insert into public.site_settings (id)
values ('main')
on conflict (id) do nothing;

alter table public.products enable row level security;
alter table public.orders enable row level security;
alter table public.reviews enable row level security;
alter table public.messages enable row level security;
alter table public.site_settings enable row level security;
alter table public.admin_users enable row level security;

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
grant execute on function public.is_admin() to anon;

drop policy if exists "Anyone can read products" on public.products;
create policy "Anyone can read products"
on public.products for select
to anon, authenticated
using (true);

drop policy if exists "Admins can manage products" on public.products;
create policy "Admins can manage products"
on public.products for all
to authenticated
using (public.is_admin())
with check (public.is_admin());

drop policy if exists "Anyone can read approved reviews" on public.reviews;
create policy "Anyone can read approved reviews"
on public.reviews for select
to anon, authenticated
using (status = 'Approved');

drop policy if exists "Anyone can submit reviews" on public.reviews;
create policy "Anyone can submit reviews"
on public.reviews for insert
to anon, authenticated
with check (true);

drop policy if exists "Admins can manage reviews" on public.reviews;
create policy "Admins can manage reviews"
on public.reviews for all
to authenticated
using (public.is_admin())
with check (public.is_admin());

drop policy if exists "Anyone can submit messages" on public.messages;
create policy "Anyone can submit messages"
on public.messages for insert
to anon, authenticated
with check (true);

drop policy if exists "Admins can read messages" on public.messages;
create policy "Admins can read messages"
on public.messages for select
to authenticated
using (public.is_admin());

drop policy if exists "Admins can manage orders" on public.orders;
create policy "Admins can manage orders"
on public.orders for all
to authenticated
using (public.is_admin())
with check (public.is_admin());

drop policy if exists "Anyone can read site settings" on public.site_settings;
create policy "Anyone can read site settings"
on public.site_settings for select
to anon, authenticated
using (true);

drop policy if exists "Admins can update site settings" on public.site_settings;
create policy "Admins can update site settings"
on public.site_settings for all
to authenticated
using (public.is_admin())
with check (public.is_admin());

create or replace function public.place_order(
  p_customer_name text,
  p_customer_phone text,
  p_delivery_address text,
  p_notes text,
  p_items jsonb
)
returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare
  v_order_id uuid;
  v_item jsonb;
  v_product public.products%rowtype;
  v_quantity integer;
  v_total numeric(12,2) := 0;
  v_order_items jsonb := '[]'::jsonb;
begin
  if coalesce(jsonb_array_length(p_items), 0) = 0 then
    raise exception 'Select at least one product.';
  end if;

  for v_item in select * from jsonb_array_elements(p_items)
  loop
    v_quantity := greatest(coalesce((v_item->>'quantity')::integer, 0), 1);

    select *
    into v_product
    from public.products
    where id = (v_item->>'product_id')::uuid
      and is_available = true
    for update;

    if not found then
      raise exception 'A product is unavailable.';
    end if;
    if v_product.quantity < v_quantity then
      raise exception 'Not enough stock for %.', v_product.name;
    end if;

    update public.products
    set quantity = quantity - v_quantity,
        updated_at = timezone('utc', now())
    where id = v_product.id;

    v_total := v_total + (v_product.price * v_quantity);
    v_order_items := v_order_items || jsonb_build_object(
      'product_id', v_product.id,
      'name', v_product.name,
      'price', v_product.price,
      'quantity', v_quantity
    );
  end loop;

  insert into public.orders (
    customer_name,
    customer_phone,
    delivery_address,
    notes,
    items,
    total,
    status
  )
  values (
    trim(p_customer_name),
    trim(p_customer_phone),
    trim(p_delivery_address),
    nullif(trim(p_notes), ''),
    v_order_items,
    v_total,
    'New'
  )
  returning id into v_order_id;

  return v_order_id;
end;
$$;

create or replace function public.get_customer_order(p_order_id uuid)
returns table (
  id uuid,
  customer_name text,
  customer_phone text,
  delivery_address text,
  notes text,
  items jsonb,
  total numeric,
  status text,
  created_at timestamptz
)
language sql
security definer
stable
set search_path = public
as $$
  select id, customer_name, customer_phone, delivery_address, notes,
         items, total, status, created_at
  from public.orders
  where id = p_order_id;
$$;

grant execute on function public.place_order(text, text, text, text, jsonb) to anon, authenticated;
grant execute on function public.get_customer_order(uuid) to anon, authenticated;

insert into storage.buckets (id, name, public)
values ('product-images', 'product-images', true)
on conflict (id) do update set public = excluded.public;

insert into storage.buckets (id, name, public)
values ('site-assets', 'site-assets', true)
on conflict (id) do update set public = excluded.public;

drop policy if exists "Anyone can view public product images" on storage.objects;
create policy "Anyone can view public product images"
on storage.objects for select
to anon, authenticated
using (bucket_id = 'product-images');

drop policy if exists "Admins can manage public product images" on storage.objects;
create policy "Admins can manage public product images"
on storage.objects for all
to authenticated
using (bucket_id = 'product-images' and public.is_admin())
with check (bucket_id = 'product-images' and public.is_admin());

drop policy if exists "Anyone can view public site assets" on storage.objects;
create policy "Anyone can view public site assets"
on storage.objects for select
to anon, authenticated
using (bucket_id = 'site-assets');

drop policy if exists "Admins can manage public site assets" on storage.objects;
create policy "Admins can manage public site assets"
on storage.objects for all
to authenticated
using (bucket_id = 'site-assets' and public.is_admin())
with check (bucket_id = 'site-assets' and public.is_admin());

insert into public.admin_users (user_id)
select id
from auth.users
where lower(email) = lower('emekapeace36@gmail.com')
on conflict (user_id) do nothing;
