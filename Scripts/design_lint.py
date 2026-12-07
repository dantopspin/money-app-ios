#!/usr/bin/env python3
"""Design-system lint for the SwiftUI app.

Inspired by outtrue (github.com/jakubkrehel/outtrue, Oxlint rules for React +
Tailwind): rules that keep code on the design system, where every error names
the fix, so a person or an agent can correct it in the same run.

Usage:  python3 Scripts/design_lint.py            # lint, exit 1 on errors
        python3 Scripts/design_lint.py --list     # print the rules

No dependencies. Runs on macOS (Xcode ships python3) and in CI.
"""
from __future__ import annotations

import re
import sys
from dataclasses import dataclass
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SOURCES = ["MoneyApp", "MoneyWidget", "Shared"]


@dataclass
class Rule:
    name: str
    pattern: re.Pattern[str]
    fix: str
    # Paths (relative, prefix match) where the raw form is the definition, so allowed.
    allow: tuple[str, ...] = ()


RULES = [
    Rule(
        "no-raw-colors",
        re.compile(r"Color\((red|hue|white):|UIColor\(|Color\.(red|blue|green|orange|yellow|pink|purple|gray|black|white)\b"
                   r"|foregroundStyle\(\.(red|blue|green|orange|yellow|pink|purple|gray|black|white)\)"),
        "Use a Palette token (DesignSystem/Palette.swift) or Card.Tint; add a token there if none fits.",
        allow=("MoneyApp/DesignSystem/", "MoneyWidget/SpendTodayWidget.swift"),
    ),
    Rule(
        "no-raw-animation",
        re.compile(r"\.spring\(|\.easeIn|\.easeOut|\.easeInOut|Animation\.linear|\.linear\(|interactiveSpring"
                   r"|withAnimation\s*\{|withAnimation\(\.default|\.animation\(\.default"),
        "Use a Motion token (.appPress, .appSnappy, .appSmooth, .appCard, .appCelebrate, .appHero). "
        "Never ease-in; iOS's default is ~0.5 s, too slow.",
        allow=("MoneyApp/DesignSystem/Motion.swift",),
    ),
    Rule(
        "no-raw-haptics",
        re.compile(r"\.sensoryFeedback\(|UIImpactFeedbackGenerator|UINotificationFeedbackGenerator"),
        "Use .haptic(_:trigger:), which respects Settings → Haptics.",
        allow=("MoneyApp/DesignSystem/Haptics.swift", "MoneyApp/DesignSystem/PressableButtonStyle.swift"),
    ),
    Rule(
        "no-raw-font-sizes",
        re.compile(r"\.system\(size:|Font\.custom\(|\.custom\(\"Medeo"),
        "Use a Typography token (DesignSystem/Typography.swift), or .medeo(size, relativeTo:) so it scales with Dynamic Type.",
        allow=("MoneyApp/DesignSystem/Typography.swift", "Shared/PillLabel.swift", "MoneyWidget/"),
    ),
    Rule(
        "no-raw-radii",
        re.compile(r"cornerRadius:\s*[0-9]|\.cornerRadius\([0-9]"),
        "Use Metrics.cardRadius, .tileRadius, .swatchRadius or .chartMarkRadius (DesignSystem/Metrics.swift).",
        allow=("MoneyApp/DesignSystem/", "MoneyWidget/"),
    ),
    Rule(
        "no-deprecated",
        re.compile(r"\.foregroundColor\(|\bNavigationView\b|navigationBar(Leading|Trailing)|\.tabItem\("
                   r"|Task\.sleep\(nanoseconds|DispatchQueue\.|\.onChange\(of:[^)]*\)\s*\{\s*\w+\s+in"),
        "Modern API: foregroundStyle, NavigationStack, semantic toolbar placements, Tab, "
        "Task.sleep(for:), async/await, onChange with 0 or 2 parameters.",
    ),
    Rule(
        "transition-needs-reduce-motion",
        re.compile(r"\.transition\((?!\s*\.opacity\s*\))(?!\s*\.appRise\s*[\(\)])(?!.*\breduceMotion\b)"),
        "Use a Reduce Motion opacity branch or an accessibility-aware transition helper.",
    ),
    Rule(
        "numeric-transition-needs-reduce-motion",
        re.compile(r"\.contentTransition\(\s*\.numericText\("),
        "Guard numeric text transitions with Reduce Motion: .contentTransition(reduceMotion ? .opacity : .numericText()) or .rollingNumber(...).",
        allow=("MoneyApp/DesignSystem/RollingNumber.swift", "MoneyWidget/"),
    ),
    Rule(
        "no-tap-gesture-buttons",
        re.compile(r"\.onTapGesture\s*\{"),
        "Use a Button so VoiceOver, Voice Control and the press feedback work.",
    ),
]

ICON_ONLY_LABEL = re.compile(r"label:\s*\{\s*$")
IMAGE_LINE = re.compile(r"^\s*Image(?:\(systemName:|\.app\(|\(\.)")


