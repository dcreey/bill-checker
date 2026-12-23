# How a bill line is compared with Medical Cost Map

Medical Cost Map (https://medical-costs.usefulailab.org, code in ../healthcare-map) publishes the prices hospitals must post, cleaned and packed per 3-digit ZIP prefix. Bill Checker reads it in exactly the way the map's own `web/app.js` does. `Prices.swift` implements it and `PricesTests.swift` tests it.

## Finding the data

1. **Hospital.** Read `data/hospitals.json` (about 650 KB, cached on the phone). `HospitalMatcher` ranks hospitals by the words of their name found in the first lines of the bill, plus the provider ZIP. A score of 0.5 or more is used automatically. Otherwise the user picks the hospital (searchable list, "Change" on the results screen). The hospital gives the **CCN** and the **ZIP3**.
2. **Manifest.** `manifest/packs.json` is fetched with no cache. It maps each pack kind and ZIP3 to content-hashed part files, and each metadata bucket to its hash. Hashes change every build, so they're never hard-coded.
3. **Code metadata.** The key is `"CPT/99285"` or `"HCPCS/J1100"`. The bucket is FNV-1a 32-bit of the key, mod 256, as two hex digits. Fetch `pack/meta/{bucket}-{hash}.json` and read the entry. Its `z` field gives `{zip3: [part, offset, length]}`.
4. **Prices.** Make one HTTP Range request: `pack/{cpt|hcpcs}/{zip3}-{part}-{hash}.bin`, `bytes=offset-(offset+length-1)`. That returns JSON with `hospitals: [...]`: one record per hospital and setting, holding `gross` (list price), `gross_lo`/`gross_hi` (when a hospital publishes several list prices), `cash`, negotiated percentiles (`neg_p10`…`neg_p90`, `neg_median`), `products` (median per product line) and `insurers` (median per insurer and product).

## Comparing

- **Setting.** It comes from the UB-04 type of bill (011x/012x inpatient, 013x/014x outpatient), from admit/discharge dates, or from room-and-board revenue codes. `pickRecord` takes the hospital's record for that setting, else its `both` record. When the setting is unknown, it takes the record with the **higher** ceiling, so the choice of record never causes a flag.
- **Per unit.** The billed unit price is the printed unit price, or the line total ÷ units. Drug J-codes are priced per dose unit (J1100 is per 1 mg), so 10 units at $6.12 is compared at $6.12.
- **The only price flag that says "likely problem":** the billed unit price is more than 5% (and 50¢) above the **highest list price this hospital publishes for this code** (`gross_hi`, else `gross`). That's a hospital charging more than its own published chargemaster, which is the strongest price signal a bill can give.
- **Not a flag:** list price vs. what insurers pay. List prices are almost always several times the negotiated rates, so flagging that would flag every line and teach people to ignore flags. The negotiated median, cash price and per-product medians are shown on each line as context for negotiating.
- **Hospital not in the data:** compare with other hospitals in the ZIP3. A line is flagged "worth asking", never "likely problem", only when it's above **every** nearby hospital's list price and there are at least 3 of them.
- **Self-pay:** when the user says they're paying without insurance (or the bill says self-pay) and the hospital publishes a lower cash price, the app suggests asking for the cash price.
- **EOB lines:** no price comparison. The allowed amount is already the insurer's contracted rate. Comparing it with the insurer's own median in `insurers` (`"Aetna|commercial"`) is a possible next step. It needs the insurer's name matched to Medical Cost Map's payer groups (`config/payers.yaml`).

## Privacy

The bill never leaves the phone. Price lookups are **off by default for the live site**: the default mode uses the bundled snapshot. In Online mode, medical-costs.usefulailab.org (behind Cloudflare) sees what any website sees: the phone's IP address. The files and byte ranges requested also reveal the **exact code** (the Range offset identifies the slice) and the hospital's ZIP3. A code plus an IP address is health-related information, so this is opt-in and explained. It never gets amounts, names, insurance or the bill. The Settings screen explains this before the user turns it on. Responses are cached on the phone.

A more private option for later: download every part file for the hospital's ZIP3 (a few MB to about 180 MB for dense metros) and read slices locally. The server would then learn only the ZIP3. Metadata buckets would still reveal the code group unless all 256 were downloaded (about 67 MB). See DECISIONS.md.

## The bundled snapshot

`tools/fetch_price_fixture.py` reads the live site the same way and keeps the hospitals in ZIP3 150 (Pittsburgh's north-east, including Allegheny Valley Hospital, CCN 390032) for the 18 codes on the sample bills. It drops `hospital_label` and records the build (`20261019T183137Z`). The tests and the demo run on it with no network.
