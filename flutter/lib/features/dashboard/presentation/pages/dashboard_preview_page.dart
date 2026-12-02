// ignore_for_file: deprecated_member_use, use_null_aware_elements

import 'dart:async';

import 'package:finance_ai/app/constants/app_breakpoints.dart';
import 'package:finance_ai/app/theme/app_theme.dart';
import 'package:finance_ai/core/services/supabase_web_client.dart';
import 'package:finance_ai/features/chat_ai/presentation/chat_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

enum FinancePage {
  dashboard,
  transactions,
  investments,
  crypto,
  cards,
  goals,
  reports,
  assistant,
  settings,
}

enum EntryKind {
  income,
  expense,
  investment,
  cryptoBuy,
  cryptoSell,
  cryptoConversion,
}

class FinanceEntry {
  const FinanceEntry({
    required this.id,
    required this.description,
    required this.category,
    required this.amount,
    required this.kind,
    required this.date,
    this.isCard = false,
    this.bank,
    this.assetLabel,
  });
  final String id;
  final String description;
  final String category;
  final double amount;
  final EntryKind kind;
  final DateTime date;
  final bool isCard;
  final String? bank;
  final String? assetLabel;
}

class InvestmentItem {
  const InvestmentItem({
    required this.name,
    required this.institution,
    required this.type,
    required this.amount,
    required this.yieldDescription,
    this.id,
    this.date,
  });
  final String name;
  final String institution;
  final String type;
  final double amount;
  final String yieldDescription;
  final String? id;
  final DateTime? date;
}

class CryptoItem {
  const CryptoItem({
    required this.asset,
    required this.amount,
    required this.operation,
    this.destination,
    this.id,
    this.date,
  });
  final String asset;
  final double amount;
  final String operation;
  final String? destination;
  final String? id;
  final DateTime? date;
}

List<FinanceEntry> buildFinanceTimeline({
  required List<FinanceEntry> entries,
  required List<InvestmentItem> investments,
  required List<CryptoItem> cryptos,
}) {
  final fallbackDate = DateTime.fromMillisecondsSinceEpoch(0);
  final timeline = <FinanceEntry>[
    ...entries,
    ...investments.map(
      (item) => FinanceEntry(
        id: item.id ?? 'investment-${item.name}-${item.amount}',
        description: '${financeInvestmentLabel(item.name)} · Aporte',
        category: item.type,
        amount: item.amount,
        kind: EntryKind.investment,
        date: item.date ?? fallbackDate,
        bank: item.institution,
        assetLabel: item.name,
      ),
    ),
    ...cryptos.map((item) {
      final kind = switch (item.operation) {
        'Venda' => EntryKind.cryptoSell,
        'Conversão' => EntryKind.cryptoConversion,
        _ => EntryKind.cryptoBuy,
      };
      return FinanceEntry(
        id: item.id ?? 'crypto-${item.asset}-${item.operation}-${item.amount}',
        description: item.destination == null
            ? '${financeCryptoLabel(item.asset)} · ${item.operation}'
            : '${item.asset} → ${item.destination} · ${item.operation}',
        category: 'Criptomoeda',
        amount: item.amount,
        kind: kind,
        date: item.date ?? fallbackDate,
        assetLabel: item.asset,
      );
    }),
  ];
  timeline.sort((a, b) => b.date.compareTo(a.date));
  return timeline;
}

String financeCryptoLabel(String value) {
  final normalized = value.trim();
  const aliases = <String, String>{
    'bitcoin': 'BTC',
    'btc': 'BTC',
    'ethereum': 'ETH',
    'ether': 'ETH',
    'eth': 'ETH',
    'binance coin': 'BNB',
    'bnb': 'BNB',
    'solana': 'SOL',
    'sol': 'SOL',
    'cardano': 'ADA',
    'ada': 'ADA',
    'dogecoin': 'DOGE',
    'doge': 'DOGE',
    'ripple': 'XRP',
    'xrp': 'XRP',
    'tether': 'USDT',
    'usdt': 'USDT',
    'usd coin': 'USDC',
    'usdc': 'USDC',
    'avalanche': 'AVAX',
    'avax': 'AVAX',
    'polkadot': 'DOT',
    'dot': 'DOT',
    'chainlink': 'LINK',
    'link': 'LINK',
    'litecoin': 'LTC',
    'ltc': 'LTC',
    'tron': 'TRX',
    'trx': 'TRX',
    'toncoin': 'TON',
    'ton': 'TON',
    'shiba inu': 'SHIB',
    'shib': 'SHIB',
  };
  return aliases[normalized.toLowerCase()] ??
      (normalized.length <= 10 ? normalized.toUpperCase() : normalized);
}

String financeInvestmentLabel(String value) {
  final normalized = value.trim();
  if (RegExp(r'^[a-zA-Z]{4}\d{1,2}$').hasMatch(normalized)) {
    return normalized.toUpperCase();
  }
  return normalized;
}

String financeInvestmentType(String value) {
  final label = financeInvestmentLabel(value);
  if (RegExp(r'^[A-Z]{4}\d{1,2}$').hasMatch(label)) return 'Ação';
  if (const ['CDB', 'LCI', 'LCA', 'Tesouro Direto'].contains(label)) {
    return 'Renda fixa';
  }
  return 'Investimento';
}

class DashboardPreviewPage extends StatefulWidget {
  const DashboardPreviewPage({
    super.key,
    required this.accessToken,
    required this.onSignOut,
  });

  final String accessToken;
  final Future<void> Function() onSignOut;

  @override
  State<DashboardPreviewPage> createState() => _DashboardPreviewPageState();
}

class _DashboardPreviewPageState extends State<DashboardPreviewPage> {
  final _scaffoldKey = GlobalKey<ScaffoldState>();
  final _transactionSearch = TextEditingController();
  bool _hideValues = true;
  bool _privacyReady = false;
  Future<void> _privacyWrite = Future<void>.value();
  bool _sidebarCollapsed = false;
  FinancePage _page = FinancePage.dashboard;
  String _profileName = 'Minha conta';
  String get _accountToken => widget.accessToken;
  int _ledgerRevision = 0;
  int _openingMinor = 0;
  String? _reserveGoalId;
  int? _reserveTargetMinor;
  int _cardClosingDay = 31;
  final List<FinanceEntry> _entries = [];
  final List<InvestmentItem> _investments = [];
  final List<CryptoItem> _cryptos = [];
  final ChatSessionState _chatSession = ChatSessionState();
  bool _assistantVisited = false;
  bool _tourOpen = false;

  @override
  void initState() {
    super.initState();
    _restoreAccountState();
  }

  @override
  void dispose() {
    _transactionSearch.dispose();
    super.dispose();
  }

  Future<void> _restorePrivacy(String token) async {
    var hidden = true;
    try {
      hidden = await SupabaseWebClient.instance.loadPrivacyPreference(token);
    } catch (_) {
      // Keep financial values hidden if the saved preference is unavailable.
    }
    if (!mounted) return;
    setState(() {
      _hideValues = hidden;
      _privacyReady = true;
    });
  }

