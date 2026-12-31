#!/usr/bin/env python3
"""Build codebook.json from CMS HCPCS (excluding ADA CDT D-codes), lab CPT labels, and CMS RBCS.
Usage: python3 -I tools/build_codebook.py <hcpcs.txt> <healthcare-map-dir>"""
import csv
import json
import pathlib
import re
import sys

OUT = pathlib.Path(__file__).resolve().parent.parent / "Packages/BillCore/Sources/BillCore/Resources/codebook.json"


def hcpcs(path: pathlib.Path) -> dict:
    codes: dict[str, dict] = {}
    for line in path.read_text(encoding="latin-1").splitlines():
        if len(line) < 12 or line[10] not in "34":
            continue
        code = line[:5].strip()
        if len(code) != 5 or code.startswith("D"):  # D = ADA CDT (copyrighted)
            continue
        long_part = line[11:91].strip()
        e = codes.setdefault(code, {"l": "", "s": ""})
        e["l"] = f"{e['l']} {long_part}".strip() if line[10] == "4" else long_part
        if line[10] == "3":
            e["s"] = line[91:119].strip()
            if len(line) >= 292 and (term := line[284:292].strip()):
                e["t"] = term
    return codes


def cpt_labels(hmap: pathlib.Path) -> dict:
    labels: dict[str, str] = {}
    for m in re.finditer(r'type:\s*CPT,\s*code:\s*"(\w{5})",\s*label:\s*"([^"]+)"', (hmap / "config/services.yaml").read_text(encoding="utf-8")):
        labels.setdefault(m.group(1), m.group(2))
    for f in sorted((hmap / "config/code_labels").glob("*.yaml")):
        for m in re.finditer(r'^\s+"(\w{5})":\s*"([^"]+)"', f.read_text(encoding="utf-8"), re.M):
            labels.setdefault(m.group(1), m.group(2))
    return labels


def rbcs(hmap: pathlib.Path) -> tuple[list[str], dict]:
    names: list[str] = []
    index: dict[str, int] = {}
    def intern(v: str) -> int:
        if v not in index:
            index[v] = len(names)
            names.append(v)
        return index[v]
    with open(hmap / "config/rbcs.csv", newline="", encoding="utf-8") as f:
        codes = {r["code"].strip(): [intern((r.get(k) or "").strip()) for k in ("category", "subcategory", "family")] for r in csv.DictReader(f)}
    return names, codes


def main() -> int:
    if len(sys.argv) != 3:
        print("usage: build_codebook.py <hcpcs.txt> <healthcare-map-dir>", file=sys.stderr)
        return 2
    hfile, hmap = pathlib.Path(sys.argv[1]), pathlib.Path(sys.argv[2])
    h, labels, (names, types) = hcpcs(hfile), cpt_labels(hmap), rbcs(hmap)
    doc = {"hcpcs_source": hfile.name, "hcpcs": h, "cpt_labels": labels, "rbcs_names": names, "rbcs": types}
    OUT.write_text(json.dumps(doc, separators=(",", ":"), sort_keys=True, ensure_ascii=False), encoding="utf-8")
    print(f"{len(h)} HCPCS codes, {len(labels)} CPT labels, {len(types)} RBCS codes -> {OUT} ({OUT.stat().st_size} bytes)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
