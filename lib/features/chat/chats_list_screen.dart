import 'package:flutter/material.dart';

import '../auth/presentation/ui/screens/login/login_screen.dart';
import '../../core/style/color_manager.dart';
import 'chat_screen.dart';
import 'data/models/chat_item.dart';

class ChatsListScreen extends StatefulWidget {
  const ChatsListScreen({super.key});

  @override
  State<ChatsListScreen> createState() => _ChatsListScreenState();
}

class _ChatsListScreenState extends State<ChatsListScreen> {
  final TextEditingController _searchController = TextEditingController();

  // بيانات المحادثات الوهمية (Dummy Chats List)
  final List<ChatItem> _allChats = const [
    ChatItem(
      id: '1',
      name: 'أحمد محمد',
      phone: '+20 1012345678',
      lastMessage: 'ممتاز جداً! جاهز نربط الـ Socket فور انتهاء التصميم 🚀',
      time: '10:32 ص',
      unreadCount: 2,
      isOnline: true,
    ),
    ChatItem(
      id: '2',
      name: 'سارة خالد',
      phone: '+20 1123456789',
      lastMessage: 'تمام، هبعتلك ملفات الـ API حالاً.',
      time: '09:15 ص',
      unreadCount: 0,
      isOnline: true,
    ),
    ChatItem(
      id: '3',
      name: 'محمود حسن',
      phone: '+20 1234567890',
      lastMessage: 'شكراً جزيلاً، تم حل المشكلة 👍',
      time: 'أمس',
      unreadCount: 1,
      isOnline: false,
    ),
    ChatItem(
      id: '4',
      name: 'مريم علي',
      phone: '+20 1098765432',
      lastMessage: 'هل الاجتماع ما زال في موعده؟',
      time: 'أمس',
      unreadCount: 0,
      isOnline: false,
    ),
    ChatItem(
      id: '5',
      name: 'عمر طارق',
      phone: '+20 1156789012',
      lastMessage: 'تم إرسال التحديث الجديد للتطبيق.',
      time: 'الأربعاء',
      unreadCount: 0,
      isOnline: true,
    ),
  ];

  late List<ChatItem> _filteredChats;

  @override
  void initState() {
    super.initState();
    _filteredChats = _allChats;
    _searchController.addListener(_filterChats);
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
                  chat.lastMessage.toLowerCase().contains(query) ||
                  chat.phone.contains(query),
            )
            .toList();
      }
    });
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _onChatTapped(ChatItem chat) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) =>
            ChatScreen(peerName: chat.name, peerPhone: chat.phone),
      ),
    );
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
            onPressed: () {
              Navigator.pop(context);
              Navigator.pushReplacement(
                context,
                MaterialPageRoute(builder: (_) => const LoginScreen()),
              );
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
              icon: const Icon(Icons.logout_rounded, color: ColorManager.error),
              tooltip: 'تسجيل الخروج',
              onPressed: _onLogout,
            ),
          ],
        ),
        body: Column(
          children: [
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
                    hintText: 'البحث عن محادثة أو رقم...',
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

            // قائمة المحادثات
            Expanded(
              child: _filteredChats.isEmpty
                  ? const Center(
                      child: Text(
                        'لا توجد محادثات تطابق بحثك',
                        style: TextStyle(
                          color: ColorManager.textMuted,
                          fontSize: 15,
                        ),
                      ),
                    )
                  : ListView.separated(
                      itemCount: _filteredChats.length,
                      separatorBuilder: (context, index) => const Divider(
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
          ],
        ),
        floatingActionButton: FloatingActionButton(
          backgroundColor: ColorManager.primaryColor,
          foregroundColor: Colors.white,
          elevation: 3,
          onPressed: () {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text('بدء محادثة جديدة...'),
                behavior: SnackBarBehavior.floating,
              ),
            );
          },
          child: const Icon(Icons.chat_bubble_outline_rounded),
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
                  backgroundColor: ColorManager.primaryColor.withValues(
                    alpha: 0.12,
                  ),
                  child: Text(
                    chat.name.isNotEmpty ? chat.name[0] : 'U',
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                      color: ColorManager.primaryColor,
                    ),
                  ),
                ),
                if (chat.isOnline)
                  Positioned(
                    bottom: 0,
                    right: 0,
                    child: Container(
                      width: 14,
                      height: 14,
                      decoration: BoxDecoration(
                        color: ColorManager.success,
                        shape: BoxShape.circle,
                        border: Border.all(color: Colors.white, width: 2.5),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(width: 14),

            // اسم الشخص وآخر رسالة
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
                    chat.lastMessage,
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
