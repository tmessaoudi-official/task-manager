# 4. Capture

Capture must take one breath: open, type or paste one line, save. The parser is deterministic and works offline; no AI model is involved in Phase 1.

## 4.1 Quick-add

**CAP-001** · M1 · both — Quick-add is one tap away from every screen of the app (a persistent add button) and opens as a sheet with the keyboard up and the cursor in a single text field. From tap to typing-ready takes at most 300 ms on the reference phone.
- Accept: a frame-timed test on the reference phone measures tap-to-focus at or under 300 ms on Today, Inbox, Browse and Mirror.

**CAP-002** · M1 · both — Parsing is one pure function: `parse(text, now, zone, language, settings, projects, tags, moments) → Draft`. It reads no clock, no database and no network by itself. The same input always gives the same draft.
- Accept: the parser's unit tests run with an injected `now` of `2026-12-02T10:00` in Europe/Paris, or that of the row, and never call the system clock (enforced by a lint that bans `DateTime.now()` in the parser package).

**CAP-003** · M1 · both — The parser recognises these token classes. Keywords match without regard to case or accents, with one exception: a three-letter weekday abbreviation matches in lower case only, or capitalised when it is the very first word of the input, where phone keyboards capitalise by themselves. For matching, the typographic apostrophe `’` equals `'`, and a no-break space, wide or narrow, equals a space, because French keyboards and pasted text use them; the title keeps the apostrophe as typed. So in "dîner Sam 20h" Sam is a name, and in "dîner sam 20h" and "Sam 20h dîner" it is samedi. Known limit: a French input that starts with the name Sam is read as Saturday; the chip shows it and one tap undoes it (CAP-011).

| Class | Form | Result | Since |
|---|---|---|---|
| Note | `//` at the very start | The item is a note; in it only `#`, `@` and, from M4, `&` are tokens, everything else stays text; quotes and backslashes work as in CAP-009 | M1 |
| Project | `#name`, `#"two words"`, of 80 characters at most | Project, created on save if new | M1 |
| Tag | `@name`, of 40 characters at most | Tag, created on save if new; several allowed | M1 |
| Priority | `!1`, `!2`, `!3` | Priority 1 to 3 | M1 |
| Level | `!whisper`, `!nudge`, `!nag`, `!alarm`; `!!` = nag, `!!!` = alarm | Nag level | M1 |
| Estimate | `~30m`, `~45min`, `~2h`, `~1h30` | Estimate in minutes | M1 |
| Extra reminder | `^15m`, `^2h`, `^1d` (`^1j` in French) | A reminder that long before the due time, in addition to the automatic one | M1 |
| Moment | `&label` | A reminder at that Moment | M4 |
| Date | see CAP-004 | Due date | M1 |
| Time | see CAP-005 | Due time | M1 |
| Recurrence | see CAP-007 | Recurrence rule | M2 |

Boundaries, for every class. A token starts at the start of the text or after a space, and ends at a space, at the end of the text, or before a trailing `.` `,` `;` `:` `!` or `?`, which is dropped with it; `!!` and `!!!` are level tokens only when they stand alone. An unquoted name is made of letters, digits, `-` and `_`. Where two tokens overlap, the longest wins, then the leftmost. A linking word directly before a token is dropped with it: `at`, `à` or `vers` before a time, `on`, `le`, `this` or `ce` before a weekday or a day and month, `by`, `before`, `pour`, `avant` or `d'ici` before any date or time. A token whose value the schema does not allow (an estimate over 24 hours, a reminder more than 28 days ahead) stays text. `^` counts from the due time, or from the `all_day_reminder_time` setting on an all-day task; with no due it stays text, and the preview says that it needs a date.

Doubt. A wrong guess takes words out of the title and rings at a time nobody asked for; a form that is left alone costs one tap. A form with an everyday second meaning is therefore a token only when what stands beside it settles the matter:

