#!/usr/bin/env python3
"""Build offline price fixture mcm-fixture.json from Medical Cost Map (strips hospital_label).
Usage: python3 -I tools/fetch_price_fixture.py"""
import json
import pathlib
import sys
import time
import urllib.request

BASE = "https://medical-costs.usefulailab.org/"
ROOT = pathlib.Path(__file__).resolve().parent.parent
CACHE = ROOT / "data-raw/mcm-cache"
OUT = ROOT / "Packages/BillCore/Sources/BillCore/Resources/mcm-fixture.json"
HOSPITALS = {"390032": "150"}  # Allegheny Valley Hospital, Natrona PA (ZIP 15065)
CODES = [("CPT", c) for c in ["99285", "99284", "85025", "80053", "36415", "71046", "93005", "70450", "81001", "96374", "96360", "99213", "99214"]] + \
        [("HCPCS", c) for c in ["J1100", "J2405", "J7030", "J1885", "G0378"]]
UA = {"User-Agent": "bill-checker-poc (open-source research; fixture builder)"}


def get(url: str, headers: dict | None = None, cache_name: str | None = None) -> bytes:
    if cache_name and (p := CACHE / cache_name).exists():
        return p.read_bytes()
    with urllib.request.urlopen(urllib.request.Request(url, headers=UA | (headers or {})), timeout=60) as r:
        body, status = r.read(), r.status
    time.sleep(1.0)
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
    build, zip3s = manifest["build"], sorted(set(HOSPITALS.values()))
    hospitals = json.loads(get(BASE + "data/hospitals.json", cache_name=f"hospitals-{build}.json"))
    keep_h = [h for h in hospitals if str(h.get("zip") or "")[:3] in zip3s]
    out = {"source": BASE, "build": build, "note": "Subset of Medical Cost Map's public data for tests and the demo; hospital_label removed.",
           "hospitals": keep_h, "codes": {}}
    for ctype, code in CODES:
        key, bucket = f"{ctype}/{code}", f"{fnv1a(f'{ctype}/{code}') % 256:02x}"
        meta = json.loads(get(f"{BASE}pack/meta/{bucket}-{manifest['packs']['meta'][bucket]}.json", cache_name=f"meta-{bucket}-{build}.json")).get(key)
        if not meta:
            print("no meta for", key, file=sys.stderr)
            continue
        kind, rows = {"CPT": "cpt", "HCPCS": "hcpcs"}.get(ctype, "core"), []
        for zip3 in zip3s:
            if not (loc := meta["z"].get(zip3)):
                continue
            part, off, length = loc
            h = manifest["packs"][kind][zip3][part]
            doc = json.loads(get(f"{BASE}pack/{kind}/{zip3}-{part}-{h}.bin", {"Range": f"bytes={off}-{off + length - 1}"},
                                 cache_name=f"slice-{kind}-{zip3}-{code}-{build}.json"))
            rows.append({"zip3": zip3, "hospitals": [{k: v for k, v in r.items() if k != "hospital_label"} for r in doc["hospitals"]]})
        desc = meta.get("description") if meta.get("description_source") == "ours" or ctype != "CPT" else None
        out["codes"][key] = {"type": ctype, "code": code, "description": desc, "description_source": meta.get("description_source") if desc else None,
                             "category": meta.get("category"), "slices": rows}
        print(key, "ok", sum(len(s["hospitals"]) for s in rows), "rows")
    OUT.parent.mkdir(parents=True, exist_ok=True)
    OUT.write_text(json.dumps(out, separators=(",", ":"), sort_keys=True), encoding="utf-8")
    print("wrote", OUT, OUT.stat().st_size, "bytes")
    return 0


if __name__ == "__main__":
    sys.exit(main())
