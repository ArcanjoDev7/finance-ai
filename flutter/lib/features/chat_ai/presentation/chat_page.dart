import 'package:finance_ai/app/theme/app_theme.dart';
import 'package:finance_ai/core/services/supabase_web_client.dart';
import 'package:finance_ai/features/dashboard/presentation/pages/dashboard_preview_page.dart';
import 'package:flutter/material.dart';

class ChatPage extends StatefulWidget {
  const ChatPage({
    super.key,
    required this.session,
    required this.accessToken,
    required this.hideValues,
    required this.onTransactionCreated,
    required this.onInvestmentCreated,
    required this.onCryptoCreated,
    required this.onAccountReset,
  });
  final ChatSessionState session;
  final String accessToken;
  final bool hideValues;
  final ValueChanged<FinanceEntry> onTransactionCreated;
  final ValueChanged<InvestmentItem> onInvestmentCreated;
  final ValueChanged<CryptoItem> onCryptoCreated;
  final Future<void> Function() onAccountReset;
  @override
  State<ChatPage> createState() => _ChatPageState();
}

class ChatSessionState {
  final List<ChatMessage> messages = [];
  String? sessionId;
  bool historyLoaded = false;
  bool sending = false;
  String? pendingMessage;
  String? pendingId;
}

class ChatMessage {
  const ChatMessage(this.text, {this.user = false, this.action});
  final String text;
  final bool user;
  final Map<String, dynamic>? action;
}

const financeCommandTags = <String>[
  '@despesa',
  '@receita',
  '@investimento',
  '@cripto',
  '@cartao',
];

List<String> filterFinanceCommandSuggestions(String input) {
  final query = input.trimLeft().toLowerCase();
  if (!query.startsWith('@') || query.contains(RegExp(r'\s'))) {
    return const [];
  }
  return financeCommandTags
      .where((command) => command.startsWith(query))
      .toList(growable: false);
}

String? canonicalCryptoTicker(String value) {
  final source = value.toLowerCase();
  const assets = <String, List<String>>{
    'BTC': ['bitcoin', 'biticoin', 'bitcon', 'btc'],
    'ETH': ['ethereum', 'etherium', 'ether', 'eth'],
    'BNB': ['binance coin', 'bnb'],
    'SOL': ['solana', 'sol'],
    'ADA': ['cardano', 'ada'],
    'DOGE': ['dogecoin', 'dogcoin', 'dog coin', 'doge'],
    'XRP': ['ripple', 'xrp'],
    'USDT': ['tether', 'usdt'],
    'USDC': ['usd coin', 'usdc'],
    'AVAX': ['avalanche', 'avax'],
    'DOT': ['polkadot', 'dot'],
    'LINK': ['chainlink', 'link'],
    'LTC': ['litecoin', 'ltc'],
    'TRX': ['tron', 'trx'],
    'TON': ['toncoin', 'ton'],
    'SHIB': ['shiba inu', 'shib'],
  };
  for (final entry in assets.entries) {
    if (entry.value.any(
      (alias) => RegExp('\\b${RegExp.escape(alias)}\\b').hasMatch(source),
    )) {
      return entry.key;
    }
  }
  final words = source
      .split(RegExp(r'[^a-z]+'))
      .where((word) => word.length >= 5)
      .map(
        (word) => word.replaceAllMapped(
          RegExp(r'(.)\1+'),
          (match) => match.group(1)!,
        ),
      );
  const fullNames = <String, String>{
    'bitcoin': 'BTC',
    'ethereum': 'ETH',
    'binancecoin': 'BNB',
    'solana': 'SOL',
    'cardano': 'ADA',
    'dogecoin': 'DOGE',
    'ripple': 'XRP',
    'tether': 'USDT',
    'avalanche': 'AVAX',
    'polkadot': 'DOT',
    'chainlink': 'LINK',
    'litecoin': 'LTC',
    'toncoin': 'TON',
  };
  for (final word in words) {
    for (final candidate in fullNames.entries) {
      final limit = candidate.key.length >= 8 ? 3 : 2;
      if ((word.length - candidate.key.length).abs() <= limit &&
          _editDistance(word, candidate.key) <= limit) {
        return candidate.value;
      }
    }
  }
  return null;
}

