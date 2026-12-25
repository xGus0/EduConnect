import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:provider/provider.dart';
import 'theme/app_theme.dart';
import 'theme/theme_controller.dart';
import 'routes.dart';
import 'services/app_version.dart';

class EduConnectApp extends StatelessWidget {
  const EduConnectApp({super.key});

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider(
      create: (_) => ThemeController()..load(),
      child: Consumer<ThemeController>(
        builder: (context, controller, _) => MaterialApp.router(
          title: 'EduConnect',
          locale: const Locale('pt', 'BR'),
          supportedLocales: const [Locale('pt', 'BR')],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          debugShowCheckedModeBanner: false,
          theme: AppTheme.lightTheme,
          darkTheme: AppTheme.darkTheme,
          themeMode: controller.themeMode,
          routerConfig: appRouter,
          builder: (context, child) => MandatoryUpdateGate(
            child: child ?? const SizedBox.shrink(),
          ),
        ),
      ),
    );
  }
}

/// Portão de versão: consulta o manifesto público na abertura do app e, quando
/// a build instalada está abaixo de `min_supported_build` (ou o release marca
/// `force_update`), abre o diálogo sem opção de "Mais tarde".
///
/// Falha de rede não bloqueia o app: sem manifesto válido não há afirmação de
/// versão mínima, então o usuário continua no build instalado.
class MandatoryUpdateGate extends StatefulWidget {
  const MandatoryUpdateGate({super.key, required this.child});

  final Widget child;

  @override
  State<MandatoryUpdateGate> createState() => _MandatoryUpdateGateState();
}

class _MandatoryUpdateGateState extends State<MandatoryUpdateGate> {
  bool _checked = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _check());
  }

  Future<void> _check() async {
    if (_checked) return;
    _checked = true;
    final info = await AppUpdateService.checkForUpdate();
    if (!mounted || info == null || !info.forceUpdate) return;
    AppUpdateService.showUpdateAvailableDialog(context, info);
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
