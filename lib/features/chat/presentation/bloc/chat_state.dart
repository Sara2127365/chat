import 'package:chat/features/chat/data/models/chat_message.dart';
import 'package:chat/features/chat/data/services/socket_service.dart';

sealed class ChatState {
  const ChatState();

  const factory ChatState.initial() = InitialStateChat;
  const factory ChatState.loading() = LoadingStateChat;
  const factory ChatState.loaded({
    required List<ChatMessage> messages,
    bool isOtherTyping,
    SocketConnectionState connectionState,
    bool hasInternet,
    String? roomId,
  }) = LoadedStateChat;
  const factory ChatState.failure({
    required String message,
  }) = FailedStateChat;
}

class InitialStateChat extends ChatState {
  const InitialStateChat();
}

class LoadingStateChat extends ChatState {
  const LoadingStateChat();
}

class LoadedStateChat extends ChatState {
  final List<ChatMessage> messages;
  final bool isOtherTyping;
  final SocketConnectionState connectionState;
  final bool hasInternet;
  final String? roomId;

  const LoadedStateChat({
    required this.messages,
    this.isOtherTyping = false,
    this.connectionState = SocketConnectionState.disconnected,
    this.hasInternet = true,
    this.roomId,
  });

  bool get isConnected =>
      hasInternet && connectionState == SocketConnectionState.connected;

  LoadedStateChat copyWith({
    List<ChatMessage>? messages,
    bool? isOtherTyping,
    SocketConnectionState? connectionState,
    bool? hasInternet,
    String? roomId,
  }) {
    return LoadedStateChat(
      messages: messages ?? this.messages,
      isOtherTyping: isOtherTyping ?? this.isOtherTyping,
      connectionState: connectionState ?? this.connectionState,
      hasInternet: hasInternet ?? this.hasInternet,
      roomId: roomId ?? this.roomId,
    );
  }
}

class FailedStateChat extends ChatState {
  final String message;

  const FailedStateChat({
    required this.message,
  });
}
