# NOW privacy notice (private beta version)

**Owner:** Isaac. **Status:** Draft v1 by Junior, 2026-10-15, **for the lawyer** (legal item 16). Written for the private beta once hosting and vendors were chosen (decision 0008, accepted 2026-10-15). A full version is needed before public launch. [Square brackets] are placeholders. Built from the [data map](../engineering/data-model.md); if the two disagree, the data map is the source and this notice is fixed. **Change control:** Isaac, Tolu or Junior only ([document register](../document-register.md)).

The short [participant notice](../validation/tester-pack.md) (section 2) is what testers read first; this is the full notice it points to. Shown in the app under Settings, and linked before sign-up.

---

## Who we are
NOW is run by [Undeify Ltd, RC number to confirm], [registered address], Nigeria ("we"). We decide how your data is used, so we are its controller under the Nigeria Data Protection Act 2023 (NDPA). Contact us about your data at [support email, O3].

## What we collect, and why

| What | Why | Our legal reason (NDPA s.25) |
|---|---|---|
| Your phone number | To sign you in with a one-time code and keep your account safe. Never shown to anyone. | To provide the service you asked for (contract) |
| A recovery email, if you add one | To get you back into your account if you lose your number | Contract |
| Your profile: username, display name, photo, bio, home city or area (optional), time zone, interests, "18 or over" | To run your account | Contract |
| What you post: photos, words, verdicts, price per head, tags, who can see it | The service you asked for | Contract |
| Follows, lists, blocks, mutes, saves, "Been here", your private rankings | Social features, safety and your own record | Contract |
| Your internet (IP) address, device ID and when you rate | Only to catch fake and coordinated ratings. Stored in scrambled form (a keyed hash) and deleted after 90 days, longer only for an open investigation | Our legitimate interest in honest ratings |
| A device check when you ask for a sign-in code [if built: Google Play Integrity on Android, Apple App Attest on iPhone] | To stop people abusing sign-in codes (SMS fraud) | Legitimate interest |
| Whether a photo's own location matches the place: "matches", "far away" or "unknown", worked out on your phone | A quiet note for moderators; never blocks a post; no coordinates or time leave your phone | Contract |
| Reports you make or receive, and moderation decisions | Safety and fair decisions | Legitimate interest |
| Anonymous usage counts (which screens are used, never what you write or exact location) | To run the beta and improve NOW | Legitimate interest |
| Phone contacts, only if you choose to find friends | To match friends; matched in scrambled form and not kept | Consent (you can say no) |
| Questions you type into AI search | To turn them into search filters | Contract |

## Your location
We take location seriously because where people go can put them at risk.
- **We never track your live location** and never use location in the background. The app asks only "while using the app".
- Location is used for three things only:
  1. centring the map and showing places near you, rounded to about 100 metres on your phone, and not stored;
  2. suggesting places when you post (from your rounded location or the photo's own location, read on your phone), not stored;
  3. when you add a new place, one exact reading to place its pin. You confirm or move the pin. Only the pin is saved, as **the place's** location, never as where you were, and without a time.
- **Photos:** the hidden location and time data inside your photos is removed before they are stored.
- **Posts show the date, never the time,** and appear after a delay you choose, so a post doesn't reveal that you are somewhere right now.
- **Never pin a home.** A new place is visible only to you and your friends until our team checks it. If we reject it, we erase its pin, name and the link to you within 30 days.

## Who sees your data
- **Your posts:** the people you choose (Public, Friends, one of your lists, people you pick, or only you).
- **Your phone number and recovery email:** nobody else. The two founders can see them only for support, and every look is logged.
- **We never sell your data** and never share it with venues or advertisers.

## Services that process data for us
| Service | What it receives | Where |
|---|---|---|
| Supabase (database and sign-in) | Your account and everything you post | London, UK |
| Amazon Web Services (map, photos, shared place pages, backups) | Your IP address and the map area or page you view; stored photos; encrypted backups in a separate account [depends on open question E16] | Stored in London, UK; delivered through Amazon's servers worldwide |
| Message Central (VerifyNow; planned beta sign-in provider under decision 0012) | Your phone number and the one-time sign-in code | Data location, retention and processing agreement must be confirmed before tester data |
| Cloudflare (bot check) | Your IP address and browser details when you ask for a sign-in code | [to confirm] |
| [If built] Google Play Integrity / Apple App Attest | A check that the request comes from the real NOW app on a real phone; no phone number | US |
| Resend (only if you add a recovery email) | Your email address and a code | [to confirm] |
| Expo, then Google or Apple push services | A push token and a short message with no post content | US |
| Anthropic (AI search) | The question you type, without your identity; never posts | US; kept up to 30 days |
| TikTok (only when you share a TikTok link in) | The link, from our server, not your identity | [to confirm] |
| Sentry (crash reports) | Crash details with personal details removed | EU |
| GitHub | Encrypted backup copies pass through on the way to storage; never stored there | US |

Each has, or will have before testers join, a data processing agreement with us (legal item 24).

## Sending data outside Nigeria
Our main storage is in London, UK, and some services above are in the EU and US. [The lawyer sets the transfer basis under NDPA ss.41–43 and the GAID 2025, legal item 12.]

## How long we keep it
| Data | How long |
|---|---|
| Your account and posts | Until you delete them. Deleting your account hides it at once and erases it after 30 days, unless you sign back in |
| Deleted posts | Erased 30 days after you delete them |
| Abuse signals (IP, device ID, rating times) | 90 days rolling, scrambled |
| Reports and moderation decisions | 12 months after closing, longer if a legal matter is open |
| Security logs | 12 months |
| Anonymous usage counts | Beta records deleted 30 days after the beta ends; only weekly totals kept |
| Beta participant details (name, number, interview notes, the Google account email Android testers give us) | Deleted 30 days after the beta ends |
| Backups | Up to 35 days after the data is deleted [depends on open question E16] |

[The lawyer confirms these periods, legal items 10 and 19.]

## Your rights (NDPA ss.34–38)
You can ask to see your data, correct it, delete it, get a copy to take elsewhere, object to or restrict how we use it, and withdraw consent (for contacts) at any time. Most of this is in the app: edit your profile, download your data (Settings), delete your account (Settings). For anything else, write to [support email]. We reply within [the period the lawyer confirms]. You can also complain to the Nigeria Data Protection Commission.

## Age
NOW is for adults. You must be 18 or over. If we learn an account belongs to someone under 18, we close it and delete its data.

## Keeping data safe
Who sees what is enforced on our servers, not just in the app. Data is encrypted in transit and at rest; staff access is limited, needs multi-factor sign-in and is logged; we test access rules before every release. If a breach is likely to put you at risk, we tell the Commission within 72 hours and tell you without delay (NDPA s.40).

## Police and legal requests
We give out who is behind an account only on a Nigerian court order or a request our lawyer has checked, and we tell you unless the law forbids it (decision 0004).

## Changes
If we change this notice in a way that matters, we tell you in the app before it takes effect.

*Last updated: [date]. Version: beta 1.*
