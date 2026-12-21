-- Synthetic isolated fixture. Columns/enums and relevant policies were read from existing schema metadata; no live rows, secrets, or authentication accounts copied.
-- Simplifies baseline constraints/defaults, storage implementation, and platform auth; not a full Supabase clone.
create role anon; create role authenticated; create role service_role bypassrls;
create schema auth; create schema storage; grant usage on schema auth,storage to authenticated,anon,service_role;
create function auth.uid() returns uuid language sql stable as $$ select nullif(current_setting('request.jwt.claim.sub', true),'')::uuid $$;
create function storage.foldername(text) returns text[] language sql immutable as $$ select (string_to_array($1,'/'))[1:greatest(cardinality(string_to_array($1,'/'))-1,0)] $$;
create table public.tenant_config (tenant_id uuid primary key,mode text);
create type public.app_role as enum ('coach','client');
create type public.client_status as enum ('invited','active','paused','archived');
create type public.notif_channel as enum ('push','sms','in_app');
create type public.resource_type as enum ('pdf','video','link');
create type public.sender_role as enum ('coach','client');
create type public.session_status as enum ('in_progress','complete');
create type public.tenant_status as enum ('active','suspended');
create table public.assignments ("id" uuid primary key default gen_random_uuid(),"tenant_id" uuid,"client_id" uuid,"program_id" uuid,"assigned_at" timestamp with time zone,"active" boolean,"current_day_index" integer,"updated_at" timestamp with time zone,"block_weeks" integer,"ends_on" date,"next_program_id" uuid,"day_order" uuid[]);
create table public.brief_slides ("id" uuid primary key default gen_random_uuid(),"tenant_id" uuid,"position" integer,"image_path" text,"caption" text,"created_at" timestamp with time zone,"updated_at" timestamp with time zone);
create table public.checkins ("id" uuid primary key default gen_random_uuid(),"tenant_id" uuid,"client_id" uuid,"submitted_at" timestamp with time zone,"weight" numeric(6,2),"photo_urls" jsonb,"answers" jsonb,"coach_seen" boolean);
create table public.client_checkin_schedule ("id" uuid primary key default gen_random_uuid(),"tenant_id" uuid,"client_id" uuid,"due_on" date,"cadence" text,"status" text,"checkin_id" uuid,"created_at" timestamp with time zone,"updated_at" timestamp with time zone);
create table public.client_documents ("id" uuid primary key default gen_random_uuid(),"tenant_id" uuid,"client_id" uuid,"kind" text,"title" text,"filename" text,"storage_path" text,"mime_type" text,"size_bytes" integer,"uploaded_by" uuid,"created_at" timestamp with time zone);
create table public.client_meal_plan_slot_options ("id" uuid primary key default gen_random_uuid(),"slot_id" uuid,"tenant_id" uuid,"client_id" uuid,"meal_id" uuid,"position" integer);
create table public.client_meal_plan_slots ("id" uuid primary key default gen_random_uuid(),"plan_id" uuid,"tenant_id" uuid,"client_id" uuid,"day_index" integer,"slot_index" integer,"slot_label" text,"meal_id" uuid,"servings" numeric,"is_locked" boolean,"note" text);
create table public.client_meal_plans ("id" uuid primary key default gen_random_uuid(),"tenant_id" uuid,"client_id" uuid,"title" text,"status" text,"assembly_mode" text,"rotation_days" integer,"substitution_policy" text,"target_calories" numeric,"target_protein_g" numeric,"target_fat_g" numeric,"target_carb_g" numeric,"meals_per_day" integer,"notes" text,"created_at" timestamp with time zone,"updated_at" timestamp with time zone,"assigned_at" timestamp with time zone);
create table public.clients ("id" uuid primary key default gen_random_uuid(),"tenant_id" uuid,"client_user_id" uuid,"display_name" text,"status" client_status,"joined_at" timestamp with time zone,"updated_at" timestamp with time zone,"notif_enabled" boolean,"notif_channels" jsonb,"push_subscription" jsonb,"phone_e164" text,"phone_verified_at" timestamp with time zone,"sms_consent_at" timestamp with time zone,"sms_consent_version" text,"welcome_seen" boolean,"invite_token" text,"invite_expires_at" timestamp with time zone,"email" text,"stripe_customer_id" text,"stripe_subscription_id" text,"subscription_status" text,"coaching_tier" text,"age" smallint,"sex" text,"height_cm" numeric(6,2),"weight_kg" numeric(7,3),"activity_level" text,"body_fat_pct" numeric(4,1),"unit_pref" text,"show_date" date,"show_name" text,"pause_resume_date" date,"paused_at" timestamp with time zone,"client_type" text,"checkin_cadence" text,"checkin_day_of_week" smallint,"weight_lb" numeric(6,2),"height_in" numeric(5,2),"goal_weight_lb" numeric(6,2),"goal_weight_kg" numeric(7,3),"sms_opted_out_at" timestamp with time zone,"system_checkout_session_id" text,"origin" text,"converted_from_client_id" uuid,"stripe_checkout_session_id" text,"nutrition_declined_at" timestamp with time zone);
create table public.coach_videos ("id" uuid primary key default gen_random_uuid(),"tenant_id" uuid,"slot" smallint,"youtube_id" text,"source_url" text,"title" text,"description" text,"description_status" text,"channel_title" text,"thumbnail_url" text,"duration_seconds" integer,"embeddable" boolean,"metadata_fetched_at" timestamp with time zone,"created_by" uuid,"created_at" timestamp with time zone,"updated_at" timestamp with time zone);
create table public.community_comments ("id" uuid primary key default gen_random_uuid(),"post_id" uuid,"tenant_id" uuid,"author_role" sender_role,"client_id" uuid,"body" text,"created_at" timestamp with time zone);
create table public.community_posts ("id" uuid primary key default gen_random_uuid(),"tenant_id" uuid,"body" text,"media_url" text,"media_type" text,"pinned" boolean,"created_at" timestamp with time zone);
create table public.community_reactions ("post_id" uuid,"tenant_id" uuid,"client_id" uuid,"created_at" timestamp with time zone);
create table public.connector_tokens ("id" uuid primary key default gen_random_uuid(),"tenant_id" uuid,"created_by" uuid,"kind" text,"client_id" uuid,"scope" text,"token_hash" text,"label" text,"created_at" timestamp with time zone,"last_used_at" timestamp with time zone,"revoked_at" timestamp with time zone);
create table public.meal_adherence_logs ("id" uuid primary key default gen_random_uuid(),"tenant_id" uuid,"client_id" uuid,"plan_id" uuid,"log_date" date,"slot_index" integer,"slot_label" text,"status" text,"meal_id" uuid,"note" text,"created_at" timestamp with time zone,"updated_at" timestamp with time zone);
create table public.meal_plans ("id" uuid primary key default gen_random_uuid(),"tenant_id" uuid,"client_id" uuid,"title" text,"calories" integer,"protein_g" integer,"fat_g" integer,"carb_g" integer,"meals" jsonb,"notes" text,"status" text,"created_at" timestamp with time zone,"updated_at" timestamp with time zone,"assigned_at" timestamp with time zone);
create table public.meals ("id" uuid primary key default gen_random_uuid(),"tenant_id" uuid,"slug" text,"name" text,"summary" text,"category" text,"base_servings" integer,"prep_time_min" integer,"cook_time_min" integer,"kcal" numeric,"protein_g" numeric,"fat_g" numeric,"carb_g" numeric,"fiber_g" numeric,"macro_state" text,"disruption_floor" integer,"downgrade_to_meal_id" uuid,"macro_lesson" text,"serves_lifestyle" boolean,"serves_prep" boolean,"allergen_review_state" text,"photo_path" text,"photo_source" text,"photo_alt" text,"status" text,"created_at" timestamp with time zone,"updated_at" timestamp with time zone,"owner_client_id" uuid);
create table public.messages ("id" uuid primary key default gen_random_uuid(),"tenant_id" uuid,"client_id" uuid,"sender_role" sender_role,"body" text,"sent_at" timestamp with time zone,"read_at" timestamp with time zone);
create table public.notification_log ("id" uuid primary key default gen_random_uuid(),"tenant_id" uuid,"client_id" uuid,"channel" notif_channel,"template" text,"sent_at" timestamp with time zone,"status" text,"consent_snapshot" jsonb);
create table public.profiles ("user_id" uuid primary key default gen_random_uuid(),"role" app_role,"tenant_id" uuid,"created_at" timestamp with time zone);
create table public.programs ("id" uuid primary key default gen_random_uuid(),"tenant_id" uuid,"name" text,"structure" jsonb,"is_default" boolean,"created_at" timestamp with time zone,"updated_at" timestamp with time zone,"meal_plan" jsonb,"source_draft_id" uuid,"archived_at" timestamp with time zone);
create table public.progress_photos ("id" uuid primary key default gen_random_uuid(),"tenant_id" uuid,"client_id" uuid,"taken_at" timestamp with time zone,"photo_url" text,"pose_tag" text,"source_checkin_id" uuid);
create table public.progress_weights ("id" uuid primary key default gen_random_uuid(),"tenant_id" uuid,"client_id" uuid,"date" date,"weight" numeric(6,2),"source_checkin_id" uuid);
create table public.resources ("id" uuid primary key default gen_random_uuid(),"tenant_id" uuid,"title" text,"type" resource_type,"file_url" text,"sort" integer,"created_at" timestamp with time zone,"description" text);
create table public.schedule_adjustments ("id" uuid primary key default gen_random_uuid(),"tenant_id" uuid,"client_id" uuid,"assignment_id" uuid,"old_order" jsonb,"new_order" jsonb,"reason_tag" text,"reason_note" text,"created_at" timestamp with time zone);
create table public.tenants ("id" uuid primary key default gen_random_uuid(),"coach_user_id" uuid,"slug" text,"plan" text,"status" tenant_status,"created_at" timestamp with time zone,"updated_at" timestamp with time zone,"license_stripe_ref" text,"licensed_at" timestamp with time zone,"stripe_customer_id" text,"subscription_id" text,"subscription_status" text,"comp_reason" text,"trial_ends_at" timestamp with time zone,"invite_token" text,"invite_expires_at" timestamp with time zone,"trial_warning_sent_at" timestamp with time zone);
create table public.video_assignment_responses ("id" uuid primary key default gen_random_uuid(),"tenant_id" uuid,"client_id" uuid,"assignment_id" uuid,"body" text,"submitted_at" timestamp with time zone,"coach_seen" boolean);
create table public.video_assignments ("id" uuid primary key default gen_random_uuid(),"tenant_id" uuid,"client_id" uuid,"video_id" uuid,"video_youtube_id" text,"video_title" text,"prompt" text,"assigned_by" uuid,"assigned_at" timestamp with time zone,"due_on" date);
create table public.workout_logs ("id" uuid primary key default gen_random_uuid(),"tenant_id" uuid,"client_id" uuid,"session_id" uuid,"exercise_id" uuid,"set_index" integer,"weight" numeric(6,2),"reps" integer,"done" boolean,"logged_at" timestamp with time zone,"updated_at" timestamp with time zone,"rpe" numeric(3,1),"duration_seconds" integer,"distance_meters" numeric);
create table public.workout_sessions ("id" uuid primary key default gen_random_uuid(),"tenant_id" uuid,"client_id" uuid,"assignment_id" uuid,"day_id" uuid,"session_date" date,"status" session_status,"completed_at" timestamp with time zone,"updated_at" timestamp with time zone);
create table storage.objects ("id" uuid primary key default gen_random_uuid(),"bucket_id" text,"name" text,"owner" uuid,"created_at" timestamp with time zone,"updated_at" timestamp with time zone,"last_accessed_at" timestamp with time zone,"metadata" jsonb,"path_tokens" text[],"version" text,"owner_id" text,"user_metadata" jsonb,"archived_at" timestamp with time zone,"is_delete_marker" boolean,"is_versioned" boolean);
CREATE OR REPLACE FUNCTION public.current_app_role()
 RETURNS text
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select coalesce(
    nullif(current_setting('request.jwt.claims', true)::jsonb ->> 'user_role', ''),
    (select role::text from public.profiles where user_id = auth.uid())
  );
