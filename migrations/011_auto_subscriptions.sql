-- 「サブスクリプション」カテゴリの支出から、サブスクを自動で登録する
alter table public.subscriptions
  add column if not exists source text not null default 'manual' check (source in ('auto', 'manual'));

-- 店名 p_store の支出（金額 p_amount、日時 p_used_at）に合うサブスクがなければ登録する。登録したら true
create or replace function public.register_subscription_from(
  p_store text, p_amount integer, p_used_at timestamptz, p_category text
)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
  -- lib/subscriptions.ts の SUB_COLORS と同じ
  v_colors text[] := array[
    '#e50914', '#1db954', '#0ea5e9', '#7c3aed', '#f59e0b', '#ec4899',
    '#14b8a6', '#f97316', '#6366f1', '#84cc16', '#0f172a', '#a855f7'
  ];
  v_color text;
begin
  if p_category is distinct from 'サブスクリプション' or p_amount is null or p_amount <= 0 then
    return false;
  end if;
  -- 既存のサブスク（一時停止中を含む）のキーワードが店名に含まれていれば、登録済みとみなす
  if exists (
    select 1 from public.subscriptions s
    where length(s.keyword) > 0 and position(lower(s.keyword) in lower(p_store)) > 0
  ) then
    return false;
  end if;
  -- まだ使っていない色を順に。全部使っていれば件数で回す
  select t.c into v_color
  from unnest(v_colors) with ordinality as t(c, ord)
  where not exists (select 1 from public.subscriptions s where s.color = t.c)
  order by t.ord
  limit 1;
  if v_color is null then
    select v_colors[(count(*) % array_length(v_colors, 1))::integer + 1] into v_color from public.subscriptions;
  end if;
  insert into public.subscriptions (name, amount, cycle, billing_day, category, keyword, color, source)
  values (
    p_store, p_amount, 'monthly',
    extract(day from p_used_at at time zone 'Asia/Tokyo')::integer,
    p_category, p_store, v_color, 'auto'
  );
  return true;
end;
$$;

revoke all on function public.register_subscription_from(text, integer, timestamptz, text) from public, anon, authenticated;

create or replace function public.register_subscription()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  perform public.register_subscription_from(new.store, new.amount, new.used_at, new.category);
  return new;
end;
$$;

-- 支出の追加と、カテゴリの変更（履歴で「サブスクリプション」に直したとき）で動く
drop trigger if exists register_subscription_trigger on public.expenses;
create trigger register_subscription_trigger
after insert or update of category on public.expenses
for each row execute function public.register_subscription();

-- すでにある「サブスクリプション」カテゴリの支出から、店名ごとに最新の 1 件で登録する
do $$
declare
  r record;
begin
  for r in (
    select distinct on (store) store, amount, used_at, category
    from public.expenses
    where category = 'サブスクリプション' and amount > 0
    order by store, used_at desc
  ) loop
    perform public.register_subscription_from(r.store, r.amount, r.used_at, r.category);
  end loop;
end;
$$;
