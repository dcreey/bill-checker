# Sources and their terms

| Source | Used for | Terms | Fetched |
| --- | --- | --- | --- |
| CMS HCPCS quarterly update, October 2026 alpha-numeric file (`october-2026-alpha-numeric-hcpcs-file.zip`, https://www.cms.gov/medicare/coding-billing/healthcare-common-procedure-system/quarterly-update) | HCPCS Level II descriptions and termination dates in `codebook.json` (built by `tools/build_codebook.py`) | U.S. government work, public domain. No license click-through. Its record layout notes that Level I (CPT) is the AMA's and D codes are the ADA's (CDT), so all D codes are excluded. | 2026-12-22, once, cached in `data-raw/` (gitignored) |
| Medical Cost Map (https://medical-costs.usefulailab.org; code at github.com/dcreey/healthcare-map, MIT, same lab) | Price comparison (live in Online mode); the bundled snapshot `mcm-fixture.json` (`tools/fetch_price_fixture.py`) | Prices are facts that hospitals must publish (45 CFR 180). `hospital_label` dropped (may be AMA text). About 40 requests, 1 per second, cached | 2026-12-22 |
| ../healthcare-map `config/services.yaml` and `config/code_labels/*.yaml` (read only) | Our own plain-language CPT labels (220) | MIT, Useful AI Lab's own wording | 2026-12-22 |
| ../healthcare-map `config/rbcs.csv` (from data.cms.gov, Restructured BETOS Classification System) | "Type of service" for CPT and HCPCS codes | U.S. government work; a classification with no CPT descriptions | 2026-12-22 |
| ../healthcare-map `docs/data-licensing.md`, `pipeline/pack.py`, `web/app.js` (read only) | Licensing approach; pack format; FNV-1a and the Range-read method | MIT | 2026-12-22 |
| CMS, "Dispute a medical bill" (https://www.cms.gov/medical-bill-rights/help/dispute-a-bill) and the No Surprises pages | Good-faith-estimate dispute rules ($400, 120 days, $25), complaint routes | Public | 2026-12-22 |
| HHS, HIPAA right of access guidance (https://www.hhs.gov/hipaa/for-professionals/privacy/guidance/access) | Billing records are part of the designated record set | Public | 2026-12-22 (search summary; the eCFR text itself was blocked to automated reading) |
| Texas Health & Safety Code ch. 185 (https://statutes.capitol.texas.gov/Docs/HS/htm/HS.185.htm); Texas State Law Library guide; Texas Hospital Association FAQ | Itemized bill before collection | Public | 2026-12-22 |
| Florida Statutes §395.301 (http://www.leg.state.fl.us/statutes/…/0395.301.html) | Itemized statement within 7 days; 7-business-day responses; no "miscellaneous" | Public | 2026-12-22 |
| Illinois Fair Patient Billing Act (healthcarereportcard.illinois.gov; Illinois Legal Aid Online) | Itemized-bill right, limits before collection | Public | 2026-12-22 |
| North Carolina G.S. 131E-91 (ncleg.gov) | Free itemized bill on request | Public | 2026-12-22 |
| App Store listings: Billscope (id6759691854), BillDecoder (id6761127916), Bill Simplify / Bill Snap (id6751174119), BillProof (id6761761059), Barely Legible (id6761785810), Medical Bill Negotiator: IQ (id6757212060); Billscope privacy policy (billscope.pages.dev/privacy) | Competitor pricing and privacy | Read only, quoted briefly | 2026-12-22 |
| Experian, Becker's ASC, AARP, Wikipedia "Medical-bill advocacy", Mitchell audit (via search) | Common error types; why no error rate is quoted | Read only | 2026-12-22 |

The synthetic sample bills (`samples/`) are made up by `tools/make_samples.swift`. Allegheny Valley Hospital is real, and its name and address are used so the price comparison has real published prices to work against. Every page is watermarked "SAMPLE - NOT A REAL BILL", and the patient, account, amounts, insurer ("Keystone Mutual Health Plan") and other providers are invented.
