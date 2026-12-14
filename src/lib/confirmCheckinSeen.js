// A filtered update can succeed with zero affected rows.
export async function confirmCheckinSeen(db, id) {
  const { data, error } = await db.from("checkins")
    .update({ coach_seen: true }).eq("id", id)
    .select("id, coach_seen").maybeSingle();
  if (error) throw error;
  if (!data || data.id !== id || data.coach_seen !== true) {
    throw new Error("Couldn’t confirm the check-in was marked seen. Refresh and try again.");
  }
}
