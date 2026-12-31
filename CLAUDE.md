# Bill Checker

iPhone app (SwiftUI) that reads a medical bill or EOB on the device, explains each line, flags likely problems, compares charges with Medical Cost Map (../healthcare-map, read only) and writes letters. Logic is in `Packages/BillCore` (tested with `swift test` and `tools/test-ios.sh`); screens in `BillChecker/`. The Xcode project is generated: `xcodegen generate`.

- Never show AMA CPT descriptions, NUBC revenue-code wording or ADA CDT text (docs/code-licensing.md). Never upload a bill.
- Every user-facing sentence exists in English and Spanish (`L10n.swift`, `UI.t`); a test checks the pairs.
- Samples are synthetic; never add real bills or personal data.
- TestFlight: `tools/release_testflight.sh` (README). Raise `CURRENT_PROJECT_VERSION` first. Never commit the API key, its ID or the issuer ID; they come from `ASC_KEY_ID` / `ASC_ISSUER_ID`.
- Anything that changes what leaves the phone (Online prices) must update `BillChecker/PrivacyInfo.xcprivacy`, `docs/app-store-privacy.md` and the Settings text together.

<!-- lab-rules:start -->
## Useful AI Lab rules

This repository is part of the Useful AI Lab (usefulailab.org). The full rules are docs/lab-rules.md in github.com/dcreey/useful-ai-lab; read them before changing this repo. The ones never to break:

- No running cost: no paid servers, no paid or metered APIs (AI included).
- No tracking, ads or third-party scripts.
- No secrets in the repo, ever.
- Pin everything: actions by commit SHA, dependencies in a lock file, tools by version.
- Nothing personal in a URL or link.
- Show unknown as unknown (rule 37); keep code, comments and text concise (rule 39).
- Commit freely; push to main only when the owner says so (main is live).
<!-- lab-rules:end -->
