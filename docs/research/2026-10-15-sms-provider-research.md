# SMS provider research for phone sign-in (desk research for SPK-03)

**Owner:** Tolu. **Status:** Desk research by Claude for Tolu, 2026-10-15. Nothing here is decided. It prepares the SMS provider spike (SPK-03, decision 0009 conditions 1 to 3); the live test waits for Supabase staging (FND-08). **Every price below is unverified until a provider confirms it in writing**, as condition 1 requires.

## 1. What we need
From decision 0009 and open question E3:
- Sign-in codes by SMS to Nigerian numbers on MTN, Airtel, Glo and T2 (the network called 9mobile until August 2025), **including numbers on the DND list** (DND means "do not disturb": a national opt-out from marketing texts).
- Codes to the allowlisted countries: the UK, the US and Canada (E15).
- Price per code for each country, the sender name, and where the provider stores data, all in writing.
- A fallback when SMS fails: WhatsApp or a voice call.
- It must work through Supabase's **Send SMS hook**: Supabase makes the 6-digit code and calls our function with the phone number and the code; our function calls the provider. The hook works with any provider, because we write the sending code ourselves. Supabase's own example is written for Twilio, so ours needs its own success check for whichever provider we choose. Supabase's docs don't state the hook's timeout, which is one more reason to answer at once and send in the background, as the architecture already plans.

## 2. How Nigerian SMS delivery works
- **Sender name (sender ID):** a name of up to 11 letters shown instead of a number. In Nigeria it is **approved by each network**, through the SMS provider, not by applying to the regulator directly. Twilio says unregistered names are sent "best effort", and numeric senders fail on MTN, Airtel and 9mobile.
- **DND numbers:** marketing routes can't reach them. Sign-in codes can, but only on a **transactional route** with a sender name approved for codes. Twilio warns that even codes can sometimes be blocked for DND numbers, and failures can be silent.
- **What approval needs (Africa's Talking's list):** a certificate of incorporation, a valid ID, a contact person form, and a signed letter on company letterhead from a director, addressed to each network. It takes **at least 2 weeks for all networks**.

**This is the longest wait in the spike.** It needs Undeify's company documents, so start it as soon as the provider is picked, before staging exists.

## 3. The providers

| | Africa's Talking | Termii | Twilio |
|---|---|---|---|
| Based in | Kenya, pan-African | Nigeria | US |
| Nigeria price per SMS | Published: MTN ₦5.80, Glo ₦5.50, T2 ₦5.64 on transactional routes, entry tier (Airtel not seen; page undated) | Not published; rate card from sales | $0.3868 per message segment (roughly ₦550–600 at about ₦1,500 to the dollar, nearly 100 times the Nigerian providers) |
| DND delivery | Yes, on its transactional route, once each network approves the sender name | Claimed by others, not seen on Termii's own pages | Codes "can occasionally fail or be blocked" for DND numbers |
| Sender name | Free to request; the code-sending route needs network approval, at least 2 weeks | To confirm | Must be registered first, 2–3 weeks |
| Fallback | Voice (its own product) | WhatsApp, and "auto failover" between channels ($0.0005 per failover); a WhatsApp Business account costs $50 a month on Termii | WhatsApp, voice |
| UK, US, Canada | To confirm | To confirm | Yes, Twilio's home ground |
| Where data is stored | Not found | Not stated; its policy says data may go "to service providers … in various jurisdictions" | US by default |
| Supabase | Named in Supabase's hook docs | Not named | The docs' worked example |

**WhatsApp as a fallback:** Meta charges sign-in (authentication) messages per **delivered** message. Meta lowered Nigeria's rates in February and April 2025, but the current Nigeria figure is only in Meta's rate card, which I couldn't read. Get it from the provider's quote.

## 4. Recommendation
1. **Test two Nigerian providers side by side: Africa's Talking first, Termii second.**
   - **Africa's Talking:** prices in naira on a public page, a documented route to DND numbers, free sender names, and Supabase mentions it.
   - **Termii:** Nigerian, with WhatsApp built in and switching between channels, but its prices are only available from sales.
   - **Pick the one that delivers best on all four networks,** DND numbers included. Expected cost is about ₦6–10 per code; for a beta of 30–60 testers, that's well under ₦5,000 in total.
2. **For UK, US and Canadian numbers,** first ask both Nigerian providers whether they deliver there and at what price. If either can't do it reliably, use **Twilio as a second route for foreign numbers only**. Decision 0009 already allows a second route, with its own data-map entry (condition 6).
3. **Fallback:** WhatsApp through the chosen provider if the price is reasonable, otherwise a voice call. Decide after the quotes (condition 3).
4. **Start the sender name now.** It's the longest wait. The founders must pick the name (section 6).

