import 'dart:convert';
import 'dart:math';

import 'package:dio/dio.dart';
import 'package:finance_ai/app/environment/app_environment.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

class AuthResult {
  const AuthResult({
    this.accessToken,
    this.refreshToken,
    this.requiresEmailConfirmation = false,
  });
  final String? accessToken;
  final String? refreshToken;
  final bool requiresEmailConfirmation;
}

class AiRequestException implements Exception {
  const AiRequestException(
    this.code, {
    this.providerStatus,
    this.providerCode,
    this.providerMessage,
    this.providerModels,
  });
  final String code;
  final int? providerStatus;
  final String? providerCode;
  final String? providerMessage;
  final List<String>? providerModels;
}

class SupabaseWebClient {
  SupabaseWebClient._();
  static final instance = SupabaseWebClient._();
  static const _sessionKey = 'finance_ai_access_token';
  static const _refreshTokenKey = 'finance_ai_refresh_token';
  static const _profileNameKey = 'finance_ai_profile_name';
  static const _dashboardDraftKey = 'finance_ai_dashboard_draft';
  static const _privacyPreferenceKey = 'finance_ai_hide_values';
  static const _appTourKey = 'finance_ai_app_tour_v1';
  final Dio _dio = Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 12),
      receiveTimeout: const Duration(seconds: 55),
    ),
  );
  Future<String?>? _refreshing;
  int _sessionRevision = 0;
  final FlutterSecureStorage _storage = const FlutterSecureStorage();

  AppEnvironmentConfig get _config {
    final config = AppEnvironmentConfig.fromBuild();
    if (!config.hasSupabaseConfiguration) {
      throw StateError(
        'Supabase não configurado para esta versão do aplicativo.',
      );
    }
    return config;
  }

  Future<AuthResult> signIn(String email, String password) async {
    final config = _config;
    final response = await _dio.post<Map<String, dynamic>>(
      '${config.supabaseUrl}/auth/v1/token?grant_type=password',
      data: {'email': email, 'password': password},
      options: Options(headers: {'apikey': config.supabasePublishableKey}),
    );
    return _persistAuthSession(response.data);
  }

  Future<AuthResult> signUp(
    String email,
    String password, {
    String? redirectTo,
  }) async {
    final config = _config;
    final response = await _dio.post<Map<String, dynamic>>(
      '${config.supabaseUrl}/auth/v1/signup',
      queryParameters: redirectTo == null ? null : {'redirect_to': redirectTo},
      data: {'email': email, 'password': password},
      options: Options(headers: {'apikey': config.supabasePublishableKey}),
    );
    final token = response.data?['access_token'] as String?;
    if (token == null) {
      // A different tab may still have a previous account in secure storage.
      // Never restore that account after creating one that awaits confirmation.
      await clearStoredSession();
      return const AuthResult(requiresEmailConfirmation: true);
    }
    return _persistAuthSession(response.data);
  }

  Future<void> resendConfirmationEmail(
    String email, {
    String? redirectTo,
  }) async {
    final config = _config;
    await _dio.post<void>(
      '${config.supabaseUrl}/auth/v1/resend',
      queryParameters: redirectTo == null ? null : {'redirect_to': redirectTo},
      data: {'type': 'signup', 'email': email},
      options: Options(headers: {'apikey': config.supabasePublishableKey}),
    );
  }

  Future<void> requestPasswordReset(
    String email, {
    required String redirectTo,
  }) async {
    final config = _config;
    await _dio.post<void>(
      '${config.supabaseUrl}/auth/v1/recover',
      queryParameters: {'redirect_to': redirectTo},
      data: {'email': email},
      options: Options(headers: {'apikey': config.supabasePublishableKey}),
    );
  }

  String? recoveryAccessTokenFromCurrentUrl() {
    try {
      final uri = Uri.base;
      final values = <String, String>{...uri.queryParameters};
      if (uri.fragment.isNotEmpty) {
        values.addAll(Uri.splitQueryString(uri.fragment));
      }
      if (values['type'] != 'recovery') return null;
      final token = values['access_token'];
      return token == null || token.isEmpty ? null : token;
    } on FormatException {
      return null;
    }
  }

  Future<void> updatePassword(String accessToken, String password) async {
    final config = _config;
    await _dio.put<void>(
      '${config.supabaseUrl}/auth/v1/user',
      data: {'password': password},
      options: Options(
        headers: {
          'apikey': config.supabasePublishableKey,
          'Authorization': 'Bearer $accessToken',
        },
      ),
    );
  }

  Future<void> clearStoredSession() async {
    _sessionRevision++;
    await _storage.delete(key: _sessionKey);
    await _storage.delete(key: _refreshTokenKey);
  }

  Future<AuthResult> _persistAuthSession(Map<String, dynamic>? payload) async {
    final accessToken = payload?['access_token'] as String?;
    final refreshToken = payload?['refresh_token'] as String?;
    if (accessToken == null || refreshToken == null) {
      throw StateError('Sessão não retornada.');
    }
    _sessionRevision++;
    await _storage.write(key: _refreshTokenKey, value: refreshToken);
    await _storage.write(key: _sessionKey, value: accessToken);
    return AuthResult(accessToken: accessToken, refreshToken: refreshToken);
  }

  Future<String?> restoredSession() async {
    final accessToken = await _storage.read(key: _sessionKey);
    if (accessToken == null || !_expiresSoon(accessToken)) return accessToken;
    final refreshing = _refreshing;
    if (refreshing != null) return refreshing;
    final attempt = _refreshSession(accessToken, _sessionRevision);
    _refreshing = attempt;
    try {
      return await attempt;
    } finally {
      if (identical(_refreshing, attempt)) _refreshing = null;
    }
  }

  Future<String?> _refreshSession(String accessToken, int revision) async {
    final refreshToken = await _storage.read(key: _refreshTokenKey);
    if (refreshToken == null) return accessToken;
    try {
      final config = _config;
      final response = await _dio.post<Map<String, dynamic>>(
        '${config.supabaseUrl}/auth/v1/token?grant_type=refresh_token',
        data: {'refresh_token': refreshToken},
        options: Options(headers: {'apikey': config.supabasePublishableKey}),
      );
      final stored = await _storage.read(key: _sessionKey);
      if (revision != _sessionRevision || stored != accessToken) return stored;
      return (await _persistAuthSession(response.data)).accessToken;
    } on DioException catch (error) {
      final stored = await _storage.read(key: _sessionKey);
      if (revision != _sessionRevision || stored != accessToken) return stored;
      final body = error.response?.data;
      final code = body is Map ? body['error_code'] ?? body['code'] : null;
      final rejected = const {
        'refresh_token_not_found',
        'refresh_token_already_used',
        'session_not_found',
        'session_expired',
        'user_not_found',
      }.contains(code);
      if (rejected &&
          await _storage.read(key: _refreshTokenKey) == refreshToken) {
        if (revision == _sessionRevision &&
            await _storage.read(key: _sessionKey) == accessToken) {
          await clearStoredSession();
          return null;
        }
      }
      return await _storage.read(key: _sessionKey);
    }
  }

  static String newRequestId() {
    final random = Random.secure();
    final bytes = List<int>.generate(16, (_) => random.nextInt(256));
    bytes[6] = (bytes[6] & 0x0f) | 0x40;
    bytes[8] = (bytes[8] & 0x3f) | 0x80;
    final hex = bytes
        .map((byte) => byte.toRadixString(16).padLeft(2, '0'))
        .join();
    return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-'
        '${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
  }

  bool _expiresSoon(String token) {
    try {
      final parts = token.split('.');
      if (parts.length != 3) return true;
      final payload = jsonDecode(
        utf8.decode(base64Url.decode(base64Url.normalize(parts[1]))),
      );
      final expiresAt = payload is Map && payload['exp'] is num
          ? (payload['exp'] as num).toInt()
          : 0;
      return DateTime.now().isAfter(
        DateTime.fromMillisecondsSinceEpoch((expiresAt - 60) * 1000),
      );
    } catch (_) {
      return true;
    }
  }

  String userIdFromToken(String token) {
    try {
      final parts = token.split('.');
      if (parts.length != 3) throw const FormatException('Invalid JWT');
      final payload = jsonDecode(
        utf8.decode(base64Url.decode(base64Url.normalize(parts[1]))),
      );
      final userId = payload is Map ? payload['sub'] : null;
      if (userId is! String || userId.isEmpty) {
        throw const FormatException('JWT without subject');
      }
      return userId;
    } catch (error) {
      throw StateError(
        'Não foi possível identificar o usuário da sessão: $error',
      );
    }
  }

  String _scopedKey(String baseKey, String token) =>
      '${baseKey}_${userIdFromToken(token)}';

  Future<void> signOut() async {
    final accessToken = await _storage.read(key: _sessionKey);
    final config = AppEnvironmentConfig.fromBuild();
    await clearStoredSession();

    try {
      if (accessToken != null && config.hasSupabaseConfiguration) {
        await _dio.post<void>(
          '${config.supabaseUrl}/auth/v1/logout',
          queryParameters: {'scope': 'local'},
          options: Options(
            headers: {
              'apikey': config.supabasePublishableKey,
              'Authorization': 'Bearer $accessToken',
            },
          ),
        );
      }
    } on DioException {
      // Local sign-out already succeeded.
    }
  }

  Future<bool> loadPrivacyPreference(String token) async =>
      await _storage.read(key: _scopedKey(_privacyPreferenceKey, token)) ==
      'true';

  Future<void> savePrivacyPreference(String token, bool hidden) =>
      _storage.write(
        key: _scopedKey(_privacyPreferenceKey, token),
        value: hidden.toString(),
      );

  Future<String?> loadCachedProfileName(String token) =>
      _storage.read(key: _scopedKey(_profileNameKey, token));

  Future<bool> hasCompletedAppTour(String token) async =>
      await _storage.read(key: _scopedKey(_appTourKey, token)) == 'completed';

  Future<void> markAppTourCompleted(String token) =>
      _storage.write(key: _scopedKey(_appTourKey, token), value: 'completed');

  Future<String?> loadProfileName(String token) async {
    final config = _config;
    final response = await _dio.get<List<dynamic>>(
      '${config.supabaseUrl}/rest/v1/profiles',
      queryParameters: {
        'select': 'full_name',
        'user_id': 'eq.${userIdFromToken(token)}',
        'deleted_at': 'is.null',
      },
      options: Options(
        headers: {
          'apikey': config.supabasePublishableKey,
          'Authorization': 'Bearer $token',
        },
      ),
    );
    final names =
        response.data
            ?.whereType<Map>()
            .map((item) => item['full_name'])
            .whereType<String>()
            .toList() ??
        const <String>[];
    final name = names.isEmpty ? null : names.first;
    if (name != null && name.trim().isNotEmpty) {
      await _storage.write(
        key: _scopedKey(_profileNameKey, token),
        value: name.trim(),
      );
    }
    return name?.trim();
  }

  Future<void> saveProfileName(String name, {required String token}) async {
    final normalized = name.trim();
    if (normalized.isEmpty) {
      throw ArgumentError.value(name, 'name', 'O nome não pode ficar vazio.');
    }
    final config = _config;
    final userId = userIdFromToken(token);
    await _dio.post<void>(
      '${config.supabaseUrl}/rest/v1/profiles',
      queryParameters: {'on_conflict': 'user_id'},
      data: {'user_id': userId, 'full_name': normalized, 'deleted_at': null},
      options: Options(
        headers: {
          'apikey': config.supabasePublishableKey,
          'Authorization': 'Bearer $token',
          'Prefer': 'resolution=merge-duplicates,return=minimal',
        },
      ),
    );
    await _storage.write(
      key: _scopedKey(_profileNameKey, token),
      value: normalized,
    );
  }

  Options _restOptions(String token) => Options(
    headers: {
      'apikey': _config.supabasePublishableKey,
      'Authorization': 'Bearer $token',
    },
  );

  Future<List<Map<String, dynamic>>> _loadRows(
    String token,
    String table,
    Map<String, Object> filters,
  ) async {
    final rows = <Map<String, dynamic>>[];
    String? after;
    while (true) {
      final response = await _dio.get<List<dynamic>>(
        '${_config.supabaseUrl}/rest/v1/$table',
        queryParameters: {
          ...filters,
          'user_id': 'eq.${userIdFromToken(token)}',
          'deleted_at': 'is.null',
          'order': 'id.asc',
          'limit': 500,
          if (after != null) 'id': 'gt.$after',
        },
        options: _restOptions(token),
      );
      final page = response.data ?? const [];
      if (page.isEmpty) return rows;
      final mapped = page.cast<Map<String, dynamic>>();
      rows.addAll(mapped);
      after = mapped.last['id'] as String;
    }
  }

  Future<List<Map<String, dynamic>>> loadTimeline(String token) async {
    return _loadRows(token, 'transactions', {
      'select':
          'id,description,amount_minor,transaction_type,occurred_at,payment_method,metadata',
      'currency_code': 'eq.BRL',
      'status': 'eq.paid',
    });
  }

  Future<int> loadOpeningBalance(String token) async {
    final rows = await _loadRows(token, 'accounts', {
      'select': 'id,opening_balance_minor',
      'currency_code': 'eq.BRL',
    });
    return rows.fold<int>(
      0,
      (sum, row) => sum + (row['opening_balance_minor'] as num).toInt(),
    );
  }

  Future<int> loadCardClosingDay(String token) async {
    final rows = await _loadRows(token, 'profiles', {
      'select': 'id,card_closing_day',
    });
    return (rows.firstOrNull?['card_closing_day'] as num?)?.toInt() ?? 31;
  }

  Future<void> saveCardClosingDay(String token, int day) async {
    await _dio.patch<void>(
      '${_config.supabaseUrl}/rest/v1/profiles',
      queryParameters: {
        'user_id': 'eq.${userIdFromToken(token)}',
        'deleted_at': 'is.null',
      },
      data: {'card_closing_day': day},
      options: _restOptions(token),
    );
  }

  static const _reserveGoalName = 'Reserva e renda fixa';

  Future<Map<String, dynamic>?> loadReserveGoal(String token) async {
    final rows = await _loadRows(token, 'goals', {
      'select': 'id,target_amount_minor,updated_at',
      'name': 'eq.$_reserveGoalName',
      'status': 'eq.active',
      'currency_code': 'eq.BRL',
    });
    rows.sort(
      (left, right) => (right['updated_at'] as String).compareTo(
        left['updated_at'] as String,
      ),
    );
    return rows.firstOrNull;
  }

  Future<void> saveReserveGoal(
    String token,
    int amountMinor, {
    String? id,
  }) async {
    final url = '${_config.supabaseUrl}/rest/v1/goals';
    final data = {'target_amount_minor': amountMinor};
    if (id != null) {
      await _dio.patch<void>(
        url,
        queryParameters: {
          'id': 'eq.$id',
          'user_id': 'eq.${userIdFromToken(token)}',
        },
        data: data,
        options: _restOptions(token),
      );
    } else {
      await _dio.post<void>(
        url,
        data: {
          ...data,
          'user_id': userIdFromToken(token),
          'name': _reserveGoalName,
          'currency_code': 'BRL',
        },
        options: _restOptions(token),
      );
    }
  }

  Future<Map<String, String>?> loadPendingChat(String token) async {
    final value = await _storage.read(
      key: _scopedKey('finance_ai_pending_chat', token),
    );
    if (value == null) return null;
    final decoded = jsonDecode(value);
    return decoded is Map<String, dynamic>
        ? decoded.cast<String, String>()
        : null;
  }

  Future<void> savePendingChat(String token, String message, String id) =>
      _storage.write(
        key: _scopedKey('finance_ai_pending_chat', token),
        value: jsonEncode({'message': message, 'id': id}),
      );

  Future<void> clearPendingChat(String token, String id) async {
    if ((await loadPendingChat(token))?['id'] == id) {
      await _storage.delete(key: _scopedKey('finance_ai_pending_chat', token));
    }
  }

  Future<String?> loadMostRecentChatId(String token) async {
    final response = await _dio.get<List<dynamic>>(
      '${_config.supabaseUrl}/rest/v1/chat_sessions',
      queryParameters: {
        'select': 'id',
        'user_id': 'eq.${userIdFromToken(token)}',
        'deleted_at': 'is.null',
        'last_message_at': 'not.is.null',
        'order': 'last_message_at.desc,id.asc',
        'limit': 1,
      },
      options: _restOptions(token),
    );
    final session = (response.data ?? const [])
        .whereType<Map<String, dynamic>>()
        .firstOrNull;
    return session?['id'] as String?;
  }

  Future<List<Map<String, dynamic>>> loadChatMessages(
    String token,
    String sessionId,
  ) async {
    final rows = await _loadRows(token, 'chat_messages', {
      'select': 'id,role,content,created_at',
      'chat_session_id': 'eq.$sessionId',
      'role': 'in.(user,assistant)',
    });
    rows.sort((left, right) {
      final byTime = (left['created_at'] as String).compareTo(
        right['created_at'] as String,
      );
      if (byTime != 0) return byTime;
      return (right['role'] as String).compareTo(left['role'] as String);
    });
    return rows;
  }

  Future<Map<String, dynamic>> saveManualEntry(
    String token,
    String requestId,
    Map<String, dynamic> action,
  ) async {
    final result = await chat(token, {
      'operation': 'manual',
      'idempotencyKey': requestId,
      'manualAction': action,
    });
    final saved = result['action'];
    if (saved is! Map<String, dynamic> ||
        saved['savedTransactionId'] is! String) {
      throw const AiRequestException('ACTION_PERSISTENCE_FAILED');
    }
    return saved;
  }

  Future<Map<String, dynamic>?> loadLocalDashboard(String token) async {
    final value = await _storage.read(
      key: _scopedKey(_dashboardDraftKey, token),
    );
    if (value == null) return null;
    final decoded = jsonDecode(value);
    return decoded is Map ? Map<String, dynamic>.from(decoded) : null;
  }

  Future<void> saveLocalDashboard(String token, Map<String, dynamic> value) =>
      _storage.write(
        key: _scopedKey(_dashboardDraftKey, token),
        value: jsonEncode(value),
      );

  Future<void> clearLocalDashboard(String token) =>
      _storage.delete(key: _scopedKey(_dashboardDraftKey, token));

  Future<Map<String, dynamic>> resetAccount(
    String token,
    String idempotencyKey,
  ) => chat(token, {
    'message': 'Confirmo que quero zerar a conta.',
    'operation': 'reset_account',
    'idempotencyKey': idempotencyKey,
  });

  Future<Map<String, dynamic>> chat(
    String token,
    Map<String, dynamic> body,
  ) async {
    final config = _config;
    try {
      final response = await _dio.post<Map<String, dynamic>>(
        '${config.supabaseUrl}/functions/v1/chat',
        data: body,
        options: Options(
          headers: {
            'apikey': config.supabasePublishableKey,
            'Authorization': 'Bearer $token',
          },
        ),
      );
      return response.data ?? const {};
    } on DioException catch (error) {
      final data = error.response?.data;
      final errorData = data is Map ? data['error'] : null;
      final code = errorData is Map ? errorData['code'] : null;
      final providerStatus =
          errorData is Map && errorData['providerStatus'] is num
          ? (errorData['providerStatus'] as num).toInt()
          : error.response?.statusCode;
      final providerCode =
          errorData is Map && errorData['providerCode'] is String
          ? errorData['providerCode'] as String
          : error.type.name;
      final providerMessage =
          errorData is Map && errorData['providerMessage'] is String
          ? errorData['providerMessage'] as String
          : null;
      final providerModels =
          errorData is Map && errorData['providerModels'] is List
          ? (errorData['providerModels'] as List).whereType<String>().toList()
          : null;
      throw AiRequestException(
        code is String ? code : 'AI_REQUEST_FAILED',
        providerStatus: providerStatus,
        providerCode: providerCode,
        providerMessage: providerMessage,
        providerModels: providerModels,
      );
    }
  }
}
