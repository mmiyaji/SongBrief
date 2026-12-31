// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for German (`de`).
class AppLocalizationsDe extends AppLocalizations {
  AppLocalizationsDe([String locale = 'de']) : super(locale);

  @override
  String get appTitle => 'SongBrief';

  @override
  String get appLockedTitle => 'SongBrief ist gesperrt';

  @override
  String get appLockedSubtitle =>
      'Mit deiner Geräteauthentifizierung entsperren.';

  @override
  String get authenticationFailed => 'Authentifizierung fehlgeschlagen.';

  @override
  String get unlockSongBriefReason => 'SongBrief entsperren.';

  @override
  String get unlock => 'Entsperren';

  @override
  String get sponsoredPlacement => 'Gesponserte Platzierung';

  @override
  String get sponsored => 'Gesponsert';

  @override
  String get adLoadingSmallBanner => 'Kleine Banneranzeige wird geladen';

  @override
  String get adLoaded => 'Anzeige geladen';

  @override
  String get adMissingLiveUnit =>
      'Vor Veröffentlichung eine echte AdMob-Anzeigenblock-ID festlegen';

  @override
  String get adPreviewForLaunchMode => 'Anzeigenvorschau für diesen Startmodus';

  @override
  String get adTemporarilyUnavailable =>
      'Anzeige vorübergehend nicht verfügbar';

  @override
  String get premiumUnlockedByLaunchMode =>
      'Premium ist durch den Startmodus freigeschaltet.';

  @override
  String get premiumPurchaseWaiting =>
      'Warten auf Bestätigung des Kaufs durch den Store.';

  @override
  String get premiumRestoreRequestSent =>
      'Wiederherstellungsanfrage an den Store gesendet.';

  @override
  String get premiumActiveAdsRemoved =>
      'Premium ist aktiv. Anzeigen sind deaktiviert.';

  @override
  String get premiumPurchasePending => 'Kauf ausstehend.';

  @override
  String get premiumPurchaseFailed => 'Kauf fehlgeschlagen.';

  @override
  String get premiumStoreUnavailable => 'Store nicht verfügbar.';

  @override
  String get premiumConfigureProduct =>
      'Konfiguriere das Premium-Produkt in App Store Connect.';
}
