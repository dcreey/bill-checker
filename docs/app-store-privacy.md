# App Store privacy

What Bill Checker sends, and what to answer in App Store Connect → App Privacy. Keep this, `BillChecker/PrivacyInfo.xcprivacy` and the in-app Settings text ("Online: ...", `DetailViews.swift`) in agreement.

## What leaves the phone

- **The bill never does.** Camera scans, photos and PDFs are read on the phone (Vision, PDFKit). Lines, amounts, names, account and insurance details stay on the phone and are gone when the app closes. Letters are shared only through the share sheet, by the person.
- **Prices: off the network by default.** Settings → Prices has three choices: the bundled sample (the default; no network), Off (no network), and **Online (Medical Cost Map)**. Only Online makes network requests.
- **Online mode** downloads public static files from `https://medical-costs.usefulailab.org` (the lab's Medical Cost Map; no other host, no third-party SDKs): `manifest/packs.json`, `data/hospitals.json`, and per-code-group price files with an HTTP `Range` header. The requests happen when a bill is checked or the hospital list is opened while Online is on. Files are cached on the phone, so each is fetched once.
- **What the server can see in Online mode:** the phone's IP address, the User-Agent `BillChecker (open source; usefulailab.org)`, and the request paths and byte ranges. Those show which billing-code groups were looked up and the hospital's 3-digit ZIP prefix. It never gets the bill, the amounts, the person's name or insurance. The site is served by Google Cloud Run behind Cloudflare, which keep ordinary request logs (path, IP address) for a limited time; nobody at the lab links them to people, and there are no accounts to link them to.

## App Privacy answers (App Store Connect)

Because the request paths reveal which billing codes a person looked up, and the host keeps request logs, declare it rather than claim "Data Not Collected":

- **Do you or your third-party partners collect data from this app?** Yes.
- **Data type:** Health & Fitness → **Health**.
  - Used for: **App Functionality** only.
  - Linked to the user's identity: **No**.
  - Used for tracking: **No**.
- Everything else: not collected. No tracking, no advertising, no analytics, no third-party SDKs.
- **Privacy policy URL** (required): `https://usefulailab.org/projects/bill-checker`, if that page states the above; otherwise add a short policy there first.

If medical-costs.usefulailab.org's request logging is ever turned off (Cloud Run request logs excluded and Cloudflare logging off), this can become "Data Not Collected"; change the manifest's `NSPrivacyCollectedDataTypes` to an empty array at the same time.

## Other App Store Connect answers

- **Encryption:** `ITSAppUsesNonExemptEncryption` is NO (only Apple's HTTPS). If asked, "None of the algorithms mentioned above".
- **Tracking (ATT):** none; no `NSUserTrackingUsageDescription`.
- **Required-reason APIs:** UserDefaults, reason CA92.1 (the app's own settings).
- **Camera:** used only to scan a bill, read on the phone (`NSCameraUsageDescription`).
- **Sample bills** in the app are synthetic and watermarked SAMPLE.
