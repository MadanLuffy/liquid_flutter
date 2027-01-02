import 'dart:ui';

import 'package:flutter/material.dart';

import '../services/api_service.dart';
import '../services/auth_service.dart';
import '../services/library_service.dart';
import '../services/theme_controller.dart';
import '../theme/app_theme.dart';
import '../widgets/brand_mark.dart';
import '../widgets/download_app_modal.dart';
import 'workspace_screen.dart';

class AuthScreen extends StatefulWidget {
  final bool initialRegister;

  const AuthScreen({super.key, this.initialRegister = false});

  @override
  State<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends State<AuthScreen> {
  late bool _register = widget.initialRegister;
  final _emailCtrl = TextEditingController();
  final _passCtrl = TextEditingController();
  final _confirmCtrl = TextEditingController();

  bool _showPassword = false;
  bool _loading = false;
  String _error = '';

  @override
  void dispose() {
    _emailCtrl.dispose();
    _passCtrl.dispose();
    _confirmCtrl.dispose();
    super.dispose();
  }

  void _switchMode(bool register) {
    setState(() {
      _register = register;
      _error = '';
    });
  }

  Future<void> _submit() async {
    if (_loading) return;
    final email = _emailCtrl.text.trim();
    final pass = _passCtrl.text;
    if (_register) {
      if (pass.length < 8) {
        setState(() => _error = 'Password must be at least 8 characters');
        return;
      }
      if (pass != _confirmCtrl.text) {
        setState(() => _error = 'Passwords do not match');
        return;
      }
    }
    setState(() {
      _loading = true;
      _error = '';
    });

    String? error;
    if (_register) {
      error = await AuthService.instance.register('', email, pass);
    } else {
      error = await AuthService.instance.login(email, pass);
    }

    if (!mounted) return;
    setState(() {
      _loading = false;
      _error = error ?? '';
    });

    if (error == null) {
      Navigator.of(context).popUntil((route) => route.isFirst);
    }
  }

  Future<void> _tryDemo() async {
    await AuthService.instance.continueAsGuest();
    await LibraryService.instance.ensureSeedForCurrentOwner();
    if (!mounted) return;
    final matters = LibraryService.instance.visibleMatters;
    Navigator.of(context).popUntil((route) => route.isFirst);
    if (matters.isNotEmpty) {
      Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => WorkspaceScreen(matter: matters.first)),
      );
    }
  }

  Future<void> _guest() async {
    await AuthService.instance.continueAsGuest();
    if (!mounted) return;
    Navigator.of(context).popUntil((route) => route.isFirst);
  }

  Future<void> _fillDemoAccount() async {
    _emailCtrl.text = AuthService.demoEmail;
    _passCtrl.text = AuthService.demoPassword;
    if (_register) setState(() => _register = false);
    await _submit();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = context.isDark;
    final ink = isDark ? const Color(0xFFEEF2FB) : const Color(0xFF0F1B33);
    final soft = isDark ? const Color(0xFFAEBAD0) : const Color(0xFF4B5870);
    final cardColor = isDark ? const Color(0xB8111A2E) : const Color(0xD1FFFFFF);
    final border = isDark ? const Color(0x2994A3B8) : const Color(0x140F172A);
    final inputBg = isDark ? const Color(0xB30B1120) : Colors.white;
    final inputBorder = isDark ? const Color(0xFF2B3A58) : const Color(0xFFD8DFEA);

    return Scaffold(
      backgroundColor: isDark ? const Color(0xFF0B1120) : const Color(0xFFF5F7FB),
      body: Stack(
        fit: StackFit.expand,
        children: [
          Image.asset(
            isDark ? 'assets/bg/aurora-dark.jpg' : 'assets/bg/aurora-light.jpg',
            fit: BoxFit.cover,
            errorBuilder: (_, __, ___) => const SizedBox.shrink(),
          ),
          Positioned(
            top: -80,
            right: 80,
            child: _blob(const Color(0xFF6366F1), 380, 0.24),
          ),
          Positioned(
            bottom: 20,
            left: -60,
            child: _blob(const Color(0xFF3B82F6), 320, 0.22),
          ),
          SafeArea(
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 20),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      InkWell(
                        onTap: () => Navigator.pop(context),
                        borderRadius: BorderRadius.circular(10),
                        child: Row(
                          children: [
                            const BrandMark(size: 34),
                            const SizedBox(width: 10),
                            Text(
                              'Briefly',
                              style: TextStyle(
                                fontFamily: 'Plus Jakarta Sans',
                                fontSize: 19,
                                fontWeight: FontWeight.w800,
                                letterSpacing: -0.6,
                                color: ink,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Row(
                        children: [
                          IconButton(
                            tooltip: isDark ? 'Switch to light mode' : 'Switch to dark mode',
                            onPressed: () => ThemeController.instance.toggle(),
                            icon: Icon(
                              isDark ? Icons.light_mode_outlined : Icons.dark_mode_outlined,
                              size: 19,
                              color: soft,
                            ),
                          ),
                          const SizedBox(width: 6),
                          const DownloadAppButton(compact: true),
                          const SizedBox(width: 6),
                          InkWell(
                            onTap: () => Navigator.pop(context),
                            borderRadius: BorderRadius.circular(12),
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                              decoration: BoxDecoration(
                                color: cardColor,
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(color: border),
                              ),
                              child: Text(
                                'Back to home',
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                  color: soft,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: Center(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.all(24),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 430),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(24),
                          child: BackdropFilter(
                            filter: ImageFilter.blur(sigmaX: 22, sigmaY: 22),
                            child: Container(
                              padding: const EdgeInsets.all(32),
                              decoration: BoxDecoration(
                                color: cardColor,
                                borderRadius: BorderRadius.circular(24),
                                border: Border.all(color: border),
                                boxShadow: [
                                  BoxShadow(
                                    color: const Color(0xFF1E2963).withValues(alpha: isDark ? 0.55 : 0.22),
                                    blurRadius: 60,
                                    offset: const Offset(0, 26),
                                  ),
                                ],
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Align(
                                    alignment: Alignment.centerLeft,
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                      decoration: BoxDecoration(
                                        color: isDark ? const Color(0x29818CF8) : const Color(0x1A4F46E5),
                                        borderRadius: BorderRadius.circular(999),
                                      ),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Icon(
                                            _register ? Icons.person_outline_rounded : Icons.auto_awesome_rounded,
                                            size: 13,
                                            color: isDark ? const Color(0xFFA5B4FC) : AppTheme.indigo,
                                          ),
                                          const SizedBox(width: 6),
                                          Text(
                                            _register ? 'Create your account' : 'Welcome back',
                                            style: TextStyle(
                                              fontSize: 12,
                                              fontWeight: FontWeight.w700,
                                              color: isDark ? const Color(0xFFA5B4FC) : AppTheme.indigo,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                  const SizedBox(height: 12),
                                  Text(
                                    _register ? 'Join Briefly' : 'Sign in to Briefly',
                                    style: TextStyle(
                                      fontFamily: 'Plus Jakarta Sans',
                                      fontSize: 28,
                                      fontWeight: FontWeight.w800,
                                      letterSpacing: -0.9,
                                      color: ink,
                                    ),
                                  ),
                                  const SizedBox(height: 6),
                                  Text(
                                    _register
                                        ? 'Set up an account so you can send and receive matters with your colleagues.'
                                        : 'Access your matters, share documents, and keep your team in the loop.',
                                    style: TextStyle(fontSize: 14, height: 1.5, color: soft),
                                  ),
                                  const SizedBox(height: 22),
                                  if (_error.isNotEmpty) ...[
                                    Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                                      decoration: BoxDecoration(
                                        color: const Color(0x14DC2626),
                                        borderRadius: BorderRadius.circular(10),
                                      ),
                                      child: Text(
                                        _error,
                                        style: TextStyle(
                                          fontSize: 13,
                                          color: isDark ? const Color(0xFFFCA5A5) : AppTheme.error,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(height: 14),
                                  ],
                                  _fieldLabel(_register ? 'Work email' : 'Email', ink),
                                  _authInput(
                                    controller: _emailCtrl,
                                    hint: 'you@firm.com',
                                    icon: Icons.mail_outline_rounded,
                                    keyboardType: TextInputType.emailAddress,
                                    inputBg: inputBg,
                                    inputBorder: inputBorder,
                                    ink: ink,
                                    soft: soft,
                                  ),
                                  const SizedBox(height: 16),
                                  _fieldLabel('Password', ink),
                                  _authInput(
                                    controller: _passCtrl,
                                    hint: _register ? 'At least 8 characters' : 'Enter your password',
                                    icon: Icons.lock_outline_rounded,
                                    obscure: !_showPassword,
                                    inputBg: inputBg,
                                    inputBorder: inputBorder,
                                    ink: ink,
                                    soft: soft,
                                    onSubmitted: _register ? null : (_) => _submit(),
                                    suffix: !_register
                                        ? IconButton(
                                            onPressed: () => setState(() => _showPassword = !_showPassword),
                                            icon: Icon(
                                              _showPassword
                                                  ? Icons.visibility_off_outlined
                                                  : Icons.visibility_outlined,
                                              size: 17,
                                              color: soft,
                                            ),
                                          )
                                        : null,
                                  ),
                                  if (_register) ...[
                                    const SizedBox(height: 16),
                                    _fieldLabel('Confirm password', ink),
                                    _authInput(
                                      controller: _confirmCtrl,
                                      hint: 'Repeat password',
                                      icon: Icons.lock_outline_rounded,
                                      obscure: true,
                                      inputBg: inputBg,
                                      inputBorder: inputBorder,
                                      ink: ink,
                                      soft: soft,
                                      onSubmitted: (_) => _submit(),
                                    ),
                                  ],
                                  const SizedBox(height: 18),
                                  Material(
                                    color: Colors.transparent,
                                    borderRadius: BorderRadius.circular(12),
                                    child: InkWell(
                                      onTap: _loading ? null : _submit,
                                      borderRadius: BorderRadius.circular(12),
                                      child: Ink(
                                        padding: const EdgeInsets.symmetric(vertical: 13),
                                        decoration: BoxDecoration(
                                          gradient: AppTheme.brandGradient,
                                          borderRadius: BorderRadius.circular(12),
                                          boxShadow: [
                                            BoxShadow(
                                              color: AppTheme.brand.withValues(alpha: 0.45),
                                              blurRadius: 18,
                                              offset: const Offset(0, 8),
                                            ),
                                          ],
                                        ),
                                        child: Center(
                                          child: _loading
                                              ? const SizedBox(
                                                  width: 19,
                                                  height: 19,
                                                  child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                                                )
                                              : Row(
                                                  mainAxisSize: MainAxisSize.min,
                                                  children: [
                                                    Text(
                                                      _register ? 'Create account' : 'Sign in',
                                                      style: const TextStyle(
                                                        color: Colors.white,
                                                        fontWeight: FontWeight.w700,
                                                        fontSize: 15,
                                                      ),
                                                    ),
                                                    const SizedBox(width: 8),
                                                    const Icon(Icons.arrow_forward_rounded, size: 17, color: Colors.white),
                                                  ],
                                                ),
                                        ),
                                      ),
                                    ),
                                  ),
                                  if (!_register) ...[
                                    const SizedBox(height: 16),
                                    Row(
                                      children: [
                                        Expanded(child: Divider(color: border)),
                                        Padding(
                                          padding: const EdgeInsets.symmetric(horizontal: 12),
                                          child: Text('or', style: TextStyle(fontSize: 12, color: soft)),
                                        ),
                                        Expanded(child: Divider(color: border)),
                                      ],
                                    ),
                                    const SizedBox(height: 16),
                                    OutlinedButton.icon(
                                      onPressed: _loading ? null : _guest,
                                      style: OutlinedButton.styleFrom(
                                        backgroundColor: inputBg,
                                        foregroundColor: ink,
                                        side: BorderSide(color: inputBorder),
                                        padding: const EdgeInsets.symmetric(vertical: 12),
                                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                                      ),
                                      icon: const Icon(Icons.verified_user_outlined, size: 17),
                                      label: const Text(
                                        'Continue without an account',
                                        style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
                                      ),
                                    ),
                                    const SizedBox(height: 12),
                                    InkWell(
                                      onTap: _loading ? null : _fillDemoAccount,
                                      borderRadius: BorderRadius.circular(10),
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                                        decoration: BoxDecoration(
                                          color: context.accent.withValues(alpha: 0.08),
                                          borderRadius: BorderRadius.circular(10),
                                          border: Border.all(color: context.accent.withValues(alpha: 0.18)),
                                        ),
                                        child: Row(
                                          children: [
                                            Icon(Icons.science_outlined, size: 15, color: context.accent),
                                            const SizedBox(width: 8),
                                            Expanded(
                                              child: Text(
                                                'Demo: ${AuthService.demoEmail} / ${AuthService.demoPassword}',
                                                style: TextStyle(fontSize: 11.5, color: soft),
                                              ),
                                            ),
                                            Text(
                                              'Sign in',
                                              style: TextStyle(
                                                fontSize: 11.5,
                                                fontWeight: FontWeight.w700,
                                                color: context.accent,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                    const SizedBox(height: 14),
                                    Row(
                                      mainAxisAlignment: MainAxisAlignment.center,
                                      children: [
                                        Text('Just looking? ', style: TextStyle(fontSize: 13, color: soft)),
                                        InkWell(
                                          onTap: _tryDemo,
                                          child: Text(
                                            'Try the sample case',
                                            style: TextStyle(
                                              fontSize: 13,
                                              fontWeight: FontWeight.w700,
                                              color: context.accent,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ],
                                  const SizedBox(height: 12),
                                  Row(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      Text(
                                        _register ? 'Already have an account? ' : 'New here? ',
                                        style: TextStyle(fontSize: 13, color: soft),
                                      ),
                                      InkWell(
                                        onTap: () => _switchMode(!_register),
                                        child: Text(
                                          _register ? 'Sign in' : 'Create an account',
                                          style: TextStyle(
                                            fontSize: 13,
                                            fontWeight: FontWeight.w700,
                                            color: context.accent,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 14),
                                  Text(
                                    'Accounts, sharing, and contacts use the Briefly API at ${ApiService.baseUrl}',
                                    textAlign: TextAlign.center,
                                    style: TextStyle(fontSize: 10.5, height: 1.45, color: soft),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _blob(Color color, double size, double opacity) => IgnorePointer(
        child: Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: RadialGradient(
              colors: [color.withValues(alpha: opacity), Colors.transparent],
            ),
          ),
        ),
      );

  Widget _fieldLabel(String text, Color ink) => Padding(
        padding: const EdgeInsets.only(bottom: 7),
        child: Text(
          text,
          style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: ink),
        ),
      );

  Widget _authInput({
    required TextEditingController controller,
    required String hint,
    required IconData icon,
    required Color inputBg,
    required Color inputBorder,
    required Color ink,
    required Color soft,
    TextInputType? keyboardType,
    bool obscure = false,
    Widget? suffix,
    void Function(String)? onSubmitted,
  }) {
    return TextField(
      controller: controller,
      keyboardType: keyboardType,
      obscureText: obscure,
      onSubmitted: onSubmitted,
      style: TextStyle(fontSize: 14.5, color: ink),
      decoration: InputDecoration(
        hintText: hint,
        hintStyle: TextStyle(color: soft.withValues(alpha: 0.7)),
        filled: true,
        fillColor: inputBg,
        prefixIcon: Icon(icon, size: 17, color: soft),
        suffixIcon: suffix,
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: inputBorder),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: inputBorder),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: AppTheme.brand, width: 1.5),
        ),
      ),
    );
  }
}
