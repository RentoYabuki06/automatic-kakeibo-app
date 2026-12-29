"use client";

import { useState } from "react";
import { Wallet } from "lucide-react";
import { supabase } from "@/lib/supabase";

const messageOf = (e: { status?: number; code?: string }) => {
  if (e.code === "invalid_credentials") return "メールアドレスかパスワードが違います";
  if (e.code === "email_not_confirmed") return "メールアドレスの確認が済んでいません";
  if (e.status === 429) return "何度も試したため一時的に止められています。時間をおいてください";
  if (!e.status || e.status >= 500) return "接続できませんでした。通信状態を確かめてください";
  return "ログインできませんでした";
};

export default function LoginForm() {
  const [email, setEmail] = useState("");
  const [password, setPassword] = useState("");
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);

  const submit = async (ev: React.FormEvent) => {
    ev.preventDefault();
    setBusy(true);
    setError(null);
    const { error } = await supabase.auth.signInWithPassword({ email: email.trim(), password });
    if (error) setError(messageOf(error));
    setBusy(false);
  };

  // iOS で入力時に画面が拡大されないよう、文字は 16px 以上にする
  const field = "mt-1 w-full rounded-lg border border-slate-300 bg-white px-3 py-3 text-base";
  return (
    <main className="mx-auto flex min-h-dvh max-w-sm flex-col justify-center p-6">
      <h1 className="mb-6 flex items-center justify-center gap-2 text-lg font-bold text-emerald-700">
        <Wallet size={22} /> My家計簿
      </h1>
      <form onSubmit={submit} className="space-y-4">
        <label className="block text-sm text-slate-600">
          メールアドレス
          <input type="email" name="email" autoComplete="username" required value={email} onChange={(e) => setEmail(e.target.value)} className={field} />
        </label>
        <label className="block text-sm text-slate-600">
          パスワード
          <input type="password" name="password" autoComplete="current-password" required value={password} onChange={(e) => setPassword(e.target.value)} className={field} />
        </label>
        {error && <p role="alert" className="rounded-lg bg-red-50 p-3 text-sm text-red-600">{error}</p>}
        <button type="submit" disabled={busy} className="w-full rounded-lg bg-emerald-600 py-3 font-semibold text-white disabled:opacity-50">
          {busy ? "ログイン中…" : "ログイン"}
        </button>
      </form>
    </main>
  );
}
