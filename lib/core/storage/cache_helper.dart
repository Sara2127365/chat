import 'package:shared_preferences/shared_preferences.dart';

class CacheHelper {
  static const String keyToken = 'auth_token';
  static const String keyUserId = 'user_id';
  static const String keyPhone = 'user_phone';
  static const String keyFullName = 'user_full_name';

  static Future<bool> saveToken(String token) async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.setString(keyToken, token);
  }

  static Future<String?> getToken() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(keyToken);
  }

  static Future<bool> saveUserData({
    required String userId,
    required String phone,
    required String fullName,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(keyUserId, userId);
    await prefs.setString(keyPhone, phone);
    return prefs.setString(keyFullName, fullName);
  }

  static Future<String?> getUserId() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(keyUserId);
  }

  static Future<String?> getPhone() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(keyPhone);
  }

  static Future<bool> clearAuth() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(keyToken);
    await prefs.remove(keyUserId);
    await prefs.remove(keyPhone);
    return prefs.remove(keyFullName);
  }
}