## 5. Questions to send each provider (get the answers in writing)
1. Price per sign-in SMS for each Nigerian network (MTN, Airtel, Glo, T2) on the transactional route that reaches DND numbers; and for the UK, the US and Canada.
2. What approval we need for a sender name used for sign-in codes, and how long each network takes.
3. Do you deliver to DND numbers on all four networks? What delivery rate do you see for one-time codes?
4. Where do you store and process phone numbers and message content (country and cloud provider)? How long do you keep them? Which sub-processors do you use?
5. Do you sign a data processing agreement under Nigeria's Data Protection Act 2023?
6. WhatsApp sign-in message price for Nigeria, and any monthly fees. Voice-call code price.
7. Do you report delivery status for each message (delivered, failed, filtered) through the API or a webhook?
8. Minimum top-up, billing currency, and whether unused credit expires.
9. Any rate limits on your side, and protection against SMS pumping (bots requesting codes to expensive numbers).

## 6. Decisions this needs from the founders
- **The sender name** (up to 11 letters). "NOW" is a working name (decision 0005), and some networks refuse very generic names. **Undeify** survives a rename and identifies the company. Founders' call.
- **The delivery pass mark** for the live test (0009 Open), for example: at least 95% of codes arrive within 30 seconds on each network, including DND numbers.

## 7. Update, 2026-10-16: we are not a registered company yet, and the Message Central test
**The constraint:** Undeify is not yet registered with CAC. Without a certificate of incorporation we cannot register our own sender name or get a provider's DND route. So Africa's Talking and Termii are blocked until the company exists (decision 0004 already assumes Undeify Ltd).

**What we tested:** Message Central (company), product **VerifyNow**, with a free account. Their old "Message Now" API, the one that sends our own text, is switched off ("Support for Old MessageNow/VerifyNow-WA is discontinued. Please move to our new platform"). VerifyNow by SMS still works.

**Result (Tolu, 2026-10-16):** delivered on **MTN, Airtel, Glo and T2, including DND numbers**. On Glo it arrived in about 5 seconds. The sender shown was **"IGCentral"** (their PDF says "U2 INFO"; the docs are out of date). The wording is fixed: "[code] is your one-time password for user authentication from Message Central"; the brand name can be changed after topping up credit.

**Can we send our own code? Tested 2026-10-16, no.** Four variants on `/verification/v3/send`: (A) VerifyNow with our own `message` text was accepted, but the phone received Message Central's usual template with their own code, so our text is ignored; (B) and (C), the old Message Now call with and without `senderId=IGCentral`, were refused ("Support for Old MessageNow/VerifyNow-WA is discontinued. Please move to our new platform"); (D) `flowType=SAUTH` was refused ("Invalid FlowType selected").

**The catch:** VerifyNow makes and checks its own code. Supabase's phone sign-in makes the code itself, so VerifyNow cannot sit behind our Send SMS hook. See section 8.

**Other Supabase built-in providers checked** (Twilio, Twilio Verify, MessageBird, Textlocal, Vonage): none is a good Nigerian route. All need our own registered sender name; Twilio costs about $0.39 a message; MessageBird (now Bird) has no published SMS pricing; Textlocal is UK- and India-focused.

## 8. Using VerifyNow as it is: what it would take
Supabase has no supported way to start a session for someone whose code was checked by another company. A VerifyNow sign-in would need our own server functions:
1. `request-code`: checks the tester list, country allowlist and rate limits, calls VerifyNow, and keeps the `verificationId` on the server, tied to the phone number.
2. `check-code`: calls VerifyNow's check with the code; only on success finds or creates the member and starts a Supabase session.
Step 2's "start a session" is the hard part: it means either signing our own login tokens or a server-side sign-in workaround. Both are custom code on the most sensitive path in the app, and lose Supabase's own code expiry, attempt limits and abuse protection, which we would rebuild. It changes decision 0009 and the system architecture, and needs Isaac's security review.

## 9. Sources
- Africa's Talking: [SMS rates](https://africastalking.com/sms/bulksms), [DND in Nigeria](https://help.africastalking.com/en/articles/2241664-does-africa-s-talking-support-sending-of-sms-to-dnd-numbers-in-nigeria), [sender names in Nigeria](https://help.africastalking.com/en/articles/2257657-how-do-i-get-a-sender-id-in-nigeria)
- Termii: [pricing](https://termii.com/pricing), [data protection policy](https://termii.com/data-protection)
- Twilio: [Nigeria SMS price](https://www.twilio.com/en-us/sms/pricing/ng), [Nigeria SMS guidelines](https://www.twilio.com/en-us/guidelines/ng/sms), [Verify pricing](https://www.twilio.com/en-us/verify/pricing)
- Meta: [WhatsApp Business pricing](https://developers.facebook.com/documentation/business-messaging/whatsapp/pricing)
- Supabase: [Send SMS hook](https://supabase.com/docs/guides/auth/auth-hooks/send-sms-hook)
- Market benchmarks (vendor blogs, not verified): [Message Central on Nigerian OTP pricing](https://www.messagecentral.com/blog/otp-sms-pricing-nigeria), [eSMS Africa price index](https://esmsafrica.io/sms-pricing), [Telerivet on Nigerian sender names and DND](https://www.telerivet.com/blog/nigeria-sms-sender-id-dnd-compliance)
- 9mobile became T2: [The Guardian Nigeria](https://guardian.ng/technology/telecoms/new-name-new-vibe-as-9mobile-rebrands-to-t2/)
