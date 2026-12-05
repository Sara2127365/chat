import 'dart:async';
import 'dart:io';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';

class NetworkInfo {
  static final NetworkInfo _instance = NetworkInfo._internal();
  factory NetworkInfo() => _instance;
  NetworkInfo._internal();

  final _controller = StreamController<bool>.broadcast();
  Stream<bool> get onConnectivityChanged => _controller.stream;

  final Connectivity _connectivity = Connectivity();
  StreamSubscription<List<ConnectivityResult>>? _connectivitySubscription;
  Timer? _timer;

  bool _lastStatus = true;
  bool _hasCheckedOnce = false;

  bool get hasConnection => _lastStatus;

  /// بدء المراقبة اللحظية لحالة الإنترنت على الجهاز
  void startMonitoring({Duration interval = const Duration(seconds: 3)}) {
    _timer?.cancel();
    _connectivitySubscription?.cancel();

    // 1. الاستماع الفوري المباشر لتغييرات شبكة الجهاز (WiFi / Data / Airplane)
    _connectivitySubscription =
        _connectivity.onConnectivityChanged.listen((results) {
      final isNone =
          results.isEmpty || results.every((r) => r == ConnectivityResult.none);

      if (isNone) {
        // تم إغلاق الإنترنت من الجهاز فوراً
        _updateStatus(false);
      } else {
        // تم تفعيل شبكة على الجهاز، نتحقق فوراً من توفر إنترنت فعلي
        checkConnection();
      }
    });

    // 2. فحص أولي فوري
    checkConnection();

    // 3. فحص دوري مستمر للتأكد من حالة إنترنت الجهاز
    _timer = Timer.periodic(interval, (_) {
      checkConnection();
    });
  }

  void _updateStatus(bool isConnected) {
    if (!_hasCheckedOnce || isConnected != _lastStatus) {
      _hasCheckedOnce = true;
      _lastStatus = isConnected;
      if (!_controller.isClosed) {
        _controller.add(isConnected);
      }
      debugPrint('[NetworkInfo] Device internet status changed: $isConnected');
    }
  }

  /// إيقاف المراقبة
  void stopMonitoring() {
    _timer?.cancel();
    _timer = null;
    _connectivitySubscription?.cancel();
    _connectivitySubscription = null;
  }

  /// التحقق الفعلي من اتصال الجهاز بالإنترنت (بغض النظر عن السيرفر)
  Future<bool> checkConnection() async {
    try {
      // فحص سريع لحالة الشبكة من نظام الجهاز أولاً
      final results = await _connectivity.checkConnectivity();
      if (results.isEmpty ||
          results.every((r) => r == ConnectivityResult.none)) {
        _updateStatus(false);
        return false;
      }

      if (kIsWeb) {
        _updateStatus(true);
        return true;
      }

      // فحص وصول الإنترنت الفعلي على الجهاز عبر اتصال TCP سريع (لا يعتمد على السيرفر ولا كاش الـ DNS)
      final isConnected = await _hasRealInternetAccess();
      _updateStatus(isConnected);
      return isConnected;
    } catch (_) {
      _updateStatus(false);
      return false;
    }
  }

  Future<bool> _hasRealInternetAccess() async {
    const targets = <(String, int)>[
      ('1.1.1.1', 53),
      ('8.8.8.8', 53),
      ('1.1.1.1', 443),
    ];

    final completer = Completer<bool>();
    var remaining = targets.length;

    for (final (host, port) in targets) {
      Socket.connect(
        host,
        port,
        timeout: const Duration(milliseconds: 1200),
      ).then((socket) {
        socket.destroy();
        if (!completer.isCompleted) {
          completer.complete(true);
        }
      }).catchError((_) {
        remaining--;
        if (remaining == 0 && !completer.isCompleted) {
          completer.complete(false);
        }
      });
    }

    return completer.future;
  }

  void dispose() {
    stopMonitoring();
    _controller.close();
  }
}
