import { useEffect, useState, useCallback } from "react";
import { supabase } from "../lib/supabase";
import { addDays } from "../lib/manualMembership";

async function rpc(name, args) {
  const { data, error } = await supabase.rpc(name, args);
  if (error) throw error;
  return data;
}
const label = s => ({ awaiting_payment: "Awaiting payment", renewal_due: "Renewal due", active: "Active", expired: "Expired", paused: "Paused", scheduled: "Scheduled" }[s] || "Unavailable");
const paidThrough = s => s?.expires_on ? addDays(s.expires_on, -1) : "—";
export function useMembershipStatus(clientId, userId) {
  const key = clientId && userId ? userId + ":" + clientId : null;
  const [result, setResult] = useState(null);
  const [refresh, setRefresh] = useState(0);
  const retry = useCallback(() => setRefresh(n => n + 1), []);
  useEffect(() => {
    if (!key) return;
    let alive = true, seq = 0;
    async function load() {
      const n = ++seq;
      try {
        const data = await rpc("membership_status", { p_client_id: clientId });
        if (alive && n === seq) setResult({ key, data });
      } catch {
        if (alive && n === seq) setResult({ key, error: true });
      }
    }
    load();
    const timer = setInterval(load, 30000);
    const focus = () => { if (document.visibilityState === "visible") load(); };
    window.addEventListener("focus", focus);
    document.addEventListener("visibilitychange", focus);
    return () => { alive = false; clearInterval(timer); window.removeEventListener("focus", focus); document.removeEventListener("visibilitychange", focus); };
  }, [key, clientId, refresh]);
  const current = key && result?.key === key ? result : null;
  const data = current?.data;
  return { data, error: current?.error, retry, allowed: data?.enabled === false || (data?.enabled === true && ["active","renewal_due"].includes(data.status)) };
}

export default function MembershipControls({ client }) {
  const [info, setInfo] = useState(null);
  const [payments, setPayments] = useState([]);
  const [err, setErr] = useState("");
  const [busy, setBusy] = useState(false);
  const [amount, setAmount] = useState("");
  const [reference, setReference] = useState("");
  const [start, setStart] = useState("");
  const [verified, setVerified] = useState(false);
  const [version, setVersion] = useState(0);
  useEffect(() => {
    let alive = true;
    async function load() {
      try {
        const status = await rpc("membership_status", { p_client_id: client.id });
        if (!alive) return;
        setInfo(status);
        setStart(s => s || status.today || "");
        if (status.enabled) {
          const rows = await rpc("list_manual_membership_payments", { p_client_id: client.id });
          if (alive) setPayments(rows || []);
        }
      } catch (e) { if (alive) setErr(e.message || "Membership unavailable"); }
    }
    load();
    return () => { alive = false; };
  }, [client.id, version]);
  const renewing = info?.expires_on > info?.today;
  async function confirm(e) {
    e.preventDefault();
    if (!verified || busy || !/^\d+(\.\d{1,2})?$/.test(amount)) return;
    setBusy(true); setErr("");
    try {
      const data = await rpc("confirm_manual_membership_payment", { p_client_id: client.id, p_start: start || null, p_reference: reference.trim(), p_amount_cents: Math.round(Number(amount)*100) });
      setInfo(data); setAmount(""); setReference(""); setVerified(false); setVersion(v => v+1);
    } catch (e) { setErr(e.message || "Payment was not confirmed"); }
    finally { setBusy(false); }
  }
  async function pause() {
    if (busy) return;
    setBusy(true); setErr("");
    try { setInfo(await rpc("set_manual_membership_paused", { p_client_id: client.id, p_paused: !info.paused })); }
    catch (e) { setErr(e.message || "Could not change access"); }
    finally { setBusy(false); }
  }
  if (info?.enabled === false) return null;
  return <section className="rounded-xl border border-ink/15 p-4 space-y-3">
    <h3 className="font-bold">Coaching membership · Cash App</h3>
    {err && <p role="alert" className="text-danger">{err}</p>}
    {!info ? <p>Checking membership… <button onClick={() => setVersion(v=>v+1)}>Retry</button></p> : <>
      <p><strong>{label(info.status)}</strong> · Paid through {paidThrough(info)}</p>
      {client.status !== "archived" && <form className="space-y-3" onSubmit={confirm}>
        <label className="block">Cash App amount ($)<input className="block w-full border rounded p-2" inputMode="decimal" value={amount} onChange={e=>setAmount(e.target.value)} required /></label>
        <label className="block">Transaction reference<input className="block w-full border rounded p-2" value={reference} onChange={e=>setReference(e.target.value)} maxLength={100} required /></label>
        {renewing ? <p>Renews 28 days from {info.expires_on}; remaining paid days are preserved.</p> : <label className="block">Start date<input className="block w-full border rounded p-2" type="date" min={info.today} value={start} onChange={e=>setStart(e.target.value)} required /></label>}
        <label className="flex gap-2 items-start"><input type="checkbox" checked={verified} onChange={e=>setVerified(e.target.checked)} /> I verified the payment in Cash App.</label>
        <button className="rounded-lg bg-ink text-paper px-4 py-2 disabled:opacity-50" disabled={!verified || busy}>{renewing ? "Confirm payment & renew 28 days" : "Confirm payment & activate 28 days"}</button>
      </form>}
      {info.expires_on && client.status !== "archived" && <button className="border rounded px-3 py-2" disabled={busy} onClick={pause}>{info.paused ? "Resume access" : "Pause access"}</button>}
      <details><summary>Payment history ({payments.length})</summary>{payments.map(p=><p key={p.id} className="text-sm py-1">${(p.amount_cents/100).toFixed(2)} · {p.reference} · {p.paid_from} – {paidThrough(p)}</p>)}</details>
    </>}
  </section>;
}

