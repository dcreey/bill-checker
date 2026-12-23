#!/usr/bin/env python3
"""Build the small offline price fixture the tests and the demo use.

Reads Medical Cost Map's public site (https://medical-costs.usefulailab.org) the same way the app does:
manifest/packs.json -> pack/meta/{bucket}-{hash}.json -> one byte range of pack/{kind}/{zip3}-{part}-{hash}.bin.
Keeps only the hospitals in HOSPITALS and drops `hospital_label` (often AMA CPT wording, which we don't redistribute).
Responses are cached in data-raw/mcm-cache/ (gitignored) and requests are spaced out.

Usage: python3 -I tools/fetch_price_fixture.py   (stdlib only)
"""
import json
import pathlib
import sys
import time
import urllib.request

BASE = "https://medical-costs.usefulailab.org/"
ROOT = pathlib.Path(__file__).resolve().parent.parent
CACHE = ROOT / "data-raw" / "mcm-cache"
OUT = ROOT / "Packages" / "BillCore" / "Sources" / "BillCore" / "Resources" / "mcm-fixture.json"
HOSPITALS = {"390032": "150"}  # Allegheny Valley Hospital, Natrona PA (ZIP 15065)
CODES = [("CPT", c) for c in ["99285", "99284", "85025", "80053", "36415", "71046", "93005", "70450", "81001", "96374", "96360", "99213", "99214"]] + \
        [("HCPCS", c) for c in ["J1100", "J2405", "J7030", "J1885", "G0378"]]
UA = {"User-Agent": "bill-checker-poc (open-source research; fixture builder)"}


def get(url: str, headers: dict | None = None, cache_name: str | None = None) -> bytes:
    if cache_name:
        p = CACHE / cache_name
        if p.exists():
            return p.read_bytes()
    req = urllib.request.Request(url, headers=UA | (headers or {}))
    with urllib.request.urlopen(req, timeout=60) as r:
        body = r.read()
        status = r.status
    time.sleep(1.0)  # be gentle
    if headers and "Range" in headers and status == 200:
        a, b = headers["Range"].split("=")[1].split("-")
        body = body[int(a): int(b) + 1]
    if cache_name:
        CACHE.mkdir(parents=True, exist_ok=True)
        (CACHE / cache_name).write_bytes(body)
    return body


def fnv1a(key: str) -> int:
    h = 0x811C9DC5
    for b in key.encode():
        h = ((h ^ b) * 0x01000193) & 0xFFFFFFFF
    return h


def main() -> int:
    manifest = json.loads(get(BASE + "manifest/packs.json"))
    build = manifest["build"]
    hospitals = json.loads(get(BASE + "data/hospitals.json", cache_name=f"hospitals-{build}.json"))
    keep_h = [h for h in hospitals if str(h.get("zip") or "")[:3] in set(HOSPITALS.values())]
    out = {"source": BASE, "build": build, "note": "Subset of Medical Cost Map's public data for tests and the demo; hospital_label removed.",
           "hospitals": keep_h, "codes": {}}
    for ctype, code in CODES:
        key = f"{ctype}/{code}"
        bucket = f"{fnv1a(key) % 256:02x}"
        meta_all = json.loads(get(f"{BASE}pack/meta/{bucket}-{manifest['packs']['meta'][bucket]}.json", cache_name=f"meta-{bucket}-{build}.json"))
        meta = meta_all.get(key)
        if not meta:
            print("no meta for", key, file=sys.stderr)
            continue
        kind = {"CPT": "cpt", "HCPCS": "hcpcs"}.get(ctype, "core")
        rows = []
        for ccn, zip3 in HOSPITALS.items():
            loc = meta["z"].get(zip3)
            if not loc:
                continue
            part, off, length = loc
            h = manifest["packs"][kind][zip3][part]
            body = get(f"{BASE}pack/{kind}/{zip3}-{part}-{h}.bin", {"Range": f"bytes={off}-{off + length - 1}"},
                       cache_name=f"slice-{kind}-{zip3}-{code}-{build}.json")
            doc = json.loads(body)
            area = [r for r in doc["hospitals"]]
            for r in area:
                r.pop("hospital_label", None)
            rows.append({"zip3": zip3, "hospitals": area})
        desc = meta.get("description") if meta.get("description_source") == "ours" or ctype != "CPT" else None
        out["codes"][key] = {"type": ctype, "code": code, "description": desc, "description_source": meta.get("description_source") if desc else None,
                             "category": meta.get("category"), "slices": rows}
        print(key, "ok", sum(len(s["hospitals"]) for s in rows), "rows")
    OUT.parent.mkdir(parents=True, exist_ok=True)
    OUT.write_text(json.dumps(out, separators=(",", ":"), sort_keys=True))
    print("wrote", OUT, OUT.stat().st_size, "bytes")
    return 0


if __name__ == "__main__":
    sys.exit(main())
