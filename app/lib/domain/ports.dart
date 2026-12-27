import 'package:timezone/timezone.dart';

import 'drain.dart';
import 'entry.dart';
import 'health.dart';
import 'history.dart';
import 'nag_plan.dart';
import 'names.dart';

/// All that is kept between two starts of the app.
class Saved {
  const Saved({
    this.entries = const [],
    this.projects = const {},
    this.archived = const {},
    this.colors = const {},
    this.tags = const {},
    this.settings = const {},
    this.allDayChanged,
  });

  final List<Entry> entries;

  /// Ids to names, in the order of the list.
  final Map<String, String> projects;
  final Set<String> archived;

  /// The projects that have another colour than the first.
  final Map<String, ProjectColor> colors;

  /// Ids to names.
  final Map<String, String> tags;

  /// Keys of the settings table to their texts, unknown ones included (DAT-011).
  final Map<String, String> settings;

  /// When the setting for the reminder of all-day tasks was last written (REM-003).
  final DateTime? allDayChanged;
}

/// The change was refused as a whole and nothing of it is stored.
class StorageFailure implements Exception {
  const StorageFailure(this.cause);

  final Object cause;

  @override
  String toString() => 'StorageFailure: $cause';
}

/// The app database.
abstract interface class Storage {
  Saved load();

  /// Makes the stored rows say what [state] says, in one transaction with the ids of the [actions] that led to it
  /// (REM-011), and adds [events] to the history. The events, projects and tags with an id in [withdrawn] never were;
  /// any other project or tag that is not there any more is marked as deleted. Throws [StorageFailure].
  void save(
    Saved state, {
    required DateTime now,
    Iterable<InboxAction> actions = const [],
    Iterable<ItemEvent> events = const [],
    Iterable<String> withdrawn = const [],
  });

  /// Which of [ids] were applied before, by a run of the app that ended before it could say so.
  Set<String> applied(Iterable<String> ids);
}

/// A live run with everything native code needs to post it with no Dart running.
class PlannedRun {
  const PlannedRun({
    required this.id,
    required this.item,
    required this.title,
    required this.detail,
    required this.level,
    required this.plan,
    required this.snoozeCount,
  });

  final String id, item, title, detail;
  final NagLevel level;
  final List<Fire> plan;
  final int snoozeCount;

  /// The same text means that native code has nothing to change.
  String get signature =>
      [id, title, detail, level.name, for (final fire in plan) fire.at.millisecondsSinceEpoch].join('\u0000');
}

/// What native code knows of a run, and whether it has posted its current chain.
typedef PhoneRun = ({NativeRun run, bool posted});

/// A notification that came, for the log of REM-014.
typedef Delivery = ({String run, DateTime planned, DateTime fired, bool catchUp});

/// The settings that native code reads with no Dart running.
typedef PhoneSettings = ({String language, String quietStart, String quietEnd});

/// A page of the phone's settings.
enum PhoneScreen { notifications, exactAlarms, battery, app }

/// The phone: its zone, its alarms and what was pressed outside the app.
abstract interface class Phone {
  Future<Location> zone();
  Future<SchedulerHealth> health();
  Future<void> askForNotifications();
  Future<void> openScreen(PhoneScreen screen);
  Future<List<PhoneRun>> runs();
  Future<List<InboxAction>> inbox();
  Future<void> acknowledge(List<String> ids);
  Future<void> sync(List<PlannedRun> runs, PhoneSettings settings);
  Future<List<Delivery>> deliveries();

  /// The item whose notification started the app, once.
  Future<String?> openedItem();

  /// Called when something was posted or pressed while the app is open, and when a notification asks for an item.
  void listen({required void Function() onChange, required void Function(String item) onOpen});
}
