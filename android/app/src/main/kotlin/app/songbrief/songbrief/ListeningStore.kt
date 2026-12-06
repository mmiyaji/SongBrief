package app.songbrief.songbrief

import android.content.Context
import android.database.sqlite.SQLiteDatabase
import android.database.sqlite.SQLiteOpenHelper
import android.media.MediaMetadata
import android.util.Base64
import java.security.MessageDigest
import java.util.concurrent.Executors

data class ListeningTrack(
    val id: String,
    val title: String,
    val artist: String,
    val album: String,
    val durationMillis: Long,
) {
    /** True for the same song, including when one report lacks the album name. */
    fun isSameSong(other: ListeningTrack): Boolean =
        id == other.id || title == other.title && artist == other.artist &&
            (album.isEmpty() || other.album.isEmpty())

    companion object {
        fun from(player: String, metadata: MediaMetadata?): ListeningTrack? {
            metadata ?: return null
            val title = (metadata.getString(MediaMetadata.METADATA_KEY_TITLE)
                ?: metadata.getString(MediaMetadata.METADATA_KEY_DISPLAY_TITLE))
                ?.trim()?.takeIf { it.isNotEmpty() } ?: return null
            val artist = (metadata.getString(MediaMetadata.METADATA_KEY_ARTIST)
                ?: metadata.getString(MediaMetadata.METADATA_KEY_DISPLAY_SUBTITLE)).orEmpty().trim()
            val album = metadata.getString(MediaMetadata.METADATA_KEY_ALBUM).orEmpty().trim()
            val identity = listOf(player, title, artist, album).joinToString(separator = "") {
                "${it.length}:$it"
            }
            val id = Base64.encodeToString(
                MessageDigest.getInstance("SHA-256").digest(identity.toByteArray()),
                Base64.URL_SAFE or Base64.NO_WRAP or Base64.NO_PADDING,
            )
            return ListeningTrack(id, title, artist, album,
                metadata.getLong(MediaMetadata.METADATA_KEY_DURATION).coerceAtLeast(0L))
        }
    }
}

class ListeningStore(context: Context) : SQLiteOpenHelper(
    context, context.noBackupFilesDir.resolve("listening.db").absolutePath, null, 1,
) {
    companion object {
        val io = Executors.newSingleThreadExecutor()
    }

    override fun onCreate(db: SQLiteDatabase) {
        db.execSQL(
            """CREATE TABLE tracks (
                id TEXT PRIMARY KEY, title TEXT NOT NULL, artist TEXT NOT NULL,
                album TEXT NOT NULL, duration INTEGER NOT NULL, plays INTEGER NOT NULL,
                last_played INTEGER NOT NULL
            )"""
        )
    }

    override fun onUpgrade(db: SQLiteDatabase, oldVersion: Int, newVersion: Int) = Unit

    fun record(track: ListeningTrack, at: Long) {
        val db = writableDatabase
        db.beginTransaction()
        try {
            db.execSQL(
                """INSERT OR IGNORE INTO tracks
                    (id, title, artist, album, duration, plays, last_played)
                    VALUES (?, ?, ?, ?, ?, 0, 0)""",
                arrayOf(track.id, track.title, track.artist, track.album, track.durationMillis),
            )
            db.execSQL(
                """UPDATE tracks SET plays = plays + 1,
                    duration = MAX(duration, ?), last_played = MAX(last_played, ?)
                    WHERE id = ?""",
                arrayOf(track.durationMillis, at, track.id),
            )
            db.setTransactionSuccessful()
        } finally {
            db.endTransaction()
        }
    }

    fun tracks(recentOnly: Boolean): List<Map<String, Any>> {
        return readableDatabase.query(
            "tracks", null, null, null, null, null, "last_played DESC, id",
            if (recentOnly) "50" else null,
        ).use { cursor ->
            buildList {
                while (cursor.moveToNext()) {
                    add(mapOf(
                        "id" to cursor.getString(0),
                        "title" to cursor.getString(1),
                        "artist" to cursor.getString(2),
                        "albumTitle" to cursor.getString(3),
                        "durationSeconds" to cursor.getLong(4) / 1000,
                        "playCount" to cursor.getLong(5),
                        "lastPlayedAtMillis" to cursor.getLong(6),
                    ))
                }
            }
        }
    }
}
