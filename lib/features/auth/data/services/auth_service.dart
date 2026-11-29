import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:chat/core/network/api_constants.dart';
import 'package:chat/core/storage/cache_helper.dart';

class AuthService {
  final http.Client _client;

  AuthService({http.Client? client}) : _client = client ?? http.Client();

  // -------------------------------------------------------------
  // POST /auth/login
  // -------------------------------------------------------------
  Future<Map<String, dynamic>> login({
    required String phoneOrEmail,
    required String password,
    String? fcmToken,
  }) async {
    final url = Uri.parse('${ApiConstants.baseUrl}${ApiConstants.login}');

    final payload = <String, dynamic>{
      'phone_or_email': phoneOrEmail,
      'password': password,
    };
    if (fcmToken != null) {
      payload['fcm_token'] = fcmToken;
    }

    debugPrint(
        '════════════════════ [API: LOGIN REQUEST] ════════════════════');
    debugPrint('➡️ URL: $url');
    debugPrint('➡️ Phone/Email: $phoneOrEmail');
    debugPrint('➡️ Password: ${"*" * password.length}');
    debugPrint('➡️ Request Body: ${jsonEncode(payload)}');
    debugPrint(
        '══════════════════════════════════════════════════════════════');

    try {
      final response = await _client.post(
        url,
        headers: {
          'Accept': 'application/json',
          'Content-Type': 'application/json',
        },
        body: jsonEncode(payload),
      );

      final String responseBodyString = utf8.decode(response.bodyBytes);
      final Map<String, dynamic> responseData = jsonDecode(responseBodyString);

      debugPrint(
          '════════════════════ [API: LOGIN RESPONSE] ═══════════════════');
      debugPrint('⬅️ Status Code: ${response.statusCode}');
      debugPrint('⬅️ Response Body:\n$responseBodyString');

      final bool isSuccess = responseData['success'] == true;

      if (isSuccess && responseData['data'] != null) {
        final data = responseData['data'] as Map<String, dynamic>;
        final token = data['token']?.toString() ?? '';
        final userId = data['user_id']?.toString() ?? '';
        final user = data['user'] as Map<String, dynamic>?;

        final fullName = user?['full_name']?.toString() ?? 'مستخدم رفيق';
        final phone = user?['phone']?.toString() ?? phoneOrEmail;

        debugPrint('✅ [LOGIN SUCCESS]:');
        debugPrint('   • User ID:   $userId');
        debugPrint('   • Name:      $fullName');
        debugPrint('   • Phone:     $phone');
        debugPrint('   • Token:     $token');
        debugPrint(
            '══════════════════════════════════════════════════════════════');

        if (token.isNotEmpty) {
          await CacheHelper.saveToken(token);
        }
        if (userId.isNotEmpty) {
          await CacheHelper.saveUserData(
            userId: userId,
            phone: phone,
            fullName: fullName,
          );
        }

        return data;
      } else {
        final errorMsg = responseData['message']?.toString() ??
            'فشل تسجيل الدخول، يرجى المحاولة لاحقاً';
        debugPrint('❌ [LOGIN FAILED]: $errorMsg');
        debugPrint(
            '══════════════════════════════════════════════════════════════');
        throw Exception(errorMsg);
      }
    } catch (e) {
      debugPrint('❌ [LOGIN ERROR]: $e');
      debugPrint(
          '══════════════════════════════════════════════════════════════');
      if (e is Exception) rethrow;
      throw Exception('تعذر الاتصال بالسيرفر: $e');
    }
  }

  // -------------------------------------------------------------
  // POST /auth/logout
  // -------------------------------------------------------------
  Future<void> logout() async {
    final token = await CacheHelper.getToken();
    debugPrint('🚪 [AUTH LOGOUT]: Clearing token & auth cache...');
    if (token != null && token.isNotEmpty) {
      final url = Uri.parse('${ApiConstants.baseUrl}${ApiConstants.logout}');
      try {
        await _client.post(
          url,
          headers: {
            'Accept': 'application/json',
            'Content-Type': 'application/json',
            'Authorization': 'Bearer $token',
          },
          body: jsonEncode({}),
        );
      } catch (_) {}
    }
    await CacheHelper.clearAuth();
    debugPrint('🚪 [AUTH LOGOUT]: Complete.');
  }
}
