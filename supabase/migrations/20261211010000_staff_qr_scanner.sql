-- NEXORA staff QR scanner. Applied to Supabase project aaiicdvebsriqpjxngct.
alter table public.shops
  add column if not exists points_per_scan integer not null default 1
    check (points_per_scan between 1 and 100000),
  add column if not exists staff_pin_hash text;

create table if not exists public.staff_scan_attempts (
  id bigint generated always as identity primary key,
  shop_id uuid not null references public.shops(id) on delete cascade,
  succeeded boolean not null default false,
  attempted_at timestamptz not null default now()
);
alter table public.staff_scan_attempts enable row level security;
revoke all on public.staff_scan_attempts from anon, authenticated;
create index if not exists staff_scan_attempts_shop_time_idx
  on public.staff_scan_attempts(shop_id, attempted_at desc);

create or replace function public.set_shop_staff_pin(p_shop_id uuid, p_pin text)
returns void language plpgsql set search_path = ''
as $$
begin
  if auth.uid() is null then raise exception 'Authentication required' using errcode = '42501'; end if;
  if p_pin is null or p_pin !~ '^[0-9]{4,8}$' then
    raise exception 'Le code PIN doit contenir 4 à 8 chiffres.' using errcode = '22023';
  end if;
  if not exists (select 1 from public.shops s where s.id = p_shop_id and s.owner_user_id = auth.uid()) then
    raise exception 'Shop access denied' using errcode = '42501';
  end if;
  update public.shops set staff_pin_hash = extensions.crypt(p_pin, extensions.gen_salt('bf', 10))
  where id = p_shop_id;
end;
$$;
revoke all on function public.set_shop_staff_pin(uuid, text) from public, anon;
grant execute on function public.set_shop_staff_pin(uuid, text) to authenticated;

create or replace function public.staff_scan_add_points(p_shop_slug text, p_pin text, p_card_number text)
returns table(status text, message text, customer_name text, shop_name text, points_added integer, new_balance integer)
language plpgsql security definer set search_path = ''
as $$
declare
  v_shop public.shops%rowtype;
  v_card public.loyalty_cards%rowtype;
  v_name text;
  v_added integer;
  v_balance integer;
  v_failed integer;
begin
  if p_shop_slug is null or length(p_shop_slug) > 160
     or p_pin is null or p_pin !~ '^[0-9]{4,8}$'
     or p_card_number is null or length(p_card_number) > 80 then
    return query select 'invalid_input'::text, 'Informations invalides.'::text, null::text, null::text, null::integer, null::integer;
    return;
  end if;
  select s.* into v_shop from public.shops s
  where s.slug = p_shop_slug and s.staff_pin_hash is not null;
  if not found then
    return query select 'not_configured'::text, 'Scanner non configuré pour ce commerce.'::text, null::text, null::text, null::integer, null::integer;
    return;
  end if;
  select count(*) into v_failed from public.staff_scan_attempts a
  where a.shop_id = v_shop.id and not a.succeeded and a.attempted_at > now() - interval '15 minutes';
  if v_failed >= 10 then
    return query select 'rate_limited'::text, 'Trop de tentatives. Réessayez dans 15 minutes.'::text, null::text, null::text, null::integer, null::integer;
    return;
  end if;
  if extensions.crypt(p_pin, v_shop.staff_pin_hash) <> v_shop.staff_pin_hash then
    insert into public.staff_scan_attempts(shop_id, succeeded) values (v_shop.id, false);
    return query select 'invalid_pin'::text, 'Code PIN incorrect.'::text, null::text, null::text, null::integer, null::integer;
    return;
  end if;
  insert into public.staff_scan_attempts(shop_id, succeeded) values (v_shop.id, true);
  select c.* into v_card from public.loyalty_cards c
  where c.shop_id = v_shop.id and c.card_number = p_card_number limit 1 for update;
  if not found then
    return query select 'card_not_found'::text, 'Cette carte ne correspond pas à ce commerce.'::text, null::text, v_shop.name, null::integer, null::integer;
    return;
  end if;
  if exists (
    select 1 from public.point_transactions t
    where t.shop_id = v_shop.id and t.card_id = v_card.id
      and t.transaction_type = 'earn' and t.note = 'Scan fidélité'
      and t.created_at > now() - interval '20 seconds'
  ) then
    return query select 'duplicate'::text, 'Cette carte vient déjà d’être scannée. Réessayez dans quelques secondes.'::text, null::text, v_shop.name, null::integer, v_card.points;
    return;
  end if;
  v_added := v_shop.points_per_scan;
  update public.loyalty_cards set points = points + v_added where id = v_card.id returning points into v_balance;
  select c.full_name into v_name from public.customers c where c.id = v_card.customer_id;
  insert into public.point_transactions(shop_id, card_id, transaction_type, points, note, created_by)
  values (v_shop.id, v_card.id, 'earn', v_added, 'Scan fidélité', null);
  return query select 'ok'::text, 'Points ajoutés.'::text, v_name, v_shop.name, v_added, v_balance;
end;
$$;
revoke all on function public.staff_scan_add_points(text, text, text) from public, authenticated;
grant execute on function public.staff_scan_add_points(text, text, text) to anon;
