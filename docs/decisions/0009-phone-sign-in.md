> **Amended by [0012](0012-beta-sign-in-codes-through-verifynow.md) (accepted by Isaac, 2026-10-17):** for the beta, codes are sent and checked by VerifyNow until Undeify Ltd is registered, and a founder-run support check replaces a WhatsApp or voice fallback. Other 0009 rules remain in force.

# 0009: Phone number and SMS code sign-in for the beta

**Status:** Accepted with conditions. Proposed by Tolu on 2026-10-15, with Junior; accepted by Isaac on 2026-10-15 with one change: foreign numbers from a short allowlist of countries are accepted alongside +234, not +234 only (see "Isaac's change"). The beta route and conditions were amended by 0012 on 2026-10-17; conditions marked superseded are historical. All remaining conditions here and all active 0012 conditions must pass before phone sign-in ships to testers. **It amends an accepted decision:** 0006 row 20 (E13, decided 2026-10-14: Google, Apple or email, phone optional). It also changed 0008, which said no SMS in the beta; folded into 0008 when Isaac accepted it on 2026-10-15.

## Decision
In the beta, a member signs up and logs in with a phone number and a one-time code sent by SMS, and nothing else: no password, and no Google, Apple or email sign-in. The number is Nigerian (+234, preset) or from a country on the founders' allowlist. **Exploring needs no account at all:** guests browse the map, places, public posts and public profiles, search, and open links friends send them (FR-AUTH-01). The app asks for a phone number only when someone tries an action that needs an account, such as saving, liking, commenting, following, posting or AI search, and then completes that action for them (FR-AUTH-02).

## Isaac's change (2026-10-15)
Some Nigerians use a foreign phone number, so the beta does not accept +234 only.
- **An allowlist of countries.** The beta accepts +234 plus a short list of countries where Nigerians commonly hold numbers. Both founders pick the list before the beta (open question E15); it lives in server settings, so a country can be added or removed without an app update.
- **Why an allowlist and not every country:** SMS pumping (bots requesting codes to expensive foreign numbers to run up our bill, threat model T-12) relies on international routes. Allowing only the countries we serve is the standard defence.
- **Tighter limits for foreign numbers** and their own small monthly cap inside the SMS cap. When the foreign cap is reached, codes to foreign numbers pause and +234 sign-ups carry on.
- **A number from a country not on the list** gets a clear message; the person keeps browsing as a guest.
- **The SMS provider must deliver to every allowlisted country**, at a confirmed price per country (condition 1). A Nigerian provider may not cover this; a second route for foreign numbers is allowed if it is recorded in the data map.

