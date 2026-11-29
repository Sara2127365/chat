sealed class AuthState {
  const AuthState();

  const factory AuthState.initial() = InitialStateAuth;
  const factory AuthState.loading() = LoadingStateAuth;
  const factory AuthState.authenticated({
    required String phone,
    String? name,
  }) = AuthenticatedStateAuth;
  const factory AuthState.success({
    required String message,
  }) = SuccessStateAuth;
  const factory AuthState.failure({
    required String message,
  }) = FailedStateAuth;
}

class InitialStateAuth extends AuthState {
  const InitialStateAuth();
}

class LoadingStateAuth extends AuthState {
  const LoadingStateAuth();
}

class AuthenticatedStateAuth extends AuthState {
  final String phone;
  final String? name;

  const AuthenticatedStateAuth({
    required this.phone,
    this.name,
  });
}

class SuccessStateAuth extends AuthState {
  final String message;

  const SuccessStateAuth({
    required this.message,
  });
}

class FailedStateAuth extends AuthState {
  final String message;

  const FailedStateAuth({
    required this.message,
  });
}
