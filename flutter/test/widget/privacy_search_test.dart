import 'dart:convert';

import 'package:finance_ai/core/services/supabase_web_client.dart';
import 'package:finance_ai/features/chat_ai/presentation/chat_page.dart';
import 'package:finance_ai/features/dashboard/presentation/pages/dashboard_preview_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

String _token(String owner) {
  final payload = base64Url.encode(utf8.encode(jsonEncode({'sub': owner})));
  return 'header.${payload.replaceAll('=', '')}.signature';
}

const _privacyMessage = 'Gráficos ocultos pelo modo de privacidade.';

Finder _searchField(String hint) => find.byWidgetPredicate(
  (widget) => widget is TextField && widget.decoration?.hintText == hint,
);

Future<void> _openDashboard(WidgetTester tester, String token) async {
  tester.view.physicalSize = const Size(1440, 1200);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    MaterialApp(
      home: DashboardPreviewPage(accessToken: token, onSignOut: () async {}),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  final client = SupabaseWebClient.instance;
  final token = _token('test-account');

  setUp(() async {
    FlutterSecureStorage.setMockInitialValues({});
    await client.markAppTourCompleted(token);
    final date = DateTime.now().toIso8601String();
    await client.saveLocalDashboard(token, {
      'entries': [
        {
          'id': 'market',
          'description': 'Compra de mercado',
          'category': 'Alimentação',
          'kind': 'expense',
          'amount': 123.45,
          'date': date,
        },
        {
          'id': 'pharmacy',
          'description': 'Compra de farmácia',
          'category': 'Saúde',
          'kind': 'expense',
          'amount': 43.21,
          'date': date,
        },
      ],
    });
  });

  testWidgets('desktop search opens and filters Movimentações', (tester) async {
    await _openDashboard(tester, token);
    final globalSearch = _searchField('Buscar movimentações');
    final transactionSearch = _searchField('Buscar descrição ou categoria');

    await tester.enterText(globalSearch, ' MERCADO ');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();

    expect(
      tester.widget<TextField>(transactionSearch).controller!.text,
      'MERCADO',
    );
    expect(find.text('Compra de mercado'), findsOneWidget);
    expect(find.text('Compra de farmácia'), findsNothing);

    await tester.enterText(globalSearch, 'saúde');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();

    expect(find.text('Compra de mercado'), findsNothing);
    expect(find.text('Compra de farmácia'), findsOneWidget);

    await tester.enterText(transactionSearch, '');
    await tester.pumpAndSettle();

    expect(find.text('Compra de mercado'), findsOneWidget);
    expect(find.text('Compra de farmácia'), findsOneWidget);
  });

  testWidgets('privacy hides graphs and remembers the account preference', (
    tester,
  ) async {
    await _openDashboard(tester, token);
    expect(find.text('Entradas e saídas'), findsOneWidget);

    await tester.tap(find.byTooltip('Ocultar valores'));
    await tester.pumpAndSettle();

    expect(find.text('Entradas e saídas'), findsNothing);
    expect(find.text(_privacyMessage), findsOneWidget);
    expect(await client.loadPrivacyPreference(token), isTrue);
    expect(
      await client.loadPrivacyPreference(_token('other-account')),
      isFalse,
    );

    await tester.pumpWidget(const SizedBox());
    await _openDashboard(tester, token);
    expect(find.text(_privacyMessage), findsOneWidget);

    await tester.tap(find.byTooltip('Mostrar valores'));
    await tester.pumpAndSettle();

    expect(find.text('Entradas e saídas'), findsOneWidget);
    expect(await client.loadPrivacyPreference(token), isFalse);
  });

  testWidgets('privacy hides the chat message and composer until turned off', (
    tester,
  ) async {
    const original = r'Seu saldo era R$ 998,72';
    const draft = r'Despesa de R$ 36,55';
    final session = ChatSessionState()
      ..historyLoaded = true
      ..messages.add(const ChatMessage(original));
    var hidden = false;
    late StateSetter changePrivacy;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (_, setState) {
              changePrivacy = setState;
              return ChatPage(
                session: session,
                accessToken: token,
                hideValues: hidden,
                onTransactionCreated: (_) {},
                onInvestmentCreated: (_) {},
                onCryptoCreated: (_) {},
                onAccountReset: () async {},
              );
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text(original), findsOneWidget);
    await tester.enterText(find.byType(TextField), draft);

    changePrivacy(() => hidden = true);
    await tester.pumpAndSettle();

    expect(
      find.text('Mensagens ocultas pelo modo de privacidade.'),
      findsOneWidget,
    );
    expect(find.text(original), findsNothing);
    expect(find.text(draft), findsNothing);
    expect(find.byType(TextField), findsNothing);

    changePrivacy(() => hidden = false);
    await tester.pumpAndSettle();

    expect(find.text(original), findsOneWidget);
    expect(find.text(draft), findsOneWidget);
  });
}
