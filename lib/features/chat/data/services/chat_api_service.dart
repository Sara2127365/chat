import 'dart:convert';
import 'package:flutter/foundation.dart';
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

    debugPrint('🌐 [API: GET CHATS] Request: $url');
    try {
      final headers = await _getHeaders();
      final response = await _client.get(url, headers: headers);
      final String bodyString = utf8.decode(response.bodyBytes);
      debugPrint('🌐 [API: GET CHATS] Status: ${response.statusCode}');
      debugPrint('🌐 [API: GET CHATS] Response: $bodyString');

      final Map<String, dynamic> data = jsonDecode(bodyString);

      if (data['success'] == true && data['data'] is List) {
        return List<Map<String, dynamic>>.from(data['data']);
      }
      return [];
    } catch (e) {
      debugPrint('❌ [API: GET CHATS ERROR]: $e');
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

    debugPrint('🌐 [API: OPEN CHAT] Request: $url, payload: $payload');
    try {
      final headers = await _getHeaders();
      final response = await _client.post(
        url,
        headers: headers,
        body: jsonEncode(payload),
      );

      final String bodyString = utf8.decode(response.bodyBytes);
      debugPrint('🌐 [API: OPEN CHAT] Response: $bodyString');

      final Map<String, dynamic> data = jsonDecode(bodyString);

      if (data['success'] == true && data['data'] != null) {
        final chatData = data['data'] as Map<String, dynamic>;
        return chatData['id']?.toString() ??
            chatData['chat_id']?.toString() ??
            chatData['public_id']?.toString();
      }
      return null;
    } catch (e) {
      debugPrint('❌ [API: OPEN CHAT ERROR]: $e');
      return null;
    }
  }

  // -------------------------------------------------------------
  // 3. GET /home/chats/messages?chat_id=... - جلب الرسائل
  // -------------------------------------------------------------
  Future<List<Map<String, dynamic>>> getMessages(String chatId) async {
    final url = Uri.parse(
        '${ApiConstants.baseUrl}${ApiConstants.chatMessages}?chat_id=$chatId');

    debugPrint('🌐 [API: GET MESSAGES] Request: $url');
    try {
      final headers = await _getHeaders();
      final response = await _client.get(url, headers: headers);
      final String bodyString = utf8.decode(response.bodyBytes);
      debugPrint('🌐 [API: GET MESSAGES] Response: $bodyString');

      final Map<String, dynamic> data = jsonDecode(bodyString);

      if (data['success'] == true && data['data'] is List) {
        return List<Map<String, dynamic>>.from(data['data']);
      }
      return [];
    } catch (e) {
      debugPrint('❌ [API: GET MESSAGES ERROR]: $e');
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

    debugPrint('🌐 [API: SEND MESSAGE] Request: $url, chat_id: $chatId, text: $text');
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

      final String bodyString = utf8.decode(response.bodyBytes);
      debugPrint('🌐 [API: SEND MESSAGE] Response: $bodyString');

      final Map<String, dynamic> data = jsonDecode(bodyString);
      return data['success'] == true;
    } catch (e) {
      debugPrint('❌ [API: SEND MESSAGE ERROR]: $e');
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
