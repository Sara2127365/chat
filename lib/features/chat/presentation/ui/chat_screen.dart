import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:chat/core/di/service_locator.dart';
import 'package:chat/core/network/network_info.dart';
import 'package:chat/core/style/color_manager.dart';
import 'package:chat/features/chat/data/models/chat_message.dart';
import '../bloc/chat_bloc.dart';
import '../bloc/chat_event.dart';
import '../bloc/chat_state.dart';
import 'widgets/message_bubble.dart';
import 'widgets/typing_indicator.dart';

class ChatScreen extends StatefulWidget {
  final String? chatId;
  final String peerName;
  final String peerPhone;
  final String? myPhone;
  final String? socketChannel;
  final bool isAiChat;

  const ChatScreen({
    super.key,
    this.chatId,
    this.peerName = 'خدمة العملاء',
    this.peerPhone = '',
    this.myPhone,
    this.socketChannel,
    this.isAiChat = false,
  });

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  final TextEditingController _messageController = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  late final ChatBloc _chatBloc;
  Timer? _typingDebounceTimer;
  Timer? _typingHeartbeatTimer;
  bool _isCurrentlyTyping = false;
  int _lastShownErrorVersion = 0;

  @override
  void initState() {
    super.initState();
    final activeChatId = widget.chatId ?? '';
    _chatBloc = sl<ChatBloc>()
      ..add(ChatEvent.initChat(
        roomId: activeChatId,
        peerPhone: widget.peerPhone,
        myPhone: widget.myPhone,
        socketChannel: widget.socketChannel,
        isAiChat: widget.isAiChat,
      ));
    _messageController.addListener(_handleTyping);
  }

  void _stopTypingIndicator() {
    _typingDebounceTimer?.cancel();
    _typingDebounceTimer = null;
    _typingHeartbeatTimer?.cancel();
    _typingHeartbeatTimer = null;
    if (_isCurrentlyTyping) {
      _isCurrentlyTyping = false;
      _chatBloc.add(const ChatEvent.sendTyping(isTyping: false));
    }
  }

  void _handleTyping() {
    if (widget.isAiChat) return;

    final hasText = _messageController.text.trim().isNotEmpty;
    _typingDebounceTimer?.cancel();

    if (hasText) {
      if (!_isCurrentlyTyping) {
        _isCurrentlyTyping = true;
        _chatBloc.add(const ChatEvent.sendTyping(isTyping: true));
        _typingHeartbeatTimer?.cancel();
        _typingHeartbeatTimer = Timer.periodic(
          const Duration(seconds: 3),
          (_) {
            if (mounted && _isCurrentlyTyping) {
              _chatBloc.add(const ChatEvent.sendTyping(isTyping: true));
            }
          },
        );
      }

      _typingDebounceTimer = Timer(const Duration(milliseconds: 1500), () {
        if (mounted) {
          _stopTypingIndicator();
        }
      });
    } else {
      _stopTypingIndicator();
    }
  }

