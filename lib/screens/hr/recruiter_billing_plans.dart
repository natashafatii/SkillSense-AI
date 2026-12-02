part of 'recruiter_billing_screen.dart';

const _highlights = {
  'starter': [
    'Review prepared interview questions',
    'Let candidates book their own time',
    'View standard evaluation reports',
  ],
  'hiring': [
    'Invite candidates across several roles',
    'See booked interviews in one calendar',
    'Review evaluations by candidate',
  ],
  'volume': [
    'Invite larger shortlists to self-book',
    'Filter the interview calendar by job',
    'Review evaluations for each interview',
  ],
};

extension _BillingPlans on _RecruiterBillingScreenState {
  void _jumpToHistory() {
    final history = _historyKey.currentContext;
    if (history != null) {
      Scrollable.ensureVisible(
        history,
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 220),
      );
    }
  }

  Widget _balance(Map<String, dynamic> data) {
    final available = (data['available'] as int? ?? 0);
    final reserved = (data['reserved'] as int? ?? 0);
    final total = available + reserved;
    const mint = Color(0xFF34C79A);
    const amber = Color(0xFFF5B94A);

    Widget segment(Color color, int flex) => Expanded(
      flex: flex,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(9),
        ),
      ),
    );

    Widget legend(String label, int value, Color color) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        DecoratedBox(
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          child: const SizedBox.square(dimension: 9),
        ),
        const SizedBox(width: 8),
        Flexible(
          child: Text.rich(
            TextSpan(
              text: label,
              children: [
                TextSpan(
                  text: '  $value',
                  style: _type(12, weight: FontWeight.w800),
                ),
              ],
            ),
            style: _type(12, weight: FontWeight.w600, color: _muted),
          ),
        ),
      ],
    );

    return Semantics(
      label:
          'Available: $available. Reserved: $reserved. Used: ${data['used'] ?? 0}.',
      excludeSemantics: true,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        decoration: BoxDecoration(
          color: _surface,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: _edge),
          boxShadow: _panelShadow,
        ),
        child: Wrap(
          spacing: 14,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            _symbol('wallet', size: 36),
            Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Available credits',
                  style: _type(12, weight: FontWeight.w600, color: _faint),
                ),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.baseline,
                  textBaseline: TextBaseline.alphabetic,
                  children: [
                    Text(
                      '$available',
                      style: _type(
                        26,
                        weight: FontWeight.w800,
                        height: 1,
                        spacing: -1.04,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        'interview credits',
                        style: _type(
                          12.5,
                          weight: FontWeight.w600,
                          color: _muted,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
            SizedBox(
              width: 150,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    height: 7,
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (total <= 0)
                          segment(
                            context.themeSurface(const Color(0xFFE3E9F7)),
                            1,
                          ),
                        if (available > 0) segment(mint, available),
                        if (available > 0 && reserved > 0)
                          const SizedBox(width: 4),
                        if (reserved > 0) segment(amber, reserved),
                      ],
                    ),
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 14,
                    runSpacing: 4,
                    children: [
                      legend('Available', available, mint),
                      legend('Reserved', reserved, amber),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _packCard(
    Map<String, dynamic> pack,
    Map<String, dynamic> baseline, {
    required bool stacked,
    required double viewport,
  }) {
    final id = pack['id'];
    final featured = id == 'hiring';
    final discount =
        (100 *
                (1 -
                    (pack['amount_minor'] as int) *
                        (baseline['credits'] as int) /
                        ((baseline['amount_minor'] as int) *
                            (pack['credits'] as int))))
            .round();
    final name = pack['name'] as String;
    final amount = _amount(pack, perCredit: _perCredit, includeCurrency: false);
    final currency = pack['currency'] as String;
    final green = context.themeForeground(const Color(0xFF0B7D59));
    final mint = context.themeSurface(const Color(0xFFDDF5EA));
    final unit = '${_amount(pack, perCredit: true)} per credit';
    final features = [
      ("${pack['credits']} interview credits", true),
      (discount > 0 ? '$unit, save $discount%' : unit, false),
      if (id == 'hiring') ('Everything in Starter, plus', true),
      if (id == 'volume') ('Everything in Hiring, plus', true),
      for (final text in _highlights[id] ?? const <String>[]) (text, false),
    ];

    Widget badge(String label, {required bool emphasized}) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 5),
      decoration: BoxDecoration(
        color: emphasized ? null : mint,
        gradient: emphasized ? _primaryGradient : null,
        borderRadius: BorderRadius.circular(99),
        boxShadow: emphasized
            ? const [
                BoxShadow(
                  color: Color(0xCC2E4FE0),
                  blurRadius: 18,
                  spreadRadius: -8,
                  offset: Offset(0, 8),
                ),
              ]
            : null,
      ),
      child: Text(
        label,
        textAlign: TextAlign.center,
        style: _type(
          12.5,
          weight: FontWeight.w700,
          color: emphasized ? Colors.white : green,
        ),
      ),
    );

    final card = Stack(
      clipBehavior: Clip.none,
      children: [
        Container(
          decoration: BoxDecoration(
            color: featured ? null : _surface,
            gradient: featured
                ? LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      context.themeSurface(const Color(0xFFF3F6FF)),
                      _surface,
                    ],
                    stops: const [0, .52],
                  )
                : null,
            borderRadius: BorderRadius.circular(24),
            border: Border.all(
              color: featured ? const Color(0xFF7C9BFF) : _surface,
              width: featured ? 2 : 1,
            ),
            boxShadow: [
              BoxShadow(
                color: featured
                    ? const Color(0xD93E6FF0)
                    : const Color(0x9928328C),
                blurRadius: featured ? 66 : 54,
                spreadRadius: -34,
                offset: Offset(0, featured ? 38 : 26),
              ),
            ],
          ),
          padding: EdgeInsets.fromLTRB(
            viewport <= 1100 ? 22 : 26,
            22,
            viewport <= 1100 ? 22 : 26,
            viewport <= 1100 ? 22 : 20,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                name,
                textAlign: TextAlign.center,
                style: _type(21, weight: FontWeight.w800),
              ),
              const SizedBox(height: 2),
              Text(
                pack['description'] as String,
                textAlign: TextAlign.center,
                style: _type(14.5, color: _muted, weight: FontWeight.w400),
              ),
              const SizedBox(height: 10),
              Text.rich(
                TextSpan(
                  children: [
                    TextSpan(
                      text: '$currency  ',
                      style: _type(17, color: _blue, weight: FontWeight.w700),
                    ),
                    TextSpan(
                      text: amount,
                      style: _type(
                        (viewport * .034).clamp(36.0, 46.0),
                        weight: FontWeight.w800,
                        height: 1,
                        spacing: -2,
                      ),
                    ),
                    TextSpan(
                      text: _perCredit ? '  per credit' : '  one time',
                      style: _type(14, color: _faint, weight: FontWeight.w600),
                    ),
                  ],
                ),
                textAlign: TextAlign.center,
                semanticsLabel:
                    '$currency $amount ${_perCredit ? 'per credit' : 'one time'}',
              ),
              const SizedBox(height: 4),
              Wrap(
                alignment: WrapAlignment.center,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 8,
                runSpacing: 4,
                children: [
                  Text(
                    _perCredit
                        ? "${_amount(pack)} total for ${pack['credits']} credits"
                        : unit,
                    style: _type(14, color: _muted),
                    textAlign: TextAlign.center,
                  ),
                  if (discount > 0)
                    DecoratedBox(
                      decoration: BoxDecoration(
                        color: mint,
                        borderRadius: BorderRadius.circular(99),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 2,
                        ),
                        child: Text(
                          'Save $discount%',
                          style: _type(
                            12.5,
                            weight: FontWeight.w700,
                            color: green,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 14),
              Divider(color: _edge, height: 1),
              const SizedBox(height: 12),
              Text('Features', style: _type(13, weight: FontWeight.w800)),
              const SizedBox(height: 10),
              for (var index = 0; index < features.length; index++) ...[
                if (index > 0) const SizedBox(height: 8),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: _glyph('check', 17, green),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        features[index].$1,
                        style: _type(
                          14,
                          height: 1.4,
                          weight: features[index].$2
                              ? FontWeight.w800
                              : FontWeight.w500,
                          color: features[index].$2
                              ? _ink
                              : context.themeForeground(
                                  const Color(0xFF2E3B57),
                                ),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
              if (!stacked) const Spacer(),
              const SizedBox(height: 18),
              _action(
                'Choose $name',
                _working ? null : () => _select(pack),
                icon: 'arrow',
                primary: featured,
                pack: true,
                height: 46,
              ),
            ],
          ),
        ),
        if (featured || id == 'volume')
          Positioned(
            top: -15,
            left: 6,
            right: 6,
            child: Align(
              alignment: Alignment.topCenter,
              child: badge(
                featured ? 'Recommended for you' : 'Most interview credits',
                emphasized: featured,
              ),
            ),
          ),
      ],
    );
    return featured && !stacked
        ? Transform.translate(offset: const Offset(0, -8), child: card)
        : card;
  }

  Widget _pricing(List<Map<String, dynamic>> packs, double viewport) {
    final narrow = viewport <= 650;
    final inset = narrow ? 16.0 : (viewport * .04).clamp(18.0, 64.0);
    final radius = BorderRadius.circular(narrow ? 26 : 28);
    Widget toggle(String label, bool value) {
      final selected = _perCredit == value;
      return Semantics(
        selected: selected,
        child: TextButton(
          style: TextButton.styleFrom(
            minimumSize: const Size(0, 36),
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            padding: EdgeInsets.symmetric(horizontal: narrow ? 16 : 26),
            foregroundColor: selected ? _surface : _muted,
            backgroundColor: selected ? _ink : null,
            shape: const StadiumBorder(),
            textStyle: _type(14, weight: FontWeight.w700),
          ),
          onPressed: () => _showUnitPrice(value),
          child: Text(label, textAlign: TextAlign.center),
        ),
      );
    }

    return DecoratedBox(
      decoration: BoxDecoration(borderRadius: radius, boxShadow: _panelShadow),
      child: ClipRRect(
        borderRadius: radius,
        child: CustomPaint(
          painter: _BillingStagePainter(
            dark: context.isDarkTheme,
            radius: narrow ? 26 : 28,
          ),
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              inset + 1,
              narrow ? 45 : 31,
              inset + 1,
              narrow ? 41 : 27,
            ),
            child: Column(
              children: [
                Semantics(
                  header: true,
                  child: Text(
                    'Choose your interview pack',
                    textAlign: TextAlign.center,
                    style: _type(
                      (viewport * .026).clamp(24.0, 32.0),
                      weight: FontWeight.w800,
                      height: 1.12,
                      spacing: -1.1,
                    ),
                  ),
                ),
                const SizedBox(height: 6),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 560),
                  child: Text(
                    'One credit funds one interview booking. Hiring and Volume both cost less per credit than Starter.',
                    textAlign: TextAlign.center,
                    style: _type(15, color: _muted, weight: FontWeight.w400),
                  ),
                ),
                const SizedBox(height: 14),
                Container(
                  padding: const EdgeInsets.all(4),
                  decoration: BoxDecoration(
                    color: _surface.withValues(alpha: .78),
                    borderRadius: BorderRadius.circular(99),
                    boxShadow: const [
                      BoxShadow(
                        color: Color(0x882E3FA0),
                        blurRadius: 26,
                        spreadRadius: -16,
                        offset: Offset(0, 10),
                      ),
                    ],
                  ),
                  child: Wrap(
                    alignment: WrapAlignment.center,
                    spacing: 4,
                    children: [
                      toggle('Total price', false),
                      toggle('Price per credit', true),
                    ],
                  ),
                ),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 1200),
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      final stacked =
                          viewport < 900 ||
                          constraints.maxWidth < packs.length * 162 ||
                          MediaQuery.textScalerOf(context).scale(14) > 18;
                      final gap = viewport <= 1100 ? 14.0 : 22.0;
                      final cards = [
                        for (final pack in packs)
                          _packCard(
                            pack,
                            packs.first,
                            stacked: stacked,
                            viewport: viewport,
                          ),
                      ];
                      return Padding(
                        padding: EdgeInsets.only(top: stacked ? 48 : 34),
                        child: stacked
                            ? Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  for (
                                    var index = 0;
                                    index < cards.length;
                                    index++
                                  ) ...[
                                    if (index > 0) const SizedBox(height: 28),
                                    cards[index],
                                  ],
                                ],
                              )
                            : IntrinsicHeight(
                                child: Row(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    for (
                                      var index = 0;
                                      index < cards.length;
                                      index++
                                    ) ...[
                                      if (index > 0) SizedBox(width: gap),
                                      Expanded(child: cards[index]),
                                    ],
                                  ],
                                ),
                              ),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _plansHeading(Map<String, dynamic>? data, double viewport) => Wrap(
    alignment: WrapAlignment.spaceBetween,
    crossAxisAlignment: WrapCrossAlignment.center,
    spacing: 18,
    runSpacing: 18,
    children: [
      _heading(
        'Billing & credits',
        'Buy interview credits once, then invite candidates to book. Candidates book for free.',
        viewport,
      ),
      if (data != null)
        Wrap(
          spacing: 12,
          runSpacing: 12,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            _balance(data),
            _action(
              'Purchase history',
              _jumpToHistory,
              icon: 'card',
              leading: true,
              height: 52,
            ),
          ],
        ),
    ],
  );

  Widget _howCreditsWork() => _panel(
    Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _sectionTitle('How credits work'),
        for (final (index, (title, detail)) in const [
          (
            'You buy a pack',
            'A one-time purchase. Credits are added once payment is verified.',
          ),
          (
            'A credit is reserved',
            'When you approve a candidate’s questions, one available credit is held for their interview.',
          ),
          (
            'It’s used or released',
            'A confirmed candidate booking uses the reserved credit. Canceling that booking returns the credit.',
          ),
        ].indexed) ...[
          const SizedBox(height: 18),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 32,
                height: 32,
                decoration: BoxDecoration(color: _tint, shape: BoxShape.circle),
                alignment: Alignment.center,
                child: Text(
                  '${index + 1}',
                  style: _type(14.5, color: _blue, weight: FontWeight.w800),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: _type(14.5, weight: FontWeight.w800)),
                    const SizedBox(height: 2),
                    Text(
                      detail,
                      style: _type(14, color: _muted, weight: FontWeight.w400),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ],
      ],
    ),
    padding: const EdgeInsets.all(24),
  );

  Widget _history(
    List<Map<String, dynamic>> orders,
    Map<String, String> names,
  ) => KeyedSubtree(
    key: _historyKey,
    child: _panel(
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
            child: Row(
              children: [
                Expanded(child: _sectionTitle('Purchase history')),
                IconButton(
                  tooltip: 'Refresh balance',
                  onPressed: _working ? null : () => _run(_load),
                  icon: Icon(Icons.refresh_rounded, size: 18, color: _muted),
                  style: IconButton.styleFrom(
                    minimumSize: const Size.square(28),
                    padding: EdgeInsets.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                ),
              ],
            ),
          ),
          Divider(color: _edge, height: 1),
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 6, 24, 10),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 74),
              child: orders.isEmpty
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 22),
                        child: Text(
                          'No orders yet. Your purchases will appear here.',
                          textAlign: TextAlign.center,
                          style: _type(
                            14.5,
                            color: _muted,
                            weight: FontWeight.w400,
                          ),
                        ),
                      ),
                    )
                  : Column(
                      children: [
                        for (final (index, order) in orders.indexed) ...[
                          if (index > 0) Divider(color: _edge, height: 1),
                          _orderRow(order, names),
                        ],
                      ],
                    ),
            ),
          ),
        ],
      ),
    ),
  );

  Widget _orderRow(Map<String, dynamic> order, Map<String, String> names) {
    final paid = order['status'] == 'paid';
    final id = order['id'] as String;
    final date = DateTime.tryParse(order['created_at'] as String? ?? '');
    final facts = "${order['credits']} credits · ${_amount(order)}";
    final title = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          "${names[order['pack']] ?? 'Interview'} pack",
          style: _type(14.5, weight: FontWeight.w700),
        ),
        if (date != null)
          Text(
            MaterialLocalizations.of(context).formatMediumDate(date.toLocal()),
            style: _type(12.5, color: _muted),
          ),
      ],
    );
    final status = DecoratedBox(
      decoration: BoxDecoration(
        color: context.themeSurface(
          paid ? const Color(0xFFDDF5EA) : const Color(0xFFF3F6FC),
        ),
        borderRadius: BorderRadius.circular(99),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 3),
        child: Text(
          paid ? 'Paid' : 'Pending',
          style: _type(
            12.5,
            weight: FontWeight.w700,
            color: paid
                ? context.themeForeground(const Color(0xFF0B7D59))
                : _ink,
          ),
        ),
      ),
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          LayoutBuilder(
            builder: (context, constraints) {
              final stacked =
                  constraints.maxWidth < 390 ||
                  MediaQuery.textScalerOf(context).scale(14) > 18;
              return Row(
                children: [
                  Expanded(
                    flex: 3,
                    child: stacked
                        ? Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              title,
                              Text(facts, style: _type(12.5, color: _muted)),
                            ],
                          )
                        : title,
                  ),
                  const SizedBox(width: 14),
                  if (!stacked) ...[
                    Expanded(
                      flex: 2,
                      child: Text(
                        "${order['credits']} credits",
                        style: _type(14.5, weight: FontWeight.w600),
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      flex: 2,
                      child: Text(
                        _amount(order),
                        style: _type(14.5, weight: FontWeight.w600),
                      ),
                    ),
                    const SizedBox(width: 14),
                  ],
                  status,
                ],
              );
            },
          ),
          if (!paid)
            Wrap(
              children: [
                TextButton(
                  onPressed: _working
                      ? null
                      : () => _run(() => _orderAction(id: id, checkout: false)),
                  child: const Text('Check payment'),
                ),
                TextButton(
                  onPressed: _working || !_ready
                      ? null
                      : () => _run(() => _orderAction(id: id, checkout: true)),
                  child: const Text('Resume checkout'),
                ),
              ],
            ),
        ],
      ),
    );
  }
}
