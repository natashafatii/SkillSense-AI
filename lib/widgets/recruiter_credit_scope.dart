import 'package:dio/dio.dart';
import 'package:flutter/material.dart';

import '../services/api_client.dart';
import '../services/media/interview_media_route_observer.dart';
import '../services/session_scope.dart';

class RecruiterCreditScope extends StatefulWidget {
  const RecruiterCreditScope({super.key, required this.child});
  final Widget child;

  static ({int? available})? of(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<_CreditBalance>();
    return scope == null ? null : (available: scope.available);
  }

  static void update(BuildContext context, int available) => context
      .getInheritedWidgetOfExactType<_CreditBalance>()
      ?.owner
      ._publish(available);

  static void refresh(BuildContext context) =>
      context.getInheritedWidgetOfExactType<_CreditBalance>()?.owner._refresh();

  @override
  State<RecruiterCreditScope> createState() => _RecruiterCreditScopeState();
}

class _RecruiterCreditScopeState extends State<RecruiterCreditScope>
    with WidgetsBindingObserver, RouteAware {
  ModalRoute<dynamic>? _route;
  int? _available;
  int _revision = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    SessionScope.invalidations.addListener(_clear);
    WidgetsBinding.instance.addPostFrameCallback((_) => _refresh());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of(context);
    if (_route == route) return;
    interviewMediaRouteObserver.unsubscribe(this);
    _route = route;
    if (route != null) interviewMediaRouteObserver.subscribe(this, route);
  }

  @override
  void didPopNext() => _refresh();

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _refresh();
  }

  void _clear() {
    _revision++;
    setState(() => _available = null);
  }

  void _publish(int value) {
    _revision++;
    if (_available != value) setState(() => _available = value);
  }

  Future<void> _refresh() async {
    if (!mounted || _route?.isCurrent == false) return;
    final revision = ++_revision;
    try {
      final api = await ApiClient.getInstance();
      final response = await api.get<Map<String, dynamic>>('/billing/demo/');
      final available = response.data?['available'];
      if (mounted && revision == _revision && available is int) {
        _publish(available);
      }
    } on DioException {
      // Keep the last confirmed balance when the API is unavailable.
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    SessionScope.invalidations.removeListener(_clear);
    interviewMediaRouteObserver.unsubscribe(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      _CreditBalance(owner: this, available: _available, child: widget.child);
}

class _CreditBalance extends InheritedWidget {
  const _CreditBalance({
    required this.owner,
    required this.available,
    required super.child,
  });
  final _RecruiterCreditScopeState owner;
  final int? available;

  @override
  bool updateShouldNotify(_CreditBalance oldWidget) =>
      available != oldWidget.available;
}
