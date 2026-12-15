import 'dart:typed_data';
import 'dart:io';
import 'package:path_provider/path_provider.dart';
import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:universal_ble/universal_ble.dart';
import 'devices/bosch_glm/bosch_glm_driver.dart';
import 'devices/device_driver.dart';

String hexPacket(List<int> bytes) =>
    bytes.map((byte) => byte.toRadixString(16).padLeft(2, '0')).join(' ');

String toolName(BleDevice d) =>
    (d.name ?? '').trim().isNotEmpty ? d.name! : 'Bosch-compatible laser tool';

class DeviceReading {
  const DeviceReading(this.meters, this.deviceId, this.at);
  final double meters;
  final String deviceId;
  final DateTime at;
}

class MeasurementCancelled implements Exception {}

class MeasurementRejected implements Exception {
  const MeasurementRejected(this.message);
  final String message;
  @override
  String toString() => message;
}

class Diagnostics extends ChangeNotifier {
  Diagnostics({this.driver = const BoschGlmDriver()});

  /// What is specific to the connected tool family (devices/device_driver.dart).
  final DeviceDriver driver;

  // Names are discovery hints only. Connection checks the service capabilities.
  bool supportedName(String? name) => driver.matchesName(name);
  bool supportedTool(BleDevice d) =>
      supportedName(d.name) ||
      d.services.any((s) => s.toLowerCase() == driver.serviceUuid) ||
      d.serviceData.keys.any((s) => s.toLowerCase() == driver.serviceUuid);

  final devices = <String, BleDevice>{};
  final log = <String>[];
  final _listeners = <StreamSubscription<dynamic>>[];
  StreamSubscription<BleDevice>? _scan;
  Timer? _timer;
  BleDevice? device;
  bool connected = false;
  BleCharacteristic? _bosch;
  double? lastMeters;
  int readingRevision = 0;
  int connectionRevision = 0;
  final lastFrame = <String, String>{};
  String? lastDeviceId;
  DateTime? receivedAt;
  bool scannedOnce = false;
  // Only a confirmed "powered off" hides scanning; unknown stays usable.
  bool bluetoothOff = false;
  StreamSubscription<AvailabilityState>? _availability;
  final _observedIds = <String>{};
  BleDevice? remembered;
  Future<File> get _toolFile async => File(
    '${(await getApplicationDocumentsDirectory()).path}/verified-bosch.json',
  );
  Future<void> restoreTool() async {
    try {
      final f = await _toolFile;
      if (!await f.exists()) return;
      final info = jsonDecode(await f.readAsString());
      if (!_closed &&
          remembered == null &&
          supportedName(info['name']) &&
          info['id'] is String) {
        remembered = BleDevice(deviceId: info['id'], name: info['name']);
        update();
      }
    } catch (e) {
      record('Saved tool unavailable: $e');
    }
  }

  Future<void> rememberTool(BleDevice d) async {
    remembered = d;
    try {
      final f = await _toolFile;
      final tmp = File('${f.path}.tmp');
      await tmp.writeAsString(
        jsonEncode({'id': d.deviceId, 'name': d.name}),
        flush: true,
      );
      await tmp.rename(f.path);
    } catch (e) {
      record('Could not remember tool: $e');
    }
  }

  void considerTool(BleDevice d) {
    if ((d.name ?? '').trim().isEmpty && remembered?.deviceId == d.deviceId) {
      d.name = remembered!.name;
    }
    if (!supportedTool(d)) {
      if (driver.matchesName(d.name)) {
        devices.remove(d.deviceId);
      }
      return;
    }
    final old = devices[d.deviceId];
    if (!supportedName(old?.name) || supportedName(d.name)) {
      devices[d.deviceId] = d;
    }
    update();
  }

  bool get canPressMeasure => connected && _bosch != null;

  static const bluetoothOffMessage =
      'Turn on Bluetooth in your device settings to find your tool.';

  Future<void> watchBluetooth() async {
    try {
      setBluetooth(await UniversalBle.getBluetoothAvailabilityState());
      _availability ??= UniversalBle.availabilityStream.listen(setBluetooth);
    } catch (e) {
      record('Bluetooth state unavailable: $e');
    }
  }