  @override
  void dispose() {
    _stopTypingIndicator();
    _messageController.removeListener(_handleTyping);
    _messageController.dispose();
    _scrollController.dispose();
    _chatBloc.close();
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

    final currentState = _chatBloc.state;
    if (currentState is LoadedStateChat && !currentState.hasInternet) {
      ScaffoldMessenger.of(context).hideCurrentSnackBar();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('لا يوجد اتصال بالإنترنت على الجهاز'),
          backgroundColor: ColorManager.error,
          behavior: SnackBarBehavior.floating,
          duration: Duration(seconds: 2),
        ),
      );
      return;
    }

    _stopTypingIndicator();
    _chatBloc.add(ChatEvent.sendMessage(text: text));
    _messageController.clear();
  }

  @override
  Widget build(BuildContext context) {
    return BlocProvider.value(
      value: _chatBloc,
      child: BlocConsumer<ChatBloc, ChatState>(
        listener: (context, state) {
          if (state is LoadedStateChat) {
            _scrollToBottom();
            if (state.errorMessage != null &&
                state.errorVersion != _lastShownErrorVersion) {
              _lastShownErrorVersion = state.errorVersion;
              ScaffoldMessenger.of(context).hideCurrentSnackBar();
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text(state.errorMessage!),
                  backgroundColor: ColorManager.error,
                  behavior: SnackBarBehavior.floating,
                  duration: const Duration(seconds: 3),
                ),
              );
            }
          } else if (state is FailedStateChat) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(state.message),
                backgroundColor: ColorManager.error,
                behavior: SnackBarBehavior.floating,
              ),
            );
          }
        },
        builder: (context, state) {
          final isOtherTyping =
              state is LoadedStateChat ? state.isOtherTyping : false;
          final hasInternet = state is LoadedStateChat
              ? state.hasInternet
              : sl<NetworkInfo>().hasConnection;
          final messages = state is LoadedStateChat
              ? state.messages
              : <ChatMessage>[];

          return Directionality(
            textDirection: TextDirection.rtl,
            child: Scaffold(
              backgroundColor: const Color(0xFFF1F5F9),
              appBar: _buildAppBar(
                context,
                hasInternet: hasInternet,
                isOtherTyping: isOtherTyping,
              ),
              body: state is LoadingStateChat
                  ? const Center(
                      child: CircularProgressIndicator(
                        valueColor: AlwaysStoppedAnimation<Color>(
                          ColorManager.primaryColor,
                        ),
                      ),
                    )
                  : Column(
                      children: [
                        // تنبيه حالة الإنترنت على الجهاز
                        _buildConnectionNotice(hasInternet: hasInternet),

                        // Phase 1 & 3: قائمة الرسائل الحقيقية من السيرفر
                        Expanded(
                          child: messages.isEmpty
                              ? const Center(
                                  child: Text(
                                    'لا توجد رسائل سابقة، اكتب رسالتك للبدء',
                                    style: TextStyle(
                                      color: ColorManager.textMuted,
                                      fontSize: 14,
                                    ),
                                  ),
                                )
                              : ListView.builder(
                                  controller: _scrollController,
                                  padding: const EdgeInsets.symmetric(vertical: 12),
                                  itemCount: messages.length,
                                  itemBuilder: (context, index) {
                                    return MessageBubble(message: messages[index]);
                                  },
                                ),
                        ),

                        // Phase 4: مؤشر كتابة الطرف الآخر الحقيقي
                        if (isOtherTyping)
                          TypingIndicator(userName: widget.peerName),

                        // شريط كتابة وإرسال الرسائل
                        _buildInputBar(hasInternet: hasInternet),
                      ],
                    ),
            ),
          );
        },
      ),
    );
  }

  // --- تنبيه حالة الإنترنت والاتصال ---
  Widget _buildConnectionNotice({required bool hasInternet}) {
    if (!hasInternet) {
      return Container(
        width: double.infinity,
        color: Colors.red.shade800,
        padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 16),
        child: const Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.wifi_off_rounded, color: Colors.white, size: 15),
            SizedBox(width: 8),
            Text(
              'لا يوجد اتصال بالإنترنت (في انتظار الشبكة...)',
              style: TextStyle(
                color: Colors.white,
                fontSize: 12.5,
                fontWeight: FontWeight.bold,
              ),
            ),
          ],
        ),
      );
    }

    return const SizedBox.shrink();
  }

  // --- AppBar ---
  PreferredSizeWidget _buildAppBar(
    BuildContext context, {
    required bool hasInternet,
    required bool isOtherTyping,
  }) {
    Color statusColor;
    String statusText;

    if (!hasInternet) {
      statusColor = ColorManager.error;
      statusText = 'لا يوجد إنترنت';
    } else if (isOtherTyping) {
      statusColor = ColorManager.primaryColor;
      statusText = 'يكتب الآن...';
    } else {
      statusColor = ColorManager.success;
      statusText = 'متصل';
    }

    return AppBar(
      elevation: 0.5,
      backgroundColor: Colors.white,
      foregroundColor: ColorManager.textDark,
      titleSpacing: 0,
      title: Row(
        children: [
          // صورة المستخدم مع شارة حالة الاتصال المرتبطة بإنترنت الجهاز
          Stack(
            children: [
              CircleAvatar(
                radius: 20,
                backgroundColor:
                    ColorManager.primaryColor.withValues(alpha: 0.15),
                child: Text(
                  widget.peerName.isNotEmpty ? widget.peerName[0] : 'R',
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    color: ColorManager.primaryColor,
                    fontSize: 17,
                  ),
                ),
              ),
              Positioned(
                bottom: 0,
                right: 0,
                child: Container(
                  width: 12,
                  height: 12,
                  decoration: BoxDecoration(
                    color: hasInternet
                        ? ColorManager.success
                        : ColorManager.error,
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
                  statusText,
                  style: TextStyle(
                    fontSize: 12,
                    color: statusColor,
                    fontWeight:
                        isOtherTyping ? FontWeight.bold : FontWeight.normal,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
      actions: [
        // مؤشر حالة إنترنت الجهاز الفعلية (يعيد فحص شبكة الجهاز عند الضغط)
        IconButton(
          tooltip: hasInternet ? 'الجهاز متصل بالإنترنت' : 'لا يوجد إنترنت على الجهاز',
          icon: Icon(
            hasInternet ? Icons.wifi_rounded : Icons.wifi_off_rounded,
            color: hasInternet ? ColorManager.success : ColorManager.error,
          ),
          onPressed: () async {
            final isNowOnline = await sl<NetworkInfo>().checkConnection();
            if (!context.mounted) return;
            ScaffoldMessenger.of(context).hideCurrentSnackBar();
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(
                  isNowOnline
                      ? 'الجهاز متصل بالإنترنت 🟢'
                      : 'لا يوجد اتصال بالإنترنت على الجهاز 🔴',
                ),
                backgroundColor:
                    isNowOnline ? ColorManager.success : ColorManager.error,
                duration: const Duration(seconds: 2),
                behavior: SnackBarBehavior.floating,
              ),
            );
          },
        ),
        if (widget.isAiChat)
          IconButton(
            tooltip: 'مسح المحادثة',
            icon: const Icon(
              Icons.delete_outline_rounded,
              color: ColorManager.textMuted,
            ),
            onPressed: () {
              _chatBloc.add(const ChatEvent.clearAiHistory());
            },
          ),
        IconButton(
          tooltip: 'تحديث المحادثة',
          icon: const Icon(
            Icons.refresh_rounded,
            color: ColorManager.primaryColor,
          ),
          onPressed: () {
            _chatBloc.add(
              ChatEvent.initChat(
                roomId: widget.chatId ?? '',
                peerPhone: widget.peerPhone,
                myPhone: widget.myPhone,
                socketChannel: widget.socketChannel,
                isAiChat: widget.isAiChat,
              ),
            );
          },
        ),
      ],
    );
  }

  // --- شريط الإدخال والزر ---
  Widget _buildInputBar({required bool hasInternet}) {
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
                  decoration: InputDecoration(
                    hintText: hasInternet
                        ? 'اكتب رسالتك هنا...'
                        : 'لا يوجد اتصال بالإنترنت...',
                    hintStyle: const TextStyle(
                      color: ColorManager.textHint,
                      fontSize: 14,
                    ),
                    border: InputBorder.none,
                    contentPadding: const EdgeInsets.symmetric(vertical: 10),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),

            // زر الإرسال (Send Button)
            Container(
              decoration: BoxDecoration(
                color: hasInternet
                    ? ColorManager.primaryColor
                    : ColorManager.textMuted,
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
