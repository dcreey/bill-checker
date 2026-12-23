# Bill Checker

Check a medical bill for mistakes and overcharges before you pay it. A free, open-source iPhone app from the [Useful AI Lab](https://usefulailab.org). Project page: **https://usefulailab.org/projects/bill-checker**

Scan an itemized bill, a doctor's bill or your insurer's explanation of benefits (camera, photo or PDF). Bill Checker:

- reads it **on the phone** (Apple Vision and PDFKit). The bill is never uploaded.
- explains each line in plain words, as far as code licensing allows (docs/code-licensing.md)
- flags duplicates, math errors, panels billed with their own parts, vague and convenience charges, EOB math and balance billing, surprise out-of-network bills, and bills $400 or more over a good-faith estimate
- compares each charge with the hospital's own published prices from [Medical Cost Map](https://medical-costs.usefulailab.org) (docs/price-comparison.md)
- writes an itemized-bill request and a dispute letter, in English or Spanish, for you to send yourself

Status: proof of concept (December 2026). See REPORT.md before relying on anything.

| | | |
| --- | --- | --- |
| ![Home](docs/screenshots/1-home.png) | ![Results](docs/screenshots/2-results.png) | ![Letter](docs/screenshots/4-dispute-letter.png) |

## Cost

Nothing to run. The bill is read on the phone. Prices come from Medical Cost Map's public static files (a bundled snapshot, or the live site if you turn it on). No servers, no paid APIs, no AI service, no accounts, no ads, no tracking.

## Build and run

Needs Xcode (built with 27.3) and [XcodeGen](https://github.com/yonaskolb/XcodeGen) 2.45.4.

```sh
xcodegen generate
open BillChecker.xcodeproj            # run the BillChecker scheme on a simulator or phone
cd Packages/BillCore && swift test    # unit tests on macOS, including OCR of the sample bills
tools/test-ios.sh                     # the same tests on the iOS simulator (see the script for why it exists)
tools/shoot.sh out.png er-itemized-photo.jpg [letters|line] [es]   # demo screenshot
```

Launch arguments for demos: `-demo er-itemized-photo.jpg` opens a bundled sample, `-demoScreen letters|line` opens a screen, `-lang es` switches language.

## TestFlight

```sh
ASC_KEY_ID=... ASC_ISSUER_ID=... tools/release_testflight.sh
```

Archives, exports (App Store Connect method) and uploads with `altool`, using the App Store Connect API key in `~/.appstoreconnect/private_keys/AuthKey_<ASC_KEY_ID>.p8`. It refuses to run on a dirty working copy, off `main`, or when `main` isn't pushed. Raise `CURRENT_PROJECT_VERSION` in `project.yml` before each upload. The App Store Connect app record must exist first. Privacy manifest and App Privacy answers: `docs/app-store-privacy.md`. App icon: `swift tools/make_icon.swift`.

## Layout

- `Packages/BillCore`: everything that isn't a screen: `TextReader` (Vision/PDFKit), `BillParser`, `BillChecks`, `Codebook`, `Prices` (Medical Cost Map), `Letters`, `L10n`. Tests in `Tests/BillCoreTests`.
- `BillChecker/`: the SwiftUI app.
- `samples/`: synthetic bills (PDF, PNG, phone-photo JPG), made by `swift tools/make_samples.swift`.
- `tools/`: `build_codebook.py` (CMS HCPCS file → codebook), `fetch_price_fixture.py` (snapshot from Medical Cost Map), sample, screenshot and iOS test scripts.
- `RESEARCH.md`, `SOURCES.md`, `DECISIONS.md`, `REPORT.md`, `docs/`.

## License

MIT. HCPCS descriptions are CMS's (public domain). CPT is a registered trademark of the American Medical Association, and its descriptions are not included.