## Context
Tolu's reasoning: sign-up friction only reaches people who have already shown they want to take part, so one familiar step (phone and code, as Nigerian banks and fintech apps use) is better than a choice of methods. A verified phone number also costs more to fake than a free email address. Checked by Junior on 2026-10-14 and 2026-10-15:
- Supabase Auth supports phone sign-in, and its Send SMS hook lets us use a provider it doesn't support natively, such as a Nigerian one (Supabase docs). **Unverified:** a working Termii integration, Termii's current price, its data location, and whether it delivers to foreign numbers.
- Nigerian OTP texts cost about ₦6.50–10 each on DND-capable routes (vendor pages, 2025; **unverified for 2026**). About 1,000 sign-ups is about ₦10k; sessions are long-lived, so logins rarely need a new code. Codes to foreign numbers usually cost more; prices per country are unverified.
- Apple requires Sign in with Apple only when an app offers third-party or social sign-in (App Store guideline 4.8, from Junior's knowledge; **check the current wording before submission**). Phone-only does not trigger it, so FR-AUTH-04 is not needed in the beta.
- Delivery is not guaranteed: networks filter OTP traffic, and DND numbers need the right route.

## Options considered
- **Phone and SMS code only, +234 plus an allowlist of countries in the beta: chosen** (Tolu's proposal with Isaac's change). Familiar, no password, one step, a real (not complete) brake on fake accounts, simpler on iPhone, and open to Nigerians who use a foreign number.
- **+234 numbers only: replaced** by Isaac. Some Nigerians hold foreign numbers.
- **Numbers from any country: rejected** for the beta. Foreign numbers are the main route for SMS pumping; any country, minus a provider's blocklist, was also rejected for the same reason.
- **Google, Apple or email, phone optional (0006 row 20): replaced** for the beta. Free email accounts are a weak brake on fake accounts, and it needs Sign in with Apple.
- **Google, Apple or email, then a mandatory phone check: rejected.** Two steps instead of one, and it still carries SMS cost and risk.
- **Email, Google and Apple later:** only as alternative ways in, with safe account linking (FR-AUTH-06), never as extra mandatory steps.

## Rules that come with it
- **Guests first.** No account to explore or to open shared links (FR-AUTH-01, FR-PLC-10); the phone prompt appears only at an action that needs an account (FR-AUTH-02, FR-AUTH-13).
- **Sign-up flow** (FR-AUTH-16): the action that needs an account → a short explanation → "Continue with phone" → phone number (+234 preset; allowlisted countries accepted) → SMS code → confirm 18 or over (FR-AUTH-07) → accept the community rules (FR-AUTH-10) → username and display name (photo and bio optional) → the original action completes. Logging in later is phone and code only.
- **The phone number is private** (FR-AUTH-15): never shown to other members, guests or venues; disclosed only under NFR-PRIV-04.
- **Abuse limits** (NFR-SEC-21): +234 and allowlisted countries only (FR-AUTH-14); limits per number, device, network and IP; tighter limits and a separate small cap for foreign numbers; a resend cooldown; attempt limits and short code expiry; a monthly SMS spending cap with an alert (NFR-COST-02). Exact limits are set in the technical design. Sign-in never reveals whether a number has an account (NFR-SEC-12).
- **When a code doesn't arrive** (FR-AUTH-17; amended by 0012): resend after the cooldown, then a founder-run support check and a clear message. The person keeps browsing as a guest. The earlier WhatsApp-or-voice proposal is superseded; 0012 says there is no voice channel.
- **Account security** (FR-AUTH-18, FR-AUTH-19): a notice on every new-device sign-in; a fresh code before changing the phone number or deleting the account; lost or changed numbers recover through an optional verified recovery email or a founder-run, logged support check, never by the number's new holder alone. Recycled numbers are open question E14.
- **Testing** (NFR-SEC-22, NFR-REL-07): automated tests for guest access, protected actions, ownership, account enumeration and refusal of numbers from countries not on the list; a delivery test on MTN, Airtel, Glo and 9mobile, including DND numbers, and on at least one number from each allowlisted country, before the beta.
- **Anti-manipulation stays as it is.** A verified phone is a brake, not proof of a visit or of one person per account. New accounts still count half (FR-POST-12); one rating per place every 30 days (FR-POST-11); bursts are flagged in the private beta and held before public launch (FR-POST-13, FR-POST-17, T17, EC-78); verdicts show how many people they rest on (FR-MAP-12); no founder or team exemptions.

## Conditions (replace 0008 conditions 6 and 11)
| # | Condition | Owner |
|---|---|---|
| 1 | Superseded for the beta by decision 0012's VerifyNow conditions; the Send SMS hook is the route after Undeify Ltd is registered. | Tolu |
| 2 | Delivery test on MTN, Airtel, Glo and 9mobile, including DND numbers, and on at least one number from each allowlisted country; results recorded; the founders set the pass mark | Tolu |
| 3 | Superseded for the beta by decision 0012: after a resend, the fallback is a founder-run support check; no voice channel is available. | Tolu |
| 4 | Rate limits, cooldown, spending cap, the separate foreign-number cap and alerts in place and tested (NFR-SEC-21, NFR-COST-02) | Tolu |
| 5 | Recovery and number-change flows tested, including a simulated SIM swap (FR-AUTH-18, FR-AUTH-19) | Tolu |
| 6 | The SMS provider and any second route for foreign numbers are added to the data map and legal items 12 and 24 before real tester data (superseded by 0012's specific VerifyNow and internal-address condition 7 for the beta) | Isaac |
| 7 | The country allowlist set by both founders before the beta (E15) | Isaac, Tolu |

## What changes
- 0006 row 20 and step 7 (sign-up): phone and SMS code only in the beta, +234 plus allowlisted countries.
- 0008: an SMS provider replaces "no SMS in the beta"; Resend is needed only for optional recovery emails; conditions 6 and 11 are replaced by the conditions above. Folded into 0008 when Isaac accepted it on 2026-10-15.
- SRS: FR-AUTH-03, 05 and 06 move to Later as alternative sign-in methods; FR-AUTH-04 applies only if Google sign-in is added; FR-AUTH-11 is dropped, replaced by FR-AUTH-19; FR-AUTH-14 reworded for the allowlist; FR-AUTH-13 to 19, NFR-SEC-21, NFR-SEC-22 and NFR-REL-07 are Accepted.
- Open questions E3 and E4 move into the beta; E15 (the allowlist) added.
- The system architecture draft (`docs/engineering/system-architecture.md`, Isaac's review passes) is updated to phone sign-in.

## Open
- E3: SMS provider price and route requirements, amended for the beta by 0012; VerifyNow is selected, while its remaining pre-tester conditions are open. Owner: Tolu.
- E14: recycled phone numbers. Owner: Tolu.
- E15: which countries are on the allowlist. **Answered 2026-10-15 by both founders:** +234, the UK, and the US and Canada (matched by country, not the +1 prefix); others added later only when a real tester needs one (open questions E15). Owner: Isaac, Tolu.
- The delivery-test pass mark. Owner: Isaac, Tolu.

## Cost and risk
- About ₦6.50–10 per code to +234 numbers (unverified for 2026), more to foreign numbers; inside the planning budget; capped and alerted, with a separate cap for foreign numbers.
- SMS pumping (R-18, NFR-SEC-21), SIM-swap takeover (R-09), recycled numbers (E14), delivery failure (R-34).
- The provider receives phone numbers and codes: a new data recipient (data map, legal items 12 and 24).

## Revisit when
- The delivery test fails its pass mark.
- SMS costs or pumping attempts pass the monthly cap, or the foreign-number cap is hit by abuse.
- Beta feedback shows people abandoning sign-up at the phone step.
- NOW opens to users outside Nigeria.
