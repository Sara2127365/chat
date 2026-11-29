import 'package:flutter/material.dart';
import 'package:chat/core/storage/cache_helper.dart';
import 'package:chat/features/auth/presentation/ui/screens/login/login_screen.dart';
import 'package:chat/features/chat/presentation/ui/chats_list_screen.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final token = await CacheHelper.getToken();
  runApp(ChatApp(isLoggedIn: token != null && token.isNotEmpty));
}

class ChatApp extends StatelessWidget {
  final bool isLoggedIn;
  const ChatApp({super.key, this.isLoggedIn = false});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Chat App',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF299BF5)),
        useMaterial3: true,
      ),
      home: isLoggedIn ? const ChatsListScreen() : const LoginScreen(),
    );
  }
}