| Form | A token only | Stays text |
|---|---|---|
| A bare hour after `at` or `à`; `le 15`; a bare day number after a weekday; the fractions `1/2` `1/3` `2/3` `1/4` `3/4` | At the end of the text, before punctuation or another token, or (not the fractions) before a word such as `with`, `for`, `in`, `avec`, `pour`, `chez` or at the start of the text; a fraction also after a linking word ("party on 1/2") | "à 20 euros", "at 3 flats", "le 06 12 34 56 78", "buy 1/2 lb", "samedi 3 baguettes" (samedi alone is then the date) |
| `24/7` | Before another date or a time, or after a linking word ("party on 24/7") | "support 24/7" |
| `jeu`, `mer`, `sun`, `sat`, `wed` | Beside a date or a time, or as the last word when no article or the like stands before it | "acheter un jeu", "sun cream", "à la mer" |
| `1h` to `4h59` written with `h`, and any number of `heures`, without `at` or `à` and without a part of the day | Directly after a date | "1h de sport", "réviser 2h demain", "travailler 8 heures" |

- Accept: every row of `corpus/quick-add.tsv` whose `since` milestone has shipped produces exactly the expected draft.

**CAP-004** · M1 · both — Date forms.

| English | French | Meaning |
|---|---|---|
| `today`, `tod` | `aujourd'hui`, `auj` | Today |
| `tomorrow`, `tmr` | `demain`, `dem` | Tomorrow |
| `day after tomorrow`, `the day after tomorrow` | `après-demain`, `après demain` | In two days |
| `monday` … `sunday`, `mon` … `sun` | `lundi` … `dimanche`, `lun` `mar` `mer` `jeu` `ven` `sam` `dim` | The next such day strictly after today |
| `next <weekday>`, `<weekday> next week` | `<jour> prochain`, `<jour> (de) (la) semaine prochaine` | That weekday in the week after the current one |
| `next week` | `semaine prochaine`, `la semaine prochaine` | The first day of next week, per the `week_start` setting |
| `in N day(s)`, `in N week(s)`, `in N month(s)` | `dans N jour(s)`, `dans N semaine(s)`, `dans N mois` | Today plus N; for months, the same day number, or the last day of a shorter month |
| `15/3`, `15/03/2027` | same | Day/month, always in that order |
| `dec 15`, `15 dec`, `december 15`, `dec 15th`, `1st january`, each also with a year (`15 dec 2027`, `december 15, 2027`) | `15 déc`, `15 décembre`, `1er mars`, `15 décembre 2027` | That day; month names and their standard abbreviations |
| — | `le 15` | Day 15 of this month, or if it is past, of the next month that has that day |
| — | `le 3 du mois prochain` | Day 3 of the next month |
| `friday 11th`, `friday the 11th`, `friday 11` | `lundi 14` | The next day 14 that is a Monday, within two months. When there is none, the number counts as `le 14` does and the preview names the weekday (CAP-011); `friday 11` without `th` is then only a Friday |
| `from monday to friday`, `from dec 3 to dec 17` | `du 3/8 au 17/8`, `du 3 au 17 août`, `de lundi à vendredi` | The first day; the words stay in the title |
| `2027-01-15` | same | ISO date |

Month abbreviations. A dot after one belongs to it: "15 déc. 2027". English: `jan` `feb` `mar` `apr` `may` `jun` `jul` `aug` `sep` `sept` `oct` `nov` `dec`. French: `janv` `févr` `fév` `mars` `avr` `mai` `juin` `juil` `août` `sept` `oct` `nov` `déc`. A month name is a date only together with a day number: "we may need a plan" has no due. In French `mar` is always mardi. A date that does not exist (`31/2`) is not a token. A day may carry its ordinal ending only beside a month name or a weekday, and only the right one (`1st`, `2nd`, `3rd`, `11th`; in French `1er`): "read the 5th chapter" and "dec 15st" have no due, and `le 1er` alone stays text. A weekday (also "next friday", "vendredi prochain") directly before one of these dates, with or without a comma or `le` between them, belongs to it: "vendredi 4 décembre" and "friday, dec 4th" are one token. When that date is another weekday, the date counts and the preview says which day it is (CAP-011). After a comma a year counts only when it is this year or later, so "dec 15, 2000 steps" keeps "2000 steps". Past-relative words ("yesterday", "hier") are not date tokens.
- Accept: the date rows of the corpus pass in both languages, including QA43, QA44 and QF01.

**CAP-005** · M1 · both — Time forms.

