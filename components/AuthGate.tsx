"use client";

import { useEffect, useState } from "react";
import { supabase } from "@/lib/supabase";
import ExpenseApp from "@/components/ExpenseApp";
import LoginForm from "@/components/LoginForm";

type State = "loading" | "signed-out" | "denied" | "ready";

/**
 * ログイン状態に合わせて画面を切り替える。
 * データを守っているのは DB 側の RLS で、ここは表示の切り替えだけを受け持つ。
 */
export default function AuthGate() {
  const [userId, setUserId] = useState<string | null | undefined>(undefined);
  const [denied, setDenied] = useState(false);

  useEffect(() => {
    // 登録時に現在の状態（INITIAL_SESSION）も届く
    const { data } = supabase.auth.onAuthStateChange((_event, session) => setUserId(session?.user.id ?? null));
    return () => data.subscription.unsubscribe();
  }, []);

  useEffect(() => {
    if (!userId) return;
    let on = true;
    // 許可リストにない人には、空の一覧ではなく理由を見せる。確認できないとき（圏外など）は止めない
    supabase.rpc("is_allowed").then(({ data, error }) => {
      if (on) setDenied(!error && data === false);
    });
    return () => {
      on = false;
    };
  }, [userId]);

  const state: State = userId === undefined ? "loading" : userId === null ? "signed-out" : denied ? "denied" : "ready";
  const signOut = () => void supabase.auth.signOut({ scope: "local" });

  if (state === "loading") return <p className="p-10 text-center text-sm text-slate-400">読み込み中…</p>;
  if (state === "signed-out") return <LoginForm />;
  if (state === "denied")
    return (
      <main className="mx-auto max-w-sm p-6 pt-24 text-center text-sm text-slate-600">
        <p>このアカウントには、この家計簿を見る権限がありません。</p>
        <button onClick={signOut} className="mt-4 rounded-lg border border-slate-300 px-4 py-2 font-semibold">ログアウト</button>
      </main>
    );
  return <ExpenseApp key={userId} onSignOut={signOut} />;
}
