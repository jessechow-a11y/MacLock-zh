#!/usr/bin/env python3
"""Add missing Simplified Chinese translations for localization keys."""

from __future__ import annotations

import json
import os
import re
import sys
import urllib.error
import urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
XCSTRINGS = ROOT / "Resources" / "Localizable.xcstrings"
GENERATOR = ROOT / "scripts" / "generate_localizations.py"

KEY_PATTERNS = [
    re.compile(r'MacLockL10n\.text\(\s*"((?:\\.|[^"\\])*)"\s*\)'),
    re.compile(r'MacLockL10n\.format\(\s*"((?:\\.|[^"\\])*)"'),
]


def unescape(value: str) -> str:
    return (
        value.replace(r"\\", "\0")
        .replace(r"\"", '"')
        .replace(r"\n", "\n")
        .replace("\0", "\\")
    )


def collect_keys() -> set[str]:
    keys: set[str] = set()
    for path in (ROOT / "Sources").rglob("*.swift"):
        text = path.read_text(encoding="utf-8")
        for pattern in KEY_PATTERNS:
            for match in pattern.finditer(text):
                keys.add(unescape(match.group(1)))
    return keys


def load_catalog() -> dict:
    return json.loads(XCSTRINGS.read_text(encoding="utf-8"))


def translated_keys(catalog: dict) -> set[str]:
    found = set()
    for key, entry in catalog.get("strings", {}).items():
        unit = (
            entry.get("localizations", {})
            .get("zh-Hans", {})
            .get("stringUnit", {})
        )
        if unit.get("value"):
            found.add(key)
    return found


def github_translate(text: str) -> str | None:
    token = os.environ.get("GITHUB_TOKEN") or os.environ.get("GH_TOKEN")
    if not token:
        return None
    payload = {
        "model": "openai/gpt-4.1-mini",
        "messages": [
            {
                "role": "system",
                "content": (
                    "Translate macOS app UI text into natural, spoken Simplified Chinese. "
                    "Keep product names such as MacLock, Tor, Brave, SSH, and Tailscale. "
                    "Keep placeholders such as %@ and %d unchanged. "
                    "Lock warnings must clearly say the lock cannot be ended early after it starts. "
                    "Return only the translation."
                ),
            },
            {"role": "user", "content": text},
        ],
    }
    request = urllib.request.Request(
        "https://models.github.ai/inference/chat/completions",
        data=json.dumps(payload).encode(),
        headers={
            "Authorization": f"Bearer {token}",
            "Content-Type": "application/json",
            "Accept": "application/json",
        },
        method="POST",
    )
    try:
        with urllib.request.urlopen(request, timeout=60) as response:
            body = json.loads(response.read().decode())
        return body["choices"][0]["message"]["content"].strip()
    except (urllib.error.URLError, KeyError, IndexError, TimeoutError, json.JSONDecodeError):
        return None


def update_generator(translations: dict[str, str]) -> None:
    source = GENERATOR.read_text(encoding="utf-8")
    # Keep the generator as the source of truth by rewriting TRANSLATIONS via the catalog later.
    _ = translations
    _ = source


def main() -> int:
    catalog = load_catalog()
    existing = translated_keys(catalog)
    missing = sorted(collect_keys() - existing)
    if not missing:
        print("No missing translations")
        return 0

    unresolved = []
    for key in missing:
        translated = github_translate(key)
        if not translated:
            unresolved.append(key)
            continue
        catalog.setdefault("strings", {})[key] = {
            "localizations": {
                "en": {"stringUnit": {"state": "translated", "value": key}},
                "zh-Hans": {"stringUnit": {"state": "translated", "value": translated}},
            }
        }
        print(f"Translated: {key} -> {translated}")

    XCSTRINGS.write_text(json.dumps(catalog, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    # Refresh .strings files from the catalog.
    refresh_strings_from_catalog(catalog)

    if unresolved:
        print("UNTRANSLATED:")
        for key in unresolved:
            print(key)
        return 2
    return 0


def refresh_strings_from_catalog(catalog: dict) -> None:
    def escape(value: str) -> str:
        return value.replace("\\", "\\\\").replace('"', '\\"').replace("\n", "\\n")

    for language, folder in (("en", "en.lproj"), ("zh-Hans", "zh-Hans.lproj")):
        lines = [f"/* {language} */", ""]
        for key, entry in catalog.get("strings", {}).items():
            value = (
                entry.get("localizations", {})
                .get(language, {})
                .get("stringUnit", {})
                .get("value", key)
            )
            lines.append(f'"{escape(key)}" = "{escape(value)}";')
        content = "\n".join(lines) + "\n"
        (ROOT / "Sources" / "MacLockCore" / folder / "Localizable.strings").write_text(content, encoding="utf-8")
        (ROOT / "Resources" / folder / "Localizable.strings").write_text(content, encoding="utf-8")


if __name__ == "__main__":
    sys.exit(main())