int _editDistance(String left, String right) {
  var previous = List<int>.generate(right.length + 1, (index) => index);
  for (var leftIndex = 0; leftIndex < left.length; leftIndex += 1) {
    final current = <int>[leftIndex + 1];
    for (var rightIndex = 0; rightIndex < right.length; rightIndex += 1) {
      final substitution =
          previous[rightIndex] + (left[leftIndex] == right[rightIndex] ? 0 : 1);
      current.add(
        [
          previous[rightIndex + 1] + 1,
          current[rightIndex] + 1,
          substitution,
        ].reduce((a, b) => a < b ? a : b),
      );
    }
    previous = current;
  }
  return previous.last;
}

String? canonicalBankName(String value) {
  final source = value
      .toLowerCase()
      .replaceAll(RegExp('[àáâãä]'), 'a')
      .replaceAll(RegExp('[èéêë]'), 'e')
      .replaceAll(RegExp('[ìíîï]'), 'i')
      .replaceAll(RegExp('[òóôõö]'), 'o')
      .replaceAll(RegExp('[ùúûü]'), 'u');
  const banks = <String, List<String>>{
    'Nubank': ['nubank'],
    'Itaú': ['itau'],
    'Bradesco': ['bradesco'],
    'Santander': ['santander'],
    'Banco do Brasil': ['banco do brasil', ' bb '],
    'Caixa': ['caixa'],
    'Inter': ['banco inter', 'inter'],
    'C6 Bank': ['c6'],
    'BTG Pactual': ['btg'],
    'XP': [' xp '],
    'PicPay': ['picpay'],
    'Mercado Pago': ['mercado pago'],
    'Neon': ['neon'],
    'Safra': ['safra'],
  };
  final padded = ' $source ';
  for (final entry in banks.entries) {
    if (entry.value.any((alias) => padded.contains(alias))) return entry.key;
  }
  return null;
}

String? canonicalMarketAssetName(String value) {
  final source = value.toLowerCase();
  final ticker = RegExp(r'\b([a-z]{4}\d{1,2})\b').firstMatch(source)?.group(1);
  if (ticker != null) return ticker.toUpperCase();
  if (RegExp(r'\bcdb\b').hasMatch(source)) return 'CDB';
  if (RegExp(r'\blci\b').hasMatch(source)) return 'LCI';
  if (RegExp(r'\blca\b').hasMatch(source)) return 'LCA';
  if (RegExp(r'\btesouro\b').hasMatch(source)) return 'Tesouro Direto';
  return null;
}

String cleanFinanceDescription(String value, {required String fallback}) {
  final cleaned = value
      .replaceFirst(RegExp(r'^@\w+\s*', caseSensitive: false), '')
      .replaceAll(RegExp(r'(?:r\$\s*)?\d[\d.,]*', caseSensitive: false), '')
      .replaceAll(
        RegExp(
          r'\b(comprei|cmprei|comprrei|adquiri|gastei|paguei|recebi|ganhei|caiu|depositaram|conto|reais|por|de|em|no|na|do|da)\b',
          caseSensitive: false,
        ),
        ' ',
      )
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  if (cleaned.isEmpty) return fallback;
  return '${cleaned[0].toUpperCase()}${cleaned.substring(1)}';
}

