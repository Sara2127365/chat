class ChatItem {
  final String id;
  final String name;
  final String phone;
  final String lastMessage;
  final String time;
  final int unreadCount;
  final bool isOnline;
  final String? socketChannel;
  final String? channel;

  const ChatItem({
    required this.id,
    required this.name,
    this.phone = '',
    required this.lastMessage,
    required this.time,
    this.unreadCount = 0,
    this.isOnline = true,
    this.socketChannel,
    this.channel,
  });
}
