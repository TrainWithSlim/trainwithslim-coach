// Preview calculations. PostgreSQL will remain the authority for access decisions.
const DATE = /^\d{4}-\d{2}-\d{2}$/;
function day(value) {
  if (typeof value !== "string" || !DATE.test(value)) throw new Error("Choose a valid date.");
  const d = new Date(value + "T00:00:00Z");
  if (!Number.isFinite(+d) || d.toISOString().slice(0,10) !== value) throw new Error("Choose a valid date.");
  return +d / 86400000;
}
export function addDays(date, days) {
  return new Date((day(date) + days) * 86400000).toISOString().slice(0,10);
}
export function membershipStatus(period, today) {
  day(today);
  if (!period) return { status: "Awaiting payment", daysLeft: 0 };
  const daysLeft = Math.max(0, day(period.expiresOn) - Math.max(day(today), day(period.startsOn)));
  if (period.paused) return { status: "Paused", daysLeft };
  if (today < period.startsOn) return { status: "Scheduled", daysLeft };
  if (today >= period.expiresOn) return { status: "Expired", daysLeft: 0 };
  return { status: daysLeft <= 7 ? "Renewal due" : "Active", daysLeft };
}
export function confirmPreviewPayment({ period, payments, today, startDate, reference, amount }) {
  day(today);
  const ref = String(reference ?? "").trim().toUpperCase();
  if (!ref || ref.length > 100) throw new Error("Enter the payment reference.");
  const cents = Math.round(Number(amount) * 100);
  if (!Number.isSafeInteger(cents) || cents <= 0 || cents > 10000000 || !/^\d+(\.\d{1,2})?$/.test(String(amount))) throw new Error("Enter a valid payment amount.");
  if (payments.some(p => p.reference === ref)) throw new Error("This payment has already been confirmed.");
  const renewing = period && period.expiresOn > today;
  if (!renewing) { day(startDate); if (startDate < today) throw new Error("Start date cannot be in the past."); }
  const paidFrom = renewing ? period.expiresOn : startDate;
  const expiresOn = addDays(paidFrom, 28);
  return {
    period: { startsOn: renewing ? period.startsOn : paidFrom, expiresOn, paused: period?.paused ?? false },
    payments: [...payments, { reference: ref, cents, paidFrom, expiresOn }],
  };
}
