import 'package:finance_ai/app/app.dart';
import 'package:finance_ai/app/environment/app_environment.dart';
import 'package:finance_ai/app/startup/supabase_bootstrap.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/widgets.dart';

SemanticsHandle? _webSemanticsHandle;

Future<void> runFinanceAiApp() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (kIsWeb) {
    _webSemanticsHandle ??= SemanticsBinding.instance.ensureSemantics();
  }
  final environment = AppEnvironmentConfig.fromBuild();
  SupabaseBootstrap.ready = environment.hasSupabaseConfiguration;
  SupabaseBootstrap.error = environment.hasSupabaseConfiguration
      ? null
      : 'Variáveis públicas do Supabase não encontradas.';
  runApp(const FinanceAiApp());
}
