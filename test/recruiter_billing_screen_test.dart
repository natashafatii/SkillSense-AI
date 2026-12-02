import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:skillsense_ai/screens/hr/recruiter_billing_screen.dart';
import 'package:skillsense_ai/services/api_client.dart';

void main() {
  setUpAll(() async {
    final font = FontLoader('Plus Jakarta Sans')
      ..addFont(rootBundle.load('assets/fonts/PlusJakartaSans.ttf'));
    await font.load();
  });

  Finder packPrice(String amount, String unit) => find.byWidgetPredicate(
    (widget) => widget is Text && widget.semanticsLabel == 'PKR $amount $unit',
  );

  testWidgets('checks a pending test payment and refreshes recruiter credits', (
    tester,
  ) async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    const launchChannel = MethodChannel('plugins.flutter.io/url_launcher');
    const windowsLaunchChannel = BasicMessageChannel<Object?>(
      'dev.flutter.pigeon.url_launcher_windows.UrlLauncherApi.launchUrl',
      StandardMessageCodec(),
    );
    messenger.setMockMethodCallHandler(launchChannel, (_) async => true);
    messenger.setMockDecodedMessageHandler(
      windowsLaunchChannel,
      (_) async => [true],
    );
    addTearDown(() {
      messenger.setMockMethodCallHandler(launchChannel, null);
      messenger.setMockDecodedMessageHandler(windowsLaunchChannel, null);
    });
    SharedPreferences.setMockInitialValues({});
    ApiClient.reset();
    ApiClient.setTokenSupplier(() async => 'test-token');
    addTearDown(() {
      ApiClient.reset();
      ApiClient.setTokenSupplier(() async => null);
    });
    tester.view.physicalSize = const Size(800, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    const order = {
      'id': 'demo-order',
      'pack': 'starter',
      'credits': 10,
      'currency': 'PKR',
      'amount_minor': 299900,
      'created_at': '2026-12-02T12:00:00Z',
    };
    const packs = [
      {
        'id': 'starter',
        'name': 'Starter',
        'credits': 15,
        'currency': 'PKR',
        'amount_minor': 299900,
        'description': 'For one role.',
      },
      {
        'id': 'hiring',
        'name': 'Hiring',
        'credits': 35,
        'currency': 'PKR',
        'amount_minor': 579900,
        'description': 'For several roles.',
      },
      {
        'id': 'volume',
        'name': 'Volume',
        'credits': 65,
        'currency': 'PKR',
        'amount_minor': 999900,
        'description': 'For larger rounds.',
      },
    ];
    var verified = false;
    var delayBillingRefresh = false;
    var billingReads = 0;
    var availableBeforePayment = 0;
    String? selectedPack;
    final dio = await ApiClient.getInstance();
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (request, handler) async {
          if (request.path == '/billing/demo/' && request.method == 'POST') {
            selectedPack = (request.data as Map)['pack'] as String;
          } else if (request.method == 'POST') {
            expect(request.path, '/billing/demo/orders/demo-order/confirm/');
            verified = true;
          } else if (request.path == '/billing/demo/') {
            billingReads++;
            if (delayBillingRefresh) {
              await Future<void>.delayed(const Duration(seconds: 12));
            }
          }
          final currentOrder = {
            ...order,
            'status': verified ? 'paid' : 'pending',
          };
          handler.resolve(
            Response(
              requestOptions: request,
              statusCode: 200,
              data: {
                'packs': packs,
                'checkout_ready': true,
                'available': verified ? 9 : availableBeforePayment,
                'reserved': verified ? 1 : 0,
                'order': currentOrder,
                'orders': [currentOrder],
                if (request.method == 'POST' &&
                    request.path == '/billing/demo/')
                  'checkout_url':
                      'https://sandbox.api.getsafepay.com/checkout/test',
              },
            ),
          );
        },
      ),
    );
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: RecruiterBillingScreen())),
    );
    await tester.pumpAndSettle();
    for (final width in [320.0, 390.0, 1024.0, 1440.0]) {
      tester.view.physicalSize = Size(width, 1000);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: 'Viewport width $width');
      expect(find.text('Choose your interview pack'), findsOneWidget);
    }
    tester.view.physicalSize = const Size(800, 1000);
    await tester.pumpAndSettle();
    expect(packPrice('2,999', 'one time'), findsOneWidget);
    expect(packPrice('5,799', 'one time'), findsOneWidget);
    expect(packPrice('9,999', 'one time'), findsOneWidget);
    expect(find.text('15 interview credits'), findsOneWidget);
    expect(find.text('35 interview credits'), findsOneWidget);
    expect(find.text('65 interview credits'), findsOneWidget);
    final unitPricing = find.text('Price per credit');
    await tester.ensureVisible(unitPricing);
    await tester.tap(unitPricing);
    await tester.pumpAndSettle();
    expect(packPrice('199.93', 'per credit'), findsOneWidget);
    expect(packPrice('165.69', 'per credit'), findsOneWidget);
    expect(packPrice('153.83', 'per credit'), findsOneWidget);
    expect(find.text('PKR 5,799 total for 35 credits'), findsOneWidget);
    expect(find.text('Test mode · No money will be charged'), findsNothing);

    Future<void> returnToBilling() async {
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump(Duration.zero);
    }

    final readsBeforeResume = billingReads;
    delayBillingRefresh = true;
    availableBeforePayment = 6;
    await returnToBilling();
    await returnToBilling();
    expect(billingReads, readsBeforeResume + 1);
    expect(find.byType(LinearProgressIndicator), findsNothing);
    expect(packPrice('199.93', 'per credit'), findsOneWidget);
    final chooseStarter = find.widgetWithText(OutlinedButton, 'Choose Starter');
    expect(tester.widget<OutlinedButton>(chooseStarter).onPressed, isNotNull);
    await tester.pump(const Duration(seconds: 12));
    await tester.pumpAndSettle();
    expect(find.text('6'), findsOneWidget);
    delayBillingRefresh = false;

    final check = find.text('Check payment');
    await tester.ensureVisible(check);
    await tester.tap(check);
    await tester.pumpAndSettle();
    expect(verified, isTrue);
    expect(find.text('Payment confirmed'), findsOneWidget);
    expect(find.text('9 available · 1 reserved'), findsOneWidget);
    await tester.tap(find.text('Back to billing'));
    await tester.pumpAndSettle();
    expect(find.text('9'), findsOneWidget);
    expect(find.text('Reserved  1', findRichText: true), findsOneWidget);
    expect(find.text('Check payment'), findsNothing);
    final hiring = find.text('Choose Hiring');
    await tester.ensureVisible(hiring);
    await tester.tap(hiring);
    await tester.pumpAndSettle();
    expect(find.text('Hiring interview pack'), findsOneWidget);
    expect(find.text('PKR 5,799'), findsOneWidget);
    final checkout = find.text('Continue to Safepay');
    await tester.ensureVisible(checkout);
    verified = false;
    await tester.tap(checkout);
    await tester.pumpAndSettle();
    expect(selectedPack, 'hiring');
    expect(find.text('Checkout'), findsOneWidget);
    expect(find.text('Open Safepay Checkout'), findsOneWidget);
    expect(find.text('Payment confirmed'), findsNothing);
    verified = true;
    await returnToBilling();
    await tester.pumpAndSettle();
    expect(find.text('Payment confirmed'), findsOneWidget);
    expect(find.text('9 available · 1 reserved'), findsOneWidget);
  });
}
