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
  bool get hasConnection => _lastStatus;

  /// بدء المراقبة الدورية لحالة الإنترنت
  void startMonitoring({Duration interval = const Duration(seconds: 3)}) {
    _timer?.cancel();
    checkConnection();
    _timer = Timer.periodic(interval, (_) => checkConnection());
  }

  /// إيقاف المراقبة
  void stopMonitoring() {
    _timer?.cancel();
  }

  /// التحقق الفعلي من إمكانية الوصول للسيرفر أو الإنترنت
  Future<bool> checkConnection() async {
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
      if (_lastStatus != false) {
        _lastStatus = false;
        _controller.add(false);
        debugPrint('[NetworkInfo] Internet status changed: false');
      }
      return false;
    }
  }

  void dispose() {
    _timer?.cancel();
    _controller.close();
  }
}
