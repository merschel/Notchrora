#!/usr/bin/env python3
"""Compares the texts in the code, L("…"), with the language files in Resources/*.lproj.

  scripts/check-translations.py            what is missing, left over or does not fit; exit code 1 on errors
  scripts/check-translations.py --todo ru  prints the texts Russian still lacks, ready to be translated and pasted into its files

A missing text is an error in German only. Elsewhere it is listed: the app shows the English one until somebody translates it.
"""
import plistlib
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
RES = ROOT / "Resources"
COMPLETE = {"de"}
# Forms a language needs next to a number (CLDR, whole numbers). `other` always, it also catches everything unknown.
FORMS = {"ru": {"one", "few", "many", "other"}, "uk": {"one", "few", "many", "other"}, "pl": {"one", "few", "many", "other"},
         "ja": {"other"}, "zh": {"other"}, "ko": {"other"}}
ESCAPES = {"n": "\n", "r": "\r", "t": "\t", '"': '"', "'": "'", "\\": "\\", "0": "\0"}


def skip(t, i):
    """End of the comment or string that starts at i, or None."""
    if t.startswith("//", i):
        j = t.find("\n", i)
        return len(t) if j < 0 else j
    if t.startswith("/*", i):
        return t.index("*/", i) + 2
    raw = re.compile(r'(#+)("""|")').match(t, i)
    if raw:
        end = raw.group(2) + raw.group(1)
        return t.index(end, raw.end()) + len(end)
    if t.startswith('"""', i):
        return t.index('"""', i + 3) + 3
    return literal(t, i)[0] if t[i] == '"' else None


def closing(t, i):
    """Index behind the bracket that closes the one at i."""
    depth = 0
    while True:
        j = skip(t, i)
        if j is not None:
            i = j
            continue
        depth += (t[i] in "([{") - (t[i] in ")]}")
        i += 1
        if depth == 0:
            return i


def literal(t, i):
    """End of the string at i and its parts: (is an insert, text)."""
    parts, text, i = [], "", i + 1
    while t[i] != '"':
        if t[i] != "\\":
            text += t[i]
            i += 1
        elif t[i + 1] == "(":
            end = closing(t, i + 1)
            parts += [(False, text), (True, t[i + 2:end - 1])]
            text, i = "", end
        elif t[i + 1] == "u":
            end = t.index("}", i)
            text += chr(int(t[i + 3:end], 16))
            i = end + 1
        else:
            text += ESCAPES[t[i + 1]]
            i += 2
    return i + 1, parts + [(False, text)]


def key(parts):
    inserts = any(p[0] for p in parts)
    return "".join(("%lld" if s.startswith("count:") else "%@") if x else s.replace("%", "%%") if inserts else s for x, s in parts)


def texts(t, found, where):
    """All L("…") in a piece of code, also those inside the inserts of other strings."""
    i = 0
    while i < len(t):
        if t.startswith('L("', i) and not re.match(r"[\w.]", t[i - 1:i]):
            end, parts = literal(t, i + 2)
            found.setdefault(key(parts), where)
        elif t[i] == '"' and not t.startswith('"""', i):
            end, parts = literal(t, i)
        else:
            i = skip(t, i) or i + 1
            continue
        for insert, code in parts:
            if insert:
                texts(code, found, where)
        i = end


def in_code():
    found = {}
    for p in sorted((ROOT / "Sources" / "Notchbeacon").glob("*.swift")):
        # The self-test of the translations itself uses a text that has none on purpose.
        if p.name != "Lang.swift":
            texts(p.read_text(encoding="utf-8"), found, p.stem)
    return found


