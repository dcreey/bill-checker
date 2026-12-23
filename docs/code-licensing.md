# What the app may show about billing codes

This is a practical summary, not legal advice. Have a lawyer review it before release. It follows Medical Cost Map's `docs/data-licensing.md` (../healthcare-map), which reached the same conclusions for that site.

| Code set | Owner | What Bill Checker shows |
| --- | --- | --- |
| **CPT** (5 digits: 99285, 85025; or 4 digits plus F/T/U/A/M) | **American Medical Association, copyrighted** | The number, as printed on the user's own bill. **Never the AMA's descriptions.** Instead it shows, in this order: (1) our own plain-language label, where the lab has written one (Medical Cost Map's `config/services.yaml` and `config/code_labels/`, MIT, 220 codes so far); (2) CMS's type-of-service classification (RBCS, public domain, about 17,000 codes), e.g. "Test > General Laboratory > Blood Count"; (3) the part of the code set the number is in, in our own words ("Lab test", "Imaging…"). |
| **HCPCS Level II** (a letter + 4 digits: J1100, A4550) | CMS, U.S. government work, public domain | CMS's own long description, from the public alpha-numeric HCPCS file (`HCPC2026_OCT_ANWEB`), downloaded from cms.gov with no license click-through. |
| **CDT** (dental D codes, D0120…) | **American Dental Association, copyrighted** (CMS's own record layout says so) | The number only, with a note. All D codes are left out of the bundled codebook. |
| **UB-04 revenue codes** (4 digits starting with 0: 0450, 0636) | Code numbers are on every hospital bill. **The official descriptions are the NUBC's, copyrighted by the American Hospital Association.** | Our own plain words for each group of codes (e.g. 045x "Emergency room"), written for this app (`RevenueCodes` in `Codebook.swift`). Groups, not per-code wording. |
| ICD-10-CM diagnosis codes | CMS/CDC, public domain | Not used yet. Patient statements rarely print them. They're safe to add. |
| MS-DRG titles | CMS, public domain | Not used yet. |
| Prices | Hospitals must publish them (45 CFR 180), and Medical Cost Map packs them | Shown as numbers, attributed to Medical Cost Map and the hospital's price file date. **`hospital_label` (each hospital's own description) is dropped** from the bundled snapshot and never shown, because for CPT codes it's often the AMA short descriptor. |

## Things we deliberately don't use

- **NCCI procedure-to-procedure edits and MUEs.** These would be the full lists of "billed together, shouldn't be" and "too many units" that payers use. CMS's NCCI download pages make you accept the AMA's End User Point and Click Agreement first, because the files carry CPT codes. That agreement allows internal use only and no derivative works, so a public app is outside it. The app uses a short hand-written starter list instead: lab panels and their component tests, ECG global vs. tracing, two ED levels on one day, and blood draws per day. **A billing advocate must review that list** (see REPORT.md).
- **The OPPS Addendum B, Clinical Lab Fee Schedule and Physician Fee Schedule files** (Medicare rates by CPT code). They're gated behind the same AMA agreement, so there's no Medicare benchmark for outpatient CPT lines. Medical Cost Map has the same gap.
- **Hospital or AMA wording as titles.** The user's own bill text is shown back to them as "As printed on your bill". It's their document, and we don't redistribute it.

## Remaining risk

The AMA asserts copyright over the CPT code set itself, not just the descriptions. Showing a number that's already printed on the user's own bill, next to our own words, is about as low-risk as it gets, but it isn't zero. To show the AMA's descriptions you'd need a license from AMA CPT Intellectual Property Services. Ask whether they license free, non-commercial patient tools. The same license would also unlock NCCI and the CMS fee schedules.
