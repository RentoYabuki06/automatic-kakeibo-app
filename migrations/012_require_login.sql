-- ログインを必須にし、許可した利用者だけがデータを操作できるようにする（004 で開けた anon の権限を閉じる）。
-- GAS とレシート読み取り API は secret key を使うため、影響を受けない。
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
