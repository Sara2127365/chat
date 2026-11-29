import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:chat/core/network/network_info.dart';
import 'package:chat/core/storage/cache_helper.dart';
import 'package:chat/features/chat/data/models/chat_message.dart';
import 'package:chat/features/chat/data/services/chat_api_service.dart';
import 'package:chat/features/chat/data/services/socket_service.dart';
import 'chat_event.dart';
import 'chat_state.dart';

class ChatBloc extends Bloc<ChatEvent, ChatState> {
  final SocketService _socketService;
  final ChatApiService _chatApiService;
  final NetworkInfo _networkInfo;

  StreamSubscription<SocketConnectionState>? _connectionSubscription;
  StreamSubscription<Map<String, dynamic>>? _messageSubscription;
  StreamSubscription<bool>? _typingSubscription;
  StreamSubscription<bool>? _networkSubscription;

  // Phase 4: منع تكرار الرسائل (Message Deduplication)
  final Set<String> _seenMessageIds = {};

  String? _roomId;
  String? _myPhone;

  ChatBloc({
    SocketService? socketService,
    ChatApiService? chatApiService,
    NetworkInfo? networkInfo,
  })  : _socketService = socketService ?? SocketService(),
        _chatApiService = chatApiService ?? ChatApiService(),
        _networkInfo = networkInfo ?? NetworkInfo(),
        super(const ChatState.initial()) {
    on<InitChat>(_onInitChat);
    on<SendMessage>(_onSendMessage);
    on<ReceiveMessage>(_onReceiveMessage);
    on<SendTyping>(_onSendTyping);
    on<TypingReceived>(_onTypingReceived);
    on<ConnectionStateChanged>(_onConnectionStateChanged);
    on<InternetStatusChanged>(_onInternetStatusChanged);
    on<DisposeChat>(_onDisposeChat);
  }

  // -----------------------------------------------------------------
  // Phase 2 & 3: Initialize Socket & Join Room & Load Real Messages
  // -----------------------------------------------------------------
  Future<void> _onInitChat(InitChat event, Emitter<ChatState> emit) async {
    emit(const ChatState.loading());

    _roomId = event.roomId;
    _myPhone = event.myPhone ?? await CacheHelper.getPhone() ?? 'User';

    // 1. مراقبة حالة الإنترنت
    _networkInfo.startMonitoring();
    _networkSubscription?.cancel();
    _networkSubscription = _networkInfo.onConnectivityChanged.listen((hasInternet) {
      add(ChatEvent.internetStatusChanged(hasInternet: hasInternet));
    });

    final hasInternet = await _networkInfo.checkConnection();

    // 2. جلب الرسائل الحقيقية من السيرفر
    final List<ChatMessage> loadedMessages = [];
    if (hasInternet) {
      try {
        final remoteMessages = await _chatApiService.getMessages(_roomId!);
        for (final m in remoteMessages) {
          final id = m['id']?.toString() ??
              DateTime.now().millisecondsSinceEpoch.toString();
          final text = m['text']?.toString() ?? m['message']?.toString() ?? '';
          final sender = m['sender']?.toString() ?? '';
          final senderPhone = m['sender_phone']?.toString() ??
              m['senderPhone']?.toString() ??
              '';

          final isMe = sender == 'user' ||
              sender == 'client' ||
              (senderPhone.isNotEmpty && senderPhone == _myPhone);

          final time = m['time']?.toString() ?? m['created_at']?.toString() ?? '';

          if (!_seenMessageIds.contains(id)) {
            _seenMessageIds.add(id);
            loadedMessages.add(ChatMessage(
              id: id,
              text: text,
              isMe: isMe,
              time: time,
              isRead: true,
            ));
          }
        }
      } catch (e) {
        debugPrint('[ChatBloc] Error fetching messages: $e');
      }
    }

    emit(ChatState.loaded(
      messages: loadedMessages,
      roomId: _roomId,
      hasInternet: hasInternet,
      connectionState: SocketConnectionState.connecting,
      isOtherTyping: false,
    ));

    // تحديد المحادثة كمقروءة في السيرفر
    if (hasInternet) {
      _chatApiService.markChatRead(_roomId!);
    }

    // بدء اتصال الـ Socket بالتوكن
    final token = await CacheHelper.getToken();
    _listenToSocketEvents();
    _socketService.initSocket(token: token);
    _socketService.joinRoom(_roomId!, userId: _myPhone);
  }

  void _listenToSocketEvents() {
    _cancelSubscriptions();

    _connectionSubscription =
        _socketService.connectionStateStream.listen((status) {
      add(ChatEvent.connectionStateChanged(connectionState: status));
    });

    _messageSubscription = _socketService.messageStream.listen((data) {
      final id = data['id']?.toString() ??
          DateTime.now().millisecondsSinceEpoch.toString();
      final text = data['text']?.toString() ?? data['message']?.toString() ?? '';
      final sender = data['sender']?.toString() ?? '';
      final senderPhone = data['senderPhone']?.toString() ??
          data['sender_phone']?.toString() ??
          '';

      final isMe = sender == 'user' ||
          sender == 'client' ||
          (senderPhone.isNotEmpty && senderPhone == _myPhone);

      final now = DateTime.now();
      final timeFormatted =
          '${now.hour > 12 ? now.hour - 12 : now.hour}:${now.minute.toString().padLeft(2, '0')} ${now.hour >= 12 ? 'م' : 'ص'}';

      final newMsg = ChatMessage(
        id: id,
        text: text,
        isMe: isMe,
        time: data['time']?.toString() ?? timeFormatted,
        isRead: true,
      );

      add(ChatEvent.receiveMessage(message: newMsg));
    });

    _typingSubscription = _socketService.typingStream.listen((isTyping) {
      add(ChatEvent.typingReceived(isTyping: isTyping));
    });
  }

