import test from "node:test";
import assert from "node:assert/strict";
import { addDays, confirmPreviewPayment, membershipStatus } from "./manualMembership.js";

const today = "2026-12-20";
function confirm(period=null, payments=[], startDate=today, reference="test-1") {
  return confirmPreviewPayment({period,payments,today,startDate,reference,amount:"149.00"});
}
test("first confirmation covers exactly 28 calendar days", () => {
  const r = confirm();
  assert.equal(r.period.expiresOn,"2027-01-17");
  assert.equal(membershipStatus(r.period,"2027-01-16").daysLeft,1);
  assert.equal(membershipStatus(r.period,"2027-01-17").status,"Expired");
});
test("early renewal preserves remaining days", () => {
  const a = confirm();
  const b = confirm(a.period,a.payments,today,"test-2");
  assert.equal(b.period.startsOn,today);
  assert.equal(b.period.expiresOn,"2027-02-14");
});
test("late renewal begins a new 28-day term", () => {
  const b = confirm({startsOn:"2026-10-01",expiresOn:"2026-10-29"});
  assert.equal(b.period.startsOn,today);
  assert.equal(b.period.expiresOn,"2027-01-17");
});
test("future starts, pause, due soon, no payment", () => {
  const r = confirm(null,[],"2026-12-22");
  assert.equal(membershipStatus(r.period,today).status,"Scheduled");
  assert.equal(membershipStatus({...r.period,paused:true},"2026-12-23").status,"Paused");
  assert.equal(membershipStatus(r.period,"2027-01-12").status,"Renewal due");
  assert.equal(membershipStatus(null,today).status,"Awaiting payment");
});
test("same payment reference cannot renew twice", () => {
  const a=confirm();
  assert.throws(()=>confirm(a.period,a.payments,today," TEST-1 "),/already/);
});
test("date handling across leap day and daylight saving", () => {
  assert.equal(addDays("2028-02-01",28),"2028-02-29");
  assert.equal(addDays("2027-03-01",28),"2027-03-29");
  assert.throws(()=>addDays("2027-02-30",28),/valid/);
});
test("invalid amounts and backdated terms rejected", () => {
  assert.throws(()=>confirm(null,[],"2026-12-19"),/past/);
  assert.throws(()=>confirmPreviewPayment({period:null,payments:[],today,startDate:today,reference:"A",amount:"0"}),/amount/);
});
