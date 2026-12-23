# Research

Done 2026-12-22 for the proof of concept. Sources and their terms are in SOURCES.md. Nothing here is legal advice.

## 1. What patients get: the documents

| Document | Who sends it | What's on it | What Bill Checker does with it |
| --- | --- | --- | --- |
| **Summary statement** | Hospital or practice | A few lines by department ("Emergency room services $3,940"), the total, payments, balance. No codes. | Flags that it can't be checked, writes the itemized-bill request, still checks the totals math. |
| **Itemized statement (hospital)** | Hospital, usually on request | The patient-facing print of the **UB-04 / CMS-1450** claim: date, **revenue code** (4 digits, the department), **CPT/HCPCS** code with modifiers, description, units, unit charge, line total; then the total, insurance payments, contractual adjustments, balance. The header often has the **type of bill** (0131 = hospital outpatient, 0111 = inpatient). | Full line-by-line checks plus the price comparison. |
| **Professional bill** | Doctors, ER physician groups, anesthesia, radiology, labs | The patient print of the **CMS-1500** claim: date, CPT/HCPCS, modifiers, units, charge. No revenue codes. Often from a different company than the hospital, which surprises people. | Same checks. A price comparison only if the provider's prices are in Medical Cost Map (usually not: those are hospital prices). |
| **Explanation of benefits (EOB)** | The insurer. "This is not a bill." | Per service: billed, allowed (the contracted amount), plan paid, deductible, copay, coinsurance, not covered, what you owe. Network status. | EOB math (allowed − plan paid = your share), asked for more than cost sharing, the No Surprises Act when out-of-network, and a cross-check: a bill asking for more than the EOB says you owe. |

Layout varies a lot between vendors (Epic, Cerner/Oracle and Meditech each print differently), so the parser works on the content of each row, not on fixed columns: a date, a 0xxx revenue code, a CPT/HCPCS-shaped code, trailing money amounts, and a quantity just before them that the math must confirm.

## 2. Common billing errors and how advocates spot them

Reported error rates vary wildly and come mostly from interested parties: "up to 80%" or "9 in 10" from advocacy firms, 35% in Mitchell's workers'-comp audit. Don't publish a rate. What advocates check, and what the app does:

| Problem | How it's spotted | In the app |
| --- | --- | --- |
| **Duplicate charge** | Same code, date, units and price twice | `duplicate`: likely problem; same code on the same day with a different amount or units is worth asking |
| **Math errors** | Units × price ≠ line total; lines ≠ total; total − payments − adjustments ≠ balance | `unitMath`, `totalMismatch`, `balanceMath` |
| **Unbundling** | A panel plus its own component tests (CMP + glucose; CBC + hemoglobin); global ECG + tracing | `possibleUnbundling` (starter list, see docs/code-licensing.md for why not NCCI) |
| **Upcoding** | Level-5 ED visit for a simple visit; brand-name drug for a generic | `highestLevelVisit`, info only: the app can't see the chart |
| **Too many units** | Several venipunctures in one day; drug units that don't match the dose | `repeatedUnits` for blood draws; HCPCS dose unit shown on drug lines so people can compare it with what they got |
| **Vague charges** | "Misc supplies", "sundry" | `askWhatThisIs`. Florida bans "miscellaneous" on itemized bills |
| **Convenience items** | TV, admission kits (revenue code 099x) | `convenienceItem` |
| **Services not received; canceled tests; wrong dates; charges after discharge; room charged on the discharge day; meds brought from home** | Only the patient (or the chart) knows | Not automatable. The line list explains each line in plain words so the patient can spot these. Listed in REPORT.md for the advocate |
| **Out-of-network surprise bills** | Network status on the EOB, ER or in-network facility | `surpriseBill` with the No Surprises Act explanation |
| **Balance billing beyond cost sharing** | EOB "you owe" > deductible + copay + coinsurance | `eobBalanceBilling`, `billAboveEOB` |
| **Price above the hospital's own posted price** | Compare with the hospital's price-transparency file | `aboveListPrice` (Medical Cost Map) |
| **Not charged the cash price when self-pay** | Compare with the posted discounted cash price | `cashPriceLower` |
| **Retired codes** | A code CMS ended before the date of service | `terminatedCode` (HCPCS termination dates from the CMS file) |

## 3. Patients' rights the app relies on

