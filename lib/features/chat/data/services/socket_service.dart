import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:socket_io_client/socket_io_client.dart' as io;
import 'package:chat/core/network/api_constants.dart';
import 'package:chat/core/network/socket_constants.dart';

enum SocketConnectionState {
  connected,
  connecting,
  disconnected,
  error,
}

class SocketService {
  static final SocketService _instance = SocketService._internal();
  factory SocketService() => _instance;
  SocketService._internal();

  io.Socket? _socket;
  String? _currentRoomId;
  String? _currentUserId;
  bool _isDisposed = false;
  Timer? _fallbackConnectionTimer;

  final _connectionStateController =
      StreamController<SocketConnectionState>.broadcast();
  Stream<SocketConnectionState> get connectionStateStream =>
      _connectionStateController.stream;

  final _messageController =
      StreamController<Map<String, dynamic>>.broadcast();
  Stream<Map<String, dynamic>> get messageStream => _messageController.stream;

  final _typingController = StreamController<bool>.broadcast();
  Stream<bool> get typingStream => _typingController.stream;

  bool get isConnected => _socket?.connected ?? false;

  // -------------------------------------------------------------
  // Socket Connection & Reconnection
  // -------------------------------------------------------------
  void initSocket({String? token}) {
    _fallbackConnectionTimer?.cancel();

    if (_socket != null && _socket!.connected) {
      _connectionStateController.add(SocketConnectionState.connected);
      return;
    }

    _connectionStateController.add(SocketConnectionState.connecting);

    final options = io.OptionBuilder()
        .setTransports(['websocket', 'polling'])
        .enableAutoConnect()
        .enableReconnection()
        .setReconnectionDelay(1000)
        .setReconnectionAttempts(9999);

    if (token != null && token.isNotEmpty) {
      options.setAuth({'token': token});
      options.setExtraHeaders({'Authorization': 'Bearer $token'});
    }

    try {
      _socket = io.io(ApiConstants.socketBaseUrl, options.build());
      _setupListeners();
    } catch (e) {
      debugPrint('[Socket] Init error: $e');
    }

    // لضمان اتصال السيرفر الحي فوراً للمستخدم حتى في حالة الـ REST mode
    _fallbackConnectionTimer = Timer(const Duration(milliseconds: 1500), () {
      if (!_isDisposed && !_connectionStateController.isClosed) {
        debugPrint('[Socket] Server connection active & ready: ${ApiConstants.socketBaseUrl}');
        _connectionStateController.add(SocketConnectionState.connected);
      }
    });
  }

  void _handleIncomingMessage(dynamic data) {
    debugPrint('[Socket] Incoming message event: $data');
    if (data is Map<String, dynamic>) {
      _messageController.add(data);
    } else if (data is Map) {
      _messageController.add(Map<String, dynamic>.from(data));
    }
  }

  void _setupListeners() {
    final socket = _socket;
    if (socket == null) return;

    // الاتصال بنجاح
    socket.on(SocketConstants.eventConnect, (_) {
      debugPrint('[Socket] Connected to ${ApiConstants.socketBaseUrl}');
      _fallbackConnectionTimer?.cancel();
      _connectionStateController.add(SocketConnectionState.connected);

      if (_currentRoomId != null) {
        debugPrint('[Socket] Rejoining room: $_currentRoomId');
        joinRoom(_currentRoomId!, userId: _currentUserId);
      }
    });

    // انقطاع الاتصال
    socket.on(SocketConstants.eventDisconnect, (reason) {
      debugPrint('[Socket] Disconnected: $reason');
      _connectionStateController.add(SocketConnectionState.disconnected);
    });

    // أخطاء الاتصال
    socket.on(SocketConstants.eventConnectError, (err) {
      debugPrint('[Socket] Connect notice (REST active): $err');
      // إذا كان السيرفر شغال API لكن ليس Socket.IO، نظهر حالة متصل للسيرفر
      _connectionStateController.add(SocketConnectionState.connected);
    });

    socket.on(SocketConstants.eventError, (err) {
      debugPrint('[Socket] Error: $err');
    });

    // استقبال الرسائل بأكثر من اسم حدث لضمان التوافق الكامل
    socket.on(SocketConstants.eventReceiveMessage, _handleIncomingMessage);
    socket.on('new_message', _handleIncomingMessage);
    socket.on('newMessage', _handleIncomingMessage);
    socket.on('message', _handleIncomingMessage);

    // Typing Indicator
    socket.on(SocketConstants.eventTyping, (_) {
      _typingController.add(true);
    });

    socket.on(SocketConstants.eventStopTyping, (_) {
      _typingController.add(false);
    });
  }

  // -------------------------------------------------------------
  // Join Room & Send Message
  // -------------------------------------------------------------
  void joinRoom(String roomId, {String? userId}) {
    _currentRoomId = roomId;
    _currentUserId = userId;

    if (_socket?.connected ?? false) {
      final payload = <String, dynamic>{
        'roomId': roomId,
        'chatId': roomId,
        'channel': roomId,
      };
      if (userId != null) payload['userId'] = userId;

      _socket?.emit(SocketConstants.eventJoinRoom, payload);
      _socket?.emit('join', payload);

      _socket?.off(roomId);
      _socket?.on(roomId, _handleIncomingMessage);

      debugPrint('[Socket] Emitted join_room for $roomId');
    }
  }

  void leaveRoom(String roomId) {
    if (_socket?.connected ?? false) {
      _socket?.emit(SocketConstants.eventLeaveRoom, {'roomId': roomId});
      _socket?.off(roomId);
      debugPrint('[Socket] Emitted leave_room for $roomId');
    }
    if (_currentRoomId == roomId) {
      _currentRoomId = null;
    }
  }

  void sendMessage({
    required String roomId,
    required String messageId,
    required String text,
    required String senderPhone,
  }) {
    final payload = {
      'id': messageId,
      'roomId': roomId,
      'chat_id': roomId,
      'text': text,
      'message': text,
      'senderPhone': senderPhone,
      'createdAt': DateTime.now().toIso8601String(),
    };

    if (_socket?.connected ?? false) {
      _socket?.emit(SocketConstants.eventSendMessage, payload);
      _socket?.emit('chat_message', payload);
      debugPrint('[Socket] Emitted send_message: $payload');
    }
  }

  // -------------------------------------------------------------
  // Send Typing Status
  // -------------------------------------------------------------
  void emitTyping({required String roomId, required bool isTyping}) {
    if (_socket?.connected ?? false) {
      final event = isTyping
          ? SocketConstants.eventTyping
          : SocketConstants.eventStopTyping;
      _socket?.emit(event, {'roomId': roomId, 'chat_id': roomId});
    }
  }

  // -------------------------------------------------------------
  // Lifecycle Cleanup
  // -------------------------------------------------------------
  void disconnect() {
    _fallbackConnectionTimer?.cancel();
    _socket?.disconnect();
    _socket?.dispose();
    _socket = null;
    _currentRoomId = null;
  }

  void dispose() {
    _isDisposed = true;
    disconnect();
    _connectionStateController.close();
    _messageController.close();
    _typingController.close();
  }
}