def strings(path):
    if not path.exists():
        return {}
    t, out, i = path.read_text(encoding="utf-8"), {}, 0
    pair = re.compile(r'\s*"((?:[^"\\]|\\.)*)"\s*=\s*"((?:[^"\\]|\\.)*)"\s*;')
    plain = lambda s: re.sub(r"\\(.)", lambda m: ESCAPES[m.group(1)], s, flags=re.S)
    while t[i:].strip():
        gap = re.compile(r"\s*/\*.*?\*/", re.S).match(t, i)
        m = gap or pair.match(t, i)
        if not m:
            sys.exit(f"{path.relative_to(ROOT)}, line {t.count(chr(10), 0, i) + 2}: not readable. Is a quote or semicolon missing?")
        if not gap:
            k = plain(m.group(1))
            if k in out:
                sys.exit(f"{path.relative_to(ROOT)}: twice: {k!r}")
            out[k] = plain(m.group(2))
        i = m.end()
    return out


def plurals(path):
    if not path.exists():
        return {}
    out = {}
    for k, v in plistlib.loads(path.read_bytes()).items():
        n = v["n"]
        out[k] = (v["NSStringLocalizedFormatKey"], {f: s for f, s in n.items() if not f.startswith("NS")})
    return out


def inserts(s):
    """What gets inserted, by position, whatever the order in the sentence."""
    got, place = {}, 0
    for pos, kind in re.findall(r"%(?:(\d+)\$)?(@|lld|#@n@)", s.replace("%%", "")):
        place += 1
        got[int(pos or place)] = "lld" if kind == "#@n@" else kind
    return got


def main():
    code = in_code()
    count = {k for k in code if "%lld" in k}
    if sys.argv[1:2] == ["--todo"]:
        folder = RES / f"{sys.argv[2]}.lproj"
        have = {**strings(folder / "Localizable.strings"), **plurals(folder / "Localizable.stringsdict")}
        quote = lambda s: s.replace("\\", "\\\\").replace('"', '\\"').replace("\n", "\\n")
        for k, where in code.items():
            if k not in have:
                print(f'/* {where}{", with plural forms: Localizable.stringsdict" if k in count else ""} */\n"{quote(k)}" = "{quote(k)}";\n')
        return 0
    errors, notes = [], []
    reasons = strings(RES / "en.lproj" / "InfoPlist.strings")
    for folder in sorted(RES.glob("*.lproj")):
        lang = folder.stem
        s, p = strings(folder / "Localizable.strings"), plurals(folder / "Localizable.stringsdict")
        missing = [k for k in code if k not in (p if k in count else s) and (lang != "en" or k in count)]
        if lang in COMPLETE | {"en"}:
            errors += [f"{lang}: missing ({code[k]}): {k!r}" for k in missing]
        elif missing:
            notes.append(f"{lang}: {len(missing)} of {len(code)} texts are still English, see --todo {lang}")
        errors += [f"{lang}: no longer in the code: {k!r}" for k in [*s, *p] if k not in code]
        errors += [f"{lang}: empty: {k!r}" for k, v in s.items() if not v.strip()]
        for k, v in s.items():
            want, got = inserts(k), inserts(v)
            if any(want.get(i) != t for i, t in got.items()):
                errors.append(f"{lang}: inserts do not fit: {k!r} → {v!r}")
            if want and re.search(r"%(?!%|(\d+\$)?(@|lld))", v.replace("%%", "")):
                errors.append(f"{lang}: a percent sign has to be doubled here: {v!r}")
        for k, (frame, forms) in p.items():
            need = FORMS.get(lang, {"one", "other"})
            if set(forms) != need:
                errors.append(f"{lang}: {k!r} needs the forms {', '.join(sorted(need))}")
            if any(inserts(k).get(i) != t for i, t in inserts(frame).items()) or "%#@n@" not in frame and "$#@n@" not in frame:
                errors.append(f"{lang}: inserts do not fit: {k!r} → {frame!r}")
        r = strings(folder / "InfoPlist.strings")
        if set(r) != set(reasons):
            errors.append(f"{lang}: InfoPlist.strings has other keys than the English one")
    print(*notes, *errors, sep="\n", end="\n" if notes or errors else "")
    print(f"{len(code)} texts, {len(list(RES.glob('*.lproj')))} languages, {len(errors)} errors")
    return 1 if errors else 0


sys.exit(main())