  void _togglePrivacy() {
    if (!_privacyReady) return;
    final hidden = !_hideValues;
    final token = _accountToken;
    setState(() => _hideValues = hidden);
    _privacyWrite = _privacyWrite.then((_) async {
      try {
        await SupabaseWebClient.instance.savePrivacyPreference(token, hidden);
      } catch (_) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Não foi possível guardar a preferência de privacidade.',
            ),
          ),
        );
      }
    });
  }

  void _searchTransactions(String term) {
    final query = term.trim();
    _transactionSearch.value = TextEditingValue(
      text: query,
      selection: TextSelection.collapsed(offset: query.length),
    );
    _go(FinancePage.transactions);
  }

  Future<void> _restoreAccountState() async {
    final token = widget.accessToken;
    if (!mounted) return;
    await Future.wait([
      _restorePrivacy(token),
      _restoreDashboard(token),
      _restoreProfile(token),
      _restoreReserveGoal(token),
      _restoreCardClosingDay(token),
    ]);
    await _maybeShowAppTour();
  }

  Future<void> _maybeShowAppTour() async {
    final token = _accountToken;
    if (_tourOpen || !mounted) return;
    if (await SupabaseWebClient.instance.hasCompletedAppTour(token)) return;
    await _showAppTour();
  }

  Future<void> _showAppTour() async {
    if (_tourOpen || !mounted) return;
    _tourOpen = true;
    await Future<void>.delayed(Duration.zero);
    if (!mounted) {
      _tourOpen = false;
      return;
    }
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => const _AppTourDialog(),
    );
    final token = _accountToken;
    await SupabaseWebClient.instance.markAppTourCompleted(token);
    _tourOpen = false;
  }

  String get _profileInitials {
    final words = _profileName
        .trim()
        .split(RegExp(r'\s+'))
        .where((word) => word.isNotEmpty)
        .toList();
    if (words.isEmpty) return 'FA';
    if (words.length == 1) {
      final end = words.first.length < 2 ? words.first.length : 2;
      return words.first.substring(0, end).toUpperCase();
    }
    return '${words.first[0]}${words.last[0]}'.toUpperCase();
  }

  Future<void> _restoreProfile(String token) async {
    final client = SupabaseWebClient.instance;
    final cachedName = await client.loadCachedProfileName(token);
    if (cachedName != null && cachedName.isNotEmpty && mounted) {
      setState(() => _profileName = cachedName);
    }
    try {
      final syncedName = await client.loadProfileName(token);
      if (syncedName != null && syncedName.isNotEmpty && mounted) {
        setState(() => _profileName = syncedName);
      }
    } catch (_) {
      // The cached name remains available when the profile request is offline.
    }
  }

  Future<void> _editProfile() async {
    final controller = TextEditingController(text: _profileName);
    final name = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Editar perfil'),
        content: TextField(
          controller: controller,
          autofocus: true,
          maxLength: 80,
          textCapitalization: TextCapitalization.words,
          decoration: const InputDecoration(
            labelText: 'Nome exibido',
            hintText: 'Ex.: Miguel Arcanjo',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, controller.text),
            child: const Text('Salvar'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (!mounted) return;
    if (name == null) return;
    final normalized = name.trim();
    if (normalized.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Informe um nome para salvar o perfil.')),
      );
      return;
    }
    final token = _accountToken;
    try {
      await SupabaseWebClient.instance.saveProfileName(
        normalized,
        token: token,
      );
      if (mounted) setState(() => _profileName = normalized);
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('Perfil atualizado.')));
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Não foi possível atualizar o perfil. Confira a conexão e tente novamente.',
            ),
          ),
        );
      }
    }
  }

  Future<void> _restoreDashboard(String token) async {
    final revision = _ledgerRevision;
    Map<String, dynamic>? cached;
    try {
      cached = await SupabaseWebClient.instance.loadLocalDashboard(token);
      if (!mounted || revision != _ledgerRevision) return;
      if (cached != null) _applyLocalDashboard(cached);
    } catch (_) {
      // A stale or damaged cache cannot prevent a fresh ledger read.
    }
    try {
      final client = SupabaseWebClient.instance;
      final openingMinor = await client.loadOpeningBalance(token);
      final rows = await client.loadTimeline(token);
      if (!mounted || revision != _ledgerRevision) return;
      if (cached != null) {
        final migrated = await _migrateManualDrafts(token);
        rows.addAll(migrated);
      }
      if (!mounted || revision != _ledgerRevision) return;
      final entries = <FinanceEntry>[];
      final investments = <InvestmentItem>[];
      final cryptos = <CryptoItem>[];
      final knownIds = <String>{};
      for (final row in rows) {
        if (!knownIds.add(row['id'] as String)) continue;
        final amount = (num.tryParse('${row['amount_minor']}') ?? 0) / 100;
        final type = row['transaction_type'] as String? ?? '';
        final metadata = row['metadata'] is Map
            ? Map<String, dynamic>.from(row['metadata'] as Map)
            : const <String, dynamic>{};
        final description = row['description'] as String? ?? '';
        final date =
            DateTime.tryParse(row['occurred_at'] as String? ?? '') ??
            DateTime.now();
        if (type == 'expense' || type == 'income' || type == 'refund') {
          entries.add(
            FinanceEntry(
              id: '${row['id']}',
              description: description,
              category:
                  '${metadata['category'] ?? (type == 'expense' ? 'Outros' : 'Receitas')}',
              amount: amount,
              kind: type == 'expense' ? EntryKind.expense : EntryKind.income,
              date: date,
              isCard:
                  row['payment_method'] == 'credit_card' ||
                  '${metadata['account'] ?? ''}'.toLowerCase().contains('cart'),
              bank:
                  metadata['bank'] as String? ??
                  (type == 'income' ? metadata['account'] as String? : null),
            ),
          );
        }
        if (type == 'investment') {
          investments.add(
            InvestmentItem(
              id: '${row['id']}',
              date: date,
              name: financeInvestmentLabel(
                '${metadata['investment'] ?? description}',
              ),
              institution: '${metadata['bank'] ?? 'Carteira principal'}',
              type:
                  metadata['investmentType'] as String? ??
                  financeInvestmentType(
                    '${metadata['investment'] ?? description}',
                  ),
              amount: amount,
              yieldDescription:
                  metadata['yieldDescription'] as String? ?? 'Sincronizado',
            ),
          );
        }
        if (type == 'crypto_buy' ||
            type == 'crypto_sell' ||
            type == 'crypto_conversion') {
          final operation = metadata['intent'] == 'create_crypto_conversion'
              ? 'Conversão'
              : type == 'crypto_sell'
              ? 'Venda'
              : 'Compra';
          cryptos.add(
            CryptoItem(
              id: '${row['id']}',
              date: date,
              asset: financeCryptoLabel(
                '${metadata['investment'] ?? description}',
              ),
              amount: amount,
              operation: operation,
              destination: metadata['destinationInvestment'] as String?,
            ),
          );
        }
      }
      entries.sort((a, b) => b.date.compareTo(a.date));
      investments.sort(
        (a, b) => (b.date?.millisecondsSinceEpoch ?? 0).compareTo(
          a.date?.millisecondsSinceEpoch ?? 0,
        ),
      );
      cryptos.sort(
        (a, b) => (b.date?.millisecondsSinceEpoch ?? 0).compareTo(
          a.date?.millisecondsSinceEpoch ?? 0,
        ),
      );
      // The authenticated API is authoritative even when it returns no rows.
      // Keeping a cache in that case can expose values fetched before an
      // account switch or before RLS was enabled.
      setState(() {
        _openingMinor = openingMinor;
        _entries
          ..clear()
          ..addAll(entries);
        _investments
          ..clear()
          ..addAll(investments);
        _cryptos
          ..clear()
          ..addAll(cryptos);
      });
      await _persistLocalDashboard();
    } catch (_) {
      // The locally cached state remains available while an offline request fails.
    }
  }

  void _applyLocalDashboard(Map<String, dynamic> data) {
    List<Map<String, dynamic>> list(String key) =>
        (data[key] as List? ?? const [])
            .whereType<Map>()
            .map((item) => Map<String, dynamic>.from(item))
            .toList();
    setState(() {
      _openingMinor = (data['openingMinor'] as int?) ?? 0;
      _entries
        ..clear()
        ..addAll(
          list('entries').map(
            (item) => FinanceEntry(
              id: '${item['id']}',
              description: '${item['description']}',
              category: '${item['category']}',
              amount: (item['amount'] as num).toDouble(),
              kind: item['kind'] == 'income'
                  ? EntryKind.income
                  : EntryKind.expense,
              date: DateTime.parse(item['date'] as String),
              isCard: item['isCard'] == true,
              bank: item['bank'] as String?,
            ),
          ),
        );
      _investments
        ..clear()
        ..addAll(
          list('investments').map(
            (item) => InvestmentItem(
              id: item['id'] as String?,
              date: DateTime.tryParse('${item['date'] ?? ''}'),
              name: '${item['name']}',
              institution: '${item['institution']}',
              type: '${item['type']}',
              amount: (item['amount'] as num).toDouble(),
              yieldDescription: '${item['yieldDescription']}',
            ),
          ),
        );
      _cryptos
        ..clear()
        ..addAll(
          list('cryptos').map(
            (item) => CryptoItem(
              id: item['id'] as String?,
              date: DateTime.tryParse('${item['date'] ?? ''}'),
              asset: '${item['asset']}',
              amount: (item['amount'] as num).toDouble(),
              operation: '${item['operation']}',
              destination: item['destination'] as String?,
            ),
          ),
        );
    });
  }

  Future<void> _persistLocalDashboard() async {
    final token = _accountToken;
    await SupabaseWebClient.instance.saveLocalDashboard(token, {
      'openingMinor': _openingMinor,
      'entries': _entries
          .map(
            (item) => {
              'id': item.id,
              'description': item.description,
              'category': item.category,
              'amount': item.amount,
              'kind': item.kind.name,
              'date': item.date.toIso8601String(),
              'isCard': item.isCard,
              'bank': item.bank,
            },
          )
          .toList(),
      'investments': _investments
          .map(
            (item) => {
              'id': item.id,
              'date': item.date?.toIso8601String(),
              'name': item.name,
              'institution': item.institution,
              'type': item.type,
              'amount': item.amount,
              'yieldDescription': item.yieldDescription,
            },
          )
          .toList(),
      'cryptos': _cryptos
          .map(
            (item) => {
              'id': item.id,
              'date': item.date?.toIso8601String(),
              'asset': item.asset,
              'amount': item.amount,
              'operation': item.operation,
              if (item.destination != null) 'destination': item.destination,
            },
          )
          .toList(),
    });
  }

  void _go(FinancePage page) => setState(() {
    _page = page;
    if (page == FinancePage.assistant) _assistantVisited = true;
  });

  Future<void> _showMobileMoreMenu() async {
    final selected = await showModalBottomSheet<FinancePage>(
      context: context,
      showDragHandle: true,
      useSafeArea: true,
      builder: (sheetContext) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'Mais recursos',
              style: Theme.of(sheetContext).textTheme.titleLarge,
            ),
            const SizedBox(height: 12),
            for (final item in const [
              (FinancePage.crypto, Icons.currency_bitcoin, 'Criptomoedas'),
              (FinancePage.cards, Icons.credit_card_outlined, 'Cartões'),
              (FinancePage.goals, Icons.flag_outlined, 'Metas'),
              (FinancePage.reports, Icons.insights_outlined, 'Relatórios'),
              (FinancePage.settings, Icons.person_outline, 'Perfil e ajustes'),
            ])
              ListTile(
                leading: Icon(item.$2),
                title: Text(item.$3),
                trailing: const Icon(Icons.chevron_right),
                selected: _page == item.$1,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
                onTap: () => Navigator.pop(sheetContext, item.$1),
              ),
          ],
        ),
      ),
    );
    if (selected != null && mounted) _go(selected);
  }

  void _addEntry(FinanceEntry entry) {
    if (!mounted || _entries.any((item) => item.id == entry.id)) return;
    _ledgerRevision++;
    setState(() => _entries.insert(0, entry));
    unawaited(_persistLocalDashboard().catchError((Object _) {}));
  }

  void _addInvestment(InvestmentItem item) {
    if (!mounted || _investments.any((existing) => existing.id == item.id)) {
      return;
    }
    _ledgerRevision++;
    setState(() => _investments.insert(0, item));
    unawaited(_persistLocalDashboard().catchError((Object _) {}));
  }

  void _addCrypto(CryptoItem item) {
    if (!mounted || _cryptos.any((existing) => existing.id == item.id)) return;
    _ledgerRevision++;
    setState(() => _cryptos.insert(0, item));
    unawaited(_persistLocalDashboard().catchError((Object _) {}));
  }

  List<FinanceEntry> get _timelineEntries => buildFinanceTimeline(
    entries: _entries,
    investments: _investments,
    cryptos: _cryptos,
  );

  Map<String, dynamic> _entryAction(FinanceEntry entry, bool isCard) => {
    'intent': entry.kind == EntryKind.expense
        ? 'create_expense'
        : 'create_income',
    'description': entry.description,
    'category': entry.category,
    'amount': entry.amount,
    'occurred_at': entry.date.toUtc().toIso8601String(),
    if (isCard && entry.kind == EntryKind.expense) 'account': 'Cartão',
    if (entry.bank != null) 'bank': entry.bank,
  };

  Map<String, dynamic> _investmentAction(InvestmentItem item) => {
    'intent': 'create_investment',
    'description': item.name,
    'investment': item.name,
    'investmentType': item.type,
    'yieldDescription': item.yieldDescription,
    'bank': item.institution,
    'amount': item.amount,
    'occurred_at': (item.date ?? DateTime.now()).toUtc().toIso8601String(),
  };

  Map<String, dynamic> _cryptoAction(CryptoItem item) => {
    'intent': switch (item.operation) {
      'Venda' => 'create_crypto_sale',
      'Conversão' => 'create_crypto_conversion',
      _ => 'create_crypto_purchase',
    },
    'description': item.destination == null
        ? item.asset
        : '${item.asset} → ${item.destination}',
    'investment': financeCryptoLabel(item.asset),
    if (item.destination != null)
      'destinationInvestment': financeCryptoLabel(item.destination!),
    'amount': item.amount,
    'occurred_at': (item.date ?? DateTime.now()).toUtc().toIso8601String(),
  };

  Future<List<Map<String, dynamic>>> _migrateManualDrafts(String token) async {
    final candidates = <(String, String, Map<String, dynamic>)>[];
    final rows = <Map<String, dynamic>>[];
    for (final entry in _entries) {
      if (RegExp(r'^\d+$').hasMatch(entry.id)) {
        candidates.add((entry.id, '1', _entryAction(entry, entry.isCard)));
      }
    }
    for (final item in _investments) {
      if (item.id case final String id
          when id.startsWith('local-investment-')) {
        candidates.add((id, '2', _investmentAction(item)));
      }
    }
    for (final item in _cryptos) {
      if (item.id case final String id when id.startsWith('local-crypto-')) {
        if (item.operation == 'Conversão' && item.destination == null) {
          // Old local conversions stored only the source. Keep the visible
          // draft until it can be entered again with both assets.
          rows.add(_localConversionRow(item, id));
          continue;
        }
        candidates.add((id, '3', _cryptoAction(item)));
      }
    }
    for (final (id, kind, action) in candidates) {
      final micros = int.parse(
        id.split('-').last,
      ).toRadixString(16).padLeft(13, '0');
      final key =
          'd2fbaaa$kind-0000-4000-8${micros.substring(0, 1)}00-${micros.substring(1)}';
      final saved = await SupabaseWebClient.instance.saveManualEntry(
        token,
        key,
        action,
      );
      final intent = action['intent'] as String;
      rows.add({
        'id': saved['savedTransactionId'],
        'description': action['description'],
        'amount_minor': ((action['amount'] as double) * 100).round(),
        'transaction_type': switch (intent) {
          'create_expense' => 'expense',
          'create_income' => 'income',
          'create_investment' => 'investment',
          'create_crypto_purchase' => 'crypto_buy',
          'create_crypto_conversion' => 'crypto_conversion',
          _ => 'crypto_sell',
        },
        'occurred_at': saved['occurred_at'],
        'metadata': {...action, 'intent': intent},
      });
    }
    return rows;
  }

  Map<String, dynamic> _localConversionRow(CryptoItem item, String id) => {
    'id': id,
    'description': item.asset,
    'amount_minor': (item.amount * 100).round(),
    'transaction_type': 'crypto_sell',
    'occurred_at': item.date?.toIso8601String(),
    'metadata': _cryptoAction(item),
  };

  Future<void> _saveManual(
    Map<String, dynamic> action,
    ValueChanged<Map<String, dynamic>> onSaved,
    String message, {
    String? key,
  }) async {
    final id = key ?? SupabaseWebClient.newRequestId();
    try {
      final saved = await SupabaseWebClient.instance.saveManualEntry(
        _accountToken,
        id,
        action,
      );
      if (!mounted) return;
      onSaved(saved);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(message)));
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text('Não foi possível confirmar o salvamento.'),
          action: SnackBarAction(
            label: 'Tentar de novo',
            onPressed: () =>
                unawaited(_saveManual(action, onSaved, message, key: id)),
          ),
        ),
      );
    }
  }

  Future<void> _showEntryForm({
    EntryKind kind = EntryKind.expense,
    bool isCard = false,
  }) async {
    final entry = await showModalBottomSheet<FinanceEntry>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _EntryForm(initialKind: kind),
    );
    if (entry == null || !mounted) return;
    await _saveManual(
      _entryAction(entry, isCard),
      (saved) => _addEntry(
        FinanceEntry(
          id: saved['savedTransactionId'] as String,
          description: entry.description,
          category: entry.category,
          amount: entry.amount,
          kind: entry.kind,
          date: entry.date,
          isCard: isCard && entry.kind == EntryKind.expense,
          bank: entry.bank,
        ),
      ),
      entry.kind == EntryKind.expense
          ? 'Despesa adicionada'
          : 'Receita adicionada',
    );
  }

  Future<void> _showInvestmentForm() async {
    final item = await showModalBottomSheet<InvestmentItem>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => const _InvestmentForm(),
    );
    if (item == null || !mounted) return;
    await _saveManual(
      _investmentAction(item),
      (saved) => _addInvestment(
        InvestmentItem(
          id: saved['savedTransactionId'] as String,
          date: item.date,
          name: item.name,
          institution: item.institution,
          type: item.type,
          amount: item.amount,
          yieldDescription: item.yieldDescription,
        ),
      ),
      'Investimento adicionado',
    );
  }

  Future<void> _showCryptoForm() async {
    final item = await showModalBottomSheet<CryptoItem>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => const _CryptoForm(),
    );
    if (item == null || !mounted) return;
    await _saveManual(
      _cryptoAction(item),
      (saved) => _addCrypto(
        CryptoItem(
          id: saved['savedTransactionId'] as String,
          date: item.date,
          asset: item.asset,
          amount: item.amount,
          operation: item.operation,
          destination: item.destination,
        ),
      ),
      'Operação de cripto adicionada',
    );
  }

  Future<void> _restoreReserveGoal(String token) async {
    try {
      final goal = await SupabaseWebClient.instance.loadReserveGoal(token);
      if (!mounted) return;
      setState(() {
        _reserveGoalId = goal?['id'] as String?;
        _reserveTargetMinor = (goal?['target_amount_minor'] as num?)?.toInt();
      });
    } catch (_) {
      // Only the goal is unavailable.
    }
  }

  Future<void> _restoreCardClosingDay(String token) async {
    try {
      final day = await SupabaseWebClient.instance.loadCardClosingDay(token);
      if (mounted) setState(() => _cardClosingDay = day);
    } catch (_) {
      // Use the final day of the month until the saved setting can be read.
    }
  }

  Future<void> _editCardClosingDay() async {
    final day = await showDialog<int>(
      context: context,
      builder: (dialogContext) => SimpleDialog(
        title: const Text('Dia de fechamento do cartão'),
        children: List.generate(
          31,
          (index) => SimpleDialogOption(
            onPressed: () => Navigator.pop(dialogContext, index + 1),
            child: Text(index == 30 ? 'Último dia do mês' : 'Dia ${index + 1}'),
          ),
        ),
      ),
    );
    if (day == null || !mounted) return;
    try {
      await SupabaseWebClient.instance.saveCardClosingDay(_accountToken, day);
      if (mounted) setState(() => _cardClosingDay = day);
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Não foi possível salvar o dia de fechamento.'),
        ),
      );
    }
  }

  Future<void> _editReserveGoal() async {
    final target = await showDialog<int>(
      context: context,
      builder: (_) => _ReserveGoalDialog(
        initialMinor: _hideValues ? null : _reserveTargetMinor,
      ),
    );
    if (target == null || !mounted) return;
    try {
      await SupabaseWebClient.instance.saveReserveGoal(
        _accountToken,
        target,
        id: _reserveGoalId,
      );
      if (!mounted) return;
      setState(() => _reserveTargetMinor = target);
      await _restoreReserveGoal(_accountToken);
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Não foi possível salvar a meta.')),
      );
    }
  }

  Future<void> _confirmAccountReset() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        icon: const Icon(Icons.warning_amber_rounded, color: Color(0xFFFBBF24)),
        title: const Text('Zerar valores da conta?'),
        content: const Text(
          'A confirmação para zerar é necessária porque essa ação apaga a visão financeira da conta; comandos comuns continuam sem confirmação. Seus lançamentos ficam preservados apenas para auditoria e recuperação assistida.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancelar'),
          ),
          FilledButton.tonal(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Confirmar e zerar'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    try {
      final token = await SupabaseWebClient.instance.restoredSession();
      if (token == null) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text(
                'Sua sessão expirou. Abra o Assistente IA e entre novamente antes de zerar a conta.',
              ),
            ),
          );
        }
        return;
      }
      await SupabaseWebClient.instance.resetAccount(
        token,
        SupabaseWebClient.newRequestId(),
      );
      await SupabaseWebClient.instance.clearLocalDashboard(token);
      if (!mounted) return;
      _ledgerRevision++;
      setState(() {
        _openingMinor = 0;
        _entries.clear();
        _investments.clear();
        _cryptos.clear();
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Os valores da conta foram zerados.')),
      );
    } on AiRequestException catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              error.code == 'UNAUTHORIZED'
                  ? 'Sua sessão expirou. Abra o Assistente IA e entre novamente.'
                  : 'Não foi possível zerar a conta (${error.code}).',
            ),
          ),
        );
      }
    }
  }

  Future<void> _confirmSignOut() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        icon: const Icon(Icons.logout_rounded),
        title: const Text('Sair da conta?'),
        content: const Text(
          'Você será desconectado apenas neste navegador. Seus dados financeiros continuam salvos e protegidos na sua conta.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Sair'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    try {
      await widget.onSignOut();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Não foi possível encerrar a sessão agora.'),
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final mobile = width < AppBreakpoints.medium;
    final desktop = width >= AppBreakpoints.expanded;
    final content = switch (_page) {
      FinancePage.dashboard => _DashboardContent(
        entries: _timelineEntries,
        investments: _investments,
        openingMinor: _openingMinor,
        crypto: _cryptos,
        profileName: _profileName,
        hideValues: _hideValues,
        onNavigate: _go,
        onAddEntry: _showEntryForm,
        onAddInvestment: _showInvestmentForm,
      ),
      FinancePage.transactions => _TransactionsPage(
        entries: _timelineEntries,
        searchController: _transactionSearch,
        hideValues: _hideValues,
        onAdd: _showEntryForm,
      ),
      FinancePage.investments => _InvestmentsPage(
        items: _investments,
        hideValues: _hideValues,
        onAdd: _showInvestmentForm,
      ),
      FinancePage.crypto => _CryptoPage(
        items: _cryptos,
        hideValues: _hideValues,
        onAdd: _showCryptoForm,
      ),
      FinancePage.goals => _GoalsPage(
        items: _investments,
        targetMinor: _reserveTargetMinor,
        onEdit: _editReserveGoal,
        hideValues: _hideValues,
      ),
      FinancePage.cards => _CardsPage(
        entries: _entries,
        closingDay: _cardClosingDay,
        onEditClosingDay: _editCardClosingDay,
        hideValues: _hideValues,
        onAdd: _showEntryForm,
      ),
      FinancePage.reports => _ReportsPage(
        entries: _entries,
        hideValues: _hideValues,
      ),
      FinancePage.assistant => const SizedBox.shrink(),
      FinancePage.settings => _SettingsPage(
        hideValues: _hideValues,
        sidebarCollapsed: _sidebarCollapsed,
        profileName: _profileName,
        profileInitials: _profileInitials,
        onTogglePrivacy: _togglePrivacy,
        onToggleSidebar: () =>
            setState(() => _sidebarCollapsed = !_sidebarCollapsed),
        onResetAccount: _confirmAccountReset,
        onSignOut: _confirmSignOut,
        onOpenAssistant: () => _go(FinancePage.assistant),
        onEditProfile: _editProfile,
        onOpenTour: _showAppTour,
      ),
    };
    return Scaffold(
      key: _scaffoldKey,
      drawer: desktop
          ? null
          : mobile
          ? null
          : Drawer(
              child: _SideNavigation(
                selected: _page,
                collapsed: false,
                onSelected: (page) {
                  Navigator.pop(context);
                  _go(page);
                },
                onToggle: () {},
              ),
            ),
      appBar: _TopBar(
        page: _page,
        hideValues: _hideValues,
        profileInitials: _profileInitials,
        onTogglePrivacy: _togglePrivacy,
        onProfile: () => _go(FinancePage.settings),
        onSearch: _searchTransactions,
        mobile: mobile,
        onMenu: desktop || mobile
            ? null
            : () => _scaffoldKey.currentState?.openDrawer(),
      ),
      body: Row(
        children: [
          if (desktop)
            _SideNavigation(
              selected: _page,
              collapsed: _sidebarCollapsed,
              onSelected: _go,
              onToggle: () =>
                  setState(() => _sidebarCollapsed = !_sidebarCollapsed),
            ),
          Expanded(
            child: DecoratedBox(
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  colors: [AppColors.galaxyStart, AppColors.galaxyEnd],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
              ),
              child: SafeArea(
                top: false,
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 1440),
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        if (_page != FinancePage.assistant) content,
                        if (_assistantVisited)
                          Offstage(
                            key: const ValueKey('assistant'),
                            offstage: _page != FinancePage.assistant,
                            child: ChatPage(
                              session: _chatSession,
                              accessToken: _accountToken,
                              hideValues: _hideValues,
                              onTransactionCreated: _addEntry,
                              onInvestmentCreated: _addInvestment,
                              onCryptoCreated: _addCrypto,
                              onAccountReset: _confirmAccountReset,
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
      bottomNavigationBar: mobile
          ? _MobileNavigation(
              selected: _page,
              onSelected: _go,
              onMore: _showMobileMoreMenu,
            )
          : null,
      floatingActionButton: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          if (!mobile && _page != FinancePage.assistant)
            FloatingActionButton.small(
              heroTag: 'assistant-fab',
              onPressed: () => _go(FinancePage.assistant),
              tooltip: 'Abrir Assistente IA',
              child: const Icon(Icons.auto_awesome),
            ),
          if (mobile &&
              _page != FinancePage.dashboard &&
              _page != FinancePage.assistant &&
              _page != FinancePage.settings)
            FloatingActionButton(
              heroTag: 'entry-fab',
              onPressed: _showEntryForm,
              tooltip: 'Adicionar lançamento',
              shape: const CircleBorder(),
              elevation: 6,
              child: const Icon(Icons.add_rounded, size: 30),
            ),
        ],
      ),
      floatingActionButtonLocation: mobile
          ? FloatingActionButtonLocation.endFloat
          : FloatingActionButtonLocation.endFloat,
    );
  }
}

class _TopBar extends StatelessWidget implements PreferredSizeWidget {
  const _TopBar({
    required this.page,
    required this.hideValues,
    required this.profileInitials,
    required this.onTogglePrivacy,
    required this.onProfile,
    required this.onSearch,
    required this.mobile,
    this.onMenu,
  });
  final FinancePage page;
  final bool hideValues;
  final String profileInitials;
  final VoidCallback onTogglePrivacy;
  final VoidCallback onProfile;
  final ValueChanged<String> onSearch;
  final bool mobile;
  final VoidCallback? onMenu;
  @override
  Size get preferredSize => Size.fromHeight(mobile ? 56 : 64);
  @override
  Widget build(BuildContext context) => AppBar(
    leading: onMenu == null
        ? null
        : IconButton(
            icon: const Icon(Icons.menu),
            tooltip: 'Menu',
            onPressed: onMenu,
          ),
    title: Text(_pageTitle(page)),
    actions: [
      if (MediaQuery.sizeOf(context).width >= AppBreakpoints.expanded)
        SizedBox(
          width: 280,
          child: TextField(
            textInputAction: TextInputAction.search,
            onSubmitted: onSearch,
            decoration: const InputDecoration(
              isDense: true,
              prefixIcon: Icon(Icons.search),
              hintText: 'Buscar movimentações',
            ),
          ),
        ),
      if (!mobile) ...[
        const SizedBox(width: 8),
        IconButton(
          tooltip: 'Notificações',
          icon: const Badge(
            smallSize: 7,
            child: Icon(Icons.notifications_none_rounded),
          ),
          onPressed: () => ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Você está em dia. Sem novas notificações.'),
            ),
          ),
        ),
      ],
      IconButton(
        tooltip: hideValues ? 'Mostrar valores' : 'Ocultar valores',
        icon: Icon(
          hideValues
              ? Icons.visibility_off_outlined
              : Icons.visibility_outlined,
        ),
        onPressed: onTogglePrivacy,
      ),
      IconButton(
        tooltip: 'Perfil',
        onPressed: onProfile,
        padding: const EdgeInsets.only(right: 8),
        icon: CircleAvatar(radius: 16, child: Text(profileInitials)),
      ),
    ],
  );
}

class _MobileNavigation extends StatelessWidget {
  const _MobileNavigation({
    required this.selected,
    required this.onSelected,
    required this.onMore,
  });

  final FinancePage selected;
  final ValueChanged<FinancePage> onSelected;
  final VoidCallback onMore;

  int get _index => switch (selected) {
    FinancePage.dashboard => 0,
    FinancePage.transactions => 1,
    FinancePage.assistant => 2,
    FinancePage.investments => 3,
    _ => 4,
  };

  @override
  Widget build(BuildContext context) => NavigationBar(
    selectedIndex: _index,
    height: 68,
    labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
    onDestinationSelected: (index) {
      switch (index) {
        case 0:
          onSelected(FinancePage.dashboard);
          return;
        case 1:
          onSelected(FinancePage.transactions);
          return;
        case 2:
          onSelected(FinancePage.assistant);
          return;
        case 3:
          onSelected(FinancePage.investments);
          return;
        case 4:
          onMore();
          return;
      }
    },
    destinations: const [
      NavigationDestination(
        icon: Icon(Icons.home_outlined),
        selectedIcon: Icon(Icons.home),
        label: 'Início',
      ),
      NavigationDestination(
        icon: Icon(Icons.receipt_long_outlined),
        selectedIcon: Icon(Icons.receipt_long),
        label: 'Movimentos',
      ),
      NavigationDestination(
        icon: Icon(Icons.auto_awesome_outlined),
        selectedIcon: Icon(Icons.auto_awesome),
        label: 'IA',
      ),
      NavigationDestination(
        icon: Icon(Icons.show_chart_outlined),
        selectedIcon: Icon(Icons.show_chart),
        label: 'Investir',
      ),
      NavigationDestination(
        icon: Icon(Icons.grid_view_outlined),
        selectedIcon: Icon(Icons.grid_view),
        label: 'Mais',
      ),
    ],
  );
}

class _SideNavigation extends StatelessWidget {
  const _SideNavigation({
    required this.selected,
    required this.collapsed,
    required this.onSelected,
    required this.onToggle,
  });
  final FinancePage selected;
  final bool collapsed;
  final ValueChanged<FinancePage> onSelected;
  final VoidCallback onToggle;
  @override
  Widget build(BuildContext context) {
    const primary = [
      (FinancePage.dashboard, Icons.grid_view_rounded, 'Dashboard'),
      (FinancePage.transactions, Icons.receipt_long_outlined, 'Movimentações'),
      (FinancePage.investments, Icons.show_chart_rounded, 'Investimentos'),
      (FinancePage.crypto, Icons.currency_bitcoin, 'Criptomoedas'),
      (FinancePage.cards, Icons.credit_card_outlined, 'Cartões'),
      (FinancePage.goals, Icons.flag_outlined, 'Metas'),
      (FinancePage.reports, Icons.insights_outlined, 'Relatórios'),
      (FinancePage.assistant, Icons.auto_awesome_outlined, 'Assistente IA'),
    ];
    return AnimatedContainer(
      duration: AppAnimations.standard,
      width: collapsed ? 78 : 248,
      color: const Color(0xFF17141F),
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 20, 12, 16),
            child: Row(
              children: [
                const Icon(Icons.auto_graph_rounded, color: AppColors.brand),
                if (!collapsed) const SizedBox(width: 10),
                if (!collapsed)
                  const Expanded(
                    child: Text(
                      'Finance AI',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                IconButton(
                  onPressed: onToggle,
                  tooltip: collapsed ? 'Expandir menu' : 'Recolher menu',
                  icon: Icon(
                    collapsed
                        ? Icons.keyboard_double_arrow_right
                        : Icons.keyboard_double_arrow_left,
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.symmetric(horizontal: 10),
              children: [
                for (final item in primary)
                  _NavItem(
                    page: item.$1,
                    icon: item.$2,
                    label: item.$3,
                    selected: selected == item.$1,
                    collapsed: collapsed,
                    onTap: () => onSelected(item.$1),
                  ),
              ],
            ),
          ),
          const Divider(height: 1),
          Padding(
            padding: const EdgeInsets.all(10),
            child: _NavItem(
              page: FinancePage.settings,
              icon: Icons.settings_outlined,
              label: 'Configurações',
              selected: selected == FinancePage.settings,
              collapsed: collapsed,
              onTap: () => onSelected(FinancePage.settings),
            ),
          ),
        ],
      ),
    );
  }
}

class _NavItem extends StatelessWidget {
  const _NavItem({
    required this.page,
    required this.icon,
    required this.label,
    required this.selected,
    required this.collapsed,
    required this.onTap,
  });
  final FinancePage page;
  final IconData icon;
  final String label;
  final bool selected;
  final bool collapsed;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Tooltip(
    message: collapsed ? label : '',
    child: Padding(
      padding: const EdgeInsets.only(bottom: 5),
      child: Material(
        color: selected ? const Color(0xFF4C465B) : Colors.transparent,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(14),
          child: Padding(
            padding: EdgeInsets.symmetric(
              horizontal: collapsed ? 17 : 14,
              vertical: 13,
            ),
            child: Row(
              children: [
                Icon(icon, size: 21),
                if (!collapsed) const SizedBox(width: 14),
                if (!collapsed)
                  Expanded(child: Text(label, overflow: TextOverflow.ellipsis)),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

class _DashboardContent extends StatelessWidget {
  const _DashboardContent({
    required this.entries,
    required this.investments,
    required this.openingMinor,
    required this.crypto,
    required this.profileName,
    required this.hideValues,
    required this.onNavigate,
    required this.onAddEntry,
    required this.onAddInvestment,
  });
  final List<FinanceEntry> entries;
  final List<InvestmentItem> investments;
  final int openingMinor;
  final List<CryptoItem> crypto;
  final String profileName;
  final bool hideValues;
  final ValueChanged<FinancePage> onNavigate;
  final Future<void> Function({EntryKind kind}) onAddEntry;
  final Future<void> Function() onAddInvestment;
  @override
  Widget build(BuildContext context) {
    final (income, expense) = _incomeAndExpenses(entries);
    final now = DateTime.now();
    final (monthlyIncome, monthlyExpense) = _incomeAndExpenses(
      entries.where((item) => _sameFinanceMonth(item.date, now)),
    );
    final investmentMinor = investments.fold(
      0,
      (sum, item) => sum + (item.amount * 100).round(),
    );
    final cryptoCash = crypto.fold(0, (sum, item) {
      final minor = (item.amount * 100).round();
      return sum +
          (item.operation == 'Compra'
              ? -minor
              : item.operation == 'Venda'
              ? minor
              : 0);
    });
    final cash = openingMinor + income - expense - investmentMinor + cryptoCash;
    final cryptoWorth = _cryptoLedger(
      crypto,
    ).values.fold(0, (sum, minor) => sum + (minor > 0 ? minor : 0));
    if (MediaQuery.sizeOf(context).width < AppBreakpoints.medium) {
      return _MobileDashboard(
        entries: entries,
        income: monthlyIncome / 100,
        expense: monthlyExpense / 100,
        balance: cash / 100,
        profileName: profileName,
        hideValues: hideValues,
        onNavigate: onNavigate,
        onAddEntry: onAddEntry,
      );
    }
    return ListView(
      padding: _pagePadding(context),
      children: [
        const _PageHeader(
          title: 'Visão geral',
          subtitle: 'Controle suas decisões financeiras em um só lugar.',
        ),
        const SizedBox(height: 24),
        _HeroCard(
          value: (cash + investmentMinor + cryptoWorth) / 100,
          hideValues: hideValues,
        ),
        const SizedBox(height: 18),
        LayoutBuilder(
          builder: (context, box) {
            final columns = box.maxWidth >= 900 ? 3 : 1;
            return GridView.count(
              crossAxisCount: columns,
              childAspectRatio: columns == 1 ? 3.8 : 2.1,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              crossAxisSpacing: 14,
              mainAxisSpacing: 14,
              children: [
                _MetricCard(
                  label: 'Saldo disponível',
                  icon: Icons.account_balance_wallet_outlined,
                  value: cash / 100,
                  color: AppColors.brand,
                  hideValues: hideValues,
                ),
                _MetricCard(
                  label: 'Resultado do mês',
                  icon: Icons.trending_up_rounded,
                  value: (monthlyIncome - monthlyExpense) / 100,
                  color: monthlyIncome >= monthlyExpense
                      ? AppColors.positive
                      : AppColors.negative,
                  hideValues: hideValues,
                ),
                _MetricCard(
                  label: 'Investido',
                  icon: Icons.pie_chart_outline_rounded,
                  value: investmentMinor / 100,
                  color: const Color(0xFF60A5FA),
                  hideValues: hideValues,
                ),
              ],
            );
          },
        ),
        const SizedBox(height: 26),
        _Panel(
          title: 'Visão do período',
          action: TextButton(
            onPressed: () => onNavigate(FinancePage.reports),
            child: const Text('Relatório completo'),
          ),
          child: hideValues
              ? const Text('Gráficos ocultos pelo modo de privacidade.')
              : LayoutBuilder(
                  builder: (context, box) => box.maxWidth >= 860
                      ? Row(
                          children: [
                            Expanded(
                              flex: 3,
                              child: _CashflowChart(
                                income: monthlyIncome / 100,
                                expense: monthlyExpense / 100,
                              ),
                            ),
                            const SizedBox(width: 24),
                            Expanded(
                              flex: 2,
                              child: _AllocationSummary(
                                investments: investmentMinor / 100,
                                available: cash / 100,
                                hideValues: hideValues,
                              ),
                            ),
                          ],
                        )
                      : Column(
                          children: [
                            _CashflowChart(
                              income: monthlyIncome / 100,
                              expense: monthlyExpense / 100,
                            ),
                            const SizedBox(height: 24),
                            _AllocationSummary(
                              investments: investmentMinor / 100,
                              available: cash / 100,
                              hideValues: hideValues,
                            ),
                          ],
                        ),
                ),
        ),
        const SizedBox(height: 18),
        _Panel(
          title: 'Comece por aqui',
          child: Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              OutlinedButton.icon(
                onPressed: () => onAddEntry(kind: EntryKind.expense),
                icon: const Icon(Icons.remove_circle_outline),
                label: const Text('Adicionar despesa'),
              ),
              OutlinedButton.icon(
                onPressed: () => onAddEntry(kind: EntryKind.income),
                icon: const Icon(Icons.add_circle_outline),
                label: const Text('Adicionar receita'),
              ),
              OutlinedButton.icon(
                onPressed: onAddInvestment,
                icon: const Icon(Icons.show_chart_rounded),
                label: const Text('Adicionar investimento'),
              ),
              FilledButton.icon(
                onPressed: () => onNavigate(FinancePage.assistant),
                icon: const Icon(Icons.auto_awesome),
                label: const Text('Usar assistente IA'),
              ),
            ],
          ),
        ),
        const SizedBox(height: 18),
        _Panel(
          title: 'Últimas movimentações',
          action: TextButton(
            onPressed: () => onNavigate(FinancePage.transactions),
            child: const Text('Ver todas'),
          ),
          child: entries.isEmpty
              ? const _HelpfulEmpty(
                  icon: Icons.receipt_long_outlined,
                  title: 'Sua linha do tempo começa aqui',
                  text:
                      'Registre uma receita ou despesa para visualizar seu resumo mensal.',
                )
              : Column(
                  children: entries
                      .take(5)
                      .map(
                        (entry) =>
                            _EntryRow(entry: entry, hideValues: hideValues),
                      )
                      .toList(),
                ),
        ),
      ],
    );
  }
}

class _MobileDashboard extends StatelessWidget {
  const _MobileDashboard({
    required this.entries,
    required this.income,
    required this.expense,
    required this.balance,
    required this.profileName,
    required this.hideValues,
    required this.onNavigate,
    required this.onAddEntry,
  });

  final List<FinanceEntry> entries;
  final double income;
  final double expense;
  final double balance;
  final String profileName;
  final bool hideValues;
  final ValueChanged<FinancePage> onNavigate;
  final Future<void> Function({EntryKind kind}) onAddEntry;

  @override
  Widget build(BuildContext context) {
    final firstName = profileName.trim().split(RegExp(r'\s+')).first;
    final recentEntries = entries.take(4).toList();
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 28),
      children: [
        Text(
          'Bem-vindo de volta',
          style: Theme.of(
            context,
          ).textTheme.bodyMedium?.copyWith(color: AppColors.textMuted),
        ),
        const SizedBox(height: 3),
        Text(
          firstName == 'Minha' ? 'Seu resumo financeiro' : firstName,
          style: Theme.of(
            context,
          ).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 18),
        _MobileBalanceCard(
          balance: balance,
          income: income,
          expense: expense,
          hideValues: hideValues,
        ),
        const SizedBox(height: 22),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceAround,
          children: [
            _MobileQuickAction(
              icon: Icons.north_east_rounded,
              label: 'Despesa',
              color: AppColors.negative,
              onTap: () => onAddEntry(kind: EntryKind.expense),
            ),
            _MobileQuickAction(
              icon: Icons.south_west_rounded,
              label: 'Receita',
              color: AppColors.positive,
              onTap: () => onAddEntry(kind: EntryKind.income),
            ),
            _MobileQuickAction(
              icon: Icons.credit_card_outlined,
              label: 'Cartões',
              color: AppColors.info,
              onTap: () => onNavigate(FinancePage.cards),
            ),
            _MobileQuickAction(
              icon: Icons.flag_outlined,
              label: 'Metas',
              color: AppColors.warning,
              onTap: () => onNavigate(FinancePage.goals),
            ),
          ],
        ),
        const SizedBox(height: 26),
        Row(
          children: [
            Expanded(
              child: Text(
                'Transações recentes',
                style: Theme.of(
                  context,
                ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800),
              ),
            ),
            TextButton(
              onPressed: () => onNavigate(FinancePage.transactions),
              child: const Text('Ver todas'),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Container(
          decoration: BoxDecoration(
            color: AppColors.surfaceElevated.withValues(alpha: 0.9),
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: AppColors.border),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
          child: recentEntries.isEmpty
              ? const _HelpfulEmpty(
                  icon: Icons.receipt_long_outlined,
                  title: 'Nenhuma movimentação ainda',
                  text:
                      'Use os atalhos acima para registrar seu primeiro valor.',
                )
              : Column(
                  children: [
                    for (
                      var index = 0;
                      index < recentEntries.length;
                      index++
                    ) ...[
                      _EntryRow(
                        entry: recentEntries[index],
                        hideValues: hideValues,
                      ),
                      if (index < recentEntries.length - 1)
                        const Divider(height: 1),
                    ],
                  ],
                ),
        ),
      ],
    );
  }
}

class _MobileBalanceCard extends StatelessWidget {
  const _MobileBalanceCard({
    required this.balance,
    required this.income,
    required this.expense,
    required this.hideValues,
  });

  final double balance;
  final double income;
  final double expense;
  final bool hideValues;

  @override
  Widget build(BuildContext context) => Container(
    height: 205,
    clipBehavior: Clip.antiAlias,
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(28),
      gradient: const LinearGradient(
        colors: [Color(0xFF39216F), Color(0xFF172B61)],
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
      ),
      boxShadow: const [
        BoxShadow(
          color: Color(0x559B7BFF),
          blurRadius: 30,
          offset: Offset(0, 14),
        ),
      ],
    ),
    child: Stack(
      children: [
        const Positioned(
          right: -52,
          top: -62,
          child: _CardGlow(size: 180, color: Color(0x335DA9FF)),
        ),
        const Positioned(
          left: -58,
          bottom: -82,
          child: _CardGlow(size: 190, color: Color(0x339B7BFF)),
        ),
        Padding(
          padding: const EdgeInsets.all(22),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(
                    Icons.account_balance_wallet_outlined,
                    color: Colors.white70,
                  ),
                  const Spacer(),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: const Text(
                      'CONTA PRINCIPAL',
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 1.2,
                        color: Colors.white70,
                      ),
                    ),
                  ),
                ],
              ),
              const Spacer(),
              const Text(
                'Saldo atual',
                style: TextStyle(color: Colors.white70),
              ),
              const SizedBox(height: 5),
              _FinancialValue(
                value: balance,
                hidden: hideValues,
                style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                  color: Colors.white,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const Spacer(),
              Row(
                children: [
                  Expanded(
                    child: _BalanceDetail(
                      label: 'Entradas',
                      value: income,
                      hideValues: hideValues,
                    ),
                  ),
                  Expanded(
                    child: _BalanceDetail(
                      label: 'Saídas',
                      value: expense,
                      hideValues: hideValues,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

class _CardGlow extends StatelessWidget {
  const _CardGlow({required this.size, required this.color});
  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    decoration: BoxDecoration(color: color, shape: BoxShape.circle),
  );
}

class _BalanceDetail extends StatelessWidget {
  const _BalanceDetail({
    required this.label,
    required this.value,
    required this.hideValues,
  });
  final String label;
  final double value;
  final bool hideValues;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(label, style: const TextStyle(color: Colors.white60, fontSize: 11)),
      const SizedBox(height: 2),
      _FinancialValue(
        value: value,
        hidden: hideValues,
        style: const TextStyle(
          color: Colors.white,
          fontWeight: FontWeight.w700,
          fontSize: 13,
        ),
      ),
    ],
  );
}

class _MobileQuickAction extends StatelessWidget {
  const _MobileQuickAction({
    required this.icon,
    required this.label,
    required this.color,
    required this.onTap,
  });
  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 76,
    child: Column(
      children: [
        Material(
          color: color.withValues(alpha: 0.14),
          shape: const CircleBorder(),
          child: InkWell(
            onTap: onTap,
            customBorder: const CircleBorder(),
            child: SizedBox(
              width: 56,
              height: 56,
              child: Icon(icon, color: color, size: 25),
            ),
          ),
        ),
        const SizedBox(height: 8),
        Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: Theme.of(context).textTheme.labelSmall?.copyWith(
            color: AppColors.textSecondary,
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    ),
  );
}

class _TransactionsPage extends StatefulWidget {
  const _TransactionsPage({
    required this.entries,
    required this.hideValues,
    required this.searchController,
    required this.onAdd,
  });
  final List<FinanceEntry> entries;
  final bool hideValues;
  final TextEditingController searchController;
  final Future<void> Function({EntryKind kind}) onAdd;
  @override
  State<_TransactionsPage> createState() => _TransactionsPageState();
}

class _TransactionsPageState extends State<_TransactionsPage> {
  String _filter = 'all';

  @override
  void initState() {
    super.initState();
    widget.searchController.addListener(_onSearchChanged);
  }

  @override
  void dispose() {
    widget.searchController.removeListener(_onSearchChanged);
    super.dispose();
  }

  void _onSearchChanged() => setState(() {});

  bool _matchesFilter(FinanceEntry entry) => switch (_filter) {
    'income' => entry.kind == EntryKind.income,
    'expense' => entry.kind == EntryKind.expense,
    'investment' => entry.kind == EntryKind.investment,
    'crypto' =>
      entry.kind == EntryKind.cryptoBuy ||
          entry.kind == EntryKind.cryptoSell ||
          entry.kind == EntryKind.cryptoConversion,
    _ => true,
  };

  @override
  Widget build(BuildContext context) {
    final term = widget.searchController.text.trim().toLowerCase();
    final items = widget.entries
        .where(
          (entry) =>
              _matchesFilter(entry) &&
              ('${entry.description} ${entry.category}').toLowerCase().contains(
                term,
              ),
        )
        .toList();
    return ListView(
      padding: _pagePadding(context),
      children: [
        _PageHeader(
          title: 'Movimentações',
          subtitle:
              'Receitas, despesas, investimentos e cripto em uma única linha do tempo.',
          action: FilledButton.icon(
            onPressed: () => widget.onAdd(kind: EntryKind.expense),
            icon: const Icon(Icons.add),
            label: const Text('Nova movimentação'),
          ),
        ),
        const SizedBox(height: 22),
        _Panel(
          title: 'Filtros',
          child: Wrap(
            spacing: 12,
            runSpacing: 10,
            children: [
              SizedBox(
                width: 290,
                child: TextField(
                  controller: widget.searchController,
                  decoration: const InputDecoration(
                    prefixIcon: Icon(Icons.search),
                    hintText: 'Buscar descrição ou categoria',
                  ),
                ),
              ),
              ChoiceChip(
                label: const Text('Todas'),
                selected: _filter == 'all',
                onSelected: (_) => setState(() => _filter = 'all'),
              ),
              ChoiceChip(
                label: const Text('Receitas'),
                selected: _filter == 'income',
                onSelected: (_) => setState(() => _filter = 'income'),
              ),
              ChoiceChip(
                label: const Text('Despesas'),
                selected: _filter == 'expense',
                onSelected: (_) => setState(() => _filter = 'expense'),
              ),
              ChoiceChip(
                label: const Text('Investimentos'),
                selected: _filter == 'investment',
                onSelected: (_) => setState(() => _filter = 'investment'),
              ),
              ChoiceChip(
                label: const Text('Cripto'),
                selected: _filter == 'crypto',
                onSelected: (_) => setState(() => _filter = 'crypto'),
              ),
            ],
          ),
        ),
        const SizedBox(height: 18),
        _Panel(
          title: '${items.length} movimentação(ões)',
          child: items.isEmpty
              ? _HelpfulEmpty(
                  icon: Icons.filter_alt_off_outlined,
                  title: 'Nada por aqui ainda',
                  text: 'Ajuste seus filtros ou adicione uma movimentação.',
                  action: FilledButton(
                    onPressed: () => widget.onAdd(kind: EntryKind.expense),
                    child: const Text('Adicionar despesa'),
                  ),
                )
              : Column(
                  children: items
                      .map(
                        (entry) => _EntryRow(
                          entry: entry,
                          hideValues: widget.hideValues,
                          detailed: true,
                        ),
                      )
                      .toList(),
                ),
        ),
      ],
    );
  }
}

class _InvestmentsPage extends StatelessWidget {
  const _InvestmentsPage({
    required this.items,
    required this.hideValues,
    required this.onAdd,
  });
  final List<InvestmentItem> items;
  final bool hideValues;
  final Future<void> Function() onAdd;
  @override
  Widget build(BuildContext context) {
    final total = items.fold(0.0, (sum, item) => sum + item.amount);
    return ListView(
      padding: _pagePadding(context),
      children: [
        _PageHeader(
          title: 'Investimentos',
          subtitle: 'Acompanhe patrimônio, renda fixa e evolução.',
          action: FilledButton.icon(
            onPressed: onAdd,
            icon: const Icon(Icons.add),
            label: const Text('Adicionar investimento'),
          ),
        ),
        const SizedBox(height: 22),
        _HeroCard(
          value: total,
          hideValues: hideValues,
          label: 'Total investido',
        ),
        const SizedBox(height: 18),
        _Panel(
          title: 'Sua carteira',
          child: items.isEmpty
              ? _HelpfulEmpty(
                  icon: Icons.show_chart_rounded,
                  title: 'Comece sua carteira',
                  text:
                      'Adicione um CDB, ação, ETF ou outro investimento para acompanhar o patrimônio.',
                  action: FilledButton.icon(
                    onPressed: onAdd,
                    icon: const Icon(Icons.add),
                    label: const Text('Adicionar investimento'),
                  ),
                )
              : Column(
                  children: items
                      .map(
                        (item) => ListTile(
                          contentPadding: const EdgeInsets.symmetric(
                            vertical: 6,
                          ),
                          leading: _FinancialIdentityAvatar(
                            label: item.name,
                            kind: _IdentityKind.investment,
                          ),
                          title: Text(financeInvestmentLabel(item.name)),
                          subtitle: Text(
                            '${item.type} · ${item.institution} · ${item.yieldDescription}',
                          ),
                          trailing: _FinancialValue(
                            value: item.amount,
                            hidden: hideValues,
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                        ),
                      )
                      .toList(),
                ),
        ),
      ],
    );
  }
}

class _CryptoPage extends StatelessWidget {
  const _CryptoPage({
    required this.items,
    required this.hideValues,
    required this.onAdd,
  });
  final List<CryptoItem> items;
  final bool hideValues;
  final Future<void> Function() onAdd;
  @override
  Widget build(BuildContext context) {
    final total =
        _cryptoLedger(items).values.fold(0, (sum, value) => sum + value) / 100;
    return ListView(
      padding: _pagePadding(context),
      children: [
        _PageHeader(
          title: 'Criptomoedas',
          subtitle:
              'Registre compras, vendas e conversões com o assistente ou manualmente.',
          action: FilledButton.icon(
            onPressed: onAdd,
            icon: const Icon(Icons.add),
            label: const Text('Nova operação'),
          ),
        ),
        const SizedBox(height: 22),
        _HeroCard(
          value: total,
          hideValues: hideValues,
          label: 'Alocado em cripto',
        ),
        const SizedBox(height: 18),
        _Panel(
          title: 'Operações recentes',
          child: items.isEmpty
              ? _HelpfulEmpty(
                  icon: Icons.currency_bitcoin,
                  title: 'Sua carteira cripto está vazia',
                  text:
                      'Diga “comprei 5.000 reais de Bitcoin” ao assistente ou registre uma operação.',
                  action: FilledButton(
                    onPressed: onAdd,
                    child: const Text('Adicionar operação'),
                  ),
                )
              : Column(
                  children: items
                      .map(
                        (item) => ListTile(
                          leading: _FinancialIdentityAvatar(
                            label: item.asset,
                            kind: _IdentityKind.crypto,
                          ),
                          title: Text(financeCryptoLabel(item.asset)),
                          subtitle: Text(item.operation),
                          trailing: _FinancialValue(
                            value: item.amount,
                            hidden: hideValues,
                            negative: item.operation == 'Venda',
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                        ),
                      )
                      .toList(),
                ),
        ),
      ],
    );
  }
}

Map<String, int> _cryptoLedger(Iterable<CryptoItem> items) {
  final totals = <String, int>{};
  void add(String asset, int amount) {
    final symbol = financeCryptoLabel(asset).toUpperCase();
    totals.update(
      symbol,
      (current) => current + amount,
      ifAbsent: () => amount,
    );
  }

  for (final item in items) {
    final amount = (item.amount * 100).round();
    switch (item.operation) {
      case 'Venda':
        add(item.asset, -amount);
      case 'Conversão':
        if (item.destination case final String destination) {
          add(item.asset, -amount);
          add(destination, amount);
        }
      default:
        add(item.asset, amount);
    }
  }
  return totals;
}

DateTime _financeDay(DateTime value) =>
    value.toUtc().subtract(const Duration(hours: 3));

(DateTime, DateTime) financeInvoicePeriod(DateTime now, int closingDay) {
  final local = _financeDay(now);
  DateTime dayFor(int month) {
    final lastDay = DateTime.utc(local.year, month + 1, 0).day;
    final day = closingDay.clamp(1, lastDay);
    return DateTime.utc(local.year, month, day);
  }

  final month = local.day > dayFor(local.month).day
      ? local.month + 1
      : local.month;
  const day = Duration(days: 1);
  return (dayFor(month - 1).add(day), dayFor(month).add(day));
}

(int, int) _incomeAndExpenses(Iterable<FinanceEntry> entries) {
  var income = 0;
  var expenses = 0;
  for (final entry in entries) {
    final minor = (entry.amount * 100).round();
    if (entry.kind == EntryKind.income) income += minor;
    if (entry.kind == EntryKind.expense) expenses += minor;
  }
  return (income, expenses);
}

bool _sameFinanceMonth(DateTime left, DateTime right) {
  final first = _financeDay(left);
  final second = _financeDay(right);
  return first.year == second.year && first.month == second.month;
}

double? _manualAmount(String input) {
  final text = input.trim();
  if (!RegExp(
    r'^(?:\d+(?:[,.]\d{1,2})?|\d{1,3}(?:\.\d{3})+(?:,\d{1,2})?)$',
  ).hasMatch(text)) {
    return null;
  }
  final normalized = RegExp(r'\.\d{3}(?:[.,]|$)').hasMatch(text)
      ? text.replaceAll('.', '').replaceAll(',', '.')
      : text.replaceAll(',', '.');
  final amount = double.tryParse(normalized);
  return amount == null ||
          !amount.isFinite ||
          amount < 0.01 ||
          amount > 90071992547409
      ? null
      : amount;
}

class _ReserveGoalDialog extends StatefulWidget {
  const _ReserveGoalDialog({required this.initialMinor});
  final int? initialMinor;
  @override
  State<_ReserveGoalDialog> createState() => _ReserveGoalDialogState();
}

class _ReserveGoalDialogState extends State<_ReserveGoalDialog> {
  late final TextEditingController _controller;
  bool _invalid = false;

  @override
  void initState() {
    super.initState();
    final minor = widget.initialMinor;
    _controller = TextEditingController(
      text: minor == null
          ? ''
          : (minor / 100).toStringAsFixed(2).replaceAll('.', ','),
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _save() {
    final value = _manualAmount(_controller.text);
    if (value == null) {
      setState(() => _invalid = true);
      return;
    }
    Navigator.pop(context, (value * 100).round());
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Meta de reserva e renda fixa'),
    content: TextField(
      controller: _controller,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      decoration: InputDecoration(
        labelText: 'Valor da meta',
        errorText: _invalid ? 'Informe um valor em reais' : null,
      ),
      onSubmitted: (_) => _save(),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancelar'),
      ),
      FilledButton(onPressed: _save, child: const Text('Salvar')),
    ],
  );
}

class _GoalsPage extends StatelessWidget {
  const _GoalsPage({
    required this.items,
    required this.hideValues,
    required this.targetMinor,
    required this.onEdit,
  });
  final List<InvestmentItem> items;
  final int? targetMinor;
  final VoidCallback onEdit;
  final bool hideValues;
  @override
  Widget build(BuildContext context) {
    final fixed = items
        .where(
          (item) => const [
            'CDB',
            'LCI',
            'LCA',
            'Tesouro',
            'Renda fixa',
          ].contains(item.type),
        )
        .toList();
    final total = fixed.fold(0.0, (sum, item) => sum + item.amount);
    final target = targetMinor;
    final progress = target == null
        ? null
        : (total * 100 / target).clamp(0.0, 1.0);
    return ListView(
      padding: _pagePadding(context),
      children: [
        _PageHeader(
          title: 'Metas',
          subtitle: 'Acompanhe sua reserva e renda fixa.',
          action: OutlinedButton(
            onPressed: onEdit,
            child: Text(target == null ? 'Definir meta' : 'Editar meta'),
          ),
        ),
        const SizedBox(height: 22),
        _Panel(
          title: 'Progresso da renda fixa',
          child: progress == null
              ? const Text(
                  'Defina um valor para acompanhar o progresso da sua reserva.',
                )
              : Center(
                  child: SizedBox(
                    width: 230,
                    height: 230,
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        if (!hideValues)
                          CircularProgressIndicator(
                            value: progress,
                            strokeWidth: 18,
                            backgroundColor: const Color(0xFF342E3D),
                            color: AppColors.brand,
                          ),
                        Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              hideValues
                                  ? 'Renda fixa'
                                  : '${(progress * 100).round()}% da meta',
                            ),
                            _FinancialValue(
                              value: total,
                              hidden: hideValues,
                              style: Theme.of(context).textTheme.titleLarge,
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
        ),
        const SizedBox(height: 18),
        _Panel(
          title: 'Composição',
          child: fixed.isEmpty
              ? const Text(
                  'Adicione um investimento de renda fixa para iniciar.',
                )
              : Column(
                  children: fixed
                      .map(
                        (item) => ListTile(
                          title: Text(item.name),
                          subtitle: Text(item.type),
                          trailing: _FinancialValue(
                            value: item.amount,
                            hidden: hideValues,
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                        ),
                      )
                      .toList(),
                ),
        ),
      ],
    );
  }
}

class _CardsPage extends StatelessWidget {
  const _CardsPage({
    required this.entries,
    required this.closingDay,
    required this.onEditClosingDay,
    required this.hideValues,
    required this.onAdd,
  });
  final List<FinanceEntry> entries;
  final int closingDay;
  final VoidCallback onEditClosingDay;
  final bool hideValues;
  final Future<void> Function({EntryKind kind, bool isCard}) onAdd;
  @override
  Widget build(BuildContext context) {
    final (start, end) = financeInvoicePeriod(DateTime.now(), closingDay);
    final cardEntries = entries
        .where(
          (item) =>
              item.kind == EntryKind.expense &&
              item.isCard &&
              !_financeDay(item.date).isBefore(start) &&
              _financeDay(item.date).isBefore(end),
        )
        .toList();
    final invoice = cardEntries.fold(0.0, (sum, item) => sum + item.amount);
    const limit = 5000.0;
    return ListView(
      padding: _pagePadding(context),
      children: [
        _PageHeader(
          title: 'Cartões',
          subtitle: 'Somente despesas informadas como cartão entram na fatura.',
          action: FilledButton.icon(
            onPressed: () => onAdd(kind: EntryKind.expense, isCard: true),
            icon: const Icon(Icons.add),
            label: const Text('Adicionar lançamento'),
          ),
        ),
        const SizedBox(height: 22),
        _Panel(
          title: 'Fatura atual',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _FinancialValue(
                value: invoice,
                hidden: hideValues,
                style: Theme.of(context).textTheme.displaySmall,
              ),
              TextButton(
                onPressed: onEditClosingDay,
                child: Text(
                  'Fechamento: ${closingDay == 31 ? 'último dia do mês' : 'dia $closingDay'}',
                ),
              ),
              if (!hideValues) ...[
                const SizedBox(height: 12),
                LinearProgressIndicator(
                  value: (invoice / limit).clamp(0.0, 1.0),
                ),
                const SizedBox(height: 8),
                const Text(
                  'Limite de referência: R\$ 5.000,00',
                  style: TextStyle(color: Colors.white70),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 18),
        _Panel(
          title: 'Lançamentos',
          child: cardEntries.isEmpty
              ? _HelpfulEmpty(
                  icon: Icons.credit_card_outlined,
                  title: 'Nenhum lançamento na fatura',
                  text:
                      'Diga “paguei R\$ 50 no cartão” ou adicione uma despesa nesta tela.',
                  action: FilledButton(
                    onPressed: () =>
                        onAdd(kind: EntryKind.expense, isCard: true),
                    child: const Text('Adicionar despesa'),
                  ),
                )
              : Column(
                  children: cardEntries
                      .map(
                        (item) =>
                            _EntryRow(entry: item, hideValues: hideValues),
                      )
                      .toList(),
                ),
        ),
      ],
    );
  }
}

class _ReportsPage extends StatelessWidget {
  const _ReportsPage({required this.entries, required this.hideValues});
  final List<FinanceEntry> entries;
  final bool hideValues;
  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final monthEntries = entries
        .where((item) => _sameFinanceMonth(item.date, now))
        .toList();
    final (income, expense) = _incomeAndExpenses(monthEntries);
    return ListView(
      padding: _pagePadding(context),
      children: [
        _PageHeader(
          title: 'Relatórios',
          subtitle: 'Resumo financeiro do período atual.',
        ),
        const SizedBox(height: 22),
        _Panel(
          title: 'Fluxo mensal',
          child: monthEntries.isEmpty
              ? const _HelpfulEmpty(
                  icon: Icons.insights_outlined,
                  title: 'Ainda não há dados suficientes',
                  text:
                      'Adicione receitas ou despesas para gerar seus relatórios.',
                )
              : Column(
                  children: [
                    _ReportRow(
                      label: 'Receitas',
                      value: income / 100,
                      hideValues: hideValues,
                      color: AppColors.positive,
                    ),
                    _ReportRow(
                      label: 'Despesas',
                      value: expense / 100,
                      hideValues: hideValues,
                      color: AppColors.negative,
                    ),
                    const Divider(),
                    _ReportRow(
                      label: 'Resultado',
                      value: (income - expense) / 100,
                      hideValues: hideValues,
                      color: AppColors.brand,
                    ),
                  ],
                ),
        ),
      ],
    );
  }
}

class _SettingsPage extends StatelessWidget {
  const _SettingsPage({
    required this.hideValues,
    required this.sidebarCollapsed,
    required this.profileName,
    required this.profileInitials,
    required this.onTogglePrivacy,
    required this.onToggleSidebar,
    required this.onResetAccount,
    required this.onSignOut,
    required this.onOpenAssistant,
    required this.onEditProfile,
    required this.onOpenTour,
  });
  final bool hideValues;
  final bool sidebarCollapsed;
  final String profileName;
  final String profileInitials;
  final VoidCallback onTogglePrivacy;
  final VoidCallback onToggleSidebar;
  final Future<void> Function() onResetAccount;
  final Future<void> Function() onSignOut;
  final VoidCallback onOpenAssistant;
  final Future<void> Function() onEditProfile;
  final Future<void> Function() onOpenTour;

  @override
  Widget build(BuildContext context) => ListView(
    padding: _pagePadding(context),
    children: [
      const _PageHeader(
        title: 'Configurações',
        subtitle: 'Privacidade, experiência e dados da sua conta.',
      ),
      const SizedBox(height: 22),
      _Panel(
        title: 'Perfil',
        child: ListTile(
          contentPadding: EdgeInsets.zero,
          leading: CircleAvatar(child: Text(profileInitials)),
          title: Text(profileName),
          subtitle: const Text('Nome exibido no avatar e em sua conta.'),
          trailing: OutlinedButton(
            onPressed: onEditProfile,
            child: const Text('Editar'),
          ),
        ),
      ),
      const SizedBox(height: 18),
      _Panel(
        title: 'Acesso à conta',
        child: ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const CircleAvatar(child: Icon(Icons.logout_rounded)),
          title: const Text('Sair e entrar em outra conta'),
          subtitle: const Text(
            'Encerra a sessão deste navegador. Seus dados continuam salvos na conta atual.',
          ),
          trailing: FilledButton.tonalIcon(
            onPressed: onSignOut,
            icon: const Icon(Icons.logout_rounded),
            label: const Text('Sair'),
          ),
        ),
      ),
      const SizedBox(height: 18),
      _Panel(
        title: 'Privacidade e aparência',
        child: Column(
          children: [
            SwitchListTile.adaptive(
              contentPadding: EdgeInsets.zero,
              secondary: const Icon(Icons.visibility_outlined),
              title: const Text('Ocultar valores financeiros'),
              subtitle: const Text(
                'Esconde saldos e valores em todas as telas.',
              ),
              value: hideValues,
              onChanged: (_) => onTogglePrivacy(),
            ),
            if (MediaQuery.sizeOf(context).width >= AppBreakpoints.expanded)
              SwitchListTile.adaptive(
                contentPadding: EdgeInsets.zero,
                secondary: const Icon(Icons.vertical_split_outlined),
                title: const Text('Menu compacto'),
                subtitle: const Text('Reduz a barra lateral em telas grandes.'),
                value: sidebarCollapsed,
                onChanged: (_) => onToggleSidebar(),
              ),
          ],
        ),
      ),
      const SizedBox(height: 18),
      _Panel(
        title: 'Assistente Financeiro',
        child: ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const CircleAvatar(child: Icon(Icons.auto_awesome)),
          title: const Text('Assistente sempre disponível'),
          subtitle: const Text(
            'Use a bolha fixa para registrar movimentações por linguagem natural.',
          ),
          trailing: OutlinedButton(
            onPressed: onOpenAssistant,
            child: const Text('Abrir IA'),
          ),
        ),
      ),
      const SizedBox(height: 18),
      _Panel(
        title: 'Ajuda',
        child: ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const CircleAvatar(child: Icon(Icons.explore_outlined)),
          title: const Text('Conheça o Finance AI'),
          subtitle: const Text(
            'Veja novamente o tour com os principais recursos do aplicativo.',
          ),
          trailing: OutlinedButton.icon(
            onPressed: onOpenTour,
            icon: const Icon(Icons.play_arrow_rounded),
            label: const Text('Ver tour'),
          ),
        ),
      ),
      const SizedBox(height: 18),
      _Panel(
        title: 'Dados da conta',
        child: ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const CircleAvatar(
            backgroundColor: Color(0xFF5A2933),
            child: Icon(Icons.delete_outline_rounded),
          ),
          title: const Text('Zerar valores da conta'),
          subtitle: const Text(
            'Remove todos os valores ativos do saldo, relatórios, investimentos e fatura. A confirmação é obrigatória.',
          ),
          trailing: FilledButton.tonal(
            onPressed: onResetAccount,
            child: const Text('Zerar conta'),
          ),
        ),
      ),
    ],
  );
}

class _TourStep {
  const _TourStep({
    required this.icon,
    required this.title,
    required this.description,
    required this.tip,
    required this.color,
  });

  final IconData icon;
  final String title;
  final String description;
  final String tip;
  final Color color;
}

class _AppTourDialog extends StatefulWidget {
  const _AppTourDialog();

  @override
  State<_AppTourDialog> createState() => _AppTourDialogState();
}

class _AppTourDialogState extends State<_AppTourDialog> {
  static const _steps = <_TourStep>[
    _TourStep(
      icon: Icons.space_dashboard_rounded,
      title: 'Sua vida financeira em um olhar',
      description:
          'O Início reúne saldo, gastos do mês, investimentos e movimentações recentes.',
      tip: 'Toque no olho do topo para ocultar valores quando precisar.',
      color: AppColors.brand,
    ),
    _TourStep(
      icon: Icons.add_circle_outline_rounded,
      title: 'Registre cada movimentação',
      description:
          'Adicione despesas, receitas, investimentos, cartões e criptomoedas pelos formulários do app.',
      tip:
          'No celular, o botão + acompanha as telas em que você pode adicionar dados.',
      color: AppColors.positive,
    ),
    _TourStep(
      icon: Icons.alternate_email_rounded,
      title: 'Use comandos rápidos na IA',
      description:
          'Abra a IA e digite @. As sugestões aparecem logo acima do campo para salvar direto no lugar certo.',
      tip: '@despesa mercado 50  •  @cripto Bitcoin 100',
      color: AppColors.crypto,
    ),
    _TourStep(
      icon: Icons.navigation_rounded,
      title: 'Navegue sem se perder',
      description:
          'A barra inferior leva ao Início, Movimentos, IA e Investimentos. Em Mais ficam os outros recursos.',
      tip:
          'Relatórios, metas, cartões, criptomoedas e perfil ficam no menu Mais.',
      color: Color(0xFF60A5FA),
    ),
    _TourStep(
      icon: Icons.verified_user_outlined,
      title: 'Sua conta, seus dados',
      description:
          'Cada conta mantém seus próprios dados. No Perfil você edita o nome, controla a privacidade e pode sair.',
      tip: 'Você pode repetir este tour em Mais › Perfil e ajustes › Ver tour.',
      color: Color(0xFFC4B5FD),
    ),
  ];

  final _controller = PageController();
  int _index = 0;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _next() {
    if (_index == _steps.length - 1) {
      Navigator.pop(context);
      return;
    }
    _controller.nextPage(
      duration: const Duration(milliseconds: 280),
      curve: Curves.easeOutCubic,
    );
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final dialogHeight = (size.height - 40).clamp(430.0, 640.0);
    return PopScope(
      canPop: false,
      child: Dialog(
        insetPadding: const EdgeInsets.all(16),
        clipBehavior: Clip.antiAlias,
        child: SizedBox(
          width: 520,
          height: dialogHeight,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 14, 12, 0),
                child: Row(
                  children: [
                    Text(
                      '${_index + 1} de ${_steps.length}',
                      style: Theme.of(
                        context,
                      ).textTheme.labelLarge?.copyWith(color: Colors.white60),
                    ),
                    const Spacer(),
                    TextButton(
                      onPressed: () => Navigator.pop(context),
                      child: const Text('Pular tour'),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: PageView.builder(
                  controller: _controller,
                  itemCount: _steps.length,
                  onPageChanged: (value) => setState(() => _index = value),
                  itemBuilder: (context, index) =>
                      _TourStepView(step: _steps[index]),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
                child: Row(
                  children: [
                    for (var index = 0; index < _steps.length; index++)
                      AnimatedContainer(
                        duration: const Duration(milliseconds: 180),
                        width: index == _index ? 24 : 8,
                        height: 8,
                        margin: const EdgeInsets.only(right: 6),
                        decoration: BoxDecoration(
                          color: index == _index
                              ? _steps[_index].color
                              : Colors.white24,
                          borderRadius: BorderRadius.circular(99),
                        ),
                      ),
                    const Spacer(),
                    FilledButton.icon(
                      onPressed: _next,
                      icon: Icon(
                        _index == _steps.length - 1
                            ? Icons.check_rounded
                            : Icons.arrow_forward_rounded,
                      ),
                      label: Text(
                        _index == _steps.length - 1 ? 'Começar' : 'Próximo',
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TourStepView extends StatelessWidget {
  const _TourStepView({required this.step});

  final _TourStep step;

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    padding: const EdgeInsets.fromLTRB(26, 16, 26, 12),
    child: Column(
      children: [
        Container(
          width: 112,
          height: 112,
          decoration: BoxDecoration(
            color: step.color.withValues(alpha: 0.14),
            shape: BoxShape.circle,
            border: Border.all(color: step.color.withValues(alpha: 0.38)),
          ),
          child: Icon(step.icon, size: 54, color: step.color),
        ),
        const SizedBox(height: 28),
        Text(
          step.title,
          textAlign: TextAlign.center,
          style: Theme.of(
            context,
          ).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 14),
        Text(
          step.description,
          textAlign: TextAlign.center,
          style: Theme.of(
            context,
          ).textTheme.bodyLarge?.copyWith(color: Colors.white70, height: 1.45),
        ),
        const SizedBox(height: 24),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: step.color.withValues(alpha: 0.1),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: step.color.withValues(alpha: 0.24)),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.lightbulb_outline_rounded, color: step.color),
              const SizedBox(width: 12),
              Expanded(child: Text(step.tip)),
            ],
          ),
        ),
      ],
    ),
  );
}

class _ReportRow extends StatelessWidget {
  const _ReportRow({
    required this.label,
    required this.value,
    required this.hideValues,
    required this.color,
  });
  final String label;
  final double value;
  final bool hideValues;
  final Color color;
  @override
  Widget build(BuildContext context) {
    final compact = MediaQuery.sizeOf(context).width < AppBreakpoints.compact;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        children: [
          Expanded(child: Text(label)),
          if (!hideValues)
            SizedBox(
              width: compact ? 64 : 130,
              child: LinearProgressIndicator(
                value: value <= 0 ? 0 : (value / 10000).clamp(0.0, 1.0),
                color: color,
                backgroundColor: const Color(0xFF342E3D),
              ),
            ),
          SizedBox(width: compact ? 8 : 16),
          _FinancialValue(
            value: value,
            hidden: hideValues,
            style: Theme.of(context).textTheme.titleMedium,
          ),
        ],
      ),
    );
  }
}

class _CashflowChart extends StatelessWidget {
  const _CashflowChart({required this.income, required this.expense});
  final double income;
  final double expense;
  @override
  Widget build(BuildContext context) {
    final max = [income, expense, 1.0].reduce((a, b) => a > b ? a : b);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Entradas e saídas',
          style: TextStyle(fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 18),
        SizedBox(
          height: 150,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: _ChartBar(
                  label: 'Receitas',
                  value: income,
                  height: income / max,
                  color: AppColors.positive,
                ),
              ),
              const SizedBox(width: 24),
              Expanded(
                child: _ChartBar(
                  label: 'Despesas',
                  value: expense,
                  height: expense / max,
                  color: AppColors.negative,
                ),
              ),
              const SizedBox(width: 24),
              Expanded(
                child: _ChartBar(
                  label: 'Resultado',
                  value: income - expense,
                  height: (income - expense).abs() / max,
                  color: AppColors.brand,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _ChartBar extends StatelessWidget {
  const _ChartBar({
    required this.label,
    required this.value,
    required this.height,
    required this.color,
  });
  final String label;
  final double value;
  final double height;
  final Color color;
  @override
  Widget build(BuildContext context) => Column(
    mainAxisAlignment: MainAxisAlignment.end,
    children: [
      Expanded(
        child: Align(
          alignment: Alignment.bottomCenter,
          child: Tooltip(
            message: 'R\$ ${value.toStringAsFixed(2)}',
            child: AnimatedContainer(
              duration: AppAnimations.standard,
              width: 48,
              height: (118 * height.clamp(0.06, 1.0)).toDouble(),
              decoration: BoxDecoration(
                color: color,
                borderRadius: const BorderRadius.vertical(
                  top: Radius.circular(10),
                ),
              ),
            ),
          ),
        ),
      ),
      const SizedBox(height: 8),
      Text(
        label,
        style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
        overflow: TextOverflow.ellipsis,
      ),
    ],
  );
}

class _AllocationSummary extends StatelessWidget {
  const _AllocationSummary({
    required this.investments,
    required this.available,
    required this.hideValues,
  });
  final double investments;
  final double available;
  final bool hideValues;
  @override
  Widget build(BuildContext context) {
    final total = investments + available;
    final ratio = total <= 0 ? 0.0 : investments / total;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Distribuição',
          style: TextStyle(fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 16),
        Row(
          children: [
            SizedBox(
              width: 76,
              height: 76,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  CircularProgressIndicator(
                    value: ratio,
                    strokeWidth: 9,
                    color: AppColors.info,
                    backgroundColor: AppColors.border,
                  ),
                  Text(
                    '${(ratio * 100).round()}%',
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 18),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _AllocationLine(
                    label: 'Disponível',
                    value: available,
                    hidden: hideValues,
                    color: AppColors.brand,
                  ),
                  const SizedBox(height: 9),
                  _AllocationLine(
                    label: 'Investimentos',
                    value: investments,
                    hidden: hideValues,
                    color: AppColors.info,
                  ),
                ],
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _AllocationLine extends StatelessWidget {
  const _AllocationLine({
    required this.label,
    required this.value,
    required this.hidden,
    required this.color,
  });
  final String label;
  final double value;
  final bool hidden;
  final Color color;
  @override
  Widget build(BuildContext context) => Row(
    children: [
      Container(
        width: 8,
        height: 8,
        decoration: BoxDecoration(color: color, shape: BoxShape.circle),
      ),
      const SizedBox(width: 8),
      Expanded(
        child: Text(
          label,
          style: const TextStyle(fontSize: 13, color: AppColors.textSecondary),
        ),
      ),
      _FinancialValue(
        value: value,
        hidden: hidden,
        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
      ),
    ],
  );
}

class _PageHeader extends StatelessWidget {
  const _PageHeader({required this.title, required this.subtitle, this.action});
  final String title, subtitle;
  final Widget? action;
  @override
  Widget build(BuildContext context) => Wrap(
    alignment: WrapAlignment.spaceBetween,
    crossAxisAlignment: WrapCrossAlignment.center,
    spacing: 16,
    runSpacing: 12,
    children: [
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: Theme.of(context).textTheme.headlineMedium?.copyWith(
              fontSize:
                  MediaQuery.sizeOf(context).width < AppBreakpoints.compact
                  ? 24
                  : null,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 5),
          Text(
            subtitle,
            style: Theme.of(
              context,
            ).textTheme.bodyLarge?.copyWith(color: Colors.white70),
          ),
        ],
      ),
      if (action != null) action!,
    ],
  );
}

class _Panel extends StatelessWidget {
  const _Panel({required this.title, required this.child, this.action});
  final String title;
  final Widget child;
  final Widget? action;
  @override
  Widget build(BuildContext context) {
    final compact = MediaQuery.sizeOf(context).width < AppBreakpoints.compact;
    return Card(
      color: const Color(0xCC1B1722),
      child: Padding(
        padding: EdgeInsets.all(compact ? 16 : 22),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    title,
                    style: Theme.of(context).textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                if (action != null) action!,
              ],
            ),
            const SizedBox(height: 16),
            child,
          ],
        ),
      ),
    );
  }
}

class _HeroCard extends StatelessWidget {
  const _HeroCard({
    required this.value,
    required this.hideValues,
    this.label = 'Patrimônio total',
  });
  final double value;
  final bool hideValues;
  final String label;
  @override
  Widget build(BuildContext context) {
    final compact = MediaQuery.sizeOf(context).width < AppBreakpoints.compact;
    return Container(
      padding: EdgeInsets.all(compact ? 20 : 28),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        gradient: const LinearGradient(
          colors: [Color(0xFF41247D), Color(0xFF112E63)],
        ),
        boxShadow: AppShadows.card,
      ),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.end,
        spacing: 20,
        runSpacing: 20,
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: Theme.of(
                  context,
                ).textTheme.titleMedium?.copyWith(color: Colors.white70),
              ),
              const SizedBox(height: 10),
              _FinancialValue(
                value: value,
                hidden: hideValues,
                style: Theme.of(
                  context,
                ).textTheme.displaySmall?.copyWith(fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 8),
              const Text(
                'Atualizado agora · período atual',
                style: TextStyle(color: Colors.white70),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _MetricCard extends StatelessWidget {
  const _MetricCard({
    required this.label,
    required this.icon,
    required this.value,
    required this.color,
    required this.hideValues,
  });
  final String label;
  final IconData icon;
  final double value;
  final Color color;
  final bool hideValues;
  @override
  Widget build(BuildContext context) {
    final compact = MediaQuery.sizeOf(context).width < AppBreakpoints.compact;
    return Card(
      color: const Color(0xD91B1722),
      child: Padding(
        padding: EdgeInsets.all(compact ? 16 : 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Icon(icon, color: color),
            Text(label, style: const TextStyle(color: Colors.white70)),
            _FinancialValue(
              value: value,
              hidden: hideValues,
              style: Theme.of(
                context,
              ).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700),
            ),
          ],
        ),
      ),
    );
  }
}

enum _IdentityKind { crypto, investment, bank }

class _FinancialIdentityAvatar extends StatelessWidget {
  const _FinancialIdentityAvatar({required this.label, required this.kind});

  final String label;
  final _IdentityKind kind;

  String? get _brandUrl {
    final value = label.trim().toLowerCase();
    if (kind == _IdentityKind.crypto) {
      final symbol = financeCryptoLabel(label).toLowerCase();
      if (const {
        'btc',
        'eth',
        'bnb',
        'sol',
        'ada',
        'doge',
        'xrp',
        'usdt',
        'usdc',
        'avax',
        'dot',
        'link',
        'ltc',
        'trx',
      }.contains(symbol)) {
        return 'https://cdn.jsdelivr.net/gh/spothq/cryptocurrency-icons@master/svg/color/$symbol.svg';
      }
      return null;
    }
    if (kind == _IdentityKind.bank) {
      if (value.contains('nubank')) {
        return 'https://cdn.simpleicons.org/nubank';
      }
      if (value.contains('picpay')) {
        return 'https://cdn.simpleicons.org/picpay';
      }
      if (value.contains('mercado pago')) {
        return 'https://cdn.simpleicons.org/mercadopago';
      }
      return null;
    }
    final ticker = financeInvestmentLabel(label).toUpperCase();
    if (RegExp(r'^[A-Z]{4}\d{1,2}$').hasMatch(ticker)) {
      return 'https://icons.brapi.dev/icons/$ticker.svg';
    }
    return null;
  }

  (String, Color, Color) get _visual {
    final value = label.trim().toLowerCase();
    if (kind == _IdentityKind.bank) {
      if (value.contains('nubank')) {
        return ('Nu', const Color(0xFF820AD1), Colors.white);
      }
      if (value.contains('itaú') || value.contains('itau')) {
        return ('itaú', const Color(0xFFEC7000), Colors.white);
      }
      if (value.contains('bradesco')) {
        return ('B', const Color(0xFFCC092F), Colors.white);
      }
      if (value.contains('santander')) {
        return ('S', const Color(0xFFEC0000), Colors.white);
      }
      if (value.contains('brasil')) {
        return ('BB', const Color(0xFFFFE600), const Color(0xFF0038A8));
      }
      if (value.contains('caixa')) {
        return ('CX', const Color(0xFF0066A6), Colors.white);
      }
      if (value.contains('inter')) {
        return ('inter', const Color(0xFFFF7A00), Colors.white);
      }
      if (value.contains('c6')) {
        return ('C6', const Color(0xFF242424), Colors.white);
      }
      if (value.contains('xp')) {
        return ('XP', const Color(0xFF111111), const Color(0xFFFFD400));
      }
      if (value.contains('picpay')) {
        return ('P', const Color(0xFF21C25E), Colors.white);
      }
      if (value.contains('mercado pago')) {
        return ('MP', const Color(0xFF00AEEF), Colors.white);
      }
      if (value.contains('btg')) {
        return ('BTG', const Color(0xFF162B75), Colors.white);
      }
    }

    final code = kind == _IdentityKind.crypto
        ? financeCryptoLabel(label)
        : financeInvestmentLabel(label);
    final palette = kind == _IdentityKind.crypto
        ? const [
            Color(0xFFF3BA2F),
            Color(0xFF627EEA),
            Color(0xFF14F195),
            Color(0xFF8B5CF6),
            Color(0xFF3B82F6),
          ]
        : const [
            Color(0xFF2563EB),
            Color(0xFF7C3AED),
            Color(0xFF0F766E),
            Color(0xFFB45309),
          ];
    final index =
        code.codeUnits.fold<int>(0, (sum, unit) => sum + unit) % palette.length;
    final shortCode = code.length <= 5
        ? code
        : code
              .split(RegExp(r'\s+'))
              .where((part) => part.isNotEmpty)
              .take(3)
              .map((part) => part[0])
              .join()
              .toUpperCase();
    return (shortCode, palette[index], Colors.white);
  }

  @override
  Widget build(BuildContext context) {
    final visual = _visual;
    final brandUrl = _brandUrl;
    if (brandUrl != null) {
      return Semantics(
        label: 'Logo de $label',
        image: true,
        child: Container(
          width: 42,
          height: 42,
          padding: const EdgeInsets.all(9),
          decoration: BoxDecoration(
            color: Colors.white,
            shape: BoxShape.circle,
            border: Border.all(color: Colors.white.withOpacity(.14)),
          ),
          child: SvgPicture.network(
            brandUrl,
            fit: BoxFit.contain,
            placeholderBuilder: (_) => const SizedBox.square(
              dimension: 18,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
            errorBuilder: (_, _, _) => Center(
              child: Text(
                visual.$1,
                maxLines: 1,
                style: TextStyle(
                  color: visual.$2,
                  fontSize: visual.$1.length > 3 ? 8 : 11,
                  fontWeight: FontWeight.w900,
                ),
              ),
            ),
          ),
        ),
      );
    }
    return CircleAvatar(
      backgroundColor: visual.$2,
      child: Text(
        visual.$1,
        maxLines: 1,
        style: TextStyle(
          color: visual.$3,
          fontSize: visual.$1.length > 3 ? 9 : 12,
          fontWeight: FontWeight.w900,
        ),
      ),
    );
  }
}

class _EntryRow extends StatelessWidget {
  const _EntryRow({
    required this.entry,
    required this.hideValues,
    this.detailed = false,
  });
  final FinanceEntry entry;
  final bool hideValues;
  final bool detailed;
  @override
  Widget build(BuildContext context) {
    final expense = entry.kind == EntryKind.expense;
    final investment = entry.kind == EntryKind.investment;
    final crypto =
        entry.kind == EntryKind.cryptoBuy ||
        entry.kind == EntryKind.cryptoSell ||
        entry.kind == EntryKind.cryptoConversion;
    final outflow =
        expense ||
        investment ||
        entry.kind == EntryKind.cryptoBuy ||
        entry.kind == EntryKind.cryptoConversion;
    final identity = entry.assetLabel;
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(vertical: 5),
      leading: crypto && identity != null
          ? _FinancialIdentityAvatar(
              label: identity,
              kind: _IdentityKind.crypto,
            )
          : investment && identity != null
          ? _FinancialIdentityAvatar(
              label: identity,
              kind: _IdentityKind.investment,
            )
          : !expense && entry.bank != null && entry.bank!.trim().isNotEmpty
          ? _FinancialIdentityAvatar(
              label: entry.bank!,
              kind: _IdentityKind.bank,
            )
          : CircleAvatar(
              backgroundColor: outflow
                  ? const Color(0xFF4A202D)
                  : const Color(0xFF153D35),
              child: Icon(
                outflow ? Icons.arrow_upward : Icons.arrow_downward,
                color: outflow ? AppColors.negative : AppColors.positive,
              ),
            ),
      title: Text(entry.description),
      subtitle: Text(
        detailed
            ? '${entry.category} · ${_date(entry.date)} · ${entry.bank ?? 'Conta principal'}'
            : '${entry.category} · ${_date(entry.date)}${entry.bank == null ? '' : ' · ${entry.bank}'}',
      ),
      trailing: _FinancialValue(
        value: entry.amount,
        hidden: hideValues,
        negative: outflow,
        style: Theme.of(
          context,
        ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
      ),
    );
  }
}

class _FinancialValue extends StatelessWidget {
  const _FinancialValue({
    required this.value,
    required this.hidden,
    required this.style,
    this.negative = false,
  });
  final double value;
  final bool hidden, negative;
  final TextStyle? style;
  @override
  Widget build(BuildContext context) => Text(
    hidden
        ? 'R\$ ••••••'
        : '${negative ? '-' : ''}R\$ ${value.toStringAsFixed(2).replaceAll('.', ',')}',
    style: style?.copyWith(color: negative ? AppColors.negative : style?.color),
    textAlign: TextAlign.right,
  );
}

class _HelpfulEmpty extends StatelessWidget {
  const _HelpfulEmpty({
    required this.icon,
    required this.title,
    required this.text,
    this.action,
  });
  final IconData icon;
  final String title, text;
  final Widget? action;
  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(26),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 46, color: AppColors.brand),
          const SizedBox(height: 14),
          Text(title, style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 8),
          Text(
            text,
            textAlign: TextAlign.center,
            style: const TextStyle(color: Colors.white70),
          ),
          if (action != null) ...[const SizedBox(height: 18), action!],
        ],
      ),
    ),
  );
}

class _EntryForm extends StatefulWidget {
  const _EntryForm({required this.initialKind});
  final EntryKind initialKind;
  @override
  State<_EntryForm> createState() => _EntryFormState();
}

class _EntryFormState extends State<_EntryForm> {
  final amount = TextEditingController();
  final description = TextEditingController();
  final category = TextEditingController();
  late EntryKind kind;
  @override
  void initState() {
    super.initState();
    kind = widget.initialKind;
  }

  @override
  void dispose() {
    amount.dispose();
    description.dispose();
    category.dispose();
    super.dispose();
  }

  void save() {
    final value = _manualAmount(amount.text);
    if (value == null || value <= 0 || description.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Informe valor e descrição válidos.')),
      );
      return;
    }
    Navigator.pop(
      context,
      FinanceEntry(
        id: DateTime.now().microsecondsSinceEpoch.toString(),
        description: description.text.trim(),
        category: category.text.trim().isEmpty
            ? (kind == EntryKind.expense ? 'Outros' : 'Receitas')
            : category.text.trim(),
        amount: value,
        kind: kind,
        date: DateTime.now(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => _FormSheet(
    title: kind == EntryKind.expense ? 'Nova despesa' : 'Nova receita',
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SegmentedButton<EntryKind>(
          segments: const [
            ButtonSegment(
              value: EntryKind.expense,
              label: Text('Despesa'),
              icon: Icon(Icons.arrow_upward),
            ),
            ButtonSegment(
              value: EntryKind.income,
              label: Text('Receita'),
              icon: Icon(Icons.arrow_downward),
            ),
          ],
          selected: {kind},
          onSelectionChanged: (value) => setState(() => kind = value.first),
        ),
        const SizedBox(height: 16),
        TextField(
          controller: amount,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: const InputDecoration(
            labelText: 'Valor',
            prefixText: 'R\$ ',
          ),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: description,
          decoration: const InputDecoration(
            labelText: 'Descrição',
            hintText: 'Ex.: Mercado do bairro',
          ),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: category,
          decoration: const InputDecoration(
            labelText: 'Categoria',
            hintText: 'Ex.: Alimentação',
          ),
        ),
        const SizedBox(height: 24),
        FilledButton(onPressed: save, child: const Text('Salvar movimentação')),
      ],
    ),
  );
}

class _InvestmentForm extends StatefulWidget {
  const _InvestmentForm();
  @override
  State<_InvestmentForm> createState() => _InvestmentFormState();
}

class _InvestmentFormState extends State<_InvestmentForm> {
  final name = TextEditingController();
  final institution = TextEditingController();
  final amount = TextEditingController();
  String type = 'CDB';
  @override
  void dispose() {
    name.dispose();
    institution.dispose();
    amount.dispose();
    super.dispose();
  }

  void save() {
    final value = _manualAmount(amount.text);
    if (value == null || value <= 0 || name.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Informe nome e valor válidos.')),
      );
      return;
    }
    Navigator.pop(
      context,
      InvestmentItem(
        id: 'local-investment-${DateTime.now().microsecondsSinceEpoch}',
        date: DateTime.now(),
        name: name.text.trim(),
        institution: institution.text.trim().isEmpty
            ? 'Instituição não informada'
            : institution.text.trim(),
        type: type,
        amount: value,
        yieldDescription: type == 'CDB' ? '100% do CDI' : 'Em acompanhamento',
      ),
    );
  }

  @override
  Widget build(BuildContext context) => _FormSheet(
    title: 'Novo investimento',
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DropdownButtonFormField(
          value: type,
          items: const [
            DropdownMenuItem(value: 'CDB', child: Text('CDB')),
            DropdownMenuItem(value: 'Ação', child: Text('Ação')),
            DropdownMenuItem(value: 'ETF', child: Text('ETF')),
            DropdownMenuItem(value: 'FII', child: Text('FII')),
          ],
          onChanged: (value) => setState(() => type = value!),
          decoration: const InputDecoration(labelText: 'Tipo'),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: name,
          decoration: const InputDecoration(
            labelText: 'Nome',
            hintText: 'Ex.: CDB Liquidez Diária',
          ),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: institution,
          decoration: const InputDecoration(labelText: 'Instituição'),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: amount,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: const InputDecoration(
            labelText: 'Valor investido',
            prefixText: 'R\$ ',
          ),
        ),
        const SizedBox(height: 24),
        FilledButton(onPressed: save, child: const Text('Salvar investimento')),
      ],
    ),
  );
}

class _CryptoForm extends StatefulWidget {
  const _CryptoForm();
  @override
  State<_CryptoForm> createState() => _CryptoFormState();
}

class _CryptoFormState extends State<_CryptoForm> {
  final asset = TextEditingController(text: 'Bitcoin');
  final destination = TextEditingController();
  final amount = TextEditingController();
  String operation = 'Compra';
  @override
  void dispose() {
    asset.dispose();
    destination.dispose();
    amount.dispose();
    super.dispose();
  }

  void save() {
    final value = _manualAmount(amount.text);
    if (value == null ||
        asset.text.trim().isEmpty ||
        (operation == 'Conversão' &&
            (destination.text.trim().isEmpty ||
                financeCryptoLabel(asset.text) ==
                    financeCryptoLabel(destination.text)))) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Informe ativo e valor válidos.')),
      );
      return;
    }
    Navigator.pop(
      context,
      CryptoItem(
        id: 'local-crypto-${DateTime.now().microsecondsSinceEpoch}',
        date: DateTime.now(),
        asset: asset.text.trim(),
        amount: value,
        operation: operation,
        destination: operation == 'Conversão' ? destination.text.trim() : null,
      ),
    );
  }

  @override
  Widget build(BuildContext context) => _FormSheet(
    title: 'Operação em cripto',
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SegmentedButton<String>(
          segments: const [
            ButtonSegment(value: 'Compra', label: Text('Compra')),
            ButtonSegment(value: 'Venda', label: Text('Venda')),
            ButtonSegment(value: 'Conversão', label: Text('Conversão')),
          ],
          selected: {operation},
          onSelectionChanged: (value) =>
              setState(() => operation = value.first),
        ),
        const SizedBox(height: 16),
        TextField(
          controller: asset,
          decoration: const InputDecoration(
            labelText: 'Ativo',
            hintText: 'Ex.: Bitcoin ou Ethereum',
          ),
        ),
        if (operation == 'Conversão') ...[
          const SizedBox(height: 12),
          TextField(
            controller: destination,
            decoration: const InputDecoration(labelText: 'Ativo de destino'),
          ),
        ],
        const SizedBox(height: 12),
        TextField(
          controller: amount,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: const InputDecoration(
            labelText: 'Valor da operação',
            prefixText: 'R\$ ',
          ),
        ),
        const SizedBox(height: 24),
        FilledButton(onPressed: save, child: const Text('Salvar operação')),
      ],
    ),
  );
}

class _FormSheet extends StatelessWidget {
  const _FormSheet({required this.title, required this.child});
  final String title;
  final Widget child;
  @override
  Widget build(BuildContext context) => SafeArea(
    child: Align(
      alignment: Alignment.bottomCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 620),
        child: Material(
          color: const Color(0xFF211C29),
          borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              24,
              24,
              24,
              24 + MediaQuery.viewInsetsOf(context).bottom,
            ),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: Theme.of(context).textTheme.headlineSmall),
                  const SizedBox(height: 20),
                  child,
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

EdgeInsets _pagePadding(BuildContext context) =>
    MediaQuery.sizeOf(context).width < AppBreakpoints.compact
    ? const EdgeInsets.fromLTRB(16, 14, 16, 24)
    : const EdgeInsets.all(28);

String _date(DateTime value) {
  final local = _financeDay(value);
  return '${local.day.toString().padLeft(2, '0')}/${local.month.toString().padLeft(2, '0')}';
}

String _pageTitle(FinancePage page) => switch (page) {
  FinancePage.dashboard => 'Finance AI',
  FinancePage.transactions => 'Movimentações',
  FinancePage.investments => 'Investimentos',
  FinancePage.crypto => 'Criptomoedas',
  FinancePage.cards => 'Cartões',
  FinancePage.goals => 'Metas',
  FinancePage.reports => 'Relatórios',
  FinancePage.assistant => 'Assistente IA',
  FinancePage.settings => 'Configurações',
};
