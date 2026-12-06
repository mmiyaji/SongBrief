package app.songbrief.songbrief

import android.content.ComponentName
import android.database.SQLException
import android.media.MediaMetadata
import android.media.session.MediaController
import android.media.session.MediaSession
import android.media.session.MediaSessionManager
import android.media.session.PlaybackState
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.service.notification.NotificationListenerService
import android.util.Log

class ListeningService : NotificationListenerService() {
    companion object {
        private val supportedPlayers = setOf(
            "com.apple.android.music",
            "com.spotify.music",
            "com.google.android.apps.youtube.music",
        )
    }

    private val handler = Handler(Looper.getMainLooper())
    private val manager by lazy { requireNotNull(getSystemService(MediaSessionManager::class.java)) }
    private val store by lazy { ListeningStore(applicationContext) }
    private val sessions = mutableMapOf<MediaSession.Token, Session>()

    // One counter per player app, kept across that app's sessions.
    private val counters = mutableMapOf<String, PlayCounter>()
    private val listener = MediaSessionManager.OnActiveSessionsChangedListener {
        updateSessions(it.orEmpty())
    }

    override fun onListenerConnected() {
        val component = ComponentName(this, ListeningService::class.java)
        try {
            manager.addOnActiveSessionsChangedListener(listener, component, handler)
            updateSessions(manager.getActiveSessions(component))
        } catch (_: SecurityException) {
            onListenerDisconnected()
        }
    }

    override fun onListenerDisconnected() {
        manager.removeOnActiveSessionsChangedListener(listener)
        sessions.values.forEach { it.close() }
        sessions.clear()
    }

    override fun onDestroy() {
        onListenerDisconnected()
        super.onDestroy()
    }

    private fun updateSessions(controllers: List<MediaController>) {
        // Some players temporarily publish two sessions. Observe one per app,
        // preferring the one that is playing.
        val selected = controllers.filter { it.packageName in supportedPlayers }
            .groupBy { it.packageName }
            .map { (_, candidates) ->
                candidates.firstOrNull { it.playbackState?.state == PlaybackState.STATE_PLAYING }
                    ?: candidates.first()
            }
        val tokens = selected.mapTo(mutableSetOf()) { it.sessionToken }
        // Close replaced sessions first so their successors start from the shared count.
        (sessions.keys - tokens).forEach { sessions.remove(it)?.close() }
        selected.forEach { controller ->
            sessions.getOrPut(controller.sessionToken) { Session(controller) }
        }
    }

    private fun save(track: ListeningTrack) {
        val recordedAt = System.currentTimeMillis()
        ListeningStore.io.execute {
            try {
                store.record(track, recordedAt)
            } catch (_: SQLException) {
                Log.w("SongBrief", "Could not save Android playback count")
            }
        }
    }

    private inner class Session(private val controller: MediaController) : MediaController.Callback() {
        private val counter = counters.getOrPut(controller.packageName) {
            PlayCounter { save(it) }
        }

        init {
            controller.registerCallback(this, handler)
            onMetadataChanged(controller.metadata)
            onPlaybackStateChanged(controller.playbackState)
        }

        override fun onMetadataChanged(metadata: MediaMetadata?) {
            counter.onMetadata(
                ListeningTrack.from(controller.packageName, metadata),
                SystemClock.elapsedRealtime(),
            )
        }

        override fun onPlaybackStateChanged(state: PlaybackState?) {
            // Callbacks arrive promptly on the main looper. lastPositionUpdateTime is
            // not used for durations because some players leave it stale on pause.
            val status = when (state?.state) {
                PlaybackState.STATE_PLAYING -> PlayCounter.Status.PLAYING
                PlaybackState.STATE_PAUSED -> PlayCounter.Status.PAUSED
                else -> PlayCounter.Status.OTHER
            }
            counter.onPlaybackState(
                status,
                state?.position ?: PlayCounter.UNKNOWN,
                state?.playbackSpeed ?: 0f,
                state?.activeQueueItemId ?: PlayCounter.UNKNOWN,
                SystemClock.elapsedRealtime(),
            )
        }

        override fun onSessionDestroyed() {
            sessions.remove(controller.sessionToken)?.close()
        }

        fun close() {
            controller.unregisterCallback(this)
            counter.detach(SystemClock.elapsedRealtime())
        }
    }
}
