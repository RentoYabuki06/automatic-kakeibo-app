-- Supabase SQL Editor で実行してください
create table if not exists public.expenses (
  id             uuid primary key default gen_random_uuid(),
  used_at        timestamptz not null,
  store          text        not null,
  amount         integer     not null,
  category       text        default '未分類',
  payment_method text        check (payment_method in ('三井住友カード', '三井住友銀行', 'PayPay', '現金', 'その他')),
  source         text        check (source in ('auto', 'manual')),
  memo           text,
  source_id      text unique, -- Gmail のメッセージ ID（自動取り込みの重複防止。手入力は null）
  created_at     timestamptz default now()
);

create index if not exists expenses_used_at_idx on public.expenses (used_at desc);

-- Row Level Security: ポリシーを付けるまで、ブラウザからは読み書きできない。
-- 許可した利用者だけに開く設定は、このファイルの最後にまとめてある。
-- GAS からの書き込みは service_role キー（RLS をバイパス）を使う。
alter table public.expenses enable row level security;


-- Data API の「Automatically expose new tables」を OFF にしたプロジェクト向けの明示的な権限付与（GAS 用）。
grant all on public.expenses to service_role;

-- ===== カテゴリ自動分類（migrations/006_categories.sql と同じ内容）=====
create table if not exists public.category_rules (
  keyword  text primary key,  -- 店名に含まれる文字列（大文字小文字は区別しない）
  category text not null
);
alter table public.category_rules enable row level security;

grant all on public.category_rules to service_role;


-- INSERT 時、category が未指定または '未分類' なら、最も長く一致したキーワードのカテゴリを付ける
create or replace function public.classify_expense()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if new.category is null or new.category = '未分類' then
    select r.category into new.category
    from public.category_rules r
    where position(lower(r.keyword) in lower(new.store)) > 0
    order by length(r.keyword) desc
    limit 1;
    new.category := coalesce(new.category, '未分類');
  end if;
  return new;
end;
$$;

drop trigger if exists classify_expense_trigger on public.expenses;
create trigger classify_expense_trigger
before insert on public.expenses
for each row execute function public.classify_expense();

-- 初期ルール（迷うものは入れず、未分類のまま画面で分類する）
insert into public.category_rules (keyword, category) values
  ('TULLYS', 'コーヒー'), ('STARBUCKS', 'コーヒー'), ('スターバックス', 'コーヒー'),
  ('ドトール', 'コーヒー'), ('DOUTOR', 'コーヒー'), ('コメダ', 'コーヒー'),
  ('エクセルシオール', 'コーヒー'), ('珈琲', 'コーヒー'), ('COFFEE', 'コーヒー'),
  ('はま寿司', '食費'), ('なか卯', '食費'), ('壱角家', '食費'), ('すき家', '食費'),
  ('吉野家', '食費'), ('松屋', '食費'), ('マクドナルド', '食費'), ('サイゼリヤ', '食費'),
  ('ガスト', '食費'), ('スシロー', '食費'), ('くら寿司', '食費'),
  ('セブン', '食費'), ('ローソン', '食費'), ('ファミリーマート', '食費'), ('ファミマ', '食費'),
  ('イオン', '食費'), ('業務ス', '食費'), ('成城石井', '食費'), ('SEIJOISHII', '食費'),
  ('まいばすけっと', '食費'),
  ('KUSURINOFUKUTARO', '日用品'), ('ツルハ', '日用品'), ('マツモトキヨシ', '日用品'),
  ('マツキヨ', '日用品'), ('ウエルシア', '日用品'), ('スギ薬局', '日用品'),
  ('ダイソー', '日用品'), ('DAISO', '日用品'), ('ニトリ', '日用品'), ('無印', '日用品'),
  ('紀伊國屋', '書籍'), ('KINOKUNIYA', '書籍'), ('丸善', '書籍'), ('ジュンク堂', '書籍'),
  ('蔦屋', '書籍'), ('TSUTAYA', '書籍'), ('ブックオフ', '書籍'), ('BOOKOFF', '書籍'),
  ('三省堂', '書籍'), ('有隣堂', '書籍'), ('書店', '書籍'),
  ('JR東日本', '交通費'), ('SUICA', '交通費'), ('PASMO', '交通費'),
  ('メトロ', '交通費'), ('都営', '交通費'),
  ('NETFLIX', 'サブスクリプション'), ('SPOTIFY', 'サブスクリプション'),
  ('YOUTUBE', 'サブスクリプション'), ('DISNEY', 'サブスクリプション'),
  ('ADOBE', 'サブスクリプション'), ('OPENAI', 'サブスクリプション'),
  ('ANTHROPIC', 'サブスクリプション'), ('CLAUDE', 'サブスクリプション'),
  ('ICLOUD', 'サブスクリプション'), ('AMAZON PRIME', 'サブスクリプション'),
  ('クリニック', '医療費'), ('病院', '医療費'), ('医院', '医療費'), ('薬局', '医療費'),
  ('歯科', '医療費'), ('皮膚科', '医療費'), ('内科', '医療費'), ('調剤', '医療費'),
  ('美容室', '美容'), ('美容院', '美容'), ('ヘアサロン', '美容'), ('SALON', '美容'),
  ('ネイル', '美容'), ('エステ', '美容'), ('理容', '美容'), ('QB HOUSE', '美容'), ('QBハウス', '美容'),
  ('水道料', '水道光熱費'), ('水道局', '水道光熱費'), ('電力', '水道光熱費'),
  ('東京ガス', '水道光熱費'), ('大阪ガス', '水道光熱費')
on conflict (keyword) do nothing;