Map<String, dynamic>? parseTaggedFinanceCommand(
  String original,
  double? amount,
) {
  final source = original.toLowerCase();
  final match = RegExp(
    r'^@(cripto|crypto|despesa|dispesa|gasto|saida|cartao|receita|entrada|salario|investimento|investir)\b\s*(.*)$',
  ).firstMatch(source.trim());
  if (match == null) return null;
  final tag = match.group(1)!;
  final details = match.group(2)!.trim();
  if (amount == null) {
    return {
      'intent': 'needs_clarification',
      'answer': 'Informe o valor no mesmo comando. Ex.: @$tag Bitcoin 100',
    };
  }
  final cleanDescription = cleanFinanceDescription(
    details,
    fallback: 'Movimentação',
  );
  if (['despesa', 'dispesa', 'gasto', 'saida', 'cartao'].contains(tag)) {
    return {
      'intent': 'create_expense',
      'amount': amount,
      'description': cleanDescription == 'Movimentação'
          ? 'Despesa'
          : cleanDescription,
      'category': details.contains('mercado') ? 'Alimentação' : 'Outros',
      'account':
          tag == 'cartao' ||
              details.contains('cartão') ||
              details.contains('cartao')
          ? 'Cartão'
          : 'Conta principal',
    };
  }
  if (['receita', 'entrada', 'salario'].contains(tag)) {
    final bank = canonicalBankName(details);
    return {
      'intent': 'create_income',
      'amount': amount,
      'description': bank == null ? 'Receita' : 'Recebimento · $bank',
      'category': 'Receitas',
      'bank': bank,
      'account': bank,
    };
  }
  if (tag == 'investimento' || tag == 'investir') {
    final investment = canonicalMarketAssetName(details);
    return {
      'intent': 'create_investment',
      'amount': amount,
      'investment': investment ?? (details.isEmpty ? 'Investimento' : details),
      'bank': canonicalBankName(details) ?? 'Carteira principal',
    };
  }
  return {
    'intent': details.contains('vendi') || details.contains('venda')
        ? 'create_crypto_sale'
        : details.contains('converti') || details.contains('troquei')
        ? 'create_crypto_conversion'
        : 'create_crypto_purchase',
    'amount': amount,
    'investment': canonicalCryptoTicker(details) ?? 'CRIPTO',
  };
}

double? parseFinanceAmount(String source) {
  final raw = RegExp(r'\d[\d.,]*').firstMatch(source)?.group(0);
  if (raw == null) return null;
  final hasDot = raw.contains('.');
  final hasComma = raw.contains(',');
  if (!hasDot && !hasComma) return double.tryParse(raw);
  if (hasDot && hasComma) {
    final decimalSeparator = raw.lastIndexOf('.') > raw.lastIndexOf(',')
        ? '.'
        : ',';
    final normalized = raw
        .replaceAll(decimalSeparator == '.' ? ',' : '.', '')
        .replaceAll(decimalSeparator, '.');
    return double.tryParse(normalized);
  }
  final separator = hasDot ? '.' : ',';
  final fractionSize = raw.length - raw.lastIndexOf(separator) - 1;
  final normalized = fractionSize == 3
      ? raw.replaceAll(separator, '')
      : raw.replaceAll(separator, '.');
  return double.tryParse(normalized);
}

Map<String, dynamic>? parseTaggedFinanceCommands(String original) {
  final pattern = RegExp(
    r'@(cripto|crypto|despesa|dispesa|gasto|saida|cartao|receita|entrada|salario|investimento|investir)\b',
    caseSensitive: false,
  );
  final matches = pattern.allMatches(original).toList();
  if (matches.isEmpty) return null;
  final actions = <Map<String, dynamic>>[];
  for (var index = 0; index < matches.length; index += 1) {
    final end = index + 1 < matches.length
        ? matches[index + 1].start
        : original.length;
    final command = original.substring(matches[index].start, end).trim();
    final action = parseTaggedFinanceCommand(
      command,
      parseFinanceAmount(command),
    );
    if (action == null) return null;
    actions.add(action);
  }
  return actions.length == 1
      ? actions.single
      : {'intent': 'multiple_actions', 'actions': actions};
}

class _ChatPageState extends State<ChatPage> {
  final _input = TextEditingController();
  final _inputFocus = FocusNode();
  final _messagesController = ScrollController();
  late Future<void> _history;
  bool get _sending => widget.session.sending;

  List<ChatMessage> get _messages => widget.session.messages;

