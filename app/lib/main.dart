import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'data/app_database.dart';
import 'domain/ports.dart';
import 'platform/android_phone.dart';
import 'platform/system_clock.dart';
import 'ui/app.dart';
import 'ui/session.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  const clock = SystemClock();
  final phone = AndroidPhone(clock);
  final folder = await phone.databaseFolder();
  try {
    final storage = AppDatabase.open(
      '$folder/nagdone.db', // not shown: the name of the file
      schema: await rootBundle.loadString('assets/schema_1.sql'), // not shown: the name of the file
      newId: () => newId(clock.now()),
    );
    runApp(
      NagdoneApp(
        session: Session(clock: clock, zone: await phone.zone(), storage: storage, phone: phone),
      ),
    );
  } on StorageFailure {
    runApp(const ClosedApp());
  }
}