| Form | Meaning |
|---|---|
| `15:30`, `15h30`, `15h`, `15 h 30`, `15 h`, `9am`, `9 am`, `3:30pm`, `3:30 pm`, `9 p.m.` | That time |
| `5 o'clock`; `à 10 heures`, `à 10 heures 30` | As `at 5`, `à 10` and `à 10:30` |
| `8h et demie`, `8h et quart`, `9h moins le quart`, `midi et demi` | Half past, a quarter past, a quarter to; `minuit moins le quart` is 23:45 on the day that is named |
| `at 15`, `at 5` / `à 15`, `à 5` | A bare hour, valid only after `at` or `à`: 1 to 6 means afternoon (13:00 to 18:00), 7 to 23 is taken as written, 0 is midnight |
| `at 3:30` / `à 3:30` | After `at` or `à`, an hour of 1 to 6 written `H:MM` also means afternoon (15:30). With a leading zero (`03:30`) or in the form `3h30` it is taken as written |
| `noon` / `midi` | 12:00 |
| `midnight` / `minuit` | 00:00. With a date it is the night that ends that day: "dec 31 midnight" and "vendredi à minuit" are 00:00 of the day after |
| `ce midi` | Today at 12:00 |
| `from 2pm to 4pm`, `between 2 and 4pm`, `14h-16h` / `de 14h à 16h`, `entre 8h et 12h` | The first time; the words stay in the title. One of the two is written as a time, and a bare number takes the form of the other |
| `morning` / `matin`, `afternoon` / `après-midi`, `après midi`, `aprem`, `evening` / `soir` | The matching day-part setting |
| `8h du matin`, `3h de l'après-midi`, `8h du soir`; `8 in the evening` | The time with its day-part; `du`, `de l'` and `in the` belong to the token only between a time and a day-part |
| `this morning`, `this afternoon`, `this evening` / `ce matin`, `cet après-midi` | Today at the day-part setting, also when that time has passed |
| `tomorrow night`, `friday night` | That day, read as `tonight` is; `night` without a date directly before it stays text |
| `tonight` / `ce soir` | Today at the `daypart_night` setting |
| `in N min`, `in N minute(s)`, `in N hour(s)`, `in 30m`, `in 2h`, `in 1h30`, `in an hour`, `in half an hour` / `dans N min`, `dans N minute(s)`, `dans N heure(s)`, `dans 2h`, `dans 1h30`, `dans une heure`, `dans une demi-heure`, `dans un quart d'heure` | Now plus N, rounded up to the minute |

A day-part or `tonight` directly before or after a clock time is one token with it: it gives the date (`tonight` is today) and settles the half of the day. With `afternoon`, `evening` or `tonight` an hour of 1 to 11 without `am` or `pm` is taken after noon; with `morning` it stays before noon, also for hours 1 to 6 after `at`. With `tonight`, 12 is midnight and 1 to 3 are the small hours of the night that follows: "tonight at 12" is tomorrow at 00:00 and "tonight 1:30" is tomorrow at 01:30. "tomorrow evening 7:30" is 19:30 and "tomorrow morning at 5" is 05:00. With `evening` or `tonight`, `midnight` and a time that is before `day_start` as written (`1am`, `0h30`) belong to the night that follows, so the date is one day later: "tonight at midnight" is tomorrow at 00:00. `today` with `midnight` means the same.

A number with none of these markers is never a time: "buy 2 apples" has no due.
- Accept: the time rows of the corpus pass, including "meeting at 5" giving 17:00 and "buy 2 apples" giving no due.

**CAP-006** · M1 · both — Resolution rules. Day words (`today`, `tomorrow`, weekday names, `in N days`) count from the current logical day (DAT-008): with a day that starts at 04:00, at 00:30 on 3 December the day is still 2 December, so "tomorrow 9:00" is 3 December, 09:00. The result is an ordinary calendar date and clock time. Between midnight and `day_start`, `today` or `tonight` with a time means the next instant at which the clock shows that time. A time with no date means the next instant at which the clock shows it, at least one minute ahead. A date with no time is an all-day due. A day and month with no year means the next such date that is not in the past. When several date tokens or several time tokens appear, the last one is used and the earlier ones stay in the title. A written time wins over the usual hour of a part of the day, and a part beside a day word says which half of the day a clock elsewhere in the line means: "dinner at 8 with mum tomorrow evening" is due at 20:00.
- Accept: at 10:00, "take pills at 8" resolves to tomorrow 08:00; on 2 December, "15/3" resolves to 15 March of the next year; the rows of the corpus with their own `now` pass.

