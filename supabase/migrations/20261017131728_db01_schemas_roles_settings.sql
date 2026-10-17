begin;

drop extension if exists pg_graphql;

create schema if not exists api authorization postgres;
create schema if not exists admin_api authorization postgres;
create schema if not exists app authorization postgres;
create schema if not exists private authorization postgres;
create schema if not exists analytics authorization postgres;
create schema if not exists extensions authorization postgres;

create extension if not exists postgis with schema extensions;
create extension if not exists pg_trgm with schema extensions;
create extension if not exists pgcrypto with schema extensions;

do $$
declare
	misplaced_extensions text;
begin
	select string_agg(e.extname || ' in ' || n.nspname, ', ')
		into misplaced_extensions
	from pg_extension e
	join pg_namespace n on n.oid = e.extnamespace
	where e.extname in ('postgis', 'pg_trgm', 'pgcrypto')
		and n.nspname <> 'extensions';

	if misplaced_extensions is not null then
		raise exception 'DB-01 requires PostGIS, pg_trgm and pgcrypto in extensions; found %', misplaced_extensions;
	end if;
end
$$;

revoke all on schema public from public, anon, authenticated, service_role;
revoke all on schema api, admin_api, app, private, analytics, extensions
	from public, anon, authenticated, service_role;

grant usage on schema api to anon, authenticated;
grant usage on schema admin_api to authenticated;
grant usage on schema extensions to anon, authenticated;

do $$
declare
	target_schema text;
begin
	for target_schema in
		select unnest(array['api','admin_api','app','private','analytics','extensions'])
	loop
		execute pg_catalog.format('revoke execute on all functions in schema %I from public', target_schema);
	end loop;
end
$$;

revoke execute on all functions in schema api, admin_api, app, private, analytics
	from anon, authenticated, service_role;
alter default privileges for role postgres
	revoke execute on functions from public, anon, authenticated, service_role;
alter default privileges for role postgres
	in schema public, api, admin_api, app, private, analytics, extensions
	revoke execute on functions from public, anon, authenticated, service_role;

commit;
