class SocketConstants {
  // Socket Server Events
  static const String eventConnect = 'connect';
  static const String eventDisconnect = 'disconnect';
  static const String eventConnectError = 'connect_error';
  static const String eventError = 'error';

  // Room & Messaging Events
  static const String eventJoinRoom = 'join_room';
  static const String eventLeaveRoom = 'leave_room';
  static const String eventSendMessage = 'send_message';
  static const String eventReceiveMessage = 'receive_message';

  // Typing Events
  static const String eventTyping = 'typing';
  static const String eventStopTyping = 'stop_typing';
}