  // -----------------------------------------------------------------
  // Phase 3 & 4: Send Message
  // -----------------------------------------------------------------
  Future<void> _onSendMessage(
    SendMessage event,
    Emitter<ChatState> emit,
  ) async {
    final text = event.text.trim();
    if (text.isEmpty) return;

    if (state is LoadedStateChat) {
      final currentState = state as LoadedStateChat;

      final messageId =
          'msg_${DateTime.now().millisecondsSinceEpoch}';

      if (_seenMessageIds.contains(messageId)) return;
      _seenMessageIds.add(messageId);

      final now = DateTime.now();
      final timeFormatted =
          '${now.hour > 12 ? now.hour - 12 : now.hour}:${now.minute.toString().padLeft(2, '0')} ${now.hour >= 12 ? 'م' : 'ص'}';

      final newMessage = ChatMessage(
        id: messageId,
        text: text,
        isMe: true,
        time: timeFormatted,
        isRead: false,
      );

      final updatedMessages = List<ChatMessage>.from(currentState.messages)
        ..add(newMessage);

      emit(currentState.copyWith(messages: updatedMessages));

      // 1. إرسال عبر السوكت
      if (_roomId != null) {
        _socketService.sendMessage(
          roomId: _roomId!,
          messageId: messageId,
          text: text,
          senderPhone: _myPhone ?? 'User',
        );
        _socketService.emitTyping(roomId: _roomId!, isTyping: false);

        // 2. إرسال للـ API لحفظها في السيرفر
        _chatApiService.sendMessage(chatId: _roomId!, text: text);
      }
    }
  }

  void _onReceiveMessage(
    ReceiveMessage event,
    Emitter<ChatState> emit,
  ) {
    if (state is LoadedStateChat) {
      final currentState = state as LoadedStateChat;

      if (_seenMessageIds.contains(event.message.id)) {
        return;
      }

      _seenMessageIds.add(event.message.id);

      final updatedMessages = List<ChatMessage>.from(currentState.messages)
        ..add(event.message);

      emit(currentState.copyWith(
        messages: updatedMessages,
        isOtherTyping: false,
      ));
    }
  }

  void _onSendTyping(
    SendTyping event,
    Emitter<ChatState> emit,
  ) {
    if (_roomId != null) {
      _socketService.emitTyping(roomId: _roomId!, isTyping: event.isTyping);
    }
  }

  void _onTypingReceived(
    TypingReceived event,
    Emitter<ChatState> emit,
  ) {
    if (state is LoadedStateChat) {
      final currentState = state as LoadedStateChat;
      emit(currentState.copyWith(isOtherTyping: event.isTyping));
    }
  }

  void _onConnectionStateChanged(
    ConnectionStateChanged event,
    Emitter<ChatState> emit,
  ) {
    if (state is LoadedStateChat) {
      final currentState = state as LoadedStateChat;
      emit(currentState.copyWith(connectionState: event.connectionState));
    }
  }

  // -----------------------------------------------------------------
  // Internet Connection Status Changed
  // -----------------------------------------------------------------
  Future<void> _onInternetStatusChanged(
    InternetStatusChanged event,
    Emitter<ChatState> emit,
  ) async {
    if (state is LoadedStateChat) {
      final currentState = state as LoadedStateChat;
      emit(currentState.copyWith(hasInternet: event.hasInternet));

      if (event.hasInternet) {
        debugPrint('[ChatBloc] Internet restored! Reconnecting socket & syncing messages.');
        final token = await CacheHelper.getToken();
        _socketService.initSocket(token: token);
        if (_roomId != null) {
          _socketService.joinRoom(_roomId!, userId: _myPhone);
          _syncRemoteMessages();
        }
      } else {
        debugPrint('[ChatBloc] Internet lost!');
      }
    }
  }

  Future<void> _syncRemoteMessages() async {
    if (_roomId == null) return;
    try {
      final remoteMessages = await _chatApiService.getMessages(_roomId!);
      for (final m in remoteMessages) {
        final id = m['id']?.toString() ?? '';
        if (id.isNotEmpty && !_seenMessageIds.contains(id)) {
          final text = m['text']?.toString() ?? m['message']?.toString() ?? '';
          final sender = m['sender']?.toString() ?? '';
          final isMe = sender == 'user' || sender == 'client';
          final time = m['time']?.toString() ?? '';

          add(ChatEvent.receiveMessage(
            message: ChatMessage(
              id: id,
              text: text,
              isMe: isMe,
              time: time,
              isRead: true,
            ),
          ));
        }
      }
    } catch (_) {}
  }

  void _onDisposeChat(
    DisposeChat event,
    Emitter<ChatState> emit,
  ) {
    if (_roomId != null) {
      _socketService.leaveRoom(_roomId!);
    }
    _cancelSubscriptions();
    _networkSubscription?.cancel();
    _networkInfo.stopMonitoring();
    _socketService.disconnect();
  }

  void _cancelSubscriptions() {
    _connectionSubscription?.cancel();
    _messageSubscription?.cancel();
    _typingSubscription?.cancel();
    _connectionSubscription = null;
    _messageSubscription = null;
    _typingSubscription = null;
  }

  @override
  Future<void> close() {
    if (_roomId != null) {
      _socketService.leaveRoom(_roomId!);
    }
    _cancelSubscriptions();
    _networkSubscription?.cancel();
    _networkInfo.stopMonitoring();
    _socketService.dispose();
    return super.close();
  }
}
