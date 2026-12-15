import test from "node:test";
import assert from "node:assert/strict";
import { checkinFields, publishedCheckin } from "./checkinFields.js";

const read = changes => checkinFields({ questions: [{ id: "note" }], answers: {}, wantWeight: true, weight: "", wantPhotos: false, files: [], ...changes });
test("ignore whitespace and empty groups, preserve zero and no", () => {
  for (const note of ["  ", {text:" "}, []]) assert.ok(read({answers:{note}}).error);
  for (const note of [false, 0, "Good"]) assert.equal(read({answers:{note}}).error, null);
});
test("exclude disabled or hidden draft fields", () => {
  const result = read({wantWeight:false,weight:"123",answers:{hidden:"old"},files:["old"]});
  assert.ok(result.error);
  assert.deepEqual(result.answers,{});
  assert.equal(result.weight,"");
  assert.deepEqual(result.files,[]);
});
test("allow a photo or positive weight alone", () => {
  assert.equal(read({wantPhotos:true,files:["photo"]}).error,null);
  assert.equal(read({weight:"123.4"}).error,null);
  for (const weight of ["-1","0","NaN"]) assert.ok(read({weight}).error);
});

test("never silently truncate a photo selection", () => {
  const files = Array(5).fill("photo");
  assert.match(read({wantPhotos:true, files}).error, /4 photos/);
  assert.equal(read({wantPhotos:true, files:files.slice(1)}).error, null);
  assert.equal(read({wantPhotos:false, files, weight:"100"}).error, null);
});

test("republishing check-ins preserves optional photos and the weekly note fallback", () => {
  const loop = { checkin_fields: { photos: true, weight: true, questions: [] } };
  const { fields } = publishedCheckin({ loop });
  assert.equal(fields.photos, true);
  assert.equal(fields.weight, true);
  assert.equal(fields.questions, undefined);
  assert.equal(publishedCheckin({ loop: { ...loop, progress_photos_on: false } }).fields.photos, false);
});

test("read historical snapshots and preserve explicit question and photo choices", () => {
  const checkin = { fields: { photos: false, questions: [] } };
  assert.deepEqual(publishedCheckin({ checkin }), checkin);
  assert.equal(publishedCheckin(null), null);
  const questions = [{ id: "sleep", type: "text" }];
  const { fields } = publishedCheckin({ loop: { checkin_fields: { questions, weight: false } } });
  assert.deepEqual(fields.questions, questions);
  assert.equal(fields.photos, false);
  assert.equal(fields.weight, false);
});
