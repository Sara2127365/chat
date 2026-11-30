import 'dart:async';
import 'dart:io';
import 'package:flutter/foundation.dart';

class NetworkInfo {
  static final NetworkInfo _instance = NetworkInfo._internal();
  factory NetworkInfo() => _instance;
  NetworkInfo._internal();

  final _controller = StreamController<bool>.broadcast();
  Stream<bool> get onConnectivityChanged => _controller.stream;

  Timer? _timer;
  bool _lastStatus = true;
  bool? _simulatedStatus; // للتحكم اليدوي في حالة الإنترنت للاختبار

  bool get hasConnection => _simulatedStatus ?? _lastStatus;
  bool get isSimulated => _simulatedStatus != null;

  /// بدء المراقبة الدورية لحالة الإنترنت
  void startMonitoring({Duration interval = const Duration(seconds: 4)}) {
    _timer?.cancel();
    checkConnection();
    _timer = Timer.periodic(interval, (_) {
      if (_simulatedStatus == null) {
        checkConnection();
      }
    });
  }

  /// إيقاف المراقبة
  void stopMonitoring() {
    _timer?.cancel();
  }

  /// تبديل حالة الإنترنت يدوياً للتحكم والاختبار (Toggle Online / Offline)
  bool toggleSimulation() {
    final current = _simulatedStatus ?? _lastStatus;
    final next = !current;
    _simulatedStatus = next;
    _controller.add(next);
    debugPrint('[NetworkInfo] Manual internet toggle: $next (simulated)');
    return next;
  }

  /// إعادة الضبط للوضع الحقيقي التلقائي
  void resetSimulation() {
    _simulatedStatus = null;
    checkConnection();
  }

  /// التحقق الفعلي من إمكانية الوصول للسيرفر أو الإنترنت
  Future<bool> checkConnection() async {
    if (_simulatedStatus != null) {
      return _simulatedStatus!;
    }

    try {
      final result = await InternetAddress.lookup('rafeq.fassla.net')
          .timeout(const Duration(seconds: 3));

      final isConnected = result.isNotEmpty && result[0].rawAddress.isNotEmpty;

      if (isConnected != _lastStatus) {
        _lastStatus = isConnected;
        _controller.add(isConnected);
        debugPrint('[NetworkInfo] Internet status changed: $isConnected');
      }
      return isConnected;
    } catch (_) {
      // محاولة فحص 8.8.8.8 احتياطياً لضمان عدم حدوث خطأ بسبب DNS محلي
      try {
        final result = await InternetAddress.lookup('google.com')
            .timeout(const Duration(seconds: 2));
        final isConnected = result.isNotEmpty && result[0].rawAddress.isNotEmpty;
        if (isConnected != _lastStatus) {
          _lastStatus = isConnected;
          _controller.add(isConnected);
        }
        return isConnected;
      } catch (_) {
        if (_lastStatus != false) {
          _lastStatus = false;
          _controller.add(false);
          debugPrint('[NetworkInfo] Internet status changed: false');
        }
        return false;
      }
    }
  }

  void dispose() {
    _timer?.cancel();
    _controller.close();
  }
}
