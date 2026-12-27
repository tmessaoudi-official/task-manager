#!/usr/bin/env python3
"""Proves the tests of app/lib/domain: with one planted error at a time, the tests of its file must fail.

Usage: python3 tools/test_domain.py [part of a file or error name]        needs Flutter and `flutter pub get` in app/
"""
import json
import os
import pathlib
import shutil
import subprocess
import sys
import tempfile

ROOT = pathlib.Path(__file__).resolve().parent.parent

# file in app/lib/domain, name, the text to change, the error
CASES = [
    ("quick_add", "longest wins", "(b.end - b.start) - (a.end - a.start)", "(a.end - a.start) - (b.end - b.start)"),
    ("quick_add", "logical day", "today = logicalDay(now, zone, dayStart: settings.dayStart)", "today = dateOf(toWall(now, zone))"),
    ("quick_add", "today before day start", "date == null || date.today && today != calendar", "date == null"),
    ("quick_add", "night after", "nightAfter: small || late && (clock.midnight || minute < settings.dayStart)", "nightAfter: small"),
    ("quick_add", "midnight ends the day", "time!.nightAfter || time.midnight", "time!.nightAfter"),
    ("quick_add", "one minute ahead", "now.add(const Duration(minutes: 1))) ?", "now) ?"),
    ("quick_add", "round up", "const Duration(minutes: 1) - const Duration(microseconds: 1)", "Duration.zero"),
    ("quick_add", "week start", "7 + (weekday - settings.weekStart) % 7", "8 + (weekday - settings.weekStart) % 7"),
    ("quick_add", "article a", "language == Language.fr || source.slice", "true || source.slice"),
    ("quick_add", "28 days", "minutes <= 28 * 1440", "minutes <= 60 * 1440"),
    ("quick_add", "short words of the other language", "if (!own && word.length <= 3) return null;", ""),
    ("quick_add", "small hours come after", "nightAfter: small || late", "nightAfter: late"),
    ("quick_add", "tonight at 12", "(hour == 12 || hour >= 1 && hour < 4)", "(hour >= 1 && hour < 4)"),
    ("quick_add", "tonight at 1:30", "(hour == 12 || hour >= 1 && hour < 4)", "(hour == 12)"),
    ("quick_add", "small hours only tonight", "part == _Part.night && !clock.half && (hour", "!clock.half && (hour"),
    ("quick_add", "du matin", "|| article == \"de l'\") && !afterClock", "|| article == \"de l'\")"),
    ("quick_add", "du soir in an English app", "read(language) ?? read(Language.values[1 - language.index])", "read(language)"),
    ("quick_add", "9 am", r"(\d{2}))?\s*(am|pm|", r"(\d{2}))?(am|pm|"),
    ("quick_add", "13 pm", "hour < 1 || hour > 12 ||", "hour < 1 ||"),
    ("quick_add", "ordinal ending", "if (!_isOrdinal(day, match.namedGroup('nth'))) return null;", ""),
    ("quick_add", "2000 steps", "int.parse(year!) < today.year", "false"),
    ("quick_add", "comma before the year", "[_dayMonthEn, _monthDayEn, _monthDayYearEn]", "[_dayMonthEn, _monthDayEn]"),
    ("entry", "a completed task is closed", "completedAt == null && deletedAt == null &&", "deletedAt == null &&"),
    ("entry", "a deleted task is closed", "completedAt == null && deletedAt == null &&", "completedAt == null &&"),
    ("entry", "opened again", "completedAt == null ? this.completedAt : completedAt.$1", "completedAt?.$1 ?? this.completedAt"),
    ("history", "something new", "if (before == null) return [change(EventKind.created)];", "if (before == null) return const [];"),
    ("history", "Trash is no completion", "if (after.deletedAt != null) return const [];", ""),
    ("history", "back from Trash", "if (before.deletedAt != null) return [change(EventKind.restored)];", ""),
    ("history", "completed", "before.isOpen && after.completedAt != null", "false"),
    ("history", "opened again", "!before.isOpen && after.isOpen", "false"),
    ("history", "old and new", "change(EventKind.rescheduled, was, due)", "change(EventKind.rescheduled, due, was)"),
    ("history", "all day", "minute == null ? 10 : 16", "16"),
    ("entry", "a dropped task is closed", "deletedAt == null && !isDropped", "deletedAt == null"),
    ("entry", "dropped stays dropped", "isDropped ?? this.isDropped", "isDropped ?? false"),
    ("history", "dropped", "before.isOpen && after.isDropped", "false"),
    ("purge", "Trash is not over", "entry.deletedAt != null && !isInTrash", "entry.deletedAt != null || !isInTrash"),
    ("purge", "a living item", "entry.deletedAt != null && !isInTrash", "!isInTrash"),
    ("purge", "no promise", "      run.promise &&\n", ""),
    ("purge", "a live run", "      run.outcome != null &&\n", ""),
    ("purge", "a cancelled run", "      run.outcome != RunOutcome.cancelled &&\n", ""),
    ("purge", "90 days", "const _scoredDays = 90;", "const _scoredDays = 91;"),
    ("purge", "89 days", "const _scoredDays = 90;", "const _scoredDays = 89;"),
    ("purge", "the day of the run", "logicalDay(run.scheduledAt, zone, dayStart: dayStart)", "logicalDay(run.scheduledAt, zone, dayStart: 0)"),
    ("purge", "the text goes", "title: '-',", "title: entry.title,"),
    ("purge", "other reminders go", "[...entry.task.reminders.where((reminder) => named.contains(reminder.id))]", "entry.task.reminders"),
    ("ports", "another title is a change", "[id, title, detail, level.name,", "[id, detail, level.name,"),
    ("ports", "another second line is a change", "[id, title, detail, level.name,", "[id, title, level.name,"),
    ("ports", "another level is a change", "[id, title, detail, level.name,", "[id, title, detail,"),
    ("ports", "another time is a change", ", for (final fire in plan) fire.at.millisecondsSinceEpoch]", "]"),
    ("nag_plan", "quiet end", "minute >= start || minute < end;", "minute >= start || minute <= end;"),
    ("nag_plan", "quiet end by day", "minute < end : minute", "minute <= end : minute"),
    ("nag_plan", "alarm ignores quiet", "if (level != NagLevel.alarm) at", "at"),
    ("nag_plan", "repeated hour", "held.isBefore(at) ?", "false ?"),
    ("zone", "first of two", "in {before, after}", "in {after, before}"),
    ("zone", "gap", "return wall.subtract(before);", "return wall.subtract(after);"),
    ("zone", "day start", "return instant.isBefore(start) ? date.subtract(const Duration(days: 1)) : date;", "return date;"),
    ("zone", "a day before", "due.add(Duration(days: offsetMin ~/ _day))", "due"),
    ("zone", "looks back too short for New Zealand", "_offsetAt(wall.subtract(const Duration(days: 1)), zone)", "_offsetAt(wall.subtract(const Duration(hours: 12)), zone)"),
    ("zone", "looks ahead too short for America", "_offsetAt(wall.add(const Duration(days: 1)), zone)", "_offsetAt(wall.add(const Duration(hours: 3)), zone)"),
    ("runs", "promise only at the due", "at.isBefore(due)) continue;", "false) continue;"),
    ("runs", "first promise", "at.isBefore(_step0(first)!.at)", "_step0(first)!.at.isBefore(at)"),
    ("runs", "tie of two promises", "at.isBefore(_step0(first)!.at)", "!at.isAfter(_step0(first)!.at)"),
    ("runs", "whisper promises", "if (_level(reminder) == NagLevel.whisper) return false;", ""),
    ("runs", "whisper blocks the promise", " || _level(other) == NagLevel.whisper", ""),
    ("runs", "disabled reminder promises", " || !other.enabled", ""),
    ("runs", "60 minutes", "_grace = Duration(minutes: 60)", "_grace = Duration(minutes: 59)"),
    ("runs", "a snooze gives no hour", "hourFrom: at.isAfter((rang ?? scheduledAt).add(_grace)) ? null : until,", ""),
    ("runs", "a late snooze gives an hour", "at.isAfter((rang ?? scheduledAt).add(_grace)) ? null : until", "until"),
    ("runs", "hour after hour", "at.isAfter((rang ?? scheduledAt).add(_grace))", "at.isAfter((rang ?? hourFrom ?? scheduledAt).add(_grace))"),
    ("runs", "a snooze in the last minute", "at.isAfter((rang ?? scheduledAt).add(_grace)) ? null : until", "at.isBefore((rang ?? scheduledAt).add(_grace)) ? until : null"),
    ("runs", "hour from the press", ".add(_grace)) ? null : until", ".add(_grace)) ? null : at"),
    ("runs", "hour of the time in the plan", "(rang ?? scheduledAt).add", "scheduledAt.add"),
    ("runs", "snooze not counted", "    snoozeCount: snoozeCount + 1,\n", ""),
    ("runs", "snooze from the press", "    chainStart: until,\n", "    chainStart: at,\n"),
    ("runs", "whole day", "if (!run.promise || task.dueDate == null || task.dueMinute != null) return hour;", "return hour;"),
    ("runs", "whole day ends exclusive", "dayEnd.subtract(const Duration(milliseconds: 1))", "dayEnd"),
    ("runs", "a whole day ends a millisecond early", "Duration(milliseconds: 1)", "Duration(milliseconds: 2)"),
    ("runs", "whole day or an hour", "last.isAfter(hour) ? last : hour", "last"),
    ("runs", "early is kept", "isEarly(run) || !now", "!now"),
    ("runs", "early closes", "if (isEarly(run) && !now.isBefore(_due!) && run.start.isBefore(_due)) return _cancelled(run);", ""),
    ("runs", "early closes at the due", "!now.isBefore(_due!) && run.start", "now.isAfter(_due!) && run.start"),
    ("runs", "early snooze stays", " && run.start.isBefore(_due)) return", ") return"),
    ("runs", "early after the due", "if (_due != null && at.isBefore(_due) && !now.isBefore(_due)) return false;", ""),
    ("runs", "posted is final", "if (run.posted ?? !run.scheduledAt.isAfter(now)) return run;", ""),
    ("runs", "no row counts as posted", "run.posted ?? !run.scheduledAt.isAfter(now)", "run.posted ?? false"),
    ("runs", "closed task", "reminder == null || !task.open", "reminder == null"),
    ("runs", "day end by the clock", "toInstant(task.dueDate!.add(Duration(days: 1, minutes: settings.dayStart)), _dueZone)", "toInstant(task.dueDate!, _dueZone).add(Duration(days: 1, minutes: settings.dayStart))"),
    ("runs", "day end in the zone of the phone", "settings.dayStart)), _dueZone);", "settings.dayStart)), zone);"),
    ("runs", "snoozed is left alone", "if (run.chainStart != null) return run;", ""),
    ("runs", "new key past", "return step0.at.isAfter(now) ? _cancelled(run) : run;", "return _cancelled(run);"),
    ("runs", "cancelled returns", "return outcome == RunOutcome.cancelled || outcome == RunOutcome.kept;", "return outcome == RunOutcome.kept;"),
    ("runs", "early kept returns", "return outcome == RunOutcome.cancelled || outcome == RunOutcome.kept;", "return outcome == RunOutcome.cancelled;"),
    ("runs", "late kept returns", "if (ended.isBefore(run.scheduledAt)) return", "if (ended.isBefore(run.scheduledAt) || outcome == RunOutcome.kept) return"),
    ("runs", "played out", "same != null && !_canReturn(same.$2, reminder) || ", ""),
    ("runs", "one live run", "if (own.any((entry) => entry.$2.isLive)) continue;", ""),
    ("runs", "14 days", "!at.isAfter(now.add(_ahead))", "true"),
    ("runs", "written after its time", "_written(reminder).every(at.isAfter)", "true"),
    ("runs", "setting changed after its time", ", if (task.dueMinute == null) settings.allDayReminderChanged]", "]"),
    ("runs", "a flight alone brings it back", "_written(reminder).any((written) => !written.isBefore(ended))", "true"),
    ("runs", "set again after it rang", "(outcome == RunOutcome.cancelled || outcome == RunOutcome.moved)", "outcome == RunOutcome.cancelled"),
    ("runs", "an early one set again after it rang", "(outcome == RunOutcome.cancelled || outcome == RunOutcome.moved)", "outcome == RunOutcome.moved"),
    ("runs", "a completed one set again after it rang", "(outcome == RunOutcome.cancelled || outcome == RunOutcome.moved)", "true"),
    ("runs", "ended and set in one write", "!written.isBefore(ended)", "written.isAfter(ended)"),
    ("runs", "over for that time, and nothing says so", "step0.at.isAfter(now) && (same == null || _canReturn(same, reminder))", "step0.at.isAfter(now)"),
    ("runs", "withdrawn, and said to be over", "(same == null || _canReturn(same, reminder))", "same == null"),
    ("runs", "own zone of a reminder", "reminder.zone ?? zone", "zone"),
    ("runs", "own zone of a due", "task.dueZone ?? zone", "zone"),
    ("runs", "cancelled before step 0", "if (run.scheduledAt.isAfter(now)) return RunOutcome.cancelled;", ""),
    ("runs", "dropped", "end == RunEnd.drop ? RunOutcome.released : RunOutcome.moved", "RunOutcome.moved"),
    ("runs", "only the reminders named", "(reminders == null || reminders.contains(run.reminder))", "true"),
    ("runs", "same run, same object", "return same ? run : again;", "return again;"),
    ("day_lists", "overdue", "day != null && day.isBefore(_today)", "day != null && !day.isAfter(_today)"),
    ("day_lists", "time passed is not overdue", "if (day != null && day.isBefore(_today)) return", "if (at != null ? at.isBefore(now) : day != null && day.isBefore(_today)) return"),
    ("day_lists", "calendar day", "DateTime _dayOf(DateTime instant) => logicalDay(instant, zone, dayStart: dayStart);", "DateTime _dayOf(DateTime instant) => dateOf(toWall(instant, zone));"),
    ("day_lists", "zone of the task", "task.dueZone ?? zone", "zone"),
    ("day_lists", "bell at the minute", "!task.liveRunAt!.isAfter(now)", "task.liveRunAt!.isBefore(now)"),
    ("day_lists", "reminder still ahead", "return rings ? TodayGroup.unanswered : null;", "return task.liveRunAt != null ? TodayGroup.unanswered : null;"),
    ("day_lists", "done yesterday", "return _dayOf(task.completedAt!) == _today ? TodayGroup.done : null;", "return TodayGroup.done;"),
    ("day_lists", "newest first", "b.task.completedAt!.compareTo(a.task.completedAt!)", "a.task.completedAt!.compareTo(b.task.completedAt!)"),
    ("day_lists", "oldest first", "a.task.liveRunAt!.compareTo(b.task.liveRunAt!)", "b.task.liveRunAt!.compareTo(a.task.liveRunAt!)"),
    ("day_lists", "archived", "task.completedAt == null && !task.inArchivedProject", "task.completedAt == null"),
    ("day_lists", "done in Upcoming", "task.completedAt == null && !task.inArchivedProject", "!task.inArchivedProject"),
    ("day_lists", "today in Upcoming", "day.isAfter(_today)) (", "!day.isBefore(_today)) ("),
    ("day_lists", "seven days", "_singleDays = 7", "_singleDays = 6"),
    ("day_lists", "rest of the week", "return week.isBefore(_firstWeek) ? _firstWeek : week;", "return week;"),
    ("day_lists", "week start of the setting", "weekOf(day, weekStart)", "weekOf(day, 1)"),
    ("day_lists", "end of the week", "Duration(days: 6)", "Duration(days: 7)"),
    ("day_lists", "day by day", "if (day != 0) return day;", ""),
    ("day_lists", "all day first", "(x == null ? 1 : 0) - (y == null ? 1 : 0)", "(y == null ? 1 : 0) - (x == null ? 1 : 0)"),
    ("day_lists", "priority", "      () => a.task.priority.compareTo(b.task.priority),\n", ""),
    ("day_lists", "manual order", "      () => a.task.sortKey.compareTo(b.task.sortKey),\n", ""),
    ("day_lists", "id", "return a.task.id.compareTo(b.task.id);", "return b.task.id.compareTo(a.task.id);"),
    ("day_lists", "weekend on Saturday", "_today.weekday < DateTime.saturday", "_today.weekday <= DateTime.saturday"),
    ("day_lists", "tomorrow", "DayChoice.tomorrow: _today.add(const Duration(days: 1))", "DayChoice.tomorrow: _today.add(const Duration(days: 2))"),
    ("day_lists", "next week", "weekOf(_today, weekStart).add", "weekOf(_today, 1).add"),
    ("day_lists", "chosen day by the calendar", "    final start = toInstant(day.add(Duration(minutes: dayStart)), zone);", "    final start = toInstant(day, zone);"),
    ("day_lists", "chosen day from the day itself", "var date = day.subtract(const Duration(days: 1));", "var date = day;"),
    ("day_lists", "chosen day in the zone of the task", "    final start = toInstant(day.add(Duration(minutes: dayStart)), zone);", "    final start = toInstant(day.add(Duration(minutes: dayStart)), task.dueZone ?? zone);"),
    ("runs", "passed without a reminder", "    return timed;\n", "    return true;\n"),
    ("runs", "passed at the minute", "if (step0.at.isAfter(now) && (same", "if (!step0.at.isBefore(now) && (same"),
    ("runs", "one of two reminders ahead", "_canReturn(same, reminder))) return false;\n", "_canReturn(same, reminder))) continue;\n"),
    ("runs", "a disabled reminder passed", "      if (step0 == null || !reminder.enabled) continue;\n      final same", "      if (step0 == null) continue;\n      final same"),
    ("settings", "a default", "'day_start', '00:00'", "'day_start', '05:00'"),
    ("settings", "scope", "'theme', 'system', _oneOf(ThemeChoice.values), perDevice: true", "'theme', 'system', _oneOf(ThemeChoice.values)"),
    ("settings", "a key left out", "    lastSelfTestBuild, theme,", "    lastSelfTestBuild,"),
    ("settings", "one spelling", " || _codec.write(value.$1) != text", ""),
    ("settings", "checked before writing", "    read(text);\n", ""),
    ("settings", "24:00", "2[0-3]", "2[0-4]"),
    ("settings", "smallest number", "value >= min", "value >= 0"),
    ("settings", "largest number", " && value <= max", ""),
    ("settings", "the largest is too large", "value <= max", "value < max"),
    ("settings", "unknown weekday", "days.contains(-1) ? null : ", ""),
    ("settings", "empty name", "names.contains('') ? null : ", ""),
    ("settings", "empty means none", "text == none ? (null,) : codec.read(text)", "codec.read(text)"),
    ("item_tree", "done sub-tasks asked", "if (sub.isOpen && sub.deletedAt == null) sub", "if (sub.deletedAt == null) sub"),
    ("item_tree", "deleted sub-tasks asked", "if (sub.isOpen && sub.deletedAt == null) sub", "if (sub.isOpen) sub"),
    ("item_tree", "earlier deletion", "      if (item.deletedAt == null) item._deleted(now),\n  ];\n\n  /// Out", "      item._deleted(now),\n  ];\n\n  /// Out"),
    ("item_tree", "restores all", "        if (sub.deletedAt == at) sub._under", "        if (sub.deletedAt != null) sub._under"),
    ("item_tree", "restored under a deleted parent", "parent == null || parent.deletedAt != null ? null", "parent == null ? null"),
    ("item_tree", "restored into a deleted project", "deletedProjects.contains(project) ? null : project", "project"),
    ("item_tree", "sub-tasks stay behind", "          for (final sub in _subtasks(id)) sub._under(id, projectId: projectId),\n", ""),
    ("item_tree", "moved alone stays attached", "this[id]._under(null, projectId: projectId)", "this[id]._under(this[id].parentId, projectId: projectId)"),
    ("item_tree", "project of the parent", "item._under(parentId, projectId: parent.projectId)", "item._under(parentId, projectId: item.projectId)"),
    ("item_tree", "two levels", "      _ when parent.parentId != null => TreeError.parentIsSubtask,\n", ""),
    ("item_tree", "two levels from below", "      _ when _subtasks(id).any((sub) => sub.deletedAt == null) => TreeError.hasSubtasks,\n", ""),
    ("item_tree", "two levels through Trash", "      for (final sub in _subtasks(id)) sub._under(null, projectId: sub.projectId),\n", ""),
    ("item_tree", "closed parent", "      _ when !parent.isOpen => TreeError.parentClosed,\n", ""),
    ("item_tree", "a note", "item.isNote || parent.isNote", "parent.isNote"),
    ("item_tree", "a deleted child", "item.deletedAt != null || parent.deletedAt != null => TreeError", "parent.deletedAt != null => TreeError"),
    ("item_tree", "attached again", "    if (item.parentId == parentId) return const [];\n", ""),
    ("item_tree", "Trash of a project kept", "else if (item.deletedAt == null)", "else"),
    ("drain", "applied twice", "    if (applied.contains(action.id)) return (this, DrainEffect.repeated);\n", ""),
    ("drain", "not recorded", "applied: {...applied, action.id}", "applied: applied"),
    ("drain", "judged when applied late", "now: at, settings: settings", "now: stamp, settings: settings"),
    ("drain", "completed at the last edit", "      completedAt: at,\n", "      completedAt: stamp,\n"),
    ("drain", "stamp moved back", "at.isAfter(item.task.updatedAt) ? at : item.task.updatedAt", "at"),
    ("drain", "a completed occurrence again", " || completed!) return", " || completed! && false) return"),
    ("drain", "late counts as unanswered", " || run.outcome == RunOutcome.late", ""),
    ("drain", "moved counts as answered", "run.outcome == RunOutcome.kept || run.outcome == RunOutcome.late", "!run.isLive"),
    ("drain", "closed task completed again", "!item.task.open || ", ""),
    ("drain", "snoozed run that ended", "run.id == action.run && run.isLive", "run.id == action.run"),
    ("drain", "snooze judged at its end", "at: action.at", "at: action.until!"),
    ("drain", "plan of a snooze taken as the time", "        if (state.snoozeCount == 0) state.id", "        state.id"),
    ("drain", "plan after an applied snooze", "run.isLive && run.chainStart == null ?", "run.isLive ?"),
    ("drain", "an ended run gets a new time", "run.isLive && run.chainStart == null ?", "run.chainStart == null ?"),
    ("undo", "completed since is forgotten", "final completedSince = after.open && !task.open;", "final completedSince = false;"),
    ("undo", "a completion is never undone", "after.open && !task.open", "!task.open"),
    ("undo", "runs of the undone state stay", "run.isLive ? run.copyWith(outcome: RunOutcome.cancelled, endedAt: now) : run", "run"),
    ("undo", "an old outcome is lost", "      if (!before.isLive) return before;\n", "      if (!before.isLive) return run.isLive ? run.copyWith(outcome: RunOutcome.cancelled, endedAt: now) : run;\n"),
    ("undo", "a completed task gets a live run back", "      if (completedSince) return run.copyWith(level: before.level, promise: before.promise);\n", ""),
    ("undo", "snooze lost", "before.copyWith(chainStart: run.chainStart, hourFrom: run.hourFrom, snoozeCount: run.snoozeCount)", "before"),
    ("undo", "hour of a snooze lost", "hourFrom: run.hourFrom, ", ""),
    ("undo", "snoozes not counted", ", snoozeCount: run.snoozeCount", ""),
    ("undo", "place in the scores lost", "run.copyWith(level: before.level, promise: before.promise)", "run.copyWith(level: before.level)"),
    ("undo", "level of the undone state", "run.copyWith(level: before.level, promise: before.promise)", "run.copyWith(promise: before.promise)"),
    ("undo", "stamp of the completion lost", "before.copyWith(open: false, updatedAt: task.updatedAt)", "before.copyWith(open: false)"),
    ("task_edit", "every reminder ends with the due", "        if (reminder.offsetMin != null) reminder.id,\n", "        reminder.id,\n"),
    ("task_edit", "no run ends with the due", "      _end(counting),\n", "      runs,\n"),
    ("task_edit", "the same due again", "    if (date == task.dueDate && minute == task.dueMinute && dueZone == task.dueZone) return (task, runs);\n", ""),
    ("task_edit", "another zone is no change", " && dueZone == task.dueZone", ""),
    ("task_edit", "another hour is no change", " && minute == task.dueMinute", ""),
    ("task_edit", "setting ignored for a removed reminder", "        task.dueMinute == null &&\n", ""),
    ("task_edit", "a reminder for a whole day", "        minute != null &&\n", ""),
    ("task_edit", "two reminders at the due", "        !task.reminders.any((reminder) => reminder.offsetMin == 0)", "        true"),
    ("task_edit", "any reminder stands for the due", "reminder.offsetMin == 0)", "reminder.offsetMin != null)"),
    ("task_edit", "reminders without a due kept", "            if (date != null || reminder.offsetMin == null) reminder,\n", "            reminder,\n"),
    ("task_edit", "a reminder without a due accepted", "    if (task.dueDate == null && next.any((reminder) => reminder.offsetMin != null)) throw const ReminderWithoutDue();\n", ""),
    ("task_edit", "a disabled reminder rings on", "if (sameTime && reminder.enabled) ended", "if (sameTime) ended"),
    ("task_edit", "a moved reminder keeps its run", "if (sameTime && reminder.enabled) ended", "if (before != null && reminder.enabled) ended"),
    ("task_edit", "a deleted reminder rings on", "    final ended = {...old.keys};\n", "    final ended = {for (final reminder in next) reminder.id};\n"),
    ("task_edit", "another level goes unsaved", " && before.level == reminder.level", ""),
    ("task_edit", "untouched reminders stamped", "untouched ? before : reminder.stamped(now)", "reminder.stamped(now)"),
    ("task_edit", "a changed reminder keeps its stamp", "untouched ? before : reminder.stamped(now)", "untouched ? before : reminder"),
    ("task_edit", "a deleted reminder alone goes unsaved", "next.length == old.length", "true"),
    ("task_edit", "the due not stamped", "        updatedAt: now,\n        reminders: [", "        updatedAt: task.updatedAt,\n        reminders: ["),
    ("health", "the restricted bucket goes unseen", "health.batteryRestricted || health.restrictedBucket", "health.batteryRestricted"),
    ("health", "the battery setting goes unseen", "health.batteryRestricted || health.restrictedBucket", "health.restrictedBucket"),
    ("health", "a missing alarm raises nothing", "SelfTest.late || SelfTest.missing ||", "SelfTest.late ||"),
    ("health", "a system update asks for no test", "testedBuild == health.build ? null", "testedBuild != null ? null"),
    ("health", "late at five seconds", "lateMs <= 5000", "lateMs < 5000"),
    ("health", "late is fine", "lateMs <= 5000", "lateMs <= 60000"),
    ("health", "waits for ever", "seconds: 60", "seconds: 6000"),
    ("health", "passes without exact alarms", "  if (!exactAlarms) return SelfTest.notPermitted;\n", ""),
    ("health", "alarms before channels", "  if (!health.channelsOpen) return FixIt.channelBlocked;\n  if (!health.exactAlarms) return FixIt.noExactAlarms;\n", "  if (!health.exactAlarms) return FixIt.noExactAlarms;\n  if (!health.channelsOpen) return FixIt.channelBlocked;\n"),
    ("names", "a blank name", "if (text.isEmpty) return NameProblem.empty;", ""),
    ("names", "a name with blanks around it", "final text = name.trim();\n  if", "final text = name;\n  if"),
    ("names", "a tag as long as a project", "(isTag ? maxTagName : maxProjectName)", "maxProjectName"),
    ("names", "one letter too many", "text.runes.length <= (isTag", "text.runes.length <= 1 + (isTag"),
    ("names", "a blank name fits", "text.isNotEmpty && ", ""),
    ("names", "half a letter counts", "text.runes.length", "text.length"),
    ("quick_add", "a name that the database refuses", "nameFits(name, isTag: isTag) && ", ""),
    ("quick_add", "a name with blanks around it", "value: name.trim()", "value: name"),
    ("pasted_text", "a rest that fits is too long", "rest.runes.length > maxBody", "rest.runes.length >= maxBody"),
    ("names", "a tag of two words", "if (isTag && text.contains", "if (!isTag && text.contains"),
    ("names", "a project of two words", "if (isTag && text.contains", "if (text.contains"),
    ("names", "a name in use", "isNameTaken(names, text, by: by) ? NameProblem.taken : null", "null"),
    ("task_edit", "another level does nothing", "(task.copyWith(level: level, updatedAt: now), runs)", "(task, runs)"),
    ("task_edit", "another level is no write", "task.copyWith(level: level, updatedAt: now)", "task.copyWith(level: level)"),
    ("task_edit", "the same level is a write", "level == task.level ? (task, runs) : ", ""),
    ("names", "case counts", "other.toLowerCase() == wanted", "other == name"),
    ("names", "a row clashes with itself", "{...names}..remove(by)", "names"),
    ("pasted_text", "empty lines become items", "      if (line.trim().isNotEmpty) line.trim(),", "      line.trim(),"),
    ("pasted_text", "fifty is too long", "lines.length > 50", "lines.length >= 50"),
    ("pasted_text", "a trailing line asks", "lines.length > 1", "_all.length > 1"),
    ("pasted_text", "the first line twice", "      .skip(1)\n", ""),
    ("pasted_text", "the second line is lost", ".skip(1)", ".skip(2)"),
    ("pasted_text", "empty lines before the first", "      .skipWhile((line) => line.trim().isEmpty)\n", ""),
    ("pasted_text", "a gap before the body", "      .replaceFirst(RegExp(r'^(\\s*\\n)+'), '')\n", ""),
    ("pasted_text", "a gap after the body", ".join('\\n')\n      .replaceFirst(RegExp(r'^(\\s*\\n)+'), '')\n      .trimRight()", ".join('\\n')\n      .replaceFirst(RegExp(r'^(\\s*\\n)+'), '')"),
    ("quick_add", "the same tag twice", "putIfAbsent((token.value as String).toLowerCase(),", "putIfAbsent(token.value as String,"),
    ("quick_add", "a pasted line loses its words", "  if (draft.title.isNotEmpty) return draft;\n", "  return draft;\n"),
    ("quick_add", "a pasted line ignores the level of the settings", "    level: settings.defaultLevel,\n  );", "    level: NagLevel.nudge,\n  );"),
    ("health", "a refused permission raises nothing", " || SelfTest.notPermitted =>", " =>"),
    ("health", "a failed test before a phone that holds back", "  if (health.batteryRestricted || health.restrictedBucket) return FixIt.heldBack;\n  return switch (lastTest) {\n    SelfTest.late || SelfTest.missing || SelfTest.notPermitted => FixIt.testFailed,\n    SelfTest.running => null,\n    _ => testedBuild == health.build ? null : FixIt.notTested,\n  };", "  return switch (lastTest) {\n    SelfTest.late || SelfTest.missing || SelfTest.notPermitted => FixIt.testFailed,\n    SelfTest.running => null,\n    _ when health.batteryRestricted || health.restrictedBucket => FixIt.heldBack,\n    _ => testedBuild == health.build ? null : FixIt.notTested,\n  };"),
    ("health", "no test before a failed one", "  return switch (lastTest) {", "  return switch (testedBuild == health.build ? lastTest : null) {"),
    ("quick_add", "a pasted line becomes a note", "    title: line.trim().replaceAll(RegExp(r'\\s+'), ' '),\n    isNote: false,", "    title: line.trim().replaceAll(RegExp(r'\\s+'), ' '),\n    isNote: draft.isNote,"),
    ("quick_add", "a pasted line keeps its priority", "    reminders: const [],\n    priority: 4,", "    reminders: const [],\n    priority: draft.priority,"),
    ("quick_add", "a pasted line keeps its double spaces", "line.trim().replaceAll(RegExp(r'\\s+'), ' ')", "line.trim()"),
    ("health", "asks for a test that is running", "    SelfTest.running => null,\n", ""),
    ("quick_add", "an emoji counts twice", "title.runes.length > maxTitle", "title.length > maxTitle"),
    ("quick_add", "500 characters are too long", "title.runes.length > maxTitle", "title.runes.length >= maxTitle"),
    ("quick_add", "an empty title is saved", "title.isEmpty\n      ? TitleProblem.empty\n      : ", ""),
    ("day_lists", "words by the calendar day", "date.difference(_today).inDays", "date.difference(dateOf(toWall(now, zone))).inDays"),
    ("day_lists", "yesterday is tomorrow", "    -1 => DayWord.yesterday", "    -1 => DayWord.tomorrow"),
    ("item_tree", "the running day is not counted", ").ceil()", ").floor()"),
    ("item_tree", "a row without a day left is listed", "deletedAt != null && daysLeftInTrash(deletedAt, now) > 0", "deletedAt != null"),
    ("item_tree", "31 days in Trash", "Duration(days: 30)", "Duration(days: 31)"),
    ("day_lists", "an archived task that rings cannot be found", "if (!_isListedOpen(task) && !rings) return null;", "if (!_isListedOpen(task)) return null;"),
    ("day_lists", "default start of the day", "this.dayStart = 0, this.weekStart", "this.dayStart = 240, this.weekStart"),
    ("runs", "default start of the day", "this.dayStart = 0,", "this.dayStart = 240,"),
    ("quick_add", "default start of the day", "this.dayStart = 0,", "this.dayStart = 240,"),
    ("quick_add", "weekday that differs not told", "written.weekday != (day.value as _When).date!.weekday", "false"),
    ("quick_add", "weekday that fits told", "written.weekday != (day.value as _When).date!.weekday", "true"),
    ("quick_add", "vendredi le 15", " ?? _calendarDateAt(gap.start + gap[1]!.length, spoken, own)", ""),
    ("quick_add", "vendredi le 15 décembre", "_calendarDateAt(gap.end, spoken, own) ?? ", ""),
    ("quick_add", "on before a weekday and its date", "_When(date: written, named: true, weekday", "_When(date: written, weekday"),
    ("quick_add", "a doubtful form always counts", "found.removeWhere((token) => !_isSettled(token, all));", ""),
    ("quick_add", "the usual hour wins over a written one", "when.minute != null && when.part == null", "when.minute != null"),
    ("quick_add", "at 8 ... tomorrow evening", "final joins = part != null &&", "final joins = false && part != null &&"),
    ("quick_add", "a morning run at 3", "part != null && _isBesideDate(part, tokens)", "part != null"),
    ("quick_add", "a range loses its words", "taken.where((token) => !_staysInTitle(token))", "taken"),
    ("quick_add", "samedi 3 baguettes", "      ?_read(at, spoken == Language.en ? _weekdayEn : _weekdayFr, (match) => _weekdayOf(at, match, spoken, own)),\n", ""),
    ("quick_add", "2pm to 4 begins at night", "first.namedGroup('half') ?? (isTime(first) ? null : last.namedGroup('half'))", "first.namedGroup('half')"),
    ("quick_add", "from 11 to 1pm", "start.half && start.minute > end.minute", "false"),
    ("quick_add", "a range that has begun", "from.isBefore(today) ? today : from", "from"),
    ("quick_add", "in 30 m", "unit == 'm' &&", "false &&"),
    ("quick_add", "du 0 au 5 août", "if (day < 1 || day > to.day) return null;", "if (day > to.day) return null;"),
    ("quick_add", "minuit moins le quart", "((midnight ? 0 : 12 * 60) + more) % 1440", "(midnight ? 0 : 12 * 60) + more"),
    ("quick_add", "noon is of the day after", "midnight: midnight && more >= 0", "midnight: midnight || more >= 0"),
    ("quick_add", "at 1", "minute >= 60 && minute < 7 * 60", "minute > 60 && minute < 7 * 60"),
    ("quick_add", "a minute ahead", "now.add(const Duration(minutes: 1))) ?", "now.add(const Duration(minutes: 2))) ?"),
    ("quick_add", "a grave accent of its own", "unit >= 0x300", "unit > 0x300"),
    ("quick_add", "an estimate of a whole day", "minutes <= 1440 &&", "minutes < 1440 &&"),
    ("quick_add", "a reminder 28 days before", "minutes <= 28 * 1440", "minutes < 28 * 1440"),
    ("quick_add", "the closing quote opens again", "literals.add((at, close + 1));", "literals.add((at, close));"),
    ("quick_add", "a short range is a time", "doubt: short ? _Doubt.length : null", "doubt: null"),
    ("quick_add", "tonight 4:30", "hour >= 1 && hour < 4", "hour >= 1 && hour < 5"),
    ("sort_key", "limit of a fraction", "number + _middle(fraction, after.substring(number.length))", "number + _middle(fraction, null)"),
    ("sort_key", "next number", "return next.compareTo(after) < 0 ? next : number + _middle(fraction, null);", "return next;"),
    ("sort_key", "carry", "digits[at--] = empty;", "at--;"),
    ("sort_key", "from Z to a", "'Z' when by > 0 => 'a',", ""),
    ("sort_key", "equal neighbours", "before.compareTo(after) >= 0", "before.compareTo(after) > 0"),
    ("sort_key", "room for a digit", "if (to - from > 1)", "if (to - from > 0)"),
    ("drain", "settings lost at a done", "now: at, settings: settings)", "now: at)"),
    ("drain", "settings lost between actions", "Drain(items, zone: zone, settings: settings,", "Drain(items, zone: zone,"),
    ("drain", "snooze of a closed task", "      if (!item.task.open) continue;\n", ""),
    ("drain", "snooze forgets when it rang", "rang: run.chainStart == null ? action.step0 : null", "rang: null"),
    ("drain", "a later snooze says when it rang", "run.chainStart == null ? action.step0 : null", "action.step0"),
    ("drain", "completion forgotten by the zone", "          completedAt: item.completedAt,\n", ""),
    ("undo", "stamp", "before.copyWith(open: false, updatedAt: task.updatedAt) : before", "before.copyWith(open: false, updatedAt: task.updatedAt) : before.copyWith(updatedAt: now)"),
    ("undo", "an earlier end", "copyWith(outcome: RunOutcome.cancelled, endedAt: now) : run;", "copyWith(outcome: RunOutcome.cancelled) : run;"),
    ("task_edit", "level lost with the due", "        level: task.level,\n", ""),
    ("task_edit", "zone lost with the due", "        dueZone: dueZone,\n", ""),
    ("task_edit", "closed task opened by a due", "        open: task.open,\n", ""),
    ("task_edit", "phone zone", "before.zone == reminder.zone", "true"),
    ("runs", "a snoozed reminder has passed", "!task.open || runs.any((run) => run.isLive)", "!task.open"),
    ("runs", "a closed task has passed", "!task.open || runs.any((run) => run.isLive)", "runs.any((run) => run.isLive)"),
    ("item_tree", "a selected sub-task leaves its selected parent", " && !selected.contains(this[id].parentId)", ""),
    ("sort_key", "equal rows after it stay", "for (final row in [from, ...equal])", "for (final row in [from])"),
    ("sort_key", "every row after it written", ".takeWhile((row) => keys[row] == before)", ".takeWhile((row) => true)"),
    ("sort_key", "dropped on itself", "  if (from == to) return const {};\n", ""),
    ("sort_key", "the wrong digit of a longer neighbour", "high.length > 1) return high[0]", "high.length > 1) return high[1]"),
]


