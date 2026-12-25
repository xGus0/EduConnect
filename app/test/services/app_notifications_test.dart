import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:educonnect/services/app_notifications.dart';

class DeviceNotifications implements NotificationDevice {
  bool allowed = false;
  bool fail = false;
  int permissionRequests = 0;
  int deliveries = 0;
  @override
  Future<void> initialize() async {
    if (fail) throw StateError('device failure');
  }

  @override
  Future<bool> isAllowed() async => allowed;
  @override
  Future<bool> requestPermission() async {
    permissionRequests++;
    return allowed;
  }

  @override
  Future<void> show(
      {required int id, required String title, required String body}) async {
    if (fail) throw StateError('device failure');
    deliveries++;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('startup checks permission without prompting', () async {
    final device = DeviceNotifications();
    final service = AppNotifications(device: device);
    await service.initialize();
    expect(service.localStatus, LocalNotificationStatus.denied);
    expect(device.permissionRequests, 0);
    expect(
        await service.showNotice(id: 4, title: 'Aviso', body: 'Texto'), false);
    expect(device.deliveries, 0);
  });
  test('explicit permission enables local delivery but never remote push',
      () async {
    final device = DeviceNotifications()..allowed = true;
    final service = AppNotifications(device: device);
    await service.initialize();
    expect(await service.requestPermission(), true);
    expect(device.permissionRequests, 1);
    expect(
        await service.showNotice(id: 4, title: 'Aviso', body: 'Texto'), true);
    expect(device.deliveries, 1);
    expect(service.remotePushAvailable, false);
  });
  test('revoked permission prevents delivery', () async {
    final device = DeviceNotifications()..allowed = true;
    final service = AppNotifications(device: device);
    await service.initialize();
    device.allowed = false;
    expect(
        await service.showNotice(id: 4, title: 'Aviso', body: 'Texto'), false);
    expect(service.localStatus, LocalNotificationStatus.denied);
  });
  test('device initialization failure stays unavailable', () async {
    final device = DeviceNotifications()..fail = true;
    final service = AppNotifications(device: device);
    await service.initialize();
    expect(service.localStatus, LocalNotificationStatus.unavailable);
  });
  test('empty notices are not replaced with invented content', () async {
    final device = DeviceNotifications()..allowed = true;
    final service = AppNotifications(device: device);
    await service.initialize();
    expect(await service.showNotice(id: 4, title: ' ', body: ''), false);
    expect(device.deliveries, 0);
  });
  test('push remains explicitly unavailable without an external sender',
      () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    final service = AppNotifications();
    expect(service.remotePushAvailable, isFalse);
    expect(service.pushStatusMessage, contains('app fechado'));
    await service.initialize();
    expect(service.localStatus, LocalNotificationStatus.unsupported);
  });
}
