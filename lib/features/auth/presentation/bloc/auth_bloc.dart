import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:chat/core/di/service_locator.dart';
import 'package:chat/features/auth/data/services/auth_service.dart';
import 'auth_event.dart';
import 'auth_state.dart';

class AuthBloc extends Bloc<AuthEvent, AuthState> {
  final AuthService _authService;

  AuthBloc({AuthService? authService})
      : _authService = authService ??
            (sl.isRegistered<AuthService>() ? sl<AuthService>() : AuthService()),
        super(const AuthState.initial()) {
    on<LoginRequested>(_onLogin);
  }

  Future<void> _onLogin(LoginRequested event, Emitter<AuthState> emit) async {
    final phone = event.phone.trim();
    final password = event.password.trim();

    if (phone.isEmpty || password.isEmpty) {
      emit(const AuthState.failure(message: 'الرجاء إدخال رقم الهاتف وكلمة المرور'));
      return;
    }

    if (password.length < 6) {
      emit(const AuthState.failure(message: 'كلمة المرور يجب أن تكون 6 أحرف/أرقام على الأقل'));
      return;
    }

    emit(const AuthState.loading());

    try {
      final data = await _authService.login(
        phoneOrEmail: phone,
        password: password,
      );

      final user = data['user'] as Map<String, dynamic>?;
      final name = user?['full_name']?.toString() ?? 'مستخدم رفيق';

      emit(AuthState.authenticated(
        phone: phone,
        name: name,
      ));
    } catch (e) {
      final msg = e.toString().replaceFirst('Exception: ', '');
      emit(AuthState.failure(message: msg));
    }
  }
}
