import 'package:get_it/get_it.dart';
import 'package:http/http.dart' as http;
import 'package:chat/core/network/network_info.dart';
import 'package:chat/features/auth/data/services/auth_service.dart';
import 'package:chat/features/auth/presentation/bloc/auth_bloc.dart';
import 'package:chat/features/chat/data/services/chat_api_service.dart';
import 'package:chat/features/chat/data/services/socket_service.dart';
import 'package:chat/features/chat/presentation/bloc/chat_bloc.dart';

final GetIt sl = GetIt.instance;

/// تسجيل جميع الاعتماديات (Services, Network, BLoCs) عبر GetIt
Future<void> setupDependencies() async {
  if (!sl.isRegistered<http.Client>()) {
    sl.registerLazySingleton<http.Client>(() => http.Client());
  }

  // Core
  if (!sl.isRegistered<NetworkInfo>()) {
    sl.registerLazySingleton<NetworkInfo>(() => NetworkInfo());
  }

  // Services
  if (!sl.isRegistered<AuthService>()) {
    sl.registerLazySingleton<AuthService>(
      () => AuthService(client: sl<http.Client>()),
    );
  }

  if (!sl.isRegistered<ChatApiService>()) {
    sl.registerLazySingleton<ChatApiService>(
      () => ChatApiService(client: sl<http.Client>()),
    );
  }

  if (!sl.isRegistered<SocketService>()) {
    sl.registerLazySingleton<SocketService>(() => SocketService());
  }

  // BLoCs (Factory: نسخة جديدة لكل شاشة)
  if (!sl.isRegistered<AuthBloc>()) {
    sl.registerFactory<AuthBloc>(
      () => AuthBloc(authService: sl<AuthService>()),
    );
  }

  if (!sl.isRegistered<ChatBloc>()) {
    sl.registerFactory<ChatBloc>(
      () => ChatBloc(
        socketService: sl<SocketService>(),
        chatApiService: sl<ChatApiService>(),
        networkInfo: sl<NetworkInfo>(),
      ),
    );
  }
}

Future<void> resetDependencies() async {
  await sl.reset();
}
