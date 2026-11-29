import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/style/color_manager.dart';
import 'data/models/chat_message.dart';
import 'presentation/ui/widgets/message_bubble.dart';
import 'presentation/ui/widgets/typing_indicator.dart';

class ChatScreen extends StatefulWidget {
  final String peerName;
  final String peerPhone;

  const ChatScreen({
    super.key,
    this.peerName = 'أحمد محمد',
    this.peerPhone = '+20 1012345678',
  });

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  final TextEditingController _messageController = TextEditingController();
  final ScrollController _scrollController = ScrollController();

  // حالة الاتصال والـ Typing
  bool _isOnline = true;
  bool _isOtherTyping = false;

  // قائمة الرسائل الوهمية (Dummy Data)
  late List<ChatMessage> _messages;

  @override
  void initState() {
    super.initState();
    _messages = [
      const ChatMessage(
        id: '1',
        text: 'السلام عليكم ورحمة الله، أهلاً بك في تطبيق الشات!',
        isMe: false,
        time: '10:30 ص',
        isRead: true,
      ),
      const ChatMessage(
        id: '2',
        text: 'وعليكم السلام! الحمد لله كل شيء تمام، شغالين على الـ UI حالياً.',
        isMe: true,
        time: '10:31 ص',
        isRead: true,
      ),
      const ChatMessage(
        id: '3',
        text: 'ممتاز جداً! جاهز نربط الـ Socket فور انتهاء التصميم 🚀',
        isMe: false,
        time: '10:32 ص',
        isRead: true,
      ),
    ];
  }

