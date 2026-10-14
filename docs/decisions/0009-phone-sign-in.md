# 0009: Phone number and SMS code sign-in for the beta

**Status:** Proposed by Tolu on 2026-10-15, with Junior. Waiting for Isaac to accept or challenge it. **It amends an accepted decision:** 0006 row 20 (E13, decided 2026-10-14: Google, Apple or email, phone optional). It also changes 0008 (proposed), which said no SMS in the beta. Nothing changes until Isaac accepts; until then 0006 row 20 stands.

## Decision
In the beta, a member signs up and logs in with a Nigerian phone number and a one-time code sent by SMS, and nothing else: no password, and no Google, Apple or email sign-in. **Exploring needs no account at all:** guests browse the map, places, public posts and public profiles, search, and open links friends send them (FR-AUTH-01). The app asks for a phone number only when someone tries an action that needs an account, such as saving, liking, commenting, following, posting or AI search, and then completes that action for them (FR-AUTH-02).

## Context
Tolu's reasoning: sign-up friction only reaches people who have already shown they want to take part, so one familiar step (phone and code, as Nigerian banks and fintech apps use) is better than a choice of methods. A verified phone number also costs more to fake than a free email address. Checked by Junior on 2026-10-14 and 2026-10-15:
- Supabase Auth supports phone sign-in, and its Send SMS hook lets us use a provider it doesn't support natively, such as a Nigerian one (Supabase docs). **Unverified:** a working Termii integration, Termii's current price, and its data location.
- Nigerian OTP texts cost about ₦6.50–10 each on DND-capable routes (vendor pages, 2025; **unverified for 2026**). About 1,000 sign-ups is about ₦10k; sessions are long-lived, so logins rarely need a new code.
- Apple requires Sign in with Apple only when an app offers third-party or social sign-in (App Store guideline 4.8, from Junior's knowledge; **check the current wording before submission**). Phone-only does not trigger it, so FR-AUTH-04 is not needed in the beta.
- Delivery is not guaranteed: networks filter OTP traffic, and DND numbers need the right route.

## Options considered
- **Phone and SMS code only, +234 numbers only in the beta: chosen.** Familiar, no password, one step, a real (not complete) brake on fake accounts, simpler on iPhone.
- **Google, Apple or email, phone optional (0006 row 20 today): replaced** for the beta. Free email accounts are a weak brake on fake accounts, and it needs Sign in with Apple.
- **Google, Apple or email, then a mandatory phone check: rejected.** Two steps instead of one, and it still carries SMS cost and risk.
- **Phone with numbers from any country: deferred.** Foreign numbers are the main route for SMS pumping; the beta is in Lagos.
- **Email, Google and Apple later:** only as alternative ways in, with safe account linking (FR-AUTH-06), never as extra mandatory steps.

## Rules that come with it
- **Guests first.** No account to explore or to open shared links (FR-AUTH-01, FR-PLC-10); the phone prompt appears only at an action that needs an account (FR-AUTH-02, FR-AUTH-13).
- **Sign-up flow** (FR-AUTH-16): the action that needs an account → a short explanation → "Continue with phone" → phone number (+234) → SMS code → confirm 18 or over (FR-AUTH-07) → accept the community rules (FR-AUTH-10) → username and display name (photo and bio optional) → the original action completes. Logging in later is phone and code only.
- **The phone number is private** (FR-AUTH-15): never shown to other members, guests or venues; disclosed only under NFR-PRIV-04.
- **Abuse limits** (NFR-SEC-21): +234 only in the beta (FR-AUTH-14); limits per number, device, network and IP; a resend cooldown; attempt limits and short code expiry; a monthly SMS spending cap with an alert (NFR-COST-02). Exact limits are set in the technical design. Sign-in never reveals whether a number has an account (NFR-SEC-12).
- **When a code doesn't arrive** (FR-AUTH-17): resend after the cooldown, then a fallback channel (WhatsApp or voice code; provider and price to check, E3), and a clear message. The person keeps browsing as a guest.
- **Account security** (FR-AUTH-18, FR-AUTH-19): a notice on every new-device sign-in; a fresh code before changing the phone number or deleting the account; lost or changed numbers recover through an optional verified recovery email or a founder-run, logged support check, never by the number's new holder alone. Recycled numbers are open question E14.
- **Testing** (NFR-SEC-22, NFR-REL-07): automated tests for guest access, protected actions, ownership and account enumeration; a delivery test on MTN, Airtel, Glo and 9mobile, including DND numbers, before the beta.
- **Anti-manipulation stays as it is.** A verified phone is a brake, not proof of a visit or of one person per account. New accounts still count half (FR-POST-12); one rating per place every 30 days (FR-POST-11); bursts are flagged in the private beta and held before public launch (FR-POST-13, FR-POST-17, T17, EC-78); verdicts show how many people they rest on (FR-MAP-12); no founder or team exemptions.

## Conditions (replace 0008 conditions 6 and 11 if accepted)
| # | Condition | Owner |
|---|---|---|
| 1 | SMS provider spike: Supabase Send SMS hook to the chosen provider works in staging; price per code, sender ID and data location confirmed in writing | Tolu |
| 2 | Delivery test on MTN, Airtel, Glo and 9mobile, including DND numbers; results recorded; the founders set the pass mark | Tolu |
| 3 | Fallback channel (WhatsApp or voice) chosen and priced | Tolu |
| 4 | Rate limits, cooldown, spending cap and alert in place and tested (NFR-SEC-21, NFR-COST-02) | Tolu |
| 5 | Recovery and number-change flows tested, including a simulated SIM swap (FR-AUTH-18, FR-AUTH-19) | Tolu |
| 6 | The SMS provider added to the data map and legal items 12 and 24 before real tester data | Isaac |

## What changes if accepted
- 0006 row 20 and step 7 (sign-up): phone and SMS code only in the beta.
- 0008: SMS provider replaces "no SMS in the beta"; Resend is needed only for optional recovery emails; conditions 6 and 11 replaced by the conditions above.
- SRS: FR-AUTH-03, 05 and 06 move to Later as alternative sign-in methods; FR-AUTH-04 applies only if Google sign-in is added; FR-AUTH-11 is replaced by FR-AUTH-19; FR-AUTH-13 to 19, NFR-SEC-21, NFR-SEC-22 and NFR-REL-07 become Accepted.
- Open questions E3 and E4 move into the beta.
- The system architecture draft (`docs/engineering/system-architecture.md`, Isaac's review passes) is updated to phone sign-in.

## Open
- E3: SMS provider, price per code, fallback channel. Owner: Tolu.
- E14: recycled phone numbers. Owner: Tolu.
- The delivery-test pass mark. Owner: Isaac, Tolu.

## Cost and risk
- About ₦6.50–10 per code (unverified for 2026), inside the planning budget; capped and alerted.
- SMS pumping (R-18, NFR-SEC-21), SIM-swap takeover (R-09), recycled numbers (E14), delivery failure (R-34).
- The provider receives phone numbers and codes: a new data recipient (data map, legal items 12 and 24).

## Revisit when
- The delivery test fails its pass mark.
- SMS costs or pumping attempts pass the monthly cap.
- Beta feedback shows people abandoning sign-up at the phone step.
- NOW opens to users outside Nigeria.
