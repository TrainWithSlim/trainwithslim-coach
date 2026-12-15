// Restored drafts may include fields the coach has since disabled.
function answered(value) {
  if (value == null) return false;
  if (typeof value === "string") return value.trim().length > 0;
  if (typeof value === "object") return Object.values(value).some(answered);
  return true;
}

export function checkinFields({ questions, answers, wantWeight, weight, wantPhotos, files }) {
  const visible = questions.filter(q => answered(answers[q.id]));
  const includedWeight = wantWeight && answered(weight) ? weight : "";
  const includedFiles = wantPhotos ? files : [];
  const count = visible.length + Number(includedWeight !== "");
  let error = null;
  if (includedFiles.length > 4) {
    error = "Choose up to 4 photos. No photos have been uploaded.";
  } else if (includedWeight !== "" && (!Number.isFinite(Number(includedWeight)) || Number(includedWeight) <= 0)) {
    error = "Enter a weight above zero or leave it blank.";
  } else if (!count && !includedFiles.length) {
    error = !questions.length && !wantWeight && !wantPhotos
      ? "No check-in fields are available. Contact support."
      : "Add at least one response before submitting.";
  }
  return { count, error, weight: includedWeight, files: includedFiles,
    answers: Object.fromEntries(visible.map(q => [q.id, answers[q.id]])) };
}

// Current publish_tenant snapshots group check-in settings under loop.
// Older snapshots use checkin.fields. Never infer photo permission from branding.
export function publishedCheckin(snapshot) {
  if (snapshot?.checkin?.fields) return snapshot.checkin;
  const fields = snapshot?.loop?.checkin_fields;
  if (!fields || typeof fields !== "object" || Array.isArray(fields)) return null;
  // The publisher's default empty list previously used the weekly note fallback.
  const questions = Array.isArray(fields.questions) && fields.questions.length
    ? fields.questions : undefined;
  return { fields: { ...fields, questions, photos: fields.photos === true &&
    snapshot.loop.progress_photos_on !== false } };
}
