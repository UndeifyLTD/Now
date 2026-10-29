# Legal action list

Status: **Living list, started 2026-10-13.** Every legal and regulatory item raised for NOW, in one place: the checklist to take to the lawyer and the accountant. Drafted by Junior from the concept research (section 5), decisions 0002 and 0003, the test plan and Lingora's legal list. Not legal advice; nothing here has been checked by a lawyer yet.

**When:** **V** = before the private beta starts (day 1) · **L** = before the app launches to the public · **F** = when a later feature arrives (live location, ticketing, new cities).
**Who:** Lawyer, Accountant, Isaac, Tolu, Junior (research and drafting).
**Status:** Open, In progress, Done. Tick an item only with evidence (a document, a filing, a written answer).

Company-wide items (CAC registration, tax ID, VAT under the Nigeria Tax Act 2025) are already tracked in Lingora's legal list, items 19–20. NOW reuses the answers.

## 1. Before the private beta (V)

| # | Item | Who | Status |
|---|---|---|---|
| 1 | **Participant notice.** A short plain-language notice each participant agrees to before joining: what we collect (name, phone number, visits, verdicts, price bucket, interview notes), why, who sees it (the two founders only), where it is kept, abuse-detection signals (IP address, device ID; NFR-PRIV-09), the services that receive data (Amazon Web Services, Cloudflare's Turnstile bot check, the SMS provider, Anthropic, Resend, Expo push with Google and Apple's push services, TikTok, Sentry, GitHub for encrypted backups in transit, and Google Play Integrity and Apple App Attest if the proposed device check is built; data map), and that we contact them on WhatsApp. NDPA lawful basis: consent. | Junior draft, Isaac | Open |
| 2 | **Test data deletion date.** A fixed date after the test when the participant sheet, interview notes and exported chats are deleted; verdicts kept only without names. **Isaac, 2026-10-15: 30 days after the beta ends** (T9); the lawyer confirms. | Isaac | Decided; lawyer to confirm |
| 3 | **Defamation and honest verdicts.** The team's picks and round-ups name venues and say "mid" or "not worth it", even inside WhatsApp groups. What wording keeps us on the safe side of Nigerian defamation law (truth, fair comment)? The writing, evidence and complaint rules are now in decision 0004 (R3, R4, R7); the lawyer reviews them. Risk is real: the Chioma Okoli case (2023, Cybercrimes Act charge over a Facebook product review; trial ongoing). No "Hype check" (killed in 0003). | Lawyer | Open |
| 4 | **Photos in venues.** Can the team photograph inside a venue without asking? Keep strangers' faces out of seed photos, or blur them. | Isaac | Open |
| 5 | **Under-18s.** Confirm the test is adults only (open question T5). Anyone under 18 is a child under the NDPA, and processing their data needs a parent's consent (s.31). | Isaac | Open |

## 2. Questions for the lawyer (before launch, L)

| # | Question | Status |
|---|---|---|
| 6 | **Advertising claims.** (0005 keeps the tagline internal; the draft public line is "Venues can pay to be seen. They can't pay to be liked.") Is "the influencer that doesn't lie" usable in public ads and store listings, or does it count as disparaging or comparative advertising under the ARCON code or the FCCPA? What evidence substantiates "honest", "real visitors" or "no fake reviews"? | Open |
| 7 | **Data protection impact assessment (DPIA).** Confirm one is required (we assume friends' visits and place activity count as systematic monitoring; NDPA s.28) and review Junior's draft. | Draft v1 by Junior (2026-10-15): [dpia.md](dpia.md); waiting for the lawyer |
| 8 | **Minimum age for the app.** 18+ only, or 13+ with parental consent for 13–17 (NDPA s.31)? Campus users may be under 18 (0002). Sets the age gate. | Open |
| 9 | **Phone contacts.** If friends are found from contacts (open question P4), what is the lawful basis for processing non-users' numbers, and is hashing on the phone enough? | Open |
| 10 | **People in user photos.** Visitor photos will show strangers. What do we owe them: blurring, takedown on request, a rule in the terms? | Open |
| 11 | **User content terms.** Who owns users' photos and verdicts, the licence we need to show them, our right to remove them, copyright takedowns, and the vendor right-of-reply terms (0002). | Open |
| 12 | **Hosting and transfers.** If we host outside Nigeria, which transfer basis applies (NDPA s.41–43, GAID 2025)? Hosting: Supabase London (decision 0008, accepted with conditions 2026-10-15; provisional until this item is answered); also covers data sent to Amazon Web Services (map, photos, public pages and backups, stored in London; CloudFront serves viewers from edge sites worldwide, so viewers' IP addresses are processed outside the UK; Isaac's change to 0008 on 2026-10-15), Anthropic and Resend, and to the SMS provider (decision 0009, accepted 2026-10-15), including any second route for allowlisted foreign numbers. **V: needed before real tester data (0008 condition 3).** | Open |
| 13 | **ARCON and in-app promotion.** Does a Promoted card or featured slot in the app need ARCON pre-exposure approval? If so, is it the advertiser's duty or ours? | Open |
| 14 | **Consumer protection (FCCPA).** Labelling paid promotion, our duties on fake or bought ratings, and rules for vendor offers shown in the app. | Open |
| 15 | **NDPC registration.** Which tier applies and when (guidance: over 200 data subjects in six months), and whether we need a data protection officer. | Open |
| 32 | **NITDA code of practice for online platforms** (in force since 2022): does it apply to NOW, what are the final takedown deadlines after an authorised agency's notice (one tracker says 48 hours, the 2022 draft said 24), and what else it requires of a small platform (complaint mechanism, disclosure of users' identity)? Feeds 0004 R9. | Open |
| 33 | **Police and agency requests for a user's identity.** Our policy (0004 R1): only a Nigerian court order or a request the lawyer has checked, and we tell the user unless the law forbids it. Is that lawful, and what do we do when police arrive without an order? | Open |
| 35 | **Illegal images: preservation and reporting.** Where a suspected child sexual abuse image is reported, who in Nigeria we report it to, how long we keep it in the locked quarantine bucket and how (system architecture EC-48). Needed before the beta, because the invite-only beta runs on reports (Isaac, 2026-10-15). | Open |
| 34 | **Are we the publisher of user ratings?** Users give anonymous taps and photos; the public sees totals (0004 R1, R2). Does that make NOW liable for each rating, and what protection does a platform have in Nigeria for what its users post? | Open |
| 36 | **How long do we keep the staff audit log, and what does a legal hold look like?** DB-07 deletes staff audit rows (staff ID, action, target IDs, a short reason) after 12 months, the data map's proposed period for security logs. Some of those rows record actions taken for a legal matter or a government request (for example a founder's identity lookup, which the data map keeps 3 years as a legal request). Is 12 months right, and must rows tied to an open legal matter be kept longer? If so, the purge needs a legal-hold exemption before the first rows reach 12 months (2027-10). | Open |

