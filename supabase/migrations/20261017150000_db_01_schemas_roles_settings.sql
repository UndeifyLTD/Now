create schema if not exists api;
create schema if not exists admin_api;
create schema if not exists app;
create schema if not exists private;
create schema if not exists analytics;
create schema if not exists extensions;

create extension if not exists postgis with schema extensions;
create extension if not exists pg_trgm with schema extensions;
create extension if not exists pgcrypto with schema extensions;

revoke create on schema public from public, anon, authenticated;
revoke all on schema api, admin_api, app, private, analytics from public, anon, authenticated;
grant usage on schema api to anon, authenticated;
grant usage on schema admin_api to authenticated;
grant usage on schema extensions to anon, authenticated;

revoke all privileges on all tables in schema api, admin_api, app, private, analytics
  from public, anon, authenticated;
revoke all privileges on all sequences in schema api, admin_api, app, private, analytics
  from public, anon, authenticated;
revoke execute on all functions in schema api, admin_api, app, private, analytics
  from public, anon, authenticated;

alter default privileges for role postgres in schema api
  revoke all privileges on tables from public, anon, authenticated;
alter default privileges for role postgres in schema admin_api
  revoke all privileges on tables from public, anon, authenticated;
alter default privileges for role postgres in schema app
  revoke all privileges on tables from public, anon, authenticated;
alter default privileges for role postgres in schema private
  revoke all privileges on tables from public, anon, authenticated;
alter default privileges for role postgres in schema analytics
  revoke all privileges on tables from public, anon, authenticated;

alter default privileges for role postgres in schema api
  revoke all privileges on sequences from public, anon, authenticated;
alter default privileges for role postgres in schema admin_api
  revoke all privileges on sequences from public, anon, authenticated;
alter default privileges for role postgres in schema app
  revoke all privileges on sequences from public, anon, authenticated;
alter default privileges for role postgres in schema private
  revoke all privileges on sequences from public, anon, authenticated;
alter default privileges for role postgres in schema analytics
  revoke all privileges on sequences from public, anon, authenticated;

alter default privileges for role postgres in schema api
  revoke execute on functions from public, anon, authenticated;
alter default privileges for role postgres in schema admin_api
  revoke execute on functions from public, anon, authenticated;
alter default privileges for role postgres in schema app
  revoke execute on functions from public, anon, authenticated;
alter default privileges for role postgres in schema private
  revoke execute on functions from public, anon, authenticated;
alter default privileges for role postgres in schema analytics
  revoke execute on functions from public, anon, authenticated;