**CAP-007** · M2 · both — Recurrence forms, each producing the RRULE shown. Property order in the stored rule is always `FREQ`, `INTERVAL`, `BYDAY`, `BYMONTHDAY`, then `UNTIL` or `COUNT`; `INTERVAL` is omitted when it is 1.

| English | French | RRULE |
|---|---|---|
| `every day`, `daily` | `tous les jours`, `chaque jour` | `FREQ=DAILY` |
| `every N days` | `tous les N jours` | `FREQ=DAILY;INTERVAL=N` |
| `every week`, `weekly` | `chaque semaine`, `toutes les semaines` | `FREQ=WEEKLY` |
| `every N weeks` | `toutes les N semaines` | `FREQ=WEEKLY;INTERVAL=N` |
| `every monday`, `every monday and thursday` | `chaque lundi`, `tous les lundis et jeudis` | `FREQ=WEEKLY;BYDAY=MO,TH` |
| `every weekday` | `tous les jours ouvrés` | `FREQ=WEEKLY;BYDAY=MO,TU,WE,TH,FR` |
| `every month`, `monthly` | `chaque mois`, `tous les mois` | `FREQ=MONTHLY` |
| `every month on the 15th` | `tous les mois le 15` | `FREQ=MONTHLY;BYMONTHDAY=15` |
| `every last day` | `le dernier jour du mois` | `FREQ=MONTHLY;BYMONTHDAY=-1` |
| `every first monday`, `every last friday` | `chaque premier lundi`, `chaque dernier vendredi` | `FREQ=MONTHLY;BYDAY=1MO`, `FREQ=MONTHLY;BYDAY=-1FR` |
| `every year`, `yearly` | `chaque année`, `tous les ans` | `FREQ=YEARLY` |
| `every! …` | `tous les! …`, `chaque! …` | Same rule. With the forms that have only a unit and a number (day, week, month, year), in `after_completion` mode (REC-004). With a form that names days, in `fixed` mode: the next such day after the completion is what that mode gives already (REC-003), so the `!` changes nothing |

The first occurrence is the date token when one is given, otherwise the first date on or after today that is one of the days the rule names, today being left out when the time has already passed. A rule that names no day accepts any date: at 10:00, "every 3 days 8:00" starts tomorrow, as "8:00" alone would (CAP-006). A weekday given as a separate date token sets the first occurrence and adds no `BYDAY`.
- Accept: the recurrence rows of the corpus pass; the quick-add preview shows the next three occurrences before saving.

**CAP-008** · M1 · both — Language. The parser tries the app's language first. A word it does not recognise is then tried in the other language, but only if it is a full word or a multi-word expression; abbreviations of three letters or fewer are never taken from the other language. Clock times are the same in both, so a day-part of either language right after one belongs to it: `8h du soir` is 20:00 in an English app too.
- Accept: in English, "dentiste demain 15h" gets tomorrow's date, and "dinner sam 20h" keeps "sam" in the title; in French, "dîner sam 20h" resolves to Saturday (rows QA41, QA42, QA92 to QA94, QF36, QF70).

**CAP-009** · M1 · both — Literal text. A token preceded by a backslash is kept as text without the backslash; the backslash covers the longest token that starts there, so `\next friday` leaves no `friday` behind. Text inside double quotes is kept as text without the quotes. At most one project is taken (the last); any number of tags.
- Accept: `email \#hashtag report friday` gives the title "email #hashtag report"; `"read 1984" tomorrow` gives the title "read 1984".

**CAP-010** · M1 · both — The title is what remains after recognised tokens are removed, with each run of spaces, of whatever kind, made one ordinary space and the ends trimmed. A draft whose title is empty, or longer than 500 characters, cannot be saved, and the field says why; nothing is cut.
- Accept: typing only "tomorrow 15:00" disables Save and shows "Add a few words to describe it".

