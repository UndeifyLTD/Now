# 0012: Beta sign-in codes through VerifyNow, until Undeify is registered

**Status:** Accepted by Isaac on 2026-10-17, after Tolu proposed it on 2026-10-16 with Claude. **It amends accepted decision 0009** (how the code is sent and checked) for the beta only. Phone sign-in itself, the tester list, the country allowlist and every rule in 0009 stay. Acceptance does not clear the conditions below: the flow cannot ship to testers until they pass.

## Decision
For the private beta, sign-in codes are sent and checked by **Message Central's VerifyNow** through two server functions of ours, `request-code` and `check-code`. Only after VerifyNow confirms a code does our server start a **normal Supabase session**, using Supabase's own admin sign-in link, never tokens we sign ourselves. When Undeify Ltd is registered and our own sender name is approved, we move to Supabase's built-in phone sign-in with the Send SMS hook, as 0009 planned (section "Way back").

## Context
- **We can't register a sender name.** Nigerian networks approve sender names, and the providers' route to DND numbers, only for CAC-registered companies. Undeify is not registered yet (decision 0004 assumes Undeify Ltd; Lingora legal list item 19). So 0009's plan (a Nigerian provider behind Supabase's Send SMS hook) is blocked. Research: [SMS provider research](../research/2026-10-15-sms-provider-research.md), sections 7 and 8.
- **VerifyNow works without a company.** Tolu's test, 2026-10-16: delivered on **MTN, Airtel, Glo and T2, including DND numbers**; about 5 seconds on Glo; sender **"IGCentral"**; fixed wording "[code] is your one-time password for user authentication from Message Central", whose brand name can be changed after topping up credit.
- **Why it can't use the Supabase hook:** VerifyNow makes and checks its own code. Supabase's phone sign-in also makes its own code. Message Central's product for sending our own text ("Message Now") is switched off on their old API ("Support for Old MessageNow/VerifyNow-WA is discontinued"). Tested 2026-10-16: VerifyNow accepts a `message` field but ignores it and sends its own template and code ([research](../research/2026-10-15-sms-provider-research.md), section 7).
- **Supabase has no "start a session for this user" call.** The supported way round it: the admin API makes a one-time sign-in token for a user (`generateLink`), and the server exchanges it at once for a session (`verifyOtp` with `token_hash`). The result is an ordinary Supabase session, with refresh tokens, sign-out and row-level security unchanged. **Unverified for our setup** (see the spike, condition 1).

## Options considered
- **VerifyNow with our own server functions and a Supabase admin sign-in token: chosen.** It works today on every network and on DND numbers, with no company. Supabase still owns sessions and all permission rules.
- **Wait for the company and use 0009 as written: rejected for now.** Registration plus sender approval is about 3–4 weeks or more and would hold up the build. It stays the way back.
- **Ask Message Central for a way to send our own code on their new platform: kept as a better path.** If it exists, we drop the custom functions and use the Send SMS hook (condition 9).
- **Signing our own login tokens: rejected.** No refresh tokens or revocation unless we rebuild them, and a leaked signing key would let anyone sign in as anyone.
- **A hidden password per member, signed in by the server: rejected.** It switches on password sign-in, a new target for guessing.
- **WhatsApp codes through Meta: rejected for now.** Meta probably needs a verified business for sign-in templates (unconfirmed), which needs company papers.
- **Email codes: rejected.** It reverses 0009 (a phone number costs more to fake), and needs a domain.

## How it works
**1. `request-code`** (Edge Function; no session needed)
- Checks Cloudflare Turnstile (a free bot check), then parses the number with libphonenumber and applies the country allowlist (FR-AUTH-14, E15).
- Applies the rate limits: per number, device, network and IP; a resend cooldown; the monthly SMS cap and the smaller foreign-number cap (NFR-SEC-21, NFR-COST-02).
- **Same answer for everyone:** it always replies at once with a random `attempt_id`, then sends in the background only if the number is on the tester list (EC-125, EC-80). A number not on the list gets an `attempt_id` that can never succeed. So no one can learn whether a number uses NOW.
- Calls VerifyNow send (`flowType=SMS`, `otpLength=6`, the longest code timeout VerifyNow allows, at least 5 minutes if possible), and stores a **sign-in attempt**:
  - our random `attempt_id`
  - the phone number under a keyed hash
  - VerifyNow's `verificationId`
  - the device's install ID
  - an expiry and a wrong-guess counter

  The `verificationId` never leaves our server.

**2. `check-code`** (Edge Function)
- Takes `attempt_id`, the code and the install ID. It refuses an attempt that is unknown, expired, used, from another device, or past **5 wrong guesses**, with one generic message for all of these.
- Calls VerifyNow's check. Only on `VERIFICATION_COMPLETED` does it **mark the attempt used in the same database step** (a single conditional update), so two simultaneous requests can't both succeed.
- Finds the member by phone. If there is none, it creates the Supabase user with the admin API, phone confirmed, plus an **internal sign-in address** (below). Profile creation still checks the invite code and age (FR-AUTH-16, EC-80).
- Makes a fresh one-time sign-in token for that user, exchanges it **on the server** for a session, and returns the session in the response body over HTTPS. The token itself never reaches the phone. The app stores the session as usual.
- Records a new-device sign-in for FR-AUTH-18.

