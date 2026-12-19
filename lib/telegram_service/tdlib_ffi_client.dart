import 'dart:async';
import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';
import 'package:ffi/ffi.dart';
import 'package:uuid/uuid.dart';
import '../core/errors/app_errors.dart';

typedef _TdCreateClientIdNative = Int32 Function();
typedef _TdCreateClientIdDart = int Function();

typedef _TdSendNative = Void Function(Int32 clientId, Pointer<Utf8> request);
typedef _TdSendDart = void Function(int clientId, Pointer<Utf8> request);

typedef _TdReceiveNative = Pointer<Utf8> Function(Double timeout);
typedef _TdReceiveDart = Pointer<Utf8> Function(double timeout);

typedef _TdExecuteNative = Pointer<Utf8> Function(Pointer<Utf8> request);
typedef _TdExecuteDart = Pointer<Utf8> Function(Pointer<Utf8> request);

/// Native Dart FFI bridge to TDLib (`libtdjson.so`) with a dedicated background receive Isolate.
class TdlibFfiClient {
  DynamicLibrary? _lib;
  _TdCreateClientIdDart? _createClientId;
  _TdSendDart? _sendNative;
  _TdExecuteDart? _executeNative;

  int? _clientId;
  Isolate? _receiveIsolate;
  ReceivePort? _receivePort;

  final _uuid = const Uuid();
  final _pending = <String, Completer<Map<String, dynamic>>>{};
  final _updatesController = StreamController<Map<String, dynamic>>.broadcast();

  Stream<Map<String, dynamic>> get updates => _updatesController.stream;
  bool get isInitialized => _clientId != null;

  static DynamicLibrary _openTdlib() {
    try {
      if (Platform.isAndroid || Platform.isLinux) {
        return DynamicLibrary.open('libtdjson.so');
      }
      if (Platform.isMacOS) {
        return DynamicLibrary.open('libtdjson.dylib');
      }
      return DynamicLibrary.process();
    } catch (e) {
      throw TankException(
        TankErrorCode.tdlibLibraryMissing,
        technicalDetail: e.toString(),
      );
    }
  }

  Future<void> start() async {
    if (_clientId != null) return;

    _lib = _openTdlib();
    _createClientId = _lib!
        .lookupFunction<_TdCreateClientIdNative, _TdCreateClientIdDart>(
            'td_create_client_id');
    _sendNative =
        _lib!.lookupFunction<_TdSendNative, _TdSendDart>('td_send');
    _executeNative =
        _lib!.lookupFunction<_TdExecuteNative, _TdExecuteDart>('td_execute');

    // Keep native log level quiet (errors only)
    execute({'@type': 'setLogVerbosityLevel', 'new_verbosity_level': 1});

    _clientId = _createClientId!();
    _receivePort = ReceivePort();
    _receivePort!.listen(_onRawEvent);

    _receiveIsolate = await Isolate.spawn<SendPort>(
      _receiveLoopEntry,
      _receivePort!.sendPort,
      debugName: 'tdlib_receive_isolate',
    );
  }

  static void _receiveLoopEntry(SendPort mainPort) {
    final lib = _openTdlib();
    final receive = lib
        .lookupFunction<_TdReceiveNative, _TdReceiveDart>('td_receive');

    while (true) {
      final ptr = receive(1.0);
      if (ptr != nullptr) {
        final raw = ptr.toDartString();
        if (raw.isNotEmpty) {
          mainPort.send(raw);
        }
      }
    }
  }

  void _onRawEvent(dynamic message) {
    if (message is! String) return;
    try {
      final map = jsonDecode(message) as Map<String, dynamic>;
      final extra = map['@extra'] as String?;

      if (extra != null && _pending.containsKey(extra)) {
        final completer = _pending.remove(extra)!;
        if (map['@type'] == 'error') {
          final code = (map['code'] as num?)?.toInt() ?? 500;
          final msg = (map['message'] as String?) ?? 'TDLib error';
          completer.completeError(TankException.fromTdError(code, msg));
        } else {
          completer.complete(map);
        }
        return;
      }

      _updatesController.add(map);
    } catch (_) {
      // Ignore malformed JSON frames
    }
  }

  Map<String, dynamic>? execute(Map<String, dynamic> request) {
    final exec = _executeNative;
    if (exec == null) return null;
    final ptr = jsonEncode(request).toNativeUtf8();
    try {
      final resultPtr = exec(ptr);
      if (resultPtr == nullptr) return null;
      return jsonDecode(resultPtr.toDartString()) as Map<String, dynamic>;
    } finally {
      calloc.free(ptr);
    }
  }

  Future<Map<String, dynamic>> send(
    Map<String, dynamic> request, {
    Duration timeout = const Duration(seconds: 30),
  }) async {
    final cid = _clientId;
    final fn = _sendNative;
    if (cid == null || fn == null) {
      throw const TankException(TankErrorCode.tdlibLibraryMissing);
    }

    final extra = _uuid.v4();
    final payload = Map<String, dynamic>.from(request)..['@extra'] = extra;
    final completer = Completer<Map<String, dynamic>>();
    _pending[extra] = completer;

    final ptr = jsonEncode(payload).toNativeUtf8();
    try {
      fn(cid, ptr);
    } finally {
      calloc.free(ptr);
    }

    return completer.future.timeout(
      timeout,
      onTimeout: () {
        _pending.remove(extra);
        throw const TankException(
          TankErrorCode.networkOffline,
          technicalDetail: 'TDLib request timed out',
        );
      },
    );
  }

  Future<void> dispose() async {
    for (final c in _pending.values) {
      if (!c.isCompleted) {
        c.completeError(const TankException(TankErrorCode.sessionExpired));
      }
    }
    _pending.clear();
    _receiveIsolate?.kill(priority: Isolate.immediate);
    _receiveIsolate = null;
    _receivePort?.close();
    _receivePort = null;
    _clientId = null;
    await _updatesController.close();
  }
}
