sealed class AuthEvent {
  const AuthEvent();

  const factory AuthEvent.loginRequested({
    required String phone,
    required String password,
  }) = LoginRequested;
}

class LoginRequested extends AuthEvent {
  final String phone;
  final String password;

  const LoginRequested({
    required this.phone,
    required this.password,
  });
}