**CAP-011** · M1 · both — While typing, each recognised token is highlighted inside the field, and a preview line under the field states the result as chips, one for each token ("Thu 3 Dec", "15:00", "Inbox", "nudge"). The chips are ordinary controls of at least 48 by 48 dp, with a label for screen readers; the highlight in the field is not a control. Tapping a chip turns its token back into plain text by writing a backslash before it (CAP-009). When the draft is a task that will get no reminder, the preview says "no reminder" in place of the level. When all its reminders lie in the past, so that none will come (REM-003, UIX-006), the preview says "This time has passed: no reminder will come". When the weekday written before a date does not fit it (CAP-004), the preview says "15 December is a Tuesday". From M3 the preview line can also carry the duplicate hint of ADP-020 and the project and tag chips of ADP-021.
- Accept: typing "sunset photos sat 17:00" highlights "sat" and "17:00"; tapping the chip of "sat" restores it to the title and the preview changes to "Today, 17:00"; "pay rent next friday" shows "no reminder"; at 20:30, "call mum tonight" shows the message about the passed time.

**CAP-012** · M1 · both — Saving: the send key saves, shows "Saved · Undo" (for the time UIX-010 gives), clears the field and keeps the sheet open for the next capture. From M3 that confirmation can carry the repeat proposal of ADP-022. Closing the sheet with unsaved text keeps the text for the next opening, in memory only: it is gone when the system stops the app. An item with no project goes to the Inbox. When it cannot be stored, the field keeps the text and says so, and nothing says "Saved".
- Accept: three captures in a row need three lines of typing and three presses of the send key, with no other tap.

**CAP-013** · M1 · both — Parsing a 200-character input takes at most 5 ms at the median and 20 ms at the 99th percentile on the reference phone, so the chips keep up with typing.
- Accept: a benchmark over the corpus inputs padded to 200 characters reports median and 99th percentile within those limits.

**CAP-014** · M1 · both — Pasting text with several lines offers two choices before saving: "One item per line" (each line parsed on its own) or "One item, rest as body" (first line parsed, the rest stored in the body). Lines that are empty are skipped; a line that would be left without a title ("tomorrow") is saved as a plain task with its own words as title and no due. Above 50 lines that are not empty, Save is disabled with a message for both choices; a line longer than a title (CAP-010) disables the first choice, and a rest of more than 100,000 characters the second. Nothing is cut.
- Accept: pasting five lines and choosing "One item per line" creates five items and one Undo that removes all five.

## 4.2 Capture from outside the app

**CAP-015** · M3 · differs — Sharing text or a link from another app to Nagdone opens quick-add pre-filled: the shared subject or, failing that, the first line becomes the title, and the full shared text goes to the body. Nothing is saved until the user presses save. Images and files are not accepted in Phase 1.
- Accept: sharing a web page from a browser opens quick-add with the page title as title and the URL in the body; cancelling leaves no item.
- iPhone: mechanism: a share extension that hands the text to the app. Limit: an extension has a small memory budget and cannot show the full Flutter sheet. Fallback: the extension saves straight to the Inbox with a confirmation banner. [Unverified: extension limits from recall; Phase 2 spike LTR-004]

**CAP-016** · M3 · android — A Quick Settings tile named "Nagdone: add" opens quick-add. On a locked phone it first asks for unlock.
- Accept: with the tile added, pulling down the shade and tapping it opens quick-add in at most two taps from any app.
- iPhone: mechanism: a Control Center control that opens the app on quick-add. [Unverified: controls API not researched; Phase 2 spike LTR-004]

**CAP-017** · M3 · both — Long-pressing the app icon offers three shortcuts: New task, New note, Today.
- Accept: each shortcut opens the named destination from a cold start.

**CAP-018** · M3 · differs — A home-screen widget shows up to five open tasks for today with a checkbox each and an add button that opens quick-add. Its behaviour is specified in AND-009.
- Accept: ticking a checkbox on the widget marks the task done within 1 second without opening the app.
- iPhone: mechanism: a WidgetKit widget with toggle buttons backed by app actions. Limit: buttons and toggles only; inactive while the phone is locked. [Verified: exploration report §4.3]

**CAP-019** · M3 · both — Quick-add has a task/note switch. Starting the text with `//` sets it to note; the switch and the prefix stay in step.
- Accept: typing `// idea` flips the switch to note; flipping it back removes the `//`.

**CAP-020** · M4 · both — The `&label` token attaches a reminder at the Moment with that label. If no such Moment exists, the token stays as text and the preview offers "Create Moment 'label'".
- Accept: with a Moment labelled "car", "buy bread &car" creates a task with one Moment reminder and no due.
