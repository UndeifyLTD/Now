-- DB-01 follow-up: remove Supabase's optional "auto-enable RLS" event trigger.
-- The dashboard creates `ensure_rls` and `public.rls_auto_enable()` when that box is ticked at
-- project creation (it was, on staging). It only acts on tables created in `public`, which NOW
-- never uses (DB-01 locks it), so it protects nothing here. It is a SECURITY DEFINER function
-- callable by anon and authenticated (security advisor lints 0028 and 0029), and it was
-- outside the migrations, so staging drifted from the repo. Every app table enables RLS in its
-- own migration. No-op where the trigger was never created.

begin;

drop event trigger if exists ensure_rls;
drop function if exists public.rls_auto_enable();

commit;
