# Translating Notchbeacon

The code holds every text once, in English. Each other language is a folder in `Resources`, named after its code:

```
Resources/de.lproj/Localizable.strings       the texts
Resources/de.lproj/Localizable.stringsdict   texts with a number, one entry per plural form
Resources/de.lproj/InfoPlist.strings         why macOS asks for calendar, microphone and so on
```

Notchbeacon follows the language of the Mac, or the choice under Settings → General. What has no translation appears in English, so an unfinished language is fine.

## Improve a translation

Open `Localizable.strings` of your language, on GitHub with the pencil button. Every line is `"English" = "translation";` and only the right side changes. Then open a pull request.

- `%@` stands for something that gets inserted: a name, a time. If your language needs another order, number them: `"%@ of %@"` → `"%2$@ / %1$@"`.
- In texts with inserts a percent sign is written twice: `%%`.
- `##` and what follows never appears. It tells apart two texts that are the same in English only: `"now##running"`.
- Keep quotes inside a text as `\"`, or use the ones of your language.
- The island is small. If a text is longer than the English or German one, look for a shorter way to say it.

## Add a language

Example: Italian.

1. Copy `Resources/en.lproj` to `Resources/it.lproj` and translate `InfoPlist.strings` and `Localizable.stringsdict`. The forms your language needs (`one`, `few`, `many`, `other`) are listed in [the CLDR table](https://www.unicode.org/cldr/charts/latest/supplemental/language_plural_rules.html); the check below knows some of them, add yours to `FORMS` there if it differs from English.
2. `scripts/check-translations.py --todo it > Resources/it.lproj/Localizable.strings` writes all texts, ready to be translated. Leave out those with plural forms, they belong into the other file.
3. Check it:

```bash
scripts/check-translations.py                                        # missing texts, wrong inserts, wrong plural forms
swift build -c release && BEACON_LANG=it .build/release/Notchbeacon --selftest    # does every text fit
BEACON_LANG=it .build/release/Notchbeacon --snapshot out.png home-work --notch     # what it looks like
```

The language then shows up in the settings by itself.

## New texts in the code

`L("Later")`, with inserts `L("Open \(name)")`, with a number that decides about the word next to it `L("\(count: n) files")`. Whole sentences only, never pieces put together, because the order of words differs. Then add the German text; the check on GitHub fails without it. The log, test messages and sample data (`Lang.sample`) do not go through `L`.