-- 既存の未分類の行にも、ルールを当てはめる
update public.expenses e
set category = (
  select r.category from public.category_rules r
  where position(lower(r.keyword) in lower(e.store)) > 0
  order by length(r.keyword) desc limit 1
)
where e.category = '未分類'
  and exists (
    select 1 from public.category_rules r
    where position(lower(r.keyword) in lower(e.store)) > 0
  );

-- ===== カテゴリ管理（migrations/007_custom_categories.sql と同じ内容）=====
create table if not exists public.categories (
  name       text primary key,
  color      text not null,           -- グラフの色（#rrggbb）
  sort_order integer not null default 0,
  created_at timestamptz default now()
);
alter table public.categories enable row level security;

grant all on public.categories to service_role;

insert into public.categories (name, color, sort_order) values
  ('コーヒー', '#92400e', 1), ('食費', '#ea580c', 2), ('日用品', '#0d9488', 3),
  ('書籍', '#2563eb', 4), ('交通費', '#7c3aed', 5), ('交際費', '#db2777', 6),
  ('サブスクリプション', '#0891b2', 7), ('医療費', '#dc2626', 8), ('美容', '#c026d3', 9),
  ('その他', '#64748b', 10), ('水道光熱費', '#ca8a04', 11)
on conflict (name) do nothing;

-- ===== レシート読み取りの回数の上限（migrations/008_receipt_scan_limit.sql と同じ内容）=====
create table if not exists public.receipt_scans (
  day   date primary key,          -- 日本時間の日付
  count integer not null default 0
);
alter table public.receipt_scans enable row level security; -- ポリシーなし = anon・authenticated は不可
grant all on public.receipt_scans to service_role;

-- 今日の回数が上限未満なら 1 増やして true、上限に達していれば増やさず false を返す（原子的）
create or replace function public.consume_receipt_scan(max_per_day integer)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_count integer;
begin
  insert into public.receipt_scans as r (day, count)
  values ((now() at time zone 'Asia/Tokyo')::date, 1)
  on conflict (day) do update set count = r.count + 1
  where r.count < max_per_day
  returning r.count into v_count;
  return v_count is not null;
end;
$$;

revoke all on function public.consume_receipt_scan(integer) from public, anon, authenticated;
grant execute on function public.consume_receipt_scan(integer) to service_role;

-- ===== サブスクリプション管理（migrations/010_subscriptions.sql と同じ内容）=====
create table if not exists public.subscriptions (
  id            uuid primary key default gen_random_uuid(),
  name          text    not null,                                   -- サービス名（表示用）
  amount        integer not null check (amount > 0),                -- 1 回の請求額（円）
  cycle         text    not null check (cycle in ('monthly', 'yearly')),
  billing_day   integer not null check (billing_day between 1 and 31),   -- 請求日（月末より大きければ月末）
  billing_month integer check (billing_month between 1 and 12),          -- 年払いの請求月（月払いは null）
  category      text    not null default 'サブスクリプション',
  keyword       text    not null,                                   -- 履歴の店名に含まれる文字（大文字小文字は区別しない）
  color         text    not null,                                   -- カードの色（#rrggbb）
  url           text,                                               -- 管理ページ（解約・プラン変更）の URL
  memo          text,
  active        boolean not null default true,                      -- false なら一時停止中（固定費に数えない）
  created_at    timestamptz default now()
);

alter table public.subscriptions enable row level security;

grant all on public.subscriptions to service_role;

-- ===== サブスクの自動登録（migrations/011_auto_subscriptions.sql と同じ内容）=====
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

-- ===== ログイン必須と許可リスト（migrations/012_require_login.sql と同じ内容）=====
begin;

-- 許可リスト。ポリシーも権限も付けないので、ブラウザからは読み書きできない
create table if not exists public.allowed_users (
  user_id uuid primary key references auth.users (id) on delete cascade
);
alter table public.allowed_users enable row level security;
revoke all on public.allowed_users from public, anon, authenticated;

create or replace function public.is_allowed()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (select 1 from public.allowed_users where user_id = auth.uid());
$$;
revoke all on function public.is_allowed() from public, anon;
grant execute on function public.is_allowed() to authenticated;

-- 4 つの表の既存ポリシーをすべて外し、許可した利用者だけのポリシーに置き換える
do $$
declare
  t text;
  p record;
begin
  foreach t in array array['expenses', 'category_rules', 'categories', 'subscriptions'] loop
    for p in select policyname from pg_policies where schemaname = 'public' and tablename = t loop
      execute format('drop policy %I on public.%I', p.policyname, t);
    end loop;
    execute format('alter table public.%I enable row level security', t);
    execute format('revoke all on public.%I from public, anon, authenticated', t);
    execute format(
      'create policy "allowed users only" on public.%I for all to authenticated using ((select public.is_allowed())) with check ((select public.is_allowed()))', t);
  end loop;
end;
$$;

-- 画面で使う操作だけを許可する
grant select, insert, update, delete on public.expenses to authenticated;
grant select, insert, update on public.category_rules to authenticated;
grant select, insert on public.categories to authenticated;
grant select, insert, update, delete on public.subscriptions to authenticated;

revoke all on public.receipt_scans from public, anon, authenticated;

-- トリガー専用の関数を、API から直接呼べないようにする（トリガーの動作は変わらない）
revoke all on function public.classify_expense() from public, anon, authenticated;
revoke all on function public.register_subscription() from public, anon, authenticated;

commit;

-- 実行後、自分を許可リストに登録する（メールアドレスはこのファイルに書かない）:
--   insert into public.allowed_users (user_id) select id from auth.users where email = '自分のメールアドレス';