  void setBluetooth(AvailabilityState state) {
    final off = state == AvailabilityState.poweredOff;
    if (off == bluetoothOff) return;
    bluetoothOff = off;
    if (off) {
      _setCaptureIssue(null);
      _timer?.cancel();
      _scan?.cancel();
      scanning = false;
      status = 'Bluetooth is off';
    } else if (!connected && !scanning) {
      status = 'Ready to scan';
    }
    update();
  }

  int laserReadyRevision = 0;
  Completer<DeviceReading>? _capture;
  bool get requestPending => _capture != null;
  // A late result has no reliable position identifier. Keep it in general
  // history until the operator starts a fresh request or reconnects.
  bool assignmentPaused = false;
  Timer? _issueTimer;
  String? _captureIssue;
  String? get captureIssue => _captureIssue;

  void _setCaptureIssue(String? message) {
    _issueTimer?.cancel();
    _captureIssue = message;
    if (message == null || _closed) return;
    _issueTimer = Timer(const Duration(seconds: 12), () {
      _captureIssue = null;
      update();
    });
  }

  void cancelMeasurement() {
    final active = _capture;
    if (active != null && !active.isCompleted) {
      assignmentPaused = true;
      active.completeError(MeasurementCancelled());
    }
  }

  Future<void> writeMeasureKey() async {
    final channel = _bosch;
    if (!canPressMeasure || channel == null)
      throw StateError('Connect the Bosch before measuring.');
    record('TX measure key ${hexPacket(driver.measureCommand)}');
    await channel.write(driver.measureCommand, withResponse: true);
  }

  void receiveBoschFrame(String id, Uint8List bytes) {
    if (!connected || device?.deviceId != id) return;
    final meters = driver.decodeDistance(bytes);
    if (meters != null) {
      final packet = hexPacket(bytes);
      if (lastFrame[id] == packet) {
        record('Duplicate distance frame ignored');
        return;
      }
      lastFrame[id] = packet;
      _setCaptureIssue(null);
      lastDeviceId = id;
      receivedAt = DateTime.now();
      lastMeters = meters;
      readingRevision++;
      record('Decoded distance $meters m, revision $readingRevision');
    } else if (driver.isLaserReady(bytes)) {
      laserReadyRevision++;
      record('Laser ready, revision $laserReadyRevision');
    } else if (driver.distanceError(bytes) case final message?) {
      final active = _capture;
      if (active?.isCompleted == true) return;
      _setCaptureIssue(message);
      active?.completeError(MeasurementRejected(message));
      record(message);
    } else if (bytes.length == 20) {
      record('Status frame without a supported distance: ${hexPacket(bytes)}');
    }
  }

  Future<DeviceReading> requestMeasurement({Duration? timeout}) async {
    if (busy)
      throw StateError('Another tool operation is in progress. Try again.');
    if (!canPressMeasure || device == null)
      throw StateError('Connect the Bosch before measuring.');
    final result = Completer<DeviceReading>();
    _setCaptureIssue(null);
    assignmentPaused = false;
    _capture = result;
    final id = device!.deviceId, connection = connectionRevision;
    final baseline = readingRevision, readyBaseline = laserReadyRevision;
    bool firstWriteDone = false, secondWriteSent = false;
    Future<void> finishKeySequence() async {
      if (!firstWriteDone ||
          secondWriteSent ||
          result.isCompleted ||
          laserReadyRevision <= readyBaseline)
        return;
      secondWriteSent = true;
      try {
        if (!connected || connectionRevision != connection)
          throw StateError('Bosch disconnected during capture.');
        record('Capture: laser-on response received; sending measurement key');
        await writeMeasureKey();
      } catch (e) {
        if (!result.isCompleted) result.completeError(e);
      }
    }

    void changed() {
      if (result.isCompleted) return;
      if (!connected ||
          connectionRevision != connection ||
          device?.deviceId != id) {
        result.completeError(StateError('Bosch disconnected during capture.'));
        return;
      }
      if (readingRevision > baseline &&
          lastDeviceId == id &&
          lastMeters != null &&
          receivedAt != null) {
        result.complete(DeviceReading(lastMeters!, id, receivedAt!));
        return;
      }
      finishKeySequence();
    }

    addListener(changed);
    busy = true;
    final timer = Timer(timeout ?? driver.captureTimeout, () {
      if (!result.isCompleted) {
        assignmentPaused = true;
        _setCaptureIssue(driver.noReadingMessage);
        result.completeError(TimeoutException(captureIssue));
      }
    });
    // Attach the future handler before writing: a BLE response may arrive during write.
    final response = result.future;
    Future<void> sendFirst() async {
      try {
        record('Capture requested on $id; baseline $baseline');
        await writeMeasureKey();
        firstWriteDone = true;
        await finishKeySequence();
      } catch (e) {
        if (!result.isCompleted) result.completeError(e);
      }
    }

    sendFirst();
    try {
      return await response;
    } catch (error) {
      if (error is! MeasurementRejected) assignmentPaused = true;
      rethrow;
    } finally {
      timer.cancel();
      removeListener(changed);
      _capture = null;
      busy = false;
      update();
    }
  }

