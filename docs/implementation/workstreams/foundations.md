# Foundations (FND)

**Owner:** Isaac. **Status:** Draft v1 by Junior for Isaac, 2026-10-15. Tolu's tasks are proposed until he agrees. **Change control:** Isaac, Tolu or Junior on their instruction ([CONTRIBUTING](../../../CONTRIBUTING.md) §2).

Everything that has to exist before anyone writes feature code: the repository's shape, CI, the accounts and environments, secrets, and the protections around them. Most of it is Isaac's, because it is security work. How to read the table: [README](../README.md).

**Waits on:** nothing in this plan, except the domain (OPS-01) and the backups decision (OPS-16).
**Everything else waits on this file.** Nothing is deployed anywhere until FND-07 (CI) and FND-10 (AWS deploys) exist.

## 1. Repository and change control

| ID | Task | Owner | Reviewer | Depends on | Delivers | M | Size | Gate | Status |
|---|---|---|---|---|---|---|---|---|---|
| FND-01 | **Branch protection on `main`:** block force pushes and deletion; require a pull request and code-owner review for code; confirm Tolu's GitHub username (Steezy7) in `.github/CODEOWNERS`. **First check whether a GitHub ruleset can require pull requests for code paths only** while documents go straight to `main` (CONTRIBUTING §2); if it can't, Isaac and Tolu choose between pull requests for everything and a lighter rule for documents. **Done when:** a direct push of a code file to `main` is refused. | Isaac | Tolu | — | NFR-SEC-07 | M0 | S | — | ⬜ |
| FND-02 | **Shared GitHub account (SR-013):** the shared UndeifyIT login loses write access to this repo; both founders work from their own accounts with multi-factor sign-in. **Done when:** the repo's access list shows only the two personal accounts with write access. | Isaac | Tolu | — | NFR-SEC-07 | M0 | S | — | ⬜ |
| FND-03 | **Fix the stale change-control text:** CLAUDE.md line 7 and the headers of the 10 documents that still say every document change needs a pull request. **Waits for Tolu to agree to CONTRIBUTING §2** (Isaac's change: documents straight to `main`, code by pull request) and for FND-01's answer. | Isaac | Tolu | FND-01 | NFR-MAINT-03 | M0 | S | Docs | 🟡 |
| FND-04 | **Device and account policy** (document register trigger "before the build starts", risk R-16): own machine or Windows account, own Git identity, multi-factor sign-in, separate browser profile per founder. Junior drafts. | Isaac | Tolu | — | NFR-SEC-07 | M0 | S | Docs | ⬜ |
| FND-05 | **Secret-scan hook on Tolu's clone** (CONTRIBUTING §5) and a test commit with a fake key that the hook refuses. Isaac's clone already has it. **Done 2026-10-15:** hook installed; a test commit with a fake AWS key and a `.env` file was refused, nothing committed. | Tolu | Isaac | — | NFR-SEC-03 | M0 | S | — | ✅ |
| FND-06 | **Monorepo skeleton** (system architecture §12): `app/`, `supabase/`, `aws/img`, `aws/edge`, `aws/tiles`, `aws/infra`, `web/`, `packages/shared`, `scripts/`; one package manager with workspaces; shared TypeScript, lint and format settings; `.gitignore` covering every `.env` file. **Done when:** a fresh clone installs and lints with one command. | Isaac | Tolu | FND-01 | — | M0 | M | Code | ⬜ |
| FND-07 | **CI on every pull request** (system architecture §4.13): type checks, lint, unit tests, database tests against a local Supabase, secret scan, Dependabot and `npm audit` (critical findings block); actions pinned by commit hash; no `pull_request_target`; these checks required on `main`. Database-specific checks are added by DB-02 and DB-03. | Isaac | Tolu | FND-06 | NFR-SEC-03, NFR-SEC-08 | M0 | M | Code + Security | ⬜ |

## 2. Environments and accounts

| ID | Task | Owner | Reviewer | Depends on | Delivers | M | Size | Gate | Status |
|---|---|---|---|---|---|---|---|---|---|
| FND-08 | **Supabase environments:** local development in Docker; a free staging project in a separate organisation; the production project (Pro, London) is created only at go-live (OPS-17). Auth settings: 1-hour tokens, refresh-token rotation, sessions end after 30 days unused or 180 days (AD-21); spend cap off with usage alerts at 50% and 80% (decision 0010); multi-factor sign-in for both founders. | Isaac | Tolu | FND-12 | NFR-SEC-04, NFR-SEC-20, NFR-COST-02 | M0 | M | Code + Security | ⬜ |
| FND-09 | **AWS organisation** (review pass 4, RV4-03): development, staging and production accounts in one Organization with policies no account can override (CloudTrail always on, Block Public Access can't be turned off, can't leave, only `eu-west-2` and `us-east-1`); root logins locked with a hardware key; daily sign-in through IAM Identity Center; an email to both founders on any root sign-in or IAM change; AWS Budgets alerts at 50% and 80%. The backup account waits for OPS-16 (open question E16). | Isaac | Tolu | FND-12 | NFR-SEC-04, NFR-SEC-07, NFR-COST-02 | M0 | L | Code + Security | ⬜ |
| FND-10 | **AWS set up as code** in `aws/infra` (AWS CDK in TypeScript, one language with the rest, principle P3): GitHub OIDC deploy roles per environment, so no long-lived AWS key exists anywhere; production deploys only through the protected GitHub environment that needs the other founder's approval. | Isaac | Tolu | FND-07, FND-09 | NFR-SEC-03 | M0 | M | Code + Security | ⬜ |
| FND-11 | **Secrets in their stores** (system architecture §6.2): Supabase Vault and function secrets, AWS Parameter Store, CloudFront KeyValueStore, GitHub environment secrets, the password manager; a written key inventory (names only) and a rotation runbook; two active keys during any rotation. | Isaac | Tolu | FND-08, FND-10 | NFR-SEC-03 | M1 | M | Code + Security | ⬜ |
| FND-12 | **Vendor accounts** (system architecture §6.1): Expo, Sentry (free plan, Isaac signs in, Tolu gets alerts by email), Anthropic (plus a separate low-limit key for the CI check), Resend, Cloudflare (Access and Turnstile only), Supabase and AWS logins. Multi-factor sign-in with an app or hardware key on every one, no shared logins, recovery codes offline; one USD card with both founders as billing contacts (EC-69). | Isaac | Tolu | — | NFR-SEC-07 | M0 | M | — | ⬜ |
| FND-13 | **Domain and DNS** (EC-22): after OPS-01 buys the name, set up `img.`, `tiles.` (or a path), `account.`, `admin.` and the share root; certificates for CloudFront in `us-east-1`; SPF and DKIM for Resend; DNS for `admin.` routed so Cloudflare Access sits in front. | Isaac | Tolu | OPS-01, FND-09 | — | M1 | S | Code + Security | ⬜ |
| FND-14 | **Sentry projects** for the app, Edge Functions and Lambda functions, with the scrubbing defaults in system architecture §4.1 (no personal data, no session replay, no IP storage). | Isaac | Tolu | FND-12 | NFR-REL-04, NFR-MAINT-02 | M1 | S | Code + Security | ⬜ |
| FND-15 | **Shared package** `packages/shared`: database types generated from the schema (`supabase gen types`) in CI, shared validation (zod), constants (categories, price buckets, tags, timer choices). | Tolu | Isaac | FND-06, DB-01 | — | M1 | S | Code | ⬜ |
| FND-16 | **Environment configuration:** one settings file per environment, generated from the stores in FND-11; a CI check that no production value appears in development, test or staging settings. | Isaac | Tolu | FND-08, FND-11 | NFR-SEC-20 | M1 | S | Code + Security | ⬜ |

## 3. Notes
- **Production comes last.** Development and staging carry the build; production is created and deployed once, at go-live (OPS-17), with fresh keys.
- **Every console is production** (principle P11): a console change that isn't in code is written down in the pull request that needed it.
