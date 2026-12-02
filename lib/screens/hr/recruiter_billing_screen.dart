import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../constants/adaptive_colors.dart';
import '../../services/api_client.dart';
import '../../services/api_exception.dart';
import '../../services/session_scope.dart';
import '../../widgets/recruiter_credit_scope.dart';
import '../../widgets/recruiter_top_bar.dart';

part 'recruiter_billing_visuals.dart';
part 'recruiter_billing_payment.dart';
part 'recruiter_billing_plans.dart';

class RecruiterBillingScreen extends StatefulWidget {
  const RecruiterBillingScreen({super.key});
  static const route = '/recruiter/billing';

  @override
  State<RecruiterBillingScreen> createState() => _RecruiterBillingScreenState();
}

class _RecruiterBillingScreenState extends State<RecruiterBillingScreen>
    with WidgetsBindingObserver {
  static const _endpoint = '/billing/demo/';
  final _session = SessionScope.generation;
  final _scroll = ScrollController();
  final _historyKey = GlobalKey();
  Map<String, dynamic>? _data, _selected;
  Map<String, dynamic>? _pendingOrder, _confirmedOrder;
  CancelToken? _resumeRefresh;
  Uri? _checkout;
  String? _message;
  bool _working = false;
  bool _perCredit = false;

  void _showUnitPrice(bool value) => setState(() => _perCredit = value);

  bool get _current => mounted && SessionScope.generation == _session;
  Color get _muted => context.themeForeground(const Color(0xFF4A5875));
  Color get _edge => context.themeOutline(const Color(0xFFDCE1EE));
  Color get _blue => context.themeForeground(const Color(0xFF2951C9));
  Color get _tint => context.themeSurface(const Color(0xFFE8EEFE));
  Color get _ink => context.themeForeground(const Color(0xFF1B2740));
  Color get _faint => context.themeForeground(const Color(0xFF5B6A86));
  Color get _surface => context.themeSurface(Colors.white);
  bool get _ready => _data?['checkout_ready'] == true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _run(_load);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _resumeRefresh?.cancel();
    _scroll.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed &&
        ModalRoute.of(context)?.isCurrent != false) {
      _refreshOnResume();
    }
  }

  Future<void> _refreshOnResume() async {
    if (!_current || _working || _resumeRefresh != null) return;
    if (_data == null) {
      await _run(_load);
      return;
    }
    final request = _resumeRefresh = CancelToken();
    try {
      await _load(cancelToken: request);
    } on DioException {
      // Keep the last displayed billing data if the background request fails.
    } finally {
      _resumeRefresh = null;
    }
  }

  Future<void> _run(Future<void> Function() action) async {
    if (!_current || _working) return;
    _resumeRefresh?.cancel();
    setState(() {
      _message = null;
      _working = true;
    });
    try {
      await action();
    } on DioException catch (error) {
      if (_current) {
        final problem = ApiException.fromDioException(error);
        _message = problem.statusCode == 404
            ? 'Billing is unavailable on this server.'
            : error.response?.data is String
            ? 'Billing is temporarily unavailable. Try again.'
            : problem.message;
      }
    } finally {
      if (_current) setState(() => _working = false);
    }
  }

  Future<void> _load({CancelToken? cancelToken}) async {
    final api = await ApiClient.getInstance();
    final response = await api.get<Map<String, dynamic>>(
      _endpoint,
      cancelToken: cancelToken,
    );
    if (!mounted ||
        SessionScope.generation != _session ||
        cancelToken?.isCancelled == true) {
      return;
    }
    setState(() => _data = response.data);
    if (_data?['available'] case final int available) {
      RecruiterCreditScope.update(context, available);
    }
    if (_pendingOrder case {'id': final String pendingId}) {
      final orders = _data?['orders'] as List? ?? const [];
      for (final order in orders.cast<Map<String, dynamic>>()) {
        if (order['id'] == pendingId && order['status'] == 'paid') {
          _confirmOrder(order);
          break;
        }
      }
    }
  }

  Future<void> _orderAction({String? id, required bool checkout}) async {
    final api = await ApiClient.getInstance();
    final path = id == null
        ? _endpoint
        : '${_endpoint}orders/$id/${checkout ? 'checkout' : 'confirm'}/';
    final response = await api.post<Map<String, dynamic>>(
      path,
      data: id == null ? {'pack': _selected!['id']} : null,
    );
    if (!mounted || SessionScope.generation != _session) return;
    final data = response.data!;
    final order = data['order'] as Map<String, dynamic>;
    if (order['status'] == 'paid') {
      _confirmOrder(order);
      if (data['available'] case final int available) {
        _data = {
          ...?_data,
          'available': available,
          'reserved': data['reserved'],
        };
        RecruiterCreditScope.update(context, available);
      }
    } else if (checkout) {
      final uri = Uri.tryParse(data['checkout_url'] as String? ?? '');
      if (uri != null &&
          uri.scheme == 'https' &&
          uri.host == 'sandbox.api.getsafepay.com') {
        _select(null, clearStatus: false);
        setState(() {
          _checkout = uri;
          _pendingOrder = order;
        });
        await _openCheckout(uri);
      } else {
        _select(null, clearStatus: false);
        _message = 'Checkout could not be opened. Check your purchase history.';
      }
    } else {
      _message = 'Payment is still pending. Complete checkout and check again.';
    }
    if (!_current) return;
    await _load();
  }

  void _confirmOrder(Map<String, dynamic> order) {
    _select(null);
    setState(() => _confirmedOrder = order);
  }

  Future<void> _openCheckout(Uri uri) async {
    try {
      if (await launchUrl(
        uri,
        mode: LaunchMode.externalApplication,
        webOnlyWindowName: '_blank',
      )) {
        return;
      }
    } on Exception {
      // Keep the checkout link available so it can be opened again.
    }
    if (_current) {
      setState(() => _message = 'Select Open Safepay Checkout to continue.');
    }
  }

  void _select(Map<String, dynamic>? pack, {bool clearStatus = true}) {
    if (_scroll.hasClients) _scroll.jumpTo(0);
    setState(() {
      _selected = pack;
      _pendingOrder = null;
      _confirmedOrder = null;
      _checkout = null;
      if (clearStatus) _message = null;
    });
  }

  String _amount(
    Map<String, dynamic> row, {
    bool perCredit = false,
    bool includeCurrency = true,
  }) {
    final total = row['amount_minor'] as int;
    final minor = perCredit ? (total / (row['credits'] as int)).round() : total;
    final whole = MaterialLocalizations.of(context).formatDecimal(minor ~/ 100);
    final cents = minor % 100;
    return "${includeCurrency ? "${row['currency']} " : ''}$whole${cents == 0 ? '' : '.${cents.toString().padLeft(2, '0')}'}";
  }

  TextStyle _type(
    double size, {
    FontWeight weight = FontWeight.w500,
    Color? color,
    double height = 1.55,
    double spacing = 0,
  }) => TextStyle(
    fontFamily: 'Plus Jakarta Sans',
    fontFeatures: const [FontFeature.tabularFigures()],
    fontSize: size,
    fontWeight: weight,
    fontVariations: [FontVariation('wght', weight.value.toDouble())],
    color: color ?? _ink,
    height: height,
    letterSpacing: spacing,
  );

  Widget _panel(Widget child, {EdgeInsetsGeometry padding = EdgeInsets.zero}) =>
      Container(
        padding: padding,
        decoration: BoxDecoration(
          color: context.themeSurface(const Color(0xF2FFFFFF)),
          border: Border.all(color: _edge),
          borderRadius: BorderRadius.circular(20),
          boxShadow: _panelShadow,
        ),
        child: child,
      );

  Widget _symbol(String icon, {double size = 46, Color? tint, Color? color}) =>
      Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: tint ?? _tint,
          borderRadius: BorderRadius.circular(size == 36 ? 11 : 14),
        ),
        child: Center(
          child: _glyph(icon, size == 36 ? 19 : 23, color ?? _blue),
        ),
      );

  Widget _action(
    String label,
    VoidCallback? onPressed, {
    String? icon,
    bool leading = false,
    bool primary = false,
    bool pack = false,
    double height = 44,
  }) {
    final color = primary || pack ? Colors.white : _ink;
    final radius = BorderRadius.circular(pack ? 99 : 12);
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: radius,
        gradient: primary && onPressed != null ? _primaryGradient : null,
        boxShadow: onPressed == null || (pack && !primary)
            ? null
            : primary
            ? const [
                BoxShadow(
                  color: Color(0xB32E4FE0),
                  blurRadius: 24,
                  spreadRadius: -12,
                  offset: Offset(0, 8),
                ),
              ]
            : const [
                BoxShadow(
                  color: Color(0x0D26334D),
                  blurRadius: 2,
                  offset: Offset(0, 1),
                ),
              ],
      ),
      child: OutlinedButton(
        onPressed: onPressed,
        style: OutlinedButton.styleFrom(
          foregroundColor: color,
          backgroundColor: primary
              ? Colors.transparent
              : pack
              ? const Color(0xFF1B2740)
              : _surface,
          disabledBackgroundColor: _tint,
          textStyle: _type(pack ? 15 : 14, weight: FontWeight.w700),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          minimumSize: Size(0, height),
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          side: BorderSide(
            color: primary
                ? const Color(0xFF2E4FE0)
                : pack
                ? const Color(0xFF1B2740)
                : _edge,
          ),
          shape: RoundedRectangleBorder(borderRadius: radius),
        ),
        child: Wrap(
          alignment: WrapAlignment.center,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 8,
          children: [
            if (leading && icon != null) _glyph(icon, 16, color),
            Text(label, textAlign: TextAlign.center),
            if (!leading && icon != null) _glyph(icon, 16, color),
          ],
        ),
      ),
    );
  }

  Widget _heading(String title, String description, double viewport) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Semantics(
        header: true,
        child: Text(
          title,
          style: _type(
            (viewport * .024).clamp(24.0, 30.0),
            weight: FontWeight.w800,
            height: 1.15,
            spacing: -1.05,
          ),
        ),
      ),
      const SizedBox(height: 4),
      Text(
        description,
        style: _type(14.5, color: _muted, weight: FontWeight.w400),
      ),
    ],
  );

  Widget _sectionTitle(String title) => Semantics(
    header: true,
    child: Text(
      title,
      style: _type(19, weight: FontWeight.w800, height: 1.3, spacing: -.38),
    ),
  );

  Widget _columns(
    Widget first,
    Widget second, {
    required bool stacked,
    int left = 3,
    int right = 2,
  }) => stacked
      ? Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [first, const SizedBox(height: 18), second],
        )
      : Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(flex: left, child: first),
            const SizedBox(width: 18),
            Expanded(flex: right, child: second),
          ],
        );

  Widget _notice(String text, {String? icon}) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(12),
      border: Border.all(color: context.themeOutline(const Color(0xFFD3DEFB))),
      gradient: LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [
          context.themeSurface(const Color(0xFFEEF3FE)),
          context.themeSurface(const Color(0xFFF4F1FE)),
        ],
      ),
    ),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (icon != null) ...[
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: _glyph(icon, 18, _blue),
          ),
          const SizedBox(width: 10),
        ],
        Expanded(
          child: Text(
            text,
            style: _type(
              13.5,
              color: context.themeForeground(const Color(0xFF294986)),
            ),
          ),
        ),
      ],
    ),
  );

  Widget _back(String label, VoidCallback onPressed) => Align(
    alignment: Alignment.centerLeft,
    child: TextButton.icon(
      onPressed: _working ? null : onPressed,
      style: TextButton.styleFrom(
        foregroundColor: _blue,
        padding: const EdgeInsets.symmetric(vertical: 4),
        minimumSize: const Size(0, 28),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        textStyle: _type(13.5, weight: FontWeight.w700),
      ),
      icon: _glyph('back', 16, _blue),
      label: Text(label),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final data = _data;
    final pack = _selected;
    final pending = _pendingOrder;
    final confirmed = _confirmedOrder;
    final packs = (data?['packs'] as List?)?.cast<Map<String, dynamic>>() ?? [];
    final orders =
        (data?['orders'] as List?)?.cast<Map<String, dynamic>>() ?? [];
    final names = {
      for (final item in packs) item['id'] as String: item['name'] as String,
    };
    final viewport = MediaQuery.sizeOf(context).width;
    final inset = viewport <= 650 ? 15.0 : (viewport * .024).clamp(16.0, 36.0);
    final title = pack == null ? 'Billing & credits' : 'Review purchase';
    final base = context.themeCanvas(const Color(0xFFF6F8FE));
    return DefaultTextStyle.merge(
      style: const TextStyle(
        fontFamily: 'Plus Jakarta Sans',
        fontFeatures: [FontFeature.tabularFigures()],
      ),
      child: Column(
        children: [
          if (pending != null)
            _checkoutHeader(viewport)
          else if (confirmed == null)
            RecruiterTopBar(
              pageTitle: title,
              mobileTitle: pack == null ? 'Billing' : title,
            ),
          Expanded(
            child: ColoredBox(
              color: base,
              child: CustomPaint(
                painter: _BillingCanvasPainter(dark: context.isDarkTheme),
                child: LayoutBuilder(
                  builder: (context, frame) {
                    final stackReview =
                        viewport <= 650 ||
                        frame.maxWidth - 2 * inset < 560 ||
                        MediaQuery.textScalerOf(context).scale(14) > 18;
                    return SingleChildScrollView(
                      controller: _scroll,
                      padding: EdgeInsets.fromLTRB(
                        inset,
                        confirmed != null
                            ? (viewport <= 650 ? 28 : 82)
                            : pending != null
                            ? (viewport <= 650 ? 26 : 40)
                            : viewport <= 650
                            ? 22
                            : 18,
                        inset,
                        28,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (pack == null &&
                              pending == null &&
                              confirmed == null)
                            _plansHeading(data, viewport),
                          if (_working) ...[
                            const SizedBox(height: 8),
                            const LinearProgressIndicator(),
                            const SizedBox(height: 14),
                          ],
                          if (_message case final message?
                              when pending == null) ...[
                            const SizedBox(height: 14),
                            Semantics(
                              liveRegion: true,
                              child: _notice(message),
                            ),
                            const SizedBox(height: 14),
                          ],
                          if (confirmed != null)
                            _receipt(confirmed, viewport)
                          else if (pending != null)
                            _payment(
                              pending,
                              names[pending['pack']] ?? 'Interview pack',
                              viewport,
                              stacked: stackReview,
                            )
                          else if (pack != null)
                            _review(pack, viewport, stackReview)
                          else if (data != null) ...[
                            const SizedBox(height: 14),
                            if (packs.isNotEmpty) ...[
                              _pricing(packs, viewport),
                              const SizedBox(height: 24),
                            ],
                            _columns(
                              _history(orders, names),
                              _howCreditsWork(),
                              stacked: viewport <= 1180 || frame.maxWidth < 750,
                            ),
                          ] else if (!_working)
                            Align(
                              alignment: Alignment.centerLeft,
                              child: _action(
                                'Refresh balance',
                                () => _run(_load),
                              ),
                            ),
                        ],
                      ),
                    );
                  },
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
