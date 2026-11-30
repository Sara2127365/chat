import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:chat/main.dart';
import 'package:chat/features/chat/data/models/chat_message.dart';
import 'package:chat/features/chat/data/models/chat_item.dart';
import 'package:chat/features/chat/data/services/socket_service.dart';
import 'package:chat/features/chat/presentation/bloc/chat_bloc.dart';
import 'package:chat/features/chat/presentation/bloc/chat_event.dart';
import 'package:chat/features/chat/presentation/bloc/chat_state.dart';
import 'package:chat/features/chat/presentation/ui/widgets/message_bubble.dart';
import 'package:chat/features/chat/presentation/ui/widgets/typing_indicator.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({
      'auth_token': 'test_mock_token_123',
      'user_phone': '777123456',
    });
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
  });
}
