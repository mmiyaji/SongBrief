package app.songbrief.songbrief

/**
 * Counts plays for one player app from its media-session callbacks.
 *
 * One counter outlives the app's individual sessions, so a player that swaps or
 * republishes its session does not count the same play twice. Calls arrive on the
 * main looper and `now` is SystemClock.elapsedRealtime().
 */
internal class PlayCounter(private val record: (ListeningTrack) -> Unit) {
    enum class Status { PLAYING, PAUSED, OTHER }

    companion object {
        /** Matches PlaybackState.PLAYBACK_POSITION_UNKNOWN and QueueItem.UNKNOWN_ID. */
        const val UNKNOWN = -1L

        // Returning to within this of the start, from at least the jump further on, is a new play.
        private const val RESTART_POSITION_MILLIS = 3_000L
        private const val RESTART_JUMP_MILLIS = 5_000L

        // Players report a new title and its new position or queue item up to this far apart.
        private const val METADATA_SKEW_MILLIS = 5_000L

        private const val MAX_THRESHOLD_MILLIS = 30_000L
    }

    private var track: ListeningTrack? = null
    private var playing = false
    private var queueId = UNKNOWN
    private var playingSince: Long? = null
    private var playedMillis = 0L
    private var counted = false
    private var trackChangedAt: Long? = null

    // Start of a play seen before its title. Time since then belongs to the next title.
    private var cycleStartedAt: Long? = null

    // Last position reported while playing or paused. Other states often report 0
    // even when playback later resumes mid-track, so they are not used for restarts.
    private var anchorPosition = UNKNOWN
    private var anchorTime = 0L
    private var anchorSpeed = 0f

    fun onMetadata(reported: ListeningTrack?, now: Long) {
        observe(reported, queueId, now)
    }

    fun onPlaybackState(status: Status, position: Long, speed: Float, activeQueueId: Long, now: Long) {
        if (status != Status.OTHER && position >= 0) {
            if (isRestart(positionAt(now), position)) {
                // Repeat-one, a replay from the start, or a new track whose title is late.
                checkpoint(now)
                resetCount()
                // A title reported just before already names this play.
                cycleStartedAt = if (changedTrackRecently(now)) null else now
            }
            anchorPosition = position
            anchorTime = now
            anchorSpeed = if (status == Status.PLAYING) speed else 0f
        }
        playing = status == Status.PLAYING
        observe(null, activeQueueId, now)
    }

    /** Stops timing when a session goes away. The count is kept for the next session. */
    fun detach(now: Long) {
        playing = false
        checkpoint(now)
        // Queue item IDs are only comparable within one session.
        queueId = UNKNOWN
    }

    private fun observe(reported: ListeningTrack?, nextQueueId: Long, now: Long) {
        val current = track
        // Metadata can briefly disappear or fill in later; only another song is a change.
        val trackChanged = reported != null && (current == null || !current.isSameSong(reported))
        val queueChanged = queueId != UNKNOWN && nextQueueId != UNKNOWN && queueId != nextQueueId

        if (trackChanged || queueChanged) {
            val cycleStart = cycleStartedAt
            val pendingCycle = cycleStart != null && now - cycleStart <= METADATA_SKEW_MILLIS
            if (!pendingCycle) {
                checkpoint(now)
                resetCount()
                // A new queue item without its title: the title may follow shortly.
                cycleStartedAt = if (!trackChanged && !changedTrackRecently(now)) now else null
            }
            if (trackChanged) {
                cycleStartedAt = null
                trackChangedAt = now
            }
        }
        if (reported != null) track = reported
        queueId = nextQueueId
        if (!playing) {
            checkpoint(now)
        } else if (track != null && playingSince == null) {
            playingSince = now
        }
    }

    private fun checkpoint(now: Long) {
        playingSince?.let { playedMillis += (now - it).coerceAtLeast(0L) }
        playingSince = null
        val current = track ?: return
        if (!counted && playedMillis >= thresholdFor(current)) {
            counted = true
            record(current)
        }
    }

    private fun resetCount() {
        playedMillis = 0L
        counted = false
    }

    private fun thresholdFor(track: ListeningTrack): Long =
        if (track.durationMillis > 0) {
            (track.durationMillis / 2).coerceIn(1L, MAX_THRESHOLD_MILLIS)
        } else {
            MAX_THRESHOLD_MILLIS
        }

    private fun positionAt(now: Long): Long {
        if (anchorPosition < 0) return UNKNOWN
        return anchorPosition + ((now - anchorTime) * anchorSpeed).toLong()
    }

    private fun isRestart(previous: Long, current: Long): Boolean =
        previous >= 0 && current in 0..RESTART_POSITION_MILLIS &&
            previous - current >= RESTART_JUMP_MILLIS

    private fun changedTrackRecently(now: Long): Boolean =
        trackChangedAt?.let { now - it <= METADATA_SKEW_MILLIS } == true
}