# Errors that whole_life_test.dart must see as well, where all rules work together. It does not see the others that concern ringing
# ("one live run", "played out", "closed task", "new key past", "posted is final", "no row counts as posted"), because its lives never
# meet them, as it checks at every pass: the setting for all-day tasks stays, an edit ends its runs in the same step, and each pass gives every live run a row.
TOGETHER = [("runs", "cancelled returns"), ("runs", "snooze from the press"), ("drain", "applied twice"),
            ("task_edit", "a deleted reminder alone goes unsaved")]


# An error taken off the list is noticed: the list never gets shorter than this, and no file has less than one for every 25 lines.
AT_LEAST = 315


def too_few():
    counts = {file.stem: sum(case[0] == file.stem for case in CASES) for file in (ROOT / "app/lib/domain").glob("*.dart")}
    lines = {name: len((ROOT / f"app/lib/domain/{name}.dart").read_text().splitlines()) for name in counts}
    thin = [f"{name}.dart has {counts[name]} planted errors for {lines[name]} lines" for name in sorted(counts) if counts[name] < lines[name] // 25]
    return thin + ([f"{len(CASES)} planted errors are listed, not {AT_LEAST} or more"] if len(CASES) < AT_LEAST else [])


def plant(app, number, name, old, new):
    """A copy of the file with the error, and a copy of its test that reads it; or what is wrong with the entry."""
    text = (app / f"lib/domain/{name}.dart").read_text()
    if text.count(old) != 1:
        return f"the text to change is there {text.count(old)} times"
    test = (app / f"test/domain/{name}_test.dart").read_text()
    line = f"import 'package:nagdone/domain/{name}.dart';"
    assert test.count(line) == 1, f"{name}_test.dart does not import its file once"
    (app / f"lib/domain/{name}_{number}.dart").write_text(text.replace(old, new))
    (app / f"test/domain/{name}_{number}_test.dart").write_text(test.replace(line, line.replace(".dart", f"_{number}.dart")))
    return None


def verdicts(app, suites, machine=None):
    """What the test of each file name in [suites] said. One run for all, so that the compiler starts only once."""
    limit = str(120 + 3 * len(suites))   # an error can make a test run for ever; CI needs less than one second for each
    command = ["timeout", limit, "flutter", "test", "--no-pub", "--reporter", "json", *(f"test/domain/{s}" for s in suites)]
    done = subprocess.run(command, cwd=app, capture_output=True, text=True, env={**os.environ, **({"TZ": machine} if machine else {})})
    names, tests, failed, ended = {}, {}, {}, set()
    for line in done.stdout.splitlines():
        event = json.loads(line) if line.startswith("{") else {}
        if event.get("type") == "suite":
            names[event["suite"]["id"]] = pathlib.Path(event["suite"]["path"]).name
        elif event.get("type") == "testStart":
            tests[event["test"]["id"]] = event["test"]
        elif event.get("type") == "testDone":
            test = tests[event["testID"]]
            suite = names[test["suiteID"]]
            if event["result"] != "success":
                failed.setdefault(suite, []).append(test["name"])
            if not event["hidden"]:
                ended.add(suite)
    result = {}
    for suite in suites:
        if any(name.startswith("loading ") for name in failed.get(suite, [])):
            result[suite] = "the test did not compile"
        elif suite not in ended:
            result[suite] = "no result" + (f" after {limit} seconds" if done.returncode == 124 else "")
        else:
            # The time limit of CAP-013 can fail on a busy machine: alone it proves nothing.
            proof = [name for name in failed.get(suite, []) if "CAP-013" not in name]
            result[suite] = f"caught by {proof[0]}" if proof else "MISSED"
    return result


def together(app, name, label):
    """Whether the test that lets all rules work together sees this error. It is planted in the file itself, for the rules use each other."""
    [(_, _, old, new)] = [case for case in CASES if case[:2] == (name, label)]
    file = app / f"lib/domain/{name}.dart"
    text = file.read_text()
    file.write_text(text.replace(old, new))
    try:
        return verdicts(app, ["whole_life_test.dart"])["whole_life_test.dart"]
    finally:
        file.write_text(text)


def elsewhere(app):
    """A time in the zone of the machine, written so that check-code.py does not see it, must fail where the machine is not in UTC (QLT-005)."""
    wrong = plant(app, "machine", "zone", "instant.isBefore(start)", "instant.isBefore(start.copyWith(isUtc: false))")
    suite = "zone_machine_test.dart"
    here, there = [wrong or verdicts(app, [suite], zone)[suite] for zone in ("UTC", "Australia/Lord_Howe")]
    return there if here == "MISSED" else f"in UTC, where nothing can see it: {here}"


def main():
    cases = [(n, *case) for n, case in enumerate(CASES) if len(sys.argv) < 2 or sys.argv[1] in f"{case[0]}: {case[1]}"]
    if not cases and sys.argv[1] != "whole_life":
        sys.exit(f"no planted error is called {sys.argv[1]}")
    if few := too_few():
        sys.exit("\n".join(few))
    with tempfile.TemporaryDirectory() as tmp:
        app = pathlib.Path(tmp) / "app"
        shutil.copytree(ROOT / "app", app, ignore=shutil.ignore_patterns("build", "android"), symlinks=True)
        for part in ("packages", "docs", "tools"):
            (app.parent / part).symlink_to(ROOT / part)
        wrong = {n: plant(app, n, name, old, new) for n, name, _, old, new in cases}
        files = sorted({f"{case[1]}_test.dart" for case in cases})   # the tests of the right files must pass in the same run
        suites = [f"{name}_{n}_test.dart" for n, name, *_ in cases if not wrong[n]]
        found = verdicts(app, files + suites) if suites else {}   # without names, Flutter would run every test
        whole = {pair: together(app, *pair) for pair in TOGETHER if len(sys.argv) < 2 or sys.argv[1] in ("whole_life", pair[0])}
        machine = [elsewhere(app)] if len(sys.argv) < 2 or sys.argv[1] == "zone" else []
    caught = 0
    for n, name, label, *_ in cases:
        result = wrong[n] or found[f"{name}_{n}_test.dart"]
        caught += result.startswith("caught")
        print(f"{name}: {label}: {result}")
    for (name, label), result in whole.items():
        print(f"whole_life, {name}: {label}: {result}")
    for result in machine:
        print(f"zone: the zone of the machine: {result}")
    unsound = [name for name in files if found[name] != "MISSED"]
    if unsound:
        sys.exit("without a planted error these fail too: " + ", ".join(unsound))
    caught += sum(result.startswith("caught") for result in [*whole.values(), *machine])
    planted = len(cases) + len(whole) + len(machine)
    print(f"{caught} of {planted} planted errors caught")
    sys.exit(0 if caught == planted else 1)


if __name__ == "__main__":
    main()
