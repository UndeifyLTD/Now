# NOW monthly cost model

**Owner:** Tolu. **Status:** Draft v1 by Junior, 2026-10-15. Started when the stack was chosen (decision 0008). Planning figures from the [system architecture](system-architecture.md) section 10 (public price lists checked 2026-10-14; the AWS row is Junior's estimate and not priced). **Not quotes:** every price is checked before paying (0008 "Open"). **Change control:** Isaac, Tolu or Junior only ([document register](../document-register.md)).

## 1. Monthly cost by stage (US dollars, before SMS)

| Item | Beta (about 60 testers) | Lagos launch (about 10,000 monthly users, assumed) | 100,000 monthly users (assumed) | Hard cap? |
|---|---|---|---|---|
| Supabase (Pro) | $25 | $30–75 | $110–250 | No: alerts at 50% and 80% (0010) |
| AWS (CloudFront flat-rate Free or Pro, Lambda, S3, backup account) | $0–15 | about $15–30 | about $50–250 | No: alerts only (0010, EC-121) |
| Anthropic (AI search, Haiku 5.5) | under $1 | $2–5 | $20–50 | **Yes**: monthly cap, $5 daily budget (0010) |
| Resend (recovery emails only) | $0 | $0 | $0–20 | No |
| Expo (builds) | $0 | $0–19 | $19–99 | No |
| Sentry | $0 (or $26 Team) | $26 | $26–80 | No |
| Uptime monitor, domain | about $1 | about $1 | about $1 | No |
| **Total** | **about $26–41** (or $52–67 with Sentry Team) | **about $75–155** | **about $225–750** | |

**Within the $50 planning budget** for the beta (0008), unless Sentry Team is chosen.

## 2. SMS sign-in codes (naira, separate because they are billed per code)

| | Beta | Lagos launch | 100,000 users |
|---|---|---|---|
| Codes a month (Junior's estimate) | under 500 | 3,000–6,000 | 30,000–60,000 |
| At ₦6.50–10 per +234 code | under ₦5,000 | ₦30,000–60,000 | ₦300,000–600,000 |

- Prices are 2025 vendor pages, unverified for 2026. The real price per country comes from the SMS provider spike (0009 condition 1).
- Foreign codes (UK, US, Canada; E15) cost more and have their own smaller monthly cap.
- **Hard cap:** yes, on all SMS spend, with codes for account deletion and number changes protected (0010, EC-129).
- Pumping fraud is the biggest SMS cost risk (threat T-12); the tester list keeps the beta safe (EC-125).

## 3. One-off and yearly
| Item | Cost |
|---|---|
| Google Play developer account (personal, beta) | $25 once (check the current fee, E11) |
| Apple developer program | $99 a year, only when TestFlight is affordable (E11) |
| Domain | about $10–20 a year |
| Lawyer (legal items before the beta) | [quote needed] |
| Seeding visits | ₦600,000–1,000,000 for about 40 visits (R-20; decision 0007) |

## 4. What moves the numbers
- **Photos** cost more than AI search: compression on the phone (NFR-PERF-03), small thumbnails and lazy loading keep AWS and Supabase down.
- **The naira:** every row in section 1 is billed in dollars (R-18). A 20% fall in the naira raises the naira cost of the beta stack by about the same.
- **Scrapers** can run up AWS and Supabase, which are never stopped automatically; the `edge` brake and the firewall are the guard (0010, incident runbook).
- **Cost per active member** is measured during the beta (NFR-COST-01) and replaces the assumed user counts above.

## 5. Open
- Price the AWS row properly (0008 condition 12's review pass).
- The SMS provider's real per-country prices (0009 spike).
- Supabase, Resend and store fees checked before paying.
- Revisit after week 2 of the beta with real usage.
