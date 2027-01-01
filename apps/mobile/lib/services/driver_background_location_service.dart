import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';
import 'package:permission_handler/permission_handler.dart';

/// Runs a user-visible Android location foreground service while the driver
/// is online. The Geolocator plugin contributes the native service declaration
/// with foregroundServiceType="location" to the merged Android manifest.
class DriverBackgroundLocationService {
  StreamSubscription<Position>? _subscription;
  bool get isRunning => _subscription != null;

  Future<bool> start({
    required Future<void> Function(Position position) onPosition,
  }) async {
    if (kIsWeb || !Platform.isAndroid) return false;
    if (!await Geolocator.isLocationServiceEnabled()) return false;

    var whenInUse = await Permission.locationWhenInUse.status;
    if (!whenInUse.isGranted) {
      whenInUse = await Permission.locationWhenInUse.request();
    }
    if (!whenInUse.isGranted) return false;

    // Android 10+ requires the user to grant "Allow all the time" for
    // uninterrupted background location. Android may route this step to
    // Settings rather than showing a second in-app dialog.
    var always = await Permission.locationAlways.status;
    if (!always.isGranted) {
      always = await Permission.locationAlways.request();
    }
    if (!always.isGranted) return false;

    // Notification permission is requested for transparent foreground-service
    // visibility. A denial must not be bypassed; Android still exposes the
    // running foreground service in its system task manager.
    final notification = await Permission.notification.status;
    if (!notification.isGranted) {
      await Permission.notification.request();
    }

    await stop();
    const settings = AndroidSettings(
      accuracy: LocationAccuracy.high,
      distanceFilter: 10,
      intervalDuration: Duration(seconds: 10),
      foregroundNotificationConfig: ForegroundNotificationConfig(
        notificationTitle: 'واصل | تتبع التوصيل',
        notificationText: 'موقعك يُشارك أثناء اتصالك لاستقبال طلبات التوصيل.',
        notificationChannelName: 'تتبع السائق',
        enableWakeLock: true,
        setOngoing: true,
      ),
    );

    _subscription = Geolocator.getPositionStream(
      locationSettings: settings,
    ).listen(
      (position) {
        if (position.accuracy <= 100) {
          unawaited(onPosition(position));
        }
      },
      onError: (Object error, StackTrace stack) {
        debugPrint('WASEL background location stream error: $error');
      },
      cancelOnError: false,
    );
    return true;
  }

  Future<void> stop() async {
    final current = _subscription;
    _subscription = null;
    await current?.cancel();
  }
}
