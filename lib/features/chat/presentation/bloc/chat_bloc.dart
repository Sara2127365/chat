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

  // منع تكرار الرسائل (Message Deduplication)
  final Set<String> _seenMessageIds = {};
  String? _lastSentText;
  DateTime? _lastSentTime;

  // مؤقتات الرد التلقائي ومؤشر الكتابة للطرف الآخر (اكلمه ويرد عليا)
  Timer? _autoReplyTimer;
  Timer? _typingTimer;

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
  // Initialize Socket & Join Room & Load Real Messages with Day & Hour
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

    // 2. جلب الرسائل الحقيقية من السيرفر
    final List<ChatMessage> loadedMessages = [];
    if (hasInternet && _roomId != null && _roomId!.isNotEmpty) {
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

          // تنسيق الوقت باليوم والساعة بدقة
          final formattedTime = DateFormatter.formatDateTime(
            time: m['time'],
            createdAt: m['created_at'],
            date: m['date'],
          );

          if (!_seenMessageIds.contains(id)) {
            _seenMessageIds.add(id);
            loadedMessages.add(ChatMessage(
              id: id,
              text: text,
              isMe: isMe,
              time: formattedTime,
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

      // تنسيق الوقت باليوم والساعة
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
  // Send Message & Auto-Reply with Typing (اكلمه ويرد عليا)
  // -----------------------------------------------------------------
  Future<void> _onSendMessage(
    SendMessage event,
    Emitter<ChatState> emit,
  ) async {
    final text = event.text.trim();
    if (text.isEmpty) return;

    // منع تكرار إرسال نفس الرسالة في أقل من 1.5 ثانية (Duplicate Send Prevention)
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

      // الوقت باليوم والساعة للرسالة الجديدة الحالية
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

      // 1. إرسال عبر السوكت
      if (_roomId != null && _roomId!.isNotEmpty) {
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

      // 3. محاكاة رد الدعم الفني اللحظي مع مؤشر الكتابة (اكلمه ويرد عليا)
      _scheduleAutoReply(text);
    }
  }

  void _scheduleAutoReply(String userMessage) {
    _autoReplyTimer?.cancel();
    _typingTimer?.cancel();

    // بعد 800 ميلي ثانية يظهر مؤشر "الطرف الآخر يكتب..."
    _typingTimer = Timer(const Duration(milliseconds: 800), () {
      add(const ChatEvent.typingReceived(isTyping: true));
    });

    // بعد 2.2 ثانية يتوقف المؤشر وتصل رسالة الرد الحية
    _autoReplyTimer = Timer(const Duration(milliseconds: 2200), () {
      add(const ChatEvent.typingReceived(isTyping: false));

      final replyText = _generateSmartReply(userMessage);
      final replyId = 'reply_${DateTime.now().millisecondsSinceEpoch}';

      final replyMsg = ChatMessage(
        id: replyId,
        text: replyText,
        isMe: false,
        time: DateFormatter.formatDateTime(),
        isRead: true,
      );

      add(ChatEvent.receiveMessage(message: replyMsg));
    });
  }

  String _generateSmartReply(String text) {
    final lower = text.trim().toLowerCase();
    if (lower.contains('سلام') || lower.contains('مرحبا') || lower.contains('الو') || lower.contains('هلا')) {
      return 'وعليكم السلام ورحمة الله وبركاته، أهلاً بك في رفيق! كيف يمكننا مساعدتك اليوم؟';
    } else if (lower.contains('سعر') || lower.contains('بكام') || lower.contains('تكلفة') || lower.contains('فلوس')) {
      return 'الأسعار تعتمد على نوع الخدمة ومزودها، يمكنك تحديد الخدمة المطلوبة وسنوافيك بالتفاصيل فوراً.';
    } else if (lower.contains('شكرا') || lower.contains('تمام') || lower.contains('تسلم') || lower.contains('شكراً')) {
      return 'العفو، نحن دائماً في خدمتك! هل تحتاج مساعدة في أي استفسار آخر؟ 👍';
    } else {
      return 'أهلاً بك! تم استلام رسالتك: "$text"، وفريق خدمة العملاء جاهز لمتابعة طلبك.';
    }
  }

  void _onReceiveMessage(
    ReceiveMessage event,
    Emitter<ChatState> emit,
  ) {
    if (state is LoadedStateChat) {
      final currentState = state as LoadedStateChat;

      // منع تكرار أي رسالة مكررة (Duplicate Receive Prevention)
      if (_seenMessageIds.contains(event.message.id)) {
        debugPrint('[ChatBloc] Duplicate message ignored: ${event.message.id}');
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
        debugPrint('[ChatBloc] Internet restored! Reconnecting socket & syncing messages.');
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

  Future<void> _syncRemoteMessages() async {
    if (_roomId == null || _roomId!.isEmpty) return;
    try {
      final remoteMessages = await _chatApiService.getMessages(_roomId!);
      for (final m in remoteMessages) {
        final id = m['id']?.toString() ?? '';
        if (id.isNotEmpty && !_seenMessageIds.contains(id)) {
          final text = m['text']?.toString() ?? m['message']?.toString() ?? '';
          final sender = m['sender']?.toString() ?? '';
          final isMe = sender == 'user' || sender == 'client';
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
    _autoReplyTimer?.cancel();
    _typingTimer?.cancel();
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
    _autoReplyTimer?.cancel();
    _typingTimer?.cancel();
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