$function$
;
CREATE OR REPLACE FUNCTION public.current_client_id()
 RETURNS uuid
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select id from public.clients where client_user_id = auth.uid();
$function$
;
CREATE OR REPLACE FUNCTION public.current_tenant_id()
 RETURNS uuid
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select coalesce(
    nullif(current_setting('request.jwt.claims', true)::jsonb ->> 'tenant_id', '')::uuid,
    (select tenant_id from public.profiles where user_id = auth.uid())
  );
$function$
;
CREATE OR REPLACE FUNCTION public.tenant_is_suspended(p_tenant uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select coalesce((select status = 'suspended' from public.tenants where id = p_tenant), false);
$function$
;
grant select,insert,update,delete on all tables in schema public,storage to authenticated,service_role; grant select on all tables in schema public,storage to anon;
alter table public.assignments enable row level security;
alter table public.brief_slides enable row level security;
alter table public.checkins enable row level security;
alter table public.client_checkin_schedule enable row level security;
alter table public.client_documents enable row level security;
alter table public.client_meal_plan_slot_options enable row level security;
alter table public.client_meal_plan_slots enable row level security;
alter table public.client_meal_plans enable row level security;
alter table public.clients enable row level security;
alter table public.coach_videos enable row level security;
alter table public.community_comments enable row level security;
alter table public.community_posts enable row level security;
alter table public.community_reactions enable row level security;
alter table public.connector_tokens enable row level security;
alter table public.meal_adherence_logs enable row level security;
alter table public.meal_plans enable row level security;
alter table public.meals enable row level security;
alter table public.messages enable row level security;
alter table public.notification_log enable row level security;
alter table public.profiles enable row level security;
alter table public.programs enable row level security;
alter table public.progress_photos enable row level security;
alter table public.progress_weights enable row level security;
alter table public.resources enable row level security;
alter table public.schedule_adjustments enable row level security;
alter table public.tenants enable row level security;
alter table public.video_assignment_responses enable row level security;
alter table public.video_assignments enable row level security;
alter table public.workout_logs enable row level security;
alter table public.workout_sessions enable row level security;
alter table storage.objects enable row level security;
create policy "assign_client_read" on public.assignments for SELECT using ((client_id = ( SELECT current_client_id() AS current_client_id)));
create policy "assign_coach_all" on public.assignments for ALL using (((tenant_id = ( SELECT current_tenant_id() AS current_tenant_id)) AND (( SELECT current_app_role() AS current_app_role) = 'coach'::text))) with check (((tenant_id = ( SELECT current_tenant_id() AS current_tenant_id)) AND (( SELECT current_app_role() AS current_app_role) = 'coach'::text)));
create policy "brief_slides_coach_all" on public.brief_slides for ALL using (((tenant_id = current_tenant_id()) AND (current_app_role() = 'coach'::text))) with check (((tenant_id = current_tenant_id()) AND (current_app_role() = 'coach'::text)));
create policy "brief_slides_member_read" on public.brief_slides for SELECT using ((tenant_id = current_tenant_id()));
create policy "checkins_client_insert" on public.checkins for INSERT with check (((client_id = ( SELECT current_client_id() AS current_client_id)) AND (tenant_id = ( SELECT current_tenant_id() AS current_tenant_id))));
create policy "checkins_client_read" on public.checkins for SELECT using ((client_id = ( SELECT current_client_id() AS current_client_id)));
create policy "checkins_coach_rw" on public.checkins for ALL using (((tenant_id = ( SELECT current_tenant_id() AS current_tenant_id)) AND (( SELECT current_app_role() AS current_app_role) = 'coach'::text))) with check (((tenant_id = ( SELECT current_tenant_id() AS current_tenant_id)) AND (( SELECT current_app_role() AS current_app_role) = 'coach'::text)));
create policy "ccs_client_read" on public.client_checkin_schedule for SELECT using ((client_id = current_client_id()));
create policy "ccs_coach_all" on public.client_checkin_schedule for ALL using (((tenant_id = current_tenant_id()) AND (current_app_role() = 'coach'::text))) with check (((tenant_id = current_tenant_id()) AND (current_app_role() = 'coach'::text)));
create policy "client_documents_coach_all" on public.client_documents for ALL using (((tenant_id = current_tenant_id()) AND (current_app_role() = 'coach'::text))) with check (((tenant_id = current_tenant_id()) AND (current_app_role() = 'coach'::text)));
create policy "cmpso_client_read" on public.client_meal_plan_slot_options for SELECT using (((client_id = current_client_id()) AND (EXISTS ( SELECT 1
   FROM (client_meal_plans p
     JOIN client_meal_plan_slots s ON ((s.plan_id = p.id)))
  WHERE ((s.id = client_meal_plan_slot_options.slot_id) AND (p.status = 'assigned'::text))))));
create policy "cmpso_coach_all" on public.client_meal_plan_slot_options for ALL using (((tenant_id = current_tenant_id()) AND (current_app_role() = 'coach'::text))) with check (((tenant_id = current_tenant_id()) AND (current_app_role() = 'coach'::text)));
create policy "cmps_client_read" on public.client_meal_plan_slots for SELECT using (((client_id = current_client_id()) AND (EXISTS ( SELECT 1
   FROM client_meal_plans p
  WHERE ((p.id = client_meal_plan_slots.plan_id) AND (p.status = 'assigned'::text))))));
create policy "cmps_coach_all" on public.client_meal_plan_slots for ALL using (((tenant_id = current_tenant_id()) AND (current_app_role() = 'coach'::text))) with check (((tenant_id = current_tenant_id()) AND (current_app_role() = 'coach'::text)));
create policy "cmp_client_read" on public.client_meal_plans for SELECT using (((client_id = current_client_id()) AND (status = 'assigned'::text)));
create policy "cmp_coach_all" on public.client_meal_plans for ALL using (((tenant_id = current_tenant_id()) AND (current_app_role() = 'coach'::text))) with check (((tenant_id = current_tenant_id()) AND (current_app_role() = 'coach'::text)));
create policy "clients_coach_all" on public.clients for ALL using (((tenant_id = ( SELECT current_tenant_id() AS current_tenant_id)) AND (( SELECT current_app_role() AS current_app_role) = 'coach'::text))) with check (((tenant_id = ( SELECT current_tenant_id() AS current_tenant_id)) AND (( SELECT current_app_role() AS current_app_role) = 'coach'::text)));
create policy "clients_self_read" on public.clients for SELECT using ((client_user_id = auth.uid()));
create policy "clients_self_update" on public.clients for UPDATE using ((client_user_id = auth.uid())) with check ((client_user_id = auth.uid()));
create policy "coach_videos_coach_all" on public.coach_videos for ALL using (((tenant_id = current_tenant_id()) AND (current_app_role() = 'coach'::text))) with check (((tenant_id = current_tenant_id()) AND (current_app_role() = 'coach'::text)));
create policy "coach_videos_member_read" on public.coach_videos for SELECT using ((tenant_id = current_tenant_id()));
create policy "community_comments_client_insert" on public.community_comments for INSERT with check (((client_id = current_client_id()) AND (tenant_id = current_tenant_id()) AND (author_role = 'client'::sender_role)));
create policy "community_comments_coach_all" on public.community_comments for ALL using (((tenant_id = current_tenant_id()) AND (current_app_role() = 'coach'::text))) with check (((tenant_id = current_tenant_id()) AND (current_app_role() = 'coach'::text) AND (author_role = 'coach'::sender_role)));
create policy "community_comments_tenant_read" on public.community_comments for SELECT using ((tenant_id = current_tenant_id()));
create policy "community_posts_coach_all" on public.community_posts for ALL using (((tenant_id = current_tenant_id()) AND (current_app_role() = 'coach'::text))) with check (((tenant_id = current_tenant_id()) AND (current_app_role() = 'coach'::text)));
create policy "community_posts_tenant_read" on public.community_posts for SELECT using ((tenant_id = current_tenant_id()));
create policy "community_reactions_client_write" on public.community_reactions for ALL using (((client_id = current_client_id()) AND (tenant_id = current_tenant_id()))) with check (((client_id = current_client_id()) AND (tenant_id = current_tenant_id())));
create policy "community_reactions_coach_read" on public.community_reactions for SELECT using (((tenant_id = current_tenant_id()) AND (current_app_role() = 'coach'::text)));
create policy "community_reactions_tenant_read" on public.community_reactions for SELECT using ((tenant_id = current_tenant_id()));
create policy "ct_client_insert" on public.connector_tokens for INSERT with check (((kind = 'client'::text) AND (client_id = current_client_id()) AND (tenant_id = current_tenant_id()) AND ((scope = 'read'::text) OR ((scope = 'comms'::text) AND (NOT (EXISTS ( SELECT 1
   FROM tenant_config c
  WHERE ((c.tenant_id = current_tenant_id()) AND (c.mode = 'self_serve'::text)))))) OR ((scope = 'owner'::text) AND (EXISTS ( SELECT 1
   FROM tenant_config c
  WHERE ((c.tenant_id = current_tenant_id()) AND (c.mode = 'self_serve'::text))))))));
create policy "ct_client_read" on public.connector_tokens for SELECT using (((kind = 'client'::text) AND (client_id = current_client_id())));
create policy "ct_client_revoke" on public.connector_tokens for UPDATE using (((kind = 'client'::text) AND (client_id = current_client_id()))) with check (((kind = 'client'::text) AND (client_id = current_client_id())));
create policy "ct_coach_delete" on public.connector_tokens for DELETE using (((tenant_id = current_tenant_id()) AND (current_app_role() = 'coach'::text)));
create policy "ct_coach_insert" on public.connector_tokens for INSERT with check (((tenant_id = current_tenant_id()) AND (current_app_role() = 'coach'::text) AND (kind = 'coach'::text) AND (scope = ANY (ARRAY['read'::text, 'read_write'::text])) AND (created_by = auth.uid())));
create policy "ct_coach_select" on public.connector_tokens for SELECT using (((tenant_id = current_tenant_id()) AND (current_app_role() = 'coach'::text)));
create policy "ct_coach_update" on public.connector_tokens for UPDATE using (((tenant_id = current_tenant_id()) AND (current_app_role() = 'coach'::text))) with check (((tenant_id = current_tenant_id()) AND (current_app_role() = 'coach'::text)));
create policy "mal_client_all" on public.meal_adherence_logs for ALL using ((client_id = current_client_id())) with check (((client_id = current_client_id()) AND (tenant_id = current_tenant_id())));
create policy "mal_coach_read" on public.meal_adherence_logs for SELECT using (((tenant_id = current_tenant_id()) AND (current_app_role() = 'coach'::text)));
create policy "meal_plans_client_read" on public.meal_plans for SELECT using (((client_id = ( SELECT current_client_id() AS current_client_id)) AND (status = 'assigned'::text)));
create policy "meal_plans_coach_all" on public.meal_plans for ALL using (((tenant_id = ( SELECT current_tenant_id() AS current_tenant_id)) AND (( SELECT current_app_role() AS current_app_role) = 'coach'::text))) with check (((tenant_id = ( SELECT current_tenant_id() AS current_tenant_id)) AND (( SELECT current_app_role() AS current_app_role) = 'coach'::text)));
create policy "meals_client_own_insert" on public.meals for INSERT with check (((owner_client_id IS NOT NULL) AND (owner_client_id = current_client_id()) AND (tenant_id = current_tenant_id())));
create policy "meals_read" on public.meals for SELECT using (((status = 'published'::text) AND ((tenant_id IS NULL) OR (tenant_id = current_tenant_id())) AND ((owner_client_id IS NULL) OR (owner_client_id = current_client_id()) OR (current_app_role() = 'coach'::text))));
create policy "meals_tenant_coach_write" on public.meals for ALL using (((tenant_id IS NOT NULL) AND (tenant_id = current_tenant_id()) AND (current_app_role() = 'coach'::text))) with check (((tenant_id IS NOT NULL) AND (tenant_id = current_tenant_id()) AND (current_app_role() = 'coach'::text)));
create policy "msg_client_insert" on public.messages for INSERT with check (((client_id = ( SELECT current_client_id() AS current_client_id)) AND (tenant_id = ( SELECT current_tenant_id() AS current_tenant_id)) AND (sender_role = 'client'::sender_role)));
create policy "msg_client_read" on public.messages for SELECT using ((client_id = ( SELECT current_client_id() AS current_client_id)));
create policy "msg_coach_all" on public.messages for ALL using (((tenant_id = ( SELECT current_tenant_id() AS current_tenant_id)) AND (( SELECT current_app_role() AS current_app_role) = 'coach'::text))) with check (((tenant_id = ( SELECT current_tenant_id() AS current_tenant_id)) AND (( SELECT current_app_role() AS current_app_role) = 'coach'::text) AND (sender_role = 'coach'::sender_role)));
create policy "notif_client_insert_in_app" on public.notification_log for INSERT with check ((((channel)::text = 'in_app'::text) AND (client_id = current_client_id()) AND (tenant_id = current_tenant_id())));
create policy "notif_client_read" on public.notification_log for SELECT using ((client_id = current_client_id()));
create policy "notif_coach_insert_in_app" on public.notification_log for INSERT with check ((((channel)::text = 'in_app'::text) AND (tenant_id = current_tenant_id()) AND (current_app_role() = 'coach'::text)));
create policy "notif_coach_read" on public.notification_log for SELECT using (((tenant_id = current_tenant_id()) AND (current_app_role() = 'coach'::text)));
create policy "profiles_self_read" on public.profiles for SELECT using ((user_id = auth.uid()));
create policy "programs_client_read" on public.programs for SELECT using ((EXISTS ( SELECT 1
   FROM assignments a
  WHERE ((a.program_id = programs.id) AND (a.client_id = ( SELECT current_client_id() AS current_client_id))))));
create policy "programs_coach_all" on public.programs for ALL using (((tenant_id = ( SELECT current_tenant_id() AS current_tenant_id)) AND (( SELECT current_app_role() AS current_app_role) = 'coach'::text))) with check (((tenant_id = ( SELECT current_tenant_id() AS current_tenant_id)) AND (( SELECT current_app_role() AS current_app_role) = 'coach'::text)));
create policy "pp_client_insert" on public.progress_photos for INSERT with check (((client_id = current_client_id()) AND (tenant_id = current_tenant_id())));
create policy "pp_client_read" on public.progress_photos for SELECT using ((client_id = current_client_id()));
create policy "pp_coach_read" on public.progress_photos for SELECT using (((tenant_id = current_tenant_id()) AND (current_app_role() = 'coach'::text)));
create policy "pw_client_insert" on public.progress_weights for INSERT with check (((client_id = current_client_id()) AND (tenant_id = current_tenant_id())));
create policy "pw_client_read" on public.progress_weights for SELECT using ((client_id = current_client_id()));
create policy "pw_coach_read" on public.progress_weights for SELECT using (((tenant_id = current_tenant_id()) AND (current_app_role() = 'coach'::text)));
create policy "resources_client_read" on public.resources for SELECT using ((tenant_id = current_tenant_id()));
create policy "resources_coach_all" on public.resources for ALL using (((tenant_id = current_tenant_id()) AND (current_app_role() = 'coach'::text))) with check (((tenant_id = current_tenant_id()) AND (current_app_role() = 'coach'::text)));
create policy "schedule_adjustments_client_read" on public.schedule_adjustments for SELECT using ((client_id = current_client_id()));
create policy "schedule_adjustments_coach_read" on public.schedule_adjustments for SELECT using (((tenant_id = current_tenant_id()) AND (current_app_role() = 'coach'::text)));
create policy "tenants_coach_update" on public.tenants for UPDATE using (((id = current_tenant_id()) AND (current_app_role() = 'coach'::text)));
create policy "tenants_member_read" on public.tenants for SELECT using ((id = current_tenant_id()));
create policy "video_responses_client_insert" on public.video_assignment_responses for INSERT with check (((client_id = current_client_id()) AND (tenant_id = current_tenant_id()) AND (coach_seen = false) AND (EXISTS ( SELECT 1
   FROM video_assignments va
  WHERE ((va.id = video_assignment_responses.assignment_id) AND (va.client_id = current_client_id()) AND (va.tenant_id = current_tenant_id()))))));
create policy "video_responses_client_read" on public.video_assignment_responses for SELECT using ((client_id = current_client_id()));
create policy "video_responses_coach_all" on public.video_assignment_responses for ALL using (((tenant_id = current_tenant_id()) AND (current_app_role() = 'coach'::text))) with check (((tenant_id = current_tenant_id()) AND (current_app_role() = 'coach'::text)));
create policy "video_assignments_client_read" on public.video_assignments for SELECT using ((client_id = current_client_id()));
create policy "video_assignments_coach_all" on public.video_assignments for ALL using (((tenant_id = current_tenant_id()) AND (current_app_role() = 'coach'::text))) with check (((tenant_id = current_tenant_id()) AND (current_app_role() = 'coach'::text)));
create policy "logs_client_all" on public.workout_logs for ALL using ((client_id = ( SELECT current_client_id() AS current_client_id))) with check (((client_id = ( SELECT current_client_id() AS current_client_id)) AND (tenant_id = ( SELECT current_tenant_id() AS current_tenant_id))));
create policy "logs_coach_read" on public.workout_logs for SELECT using (((tenant_id = ( SELECT current_tenant_id() AS current_tenant_id)) AND (( SELECT current_app_role() AS current_app_role) = 'coach'::text)));
create policy "sess_client_all" on public.workout_sessions for ALL using ((client_id = ( SELECT current_client_id() AS current_client_id))) with check (((client_id = ( SELECT current_client_id() AS current_client_id)) AND (tenant_id = ( SELECT current_tenant_id() AS current_tenant_id))));
create policy "sess_coach_read" on public.workout_sessions for SELECT using (((tenant_id = ( SELECT current_tenant_id() AS current_tenant_id)) AND (( SELECT current_app_role() AS current_app_role) = 'coach'::text)));
create policy "brand_coach_update" on storage.objects for UPDATE using (((bucket_id = 'brand'::text) AND (current_app_role() = 'coach'::text) AND ((storage.foldername(name))[1] = (current_tenant_id())::text)));
create policy "brand_coach_write" on storage.objects for INSERT with check (((bucket_id = 'brand'::text) AND (current_app_role() = 'coach'::text) AND ((storage.foldername(name))[1] = (current_tenant_id())::text)));
create policy "client_documents_owner_read" on storage.objects for SELECT using (((bucket_id = 'client-documents'::text) AND ((((storage.foldername(name))[1] = (current_tenant_id())::text) AND ((storage.foldername(name))[2] = (current_client_id())::text)) OR ((current_app_role() = 'coach'::text) AND ((storage.foldername(name))[1] = (current_tenant_id())::text)))));
create policy "client_documents_owner_write" on storage.objects for INSERT with check (((bucket_id = 'client-documents'::text) AND (current_app_role() = 'coach'::text) AND ((storage.foldername(name))[1] = (current_tenant_id())::text)));
create policy "photos_owner_read" on storage.objects for SELECT using (((bucket_id = 'progress-photos'::text) AND ((((storage.foldername(name))[1] = (current_tenant_id())::text) AND ((storage.foldername(name))[2] = (current_client_id())::text)) OR ((current_app_role() = 'coach'::text) AND ((storage.foldername(name))[1] = (current_tenant_id())::text)))));
create policy "photos_owner_write" on storage.objects for INSERT with check (((bucket_id = 'progress-photos'::text) AND ((((storage.foldername(name))[1] = (current_tenant_id())::text) AND ((storage.foldername(name))[2] = (current_client_id())::text)) OR ((current_app_role() = 'coach'::text) AND ((storage.foldername(name))[1] = (current_tenant_id())::text)))));
create policy "res_coach_delete" on storage.objects for DELETE using (((bucket_id = 'resources'::text) AND (current_app_role() = 'coach'::text) AND ((storage.foldername(name))[1] = (current_tenant_id())::text)));
create policy "res_coach_update" on storage.objects for UPDATE using (((bucket_id = 'resources'::text) AND (current_app_role() = 'coach'::text) AND ((storage.foldername(name))[1] = (current_tenant_id())::text)));
create policy "res_coach_write" on storage.objects for INSERT with check (((bucket_id = 'resources'::text) AND (current_app_role() = 'coach'::text) AND ((storage.foldername(name))[1] = (current_tenant_id())::text)));
create policy "res_library_client_read" on storage.objects for SELECT using (((bucket_id = 'resources'::text) AND ((storage.foldername(name))[1] = (current_tenant_id())::text) AND ((storage.foldername(name))[2] = 'library'::text)));
create policy "res_owner_read" on storage.objects for SELECT using (((bucket_id = 'resources'::text) AND ((((storage.foldername(name))[1] = (current_tenant_id())::text) AND ((storage.foldername(name))[2] = (current_client_id())::text)) OR ((current_app_role() = 'coach'::text) AND ((storage.foldername(name))[1] = (current_tenant_id())::text)))));

-- Existing client identity/lifecycle write guard, copied from the inspected schema.
CREATE OR REPLACE FUNCTION public.clients_guard_self_update()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO 'public'
AS $function$
declare
  blocked text[] := '{}';
begin
  -- Trusted callers pass straight through.
  --   service_role            -> supabase edge functions
  --   postgres/supabase_admin -> DBA work, and the body of any SECURITY DEFINER
  --                              function owned by postgres (the claim path, and
  --                              intake_match_or_create_client which legitimately
  --                              writes client_type on conversion)
  if current_user not in ('authenticated', 'anon') then
    return new;
  end if;

  -- The coach owns every client record in their tenant; clients_coach_all already
  -- scopes which rows they may touch.
  if public.current_app_role() = 'coach' then
    return new;
  end if;

  -- Anything else is a client editing their own row. They may change only their
  -- own profile details and notification preferences. Collect every protected
  -- column they attempted to change so the error names all of them at once.

  -- Identity and tenancy
  if new.id                     is distinct from old.id                     then blocked := array_append(blocked, 'id'); end if;
  if new.tenant_id              is distinct from old.tenant_id              then blocked := array_append(blocked, 'tenant_id'); end if;
  if new.client_user_id         is distinct from old.client_user_id         then blocked := array_append(blocked, 'client_user_id'); end if;

  -- Coach-controlled lifecycle
  if new.status                 is distinct from old.status                 then blocked := array_append(blocked, 'status'); end if;
  if new.joined_at              is distinct from old.joined_at              then blocked := array_append(blocked, 'joined_at'); end if;
  if new.email                  is distinct from old.email                  then blocked := array_append(blocked, 'email'); end if;
  if new.invite_token           is distinct from old.invite_token           then blocked := array_append(blocked, 'invite_token'); end if;
  if new.invite_expires_at      is distinct from old.invite_expires_at      then blocked := array_append(blocked, 'invite_expires_at'); end if;

  -- Commercial — the actual escalation vector
  if new.coaching_tier          is distinct from old.coaching_tier          then blocked := array_append(blocked, 'coaching_tier'); end if;
  if new.subscription_status    is distinct from old.subscription_status    then blocked := array_append(blocked, 'subscription_status'); end if;
  if new.stripe_customer_id     is distinct from old.stripe_customer_id     then blocked := array_append(blocked, 'stripe_customer_id'); end if;
  if new.stripe_subscription_id is distinct from old.stripe_subscription_id then blocked := array_append(blocked, 'stripe_subscription_id'); end if;

  -- Attestations: a client must never stamp their own verification/consent record
  if new.phone_verified_at      is distinct from old.phone_verified_at      then blocked := array_append(blocked, 'phone_verified_at'); end if;
  if new.sms_consent_at         is distinct from old.sms_consent_at         then blocked := array_append(blocked, 'sms_consent_at'); end if;
  if new.sms_consent_version    is distinct from old.sms_consent_version    then blocked := array_append(blocked, 'sms_consent_version'); end if;

  -- NEW 2026-07-31 — Coaching classification.
  -- client_type drives meal assembly and loop
  -- tagging. show_date/show_name drive the Prep rail. All three are the coach's
  -- judgment about the client, not the client's about himself.
  if new.client_type            is distinct from old.client_type            then blocked := array_append(blocked, 'client_type'); end if;
  if new.show_date              is distinct from old.show_date              then blocked := array_append(blocked, 'show_date'); end if;
  if new.show_name              is distinct from old.show_name              then blocked := array_append(blocked, 'show_name'); end if;

  if array_length(blocked, 1) is not null then
    -- 42501 = insufficient_privilege; PostgREST surfaces this as HTTP 403.
    raise exception 'clients: column(s) % are coach-controlled and cannot be changed by a client',
      array_to_string(blocked, ', ')
      using errcode = '42501';
  end if;

  return new;
end;
$function$
;
create trigger trg_clients_guard_self_update before update on public.clients for each row execute function public.clients_guard_self_update();