## 3. Documents to write (L)

| # | Item | Who | Status |
|---|---|---|---|
| 16 | Privacy notice: plain language, including retention periods (NDPA s.27) and the location safety rules (0002 section 5). | Junior draft, lawyer review | Draft v1 by Junior (2026-10-15): [privacy-notice.md](privacy-notice.md); waiting for the lawyer |
| 17 | Terms of service, including the user content rules (item 11) and community rules for verdicts. | Junior draft, lawyer review | Draft v1 by Junior (2026-10-15): [terms-of-service.md](terms-of-service.md); waiting for the lawyer |
| 18 | Vendor terms: payment buys visibility, never the verdict (0002); one reply per verdict; "visitor insights" only as aggregate counts that can't identify a person; VAT on invoices (with the accountant). | Junior draft, lawyer, accountant | Open |
| 19 | Data map: every field, why we keep it, who receives it, where it is stored. Drives the Google Play data-safety form and Apple's privacy labels. | Junior, Tolu | Open |
| 20 | DPIA (item 7). | Junior draft, lawyer review | Draft v1 by Junior (2026-10-15): [dpia.md](dpia.md); waiting for the lawyer |
| 21 | Breach runbook: NDPC within 72 hours, ngCERT under the Cybercrimes Act, affected users. | Junior, Tolu | Open |
| 22 | Rights requests procedure: access, correction, deletion, account deletion inside the app (required by Apple and Google). | Junior, Tolu | Open |

## 4. Vendor and platform items (L)

| # | Item | Who | Status |
|---|---|---|---|
| 23 | Overture Maps licences (CDLA-Permissive-2.0 for Meta-sourced records, Apache 2.0 for Foursquare-sourced), and OpenStreetMap's Open Database Licence for the base map ("© OpenStreetMap contributors" shown on the map; system architecture RV4-04): attribution shown in the app; licence re-checked on each data release. Attribution text exists in `data/NOTICE.md`. | Tolu | In progress |
| 24 | Data processing agreements, processing locations and deletion terms for every vendor: hosting, SMS codes, maps, analytics, crash reporting, image storage. Named so far (0008, with Isaac's change of 2026-10-15): Supabase, Amazon Web Services, Anthropic, Resend, and Cloudflare (Access for the admin console and the Turnstile bot check only); plus the SMS provider (decision 0009, accepted 2026-10-15); from the system architecture (section 7.4): Expo push with Google FCM and Apple APNs, TikTok, Sentry and GitHub (backup workflow); proposed: Google Play Integrity and Apple App Attest for the device check on sign-in code requests (system architecture EC-127). Includes whether IP addresses sent to map and page hosts are personal data under the NDPA. **V: needed before real tester data (0008 condition 3).** | Tolu | Open |
| 25 | App store rules for user-generated content: reporting, blocking and moderation must exist before launch (Google Play UGC policy, Apple guideline 1.2). | Tolu | Open |
| 26 | Instagram and TikTok terms for handling pasted links: store only the link and allowed metadata, never download or republish media (0002 section 6). **V: share-in is in the beta (FR-SHR-02); TikTok's official lookup only, nothing fetched for Instagram (0008).** | Tolu | Open |
| 27 | WhatsApp: links only, no AI-first bot on the WhatsApp Business API (banned by Meta since 15 Jan 2026, no Nigeria exemption). | Tolu | Open |
| 28 | Name search and trademark for the real name; "NOW" is a working name for the test (decision 0005). | Isaac | Open |

## 5. Later features (F)

| # | Item | Status |
|---|---|---|
| 29 | Any live or near-live location feature: a new DPIA and lawyer review first. 0002 rules it out today. | Open |
| 30 | Ticketing or bookings: consumer law, refunds, payments, and whether we become the seller. | Open |
| 31 | New cities: check state-level rules and redo the zone safety review. | Open |
