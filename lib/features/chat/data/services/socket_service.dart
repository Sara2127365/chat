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

  @visibleForTesting
  SocketService.forTest();

  io.Socket? _socket;
  String? _currentRoomId;
  String? _currentSocketChannel;
  String? _currentUserId;
  String? _currentUserPhone;
  bool _isDisposed = false;
  Timer? _autoResetTypingTimer;

  final _connectionStateController =
      StreamController<SocketConnectionState>.broadcast();
  Stream<SocketConnectionState> get connectionStateStream =>
      _connectionStateController.stream;

  final _messageController = StreamController<Map<String, dynamic>>.broadcast();
  Stream<Map<String, dynamic>> get messageStream => _messageController.stream;

  final _typingController = StreamController<bool>.broadcast();
  Stream<bool> get typingStream => _typingController.stream;

  bool get isConnected => _socket?.connected ?? false;

  void _emitConnectionState(SocketConnectionState state) {
    if (!_isDisposed && !_connectionStateController.isClosed) {
      _connectionStateController.add(state);
    }
  }

  // -------------------------------------------------------------
  // Socket Connection & Reconnection
  // -------------------------------------------------------------
  void initSocket({String? token}) {
    if (_isDisposed || _connectionStateController.isClosed) return;

    if (_socket != null && _socket!.connected) {
      _emitConnectionState(SocketConnectionState.connected);
      return;
    }

    _emitConnectionState(SocketConnectionState.connecting);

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
      _emitConnectionState(SocketConnectionState.error);
    }
  }

  bool _matchesCurrentRoom(Map<String, dynamic> map) {
    final targetRoom = map['roomId']?.toString() ??
        map['chat_id']?.toString() ??
        map['chatId']?.toString();
    final targetChannel = map['channel']?.toString() ??
        map['socket_channel']?.toString() ??
        map['socketChannel']?.toString();

    if (targetRoom == null && targetChannel == null) return true;
    if (_currentRoomId != null && targetRoom == _currentRoomId) return true;
    if (_currentSocketChannel != null &&
        (targetChannel == _currentSocketChannel ||
            targetRoom == _currentSocketChannel)) {
      return true;
    }
    if (_currentRoomId != null && targetChannel == _currentRoomId) return true;
    return false;
  }

  void _handleIncomingMessage(dynamic data) {
    debugPrint('[Socket] Incoming message event: $data');
    if (data is Map) {
      var map = Map<String, dynamic>.from(data);
      if (map['data'] is Map &&
          map['text'] == null &&
          map['message'] == null &&
          map['type'] == null &&
          map['event'] == null) {
        map = Map<String, dynamic>.from(map['data'] as Map);
      }

      if (!_matchesCurrentRoom(map)) return;

      final eventType = map['type']?.toString() ?? map['event']?.toString();
      if (eventType == 'typing' ||
          eventType == 'user_typing' ||
          eventType == 'userTyping' ||
          eventType == 'is_typing' ||
          eventType == 'display_typing') {
        _handleIncomingTyping(map, true);
        return;
      }
      if (eventType == 'stop_typing' || eventType == 'stopTyping') {
        _handleIncomingTyping(map, false);
        return;
      }

      if (!_isDisposed && !_messageController.isClosed) {
        _messageController.add(map);
      }
    }
  }

  void _handleIncomingTyping(dynamic data, bool isTypingDefault) {
    debugPrint('[Socket] Incoming typing event: $data');
    bool isTyping = isTypingDefault;
    if (data is Map) {
      final rawMap = Map<String, dynamic>.from(data);
      final map = rawMap['data'] is Map
          ? Map<String, dynamic>.from(rawMap['data'] as Map)
          : rawMap;

      if (!_matchesCurrentRoom(map)) return;

      final sender =
          map['sender']?.toString() ?? map['sender_type']?.toString();
      final senderId = map['userId']?.toString() ??
          map['user_id']?.toString() ??
          map['sender_id']?.toString() ??
          map['senderId']?.toString();
      final senderPhone =
          map['senderPhone']?.toString() ?? map['sender_phone']?.toString();

      final isSelfById = senderId != null &&
          senderId.isNotEmpty &&
          _currentUserId != null &&
          _currentUserId!.isNotEmpty &&
          senderId == _currentUserId;
      final isSelfByPhone = senderPhone != null &&
          senderPhone.isNotEmpty &&
          ((_currentUserPhone != null &&
                  _currentUserPhone!.isNotEmpty &&
                  senderPhone == _currentUserPhone) ||
              (_currentUserId != null &&
                  _currentUserId!.isNotEmpty &&
                  senderPhone == _currentUserId));
      final hasSenderIdentity = (senderId != null && senderId.isNotEmpty) ||
          (senderPhone != null && senderPhone.isNotEmpty);

      // تجاهل الحدث فقط إذا كان صادراً من نفس المستخدم الحالي
      if (isSelfById ||
          isSelfByPhone ||
          (!hasSenderIdentity && (sender == 'user' || sender == 'client'))) {
        return;
      }

      final rawTyping = map['isTyping'] ?? map['is_typing'] ?? map['typing'];
      if (rawTyping != null) {
        isTyping = rawTyping == true || rawTyping == 'true' || rawTyping == 1;
      }
    }

    _autoResetTypingTimer?.cancel();
    if (!_isDisposed && !_typingController.isClosed) {
      _typingController.add(isTyping);
    }

    if (isTyping) {
      // إعادة التعيين التلقائي بعد 4.5 ثوانٍ إذا لم يرسل الطرف الآخر stop_typing
      _autoResetTypingTimer = Timer(const Duration(milliseconds: 4500), () {
        if (!_isDisposed && !_typingController.isClosed) {
          _typingController.add(false);
        }
      });
    }
  }

  void _setupListeners() {
    final socket = _socket;
    if (socket == null) return;

    // الاتصال بنجاح
    socket.on(SocketConstants.eventConnect, (_) {
      debugPrint('[Socket] Connected to ${ApiConstants.socketBaseUrl}');
      _emitConnectionState(SocketConnectionState.connected);

      if (_currentRoomId != null) {
        debugPrint('[Socket] Rejoining room: $_currentRoomId');
        joinRoom(
          _currentRoomId!,
          userId: _currentUserId,
          userPhone: _currentUserPhone,
          socketChannel: _currentSocketChannel,
        );
      }
    });

    // انقطاع الاتصال
    socket.on(SocketConstants.eventDisconnect, (reason) {
      debugPrint('[Socket] Disconnected: $reason');
      _emitConnectionState(SocketConnectionState.disconnected);
    });

    // أخطاء الاتصال
    socket.on(SocketConstants.eventConnectError, (err) {
      debugPrint('[Socket] Connect error: $err');
      _emitConnectionState(SocketConnectionState.error);
    });

    socket.on(SocketConstants.eventError, (err) {
      debugPrint('[Socket] Error: $err');
    });

    // استقبال الرسائل بأكثر من اسم حدث لضمان التوافق الكامل
    socket.on(SocketConstants.eventReceiveMessage, _handleIncomingMessage);
    socket.on('new_message', _handleIncomingMessage);
    socket.on('newMessage', _handleIncomingMessage);
    socket.on('message', _handleIncomingMessage);

    // Typing Indicators - الاستماع لكافة أحداث الكتابة المحتملة من السيرفر
    socket.on(
        SocketConstants.eventTyping, (d) => _handleIncomingTyping(d, true));
    socket.on('user_typing', (d) => _handleIncomingTyping(d, true));
    socket.on('userTyping', (d) => _handleIncomingTyping(d, true));
    socket.on('is_typing', (d) => _handleIncomingTyping(d, true));
    socket.on('display_typing', (d) => _handleIncomingTyping(d, true));

    socket.on(SocketConstants.eventStopTyping,
        (d) => _handleIncomingTyping(d, false));
    socket.on('stop_typing', (d) => _handleIncomingTyping(d, false));
    socket.on('stopTyping', (d) => _handleIncomingTyping(d, false));
  }

  // -------------------------------------------------------------
  // Join Room & Send Message
  // -------------------------------------------------------------
  void joinRoom(
    String roomId, {
    String? userId,
    String? userPhone,
    String? socketChannel,
  }) {
    _currentRoomId = roomId;
    _currentUserId = userId;
    _currentUserPhone = userPhone;
    _currentSocketChannel = socketChannel;

    if (_socket?.connected ?? false) {
      final channelName = (socketChannel != null && socketChannel.isNotEmpty)
          ? socketChannel
          : roomId;
      final payload = <String, dynamic>{
        'roomId': roomId,
        'chatId': roomId,
        'chat_id': roomId,
        'channel': channelName,
      };
      if (userId != null && userId.isNotEmpty) payload['userId'] = userId;
      if (userPhone != null && userPhone.isNotEmpty) {
        payload['senderPhone'] = userPhone;
      }

      _socket?.emit(SocketConstants.eventJoinRoom, payload);
      _socket?.emit('join', payload);

      _socket?.off(roomId);
      _socket?.on(roomId, _handleIncomingMessage);
      if (channelName != roomId) {
        _socket?.off(channelName);
        _socket?.on(channelName, _handleIncomingMessage);
      }

      debugPrint(
          '[Socket] Emitted join_room for $roomId (channel: $channelName)');
    }
  }

  void leaveRoom(String roomId) {
    if (_socket?.connected ?? false) {
      _socket?.emit(SocketConstants.eventLeaveRoom, {
        'roomId': roomId,
        'chat_id': roomId,
        if (_currentSocketChannel != null) 'channel': _currentSocketChannel,
      });
      _socket?.off(roomId);
      if (_currentSocketChannel != null && _currentSocketChannel != roomId) {
        _socket?.off(_currentSocketChannel!);
      }
      debugPrint('[Socket] Emitted leave_room for $roomId');
    }
    if (_currentRoomId == roomId) {
      _currentRoomId = null;
      _currentSocketChannel = null;
    }
  }

  void sendMessage({
    required String roomId,
    required String messageId,
    required String text,
    required String senderPhone,
    String? userId,
    String? socketChannel,
  }) {
    final channelName = (socketChannel != null && socketChannel.isNotEmpty)
        ? socketChannel
        : (_currentSocketChannel ?? roomId);
    final payload = {
      'id': messageId,
      'roomId': roomId,
      'chatId': roomId,
      'chat_id': roomId,
      'channel': channelName,
      'text': text,
      'message': text,
      'sender': 'user',
      if (userId != null && userId.isNotEmpty) 'userId': userId,
      if (userId != null && userId.isNotEmpty) 'sender_id': userId,
      'senderPhone': senderPhone,
      'sender_phone': senderPhone,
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
  void emitTyping({
    required String roomId,
    required bool isTyping,
    String? socketChannel,
    String? userId,
    String? senderPhone,
  }) {
    if (_socket?.connected ?? false) {
      final event = isTyping
          ? SocketConstants.eventTyping
          : SocketConstants.eventStopTyping;
      final channelName = (socketChannel != null && socketChannel.isNotEmpty)
          ? socketChannel
          : (_currentSocketChannel ?? roomId);
      final uid = userId ?? _currentUserId;
      final phone = senderPhone ?? _currentUserPhone;

      final payload = <String, dynamic>{
        'roomId': roomId,
        'chatId': roomId,
        'chat_id': roomId,
        'channel': channelName,
        'isTyping': isTyping,
        'is_typing': isTyping,
        'typing': isTyping,
        if (uid != null && uid.isNotEmpty) 'userId': uid,
        if (uid != null && uid.isNotEmpty) 'sender_id': uid,
        if (phone != null && phone.isNotEmpty) 'senderPhone': phone,
        if (phone != null && phone.isNotEmpty) 'sender_phone': phone,
      };
      _socket?.emit(event, payload);
      debugPrint('[Socket] Emitted $event: $payload');
    }
  }

  // -------------------------------------------------------------
  // Lifecycle Cleanup
  // -------------------------------------------------------------
  void disconnect() {
    _autoResetTypingTimer?.cancel();
    _autoResetTypingTimer = null;
    _socket?.disconnect();
    _socket?.dispose();
    _socket = null;
    _currentRoomId = null;
    _currentSocketChannel = null;
    _emitConnectionState(SocketConnectionState.disconnected);
  }

  void dispose() {
    _isDisposed = true;
    disconnect();
    _connectionStateController.close();
    _messageController.close();
    _typingController.close();
  }
}
