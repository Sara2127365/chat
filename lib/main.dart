import 'package:flutter/material.dart';

import 'features/auth/presentation/ui/screens/login/login_screen.dart';

void main() {
  runApp(const ChatApp());
}

class ChatApp extends StatelessWidget {
  const ChatApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Chat App',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF299BF5)),
        useMaterial3: true,
      ),
      home: const LoginScreen(),
    );
  }
}
