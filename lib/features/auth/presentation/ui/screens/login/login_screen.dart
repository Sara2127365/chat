import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:chat/core/di/service_locator.dart';
import 'package:chat/core/style/color_manager.dart';
import 'package:chat/core/widgets/app_primary_button.dart';
import 'package:chat/features/chat/presentation/ui/chats_list_screen.dart';
import '../../../bloc/auth_bloc.dart';
import '../../../bloc/auth_event.dart';
import '../../../bloc/auth_state.dart';
import '../../../widgets/auth_header.dart';
import '../../../widgets/auth_text_field.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final TextEditingController phoneController = TextEditingController();
  final TextEditingController passwordController = TextEditingController();

  final ValueNotifier<bool> _isPasswordObscured = ValueNotifier<bool>(true);
  final ValueNotifier<bool> _rememberMe = ValueNotifier<bool>(false);

  late final AuthBloc _authBloc;

  @override
  void initState() {
    super.initState();
    _authBloc = sl<AuthBloc>();
  }

  @override
  void dispose() {
    phoneController.dispose();
    passwordController.dispose();
    _isPasswordObscured.dispose();
    _rememberMe.dispose();
    _authBloc.close();
    super.dispose();
  }

  void _onLoginPressed() {
    _authBloc.add(
      AuthEvent.loginRequested(
        phone: phoneController.text.trim(),
        password: passwordController.text.trim(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return BlocProvider.value(
      value: _authBloc,
      child: BlocConsumer<AuthBloc, AuthState>(
        listener: (context, state) {
          if (state is FailedStateAuth) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(state.message),
                backgroundColor: ColorManager.error,
                behavior: SnackBarBehavior.floating,
              ),
            );
          } else if (state is AuthenticatedStateAuth) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(
                  'تم تسجيل الدخول بنجاح! مرحباً بك (${state.phone})',
                ),
                backgroundColor: ColorManager.success,
                behavior: SnackBarBehavior.floating,
              ),
            );
            Navigator.pushReplacement(
              context,
              MaterialPageRoute(builder: (context) => const ChatsListScreen()),
            );
          }
        },
        builder: (context, state) {
          final isLoading = state is LoadingStateAuth;

          return Directionality(
            textDirection: TextDirection.rtl,
            child: Scaffold(
              backgroundColor: ColorManager.backgroundColor,
              body: SafeArea(
                child: Center(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 24,
                      vertical: 20,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const SizedBox(height: 20),

                        // Auth Header
                        const AuthHeader(
                          title: 'تسجيل الدخول للمحادثات 💬',
                          subtitle: 'أدخل رقم هاتفك وكلمة المرور للمتابعة',
                        ),

                        const SizedBox(height: 36),

                        // Phone Field
                        AuthTextField(
                          label: 'رقم الهاتف',
                          hintText: 'أدخل رقم الهاتف',
                          controller: phoneController,
                          keyboardType: TextInputType.phone,
                          textDirection: TextDirection.ltr,
                          helperText: 'أدخل رقم الهاتف المسجل في حسابك',
                          prefixIcon: const Icon(
                            Icons.phone_outlined,
                            color: Color(0xFF7E8A9A),
                            size: 20,
                          ),
                        ),

                        const SizedBox(height: 20),

                        // Password Field
                        ValueListenableBuilder<bool>(
                          valueListenable: _isPasswordObscured,
                          builder: (context, isObscured, _) {
                            return AuthTextField(
                              label: 'كلمة المرور',
                              hintText: 'ادخل كلمة المرور',
                              controller: passwordController,
                              obscureText: isObscured,
                              textDirection: TextDirection.ltr,
                              prefixIcon: const Icon(
                                Icons.lock_outline,
                                color: ColorManager.textMuted,
                                size: 20,
                              ),
                              suffixIcon: IconButton(
                                icon: Icon(
                                  isObscured
                                      ? Icons.visibility_off_outlined
                                      : Icons.visibility_outlined,
                                  color: ColorManager.textMuted,
                                  size: 20,
                                ),
                                onPressed: () {
                                  _isPasswordObscured.value =
                                      !_isPasswordObscured.value;
                                },
                              ),
                            );
                          },
                        ),

                        const SizedBox(height: 16),

                        // Remember Me & Forgot Password Row
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            ValueListenableBuilder<bool>(
                              valueListenable: _rememberMe,
                              builder: (context, remember, _) {
                                return InkWell(
                                  onTap: () {
                                    _rememberMe.value = !_rememberMe.value;
                                  },
                                  borderRadius: BorderRadius.circular(8),
                                  child: Row(
                                    children: [
                                      Container(
                                        width: 20,
                                        height: 20,
                                        decoration: BoxDecoration(
                                          shape: BoxShape.circle,
                                          border: Border.all(
                                            color: remember
                                                ? ColorManager.primaryColor
                                                : ColorManager.textMuted,
                                            width: 2,
                                          ),
                                          color: remember
                                              ? ColorManager.primaryColor
                                              : Colors.transparent,
                                        ),
                                        child: remember
                                            ? const Icon(
                                                Icons.check,
                                                size: 14,
                                                color: Colors.white,
                                              )
                                            : null,
                                      ),
                                      const SizedBox(width: 8),
                                      const Text(
                                        'تذكرني',
                                        style: TextStyle(
                                          fontSize: 13,
                                          color: ColorManager.textMuted,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ],
                                  ),
                                );
                              },
                            ),
                            GestureDetector(
                              onTap: () {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(
                                    content: Text(
                                      'يرجى التواصل مع الدعم الفني لإعادة تعيين كلمة المرور',
                                    ),
                                    behavior: SnackBarBehavior.floating,
                                  ),
                                );
                              },
                              child: const Text(
                                'نسيت كلمة المرور؟',
                                style: TextStyle(
                                  fontSize: 13,
                                  color: ColorManager.primaryColor,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                          ],
                        ),

                        const SizedBox(height: 32),

                        // Primary Button
                        AppPrimaryButton(
                          text: 'تسجيل الدخول',
                          icon: Icons.login_rounded,
                          isLoading: isLoading,
                          onPressed: _onLoginPressed,
                        ),

                        const SizedBox(height: 24),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
