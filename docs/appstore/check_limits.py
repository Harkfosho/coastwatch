"""Checks listing.md against App Store Connect's character limits.

Run from the repository root: python3 -I docs/appstore/check_limits.py
"""
import re
import sys
from pathlib import Path

LIMITS = {
    "Subtitle": 30, "Subtítulo": 30,
    "Promotional text": 170, "Texto promocional": 170,
    "Keywords": 100, "Palabras clave": 100,
    "Description": 4000, "Descripción": 4000,
}

text = Path(__file__).with_name("listing.md").read_text(encoding="utf-8")
failed = False
for label, limit in LIMITS.items():
    match = re.search(rf"\*\*{re.escape(label)}\*\*\n\n(.*?)(?=\n\n\*\*|\n\n## |\Z)", text, re.S)
    if not match:
        print(f"MISSING  {label}")
        failed = True
        continue
    count = len(match.group(1).strip())
    status = "ok     " if count <= limit else "TOO LONG"
    failed = failed or count > limit
    print(f"{status}  {label}: {count}/{limit}")
sys.exit(1 if failed else 0)