  @override
  void initState() {
    super.initState();
    _input.addListener(_onInputChanged);
    _history = _restoreHistory();
    if (_messages.isNotEmpty) _scrollToLatestMessage();
  }

  @override
  void didUpdateWidget(covariant ChatPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!oldWidget.hideValues && widget.hideValues) {
      _inputFocus.unfocus();
    } else if (oldWidget.hideValues && !widget.hideValues) {
      _scrollToLatestMessage();
    }
  }

  @override
  void dispose() {
    _input.removeListener(_onInputChanged);
    _input.dispose();
    _inputFocus.dispose();
    _messagesController.dispose();
    super.dispose();
  }

  void _onInputChanged() {
    if (mounted) setState(() {});
  }

  void _selectCommand(String command) {
    final value = '$command ';
    _input.value = TextEditingValue(
      text: value,
      selection: TextSelection.collapsed(offset: value.length),
    );
    _inputFocus.requestFocus();
  }

  void _startCommand() {
    _input.value = const TextEditingValue(
      text: '@',
      selection: TextSelection.collapsed(offset: 1),
    );
    _inputFocus.requestFocus();
  }

  void _scrollToLatestMessage() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_messagesController.hasClients) return;
      _messagesController.animateTo(
        _messagesController.position.maxScrollExtent,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
      );
    });
  }

  Future<void> _restoreHistory() async {
    final session = widget.session;
    if (session.historyLoaded) return;
    final client = SupabaseWebClient.instance;
    final token = widget.accessToken;
    try {
      final pending = await client.loadPendingChat(token);
      if (!mounted) return;
      session.pendingMessage ??= pending?['message'];
      session.pendingId ??= pending?['id'];
    } catch (_) {
      // The request can still be sent using the current in-memory state.
    }
    try {
      final id = session.sessionId ?? await client.loadMostRecentChatId(token);
      final rows = id == null
          ? const <Map<String, dynamic>>[]
          : await client.loadChatMessages(token, id);
      if (!mounted) return;
      setState(() {
        session.historyLoaded = true;
        session.sessionId = id;
        session.messages.clear();
        for (final row in rows) {
          final content = row['content'];
          if (content is! Map<String, dynamic>) continue;
          if (row['role'] == 'user') {
            final text = content['text'];
            if (text is String) {
              session.messages.add(ChatMessage(text, user: true));
            }
          } else {
            session.messages.add(
              ChatMessage(_response(content), action: content),
            );
          }
        }
      });
      _scrollToLatestMessage();
    } catch (_) {
      // Keep any messages already visible if the history cannot be loaded.
    }
  }

  Future<void> _send([String? suggestion]) async {
    final text = (suggestion ?? _input.text).trim();
    if (widget.hideValues || text.isEmpty || _sending || text.length > 2000) {
      return;
    }
    final session = widget.session;
    setState(() => session.sending = true);
    try {
      await _history;
      if (!mounted) return;
      final retry = session.pendingMessage == text && session.pendingId != null;
      final requestId = retry
          ? session.pendingId!
          : SupabaseWebClient.newRequestId();
      session.pendingMessage = text;
      session.pendingId = requestId;
      setState(() {
        if (!retry ||
            !_messages.any((message) => message.user && message.text == text)) {
          _messages.add(ChatMessage(text, user: true));
        }
        _input.clear();
      });
      _scrollToLatestMessage();
      final client = SupabaseWebClient.instance;
      final token = widget.accessToken;
      try {
        await client.savePendingChat(token, text, requestId);
      } catch (_) {
        // Reuse the in-memory key if browser storage is unavailable.
      }
      final response = await client.chat(token, {
        'message': text,
        'idempotencyKey': requestId,
        if (session.sessionId != null) 'sessionId': session.sessionId,
      });
      final returnedSessionId = response['sessionId'];
      if (returnedSessionId is String) session.sessionId = returnedSessionId;
      final action = Map<String, dynamic>.from(response['action'] as Map);
      if (mounted) _apply(action);
      session.messages.add(ChatMessage(_response(action), action: action));
      session.pendingMessage = null;
      session.pendingId = null;
      try {
        await client.clearPendingChat(token, requestId);
      } catch (_) {
        // The server will replay the saved response if this key is retried.
      }
    } on AiRequestException catch (error) {
      if (!mounted) return;
      _input.text = text;
      _messages.add(
        ChatMessage(
          error.code == 'UNAUTHORIZED'
              ? 'Não foi possível validar sua sessão. Tente reenviar quando a conexão voltar.'
              : _aiErrorMessageWithProvider(error),
        ),
      );
    } catch (_) {
      if (!mounted) return;
      _input.text = text;
      _messages.add(
        const ChatMessage(
          'Não consegui confirmar esse comando. Reenvie a mesma mensagem para tentar novamente.',
        ),
      );
    } finally {
      session.sending = false;
      if (mounted) {
        setState(() {});
        _scrollToLatestMessage();
      }
    }
  }

  void _apply(Map<String, dynamic> action) {
    final nestedActions = action['actions'];
    if (nestedActions is List) {
      for (final nested in nestedActions.whereType<Map>()) {
        _apply(Map<String, dynamic>.from(nested));
      }
      return;
    }
    if (action['intent'] == 'reset_account') {
      widget.onAccountReset();
      return;
    }
    if ('${action['intent']}'.startsWith('create_') &&
        action['savedTransactionId'] == null) {
      return;
    }
    final amount = (action['amount'] as num?)?.toDouble();
    if (amount == null || amount <= 0) return;
    final id =
        action['savedTransactionId'] as String? ??
        SupabaseWebClient.newRequestId();
    final instant = action['occurred_at'];
    final date =
        (instant is String ? DateTime.tryParse(instant) : null) ??
        DateTime.now();
    switch (action['intent']) {
      case 'create_expense':
        final account = '${action['account'] ?? ''}'.toLowerCase();
        widget.onTransactionCreated(
          FinanceEntry(
            id: id,
            description: '${action['description'] ?? 'Despesa'}',
            category: '${action['category'] ?? 'Outros'}',
            amount: amount,
            kind: EntryKind.expense,
            date: date,
            isCard: account.contains('cart'),
          ),
        );
        return;
      case 'create_income':
        widget.onTransactionCreated(
          FinanceEntry(
            id: id,
            description: '${action['description'] ?? 'Receita'}',
            category: '${action['category'] ?? 'Receitas'}',
            amount: amount,
            kind: EntryKind.income,
            date: date,
            bank: action['bank'] as String? ?? action['account'] as String?,
          ),
        );
        return;
      case 'create_investment':
        final investmentName = financeInvestmentLabel(
          '${action['investment'] ?? 'Investimento'}',
        );
        widget.onInvestmentCreated(
          InvestmentItem(
            id: id,
            date: date,
            name: investmentName,
            institution: '${action['bank'] ?? 'Carteira principal'}',
            type: financeInvestmentType(investmentName),
            amount: amount,
            yieldDescription: 'Registrado pela IA',
          ),
        );
        return;
      case 'create_crypto_purchase':
        widget.onCryptoCreated(
          CryptoItem(
            id: id,
            date: date,
            asset: financeCryptoLabel('${action['investment'] ?? 'Cripto'}'),
            amount: amount,
            operation: 'Compra',
          ),
        );
        return;
      case 'create_crypto_sale':
        widget.onCryptoCreated(
          CryptoItem(
            id: id,
            date: date,
            asset: financeCryptoLabel('${action['investment'] ?? 'Cripto'}'),
            amount: amount,
            operation: 'Venda',
          ),
        );
        return;
      case 'create_crypto_conversion':
        widget.onCryptoCreated(
          CryptoItem(
            id: id,
            date: date,
            asset: financeCryptoLabel('${action['investment'] ?? 'Cripto'}'),
            amount: amount,
            operation: 'Conversão',
            destination: action['destinationInvestment'] as String?,
          ),
        );
        return;
      default:
        return;
    }
  }

  String _response(Map<String, dynamic> action) {
    final nestedActions = action['actions'];
    if (nestedActions is List) {
      final responses = nestedActions
          .whereType<Map>()
          .map((nested) => _response(Map<String, dynamic>.from(nested)))
          .where((message) => message.isNotEmpty)
          .toList();
      if (responses.isEmpty) {
        return 'Não consegui identificar as movimentações com segurança.';
      }
      return '${responses.length} movimentações processadas:\n• ${responses.join('\n• ')}';
    }
    final answer = action['answer'];
    if (answer is String && answer.trim().isNotEmpty) return answer;
    if (action['intent'] == 'create_expense') {
      final isCard = '${action['account'] ?? ''}'.toLowerCase().contains(
        'cart',
      );
      return isCard
          ? 'Despesa adicionada à fatura do cartão.'
          : 'Despesa adicionada à conta principal.';
    }
    return switch (action['intent']) {
      'create_income' =>
        action['bank'] == null
            ? 'Receita adicionada.'
            : '${action['bank']} · Receita adicionada.',
      'create_investment' =>
        '${financeInvestmentLabel('${action['investment'] ?? 'Investimento'}')} · Investimento adicionado.',
      'create_crypto_purchase' =>
        '${financeCryptoLabel('${action['investment'] ?? 'Cripto'}')} · Compra registrada.',
      'create_crypto_sale' =>
        '${financeCryptoLabel('${action['investment'] ?? 'Cripto'}')} · Venda registrada.',
      'create_crypto_conversion' => 'Conversão registrada.',
      'reset_account' =>
        'Vou pedir sua confirmação antes de zerar os valores da conta.',
      _ => 'O assistente não retornou uma resposta para este comando.',
    };
  }

  String _aiErrorMessage(String code) => switch (code) {
    'AI_CONFIGURATION_REQUIRED' =>
      'A IA ainda não está configurada no Supabase. Falta validar a chave ou o modelo do Gemini.',
    'AI_PROVIDER_UNAVAILABLE' =>
      'O Gemini recusou a solicitação. Verifique a chave, o modelo configurado e a cota da conta Google AI.',
    'ACTION_PERSISTENCE_FAILED' =>
      'A IA entendeu o comando, mas não conseguiu salvar o lançamento no banco. A função precisa ser publicada com a atualização atual.',
    'UNAUTHORIZED' => 'Sua sessão expirou. Saia e entre novamente.',
    _ => 'A IA não concluiu o comando ($code).',
  };
  String _aiErrorMessageWithProvider(AiRequestException error) {
    if (error.code == 'AI_REQUEST_FAILED') {
      final detail = error.providerStatus == null
          ? error.providerCode ?? 'erro de rede'
          : 'HTTP ${error.providerStatus} (${error.providerCode ?? 'sem código'})';
      return 'A Function de IA não retornou uma resposta válida. Diagnóstico: $detail.';
    }
    if (error.code != 'AI_PROVIDER_UNAVAILABLE') {
      return _aiErrorMessage(error.code);
    }
    final models = error.providerModels == null || error.providerModels!.isEmpty
        ? ''
        : ' Modelos disponíveis: ${error.providerModels!.join(', ')}.';
    final detail = error.providerStatus == null
        ? ''
        : ' Diagnóstico IA: HTTP ${error.providerStatus}${error.providerCode == null ? '' : ' (${error.providerCode})'}${error.providerMessage == null ? '' : ' — ${error.providerMessage}'}.'
                  .replaceAll('..', '.') +
              models;
    return 'O provedor de IA recusou a solicitação.$detail';
  }

  @override
  Widget build(BuildContext context) {
    final compact = MediaQuery.sizeOf(context).width < 600;
    final commandSuggestions = filterFinanceCommandSuggestions(_input.text);
    return Column(
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(
            compact ? 16 : 28,
            compact ? 14 : 24,
            compact ? 16 : 28,
            12,
          ),
          child: Row(
            children: [
              const CircleAvatar(
                backgroundColor: Color(0xFF52318E),
                child: Icon(Icons.auto_awesome),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Assistente Financeiro',
                      style: Theme.of(context).textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const Text(
                      'Conta conectada · dados sincronizados',
                      style: TextStyle(color: Colors.white70),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        if (widget.hideValues)
          const Expanded(
            child: Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Text(
                  'Mensagens ocultas pelo modo de privacidade.',
                  textAlign: TextAlign.center,
                ),
              ),
            ),
          )
        else ...[
          Expanded(
            child: _messages.isEmpty
                ? _Empty(onStartCommand: _startCommand)
                : ListView(
                    controller: _messagesController,
                    padding: EdgeInsets.symmetric(
                      horizontal: compact ? 16 : 28,
                    ),
                    children: _messages
                        .map((message) => _Bubble(message: message))
                        .toList(),
                  ),
          ),
          if (_sending) const LinearProgressIndicator(minHeight: 2),
          Padding(
            padding: EdgeInsets.fromLTRB(
              compact ? 12 : 24,
              8,
              compact ? 12 : 24,
              compact ? 12 : 24,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (commandSuggestions.isNotEmpty) ...[
                  _CommandSuggestions(
                    commands: commandSuggestions,
                    onSelected: _selectCommand,
                  ),
                  const SizedBox(height: 8),
                ],
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _input,
                        focusNode: _inputFocus,
                        keyboardType: TextInputType.multiline,
                        textInputAction: TextInputAction.newline,
                        minLines: 1,
                        maxLines: 5,
                        maxLength: 2000,
                        decoration: const InputDecoration(
                          prefixIcon: Icon(Icons.alternate_email_rounded),
                          hintText: 'Digite @ para ver os comandos',
                          counterText: '',
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    if (compact)
                      IconButton.filled(
                        onPressed: _sending ? null : _send,
                        tooltip: 'Enviar',
                        icon: const Icon(Icons.arrow_upward),
                      )
                    else
                      FilledButton.icon(
                        onPressed: _sending ? null : _send,
                        icon: const Icon(Icons.arrow_upward),
                        label: const Text('Enviar'),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

class _CommandSuggestions extends StatelessWidget {
  const _CommandSuggestions({required this.commands, required this.onSelected});

  final List<String> commands;
  final ValueChanged<String> onSelected;

  (IconData, String, Color) _details(String command) => switch (command) {
    '@despesa' => (Icons.arrow_upward_rounded, 'Despesa', AppColors.negative),
    '@receita' => (Icons.arrow_downward_rounded, 'Receita', AppColors.positive),
    '@investimento' => (Icons.show_chart_rounded, 'Investir', AppColors.brand),
    '@cripto' => (Icons.currency_bitcoin_rounded, 'Cripto', AppColors.crypto),
    '@cartao' => (Icons.credit_card_rounded, 'Cartão', Color(0xFF60A5FA)),
    _ => (Icons.alternate_email_rounded, command, Colors.white70),
  };

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: const Color(0xFF191526),
      borderRadius: BorderRadius.circular(16),
      border: Border.all(color: Colors.white12),
      boxShadow: const [
        BoxShadow(color: Colors.black26, blurRadius: 18, offset: Offset(0, -4)),
      ],
    ),
    child: SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.all(8),
      child: Row(
        children: commands.map((command) {
          final details = _details(command);
          return Padding(
            padding: const EdgeInsets.only(right: 7),
            child: ActionChip(
              avatar: Icon(details.$1, size: 18, color: details.$3),
              label: Text(details.$2),
              tooltip: command,
              onPressed: () => onSelected(command),
            ),
          );
        }).toList(),
      ),
    ),
  );
}

class _Empty extends StatelessWidget {
  const _Empty({required this.onStartCommand});
  final VoidCallback onStartCommand;

  @override
  Widget build(BuildContext context) => Center(
    child: SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 76,
            height: 76,
            decoration: const BoxDecoration(
              shape: BoxShape.circle,
              gradient: LinearGradient(
                colors: [Color(0xFF7C3AED), Color(0xFF4F46E5)],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              boxShadow: [
                BoxShadow(
                  color: Color(0x557C3AED),
                  blurRadius: 28,
                  spreadRadius: 2,
                ),
              ],
            ),
            child: const Icon(Icons.auto_awesome, size: 36),
          ),
          const SizedBox(height: 20),
          Text(
            'Como posso ajudar?',
            textAlign: TextAlign.center,
            style: Theme.of(
              context,
            ).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 8),
          const Text(
            'Converse normalmente ou use um comando rápido.',
            textAlign: TextAlign.center,
            style: TextStyle(color: Colors.white60),
          ),
          const SizedBox(height: 24),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 460),
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  colors: [Color(0xFF2A1C43), Color(0xFF191526)],
                ),
                borderRadius: BorderRadius.circular(22),
                border: Border.all(color: const Color(0x557C3AED)),
              ),
              child: Column(
                children: [
                  Row(
                    children: [
                      Container(
                        width: 48,
                        height: 48,
                        decoration: BoxDecoration(
                          color: AppColors.brand.withValues(alpha: 0.18),
                          borderRadius: BorderRadius.circular(15),
                        ),
                        child: const Icon(
                          Icons.alternate_email_rounded,
                          color: Color(0xFFC4B5FD),
                        ),
                      ),
                      const SizedBox(width: 14),
                      const Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Comandos rápidos',
                              style: TextStyle(fontWeight: FontWeight.w800),
                            ),
                            SizedBox(height: 3),
                            Text(
                              'Digite @ e escolha onde salvar',
                              style: TextStyle(color: Colors.white60),
                            ),
                          ],
                        ),
                      ),
                      IconButton.filled(
                        onPressed: onStartCommand,
                        tooltip: 'Ver comandos',
                        icon: const Icon(Icons.arrow_forward_rounded),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  const Wrap(
                    alignment: WrapAlignment.center,
                    spacing: 14,
                    runSpacing: 10,
                    children: [
                      _CommandLegend(
                        icon: Icons.arrow_upward_rounded,
                        label: 'Despesa',
                        color: AppColors.negative,
                      ),
                      _CommandLegend(
                        icon: Icons.arrow_downward_rounded,
                        label: 'Receita',
                        color: AppColors.positive,
                      ),
                      _CommandLegend(
                        icon: Icons.show_chart_rounded,
                        label: 'Investir',
                        color: AppColors.brand,
                      ),
                      _CommandLegend(
                        icon: Icons.currency_bitcoin_rounded,
                        label: 'Cripto',
                        color: AppColors.crypto,
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

class _CommandLegend extends StatelessWidget {
  const _CommandLegend({
    required this.icon,
    required this.label,
    required this.color,
  });

  final IconData icon;
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Icon(icon, size: 16, color: color),
      const SizedBox(width: 5),
      Text(label, style: const TextStyle(fontSize: 12, color: Colors.white70)),
    ],
  );
}

class _Bubble extends StatelessWidget {
  const _Bubble({required this.message});
  final ChatMessage message;
  @override
  Widget build(BuildContext context) {
    final compact = MediaQuery.sizeOf(context).width < 600;
    return Align(
      alignment: message.user ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.all(15),
        constraints: BoxConstraints(
          maxWidth: compact ? MediaQuery.sizeOf(context).width * 0.84 : 660,
        ),
        decoration: BoxDecoration(
          color: message.user
              ? const Color(0xFF59368F)
              : const Color(0xFF211C29),
          borderRadius: BorderRadius.circular(16),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              message.user ? 'Você' : 'Finance AI',
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 6),
            Text(message.text),
            if (message.action?['savedTransactionId'] != null)
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Text(
                  'Ação registrada · R\$ ${(message.action!['amount'] as num).toStringAsFixed(2).replaceAll('.', ',')}',
                  style: const TextStyle(color: Color(0xFF6EE7B7)),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
