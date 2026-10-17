# packages/shared

The shared package holds the service contract that several NOW packages must agree on:

- generated database types from Supabase
- validation helpers for places, posts, users, and follow rules
- central constants for pricing, tags, states, and API schemas

This is intentionally a small, dependency-light contract layer so the app, web, and future workers all read the same rules.

## Generated types

The project expects Supabase-generated types to be refreshed from the local database after migrations are applied:

```bash
pnpm --dir packages/shared gen-types
```

The command writes to `src/database.generated.ts`. CI verifies that this file is current after applying migrations.

## Validation

The package uses Zod for shared validation and schema enforcement. Values are designed to match the accepted NOW semantics in the architecture and product docs.

## Scope

This package intentionally does not own business logic or DB access. It is the shared vocabulary used by the rest of the codebase.
