import 'dart:async';
import 'package:flutter/material.dart';
import 'package:chat/core/di/service_locator.dart';
import 'package:chat/core/network/network_info.dart';
import 'package:chat/core/style/color_manager.dart';
import 'package:chat/core/utils/date_formatter.dart';
import 'package:chat/features/auth/data/services/auth_service.dart';
import 'package:chat/features/auth/presentation/ui/screens/login/login_screen.dart';
import 'package:chat/features/chat/data/models/chat_item.dart';
import 'package:chat/features/chat/data/services/chat_api_service.dart';
import 'chat_screen.dart';

class ChatsListScreen extends StatefulWidget {
  const ChatsListScreen({super.key});

  @override
  State<ChatsListScreen> createState() => _ChatsListScreenState();
}

class _ChatsListScreenState extends State<ChatsListScreen> {
  final TextEditingController _searchController = TextEditingController();
  final ChatApiService _chatApiService = sl<ChatApiService>();
  final NetworkInfo _networkInfo = sl<NetworkInfo>();

  StreamSubscription<bool>? _networkSubscription;
  bool _hasInternet = true;

  List<ChatItem> _allChats = [];
  List<ChatItem> _filteredChats = [];
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _hasInternet = _networkInfo.hasConnection;
    _networkSubscription =
        _networkInfo.onConnectivityChanged.listen((hasInternet) {
      if (!mounted) return;
      final wasOffline = !_hasInternet;
      setState(() => _hasInternet = hasInternet);
      if (hasInternet && wasOffline) {
        _fetchRealChats();
      }
    });
    _networkInfo.startMonitoring();
    _fetchRealChats();
    _searchController.addListener(_filterChats);
  }

  Future<void> _fetchRealChats() async {
    setState(() => _isLoading = true);

    try {
      final data = await _chatApiService.getChatsList();
      List<ChatItem> loaded = [];

      for (final item in data) {
        final id = item['id']?.toString() ?? '';
        if (id.isEmpty || loaded.any((c) => c.id == id)) continue;
        final name = item['name']?.toString() ??
            item['tag']?.toString() ??
            item['category']?.toString() ??
            'محادثة رفيق';
        final lastMsg = item['last_message']?.toString() ?? '';
        final time = DateFormatter.formatDateTime(
          time: item['time'],
          createdAt: item['updated_at'],
        );
        final unread = (item['unread_count'] as num?)?.toInt() ?? 0;
        final socketChannel = item['socket_channel']?.toString();
        final channel = item['channel']?.toString();

        loaded.add(ChatItem(
          id: id,
          name: name,
          lastMessage: lastMsg,
          time: time,
          unreadCount: unread,
          isOnline: true,
          socketChannel: socketChannel,
          channel: channel,
        ));
      }

      // إن لم تكن هناك محادثات، نفتح محادثة الدعم الفني تلقائياً على السيرفر
      if (loaded.isEmpty) {
        final createdChatId = await _chatApiService.openChat(channel: 'support');
        if (createdChatId != null) {
          final refreshedData = await _chatApiService.getChatsList();
          for (final item in refreshedData) {
            loaded.add(ChatItem(
              id: item['id']?.toString() ?? createdChatId,
              name: item['name']?.toString() ?? 'خدمة عملاء رفيق',
              lastMessage: item['last_message']?.toString() ?? '',
              time: item['time']?.toString() ?? '',
              unreadCount: 0,
              isOnline: true,
              socketChannel: item['socket_channel']?.toString(),
            ));
          }
        }
      }

      if (mounted) {
        setState(() {
          _allChats = loaded;
          _filteredChats = loaded;
          _isLoading = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  void _filterChats() {
    final query = _searchController.text.trim().toLowerCase();
    setState(() {
      if (query.isEmpty) {
        _filteredChats = _allChats;
      } else {
        _filteredChats = _allChats
            .where(
              (chat) =>
                  chat.name.toLowerCase().contains(query) ||
                  chat.lastMessage.toLowerCase().contains(query),
            )
            .toList();
      }
    });
  }

  @override
  void dispose() {
    _networkSubscription?.cancel();
    _networkInfo.stopMonitoring();
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _openNewSupportChat() async {
    final chatId = await _chatApiService.openChat(channel: 'support');
    if (!mounted) return;
    if (chatId != null) {
      await Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => ChatScreen(
            chatId: chatId,
            peerName: 'خدمة العملاء',
          ),
        ),
      );
      if (mounted) {
        _networkInfo.startMonitoring();
        _fetchRealChats();
      }
    }
  }

  void _openAiChat() {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => const ChatScreen(
          peerName: 'رفيق AI (المساعد الذكي)',
          isAiChat: true,
        ),
      ),
    ).then((_) {
      if (mounted) {
        _networkInfo.startMonitoring();
      }
    });
  }

  void _onChatTapped(ChatItem chat) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => ChatScreen(
          chatId: chat.id,
          peerName: chat.name,
          peerPhone: chat.phone,
          socketChannel: chat.socketChannel,
        ),
      ),
    ).then((_) {
      if (mounted) {
        _networkInfo.startMonitoring();
        _fetchRealChats();
      }
    }); // إعادة التحديث والمراقبة بعد العودة
  }

  void _onLogout() {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('تسجيل الخروج'),
        content: const Text('هل أنت متأكد من رغبتك في تسجيل الخروج؟'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('إلغاء'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: ColorManager.error,
              foregroundColor: Colors.white,
            ),
            onPressed: () async {
              Navigator.pop(context);
              await sl<AuthService>().logout();
              if (context.mounted) {
                Navigator.pushReplacement(
                  context,
                  MaterialPageRoute(builder: (_) => const LoginScreen()),
                );
              }
            },
            child: const Text('تسجيل خروج'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: ColorManager.backgroundColor,
        appBar: AppBar(
          elevation: 0,
          backgroundColor: Colors.white,
          title: const Text(
            'المحادثات',
            style: TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.bold,
              color: ColorManager.textDark,
            ),
          ),
          actions: [
            IconButton(
              icon: const Icon(Icons.refresh_rounded),
              tooltip: 'تحديث المحادثات',
              onPressed: _fetchRealChats,
            ),
            IconButton(
              icon: const Icon(Icons.logout_rounded, color: ColorManager.error),
              tooltip: 'تسجيل الخروج',
              onPressed: _onLogout,
            ),
          ],
        ),
        body: Column(
          children: [
            if (!_hasInternet)
              Container(
                width: double.infinity,
                color: Colors.red.shade800,
                padding:
                    const EdgeInsets.symmetric(vertical: 6, horizontal: 16),
                child: const Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(Icons.wifi_off_rounded, color: Colors.white, size: 15),
                    SizedBox(width: 8),
                    Text(
                      'لا يوجد اتصال بالإنترنت على الجهاز',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 12.5,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
                ),
              ),
            // شريط البحث
            Container(
              color: Colors.white,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              child: Container(
                decoration: BoxDecoration(
                  color: const Color(0xFFF1F5F9),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: TextField(
                  controller: _searchController,
                  decoration: const InputDecoration(
                    hintText: 'البحث في المحادثات...',
                    hintStyle: TextStyle(
                      color: ColorManager.textHint,
                      fontSize: 14,
                    ),
                    prefixIcon: Icon(
                      Icons.search_rounded,
                      color: ColorManager.textMuted,
                    ),
                    border: InputBorder.none,
                    contentPadding: EdgeInsets.symmetric(vertical: 12),
                  ),
                ),
              ),
            ),

            const SizedBox(height: 6),

            // بطاقة محادثة المساعد الذكي (رد فوري من السيرفر)
            InkWell(
              onTap: _openAiChat,
              child: Container(
                color: Colors.white,
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                child: Row(
                  children: [
                    Stack(
                      children: [
                        CircleAvatar(
                          radius: 26,
                          backgroundColor:
                              ColorManager.primaryColor.withValues(alpha: 0.15),
                          child: const Icon(
                            Icons.smart_toy_rounded,
                            color: ColorManager.primaryColor,
                            size: 26,
                          ),
                        ),
                        Positioned(
                          bottom: 0,
                          right: 0,
                          child: Container(
                            width: 14,
                            height: 14,
                            decoration: BoxDecoration(
                              color: _hasInternet
                                  ? ColorManager.success
                                  : ColorManager.error,
                              shape: BoxShape.circle,
                              border:
                                  Border.all(color: Colors.white, width: 2.5),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(width: 14),
                    const Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'رفيق AI (المساعد الذكي)',
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.bold,
                              color: ColorManager.textDark,
                            ),
                          ),
                          SizedBox(height: 4),
                          Text(
                            'رد فوري من السيرفر على رسائلك',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 13,
                              color: ColorManager.primaryColor,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const Icon(
                      Icons.chevron_right_rounded,
                      color: ColorManager.textMuted,
                    ),
                  ],
                ),
              ),
            ),
            const Divider(height: 1, color: Color(0xFFE2E8F0)),

            // قائمة المحادثات الحقيقية من السيرفر
            Expanded(
              child: _isLoading
                  ? const Center(
                      child: CircularProgressIndicator(
                        valueColor: AlwaysStoppedAnimation<Color>(
                          ColorManager.primaryColor,
                        ),
                      ),
                    )
                  : RefreshIndicator(
                      onRefresh: _fetchRealChats,
                      child: _filteredChats.isEmpty
                          ? ListView(
                              children: const [
                                SizedBox(height: 120),
                                Center(
                                  child: Text(
                                    'لا توجد محادثات حالياً',
                                    style: TextStyle(
                                      color: ColorManager.textMuted,
                                      fontSize: 15,
                                    ),
                                  ),
                                ),
                              ],
                            )
                          : ListView.separated(
                              itemCount: _filteredChats.length,
                              separatorBuilder: (context, index) =>
                                  const Divider(
                                height: 1,
                                indent: 80,
                                color: Color(0xFFF1F5F9),
                              ),
                              itemBuilder: (context, index) {
                                final chat = _filteredChats[index];
                                return _buildChatTile(chat);
                              },
                            ),
                    ),
            ),
          ],
        ),
        floatingActionButton: FloatingActionButton(
          backgroundColor: ColorManager.primaryColor,
          foregroundColor: Colors.white,
          onPressed: _openNewSupportChat,
          child: const Icon(Icons.add_comment_rounded),
        ),
      ),
    );
  }

  Widget _buildChatTile(ChatItem chat) {
    return InkWell(
      onTap: () => _onChatTapped(chat),
      child: Container(
        color: Colors.white,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Row(
          children: [
            // صورة البروفايل + حالة الاتصال
            Stack(
              children: [
                CircleAvatar(
                  radius: 26,
                  backgroundColor:
                      ColorManager.primaryColor.withValues(alpha: 0.12),
                  child: Text(
                    chat.name.isNotEmpty ? chat.name[0] : 'R',
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                      color: ColorManager.primaryColor,
                    ),
                  ),
                ),
                Positioned(
                  bottom: 0,
                  right: 0,
                  child: Container(
                    width: 14,
                    height: 14,
                    decoration: BoxDecoration(
                      color: _hasInternet
                          ? ColorManager.success
                          : ColorManager.error,
                      shape: BoxShape.circle,
                      border: Border.all(color: Colors.white, width: 2.5),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(width: 14),

            // اسم المحادثة وآخر رسالة
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    chat.name,
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                      color: ColorManager.textDark,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    chat.lastMessage.isNotEmpty
                        ? chat.lastMessage
                        : 'انقر لبدء المحادثة',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13.5,
                      color: chat.unreadCount > 0
                          ? ColorManager.textDark
                          : ColorManager.textMuted,
                      fontWeight: chat.unreadCount > 0
                          ? FontWeight.w600
                          : FontWeight.normal,
                    ),
                  ),
                ],
              ),
            ),

            const SizedBox(width: 8),

            // التوقيت وعدد الرسائل غير المقروءة
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  chat.time,
                  style: TextStyle(
                    fontSize: 12,
                    color: chat.unreadCount > 0
                        ? ColorManager.primaryColor
                        : ColorManager.textMuted,
                    fontWeight: chat.unreadCount > 0
                        ? FontWeight.bold
                        : FontWeight.normal,
                  ),
                ),
                const SizedBox(height: 6),
                if (chat.unreadCount > 0)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 7,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: ColorManager.primaryColor,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      '${chat.unreadCount}',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  )
                else
                  const SizedBox(height: 18),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