**3. The internal sign-in address.** Supabase's admin sign-in token needs an email address on the user. Each member gets a random, made-up one on the reserved `.invalid` domain (for example `m-7f3k…@users.now.invalid`), which no mail server can receive. It is never shown, used for mail or treated as a contact address. Whether Supabase accepts `.invalid` is unverified (condition 1).

**4. Supabase settings.**
- Public sign-up, email sign-in and the built-in phone provider are **switched off**, so the only way in is `check-code`.
- The service key and Message Central credentials live only in Edge Function secrets.
- The Message Central token is generated on the server and refreshed before it expires.

## Rules that come with it
- **FR-AUTH-20 and NFR-SEC-25** (accepted by Isaac 2026-10-17) carry this flow. FR-AUTH-13 to 19, NFR-SEC-21 and NFR-SEC-22 stay in force; "SMS code" now means a VerifyNow code in the beta.
- **NOW-controlled logs** must never contain codes, `verificationId`s, sign-in tokens, sessions or full phone numbers. VerifyNow's API puts the code and the number in the web address, so its server logs may hold them. Before tester data, confirm provider location and retention in writing, ask Message Central to accept codes in the request body, and complete the provider and legal checks in condition 5.
- **New tests** (added to NFR-SEC-22):
  - a used code can't be used again
  - two simultaneous checks give one session at most
  - 5 wrong guesses lock the attempt
  - an attempt can't be finished on another device
  - a guessed `attempt_id` gets nowhere
  - testers and non-testers get answers of the same shape and timing
  - a sign-in token can't be exchanged twice
  - with public sign-up off, no other route creates an account
- **Data:** Message Central (VerifyNow) receives tester phone numbers. It is added to the data map and to legal items 12 and 24 before real tester data (0009 condition 6). Ask them for a data processing agreement under the NDPA 2023 and where they store data. The company appears to be India-based, so this is a cross-border transfer for the lawyer.
- **What testers see:**
  - Top up credit and change the brand from "Message Central" to **NOW** before the beta, so the text reads "… from NOW".
  - The tester pack says codes come from **"IGCentral"**, so testers don't take it for phishing.
- **Fallback:** a resend after the cooldown, then a founder-run support check (FR-AUTH-17, FR-AUTH-19). VerifyNow's WhatsApp channel on the new platform is to be checked; there is no voice channel.
- **Kill switch:** a server setting stops all code sending at once (the SMS cap, NFR-COST-02).
- **Supabase's limits per IP address** (SPK-10, 2026-10-16): `check-code` exchanges sign-in tokens from Supabase's own servers, so without forwarding every member counts as one IP, with about 30 sign-ins per 5 minutes in total. Switch on **IP address forwarding** (Authentication → Rate Limits) and send each member's IP, or raise that limit. Nigerian carriers' shared IPs are a second reason ([SPK-10 note](../research/2026-10-16-spk-10-supabase-checks.md)).

## Conditions before testers (spike, owner Tolu, reviewed by Isaac)
| # | Condition |
|---|---|
| 1 | In staging: create a phone-confirmed user with an `.invalid` internal address, make an admin sign-in token, exchange it on the server for a session, refresh that session, and sign it out, all with public sign-up and email sign-in switched off. If any step fails, this decision goes back to the founders. |
| 2 | VerifyNow's longest code timeout, and whether it can be set per request. |
| 3 | The brand name changed to NOW; a test message shows "… from NOW". |
| 4 | Delivery recorded for MTN, Airtel, Glo and T2, including DND numbers, and one number per allowlisted country (UK, US, Canada), against the founders' pass mark (NFR-REL-07). |
| 5 | Message Central's answers in writing: price per code for Nigeria, the UK, the US and Canada; data location and retention; a data processing agreement. |
| 6 | All tests in "Rules" pass in CI, and Isaac's security review signs off `request-code` and `check-code` (security gate, plan section 8). |
| 7 | Message Central and the internal sign-in address added to the data map; the tester pack updated. |
| 8 | The token refresh and the kill switch tested. |
| 9 | Ask Message Central whether their new platform can send our own code through the IGCentral sender. If yes, drop this flow for the Send SMS hook. |

## Way back (when Undeify Ltd is registered)
Register the sender name, switch on Supabase's phone provider with the Send SMS hook (0009), and retire `request-code` and `check-code`. Members already have a confirmed phone number on their Supabase user, so they keep their accounts and simply sign in with the new route. The internal sign-in addresses stay unused and harmless.

## Open
- The founders' delivery pass mark (0009 Open). Owner: Isaac, Tolu.
- Registering Undeify Ltd with CAC. Owner: Isaac, Tolu.

## Cost and risk
- **Cost:** VerifyNow is pay as you go, about ₦2–6 per code by their own estimate (unverified), and free credits cover the spike. Building it is about 2–3 days more than the hook, plus tests and a review.
- **Security:** custom code on the sign-in path. Kept small, reviewed and tested as listed. The session itself is Supabase's own (threat model T-12; NFR-SEC-21, NFR-SEC-22).
- **Lock-in:** low. Two functions, replaced by the hook later.
- **Dependence:** an unregistered sender shared with other businesses. If the networks filter "IGCentral", codes stop silently, so watch delivery and keep the support route (risk R-34).

## Revisit when
- Undeify Ltd is registered and a sender name is approved.
- Message Central offers sending our own code (condition 9).
- Delivery drops on any network, or condition 1 fails.
