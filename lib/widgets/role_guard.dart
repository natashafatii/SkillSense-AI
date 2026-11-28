import 'dart:async';
import 'package:flutter/material.dart';
import '../services/auth_service.dart';
import '../services/role_home_route.dart';
import '../services/session_scope.dart';

/// Verify the current backend identity before constructing a protected screen.
class RoleGuard extends StatefulWidget {
  final List<String> allowedRoles;
  final Widget child;
  final Widget? loadingScreen;

  /// Embedded protected panels use inline verification instead of a Scaffold.
  final bool inline;
  const RoleGuard({
    super.key,
    required this.allowedRoles,
    required this.child,
    this.loadingScreen,
    this.inline = false,
  });
  @override
  State<RoleGuard> createState() => _RoleGuardState();
}

class _RoleGuardState extends State<RoleGuard> {
  bool _allowed = false;
  bool _verifying = false;
  int _verification = 0;
  String? _error;
  StreamSubscription<bool>? _subscription;
  @override
  void initState() {
    super.initState();
    _subscription = AuthService.authStateChanges.listen((signedIn) {
      if (!mounted) return;
      if (!signedIn) {
        _verification++;
        setState(() {
          _allowed = false;
          _verifying = false;
          _error = 'Please sign in to access this page.';
        });
      } else if (!_allowed && !_verifying) {
        unawaited(_verifyAccess());
      }
    });
    _verifyAccess();
  }

  @override
  void dispose() {
    _subscription?.cancel();
    super.dispose();
  }

  Future<void> _verifyAccess() async {
    if (_verifying) return;
    final verification = ++_verification;
    setState(() {
      _allowed = false;
      _verifying = true;
      _error = null;
    });

    try {
      await AuthService.fetchCurrentUser();
      if (!mounted || verification != _verification) return;
      final role = AuthService.getUserRole();
      if (widget.allowedRoles.contains(role)) {
        setState(() => _allowed = true);
      } else if (role == 'CANDIDATE' ||
          role == 'RECRUITER' ||
          role == 'ADMIN') {
        Navigator.of(context).pushReplacementNamed(homeRouteForRole(role));
      } else {
        setState(() => _error = 'This account cannot access this page.');
      }
    } catch (_) {
      if (mounted && verification == _verification) {
        setState(
          () => _error = AuthService.instance.isSignedIn
              ? 'Unable to verify access right now. Please retry.'
              : 'Please sign in to access this page.',
        );
      }
    } finally {
      if (mounted && verification == _verification) _verifying = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_allowed && widget.allowedRoles.contains(AuthService.getUserRole())) {
      return KeyedSubtree(
        key: ValueKey(SessionScope.generation),
        child: widget.child,
      );
    }
    if (_error == null && widget.loadingScreen != null) {
      return widget.loadingScreen!;
    }
    final content = Center(
      child: _error == null
          ? const CircularProgressIndicator()
          : Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text(_error!, textAlign: TextAlign.center),
                ),
                TextButton(
                  onPressed: _verifyAccess,
                  child: const Text('Retry'),
                ),
                TextButton(
                  onPressed: () async {
                    try {
                      await AuthService.signOut();
                      if (context.mounted) {
                        Navigator.of(
                          context,
                        ).pushNamedAndRemoveUntil('/login/role', (_) => false);
                      }
                    } catch (error) {
                      if (context.mounted) {
                        setState(() => _error = 'Sign out failed: $error');
                      }
                    }
                  },
                  child: const Text('Back to login'),
                ),
              ],
            ),
    );
    return widget.inline ? content : Scaffold(body: content);
  }
}
