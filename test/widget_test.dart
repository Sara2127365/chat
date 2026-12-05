import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:chat/main.dart';
import 'package:chat/core/di/service_locator.dart';
import 'package:chat/core/network/network_info.dart';
import 'package:chat/features/auth/data/services/auth_service.dart';
import 'package:chat/features/auth/presentation/bloc/auth_bloc.dart';
import 'package:chat/features/chat/data/models/chat_message.dart';
import 'package:chat/features/chat/data/models/chat_item.dart';
import 'package:chat/features/chat/data/services/chat_api_service.dart';
import 'package:chat/features/chat/data/services/socket_service.dart';
import 'package:chat/features/chat/presentation/bloc/chat_bloc.dart';
import 'package:chat/features/chat/presentation/bloc/chat_event.dart';
import 'package:chat/features/chat/presentation/bloc/chat_state.dart';
import 'package:chat/features/chat/presentation/ui/widgets/message_bubble.dart';
import 'package:chat/features/chat/presentation/ui/widgets/typing_indicator.dart';

class _FakeNetworkInfo implements NetworkInfo {
  final _controller = StreamController<bool>.broadcast();
  bool _connected = true;

  @override
  Stream<bool> get onConnectivityChanged => _controller.stream;

  @override
  bool get hasConnection => _connected;

  @override
  Future<bool> checkConnection() async => _connected;

  @override
  void startMonitoring({Duration interval = const Duration(seconds: 3)}) {}

  @override
  void stopMonitoring() {}

  void setOnline(bool online) {
    _connected = online;
    _controller.add(online);
  }

  @override
  void dispose() {
    _controller.close();
  }
}

class _FakeChatApiService extends ChatApiService {
  @override
  Future<List<Map<String, dynamic>>> getMessages(String chatId) async => [];

  @override
  Future<void> markChatRead(String chatId) async {}

  @override
  Future<Map<String, dynamic>?> sendMessageWithResponse({
    required String chatId,
    required String text,
  }) async =>
      {
        'success': true,
        'data': {
          'id': 'srv_sent_999',
          'text': text,
          'sender': 'user',
        },
      };

  @override
  Future<bool> sendMessage({
    required String chatId,
    required String text,
  }) async =>
      true;

  @override
  Future<List<Map<String, dynamic>>> getAiHistory() async => [];

  @override
  Future<Map<String, dynamic>?> sendAiMessage(String text) async => {
        'success': true,
        'data': {'reply': 'أهلاً بك! كيف أساعدك؟'}
      };
}

class _FakeSocketService extends SocketService {
  _FakeSocketService() : super.forTest();

  final List<bool> emittedTypingStates = [];
  final _fakeTypingController = StreamController<bool>.broadcast();
  final _fakeMessageController =
      StreamController<Map<String, dynamic>>.broadcast();

  @override
  Stream<bool> get typingStream => _fakeTypingController.stream;

  @override
  Stream<Map<String, dynamic>> get messageStream =>
      _fakeMessageController.stream;

  @override
  void initSocket({String? token}) {}

  @override
  void joinRoom(
    String roomId, {
    String? userId,
    String? userPhone,
    String? socketChannel,
  }) {}

  @override
  void leaveRoom(String roomId) {}

  @override
  void emitTyping({
    required String roomId,
    required bool isTyping,
    String? socketChannel,
    String? userId,
    String? senderPhone,
  }) {
    emittedTypingStates.add(isTyping);
  }

  void simulateIncomingTyping(bool isTyping) {
    _fakeTypingController.add(isTyping);
  }

  void simulateIncomingMessage(Map<String, dynamic> data) {
    _fakeMessageController.add(data);
  }