  @override
  void dispose() {
    _messageController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOut,
        );
      }
    });
  }

  void _sendMessage() {
    final text = _messageController.text.trim();
    if (text.isEmpty) return;

    final now = DateTime.now();
    final timeFormatted =
        '${now.hour > 12 ? now.hour - 12 : now.hour}:${now.minute.toString().padLeft(2, '0')} ${now.hour >= 12 ? 'م' : 'ص'}';

    setState(() {
      _messages.add(
        ChatMessage(
          id: DateTime.now().millisecondsSinceEpoch.toString(),
          text: text,
          isMe: true,
          time: timeFormatted,
          isRead: false,
        ),
      );
      _messageController.clear();
    });

    _scrollToBottom();

    // محاكاة استجابة الطرف الآخر تلقائياً مع الـ Typing Indicator
    _simulatePeerResponse();
  }

  void _simulatePeerResponse() {
    Future.delayed(const Duration(milliseconds: 800), () {
      if (!mounted) return;
      setState(() {
        _isOtherTyping = true;
      });
      _scrollToBottom();

      Future.delayed(const Duration(seconds: 2), () {
        if (!mounted) return;
        final now = DateTime.now();
        final timeFormatted =
            '${now.hour > 12 ? now.hour - 12 : now.hour}:${now.minute.toString().padLeft(2, '0')} ${now.hour >= 12 ? 'م' : 'ص'}';

        setState(() {
          _isOtherTyping = false;
          _messages.add(
            ChatMessage(
              id: DateTime.now().millisecondsSinceEpoch.toString(),
              text: 'وصلتني رسالتك: "تم الاستلام بنجاح 👍"',
              isMe: false,
              time: timeFormatted,
            ),
          );
        });
        _scrollToBottom();
      });
    });
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: const Color(0xFFF1F5F9),
        appBar: _buildAppBar(),
        body: Column(
          children: [
            // قائمة الرسائل
            Expanded(
              child: ListView.builder(
                controller: _scrollController,
                padding: const EdgeInsets.symmetric(vertical: 12),
                itemCount: _messages.length,
                itemBuilder: (context, index) {
                  return MessageBubble(message: _messages[index]);
                },
              ),
            ),

            // مؤشر الكتابة (Typing Indicator)
            if (_isOtherTyping) TypingIndicator(userName: widget.peerName),

            // شريط إدخال الرسالة (Message Input Bar)
            _buildInputBar(),
          ],
        ),
      ),
    );
  }

  // --- AppBar ---
  PreferredSizeWidget _buildAppBar() {
    return AppBar(
      elevation: 0.5,
      backgroundColor: Colors.white,
      foregroundColor: ColorManager.textDark,
      titleSpacing: 0,
      title: Row(
        children: [
          // صورة المستخدم مع حالة الاتصال (Online Badge)
          Stack(
            children: [
              CircleAvatar(
                radius: 20,
                backgroundColor: ColorManager.primaryColor.withValues(
                  alpha: 0.15,
                ),
                child: Text(
                  widget.peerName.isNotEmpty ? widget.peerName[0] : 'U',
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    color: ColorManager.primaryColor,
                    fontSize: 17,
                  ),
                ),
              ),
              if (_isOnline)
                Positioned(
                  bottom: 0,
                  right: 0,
                  child: Container(
                    width: 12,
                    height: 12,
                    decoration: BoxDecoration(
                      color: ColorManager.success,
                      shape: BoxShape.circle,
                      border: Border.all(color: Colors.white, width: 2),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(width: 12),

          // الاسم وحالة الاتصال
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  widget.peerName,
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                    color: ColorManager.textDark,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 2),
                Text(
                  _isOtherTyping
                      ? 'يكتب الآن...'
                      : (_isOnline ? 'متصل الآن' : 'آخر ظهور مؤخراً'),
                  style: TextStyle(
                    fontSize: 12,
                    color: _isOtherTyping
                        ? ColorManager.primaryColor
                        : (_isOnline
                              ? ColorManager.success
                              : ColorManager.textMuted),
                    fontWeight: _isOtherTyping
                        ? FontWeight.bold
                        : FontWeight.normal,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
      actions: [
        // زر تجربة تشغيل/إيقاف مؤشر الكتابة يدوياً
        IconButton(
          tooltip: 'تبديل مؤشر الكتابة (اختبار)',
          icon: Icon(
            _isOtherTyping ? Icons.more_horiz : Icons.edit_note_rounded,
            color: ColorManager.primaryColor,
          ),
          onPressed: () {
            setState(() {
              _isOtherTyping = !_isOtherTyping;
            });
            if (_isOtherTyping) _scrollToBottom();
          },
        ),
        IconButton(
          icon: const Icon(Icons.more_vert_rounded),
          onPressed: () {
            setState(() {
              _isOnline = !_isOnline;
            });
          },
        ),
      ],
    );
  }

  // --- شريط الإدخال والزر ---
  Widget _buildInputBar() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: Colors.white,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.05),
            offset: const Offset(0, -1),
            blurRadius: 6,
          ),
        ],
      ),
      child: SafeArea(
        child: Row(
          children: [
            // زر المرفقات / الإيموجي
            IconButton(
              icon: const Icon(
                Icons.emoji_emotions_outlined,
                color: ColorManager.textMuted,
              ),
              onPressed: () {},
            ),

            // حقل كتابة الرسالة (TextField)
            Expanded(
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 14),
                decoration: BoxDecoration(
                  color: const Color(0xFFF1F5F9),
                  borderRadius: BorderRadius.circular(24),
                ),
                child: TextField(
                  controller: _messageController,
                  textInputAction: TextInputAction.send,
                  onSubmitted: (_) => _sendMessage(),
                  maxLines: null,
                  decoration: const InputDecoration(
                    hintText: 'اكتب رسالتك هنا...',
                    hintStyle: TextStyle(
                      color: ColorManager.textHint,
                      fontSize: 14,
                    ),
                    border: InputBorder.none,
                    contentPadding: EdgeInsets.symmetric(vertical: 10),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),

            // زر الإرسال (Send Button)
            Container(
              decoration: const BoxDecoration(
                color: ColorManager.primaryColor,
                shape: BoxShape.circle,
              ),
              child: IconButton(
                icon: const Icon(
                  Icons.send_rounded,
                  color: Colors.white,
                  size: 20,
                ),
                onPressed: _sendMessage,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
