#!/usr/bin/env python3
"""Build the code explanations the app bundles (Packages/BillCore/Sources/BillCore/Resources/codebook.json).

Sources (see SOURCES.md):
- HCPCS Level II codes and descriptions: CMS's public alpha-numeric HCPCS file (U.S. government work). Codes starting
  with D are left out: their descriptions are the American Dental Association's CDT, which is copyrighted.
- CPT codes: never the AMA's descriptions. Only our own plain-language labels, taken from Medical Cost Map
  (../healthcare-map, MIT, same lab): `label` fields in config/services.yaml and config/code_labels/*.yaml.
- Type of service for CPT and HCPCS codes: CMS's Restructured BETOS Classification System (RBCS), from
  ../healthcare-map/config/rbcs.csv (data.cms.gov, U.S. government work; it contains no CPT descriptions).

Usage: python3 -I tools/build_codebook.py data-raw/hcpcs/HCPC2026_OCT_ANWEB_09232026.txt ../healthcare-map
(stdlib only; download the HCPCS zip from cms.gov first, see SOURCES.md)
"""
import csv
import json
import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
OUT = ROOT / "Packages" / "BillCore" / "Sources" / "BillCore" / "Resources" / "codebook.json"


def hcpcs(path: pathlib.Path) -> dict:
    codes: dict[str, dict] = {}
    for line in path.read_text(encoding="latin-1").splitlines():
        if len(line) < 12:
            continue
        code, rec = line[0:5].strip(), line[10]
        if rec not in "34" or len(code) != 5 or code.startswith("D"):  # 3/4: procedure first line/continuation; D = ADA CDT
            continue
        long_part, short = line[11:91].rstrip(), line[91:119].strip()
        term = line[284:292].strip() if len(line) >= 292 else ""
        e = codes.setdefault(code, {"l": "", "s": ""})
        e["l"] = (e["l"] + " " + long_part.strip()).strip() if rec == "4" else long_part.strip()
        if rec == "3":
            e["s"] = short
            if term:
                e["t"] = term
    return codes


def cpt_labels(hmap: pathlib.Path) -> dict:
    labels: dict[str, str] = {}
    pat = re.compile(r'type:\s*CPT,\s*code:\s*"(\w{5})",\s*label:\s*"([^"]+)"')
    for m in pat.finditer((hmap / "config" / "services.yaml").read_text()):
        labels.setdefault(m.group(1), m.group(2))
    for f in sorted((hmap / "config" / "code_labels").glob("*.yaml")):
        for m in re.finditer(r'^\s+"(\w{5})":\s*"([^"]+)"', f.read_text(), re.M):
            labels.setdefault(m.group(1), m.group(2))
    return labels


def rbcs(hmap: pathlib.Path) -> tuple[list[str], dict]:
    names: list[str] = []
    index: dict[str, int] = {}
    codes: dict[str, list[int]] = {}
    with open(hmap / "config" / "rbcs.csv", newline="") as f:
        for row in csv.DictReader(f):
            trip = []
            for k in ("category", "subcategory", "family"):
                v = (row.get(k) or "").strip()
                if v not in index:
                    index[v] = len(names)
                    names.append(v)
                trip.append(index[v])
            codes[row["code"].strip()] = trip
    return names, codes


def main() -> int:
    hfile, hmap = pathlib.Path(sys.argv[1]), pathlib.Path(sys.argv[2])
    h = hcpcs(hfile)
    labels = cpt_labels(hmap)
    names, types = rbcs(hmap)
    doc = {"hcpcs_source": hfile.name, "hcpcs": h, "cpt_labels": labels, "rbcs_names": names, "rbcs": types}
    OUT.write_text(json.dumps(doc, separators=(",", ":"), sort_keys=True, ensure_ascii=False))
    print(f"{len(h)} HCPCS codes, {len(labels)} CPT labels, {len(types)} RBCS codes -> {OUT} ({OUT.stat().st_size} bytes)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
