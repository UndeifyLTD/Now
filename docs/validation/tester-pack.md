# NOW beta tester pack

**Owner:** Isaac. **Status:** Draft v1 by Junior, 2026-10-14; participant notice brought up to date with what the database stores (DB-13, DB-44, DB-59) by Junior for Tolu, 2026-10-29. The participant notice is a **draft for the lawyer** with [placeholders] that depend on the lawyer. Install instructions wait for the test builds (see the [document register](../document-register.md)). **Change control:** Isaac, Tolu or Junior only, via an approved pull request.

Everything a beta tester sees or is asked, in one place.

## 1. Invitation message (WhatsApp or email)
> Hi [name], we're building **NOW** (working name), an app for finding places in [area] through people you trust: real photos, what people actually paid, and whether it was worth it.
>
> We're running a private 4-week test with a few friend groups and would love you and your friends in it. It's free, you can stop any time, and we'll explain exactly what we collect before you join.
>
> Interested? Reply and we'll send the details.
>
> Isaac and Tolu, Undeify

## 2. Participant notice (draft for the lawyer)
**NOW private beta: what we collect and why**

Undeify Ltd runs this test of NOW. Please read this before you join.

- **What we collect:**
  - your name and phone number, to contact you during the test
  - your account details (username, profile, and your phone number, which is how you sign in during the beta; it is never shown to anyone)
  - what you post (photos, words, verdicts, prices)
  - your follows, saves and "Been here" taps
  - anonymous usage counts (for example, how often you open the app)
  - your interview answers, if you take part in one
  - on Android, the Google account email you give us, so we can add you to the test
  - your internet address and device ID, used only to catch fake ratings, and deleted after a set time
  - a scrambled code for the copy of the app on your phone, so we can check that each sign-in comes from a phone you've used before and let you "log out of all devices"
  - your recovery email, if you add one, stored encrypted; we use it only for account recovery, security alerts, and a sign-in code if you return after 90 days on a phone we don't know
  - the notifications we send you, kept for 90 days
- **Who else receives some data:** Amazon Web Services, which hosts our map, photos and shared place pages, sees your internet address and the map area or page you view; Cloudflare's bot check (Turnstile) sees your internet address and browser details when you ask for a sign-in code; Message Central's VerifyNow sends and checks beta sign-in codes using your phone number and the one-time code (decision 0012; data location, retention and processing agreement must be confirmed before tester data); Resend sends emails to your recovery email, only if you add one (checks, security alerts and return-after-90-days sign-in codes); Expo, then Google (on Android) or Apple (on iPhone), deliver our notifications to your phone, with a short message and no post content; TikTok receives a TikTok link you share into NOW, so we can read its caption; Sentry receives crash reports, with personal details removed; encrypted backup copies of our data are kept in Amazon Web Services and pass, still encrypted, through GitHub on the way [exact backup arrangement: open question E16]; Anthropic receives the questions you type into AI search, without your identity, and turns them into search filters; it never receives posts.
- **What we don't collect:**
  - your live location; the app uses your location only to centre the map, suggest places when you post, and place the pin when you add a new place, and never stores where you were
  - the hidden location data inside your photos, which the app removes
- **Why:** to run the test and find out whether NOW is useful.
- **Who sees it:**
  - your posts are seen by the people you choose (Public, Friends, your lists, people you pick, or only you)
  - your name and number are seen only by Isaac and Tolu
  - nothing is sold or shared with venues or advertisers
- **Where it's kept:** Supabase and Amazon Web Services, stored in London (UK); photos and pages are delivered through Amazon's servers worldwide [to be confirmed by our lawyer, legal item 12].
- **How long:**
  - test data (your name, number, Google email and interview notes) is deleted 30 days after the beta ends; we keep only totals with no names
  - if you move to the public app, it stays until you delete it
- **Your rights:** ask what we hold about you, ask us to correct or delete it, or leave the test at any time, by messaging [support contact].
- **Age:** you must be 18 or over.
- **Taking part:** it's voluntary and unpaid. You won't be paid to post or invite people, and venues never give testers anything through us. After the test we'll thank you personally, credit you as a founding tester, and give you first access when NOW launches.

By joining, you agree to this notice and the community rules below. The full [privacy notice](../legal/privacy-notice.md) and [terms](../legal/terms-of-service.md) give the details.

## 3. Community rules (also shown in the app)
1. **Be honest.** Post about places you've really been to, and what you really thought and paid.
2. **Critique the place, not people.** No insults, harassment, hate or threats. Don't name staff.
3. **Opinions, not accusations.** Say what happened to you. Don't call places "scams" or make health claims you can't back up.
4. **Respect people in your photos.** Only include people who agreed. Remove a photo if someone in it asks.
5. **No homes, no private addresses.** Never pin or reveal where someone lives.
6. **No fake or paid reviews.** Never post for a venue in exchange for money, food or favours, and never demand freebies for a good rating.
7. **No sexual content, nothing illegal.**
8. **One person, one account. Adults only.**

The team and founding posters also follow the no-freebies rule: they never post about a place that gave them anything free, and decline or pay if offered (T4, decision 0010; [seeding guide](../operations/seeding-guide.md) §2).

Breaking the rules gets content removed, then a pause, then a ban. Some things mean an immediate ban ([moderation playbook](../operations/moderation-playbook.md)).

## 4. Interview script (20–30 testers, before the beta)
**Opening (2 minutes):** "Thanks for doing this. There are no right answers. We want to understand how you really pick places today. We'll take notes without your name. You can stop any time."

**Questions:**
1. Tell me about the last time you and your friends decided where to go.
2. Where did the idea come from? Show me how you saved or shared it (ask them to open their phone: saved Reels, WhatsApp, Maps).
3. How many apps or chats did you use? What slowed it down?
4. Did you all actually go? If not, why not?
5. Have you ever been disappointed by a place someone hyped? What happened?
6. What has to be true before you trust a recommendation?
7. How do you know if a place fits your budget before you go?
8. Have you ever posted a review or recommendation anywhere? Why, or why not?

**Never ask:** "Would you use an app that…?" or "Do you like this idea?"

**Closing:** "Anything else about how you pick places that we should know?"

**Notes:** no names or numbers in the notes; store them in the private beta sheet only (founders only, deleted 30 days after the beta ends; T9).

## 5. Week-4 survey (short)
1. Did a post on NOW change where you went? (Yes / No / Not sure)
2. What would you miss if NOW disappeared tomorrow?
3. What stopped you from posting more?
4. Would you keep using NOW after the test? (Yes / Maybe / No)

## 6. Install instructions
Written when the test builds exist (Play internal testing and TestFlight). See the [document register](../document-register.md).
