import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

enum LocalNotificationStatus { unsupported, unavailable, denied, ready }

abstract interface class NotificationDevice {
  Future<void> initialize();
  Future<bool> isAllowed();
  Future<bool> requestPermission();
  Future<void> show(
      {required int id, required String title, required String body});
}

/// Device capability only: Realtime cannot deliver with the app closed.
/// No user tokens, academic data or notification payloads are logged/stored.
class AppNotifications extends ChangeNotifier {
  AppNotifications({NotificationDevice? device})
      : _device = device ??
            (!kIsWeb && defaultTargetPlatform == TargetPlatform.android
                ? AndroidNotificationDevice()
                : null);

  static final instance = AppNotifications();
  final NotificationDevice? _device;
  bool _initialized = false;
  LocalNotificationStatus _localStatus = LocalNotificationStatus.unsupported;
  LocalNotificationStatus get localStatus => _localStatus;
  bool get remotePushAvailable => false;
  String get pushStatusMessage =>
      'Avisos com o app fechado estão indisponíveis. '
      'O serviço de envio push ainda não foi configurado.';

  void _setStatus(LocalNotificationStatus status) {
    _localStatus = status;
    notifyListeners();
  }

  /// Never prompts on startup. Permission must follow an explicit user action.
  Future<void> initialize() async {
    if (_device == null || _initialized) return;
    try {
      await _device.initialize();
      _initialized = true;
      _setStatus(await _device.isAllowed()
          ? LocalNotificationStatus.ready
          : LocalNotificationStatus.denied);
    } catch (_) {
      _setStatus(LocalNotificationStatus.unavailable);
    }
  }

  Future<bool> requestPermission() async {
    await initialize();
    if (!_initialized || _device == null) return false;
    try {
      final allowed = await _device.requestPermission();
      _setStatus(allowed
          ? LocalNotificationStatus.ready
          : LocalNotificationStatus.denied);
      return allowed;
    } catch (_) {
      _setStatus(LocalNotificationStatus.unavailable);
      return false;
    }
  }

  /// Accepts only real notices already authorized by the caller's backend.
  /// True means the OS accepted the call, not that the user saw the notice.
  Future<bool> showNotice(
      {required int id, required String title, required String body}) async {
    if (id < 0 ||
        id > 2147483647 ||
        title.trim().isEmpty ||
        body.trim().isEmpty) {
      return false;
    }
    if (!_initialized || _device == null) return false;
    try {
      if (!await _device.isAllowed()) {
        _setStatus(LocalNotificationStatus.denied);
        return false;
      }
      await _device.show(id: id, title: title.trim(), body: body.trim());
      _setStatus(LocalNotificationStatus.ready);
      return true;
    } catch (_) {
      _setStatus(LocalNotificationStatus.unavailable);
      return false;
    }
  }
}

class AndroidNotificationDevice implements NotificationDevice {
  AndroidNotificationDevice({FlutterLocalNotificationsPlugin? plugin})
      : _plugin = plugin ?? FlutterLocalNotificationsPlugin();
  final FlutterLocalNotificationsPlugin _plugin;
  AndroidFlutterLocalNotificationsPlugin? get _android =>
      _plugin.resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>();

  @override
  Future<void> initialize() async {
    final initialized = await _plugin.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings('ic_notification'),
      ),
    );
    if (initialized != true || _android == null) {
      throw StateError('Notificações locais indisponíveis');
    }
    await _android!.createNotificationChannel(const AndroidNotificationChannel(
      'educonnect_notices',
      'Avisos e atualizações',
      description: 'Avisos do EduConnect autorizados para sua conta',
      importance: Importance.defaultImportance,
    ));
  }

  @override
  Future<bool> isAllowed() async =>
      await _android?.areNotificationsEnabled() ?? false;

  @override
  Future<bool> requestPermission() async =>
      await _android?.requestNotificationsPermission() ?? false;

  @override
  Future<void> show(
          {required int id, required String title, required String body}) =>
      _plugin.show(
        id: id,
        title: title,
        body: body,
        notificationDetails: const NotificationDetails(
          android: AndroidNotificationDetails(
            'educonnect_notices',
            'Avisos e atualizações',
            channelDescription:
                'Avisos do EduConnect autorizados para sua conta',
            visibility: NotificationVisibility.private,
            importance: Importance.defaultImportance,
          ),
        ),
      );
}
