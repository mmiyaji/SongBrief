// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for French (`fr`).
class AppLocalizationsFr extends AppLocalizations {
  AppLocalizationsFr([String locale = 'fr']) : super(locale);

  @override
  String get appTitle => 'SongBrief';

  @override
  String get appLockedTitle => 'SongBrief est verrouillé';

  @override
  String get appLockedSubtitle =>
      'Déverrouillez avec l’authentification de votre appareil.';

  @override
  String get authenticationFailed => 'Échec de l’authentification.';

  @override
  String get unlockSongBriefReason => 'Déverrouiller SongBrief.';

  @override
  String get unlock => 'Déverrouiller';

  @override
  String get sponsoredPlacement => 'Emplacement sponsorisé';

  @override
  String get sponsored => 'Sponsorisé';

  @override
  String get adLoadingSmallBanner =>
      'Chargement d’une petite bannière publicitaire';

  @override
  String get adLoaded => 'Publicité chargée';

  @override
  String get adMissingLiveUnit =>
      'Définissez un identifiant de bloc d’annonces AdMob réel avant la publication';

  @override
  String get adPreviewForLaunchMode =>
      'Aperçu publicitaire pour ce mode de lancement';

  @override
  String get adTemporarilyUnavailable =>
      'Publicité temporairement indisponible';

  @override
  String get premiumUnlockedByLaunchMode =>
      'Premium est débloqué par le mode de lancement.';

  @override
  String get premiumPurchaseWaiting =>
      'Achat en attente de confirmation de la boutique.';

  @override
  String get premiumRestoreRequestSent =>
      'Demande de restauration envoyée à la boutique.';

  @override
  String get premiumActiveAdsRemoved =>
      'Premium est actif. Les publicités sont supprimées.';

  @override
  String get premiumPurchasePending => 'Achat en attente.';

  @override
  String get premiumPurchaseFailed => 'Échec de l’achat.';

  @override
  String get premiumStoreUnavailable => 'Boutique indisponible.';

  @override
  String get premiumConfigureProduct =>
      'Configurez le produit Premium dans App Store Connect.';
}