  bool scanning = false;
  bool busy = false;
  bool _closed = false;
  String status = 'Ready to scan';

  void update() {
    if (!_closed) notifyListeners();
  }

  void record(String message) {
    log.add('${DateTime.now().toUtc().toIso8601String()}  $message');
    if (log.length > 1000) log.removeAt(0);
    update();
  }

  Future<void> run(Future<void> Function() action) async {
    if (busy || _closed) return;
    busy = true;
    update();
    try {
      await action();
    } catch (e) {
      status = bluetoothOff
          ? 'Bluetooth is off'
          : e.toString().replaceFirst('Bad state: ', '');
      record('Error: $e');
    } finally {
      busy = false;
      update();
    }
  }

  Future<void> scan() async {
    if (bluetoothOff) throw StateError(bluetoothOffMessage);
    await UniversalBle.requestPermissions(withAndroidFineLocation: false);
    final state = await UniversalBle.getBluetoothAvailabilityState();
    setBluetooth(state);
    if (bluetoothOff) throw StateError(bluetoothOffMessage);
    if (state != AvailabilityState.poweredOn) {
      throw StateError(
        'Bluetooth: ${state.name}. Check Nearby devices permission and Bluetooth in Android settings.',
      );
    }
    devices.clear();
    _observedIds.clear();
    scannedOnce = true;
    _scan = UniversalBle.scanStream.listen((d) {
      if (!scanning) return;
      _observedIds.add(d.deviceId);
      considerTool(d);
    }, onError: (Object e) => record('Scan error: $e'));
    scanning = true;
    try {
      try {
        await UniversalBle.startScan(
          platformConfig: PlatformConfig(
            android: AndroidOptions(
              scanMode: AndroidScanMode.lowLatency,
              legacy: false,
              requestLocationPermission: false,
            ),
          ),
        );
      } catch (_) {
        await UniversalBle.startScan(
          platformConfig: PlatformConfig(
            android: AndroidOptions(
              scanMode: AndroidScanMode.lowLatency,
              legacy: true,
              requestLocationPermission: false,
            ),
          ),
        );
      }
    } catch (_) {
      scanning = false;
      await _scan?.cancel();
      rethrow;
    }
    status = 'Scanning';
    record('Scan started');
    _timer = Timer(const Duration(seconds: 20), () => run(stopScan));
    try {
      for (final d in await UniversalBle.getSystemDevices(
        timeout: const Duration(seconds: 2),
      )) {
        if (scanning) considerTool(d);
      }
    } catch (e) {
      record('System tool lookup: $e');
    }
  }

  Future<void> stopScan() async {
    _timer?.cancel();
    if (!scanning) return;
    await UniversalBle.stopScan();
    scanning = false;
    await _scan?.cancel();
    status = devices.isEmpty ? 'No compatible tool found' : 'Scan complete';
    record(
      'Scan stopped: ${_observedIds.length} nearby BLE devices, ${devices.length} matching tools',
    );
  }

  Future<void> clearListeners() async {
    final old = _listeners.toList();
    _listeners.clear();
    for (final sub in old) {
      await sub.cancel();
    }
  }