# A keyframe's duration: a number above 0, or StackAssembly.wait, which is never 0.
KEYFRAME = re.compile(r"\b(?:Linear|Cubic|Spring)Keyframe\(.*?duration:\s*([^,)]+)")
SAFE_DURATION = re.compile(r"^(?=.*[1-9])[0-9.]+$|^wait\(index: index$")
LEADING_ITEM = re.compile(r"ToolbarItem(?:Group)?\(placement: \.(topBarLeading|navigation|cancellationAction)\)")


def allowed(rule: Rule, rel: str) -> bool:
    return any(rel.startswith(prefix) for prefix in rule.allow)


def strip_comment(line: str) -> str:
    in_string = False
    for i, ch in enumerate(line):
        if ch == '"':
            in_string = not in_string
        if not in_string and line.startswith("//", i):
            return line[:i]
    return line


def lint_file(path: Path) -> list[str]:
    rel = path.relative_to(ROOT).as_posix()
    lines = path.read_text(encoding="utf-8").splitlines()
    problems: list[str] = []

    for number, raw in enumerate(lines, start=1):
        line = strip_comment(raw)
        if "design-lint: ignore" in raw:
            continue
        for rule in RULES:
            if rule.pattern.search(line) and not allowed(rule, rel):
                problems.append(f"{rel}:{number}: {rule.name}: {raw.strip()}\n    fix: {rule.fix}")

    # no-zero-keyframe: a computed duration can come out 0, and then the view loses its layout.
    for number, raw in enumerate(lines, start=1):
        match = KEYFRAME.search(strip_comment(raw))
        if match and not SAFE_DURATION.match(match.group(1).strip()) and "design-lint: ignore" not in raw:
            problems.append(
                f"{rel}:{number}: no-zero-keyframe: {raw.strip()}\n"
                "    fix: use a number above 0, or a duration that can't be 0 (see StackAssembly.wait)."
            )

    # no-ink-on-obsidian: obsidian is dark in both modes, so its words can't follow the mode.
    if any(re.search(r"\.background\(Palette\.obsidian\s*[,)]", strip_comment(l)) for l in lines):
        for number, raw in enumerate(lines, start=1):
            if re.search(r"Palette\.(inkInverse|ink)\b", strip_comment(raw)) and "design-lint: ignore" not in raw:
                problems.append(
                    f"{rel}:{number}: no-ink-on-obsidian: {raw.strip()}\n"
                    "    fix: on an obsidian surface use Palette.onObsidian (and onObsidianFill on top of that)."
                )

    # no-leading-zoom-source: zooming a page out of the leading item hides that page's Back button.
    for i, raw in enumerate(lines):
        if not LEADING_ITEM.search(strip_comment(raw)):
            continue
        indent = len(raw) - len(raw.lstrip())
        end = next((j for j in range(i + 1, len(lines)) if lines[j].startswith(" " * indent + "}")), None)
        while end is not None and end + 1 < len(lines) and lines[end + 1].strip().startswith((".", "//")):
            end += 1
            if strip_comment(lines[end]).strip().startswith(".matchedTransitionSource") and "design-lint: ignore" not in lines[end]:
                problems.append(
                    f"{rel}:{end + 1}: no-leading-zoom-source: {lines[end].strip()}\n"
                    "    fix: put matchedTransitionSource on the button inside the item, so Back isn't hidden with it."
                )

    # icon-button-label: a Button whose label is only an Image needs words for VoiceOver.
    for i, raw in enumerate(lines):
        if not ICON_ONLY_LABEL.search(raw):
            continue
        body = [l for l in lines[i + 1:i + 4] if l.strip()]
        if not body or not IMAGE_LINE.match(body[0]):
            continue
        closing = next((j for j in range(i + 1, min(i + 12, len(lines))) if lines[j].strip().startswith("}")), None)
        label_lines = lines[i + 1:closing] if closing else []
        if any("Text(" in l or "Label(" in l for l in label_lines):
            continue
        after = "\n".join(lines[i:i + 24])
        if "accessibilityLabel" in after or "labelStyle(.iconOnly)" in after or "design-lint: ignore" in after:
            continue
        problems.append(
            f"{rel}:{i + 1}: icon-button-label: label is only an image\n"
            "    fix: use Button(\"Name\", systemImage:, action:) or add .accessibilityLabel(\"Name\")."
        )
    return problems


def main() -> int:
    if "--list" in sys.argv:
        for rule in RULES:
            print(f"{rule.name}: {rule.fix}")
        print("icon-button-label: a Button whose label is only an Image needs a name for VoiceOver.")
        print("no-zero-keyframe: a keyframe's duration is a number above 0.")
        print("no-ink-on-obsidian: words on obsidian are Palette.onObsidian, not ink or inkInverse.")
        print("no-leading-zoom-source: a zoom grows from the button in the leading item, not from the item.")
        print("\nSilence one line with a trailing  // design-lint: ignore (say why).")
        return 0

    files = sorted(p for folder in SOURCES for p in (ROOT / folder).rglob("*.swift"))
    problems = [problem for path in files for problem in lint_file(path)]
    for problem in problems:
        print(problem)
    print(f"\n{len(files)} files, {len(problems)} problem(s).")
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main())
