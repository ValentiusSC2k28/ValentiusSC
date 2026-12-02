# Karaoke: how synced lyrics work

## The short answer

- **No API key is needed.** The lyrics come from **LRCLIB** (lrclib.net), a free, open lyrics library. There is no account to create, no key to paste and no cost.
- Synced lyrics **are feasible** and are built in. If LRCLIB doesn't have a song, or can't be reached, you paste the lyrics yourself and the app either syncs them (if they have times) or auto-scrolls them.

## What "synced lyrics" are

Synced lyrics use a simple text format called **LRC**. Each line starts with the time it is sung, in minutes and seconds:

```
[00:12.40]I got my head out under water
[00:16.10]Feeling like the night is young
[00:20.85]Hold me close and don't let go
```

`[00:12.40]` means 12.4 seconds after the music starts. Lyrics without these times are "plain" lyrics.

## How the app keeps every phone in time

1. When the singer is ready, an admin picks them under **Admin → Karaoke → Now singing**. Every phone shows "Now singing" and loads the lyrics once.
2. The moment the instrumental starts playing, the admin taps **Music started**. The database stores that moment using its own clock.
3. Every phone already knows how far its own clock is from the database clock (it measures this on every check). So each phone works out "the music has been playing for 34.2 seconds" by itself, about 7 times a second, and lights up the line whose time has just passed. The highlighted line scrolls to the middle of the box.
4. Phones don't need a live connection for this. Once "Music started" has reached a phone (within about 3 seconds), the highlighting runs on the phone itself.

### If the lyrics run early or late
The tap can be a little off, or the instrumental may have a longer intro than the original song. In **Admin → Karaoke** use:
- **Lyrics late? −0.5 s**: if the words light up after they are sung.
- **Lyrics early? +0.5 s**: if they light up before.

Each tap moves every phone at once. **Restart the clock** starts the timing again from now.

### If something goes wrong
Each person can switch their own phone from **Follow the music** to **Auto-scroll**, which simply scrolls the lyrics at the speed they set with the slider. Songs with plain lyrics always use auto-scroll, starting when the admin taps "Music started" (or when the person taps Play).

## Getting the lyrics into a song

1. In **Admin → Karaoke**, add the song and type the **title** (and the artist, for a better match).
2. Tap **Find synced lyrics (LRCLIB)**. A list of matches appears, showing each version's length and whether it is synced.
3. Pick the version whose length matches the instrumental you will play. The lyrics fill the box; tap **Save song**.

If nothing is found, or you see "Could not reach LRCLIB", paste the lyrics yourself:
- **Plain lyrics** from any lyrics site work at once (auto-scroll).
- **Synced lyrics:** search the song on lrclib.net in a browser, or use any `.lrc` file, and paste the text with the `[00:12.40]` times.

## For whoever edits the code

- The app calls `https://lrclib.net/api/search?track_name=…&artist_name=…` straight from the admin's browser (`games.js`, action `adm.kFind`). The response gives `trackName`, `artistName`, `albumName`, `duration` (seconds), `plainLyrics` and `syncedLyrics`.
- LRCLIB asks apps to identify themselves where possible. Browsers don't allow a custom User-Agent, so none is sent; requests are only made when an admin taps the button.
- The chosen lyrics are copied into `hh_karaoke_songs.lyrics`, so the event never depends on LRCLIB being up.
- Live state lives in `hh_state` under the key `karaoke`: `song_id`, `started_at`, `offset_ms`, `rating_song`. A phone's position in the song is `server now − started_at + offset_ms`.
- Parsing (`Lyrics.parse` in `games.js`) supports lines with several times (`[00:10.00][01:10.00]Chorus`) and ignores tags such as `[ar:Artist]`.
