# SPK-10: Supabase checks

**Owner:** Tolu. **Status:** Done by Tolu with Claude, 2026-10-16, in the staging project (`now-staging`, free plan). Reviewer: Isaac. Answers task SPK-10 ([foundations and spikes](../implementation/plan.md)); feeds NFR-SEC-14, decision 0009 and proposed decision [0012](../decisions/0012-beta-sign-in-codes-through-verifynow.md).

## 1. Spend cap
- Exists **only on the Pro plan**. When on, Supabase blocks further use of a covered item (disk, egress, Edge Function calls, storage, Realtime) until the next billing month. When off, it bills the overage. It sets no per-item budgets and sends no alerts ([Supabase cost control](https://supabase.com/docs/guides/platform/cost-control)).
- Staging is on the free plan, so there is nothing to switch.
- **Production step (FND-08):** on the day production moves to Pro, set the organisation's **Billing → Cost Control → spend cap off**, as decision 0010 requires, and set usage alerts at 50% and 80% (NFR-COST-02).

## 2. What the Send SMS hook receives
- The user object (including `phone`) and `sms.otp`, the 6-digit code. An empty reply with status 200 counts as success ([Supabase Send SMS hook](https://supabase.com/docs/guides/auth/auth-hooks/send-sms-hook)).
- The hook's timeout and retries are **not documented**, which supports answering at once and sending in the background (system architecture §4.10).
- Under proposed decision 0012, Supabase sends no SMS at all, so the hook is not used in the beta.

## 3. Code expiry and limits (staging dashboard, 2026-10-16)
| Setting | Value seen | Where |
|---|---|---|
| SMS code expiry | **60 seconds** (default; can be changed) | Authentication → Providers → Phone |
| SMS code length | 6 digits | same |
| SMS messages sent | **150 per hour for the whole project** (the docs say 30) | Authentication → Rate Limits |
| Code and magic-link checks | **30 per 5 minutes per IP address** | same |
| Sign-ups and sign-ins | 30 per 5 minutes per IP address | same |
| Session refreshes | 30 per 5 minutes per IP address | same |
| Wrong guesses per code | **No limit per code**; only the per-IP limit above | docs |

**Findings:**
1. **No limit on wrong guesses per code.** Someone using many IP addresses could keep guessing one person's code until it expires. Decision 0012 closes this with 5 guesses per attempt. If Supabase's own phone sign-in is ever used (0009), add our own guess limit (NFR-SEC-14).
2. **60 seconds is short** for SMS on Nigerian networks. On Supabase's own route, set about 5 minutes. Under 0012, VerifyNow's timeout applies instead (0012 condition 2).
3. **Limits per IP address and shared IPs.** Nigerian carriers put many phones behind one shared IP address (carrier-grade NAT). The 30-per-5-minutes limits on session refreshes and sign-ins could then block real members on a busy network. Fine for 30–60 testers; raise the limits, or forward the real user IP, before the beta grows.
4. **Our server functions count as one IP.** Under 0012, `check-code` exchanges the sign-in token from Supabase's servers, so every member's sign-in counts against the **same IP**: about 30 sign-ins per 5 minutes in total. Fix: switch on **IP address forwarding** (Authentication → Rate Limits) and send the member's IP with each request, or raise the limit for that path. Recorded as a rule in 0012.
5. **"Test phone numbers and OTPs"** lets fixed codes work for listed numbers, which is useful for automated tests. **Never in production** (NFR-SEC-20). Check this list is empty in production at setup.

## 4. Counting successful sign-ins (EC-130)
- Under 0012: `check-code` counts each successful check itself (per country and number range).
- On Supabase's own route (0009): the "Custom Access Token" hook runs whenever Supabase issues a session and could count sign-ins by code. The details are to be confirmed if that route is used.

## 5. Not checked here
- The production project's settings: created later in FND-08.
- The hook's timeout: not documented, and not needed under 0012.
