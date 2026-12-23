# Bill Checker: overnight proof of concept report (2026-12-22)

## Summary

A working iPhone app. It reads a bill or EOB from the camera, a photo or a PDF **on the device**. It finds the line items, explains each line in words that may legally be shown, and flags problems. Where Medical Cost Map has the hospital, it compares each charge with that hospital's own published prices. It writes an itemized-bill request and a dispute letter in English or Spanish. The app builds, all 47 unit tests pass on macOS (`swift test`) and on the iOS 26.5 and (2026-12-23) 27.0 simulators (`tools/test-ios.sh`), last run after the final code change, and it produces the expected results on every synthetic sample, including tilted, blurred "phone photos". It isn't ready for real users until a billing advocate and a lawyer review the parts listed below.

## What works (verified)

- **Reading.** Vision OCR (accurate, language correction off, rows straightened by the text's median slope) and PDFKit text for digital PDFs, falling back to OCR for scanned PDFs. VisionKit's document camera is used for live scans; it can't be exercised on a simulator. Tested on 9 sample files: 4 PDFs, 3 clean renders, 2 photos.
- **Parsing.** Dates, revenue codes, CPT/HCPCS codes with modifiers (`99213-25`, `73630 RT`), units (checked against the math, so "LEVEL 5" isn't read as 5 units), unit price, line totals; totals, insurance payments, adjustments, balance; header facts (provider ZIP, account, statement date, service dates, type of bill → inpatient/outpatient, network status, emergency, self-pay); EOB columns mapped from the header row. OCR quirks handled: `S` read for `$`, split decimals, Cyrillic look-alike letters, pipes.
- **Checks.** Duplicates, same code twice on a day, units × price, lines vs total, balance math, panels plus their own components, two ED levels in a day, blood draws per day, level-5 ED (info), vague and convenience charges, retired HCPCS codes, summary bill → ask for the itemized one, good-faith estimate ≥ $400 over, out-of-network/No Surprises Act, EOB math, EOB balance billing, bill asking for more than the EOB says (when both are scanned).
- **Prices.** Medical Cost Map read exactly as its web app does (manifest → FNV-1a bucket → one Range request). The live client was tested against the live site (`BILLCHECKER_LIVE=1`). Hospital auto-match, or a user pick from a searchable list. The setting-aware, per-unit comparison is described in docs/price-comparison.md. On the ER sample it flags exactly one line: the $4,250 level-5 ER visit, against the hospital's published ceiling of $3,311. That's correct.
- **Explanations.** HCPCS from CMS (8,770 codes), CPT by our own labels (220), else CMS RBCS type of service (about 17,000), else code-set section; revenue-code groups in our words. Dental codes excluded.
- **Letters.** Itemized-bill request (HIPAA access to billing records plus TX/FL/IL/NC notes) and a dispute letter listing each flagged line, the amount at stake, No Surprises Act and good-faith-estimate paragraphs when they apply, and a request to hold collections. Each amount in question is counted once even when two findings point at the same line. For an EOB the letter is addressed to the provider named on it, not the insurer. Editable, shared through the share sheet. The app never sends anything.
- **Spanish** for every check, letter and screen (machine-quality, needs review).

Results on the samples (all from `SampleBillTests` / the simulator):

| Sample | Read as | Flags |
| --- | --- | --- |
| `er-itemized` (PDF, PNG, photo) | hospital itemized, 13 lines, Allegheny Valley Hospital matched | duplicate CBC, J1100 10 × $6.12 ≠ $65.20, CMP + glucose, ER visit above the published price ($939 over), vague supplies, level-5 info. Amount possibly wrong: **$986.50** |
| `clinic-professional` (PDF, PNG) | doctor's bill, 5 lines | none (false-positive check) |
| `eob-out-of-network` (PDF, PNG, photo) | EOB, 2 lines | out-of-network emergency (NSA), EOB math, $840 above cost sharing |
| `summary-selfpay` (PDF) | summary, no codes | balance $100 off, ask for the itemized bill, ≥ $400 over the estimate (when one is entered) |

Screenshots: `docs/screenshots/` (home, results, line detail, letter, EOB, Spanish, summary bill).

## What doesn't work or wasn't tested

- **Real bills.** Every test is on synthetic bills that I designed, so the parser is tuned to layouts it has seen. Real Epic, Cerner and Meditech statements, multi-page bills, bills with columns in another order, and handwritten notes will break things. That's the first job for the next round: collect anonymized real layouts (the site's "Share a billing mistake" form).
- **The photo EOB loses cells on OCR**: a coinsurance figure on one line, and on iOS 27 a not-covered figure and two header words too. "You owe" is always taken from the row's rightmost value, so it stays right, but the other columns are mapped by order, not by position. Mapping by x-position would fix it.
- **Prices for most hospitals need Online mode.** The bundled snapshot covers ZIP3 150 and 18 codes. Professional bills (doctors) usually have no Medical Cost Map prices, because those are hospital prices.
- **No Medicare benchmark for CPT lines.** The CMS rate files with CPT content (OPPS Addendum B, the Clinical Lab Fee Schedule, Physician Fee Schedule files) and the NCCI edits are downloadable only after accepting the AMA's click-through, which a public app can't use. Not yet checked: whether data.cms.gov's "Medicare Physician & Other Practitioners – by Geography and Service" (average Medicare payment per HCPCS/CPT code, open download) can be used with its description column dropped. If it can, doctors' bills, which Medical Cost Map can't price, would get a benchmark. The unbundling list is a short starter.
- **The document camera** wasn't run (no camera in the simulator). Photo and PDF import were.
- **`xcodebuild test` can't run on this machine.** CoreSimulator is older than Xcode 27.3 expects, and the fix (`xcodebuild -runFirstLaunch`) needs admin. I worked around it with CoreSimulator's own simctl and `tools/test-ios.sh`. The CI files use the standard commands; they were written but not run (not published).
- **EOB letters label the claim number "Account number"** and call the EOB's processed date the bill's date. The user should replace both with the provider's own bill details; this needs a separate EOB letter wording.
- **Bills aren't saved** between launches (deliberate for now). No accessibility audit beyond standard SwiftUI. App Store assets so far: icon, privacy manifest, TestFlight script (2026-12-23); no listing or screenshots in App Store Connect yet.

## What a medical billing advocate must check

1. **The checks and their wording.** Is each flag something an advocate would actually raise? Is the severity right? Is anything phrased as an accusation? Particularly: "Highest level of emergency visit" (info only), "Several blood draws in one day", "Vague charge", "Personal convenience item".
2. **The unbundling starter list** (`BillChecks.bundles` in `Checks.swift`): CMP/BMP vs single analytes, lipid and liver panels, CBC vs components, ECG global vs tracing/interpretation, urinalysis, hydration vs infusion. What's wrong, and what's missing (for example, facility E/M with separately billed procedures, or modifier 25 and 59 patterns)?
3. **Duplicate rules.** Same date + code + units + amount + modifiers = "likely problem". Same code on the same day with different amounts = "worth asking". Which legitimate repeats (drug doses, bilateral procedures, repeat labs, timed therapy units) will cause false alarms, and should some codes be exempt?
4. **The price comparison's thresholds**: above the hospital's highest published list price +5%/50¢ is a likely problem; above every nearby hospital's list price (3 or more hospitals) is worth asking. Also: is suggesting the cash price for self-pay patients sound advice in practice?
5. **The letters** (`Letters.swift`), both languages: tone, what to include (dates of service, claim numbers, a request for medical records), what to leave out, the hold-collections request, and whether to send by certified mail.
6. **The legal statements**, ideally with a lawyer: the HIPAA access wording ("generally within 30 days"), the four state notes (TX ch. 185, FL 395.301, IL 210 ILCS 88, NC 131E-91), No Surprises Act wording and the Help Desk number (1-800-985-3059), and the good-faith-estimate dispute rules ($400 / 120 days / $25).
7. **Revenue-code group names** (`RevenueCodes` in `Codebook.swift`): are they accurate and plain? They must stay our own wording, not NUBC's.
8. **The plain-language CPT labels and the RBCS fallback**: does "Emergency Department E&M" mean anything to a patient? Which common codes most need our own label next?
9. **What the app can't see**, which advocates ask patients about: services not received, canceled tests, the room charged on the discharge day, medicines brought from home, charges after discharge, wrong patient or insurance details, claims not sent to insurance, coordination of benefits. Should the app show this as a checklist?
10. **Spanish**: a native speaker should review every string (`L10n.swift`, the screens' `UI.t`).

## Next steps

1. Get advocate and legal review of the items above. Collect real anonymized bill layouts and add them as test fixtures.
2. Check the data.cms.gov Medicare-by-service dataset's terms (above) and, if it's usable, add a Medicare benchmark for doctors' bills.
3. Map EOB and itemized columns by x-position (keep fragment positions through parsing). Handle multi-page bills and repeated headers.
4. Compare the EOB's allowed amount with that insurer's median negotiated rate (`insurers` in Medical Cost Map, via its `payers.yaml` groups).
5. Online mode as the default, possibly with the ZIP3-file download for more privacy. Show each comparison's source date prominently.
6. Save documents (on device, file-protected, easy to delete). Combine a bill and its EOB automatically.
7. Grow our own CPT labels with Medical Cost Map (shared `code_labels`). Ask the AMA about a free-use license.
8. Publishing: public repo, `links` and `status` in projects.js, signing team, App Store listing. Those are the owner's steps.
