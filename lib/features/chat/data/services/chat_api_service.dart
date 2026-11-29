import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:chat/core/network/api_constants.dart';
import 'package:chat/core/storage/cache_helper.dart';

class ChatApiService {
  final http.Client _client;

  ChatApiService({http.Client? client}) : _client = client ?? http.Client();

  Future<Map<String, String>> _getHeaders({bool isJson = true}) async {
    final token = await CacheHelper.getToken();
    return {
      'Accept': 'application/json',
      if (isJson) 'Content-Type': 'application/json',
      if (token != null && token.isNotEmpty) 'Authorization': 'Bearer $token',
    };
  }

  // -------------------------------------------------------------
  // 1. GET /home/chats - جلب قائمة المحادثات
  // -------------------------------------------------------------
  Future<List<Map<String, dynamic>>> getChatsList({
    String channel = 'support',
    bool unreadOnly = false,
  }) async {
    final url = Uri.parse(
        '${ApiConstants.baseUrl}${ApiConstants.chats}?channel=$channel&unread=$unreadOnly');

    try {
      final headers = await _getHeaders();
      final response = await _client.get(url, headers: headers);

      final Map<String, dynamic> data =
          jsonDecode(utf8.decode(response.bodyBytes));

      if (data['success'] == true && data['data'] is List) {
        return List<Map<String, dynamic>>.from(data['data']);
      }
      return [];
    } catch (_) {
      return [];
    }
  }

  // -------------------------------------------------------------
  // 2. POST /home/chats/open - فتح أو إنشاء محادثة
  // -------------------------------------------------------------
  Future<String?> openChat({
    String channel = 'support',
    String? providerId,
  }) async {
    final url = Uri.parse('${ApiConstants.baseUrl}${ApiConstants.openChat}');

    final payload = <String, dynamic>{
      'channel': channel,
    };
    if (providerId != null) {
      payload['provider_id'] = providerId;
    }

    try {
      final headers = await _getHeaders();
      final response = await _client.post(
        url,
        headers: headers,
        body: jsonEncode(payload),
      );

      final Map<String, dynamic> data =
          jsonDecode(utf8.decode(response.bodyBytes));

      if (data['success'] == true && data['data'] != null) {
        final chatData = data['data'] as Map<String, dynamic>;
        return chatData['id']?.toString() ??
            chatData['chat_id']?.toString() ??
            chatData['public_id']?.toString();
      }
      return null;
    } catch (_) {
      return null;
    }
  }

  // -------------------------------------------------------------
  // 3. GET /home/chats/messages?chat_id=... - جلب الرسائل
  // -------------------------------------------------------------
  Future<List<Map<String, dynamic>>> getMessages(String chatId) async {
    final url = Uri.parse(
        '${ApiConstants.baseUrl}${ApiConstants.chatMessages}?chat_id=$chatId');

    try {
      final headers = await _getHeaders();
      final response = await _client.get(url, headers: headers);

      final Map<String, dynamic> data =
          jsonDecode(utf8.decode(response.bodyBytes));

      if (data['success'] == true && data['data'] is List) {
        return List<Map<String, dynamic>>.from(data['data']);
      }
      return [];
    } catch (_) {
      return [];
    }
  }

  // -------------------------------------------------------------
  // 4. POST /home/chats/send - إرسال رسالة نصية
  // -------------------------------------------------------------
  Future<bool> sendMessage({
    required String chatId,
    required String text,
  }) async {
    final url =
        Uri.parse('${ApiConstants.baseUrl}${ApiConstants.sendChatMessage}');

    try {
      final headers = await _getHeaders(isJson: false);
      final response = await _client.post(
        url,
        headers: headers,
        body: {
          'chat_id': chatId,
          'text': text,
        },
      );

      final Map<String, dynamic> data =
          jsonDecode(utf8.decode(response.bodyBytes));
      return data['success'] == true;
    } catch (_) {
      return false;
    }
  }

  // -------------------------------------------------------------
  // 5. POST /home/chats/read - تحديد المحادثة كمقروءة
  // -------------------------------------------------------------
  Future<void> markChatRead(String chatId) async {
    final url =
        Uri.parse('${ApiConstants.baseUrl}${ApiConstants.markChatRead}');

    try {
      final headers = await _getHeaders();
      await _client.post(
        url,
        headers: headers,
        body: jsonEncode({'chat_id': chatId}),
      );
    } catch (_) {}
  }
}
