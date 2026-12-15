import test from "node:test";
import assert from "node:assert/strict";
import { coachingName, isOwnerTenant, whiteLabelOwnedSurfaces } from "./tenantIdentity.js";

const OWNER = { slug: "owner" };
const OUTSIDE = { slug: "outside-coach" };

test("OWNER retains its owned Content and Knowledge surfaces", () => {
  assert.equal(isOwnerTenant(OWNER), true);
  assert.deepEqual(whiteLabelOwnedSurfaces(OWNER), { content: true, knowledge: true });
});

test("outside white-label tenants never inherit OWNER Content or Knowledge", () => {
  assert.equal(isOwnerTenant(OUTSIDE), false);
  assert.deepEqual(whiteLabelOwnedSurfaces(OUTSIDE), { content: false, knowledge: false });
  assert.deepEqual(whiteLabelOwnedSurfaces(null), { content: false, knowledge: false });
});

test("only the owner gets TrainWithSlim in place of the default name", () => {
  for (const name of [undefined, "Coach App", "Train With Slim"]) {
    assert.equal(coachingName(OWNER, name, "Coach App"), "TrainWithSlim");
  }
  assert.equal(coachingName(OWNER, "Custom", "Coach App"), "Custom");
  assert.equal(coachingName(OUTSIDE, "Coach App", "Coach App"), "Coach App");
  assert.equal(coachingName(null, null, "Coach App"), "Coach App");
});
