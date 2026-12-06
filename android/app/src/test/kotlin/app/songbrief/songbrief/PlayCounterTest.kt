package app.songbrief.songbrief

import app.songbrief.songbrief.PlayCounter.Status.OTHER
import app.songbrief.songbrief.PlayCounter.Status.PAUSED
import app.songbrief.songbrief.PlayCounter.Status.PLAYING
import org.junit.Assert.assertEquals
import org.junit.Test

class PlayCounterTest {
    private val recorded = mutableListOf<ListeningTrack>()
    private val counter = PlayCounter { recorded += it }
    private var now = 1_000_000L

    private fun song(title: String, album: String = "Album") =
        ListeningTrack("$title|$album", title, "Artist", album, 240_000L)

    private fun metadata(track: ListeningTrack?) = counter.onMetadata(track, now)

    private fun state(status: PlayCounter.Status, position: Long, queueId: Long = 1L) =
        counter.onPlaybackState(status, position, 1f, queueId, now)

    private fun advance(millis: Long) {
        now += millis
    }

    private fun recordedTitles() = recorded.map { it.title }

    @Test
    fun countsAfterThirtySecondsWhenPaused() {
        metadata(song("A"))
        state(PLAYING, 0)
        advance(31_000)
        state(PAUSED, 31_000)

        assertEquals(listOf("A"), recordedTitles())
    }

    @Test
    fun countsEachRepeatOfTheSameTrack() {
        metadata(song("A"))
        state(PLAYING, 0)
        advance(240_000)
        state(PLAYING, 0) // repeat-one
        advance(40_000)
        state(PAUSED, 40_000)

        assertEquals(listOf("A", "A"), recordedTitles())
    }

    @Test
    fun countsReplayFromTheStartAfterPause() {
        metadata(song("A"))
        state(PLAYING, 0)
        advance(60_000)
        state(PAUSED, 60_000)
        advance(3_600_000)
        state(PLAYING, 0)
        advance(31_000)
        state(PAUSED, 31_000)

        assertEquals(listOf("A", "A"), recordedTitles())
    }

    @Test
    fun ignoresZeroPositionFromStoppedState() {
        metadata(song("A"))
        state(PLAYING, 0)
        advance(60_000)
        state(OTHER, 0) // STOPPED or BUFFERING often reports 0
        advance(30_000)
        state(PLAYING, 90_000)
        advance(40_000)
        state(PAUSED, 130_000)

        assertEquals(listOf("A"), recordedTitles())
    }

    @Test
    fun ignoresStaleTimingAndCountsByWallClock() {
        metadata(song("A"))
        state(PLAYING, 0)
        advance(180_000)
        state(PAUSED, 0) // a player that never advanced its reported position

        assertEquals(listOf("A"), recordedTitles())
    }

    @Test
    fun creditsTimeBeforeLateMetadataToTheNewTrack() {
        metadata(song("A"))
        state(PLAYING, 0, queueId = 1)
        advance(20_000)
        state(PLAYING, 0, queueId = 2) // next track starts, title not yet sent
        advance(4_000)
        metadata(song("B"))
        advance(27_000)
        state(PAUSED, 31_000, queueId = 2)

        assertEquals(listOf("B"), recordedTitles())
    }

    @Test
    fun doesNotCarryTimeIntoATrackSkippedSoonAfter() {
        metadata(song("A"))
        state(PLAYING, 0, queueId = 1)
        advance(120_000)
        metadata(song("B")) // title first
        advance(200)
        state(PLAYING, 0, queueId = 2) // then the new position
        advance(20_000)
        metadata(song("C")) // skipped B after 20 seconds
        advance(10_000)
        state(PAUSED, 10_000, queueId = 3)

        assertEquals(listOf("A"), recordedTitles())
    }

    @Test
    fun keepsTheCountWhenMetadataBrieflyDisappears() {
        metadata(song("A"))
        state(PLAYING, 0)
        advance(40_000)
        state(PAUSED, 40_000)
        metadata(null)
        metadata(song("A"))
        state(PLAYING, 40_000)
        advance(40_000)
        state(PAUSED, 80_000)

        assertEquals(listOf("A"), recordedTitles())
    }

    @Test
    fun treatsALateAlbumNameAsTheSameSong() {
        metadata(song("A", album = ""))
        state(PLAYING, 0)
        advance(20_000)
        metadata(song("A", album = "Album"))
        advance(20_000)
        state(PAUSED, 40_000)

        assertEquals(listOf("A|Album"), recorded.map { it.id })
    }

    @Test
    fun keepsTheCountAcrossSessionSwaps() {
        metadata(song("A"))
        state(PLAYING, 0, queueId = 7)
        advance(40_000)
        counter.detach(now) // the app's session is replaced
        metadata(song("A"))
        state(PLAYING, 40_000, queueId = 1) // the new session numbers its queue differently
        advance(40_000)
        state(PAUSED, 80_000, queueId = 1)

        assertEquals(listOf("A"), recordedTitles())
    }

    @Test
    fun creditsANewQueueItemWhoseTitleFollows() {
        metadata(song("A"))
        state(PLAYING, 100_000, queueId = 1)
        advance(10_000)
        state(PLAYING, PlayCounter.UNKNOWN, queueId = 2) // no position reported
        advance(2_000)
        metadata(song("B"))
        advance(29_000)
        state(PAUSED, 31_000, queueId = 2)

        assertEquals(listOf("B"), recordedTitles())
    }
}
