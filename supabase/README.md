# supabase

The core backend (system architecture §4.2): `migrations/` (schema, row rules, functions), `functions/` (Edge Functions, Deno), `tests/` (SQL tests, including the access-control suite with its "can see" twins) and `seeds/dev.sql`, the development seed (DB-09): made-up members of every kind, places and posts in every audience and status. Seeding is off in `config.toml`, so `supabase start`, `db reset` and CI never load it; load it into your local database with `pnpm db:seed`. It refuses a database with any member it didn't make, and a second run does nothing.

**Filled by:** FND-08 (`supabase init`, local Docker setup) and DB-01 onward. Not a pnpm workspace: Edge Functions run on Deno and get their own checks in BE-01. Never put real members' data in a seed (CONTRIBUTING §8).
