# supabase

The core backend (system architecture §4.2): `migrations/` (schema, row rules, functions), `functions/` (Edge Functions, Deno), `tests/` (SQL tests, including the access-control suite with its "can see" twins) and `seed.sql`.

**Filled by:** FND-08 (`supabase init`, local Docker setup) and DB-01 onward. Not a pnpm workspace: Edge Functions run on Deno and get their own checks in BE-01. Never put real members' data in `seed.sql` (CONTRIBUTING §8).
