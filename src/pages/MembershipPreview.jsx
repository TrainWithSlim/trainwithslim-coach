import { useState } from "react";
import { addDays, confirmPreviewPayment, membershipStatus } from "../lib/manualMembership.js";

const base = "2026-12-20";
const labels = {
  Active: "bg-success/15 text-success", "Renewal due": "bg-brand/15 text-ink",
  Expired: "bg-danger/15 text-danger", Paused: "bg-danger/15 text-danger",
};
function dateLabel(date) {
  return new Intl.DateTimeFormat("en-US",{year:"numeric",month:"short",day:"numeric",timeZone:"UTC"}).format(new Date(date+"T00:00:00Z"));
}
export default function MembershipPreview() {
  const [record,setRecord]=useState({period:null,payments:[]});
  const [today,setToday]=useState(base);
  const [start,setStart]=useState(base);
  const [reference,setReference]=useState("PREVIEW-001");
  const [amount,setAmount]=useState("149.00");
  const [verified,setVerified]=useState(false);
  const [error,setError]=useState("");
  const [notice,setNotice]=useState("");
  const {period,payments}=record;
  const {status,daysLeft}=membershipStatus(period,today);
  const coachingOpen=status==="Active"||status==="Renewal due";
  function confirm(e) {
    e.preventDefault(); setError(""); setNotice("");
    if(!verified) {setError("Confirm that the sample payment was received.");return;}
    try {
      const result=confirmPreviewPayment({period,payments,today,startDate:start,reference,amount});
      setRecord(result); setVerified(false);setReference("PREVIEW-"+String(result.payments.length+1).padStart(3,"0"));
      setNotice("Sample payment confirmed. Coaching dates updated.");
    } catch(e) {setError(e.message);}
  }
  function advance(date) {setToday(date);setStart(date);setNotice("");setError("");}
  return <main className="mx-auto max-w-3xl px-5 pb-12 pt-7 sm:px-6">
    <span className="kicker">TrainWithSlim · Fixture preview</span>
    <h1 className="display mt-1 text-3xl sm:text-4xl">Paid coaching memberships</h1>
    <p className="mt-2 text-sm opacity-70">Practice with sample information only. This preview does not charge anyone, read client records, or save changes.</p>
    <div className="glass mt-5 p-5">
      <div className="flex items-center justify-between gap-2"><h2 className="display text-xl">Sample client</h2><span className={"rounded-full px-3 py-1 text-xs font-semibold "+(labels[status]??"bg-ink/10")}>{status}</span></div>
      <p className="mt-2 text-sm opacity-70">{period ? "Paid through "+dateLabel(addDays(period.expiresOn,-1))+" · "+daysLeft+" days remaining" : "No payment recorded"}</p>
      <form className="mt-4 space-y-3" onSubmit={confirm}>
        <h3 className="font-semibold">{period?"Confirm renewal":"Confirm Cash App payment"}</h3>
        <label className="block text-sm">Agreed start date<input type="date" className="mt-1 block w-full rounded-md border border-ink/15 bg-paper p-2" required min={today} value={start} disabled={Boolean(period&&period.expiresOn>today)} onChange={e=>setStart(e.target.value)}/></label>
        <label className="block text-sm">Payment amount ($)<input type="number" min="0.01" step="0.01" required className="mt-1 block w-full rounded-md border border-ink/15 bg-paper p-2" value={amount} onChange={e=>setAmount(e.target.value)}/></label>
        <label className="block text-sm">Sample payment reference<input required maxLength={100} className="mt-1 block w-full rounded-md border border-ink/15 bg-paper p-2" value={reference} onChange={e=>setReference(e.target.value)}/></label>
        <label className="flex items-center gap-2 text-sm"><input type="checkbox" checked={verified} onChange={e=>setVerified(e.target.checked)}/>I verified this sample payment was received.</label>
        <button className="btn-primary w-full min-h-[44px]" disabled={!verified}>{period?"Renew 4 weeks":"Activate 4 weeks"}</button>
        {error&&<p role="alert" className="text-sm text-danger">{error}</p>}
        {notice&&<p role="status" className="text-sm text-success">{notice}</p>}
      </form>
      {period&&<button type="button" className="btn-ghost mt-3 min-h-[44px]" onClick={()=>setRecord(r=>({...r,period:{...r.period,paused:!r.period.paused}}))}>{period.paused?"Resume coaching":"Pause coaching"}</button>}
      {payments.length>0&&<div className="mt-4 border-t border-ink/10 pt-3"><h3 className="font-semibold">Payment history</h3>{payments.map(p=><p key={p.reference} className="mt-2 text-sm">{p.reference} · ${(p.cents/100).toFixed(2)} · {dateLabel(p.paidFrom)} – {dateLabel(addDays(p.expiresOn,-1))}</p>)}</div>}
    </div>
    <div className="glass mt-4 p-5"><h2 className="display text-xl">Client view</h2><p className="mt-2 text-sm">{coachingOpen?"Your coaching is active.":"Your coaching is "+status.toLowerCase()+". Contact your coach to continue."}</p>
      <ul className="mt-3 space-y-2 text-sm">{["Active training program","Log new workout","Send coaching message","Submit check-in","Nutrition plan"].map(s=><li key={s} className="flex justify-between gap-2"><span>{s}</span><strong className={coachingOpen?"text-success":"text-danger"}>{coachingOpen?"Available":"Locked"}</strong></li>)}<li className="flex justify-between gap-2"><span>Sign in and workout history</span><strong className="text-success">Available</strong></li></ul>
    </div>
    <div className="glass mt-4 p-5"><h2 className="display text-xl">Test the renewal cycle</h2><p className="mt-2 text-sm">Preview date: {dateLabel(today)}</p><div className="mt-3 flex flex-wrap gap-2"><button className="btn-ghost min-h-[44px]" onClick={()=>advance(addDays(today,7))}>Advance 7 days</button>{period&&<button className="btn-ghost min-h-[44px]" onClick={()=>advance(period.expiresOn)}>Jump to expiration</button>}<button className="btn-ghost min-h-[44px]" onClick={()=>{setRecord({period:null,payments:[]});advance(base);setAmount("149.00");setReference("PREVIEW-001");setVerified(false);}}>Reset sample</button></div></div>
  </main>;
}