  Future<void> connect(BleDevice target) async {
    await stopScan();
    await clearListeners();
    connectionRevision++;
    assignmentPaused = false;
    _setCaptureIssue(null);
    device = target;
    _bosch = null;
    lastMeters = null;
    status = 'Connecting';
    record(
      'Connecting to ${target.name} ${target.deviceId}; advertised services ${target.services}',
    );
    final link = target.connectionChangeStream.listen((change) {
      connected = change.isConnected;
      if (!connected) {
        _setCaptureIssue(null);
        connectionRevision++;
        _bosch = null;
        lastMeters = null;
      }
      status = connected ? 'Connected' : 'Disconnected';
      record('$status ${target.deviceId} ${change.error ?? ""}');
    }, onError: (Object e) => record('Connection error: $e'));
    _listeners.add(link);
    try {
      await target.connect(timeout: const Duration(seconds: 15));
      connected = true;
      final services = await target.discoverServices(
        timeout: const Duration(seconds: 15),
      );
      final verified = services.any(
        (service) =>
            service.uuid.toLowerCase() == driver.serviceUuid &&
            service.characteristics.any(
              (c) =>
                  c.uuid.toLowerCase() == driver.dataCharacteristicUuid &&
                  c.properties.contains(CharacteristicProperty.write) &&
                  (c.properties.contains(CharacteristicProperty.indicate) ||
                      c.properties.contains(CharacteristicProperty.notify)),
            ),
      );
      if (!verified) {
        throw StateError(
          'This tool does not expose the supported Bosch measurement channel.',
        );
      }
      record(
        'Bosch measurement channel found. Readings require a supported packet format.',
      );
      for (final service in services) {
        record('Service ${service.uuid}');
        for (final c in service.characteristics) {
          final flags = c.properties;
          final path = '${target.deviceId} ${service.uuid}/${c.uuid}';
          record('Characteristic $path ${flags.map((f) => f.name).join(", ")}');
          final notify = flags.contains(CharacteristicProperty.notify);
          if (!notify && !flags.contains(CharacteristicProperty.indicate))
            continue;
          final matched =
              verified &&
              service.uuid.toLowerCase() == driver.serviceUuid &&
              c.uuid.toLowerCase() == driver.dataCharacteristicUuid;
          final sub = c.onValueReceived.listen((bytes) {
            record('RX $path ${hexPacket(bytes)}');
            if (matched) receiveBoschFrame(target.deviceId, bytes);
          }, onError: (Object e) => record('RX error $path $e'));
          _listeners.add(sub);
          try {
            if (notify) {
              await c.notifications.subscribe();
            } else {
              await c.indications.subscribe();
            }
            record('Listening $path');
            if (matched) {
              record(
                'TX enable readings ${hexPacket(driver.enableReadingsCommand)}',
              );
              await c.write(driver.enableReadingsCommand, withResponse: true);
              if (connected) _bosch = c;
            }
          } catch (e) {
            await sub.cancel();
            record('Subscription failed $path $e');
          }
        }
      }
      if (connected && _bosch == null)
        throw StateError(
          'Tool connected but the Bosch reading channel is unavailable. Reconnect and try again.',
        );
      if (connected) {
        status = 'Connected · ready to measure';
        await rememberTool(target);
      }
      update();
    } catch (_) {
      try {
        await target.disconnect();
      } catch (e) {
        record('Disconnect error: $e');
      }
      connected = await target.isConnected;
      if (!connected) await clearListeners();
      rethrow;
    }
  }

  Future<void> disconnect() async {
    await device?.disconnect();
    _bosch = null;
    lastMeters = null;
    connectionRevision++;
    connected = false;
    _setCaptureIssue(null);
    await clearListeners();
    status = 'Disconnected';
    record(status);
  }

  @override
  void dispose() {
    cancelMeasurement();
    _closed = true;
    _issueTimer?.cancel();
    _timer?.cancel();
    _scan?.cancel();
    _availability?.cancel();
    if (scanning) UniversalBle.stopScan().catchError((Object _) {});
    clearListeners();
    if (connected) device?.disconnect().catchError((Object _) {});
    super.dispose();
  }
}
