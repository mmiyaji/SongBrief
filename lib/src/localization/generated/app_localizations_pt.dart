// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Portuguese (`pt`).
class AppLocalizationsPt extends AppLocalizations {
  AppLocalizationsPt([String locale = 'pt']) : super(locale);

  @override
  String get appTitle => 'SongBrief';

  @override
  String get appLockedTitle => 'SongBrief bloqueado';

  @override
  String get appLockedSubtitle =>
      'Desbloqueie com a autenticação do dispositivo.';

  @override
  String get authenticationFailed => 'Falha na autenticação.';

  @override
  String get unlockSongBriefReason => 'Desbloquear SongBrief.';

  @override
  String get unlock => 'Desbloquear';

  @override
  String get sponsoredPlacement => 'Espaço publicitário';

  @override
  String get sponsored => 'Patrocinado';

  @override
  String get adLoadingSmallBanner => 'Carregando um pequeno banner de anúncio';

  @override
  String get adLoaded => 'Anúncio carregado';

  @override
  String get adMissingLiveUnit =>
      'Configure um ID real de bloco de anúncios do AdMob antes da publicação';

  @override
  String get adPreviewForLaunchMode =>
      'Prévia de anúncio neste modo de inicialização';

  @override
  String get adTemporarilyUnavailable => 'Anúncio temporariamente indisponível';

  @override
  String get premiumUnlockedByLaunchMode =>
      'O modo de inicialização libera o Premium.';

  @override
  String get premiumPurchaseWaiting => 'A compra aguarda confirmação da loja.';

  @override
  String get premiumRestoreRequestSent =>
      'Solicitação de restauração enviada à loja.';

  @override
  String get premiumActiveAdsRemoved =>
      'Premium ativo. Os anúncios foram removidos.';

  @override
  String get premiumPurchasePending => 'Compra pendente.';

  @override
  String get premiumPurchaseFailed => 'Falha na compra.';

  @override
  String get premiumStoreUnavailable => 'A loja não está disponível.';

  @override
  String get premiumConfigureProduct =>
      'Configure o produto premium no App Store Connect.';
}

/// The translations for Portuguese, as used in Brazil (`pt_BR`).
class AppLocalizationsPtBr extends AppLocalizationsPt {
  AppLocalizationsPtBr() : super('pt_BR');

  @override
  String get appTitle => 'SongBrief';

  @override
  String get appLockedTitle => 'SongBrief bloqueado';

  @override
  String get appLockedSubtitle =>
      'Desbloqueie com a autenticação do dispositivo.';

  @override
  String get authenticationFailed => 'Falha na autenticação.';

  @override
  String get unlockSongBriefReason => 'Desbloquear SongBrief.';

  @override
  String get unlock => 'Desbloquear';

  @override
  String get sponsoredPlacement => 'Espaço publicitário';

  @override
  String get sponsored => 'Patrocinado';

  @override
  String get adLoadingSmallBanner => 'Carregando um pequeno banner de anúncio';

  @override
  String get adLoaded => 'Anúncio carregado';

  @override
  String get adMissingLiveUnit =>
      'Configure um ID real de bloco de anúncios do AdMob antes da publicação';

  @override
  String get adPreviewForLaunchMode =>
      'Prévia de anúncio neste modo de inicialização';

  @override
  String get adTemporarilyUnavailable => 'Anúncio temporariamente indisponível';

  @override
  String get premiumUnlockedByLaunchMode =>
      'O modo de inicialização libera o Premium.';

  @override
  String get premiumPurchaseWaiting => 'A compra aguarda confirmação da loja.';

  @override
  String get premiumRestoreRequestSent =>
      'Solicitação de restauração enviada à loja.';

  @override
  String get premiumActiveAdsRemoved =>
      'Premium ativo. Os anúncios foram removidos.';

  @override
  String get premiumPurchasePending => 'Compra pendente.';

  @override
  String get premiumPurchaseFailed => 'Falha na compra.';

  @override
  String get premiumStoreUnavailable => 'A loja não está disponível.';

  @override
  String get premiumConfigureProduct =>
      'Configure o produto premium no App Store Connect.';
}
