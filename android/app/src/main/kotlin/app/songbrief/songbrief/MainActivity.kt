package app.songbrief.songbrief

import android.content.ComponentName
import android.content.Intent
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import androidx.core.app.NotificationManagerCompat
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterFragmentActivity() {
    private val mainHandler = Handler(Looper.getMainLooper())

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val store = ListeningStore(applicationContext)
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger, "app.songbrief/music_library",
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "authorizationStatus" -> result.success(authorizationStatus())
                "requestAuthorization", "openAppSettings" -> {
                    val opened = runCatching {
                        val intent = Intent(Settings.ACTION_NOTIFICATION_LISTENER_SETTINGS)
                        if (android.os.Build.VERSION.SDK_INT >= 30) {
                            val listener = ComponentName(this, ListeningService::class.java)
                            val detail = Intent(Settings.ACTION_NOTIFICATION_LISTENER_DETAIL_SETTINGS)
                                .putExtra(Settings.EXTRA_NOTIFICATION_LISTENER_COMPONENT_NAME,
                                    listener.flattenToString())
                            try {
                                startActivity(detail)
                            } catch (_: android.content.ActivityNotFoundException) {
                                startActivity(intent)
                            }
                        } else {
                            startActivity(intent)
                        }
                    }.isSuccess
                    if (call.method == "openAppSettings") result.success(opened)
                    else result.success(authorizationStatus())
                }
                "fetchTracks", "fetchRecentlyPlayedTracks" -> ListeningStore.io.execute {
                    val tracks = runCatching {
                        store.tracks(call.method == "fetchRecentlyPlayedTracks")
                    }
                    // MethodChannel replies must be sent on the platform (main) thread.
                    mainHandler.post {
                        tracks.fold(
                            onSuccess = { result.success(it) },
                            onFailure = { result.error("listening_read_failed", it.message, null) },
                        )
                    }
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun authorizationStatus(): String {
        val enabled = if (android.os.Build.VERSION.SDK_INT >= 27) {
            val manager = getSystemService(android.app.NotificationManager::class.java)
            manager?.isNotificationListenerAccessGranted(ComponentName(this, ListeningService::class.java)) == true
        } else {
            packageName in NotificationManagerCompat.getEnabledListenerPackages(this)
        }
        return if (enabled) "authorized" else "denied"
    }
}