- **No Surprises Act (from 2022).** For emergency care, and for out-of-network providers at in-network facilities, patients owe only in-network cost sharing unless they signed a valid notice-and-consent form (which is never valid for emergency care). Complaints go to cms.gov/nosurprises; the No Surprises Help Desk is 1-800-985-3059. An insured patient whose plan denied a claim appeals through the plan. Not having met your deductible isn't a violation (CMS).
- **Good-faith estimates (uninsured or self-pay).** For care scheduled at least 3 business days ahead, providers must give an estimate. If the bill is **$400 or more** above the estimate for a provider, the patient can start **patient-provider dispute resolution** within **120 calendar days** of the first bill. The fee is **$25**, deducted from what you owe if you win. The provider can't send the bill to collections or charge late fees during the dispute. (CMS "Dispute a medical bill", read 2026-12-22.)
- **Access to billing records.** The HIPAA Privacy Rule's right of access (45 CFR 164.524) covers the designated record set, which **includes billing records** (HHS guidance). The rule's deadline is 30 days with one 30-day extension. eCFR blocked automated reading during research, so the letter says "generally… within 30 days"; check this against the current text.
- **State itemized-bill laws** (only the ones checked against the statute or an official summary are in the letter):
  - **Texas**, Health & Safety Code ch. 185 (SB 490, 2023): no collection without first sending an itemized bill. The hospital association reads it narrowly.
  - **Florida** §395.301: itemized statement within 7 days of a request; billing questions answered within 7 business days; records within 10 business days; no "miscellaneous" categories; drugs listed by name.
  - **Illinois** Fair Patient Billing Act (210 ILCS 88): notice of the right to an itemized bill, and limits on collection before the patient can review it.
  - **North Carolina** G.S. 131E-91: a free itemized bill on request.
  - Others (California, Colorado, Maryland, New York, Minnesota…) have medical-debt or billing laws that weren't verified in time, so the app makes no claims about them. NCSL tracks them.
- **Hospital price transparency** (45 CFR 180): hospitals must publish gross charges, cash prices and negotiated rates. That's what makes the "above its own published price" check possible.

## 4. The existing apps (App Store listings and policies, read 2026-12-22)

| App | Price | Where the bill goes | Notes |
| --- | --- | --- | --- |
| **Billscope** | Free scans; Pro $7.99/mo or $59.99/yr for dispute and appeal letters and export | The App Store says bills stay on the device, but its privacy policy says images go to **Anthropic's Claude API** (kept up to 30 days). TelemetryDeck analytics and Sentry. | The marketing and the policy disagree |
| **BillDecoder** (BillDecoder, Inc.) | $9.99 per bill; other purchases $14.99 and $144.99 | "Upload your bill"; the listing doesn't say where it's processed. Collects health data, photos, name and email. Crash data "used for advertising or marketing" | Claims HIPAA compliance |
| **Bill Simplify / "Bill Snap: Scan & Dispute"** | $4.99/week, $9.99/mo, $99.99/yr, 3-day trial | Not stated | Also a cash-serial-number scanner |
| **BillProof** ("MedBill AI", Thorsen Digital) | $9.99 per analysis; $14.99/mo, $99.99/yr (a release note says "now free") | Upload; "advanced AI" | Collects coarse location and email |
| **Barely Legible** (Firestorm Interactive) | 3 free scans/mo; $1.99 per scan, $7.99/mo, $59.99/yr | Says bills are sent to a third-party AI provider; explanations stored in their encrypted database | English and Spanish; also utility and mortgage bills |
| **Medical Bill Negotiator: IQ** (Format Partners LLC) | In-app purchases, price not shown | Unknown | Appears to have left the App Store (an app tracker shows it last seen June 2026) |

**The gap Bill Checker fills.** Every one of them charges for the letters, and every one that says where bills go sends them to a server or an AI provider. None compares charges with the hospital's own published prices. Bill Checker is free and open source, reads the bill on the phone with Apple's Vision, never uploads it, and compares against Medical Cost Map.

## 5. On-device reading

- **VisionKit's document camera** (`VNDocumentCameraViewController`) finds the page, straightens it and corrects perspective on the phone.
- **Vision** `VNRecognizeTextRequest`, accurate, language correction **off** (it "corrects" codes into words), en-US and es-US. Each observation's quadrilateral gives a baseline slope. The app takes the median slope to straighten rows on tilted photos before grouping fragments into rows.
- **PDFKit** reads digital PDFs' own text, with positions, exactly. A scanned PDF with no text layer is rendered at 3× and read with Vision.
- Vision on iOS 26.5 and on macOS split the same photo differently. One sample row lost its quantity column on iOS only, which exposed a parser bug, now fixed and tested. Hence the tests run on both (`swift test` on macOS, `tools/test-ios.sh` on the simulator).