export function MembershipLocked({ client, membership }) {
  const [history, setHistory] = useState(null);
  const [historyError, setHistoryError] = useState(false);
  const [page, setPage] = useState(0);
  const [checkins, setCheckins] = useState(null);
  useEffect(() => {
    let live = true;
    setHistory(null); setCheckins(null); setHistoryError(false);
    async function load() {
      try {
        const [w,c] = await Promise.all([
          supabase.from("workout_sessions").select("id,session_date,status,workout_logs(exercise_id,set_index,weight,reps,duration_seconds,distance_meters,rpe)").eq("client_id",client.id).order("session_date",{ascending:false}).order("id").range(page*20,page*20+19),
          supabase.from("checkins").select("id,submitted_at,weight,answers").eq("client_id",client.id).order("submitted_at",{ascending:false}).order("id").range(page*20,page*20+19)
        ]);
        if (w.error || c.error) throw w.error || c.error;
        const labels = w.data.length ? await rpc("membership_history_labels", { p_session_ids: w.data.map(s=>s.id) }) : {};
        if (live) { setHistory(w.data.map(s=>({...s, labels: labels?.[s.id]}))); setCheckins(c.data); }
      } catch { if(live) setHistoryError(true); }
    }
    load(); return () => { live=false; };
  }, [client.id,page]);
  const s = membership.data;
  return <main className="mx-auto max-w-2xl p-4 space-y-5">
    <section className="rounded-xl border border-ink/15 p-5 space-y-3">
      <h1 className="text-2xl font-bold">{membership.error ? "Membership could not be checked" : s ? label(s.status) : "Checking membership…"}</h1>
      <p>{s ? "Contact your coach to confirm your Cash App payment and renew your coaching access. Your history is saved." : "Please retry. Coaching access is unavailable until your status is verified."}</p>
      {s?.expires_on && <p>Paid through {paidThrough(s)}</p>}
      <button className="rounded-lg bg-ink text-paper px-4 py-2" onClick={membership.retry}>Check access again</button>
      <p className="text-sm">{client.display_name} · {client.email}</p>
    </section>
    {s?.enabled && <section className="space-y-3"><h2 className="font-bold">Your history — read only</h2>
      {historyError && <p role="alert">Could not load history. Try reopening this screen.</p>}
      {!history && !historyError && <p>Loading history…</p>}
      {history?.length===0 && <p>No saved workouts on this page.</p>}
      {history?.map(w=><details key={w.id} className="border rounded p-3"><summary>{w.session_date} · {w.labels?.day || "Workout"} · {w.status}</summary>{w.workout_logs?.map((l,i)=><p key={i} className="text-sm">{w.labels?.exercises?.[l.exercise_id] || "Exercise"} · Set {l.set_index+1}: {l.reps != null ? [l.weight != null ? l.weight+" weight" : null,l.reps+" reps"].filter(Boolean).join(" × ") : [l.duration_seconds!=null ? l.duration_seconds+"s" : null,l.distance_meters!=null ? l.distance_meters+"m" : null,l.rpe!=null ? "RPE "+l.rpe : null].filter(Boolean).join(" · ")}</p>)}</details>)}
      <h3 className="font-semibold">Past check-ins</h3>
      {checkins?.length===0 && <p>No check-ins on this page.</p>}
      {checkins?.map(c=><details key={c.id} className="border rounded p-3"><summary>{new Date(c.submitted_at).toLocaleDateString()} {c.weight!=null?"· Weight "+c.weight:""}</summary><dl>{Object.entries(c.answers||{}).map(([k,v])=><div key={k}><dt className="font-medium">{k}</dt><dd>{typeof v==="object"?JSON.stringify(v):String(v??"")}</dd></div>)}</dl></details>)}
      <div className="flex gap-3"><button disabled={page===0} onClick={()=>setPage(p=>p-1)}>Newer</button><button disabled={!history || (history.length<20 && checkins?.length<20)} onClick={()=>setPage(p=>p+1)}>Older</button></div>
    </section>}
  </main>;
}
export function MembershipNotice({ membership }) {
  const s=membership.data;
  if (!s?.enabled || !membership.allowed) return null;
  return <div className="mx-auto max-w-3xl px-4 py-2 text-sm"><strong>{label(s.status)}</strong> · Paid through {paidThrough(s)}{s.status==="renewal_due" && " · Contact your coach to renew."}</div>;
}
