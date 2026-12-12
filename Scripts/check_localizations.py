"""Check literal UI keys and catalog coverage without requiring Xcode."""
import json
import re
from pathlib import Path

errors = []
calls = re.compile(
    r'\b(?:Text|Button|Label|navigationTitle|Section|Picker|Toggle|ProgressView|'
    r'AppLanguage\.localized|accessibilityLabel|alert|confirmationDialog|'
    r'LabeledContent|Menu|TextField|StepHeader)\(\s*(?:title: )?"([^"\\]+)"'
)
for root in (Path("MoneyApp"), Path("MoneyWidget")):
    strings = json.loads((root / "Localizable.xcstrings").read_text())["strings"]
    for key, entry in strings.items():
        if entry.get("shouldTranslate") is False:
            continue
        for lang in ("ru", "kk"):
            data = entry.get("localizations", {}).get(lang, {})
            if not data.get("variations") and not data.get("stringUnit", {}).get("value", "").strip():
                errors.append(f"{root}: missing {lang} for {key!r}")
    # Where English has plural forms, a Kazakh text without them shows in English.
    for key, entry in strings.items():
        texts = entry.get("localizations", {})
        if any("variations" in texts.get(lang, {}) for lang in ("en", "ru")) and "variations" not in texts.get("kk", {}):
            errors.append(f"{root}: add plural forms in kk for {key!r}")
    for path in root.rglob("*.swift"):
        for number, line in enumerate(path.read_text().splitlines(), 1):
            if line.lstrip().startswith("//"):
                continue
            for key in calls.findall(line):
                if key in ("Koppi", "Koppi Pro", "Koppi · Imagine Inc.", "PRO", "Pro"):
                    continue
                if re.search("[A-Za-z]{3}", key) and key not in strings:
                    errors.append(f"{path}:{number}: missing UI key {key!r}")
if errors:
    raise SystemExit("\n".join(errors))
print("App and widget RU/KK catalog and literal UI checks passed")
