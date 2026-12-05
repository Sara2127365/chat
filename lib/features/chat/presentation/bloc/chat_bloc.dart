import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:chat/core/di/service_locator.dart';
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
  Timer? _otherTypingTimeoutTimer;

  // منع تكرار الرسائل (Message Deduplication)
  final Set<String> _seenMessageIds = {};
  String? _lastSentText;
  DateTime? _lastSentTime;

  String? _roomId;
  String? _socketChannel;
  String? _myUserId;
  String? _myPhone;
  bool _isAiChat = false;

  ChatBloc({
    SocketService? socketService,
    ChatApiService? chatApiService,
    NetworkInfo? networkInfo,
  })  : _socketService = socketService ??
            (sl.isRegistered<SocketService>()
                ? sl<SocketService>()
                : SocketService()),
        _chatApiService = chatApiService ??
            (sl.isRegistered<ChatApiService>()
                ? sl<ChatApiService>()
                : ChatApiService()),
        _networkInfo = networkInfo ??
            (sl.isRegistered<NetworkInfo>() ? sl<NetworkInfo>() : NetworkInfo()),
        super(const ChatState.initial()) {
    on<InitChat>(_onInitChat);
    on<SendMessage>(_onSendMessage);
    on<ReceiveMessage>(_onReceiveMessage);
    on<SendTyping>(_onSendTyping);
    on<TypingReceived>(_onTypingReceived);
    on<ConnectionStateChanged>(_onConnectionStateChanged);
    on<InternetStatusChanged>(_onInternetStatusChanged);
    on<ClearAiHistory>(_onClearAiHistory);
    on<ServerErrorReceived>(_onServerErrorReceived);
    on<DisposeChat>(_onDisposeChat);
  }

  /// استخراج كائن ChatMessage موحّد وتحديد المرسل بدقة
  ChatMessage? _parseRemoteMessage(Map<String, dynamic> m) {
    final text = m['text']?.toString() ??
        m['message']?.toString() ??
        m['content']?.toString() ??
        m['body']?.toString() ??
        '';
    if (text.trim().isEmpty) return null;

    final id = m['id']?.toString() ??
        m['message_id']?.toString() ??
        'srv_${text.hashCode}_${m['created_at'] ?? m['createdAt'] ?? DateTime.now().millisecondsSinceEpoch}';

    final sender = (m['sender'] ?? m['sender_type'] ?? m['role'] ?? '')
        .toString()
        .toLowerCase();
    final senderId = (m['sender_id'] ?? m['senderId'] ?? m['user_id'] ?? m['userId'])
        ?.toString();
    final senderPhone =
        m['sender_phone']?.toString() ?? m['senderPhone']?.toString() ?? '';

    final explicitIsMe = m['is_me'] ?? m['isMe'] ?? m['from_me'];
    bool isMe;
    if (explicitIsMe is bool) {
      isMe = explicitIsMe;
    } else if (sender == 'assistant' ||
        sender == 'ai' ||
        sender == 'bot' ||
        sender == 'admin' ||
        sender == 'support' ||
        sender == 'provider' ||
        sender == 'server' ||
        sender == 'system') {
      isMe = false;
    } else if (sender == 'user' || sender == 'client' || sender == 'customer') {
      isMe = true;
    } else if (senderId != null &&
        senderId.isNotEmpty &&
        _myUserId != null &&
        _myUserId!.isNotEmpty) {
      isMe = senderId == _myUserId;
    } else if (senderPhone.isNotEmpty &&
        _myPhone != null &&
        _myPhone!.isNotEmpty) {
      isMe = senderPhone == _myPhone;
    } else {
      isMe = false;
    }

    final formattedTime = DateFormatter.formatDateTime(
      time: m['time'],
      createdAt: m['created_at'] ?? m['createdAt'],
      date: m['date'],
    );

    return ChatMessage(
      id: id,
      text: text,
      isMe: isMe,
      time: formattedTime,
      isRead: true,
    );
  }

  List<ChatMessage> _parseAiHistoryItem(Map<String, dynamic> item, int index) {
    final results = <ChatMessage>[];
    final createdAt = item['created_at'] ?? item['createdAt'];
    final formattedTime = DateFormatter.formatDateTime(
      time: item['time'],
      createdAt: createdAt,
      date: item['date'],
    );

    // صيغة question/answer أو prompt/reply في السجل
    final question =
        item['question']?.toString() ?? item['prompt']?.toString();
    final answer = item['answer']?.toString() ??
        item['reply']?.toString() ??
        item['response']?.toString();
    if (question != null && question.trim().isNotEmpty) {
      results.add(ChatMessage(
        id: 'ai_q_${item['id'] ?? index}',
        text: question,
        isMe: true,
        time: formattedTime,
      ));
    }
    if (answer != null && answer.trim().isNotEmpty) {
      results.add(ChatMessage(
        id: 'ai_a_${item['id'] ?? index}',
        text: answer,
        isMe: false,
        time: formattedTime,
      ));
    }
    if (results.isNotEmpty) return results;

    final parsed = _parseRemoteMessage(item);
    if (parsed != null) results.add(parsed);
    return results;
  }

  String? _extractExplicitReplyField(Map<String, dynamic> map) {
    final candidate = map['reply'] ??
        map['response'] ??
        map['answer'] ??
        map['ai_reply'] ??
        map['ai_message'] ??
        map['bot_reply'] ??
        map['assistant_message'];
    if (candidate is String && candidate.trim().isNotEmpty) {
      return candidate.trim();
    }
    if (candidate is Map) {
      final nested =
          candidate['text'] ?? candidate['message'] ?? candidate['content'];
      if (nested is String && nested.trim().isNotEmpty) {
        return nested.trim();
      }
    }
    return null;
  }

  String? _extractReplyText(
    Map<String, dynamic>? response, {
    String? sentText,
  }) {
    if (response == null) return null;
    String? result;
    final data = response['data'];
    if (data is String && data.trim().isNotEmpty) {
      result = data.trim();
    } else if (data is Map) {
      final dataMap = Map<String, dynamic>.from(data);
      final explicit = _extractExplicitReplyField(dataMap);
      if (explicit != null) {
        result = explicit;
      } else {
        final dataSender = (dataMap['sender'] ?? dataMap['role'] ?? '')
            .toString()
            .toLowerCase();
        if (dataSender == 'user' || dataSender == 'client') {
          return null;
        }

        final candidate =
            dataMap['content'] ?? dataMap['text'] ?? dataMap['message'];
        if (candidate is String && candidate.trim().isNotEmpty) {
          result = candidate.trim();
        } else if (candidate is Map) {
          final nested = candidate['text'] ??
              candidate['message'] ??
              candidate['content'];
          if (nested is String && nested.trim().isNotEmpty) {
            result = nested.trim();
          }
        }
      }
    }

    if (result == null) {
      final topExplicit = _extractExplicitReplyField(response);
      if (topExplicit != null) {
        result = topExplicit;
      } else {
        final topLevel = response['content'] ?? response['text'];
        if (topLevel is String && topLevel.trim().isNotEmpty) {
          result = topLevel.trim();
        } else if (response['success'] == true &&
            response['message'] is String &&
            (response['message'] as String).trim().isNotEmpty) {
          final msg = (response['message'] as String).trim();
          if (msg.toLowerCase() != 'ok' && msg.toLowerCase() != 'success') {
            result = msg;
          }
        }
      }
    }

    if (result != null &&
        sentText != null &&
        result.trim() == sentText.trim()) {
      return null;
    }
    return result;
  }

  /// استخراج معرف الرسالة المرسلة من استجابة /home/chats/send لتحديث حالتها فقط دون اعتبارها رداً
  void _reconcileSentMessageResponse(
    Map<String, dynamic>? response,
    String sentText,
  ) {
    if (response == null) return;
    final data = response['data'];
    if (data is Map) {
      final dataMap = Map<String, dynamic>.from(data);
      final parsed = _parseRemoteMessage(dataMap);
      if (parsed != null &&
          (parsed.isMe || parsed.text.trim() == sentText.trim())) {
        add(ChatEvent.receiveMessage(
          message: ChatMessage(
            id: parsed.id,
            text: parsed.text,
            isMe: true,
            time: parsed.time,
            isRead: true,
          ),
        ));
      }
    }
  }

  Future<void> _requestServerAiReply(String text) async {
    final aiResponse = await _chatApiService.sendAiMessage(text);
    if (isClosed) return;

    final replyText = _extractReplyText(aiResponse, sentText: text);
    if (replyText != null && replyText.isNotEmpty) {
      add(ChatEvent.receiveMessage(
        message: ChatMessage(
          id: 'ai_reply_${DateTime.now().millisecondsSinceEpoch}',
          text: replyText,
          isMe: false,
          time: DateFormatter.formatDateTime(),
          isRead: true,
        ),
      ));
      return;
    }

    final errorMsg = aiResponse?['message']?.toString();
    add(ChatEvent.serverErrorReceived(
      message: (errorMsg != null && errorMsg.trim().isNotEmpty)
          ? errorMsg
          : 'لم يصل رد من السيرفر، حاول مرة أخرى',
    ));
  }

  // -----------------------------------------------------------------
  // Initialize Socket & Join Room & Load Real Messages from Server
  // -----------------------------------------------------------------
  Future<void> _onInitChat(InitChat event, Emitter<ChatState> emit) async {
    emit(const ChatState.loading());

    _roomId = event.roomId;
    _socketChannel = event.socketChannel;
    _isAiChat = event.isAiChat;
    _myUserId = await CacheHelper.getUserId();
    _myPhone = event.myPhone ?? await CacheHelper.getPhone() ?? 'User';
    _seenMessageIds.clear();

    // 1. مراقبة حالة الإنترنت على الجهاز
    _networkSubscription?.cancel();
    _networkSubscription = _networkInfo.onConnectivityChanged.listen((hasInternet) {
      add(ChatEvent.internetStatusChanged(hasInternet: hasInternet));
    });
    _networkInfo.startMonitoring();

    final hasInternet = await _networkInfo.checkConnection();

    // 2. جلب الرسائل الحقيقية من السيرفر الحي (AI History أو محادثات الدعم)
    final List<ChatMessage> loadedMessages = [];
    if (hasInternet) {
      try {
        if (_isAiChat) {
          final history = await _chatApiService.getAiHistory();
          for (var i = 0; i < history.length; i++) {
            for (final msg in _parseAiHistoryItem(history[i], i)) {
              if (_seenMessageIds.add(msg.id)) {
                loadedMessages.add(msg);
              }
            }
          }
        } else if (_roomId != null && _roomId!.isNotEmpty) {
          final remoteMessages = await _chatApiService.getMessages(_roomId!);
          for (final m in remoteMessages) {
            final parsed = _parseRemoteMessage(m);
            if (parsed != null &&
                !_seenMessageIds.contains(parsed.id) &&
                !loadedMessages.any((msg) => msg.id == parsed.id)) {
              _seenMessageIds.add(parsed.id);
              loadedMessages.add(parsed);
            }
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

    // 3. في وضع محادثات السوكت/الدعم فقط: بدء الاستماع للسوكت والمزامنة عند توفر الإنترنت
    if (!_isAiChat) {
      _listenToSocketEvents();
      if (hasInternet) {
        if (_roomId != null && _roomId!.isNotEmpty) {
          _chatApiService.markChatRead(_roomId!);
        }

        final token = await CacheHelper.getToken();
        _socketService.initSocket(token: token);
        if (_roomId != null && _roomId!.isNotEmpty) {
          _socketService.joinRoom(
            _roomId!,
            userId: _myUserId ?? _myPhone,
            userPhone: _myPhone,
            socketChannel: _socketChannel,
          );
        }

        // تفعيل المزامنة اللحظية الحقيقية مع السيرفر كل 3 ثوانٍ
        _startServerSyncTimer();
      } else {
        _serverSyncTimer?.cancel();
        _serverSyncTimer = null;
        _socketService.disconnect();
      }
    }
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
      final parsed = _parseRemoteMessage(data);
      if (parsed != null) {
        add(ChatEvent.receiveMessage(message: parsed));
      }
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
      if (!currentState.hasInternet) {
        debugPrint('[ChatBloc] Blocked sending message: no device internet.');
        return;
      }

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

      emit(currentState.copyWith(
        messages: updatedMessages,
        isOtherTyping: _isAiChat ? true : currentState.isOtherTyping,
      ));

      if (_isAiChat) {
        await _requestServerAiReply(text);
        return;
      }

      // 2. إرسال عبر السوكت و REST API والانتظار حتى يبعث السيرفر الرد الحقيقي
      if (_roomId != null && _roomId!.isNotEmpty) {
        _socketService.sendMessage(
          roomId: _roomId!,
          messageId: messageId,
          text: text,
          senderPhone: _myPhone ?? 'User',
          userId: _myUserId,
          socketChannel: _socketChannel,
        );
        _socketService.emitTyping(
          roomId: _roomId!,
          isTyping: false,
          socketChannel: _socketChannel,
          userId: _myUserId ?? _myPhone,
          senderPhone: _myPhone,
        );

        // 3. حفظ الرسالة على السيرفر وتحديث معرفها فقط، وانتظار رد السيرفر عبر السوكت أو المزامنة
        final response = await _chatApiService.sendMessageWithResponse(
          chatId: _roomId!,
          text: text,
        );
        _reconcileSentMessageResponse(response, text);

        // 4. مزامنة الرسائل من السيرفر لاستقبال أي رد وارد منه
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
            // الاحتفاظ بحالة مؤشر كتابة الطرف الآخر كما هي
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

      if (!event.message.isMe) {
        _otherTypingTimeoutTimer?.cancel();
        _otherTypingTimeoutTimer = null;
      }

      _seenMessageIds.add(event.message.id);
      updatedMessages.add(event.message);

      emit(currentState.copyWith(
        messages: updatedMessages,
        isOtherTyping: event.message.isMe ? currentState.isOtherTyping : false,
      ));
    }
  }

  void _onSendTyping(
    SendTyping event,
    Emitter<ChatState> emit,
  ) {
    if (!_isAiChat &&
        state is LoadedStateChat &&
        (state as LoadedStateChat).hasInternet &&
        _roomId != null &&
        _roomId!.isNotEmpty) {
      _socketService.emitTyping(
        roomId: _roomId!,
        isTyping: event.isTyping,
        socketChannel: _socketChannel,
        userId: _myUserId ?? _myPhone,
        senderPhone: _myPhone,
      );
    }
  }

  void _onTypingReceived(
    TypingReceived event,
    Emitter<ChatState> emit,
  ) {
    if (state is LoadedStateChat) {
      final currentState = state as LoadedStateChat;
      emit(currentState.copyWith(isOtherTyping: event.isTyping));

      if (event.isTyping) {
        _otherTypingTimeoutTimer?.cancel();
        _otherTypingTimeoutTimer = Timer(const Duration(seconds: 6), () {
          if (!isClosed && state is LoadedStateChat) {
            add(const ChatEvent.typingReceived(isTyping: false));
          }
        });
      } else {
        _otherTypingTimeoutTimer?.cancel();
        _otherTypingTimeoutTimer = null;
      }
    }
  }

  void _onConnectionStateChanged(
    ConnectionStateChanged event,
    Emitter<ChatState> emit,
  ) {
    if (state is LoadedStateChat) {
      final currentState = state as LoadedStateChat;
      if (!currentState.hasInternet &&
          event.connectionState != SocketConnectionState.disconnected) {
        return;
      }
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

      if (event.hasInternet) {
        emit(currentState.copyWith(
          hasInternet: true,
          connectionState: connState,
        ));
        debugPrint('[ChatBloc] Device internet restored! Reconnecting socket & syncing messages.');
        if (!_isAiChat) {
          final token = await CacheHelper.getToken();
          _socketService.initSocket(token: token);
          if (_roomId != null && _roomId!.isNotEmpty) {
            _socketService.joinRoom(
              _roomId!,
              userId: _myUserId ?? _myPhone,
              userPhone: _myPhone,
              socketChannel: _socketChannel,
            );
            _chatApiService.markChatRead(_roomId!);
            _syncRemoteMessages();
          }
          _startServerSyncTimer();
        }
      } else {
        debugPrint('[ChatBloc] Device internet lost! Disconnecting chat immediately.');
        _otherTypingTimeoutTimer?.cancel();
        _otherTypingTimeoutTimer = null;
        _serverSyncTimer?.cancel();
        _serverSyncTimer = null;
        _socketService.disconnect();
        emit(currentState.copyWith(
          hasInternet: false,
          connectionState: connState,
          isOtherTyping: false,
        ));
      }
    }
  }

  Future<void> _onClearAiHistory(
    ClearAiHistory event,
    Emitter<ChatState> emit,
  ) async {
    if (_isAiChat && state is LoadedStateChat) {
      final cleared = await _chatApiService.clearAiHistory();
      if (cleared) {
        _seenMessageIds.clear();
        emit((state as LoadedStateChat).copyWith(
          messages: const [],
          isOtherTyping: false,
        ));
      }
    }
  }

  // -----------------------------------------------------------------
  // Sync Real Messages from Server API
  // -----------------------------------------------------------------
  Future<void> _syncRemoteMessages() async {
    if (_isAiChat || _roomId == null || _roomId!.isEmpty) return;
    try {
      final remoteMessages = await _chatApiService.getMessages(_roomId!);
      for (final m in remoteMessages) {
        final parsed = _parseRemoteMessage(m);
        if (parsed != null && !_seenMessageIds.contains(parsed.id)) {
          add(ChatEvent.receiveMessage(message: parsed));
        }
      }
    } catch (_) {}
  }

  void _onServerErrorReceived(
    ServerErrorReceived event,
    Emitter<ChatState> emit,
  ) {
    if (state is LoadedStateChat) {
      final currentState = state as LoadedStateChat;
      emit(currentState.copyWith(
        isOtherTyping: false,
        errorMessage: event.message,
        errorVersion: currentState.errorVersion + 1,
      ));
    }
  }

  void _onDisposeChat(
    DisposeChat event,
    Emitter<ChatState> emit,
  ) {
    _otherTypingTimeoutTimer?.cancel();
    _otherTypingTimeoutTimer = null;
    _serverSyncTimer?.cancel();
    _serverSyncTimer = null;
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
    _otherTypingTimeoutTimer?.cancel();
    _otherTypingTimeoutTimer = null;
    _serverSyncTimer?.cancel();
    _serverSyncTimer = null;
    if (_roomId != null && _roomId!.isNotEmpty) {
      _socketService.leaveRoom(_roomId!);
    }
    _cancelSubscriptions();
    _networkSubscription?.cancel();
    _networkInfo.stopMonitoring();
    _socketService.disconnect();
    return super.close();
  }
}
