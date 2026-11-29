class ApiConstants {
  static const String baseUrl = 'https://rafeq.fassla.net/api/v1';
  static const String socketBaseUrl = 'https://rafeq.fassla.net';

  // Auth Endpoints
  static const String login = '/auth/login';
  static const String register = '/auth/register';
  static const String verifyRegisterOtp = '/auth/verify-register-otp';
  static const String resendRegisterOtp = '/auth/resend-register-otp';
  static const String forgotPassword = '/auth/forgot-password';
  static const String verifyOtp = '/auth/verify-otp';
  static const String resetPassword = '/auth/reset-password';
  static const String logout = '/auth/logout';
  static const String refreshToken = '/auth/refresh-token';
  static const String fcmToken = '/auth/fcm-token';

  // Provider Chats (Inbox)
  static const String chats = '/home/chats';
  static const String chatChannels = '/home/chats/channels';
  static const String openChat = '/home/chats/open';
  static const String chatMessages = '/home/chats/messages';
  static const String sendChatMessage = '/home/chats/send';
  static const String markChatRead = '/home/chats/read';

  // AI Assistant (Rafeeq AI)
  static const String aiChat = '/ai/chat';
  static const String aiHistory = '/ai/history';
  static const String aiClear = '/ai/clear';
}