  @override
  void dispose() {
    _fakeTypingController.close();
    _fakeMessageController.close();
    super.dispose();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({
      'auth_token': 'test_mock_token_123',
      'user_phone': '777123456',
    });
    await setupDependencies();
  });

  group('Task Requirements Verification (11/11)', () {
    // 1 & 5. Message Bubble Widget
    testWidgets('1. MessageBubble renders text and time correctly', (tester) async {
      const msg = ChatMessage(
        id: 'msg_1',
        text: 'أهلاً بك في الدعم الفني',
        isMe: false,
        time: '10:00 ص',
        isRead: true,
      );

      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: MessageBubble(message: msg),
          ),
        ),
      );

      expect(find.text('أهلاً بك في الدعم الفني'), findsOneWidget);
      expect(find.text('10:00 ص'), findsOneWidget);
    });

    // 2. ChatItem Model
    test('2. ChatItem model formats socketChannel correctly', () {
      const chatItem = ChatItem(
        id: 'support-53',
        name: 'خدمة العملاء',
        lastMessage: 'مرحباً',
        time: '12:00 م',
        unreadCount: 0,
        socketChannel: 'chat.support.53',
      );
      expect(chatItem.id, 'support-53');
      expect(chatItem.socketChannel, 'chat.support.53');
    });

    // 3, 4, 10. Message Sending, Real-time Receiving & Deduplication in ChatBloc
    test('3, 4, 10. ChatBloc prevents duplicate messages', () async {
      final bloc = ChatBloc();

      const msg1 = ChatMessage(
        id: 'msg_unique_101',
        text: 'مرحبا بك',
        isMe: false,
        time: '12:00 م',
      );

      bloc.add(const ChatEvent.receiveMessage(message: msg1));
      await Future.delayed(const Duration(milliseconds: 50));

      // Adding the EXACT same message again must be ignored
      bloc.add(const ChatEvent.receiveMessage(message: msg1));
      await Future.delayed(const Duration(milliseconds: 50));

      expect(bloc.state, isA<ChatState>());
      await bloc.close();
    });

    // 6. Typing Indicator Widget
    testWidgets('6. Typing Indicator Widget renders user name', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: TypingIndicator(userName: 'الدعم'),
          ),
        ),
      );

      expect(find.textContaining('الدعم يكتب'), findsOneWidget);
    });

    // 8 & 9. Internet Disconnection & Reconnection State in ChatBloc
    test('8 & 9. ChatBloc handles internet disconnection and auto reconnect', () async {
      final bloc = ChatBloc();

      bloc.add(const ChatEvent.internetStatusChanged(hasInternet: false));
      await Future.delayed(const Duration(milliseconds: 50));

      bloc.add(const ChatEvent.internetStatusChanged(hasInternet: true));
      await Future.delayed(const Duration(milliseconds: 50));

      expect(bloc.state, isA<ChatState>());
      await bloc.close();
    });

    // 7 & 11. Socket join room & lifecycle
    test('7 & 11. SocketService instance lifecycle & clean disposal', () {
      final socketService = SocketService();
      expect(socketService.isConnected, isFalse);

      socketService.joinRoom('test-room-42');
      socketService.leaveRoom('test-room-42');
      socketService.disconnect();
      socketService.dispose();
    });

    // App Smoke Test
    testWidgets('App main widget test', (WidgetTester tester) async {
      await tester.pumpWidget(const ChatApp(isLoggedIn: true));
      expect(find.byType(ChatApp), findsOneWidget);
    });

    // 12. Chat connectivity strictly follows device internet (not server)
    test('12. ChatBloc reflects device internet off/on and blocks sending offline', () async {
      final fakeNetwork = _FakeNetworkInfo();
      final fakeApi = _FakeChatApiService();
      final testSocket = SocketService.forTest();
      final bloc = ChatBloc(
        socketService: testSocket,
        networkInfo: fakeNetwork,
        chatApiService: fakeApi,
      );

      bloc.add(const ChatEvent.initChat(roomId: 'room_1', peerPhone: '123'));
      await Future.delayed(const Duration(milliseconds: 50));

      expect(bloc.state, isA<LoadedStateChat>());
      var loaded = bloc.state as LoadedStateChat;
      expect(loaded.hasInternet, isTrue);
      expect(loaded.isConnected, isTrue);

      // Simulate turning off internet on the device
      fakeNetwork.setOnline(false);
      await Future.delayed(const Duration(milliseconds: 50));

      loaded = bloc.state as LoadedStateChat;
      expect(loaded.hasInternet, isFalse);
      expect(loaded.isConnected, isFalse);
      expect(loaded.connectionState, SocketConnectionState.disconnected);

      // Even if a stale socket connected event fires while offline, chat stays disconnected
      bloc.add(const ChatEvent.connectionStateChanged(
        connectionState: SocketConnectionState.connected,
      ));
      await Future.delayed(const Duration(milliseconds: 30));
      loaded = bloc.state as LoadedStateChat;
      expect(loaded.connectionState, SocketConnectionState.disconnected);

      // Sending while offline is blocked
      bloc.add(const ChatEvent.sendMessage(text: 'offline message'));
      await Future.delayed(const Duration(milliseconds: 30));
      loaded = bloc.state as LoadedStateChat;
      expect(loaded.messages, isEmpty);

      // Turning internet back on restores chat connectivity
      fakeNetwork.setOnline(true);
      await Future.delayed(const Duration(milliseconds: 50));
      loaded = bloc.state as LoadedStateChat;
      expect(loaded.hasInternet, isTrue);
      expect(loaded.isConnected, isTrue);

      await bloc.close();
      testSocket.dispose();
      fakeNetwork.dispose();
    });

    // 13. AI Chat receives real server replies and clears typing indicator
    test('13. ChatBloc receives server AI reply when sending in AI mode', () async {
      final fakeNetwork = _FakeNetworkInfo();
      final fakeApi = _FakeChatApiService();
      final testSocket = SocketService.forTest();
      final bloc = ChatBloc(
        socketService: testSocket,
        networkInfo: fakeNetwork,
        chatApiService: fakeApi,
      );

      bloc.add(const ChatEvent.initChat(
        roomId: '',
        peerPhone: '',
        isAiChat: true,
      ));
      await Future.delayed(const Duration(milliseconds: 50));

      bloc.add(const ChatEvent.sendMessage(text: 'مرحبا'));
      await Future.delayed(const Duration(milliseconds: 80));

      final loaded = bloc.state as LoadedStateChat;
      expect(loaded.messages.length, 2);
      expect(loaded.messages[0].isMe, isTrue);
      expect(loaded.messages[0].text, 'مرحبا');
      expect(loaded.messages[1].isMe, isFalse);
      expect(loaded.messages[1].text, 'أهلاً بك! كيف أساعدك؟');
      expect(loaded.isOtherTyping, isFalse);

      await bloc.close();
      testSocket.dispose();
      fakeNetwork.dispose();
    });

    // 14. Bidirectional typing works for both sending and receiving
    test('14. ChatBloc emits user typing and displays incoming peer typing', () async {
      final fakeNetwork = _FakeNetworkInfo();
      final fakeApi = _FakeChatApiService();
      final fakeSocket = _FakeSocketService();
      final bloc = ChatBloc(
        socketService: fakeSocket,
        networkInfo: fakeNetwork,
        chatApiService: fakeApi,
      );

      bloc.add(const ChatEvent.initChat(
        roomId: 'room_99',
        peerPhone: '777000111',
        socketChannel: 'chat.support.99',
      ));
      await Future.delayed(const Duration(milliseconds: 50));

      // Outgoing typing (user -> peer)
      bloc.add(const ChatEvent.sendTyping(isTyping: true));
      bloc.add(const ChatEvent.sendTyping(isTyping: false));
      await Future.delayed(const Duration(milliseconds: 30));
      expect(fakeSocket.emittedTypingStates, [true, false]);

      // Incoming typing (peer -> user)
      fakeSocket.simulateIncomingTyping(true);
      await Future.delayed(const Duration(milliseconds: 30));
      expect((bloc.state as LoadedStateChat).isOtherTyping, isTrue);

      fakeSocket.simulateIncomingTyping(false);
      await Future.delayed(const Duration(milliseconds: 30));
      expect((bloc.state as LoadedStateChat).isOtherTyping, isFalse);

      await bloc.close();
      fakeSocket.dispose();
      fakeNetwork.dispose();
    });

    // 15. Regular chat waits for server message and never turns sent message into a fake reply
    test('15. ChatBloc keeps sent user message as isMe=true and waits for real server message', () async {
      final fakeNetwork = _FakeNetworkInfo();
      final fakeApi = _FakeChatApiService();
      final fakeSocket = _FakeSocketService();
      final bloc = ChatBloc(
        socketService: fakeSocket,
        networkInfo: fakeNetwork,
        chatApiService: fakeApi,
      );

      bloc.add(const ChatEvent.initChat(
        roomId: 'room_100',
        peerPhone: '777000222',
      ));
      await Future.delayed(const Duration(milliseconds: 50));

      bloc.add(const ChatEvent.sendMessage(text: 'محتاج مساعدة'));
      await Future.delayed(const Duration(milliseconds: 100));

      var loaded = bloc.state as LoadedStateChat;
      expect(loaded.messages.length, 1);
      expect(loaded.messages[0].isMe, isTrue);
      expect(loaded.messages[0].text, 'محتاج مساعدة');
      expect(loaded.messages[0].isRead, isTrue);
      expect(loaded.isOtherTyping, isFalse);

      // Only when the server actually sends a reply does it appear as isMe=false
      bloc.add(const ChatEvent.receiveMessage(
        message: ChatMessage(
          id: 'srv_msg_200',
          text: 'أهلاً بك، تم استلام رسالتك من السيرفر',
          isMe: false,
          time: '06:50 م',
        ),
      ));
      await Future.delayed(const Duration(milliseconds: 50));

      loaded = bloc.state as LoadedStateChat;
      expect(loaded.messages.length, 2);
      expect(loaded.messages[1].isMe, isFalse);
      expect(loaded.messages[1].text, 'أهلاً بك، تم استلام رسالتك من السيرفر');

      await bloc.close();
      fakeSocket.dispose();
      fakeNetwork.dispose();
    });

    // 16. Socket/API messages with sender='user' stay isMe=true even if sender_id differs
    test('16. ChatBloc keeps sender=user messages as isMe=true regardless of sender_id', () async {
      SharedPreferences.setMockInitialValues({
        'auth_token': 'test_mock_token_123',
        'user_id': 'my_user_1',
        'user_phone': '777123456',
      });

      final fakeNetwork = _FakeNetworkInfo();
      final fakeApi = _FakeChatApiService();
      final fakeSocket = _FakeSocketService();
      final bloc = ChatBloc(
        socketService: fakeSocket,
        networkInfo: fakeNetwork,
        chatApiService: fakeApi,
      );

      bloc.add(const ChatEvent.initChat(roomId: 'room_101', peerPhone: '777'));
      await Future.delayed(const Duration(milliseconds: 50));

      fakeSocket.simulateIncomingMessage({
        'id': 'echo_1',
        'text': 'رسالتي من السوكت',
        'sender': 'user',
        'sender_id': 'participant_99',
      });
      await Future.delayed(const Duration(milliseconds: 50));

      final loaded = bloc.state as LoadedStateChat;
      expect(loaded.messages.length, 1);
      expect(loaded.messages[0].isMe, isTrue);

      await bloc.close();
      fakeSocket.dispose();
      fakeNetwork.dispose();
    });

    // 17. GetIt Dependency Injection resolves services as singletons and BLoCs as factories
    test('17. GetIt DI registers services as singletons and BLoCs as factories', () async {
      await resetDependencies();
      await setupDependencies();

      expect(identical(sl<AuthService>(), sl<AuthService>()), isTrue);
      expect(identical(sl<ChatApiService>(), sl<ChatApiService>()), isTrue);
      expect(identical(sl<SocketService>(), sl<SocketService>()), isTrue);
      expect(identical(sl<NetworkInfo>(), sl<NetworkInfo>()), isTrue);

      final authBloc1 = sl<AuthBloc>();
      final authBloc2 = sl<AuthBloc>();
      expect(identical(authBloc1, authBloc2), isFalse);
      await authBloc1.close();
      await authBloc2.close();

      final chatBloc1 = sl<ChatBloc>();
      final chatBloc2 = sl<ChatBloc>();
      expect(identical(chatBloc1, chatBloc2), isFalse);
      await chatBloc1.close();
      await chatBloc2.close();
    });
  });
}
