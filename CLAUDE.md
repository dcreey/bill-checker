# Bill Checker

iPhone app (SwiftUI) that reads a medical bill or EOB on the device, explains each line, flags likely problems, compares charges with Medical Cost Map (../healthcare-map, read only) and writes letters. Logic is in `Packages/BillCore` (tested with `swift test` and `tools/test-ios.sh`); screens in `BillChecker/`. The Xcode project is generated: `xcodegen generate`.

- Never show AMA CPT descriptions, NUBC revenue-code wording or ADA CDT text (docs/code-licensing.md). Never upload a bill.
- Every user-facing sentence exists in English and Spanish (`L10n.swift`, `UI.t`); a test checks the pairs.
- Samples are synthetic; never add real bills or personal data.
- TestFlight: `tools/release_testflight.sh` (README). Raise `CURRENT_PROJECT_VERSION` first. Never commit the API key, its ID or the issuer ID; they come from `ASC_KEY_ID` / `ASC_ISSUER_ID`.
- Anything that changes what leaves the phone (Online prices) must update `BillChecker/PrivacyInfo.xcprivacy`, `docs/app-store-privacy.md` and the Settings text together.

<!-- lab-rules:start -->
## Useful AI Lab rules

This repository is part of the Useful AI Lab (usefulailab.org). The full rules, and the script that checks them, are in the lab's site repo: `docs/lab-rules.md` and `tools/audit-repos.js` in github.com/dcreey/useful-ai-lab. In short:

- No running cost: no paid servers or paid/metered APIs, AI included. No tracking, ads or third-party scripts.
- No secrets in the repo, ever. No private tooling blocks (such as `rtk-instructions`) in committed files.
- Pin everything: actions by commit SHA with the version as a comment, containers by digest, dependencies in a lock file or `==`, tools a workflow installs by version, downloaded binaries by sha256.
- Workflows: top-level `permissions:`, `persist-credentials: false` on checkout, values reach `run:` scripts through `env:`. Keep the Security workflow, CI and Dependabot green.
- Every search, filter, selection and other user action is kept in the URL's query parameters (a site's pages, and an app's web pages and deep links), so reload, back/forward and shared links restore it. Never anything personal (income, usage, copays, names, addresses, health details).
- Where it makes sense, every search result, record or page view has a "Copy for AI" button and Ask Claude / ChatGPT / Grok / Perplexity links, so a person can take what's on screen to their own AI. The site sends nothing itself; personal inputs only by the person's choice, never in a link.
- Every site keeps `sitemap.xml`, `llms.txt` and `robots.txt` current and consistent with the other lab sites, and updates them in the same change as its pages, data files or description. robots.txt allows everyone, AI crawlers included.
- Commit freely; push to main only when the owner says so (main is live).
<!-- lab-rules:end -->
