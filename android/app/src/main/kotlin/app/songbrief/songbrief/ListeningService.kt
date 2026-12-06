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
        private val UNKNOWN_QUEUE_ID = MediaSession.QueueItem.UNKNOWN_ID.toLong()
        private const val RESTART_POSITION_MILLIS = 3_000L
        private const val RESTART_JUMP_MILLIS = 5_000L
        private const val METADATA_GRACE_MILLIS = 30_000L
    }

    private val handler = Handler(Looper.getMainLooper())
    private val manager by lazy { requireNotNull(getSystemService(MediaSessionManager::class.java)) }
    private val store by lazy { ListeningStore(applicationContext) }
    private val sessions = mutableMapOf<MediaSession.Token, Session>()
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
        // Some players temporarily publish two sessions. Observe only the first per app.
        val selected = controllers.filter { it.packageName in supportedPlayers }
            .distinctBy { it.packageName }
        val tokens = selected.mapTo(mutableSetOf()) { it.sessionToken }
        (sessions.keys - tokens).forEach { sessions.remove(it)?.close() }
        selected.forEach { controller ->
            sessions.getOrPut(controller.sessionToken) { Session(controller) }
        }
    }

    private inner class Session(private val controller: MediaController) : MediaController.Callback() {
        private var track: ListeningTrack? = null
        private var reportedTrack: ListeningTrack? = null
        private var playback: PlaybackState? = null
        private var queueId = MediaSession.QueueItem.UNKNOWN_ID.toLong()
        private var playingSince: Long? = null
        private var playedMillis = 0L
        private var counted = false

        // Start of a play cycle observed before its metadata. Players may report the
        // new position or queue item before the new title, so time since this point
        // belongs to whichever track the next metadata names.
        private var cycleStartedAt: Long? = null

        init {
            controller.registerCallback(this, handler)
            reportedTrack = ListeningTrack.from(controller.packageName, controller.metadata)
            playback = controller.playbackState
            observe(SystemClock.elapsedRealtime())
        }

        override fun onMetadataChanged(metadata: MediaMetadata?) {
            reportedTrack = ListeningTrack.from(controller.packageName, metadata)
            observe(SystemClock.elapsedRealtime())
        }

        override fun onPlaybackStateChanged(state: PlaybackState?) {
            // Callbacks arrive promptly on the main looper. lastPositionUpdateTime is
            // not used for durations because some players leave it stale on pause.
            val now = SystemClock.elapsedRealtime()
            val previousPosition = estimatedPosition(playback, now)
            val position = state?.position ?: PlaybackState.PLAYBACK_POSITION_UNKNOWN
            if (isRestart(previousPosition, position)) {
                // Repeat-one, replay from the start, or a new track whose metadata is late.
                checkpoint(now)
                resetCount()
                cycleStartedAt = now
            }
            playback = state
            observe(now)
        }

        override fun onSessionDestroyed() {
            sessions.remove(controller.sessionToken)?.close()
        }

        private fun observe(now: Long) {
            val nextTrack = reportedTrack
            val nextQueueId = playback?.activeQueueItemId ?: UNKNOWN_QUEUE_ID
            val queueChanged = queueId != UNKNOWN_QUEUE_ID &&
                nextQueueId != UNKNOWN_QUEUE_ID && queueId != nextQueueId
            val trackChanged = track?.id != nextTrack?.id
            val playing = playback?.state == PlaybackState.STATE_PLAYING

            if (trackChanged || queueChanged) {
                val cycleStart = cycleStartedAt
                val pendingCycle = cycleStart != null && now - cycleStart <= METADATA_GRACE_MILLIS
                if (!pendingCycle) {
                    checkpoint(now)
                    resetCount()
                    // A queue change without new metadata starts a cycle the title may follow.
                    if (!trackChanged) cycleStartedAt = now
                }
                if (trackChanged) cycleStartedAt = null
            }
            queueId = nextQueueId
            track = nextTrack
            if (!playing) checkpoint(now)
            else if (nextTrack != null && playingSince == null) playingSince = now
        }

        private fun resetCount() {
            playedMillis = 0L
            counted = false
        }

        private fun estimatedPosition(state: PlaybackState?, now: Long): Long {
            val position = state?.position ?: return PlaybackState.PLAYBACK_POSITION_UNKNOWN
            if (position < 0) return PlaybackState.PLAYBACK_POSITION_UNKNOWN
            val updatedAt = state.lastPositionUpdateTime
            if (state.state != PlaybackState.STATE_PLAYING || updatedAt !in 1..now) return position
            return position + ((now - updatedAt) * state.playbackSpeed).toLong()
        }

        private fun isRestart(previous: Long, current: Long): Boolean {
            if (previous < 0 || current < 0) return false
            return current <= RESTART_POSITION_MILLIS && previous - current >= RESTART_JUMP_MILLIS
        }

        private fun checkpoint(now: Long) {
            playingSince?.let { playedMillis += (now - it).coerceAtLeast(0L) }
            playingSince = null
            val current = track ?: return
            val threshold = if (current.durationMillis > 0) {
                (current.durationMillis / 2).coerceIn(1L, 30_000L)
            } else {
                30_000L
            }
            if (!counted && playedMillis >= threshold) {
                counted = true
                val recordedAt = System.currentTimeMillis()
                ListeningStore.io.execute {
                    try {
                        store.record(current, recordedAt)
                    } catch (_: SQLException) {
                        Log.w("SongBrief", "Could not save Android playback count")
                    }
                }
            }
        }

        fun close() {
            controller.unregisterCallback(this)
            checkpoint(SystemClock.elapsedRealtime())
        }
    }
}
