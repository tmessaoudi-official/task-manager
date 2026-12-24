import 'package:material_ui/material_ui.dart';

import 'platform/system_clock.dart';
import 'ui/app.dart';
import 'ui/session.dart';

void main() => runApp(
  NagdoneApp(
    session: Session(clock: const SystemClock(), zone: SystemClock.zone()),
  ),
);
