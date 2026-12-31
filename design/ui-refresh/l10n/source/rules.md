# Revising the six translations of "Studio Display"

A small Windows tray tool. The user has a laptop and, on a Thunderbolt cable, an external display (Apple Studio Display XDR). The tool brings the external display back to 5K60 and HDR ("repair") and lets the brightness keys of the keyboard set the external display. The computer's own screen is the built-in screen of the laptop.

A reader (Claude, not a native speaker) who had not seen the source has read each translation, translated it back and compared it with the source.

## Where the texts appear

- `word.*` big word on the coloured band of the panel, one or two words, the present situation; very narrow
- `line.*` tooltip of the tray icon; `row.*` / `val.*` the five rows and the value at their right end; `bright.*` next to the brightness sliders
- `need.*` four parts: heading, how things are, what to do (`who.you`, `who.auto` or `who.back` is put in front automatically), what follows if it does not help
- `body.*`, `ask.*` text below an open row, and a question before something happens (heading, text, button that does it, button that does not)
- `btn.*`, `sw.*`, `menu.*` buttons, switches, context menu
- `stage.*`, `sum.*`, `meta.*`, `acts*`, `black`, `win.*` the repair window; `note.*` Windows notices (heading, text)
- `{0}` `{1}` `{2}` `{hz}` `{pic}` are placeholders and stay. `{hz}` becomes 60 or 120, `{pic}` a resolution such as 2560 × 1440

## Files (S = the working folder, use Git Bash; `tools` and `tr` of it are kept here, build.pl makes `out`, the tables of the readers are not kept)

- `S/review/<tag>.tsv` one text per line: key, Chinese source, English source, present text, remarks of the reader (level | problem | proposal), comparison with the source (要 = change needed, 不要 = not needed | difference | proposal). `[SOURCE CHANGED]` marks a source text that was reworded today.
- `S/back/<tag>/issues.tsv` the remarks themselves. A few rows speak for a whole group (their key ends in 等 N 条) and are therefore NOT in the table: read them there.
- `S/tr/<tag>.json` the working file. Never edit it by hand. Write your changes to `S/review/<tag>.changes.txt`, one per line: `section.key JSON-value`, where a text with several parts is given as the whole list, for example
  `word.multi "複数接続"` or `need.multi ["…", "…", "…"]`; for keys without a section just `noteClick "…"`. Lines that start with # are ignored.
  Then: `cd S && perl tools/set.pl tr/<tag>.json < review/<tag>.changes.txt`, which must report 没找到 0 条.
- In `S/tr/*.json` a `~` stands for a no-break space (between number and unit, before `%`, and in French before : ; ? ! » and after «, where a normal space is converted automatically). Exception: in ko `~` is the sign of a range.
- Build and check, only your own language: `cd S/tools && perl build.pl ../../../strings.json ../tr ../out <tag> && perl check.pl ../../../strings.json ../out <tag>`. It must end with `problems: <tag> 0`. Lines with `?` are only for a look: a word in quotes that is the name of something in Windows is right, a button of ours that has another name is wrong.
- Terms, and how Windows itself says things in each language: `../l10n.md`, the part 用词.

## How to decide

1. Every remark of level A or B, every row marked 要 and every `[SOURCE CHANGED]` row gets a decision: changed, or left with a reason. Where the two reviewers disagree, the comparison with the source wins. Take a C only where it really helps.
2. A proposal is only a proposal. Check its grammar, that it says what the source says, and that it fits the texts around it. Write a better one where you can.
3. A term is changed everywhere at once, also in texts without a remark.
4. The user looks for exactly one thing: what is the matter, and is it my turn? Whatever the user must do is a request; whatever happens by itself says so ("automatically"). If the user is to press a button, name the button in quotes exactly as it is written on it (`btn.find`, `btn.repair`, `btn.back5k`, `btn.only`, `btn.both`).
5. External and built-in are never mixed up. Every text that names a screen must make clear at first sight which one it is.
6. "Stuck" (still running, no progress) and "stopped" (it is over) must not use the same word. "Windows is not responding" in the fixed wording that Windows uses for a hung program is forbidden: it makes people force a restart. The source of `line.unread` now says: the state of the display cannot be read.
7. The "fallback picture" (兼容画面) is a simple 2560 × 1440 display mode that the user can pick when a repair does not get on. zh-Hant: 相容模式. ko: 호환 모드. es: imagen básica. ja, de, fr: keep the present term unless you know a clearly better one; then change it everywhere.
8. ja: no あなた. zh-Hant: wording of Taiwan (離開 for quitting the app, 空白鍵, 斷線, 無法). fr: no-break space before : ; ? ! % » and after «. es: tú. de: Sie or infinitives. fr: vous.
9. Space is measured. A new text must not be longer than the present one, or only by a few letters where the meaning needs it. `word.*`: zh-Hant, ja and ko at most 5 signs; de, fr, es at most 11 letters. `line.*` at most 43 characters in total. Headings stay on one line if they were on one line. Buttons stay short.
10. `noteClick` holds pairs `words=replacement`, separated by `|`. Where a notice cannot be clicked, the program replaces the words in every `note.*` text. After that no text may ask for a click any more, and every sentence must still be correct. The check looks for that.
11. Numbers, 5K60, HDR, SDR, USB, Windows PowerShell and Studio Display stay as they are. Typographic quotes of the language, no straight ones.
