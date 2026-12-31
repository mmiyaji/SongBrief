// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Spanish Castilian (`es`).
class AppLocalizationsEs extends AppLocalizations {
  AppLocalizationsEs([String locale = 'es']) : super(locale);

  @override
  String get appTitle => 'SongBrief';

  @override
  String get appLockedTitle => 'SongBrief está bloqueado';

  @override
  String get appLockedSubtitle =>
      'Desbloquea con la autenticación del dispositivo.';

  @override
  String get authenticationFailed => 'Error de autenticación.';

  @override
  String get unlockSongBriefReason => 'Desbloquear SongBrief.';

  @override
  String get unlock => 'Desbloquear';

  @override
  String get sponsoredPlacement => 'Espacio publicitario';

  @override
  String get sponsored => 'Publicidad';

  @override
  String get adLoadingSmallBanner => 'Cargando un anuncio de banner pequeño';

  @override
  String get adLoaded => 'Anuncio cargado';

  @override
  String get adMissingLiveUnit =>
      'Configura un ID de unidad publicitaria de producción de AdMob antes del lanzamiento';

  @override
  String get adPreviewForLaunchMode =>
      'Vista previa del anuncio en este modo de inicio';

  @override
  String get adTemporarilyUnavailable =>
      'El anuncio no está disponible temporalmente';

  @override
  String get premiumUnlockedByLaunchMode =>
      'Prémium está habilitado por el modo de inicio.';

  @override
  String get premiumPurchaseWaiting =>
      'La compra está a la espera de confirmación de la tienda.';

  @override
  String get premiumRestoreRequestSent =>
      'Solicitud de restauración enviada a la tienda.';

  @override
  String get premiumActiveAdsRemoved =>
      'Prémium está activo. No se muestran anuncios.';

  @override
  String get premiumPurchasePending => 'La compra está pendiente.';

  @override
  String get premiumPurchaseFailed => 'Error al realizar la compra.';

  @override
  String get premiumStoreUnavailable => 'La tienda no está disponible.';

  @override
  String get premiumConfigureProduct =>
      'Configura el producto prémium en App Store Connect.';
}
