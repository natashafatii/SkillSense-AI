part of 'recruiter_billing_screen.dart';

extension _BillingPaymentViews on _RecruiterBillingScreenState {
  Widget _checkoutHeader(double viewport) => Container(
    constraints: const BoxConstraints(minHeight: 64),
    padding: EdgeInsets.symmetric(
      horizontal: (viewport * .05).clamp(17.0, 66.0),
    ),
    decoration: BoxDecoration(
      color: _surface.withValues(alpha: .85),
      border: Border(bottom: BorderSide(color: _edge)),
    ),
    child: Row(
      children: [
        SvgPicture.asset(
          'assets/images/logo.svg',
          width: 30,
          height: 30,
          excludeFromSemantics: true,
        ),
        const SizedBox(width: 12),
        Text('SkillSense', style: _type(16, weight: FontWeight.w800)),
      ],
    ),
  );

  Widget _payment(
    Map<String, dynamic> order,
    String name,
    double viewport, {
    required bool stacked,
  }) {
    final inset = EdgeInsets.all(viewport <= 650 ? 20 : 26);
    final uri = _checkout;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 956),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _back('Back to billing', () => _select(null)),
            const SizedBox(height: 10),
            _heading(
              'Checkout',
              'Complete your payment on Safepay, then return to SkillSense to check its status.',
              viewport,
            ),
            const SizedBox(height: 14),
            _steps(2),
            const SizedBox(height: 20),
            _columns(
              _panel(
                Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _sectionTitle('SkillSense order'),
                    const SizedBox(height: 16),
                    _fact('Pack', "$name · ${order['credits']} credits"),
                    const SizedBox(height: 13),
                    Divider(color: _edge, height: 1),
                    const SizedBox(height: 14),
                    _fact('Total', _amount(order), total: true),
                  ],
                ),
                padding: inset,
              ),
              _panel(
                Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _sectionTitle('Card payment'),
                    const SizedBox(height: 16),
                    _notice(
                      'Safepay securely collects your payment details.',
                      icon: 'card',
                    ),
                    if (_message case final message?) ...[
                      const SizedBox(height: 14),
                      Semantics(
                        liveRegion: true,
                        child: Text(message, style: _type(13.5, color: _muted)),
                      ),
                    ],
                    const SizedBox(height: 18),
                    _action(
                      'Open Safepay Checkout',
                      _working || uri == null ? null : () => _openCheckout(uri),
                      primary: true,
                      icon: 'lock',
                      leading: true,
                    ),
                    const SizedBox(height: 6),
                    TextButton(
                      onPressed: _working
                          ? null
                          : () => _run(
                              () => _orderAction(
                                id: order['id'] as String,
                                checkout: false,
                              ),
                            ),
                      style: TextButton.styleFrom(
                        foregroundColor: _blue,
                        textStyle: _type(13.5, weight: FontWeight.w700),
                      ),
                      child: const Text('Check payment'),
                    ),
                  ],
                ),
                padding: inset,
              ),
              stacked: stacked,
              left: 9,
              right: 11,
            ),
          ],
        ),
      ),
    );
  }

  Widget _receipt(Map<String, dynamic> order, double viewport) => Center(
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 596),
      child: _panel(
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Align(
              alignment: Alignment.centerLeft,
              child: _symbol(
                'check',
                tint: context.themeSurface(const Color(0xFFDDF5EA)),
                color: context.themeForeground(const Color(0xFF0B7D59)),
              ),
            ),
            const SizedBox(height: 14),
            _heading(
              'Payment confirmed',
              "${order['credits']} credits were added.",
              viewport,
            ),
            const SizedBox(height: 16),
            _notice(
              "${_data?['available'] ?? 0} available · ${_data?['reserved'] ?? 0} reserved",
            ),
            const SizedBox(height: 20),
            Align(
              alignment: Alignment.centerLeft,
              child: _action(
                'Back to billing',
                () => _select(null),
                primary: true,
              ),
            ),
          ],
        ),
        padding: const EdgeInsets.all(30),
      ),
    ),
  );
  Widget _fact(String label, String value, {bool total = false}) {
    final size = total ? 18.0 : 14.5;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Text(
            label,
            style: _type(
              size,
              color: total ? _ink : _muted,
              weight: total ? FontWeight.w800 : FontWeight.w400,
            ),
          ),
        ),
        const SizedBox(width: 14),
        Flexible(
          child: Text(
            value,
            textAlign: TextAlign.end,
            style: _type(
              size,
              weight: total ? FontWeight.w800 : FontWeight.w700,
            ),
          ),
        ),
      ],
    );
  }

  Widget _steps(int active) => Semantics(
    label: 'Checkout progress, step ${active + 1} of 3',
    child: Wrap(
      spacing: 10,
      runSpacing: 8,
      children: [
        for (final (index, label) in const [
          'Choose pack',
          'Review',
          'Pay',
        ].indexed)
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 29,
                height: 29,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: index < active ? const Color(0xFF3E6FF0) : _surface,
                  border: Border.all(
                    width: 1.5,
                    color: index <= active
                        ? const Color(0xFF3E6FF0)
                        : context.themeOutline(const Color(0xFFC2CCE0)),
                  ),
                ),
                child: index < active
                    ? _glyph('check', 15, Colors.white)
                    : Text(
                        '${index + 1}',
                        style: _type(
                          12.5,
                          weight: FontWeight.w700,
                          color: index == active ? _blue : _faint,
                        ),
                      ),
              ),
              const SizedBox(width: 9),
              Text(
                label,
                style: _type(
                  13.5,
                  weight: FontWeight.w600,
                  color: index < active
                      ? _ink
                      : index == active
                      ? _blue
                      : _faint,
                ),
              ),
              if (index < 2) ...[
                const SizedBox(width: 15),
                Container(width: 30, height: 2, color: _edge),
              ],
            ],
          ),
      ],
    ),
  );

  Widget _review(Map<String, dynamic> pack, double viewport, bool stacked) {
    final inset = EdgeInsets.all(viewport <= 650 ? 20 : 26);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _back('Back to packs', () => _select(null)),
        const SizedBox(height: 10),
        _heading(
          'Review purchase',
          'Check the credit pack and total before you continue.',
          viewport,
        ),
        const SizedBox(height: 14),
        _steps(1),
        const SizedBox(height: 20),
        _columns(
          _panel(
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _symbol('wallet'),
                const SizedBox(height: 12),
                _sectionTitle("${pack['name']} interview pack"),
                const SizedBox(height: 5),
                Text(
                  "${pack['credits']} credits added after payment verification.",
                  style: _type(14.5, color: _muted, weight: FontWeight.w400),
                ),
                const SizedBox(height: 16),
                _notice(
                  'Safepay hosts checkout. Return to SkillSense to see your updated credit balance.',
                  icon: 'lock',
                ),
              ],
            ),
            padding: inset,
          ),
          _panel(
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _sectionTitle('Order summary'),
                const SizedBox(height: 16),
                _fact('Interview credits', "${pack['credits']}"),
                const SizedBox(height: 13),
                _fact('Payment', 'One time'),
                const SizedBox(height: 13),
                Divider(color: _edge, height: 1),
                const SizedBox(height: 14),
                _fact('Total', _amount(pack), total: true),
                const SizedBox(height: 18),
                _action(
                  'Continue to Safepay',
                  _working || !_ready
                      ? null
                      : () => _run(() => _orderAction(checkout: true)),
                  icon: 'arrow',
                  primary: true,
                ),
                if (!_ready)
                  Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: Text(
                      'Checkout is unavailable until Safepay is configured.',
                      style: _type(13.5, color: _muted),
                    ),
                  ),
              ],
            ),
            padding: inset,
          ),
          stacked: stacked,
          left: 13,
          right: 10,
        ),
      ],
    );
  }
}
