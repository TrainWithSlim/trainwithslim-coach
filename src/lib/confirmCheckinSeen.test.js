import test from "node:test";
import assert from "node:assert/strict";
import { confirmCheckinSeen } from "./confirmCheckinSeen.js";

function db(result) {
  return {
    from(table) { assert.equal(table, "checkins"); return this; },
    update(values) { assert.deepEqual(values, { coach_seen: true }); return this; },
    eq(key, id) { assert.equal(key, "id"); assert.equal(id, "a"); return this; },
    select(fields) { assert.equal(fields, "id, coach_seen"); return this; },
    maybeSingle() { return Promise.resolve(result); }
  };
}
test("confirm the selected check-in was saved", async () => {
  await confirmCheckinSeen(db({ data: { id: "a", coach_seen: true } }), "a");
});
test("keep seen status unconfirmed on missing, unrelated or unchanged rows", async () => {
  for (const data of [null, {id:"b", coach_seen:true}, {id:"a", coach_seen:false}]) {
    await assert.rejects(confirmCheckinSeen(db({data}), "a"), /confirm/);
  }
});
test("preserve a failed update error", async () => {
  await assert.rejects(confirmCheckinSeen(db({error:new Error("offline")}), "a"), /offline/);
});
