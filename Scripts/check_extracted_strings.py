"""Check that every text Xcode extracted from the code is in the string catalogs.

Run after a build, with its derived data folder:

    python3 Scripts/check_extracted_strings.py build

The compiler writes down each localizable text it meets, so this finds the ones
`check_localizations.py` can't see: headings, enum titles, texts with values in
them, Siri and Shortcuts. A text missing from the catalog shows in English.
"""
import json
import re
import sys
from pathlib import Path

# Names that stay the same in every language.
SAME_EVERYWHERE = {"Koppi", "Apple Pay", "Payments.csv"}
TARGETS = {"MoneyApp": "MoneyApp.build", "MoneyWidget": "MoneyWidgetExtension.build"}


def plain(key):
    return re.sub(r"%\d+\$", "%", key)


def has_words(key):
    return re.search(r"[^\W\d_]{2}", re.sub(r"%l*[@d]|\$\{\w+\}", "", key)) is not None


if len(sys.argv) != 2:
    raise SystemExit(__doc__)
errors = []
for root, target in TARGETS.items():
    catalog = json.loads(Path(root, "Localizable.xcstrings").read_text(encoding="utf-8"))["strings"]
    known = {plain(key) for key in catalog} | SAME_EVERYWHERE
    # The project's own folder is also called MoneyApp.build; the target is the innermost one.
    files = [f for f in Path(sys.argv[1]).rglob("*.stringsdata")
             if [part for part in f.parts if part.endswith(".build")][-1:] == [target]]
    if not files:
        errors.append(f"{target}: no extracted strings found. Build the app first.")
    missing = {}
    for file in files:
        data = json.loads(file.read_text(encoding="utf-8"))
        source = Path(data.get("source", file.name)).name
        for entry in data.get("tables", {}).get("Localizable", []):
            key = entry["key"]
            if has_words(key) and plain(key) not in known:
                missing.setdefault(key, set()).add(source)
    errors += [f"{root}: add {key!r} ({', '.join(sorted(where))})" for key, where in sorted(missing.items())]
if errors:
    raise SystemExit("\n".join(errors))
print("Every extracted app and widget text is in its catalog")
