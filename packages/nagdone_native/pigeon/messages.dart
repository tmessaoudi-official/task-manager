// The whole contract between Dart and native code (AND-005). Regenerate with:
//   dart run pigeon --input pigeon/messages.dart
import 'package:pigeon/pigeon.dart';

@ConfigurePigeon(
  PigeonOptions(
    dartOut: 'lib/src/messages.g.dart',
    kotlinOut: 'android/src/main/kotlin/app/nagdone/nagdone_native/Messages.g.kt',
    kotlinOptions: KotlinOptions(package: 'app.nagdone.nagdone_native'),
    dartPackageName: 'nagdone_native',
  ),
)
enum SystemScreen { notifications, exactAlarms, battery, app }

@HostApi()
abstract class NativeApi {
  /// Opens a page of the phone's settings that belongs to this app.
  void openSystemScreen(SystemScreen which);
}
