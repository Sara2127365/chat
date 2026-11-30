import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:chat/core/network/network_info.dart';
import 'package:chat/core/storage/cache_helper.dart';
import 'package:chat/core/utils/date_formatter.dart';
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

  // Real-time synchronization timer with the live backend server
  Timer? _serverSyncTimer;

  // منع تكرار الرسائل (Message Deduplication)
  final Set<String> _seenMessageIds = {};
  String? _lastSentText;
  DateTime? _lastSentTime;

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
  // Initialize Socket & Join Room & Load Real Messages from Server
  // -----------------------------------------------------------------
  Future<void> _onInitChat(InitChat event, Emitter<ChatState> emit) async {
    emit(const ChatState.loading());

    _roomId = event.roomId;
    _myPhone = event.myPhone ?? await CacheHelper.getPhone() ?? 'User';
    _seenMessageIds.clear();

    // 1. مراقبة حالة الإنترنت
    _networkInfo.startMonitoring();
    _networkSubscription?.cancel();
    _networkSubscription = _networkInfo.onConnectivityChanged.listen((hasInternet) {
      add(ChatEvent.internetStatusChanged(hasInternet: hasInternet));
    });

    final hasInternet = await _networkInfo.checkConnection();

    // 2. جلب الرسائل الحقيقية من السيرفر الحي
    final List<ChatMessage> loadedMessages = [];
    if (hasInternet && _roomId != null && _roomId!.isNotEmpty) {
      try {
        final remoteMessages = await _chatApiService.getMessages(_roomId!);
        for (final m in remoteMessages) {
          final id = m['id']?.toString() ?? '';
          if (id.isEmpty) continue;

          // منع التكرار في القائمة الابتدائية
          if (_seenMessageIds.contains(id) ||
              loadedMessages.any((msg) => msg.id == id)) {
            continue;
          }

          final text = m['text']?.toString() ?? m['message']?.toString() ?? '';
          final sender = m['sender']?.toString() ?? '';
          final senderPhone = m['sender_phone']?.toString() ??
              m['senderPhone']?.toString() ??
              '';

          final isMe = sender == 'user' ||
              sender == 'client' ||
              (senderPhone.isNotEmpty && senderPhone == _myPhone);

          final formattedTime = DateFormatter.formatDateTime(
            time: m['time'],
            createdAt: m['created_at'],
            date: m['date'],
          );

          _seenMessageIds.add(id);
          loadedMessages.add(ChatMessage(
            id: id,
            text: text,
            isMe: isMe,
            time: formattedTime,
            isRead: true,
          ));
        }
      } catch (e) {
        debugPrint('[ChatBloc] Error fetching messages: $e');
      }
    }

    emit(ChatState.loaded(
      messages: loadedMessages,
      roomId: _roomId,
      hasInternet: hasInternet,
      connectionState: hasInternet ? SocketConnectionState.connected : SocketConnectionState.disconnected,
      isOtherTyping: false,
    ));

    // تحديد المحادثة كمقروءة في السيرفر
    if (hasInternet && _roomId != null && _roomId!.isNotEmpty) {
      _chatApiService.markChatRead(_roomId!);
    }

    // بدء اتصال الـ Socket بالتوكن
    final token = await CacheHelper.getToken();
    _listenToSocketEvents();
    _socketService.initSocket(token: token);
    if (_roomId != null && _roomId!.isNotEmpty) {
      _socketService.joinRoom(_roomId!, userId: _myPhone);
    }

    // تفعيل المزامنة اللحظية الحقيقية مع السيرفر كل 3 ثوانٍ
    _startServerSyncTimer();
  }

  void _startServerSyncTimer() {
    _serverSyncTimer?.cancel();
    _serverSyncTimer = Timer.periodic(const Duration(seconds: 3), (_) {
      if (state is LoadedStateChat && (state as LoadedStateChat).hasInternet) {
        _syncRemoteMessages();
      }
    });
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

      final formattedTime = DateFormatter.formatDateTime(
        time: data['time'],
        createdAt: data['createdAt'] ?? data['created_at'],
      );

      final newMsg = ChatMessage(
        id: id,
        text: text,
        isMe: isMe,
        time: formattedTime,
        isRead: true,
      );

      add(ChatEvent.receiveMessage(message: newMsg));
    });

    _typingSubscription = _socketService.typingStream.listen((isTyping) {
      add(ChatEvent.typingReceived(isTyping: isTyping));
    });
  }

  // -----------------------------------------------------------------
  // Send Message - Real Live Request Only (No Mock Data)
  // -----------------------------------------------------------------
  Future<void> _onSendMessage(
    SendMessage event,
    Emitter<ChatState> emit,
  ) async {
    final text = event.text.trim();
    if (text.isEmpty) return;

    // 1. منع إرسال نفس الرسالة مكررة في أقل من 1.5 ثانية (Duplicate Send Debounce)
    final now = DateTime.now();
    if (_lastSentText == text &&
        _lastSentTime != null &&
        now.difference(_lastSentTime!).inMilliseconds < 1500) {
      debugPrint('[ChatBloc] Prevent duplicate send for: $text');
      return;
    }
    _lastSentText = text;
    _lastSentTime = now;

    if (state is LoadedStateChat) {
      final currentState = state as LoadedStateChat;

      final messageId = 'msg_${DateTime.now().millisecondsSinceEpoch}';

      if (_seenMessageIds.contains(messageId)) return;
      _seenMessageIds.add(messageId);

      final formattedTime = DateFormatter.formatDateTime();

      final newMessage = ChatMessage(
        id: messageId,
        text: text,
        isMe: true,
        time: formattedTime,
        isRead: false,
      );

      final updatedMessages = List<ChatMessage>.from(currentState.messages)
        ..add(newMessage);

      emit(currentState.copyWith(messages: updatedMessages));

      // 2. إرسال عبر السوكت
      if (_roomId != null && _roomId!.isNotEmpty) {
        _socketService.sendMessage(
          roomId: _roomId!,
          messageId: messageId,
          text: text,
          senderPhone: _myPhone ?? 'User',
        );
        _socketService.emitTyping(roomId: _roomId!, isTyping: false);

        // 3. إرسال فوري إلى الـ REST API الحقيقي للسيرفر
        await _chatApiService.sendMessage(chatId: _roomId!, text: text);

        // 4. مزامنة فورية للرسائل من السيرفر
        _syncRemoteMessages();
      }
    }
  }

  // -----------------------------------------------------------------
  // Receive Message with Rock-solid Deduplication
  // -----------------------------------------------------------------
  void _onReceiveMessage(
    ReceiveMessage event,
    Emitter<ChatState> emit,
  ) {
    if (state is LoadedStateChat) {
      final currentState = state as LoadedStateChat;

      // أ) التحقق مما إذا كان معرّف الرسالة موجوداً بالفعل في القائمة أو تم معالجته
      if (_seenMessageIds.contains(event.message.id) ||
          currentState.messages.any((m) => m.id == event.message.id)) {
        return;
      }

      final updatedMessages = List<ChatMessage>.from(currentState.messages);

      // ب) إذا كانت الرسالة مرسلة مني (أُرسلت محلياً بمُعرف مؤقت msg_ ونفس النص):
      // نقوم بتحديث الرسالة المؤقتة بمعرف السيرفر الحقيقي وتوقيته دون تكرارها نهائياً!
      if (event.message.isMe) {
        final pendingIndex = updatedMessages.indexWhere(
          (m) =>
              m.isMe &&
              m.id.startsWith('msg_') &&
              m.text.trim() == event.message.text.trim(),
        );

        if (pendingIndex != -1) {
          _seenMessageIds.add(event.message.id);
          updatedMessages[pendingIndex] = event.message;
          emit(currentState.copyWith(
            messages: updatedMessages,
            isOtherTyping: false,
          ));
          return;
        }
      }

      // ج) فحص إضافي: منع تكرار أي رسالة لها نفس النص تماماً إذا كانت مكررة
      final isExactDuplicate = updatedMessages.any(
        (m) =>
            m.isMe == event.message.isMe &&
            m.text.trim() == event.message.text.trim() &&
            (m.id == event.message.id ||
                (m.id.startsWith('msg_') && event.message.isMe)),
      );

      if (isExactDuplicate) {
        return;
      }

      _seenMessageIds.add(event.message.id);
      updatedMessages.add(event.message);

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
    if (_roomId != null && _roomId!.isNotEmpty) {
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
      final connState = event.hasInternet
          ? SocketConnectionState.connected
          : SocketConnectionState.disconnected;

      emit(currentState.copyWith(
        hasInternet: event.hasInternet,
        connectionState: connState,
      ));

      if (event.hasInternet) {
        debugPrint('[ChatBloc] Internet restored! Reconnecting socket & syncing real server messages.');
        final token = await CacheHelper.getToken();
        _socketService.initSocket(token: token);
        if (_roomId != null && _roomId!.isNotEmpty) {
          _socketService.joinRoom(_roomId!, userId: _myPhone);
          _syncRemoteMessages();
        }
      } else {
        debugPrint('[ChatBloc] Internet lost!');
      }
    }
  }

  // -----------------------------------------------------------------
  // Sync Real Messages from Server API
  // -----------------------------------------------------------------
  Future<void> _syncRemoteMessages() async {
    if (_roomId == null || _roomId!.isEmpty) return;
    try {
      final remoteMessages = await _chatApiService.getMessages(_roomId!);
      for (final m in remoteMessages) {
        final id = m['id']?.toString() ?? '';
        if (id.isNotEmpty && !_seenMessageIds.contains(id)) {
          final text = m['text']?.toString() ?? m['message']?.toString() ?? '';
          final sender = m['sender']?.toString() ?? '';
          final senderPhone = m['sender_phone']?.toString() ??
              m['senderPhone']?.toString() ??
              '';

          final isMe = sender == 'user' ||
              sender == 'client' ||
              (senderPhone.isNotEmpty && senderPhone == _myPhone);

          final formattedTime = DateFormatter.formatDateTime(
            time: m['time'],
            createdAt: m['created_at'],
            date: m['date'],
          );

          add(ChatEvent.receiveMessage(
            message: ChatMessage(
              id: id,
              text: text,
              isMe: isMe,
              time: formattedTime,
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
    _serverSyncTimer?.cancel();
    if (_roomId != null && _roomId!.isNotEmpty) {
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
    _serverSyncTimer?.cancel();
    if (_roomId != null && _roomId!.isNotEmpty) {
      _socketService.leaveRoom(_roomId!);
    }
    _cancelSubscriptions();
    _networkSubscription?.cancel();
    _networkInfo.stopMonitoring();
    _socketService.dispose();
    return super.close();
  }
}
