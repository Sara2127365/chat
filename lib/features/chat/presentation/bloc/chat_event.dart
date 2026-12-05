import 'package:chat/features/chat/data/models/chat_message.dart';
import 'package:chat/features/chat/data/services/socket_service.dart';

sealed class ChatEvent {
  const ChatEvent();

  const factory ChatEvent.initChat({
    required String roomId,
    required String peerPhone,
    String? myPhone,
    String? socketChannel,
    bool isAiChat,
  }) = InitChat;

  const factory ChatEvent.sendMessage({
    required String text,
  }) = SendMessage;

  const factory ChatEvent.receiveMessage({
    required ChatMessage message,
  }) = ReceiveMessage;

  const factory ChatEvent.sendTyping({
    required bool isTyping,
  }) = SendTyping;

  const factory ChatEvent.typingReceived({
    required bool isTyping,
  }) = TypingReceived;

  const factory ChatEvent.connectionStateChanged({
    required SocketConnectionState connectionState,
  }) = ConnectionStateChanged;

  const factory ChatEvent.internetStatusChanged({
    required bool hasInternet,
  }) = InternetStatusChanged;

  const factory ChatEvent.clearAiHistory() = ClearAiHistory;

  const factory ChatEvent.serverErrorReceived({
    required String message,
  }) = ServerErrorReceived;

  const factory ChatEvent.disposeChat() = DisposeChat;
}

class InitChat extends ChatEvent {
  final String roomId;
  final String peerPhone;
  final String? myPhone;
  final String? socketChannel;
  final bool isAiChat;

  const InitChat({
    required this.roomId,
    required this.peerPhone,
    this.myPhone,
    this.socketChannel,
    this.isAiChat = false,
  });
}

class SendMessage extends ChatEvent {
  final String text;

  const SendMessage({
    required this.text,
  });
}

class ReceiveMessage extends ChatEvent {
  final ChatMessage message;

  const ReceiveMessage({
    required this.message,
  });
}

class SendTyping extends ChatEvent {
  final bool isTyping;

  const SendTyping({
    required this.isTyping,
  });
}

class TypingReceived extends ChatEvent {
  final bool isTyping;

  const TypingReceived({
    required this.isTyping,
  });
}

class ConnectionStateChanged extends ChatEvent {
  final SocketConnectionState connectionState;

  const ConnectionStateChanged({
    required this.connectionState,
  });
}

class InternetStatusChanged extends ChatEvent {
  final bool hasInternet;

  const InternetStatusChanged({
    required this.hasInternet,
  });
}

class ClearAiHistory extends ChatEvent {
  const ClearAiHistory();
}

class ServerErrorReceived extends ChatEvent {
  final String message;

  const ServerErrorReceived({required this.message});
}

class DisposeChat extends ChatEvent {
  const DisposeChat();
}
