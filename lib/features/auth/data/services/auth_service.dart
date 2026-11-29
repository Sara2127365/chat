import 'dart:convert';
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

    try {
      final response = await _client.post(
        url,
        headers: {
          'Accept': 'application/json',
          'Content-Type': 'application/json',
        },
        body: jsonEncode(payload),
      );

      final Map<String, dynamic> responseData =
          jsonDecode(utf8.decode(response.bodyBytes));

      final bool isSuccess = responseData['success'] == true;

      if (isSuccess && responseData['data'] != null) {
        final data = responseData['data'] as Map<String, dynamic>;
        final token = data['token']?.toString() ?? '';
        final userId = data['user_id']?.toString() ?? '';
        final user = data['user'] as Map<String, dynamic>?;

        final fullName = user?['full_name']?.toString() ?? 'مستخدم رفيق';
        final phone = user?['phone']?.toString() ?? phoneOrEmail;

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
        throw Exception(errorMsg);
      }
    } catch (e) {
      if (e is Exception) rethrow;
      throw Exception('تعذر الاتصال بالسيرفر: $e');
    }
  }

  // -------------------------------------------------------------
  // POST /auth/logout
  // -------------------------------------------------------------
  Future<void> logout() async {
    final token = await CacheHelper.getToken();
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
  }
}
