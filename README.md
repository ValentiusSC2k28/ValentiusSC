# Hue & Harmony — game night app

The class game-night website: team sign-in, live team scoreboard, activity centre, Last Man Standing, the treasure hunt, Charades, Karaoke, and an admin dashboard that controls almost everything.

The site is plain files hosted on GitHub Pages. Everything else (players, scores, rooms, settings) lives in Supabase, on the free plan.

## Files

| File | What it is |
| --- | --- |
| `index.html` | The page shell and version number |
| `style.css` | All colours and layout |
| `supabase.js` | Everything that talks to the database. **Your project URL and key go here.** |
| `script.js` | Sign-in, team colours, home, scoreboard, schedule, info pages, winner reveal, default settings |
| `lms.js` | Last Man Standing (tokens, rounds, abilities, nicknames) |
| `hunt.js` | Treasure hunt |
| `games.js` | "Other online games" in the menu: Charades and Karaoke (player screens and their admin sections) |
| `KARAOKE-SYNCED-LYRICS.md` | How karaoke lyrics sync to the music, and where they come from |
| `admin.js` | The admin dashboard |
| `setup.sql` | Run once in Supabase. Not part of the website. |

## First-time setup (about 20 minutes)

### 1. Create the Supabase project
1. Go to supabase.com → **New project**. Any name; pick the region closest to Nigeria (for example, Europe West or South Africa if offered). Save the database password somewhere.
2. When it is ready: **SQL Editor** → **New query** → paste the whole of `setup.sql` → **Run**. The result says `Hue & Harmony setup complete`.
3. **Project Settings → API**: copy the **Project URL** and the **anon public** key.

### 2. Put the keys in the code
Open `supabase.js` and replace `https://YOUR-PROJECT.supabase.co` and `YOUR-ANON-KEY` with the two values. The anon key is safe to publish; the database rules in `setup.sql` protect everything.

### 3. Create the GitHub repository and turn on Pages
1. New repository (public), for example `hue-harmony`.
2. Upload all the files (`index.html`, `style.css`, `supabase.js`, `script.js`, `lms.js`, `hunt.js`, `admin.js`, `README.md`; `setup.sql` too for safekeeping).
3. **Settings → Pages** → Source: **Deploy from a branch** → Branch: `main`, folder `/ (root)` → Save. After a minute the site is at `https://YOUR-USERNAME.github.io/hue-harmony/`.

### 4. Supabase sign-in settings (for admins)
**Authentication → URL Configuration**
- **Site URL**: your GitHub Pages address from step 3.
- **Redirect URLs**: add the same address.

**Authentication → Sign In / Providers → Email**: switch **Confirm email** off, so admin accounts work immediately. (Supabase's built-in email only sends a few emails an hour, so confirmation and password-reset emails are unreliable without your own email service. Players never use email: they sign in with name + PIN.)

### 5. Make yourself the first admin
Do this straight away, before sharing the link:
1. Open the site → **Admin** (bottom of the sign-in screen, or add `#/admin` to the address).
2. Type your email and a password → **Create an admin account** → then **Sign in**.
3. The very first account becomes the first admin automatically. Add the other admins (up to 5) in **Admin → Admins**; each of them first creates an account the same way.

### 6. Prepare the event in the dashboard
- **Teams**: check the four names and colours.
- **Games**: add every physical game and the points for 1st, 2nd, 3rd, 4th.
- **Activity centre**: the schedule. Tick *Visible* for what players should see.
- **Treasure hunt**: add stations (clue, challenge, answers, hint), then **Build routes**, then **Print QR codes** and stick them up.
- **Appearance**, **Text & wording**, **Pages & home tiles**: anything you want to change.
- **Danger zone**: clear your test points and players before the event.

## The treasure hunt

- **Admin → Treasure hunt** holds everything: clue steps (add, remove, reorder). Each step has **one clue and one optional hint that every team sees**, plus a **pool of QR codes** (one per team to start with; add or delete codes freely). Each code has its own question, password(s) and a private note of where it is stuck. Also: each team's final riddle (who to snap with), decoy codes, and the hunt settings.
- **Shared codes:** any team on a step can use any free code at that step. Once a team uses a code it is taken: another team that scans it sees "Another team already used this code. Find another one nearby!" with no penalty. Admins can "Make free again" if needed.
- **Print all QR codes** makes a sheet of every code, plus the decoys. The small corner label (for example "Step 3 · Code 2 · Library") tells you where each one goes. Codes never change when you edit the wording, so you can print early. Codes printed before this version still work.
- **The Navigator:** each team picks one phone (the first member to tap "Be our Navigator"). Only that phone can scan, type passwords, use hints and complain. Admins can change it under "Teams right now".
- **Rules** (all changeable in Hunt settings): a code from another step or a decoy costs points every time; a wrong password locks the team for 30 seconds; hints cost points.
- **Typos:** "Typos allowed in passwords" (0, 1 or 2 letters, default 1). Passwords shorter than 5 letters must always be exact. Capitals, spaces and punctuation are always ignored, and `|` still separates accepted answers.
- **Complaints:** after a wrong password the Navigator can send it to the admins. Every signed-in admin gets an alert bar with a sound on *any* screen (the player app or the dashboard) showing the team, the question, what they typed and the accepted answers, with **Accept** (the team moves on at once) and **Reject** (the team is told). The 30-second lock still runs; the team may keep trying meanwhile. If the team has already moved on, Accept changes nothing.
- After the last password the team sees "Finished! Go find your person" and their final riddle. The hunt never awards points by itself: enter the winners in **Scores**.

## Physical games (menu ☰ → Games line-up)

- **Admin → Physical games:** each game has an emoji, a one-line hook, players per team, where it happens, the rules (`**bold**` and `- ` bullets work), and the points for 1st, 2nd, 3rd and so on.
- **Link a game to a schedule item** (or tap **Add to schedule**). The game card then shows that item's time, and its **Live now / Up next / Done** badge follows the schedule. Schedule items linked to a game get a "See the game" button.
- **Results:** on each game card, pick the team for each place. Points fill in from the place and can be changed. **+ Add a team** allows ties (two teams on the same place). **Update result** replaces the previous result, so nothing is counted twice; **Clear result** removes it. Results go straight to the scoreboard.
- **Players' Games line-up:** live game pinned at the top, then the rest in schedule order, each with what's up for grabs, "How to play", and a 🥇🥈🥉 podium once a result is saved.
- **Suspense:** "Show results (podiums) to players" hides every podium at once; each game also has its own switch. Players then see "Result is in, but it is a secret for now…".

## Last Man Standing (version 4)

- **Tokens:** every attack costs 1 token and takes 1 life. Starting tokens are half the players (at least 4, at most 10) unless the room creator sets a number. Everyone gets +1 token each round.
- **Timed rounds:** 45, 60, 90 or 120 seconds, chosen by the room creator. There's no limit on rounds: the game ends the moment one regular player is left.
- **Abilities:** each round every regular player is dealt 2 of **Shield** (blocks the first attack this round), **Redirect** (the first attack this round bounces back to the attacker) and **Supply drop** (+2 tokens), and picks 1. Unused abilities expire at the end of the round.
- **Investigate:** once per game, learn whether one player is a bad egg. Only you see the result, 60 seconds later.
- **Trade:** 3 tokens for 1 life, as often as you can afford it.
- **Bad eggs:** attacking one bounces back. The attacker sees exactly the same message as hitting a Redirect, so nobody can tell which it was. Bad eggs get tokens and can trade, but get no abilities and can't investigate.
- **Hidden information:** other players' lives are never shown. The feed names whoever is on the receiving end ("Someone attacked Tobi", "Tobi is out!"), never who did it. Investigate shows only "Someone used Investigate."
- **No hiding:** when 3 or fewer regular players are left, anyone who doesn't attack during a round loses a life. If that would knock everyone out, the player who attacked most recently survives. The room creator can switch this off.
- **Nicknames:** the room creator switches them on or off (also from the lobby). Players may choose one before the start; the moderator can start any time, and anyone without a nickname plays under their sign-in name. The feed announces only the first nickname a player picks ("Captain X joined."), not later changes. Nicknames are never paired with real names on any player screen, the end-of-game table included (team colours are hidden too). Only admins can see who is who.
- Every default is in **Admin → Last Man Standing**.

## My profile (menu ☰)

Shows the player's name, team, points, MVP rank, games played and won, and what is live right now. Players can change their PIN without signing out. Names can only be changed by admins (Admin → Players → Rename); the player then signs in with the new name and the same PIN.

## Other online games (menu ☰)

Both can be hidden in their admin sections.

- **Charades (heads-up, v7)** (Admin → Charades): paste words (one per line, optional category). Then pick the guessing team, the actor and the guesser, set the round length (default 60 s) and points per correct word (default 10), and tap **Save & get ready**.
  - The **actor's phone is the game phone**. The actor taps **Tap to start**, then puts the phone on the guesser's forehead in landscape, with the screen facing the actor. After a 3-second countdown the word shows.
  - **Tilt down** (guesser nods the head down) = correct, adds the points to the team straight away. **Tilt up** = pass, free, no penalty. If the motion sensor is blocked, big ✓ / ↷ buttons work as a backup.
  - Everyone else on other teams sees the word on their own phones; the guessing team's phones show "No peeking!".
  - In the Charades tab the actor can switch **Landscape / Portrait**, flip the screen, swap the tilt direction, and use **Test my phone's tilt** before a round.
  - Admins can pause, resume or end a round from the live panel. **Use all words again** puts used words back in the pile. Load plenty of words: a 60-second round can use 15–20.
- **Karaoke** (Admin → Karaoke): add songs in any order: title, artist, singer, the singer's sign-in (so they can't rate themselves), team and lyrics. Choose who is singing, tap **Music started** when the instrumental starts, then **Song finished: open rating**. Everyone sees who is singing, the lyrics and who is up next. The audience rates out of 10 (one rating each, changeable); averages appear under Past performances. Points from ratings are optional and off by default.
- **Lyrics:** "Find synced lyrics" fills them in from LRCLIB (free, no key). Synced lyrics light up line by line on every phone; plain lyrics auto-scroll with a speed slider on each phone. Details in `KARAOKE-SYNCED-LYRICS.md`.

## Resetting test data

**Admin → Danger zone**: delete all points, log everyone out, log everyone out and let them re-pick their team colour, reset hunt progress (frees every code and clears complaints), reset Charades or reset Karaoke. In **Players**, admins can change anyone's team or log out one person.

## Changing things after launch

Almost everything is changed in the dashboard, with no code: wording, colours, fonts, logos, home tiles, info pages, points, game rules, polling speed, admins. Changes reach every phone within about 10 seconds.

**Admin → Settings → Advanced** shows every setting as JSON, including ones without their own field.

### Flyer fonts and logos
1. In GitHub, create a folder `assets` and upload the logo images and font files.
2. Logos: **Admin → Appearance → Logo images**: one per line, e.g. `assets/valentis.png`.
3. Fonts: add a file `assets/fonts.css`, for example:
   ```css
   @font-face { font-family: 'Flyer Display'; src: url('FlyerDisplay.woff2') format('woff2'); }
   ```
   then in **Admin → Appearance** set *Your own font stylesheet* to `assets/fonts.css` and *Display font* to `Flyer Display`.

### Publishing a code change
Raise the version number in `index.html` (`window.HH_VERSION` and every `?v=`) so phones fetch the new files, then upload.

### For whoever edits the code
- **A new setting**: add its starting value to `DEFAULT_SETTINGS` in `script.js`, and one `F(...)` line in the right section of `admin.js`.
- **New wording**: add a key to `DEFAULT_SETTINGS.text` and use `T('key')`. It appears in Admin → Text automatically.
- **Database changes**: edit `setup.sql` and run it again. It is safe to re-run and keeps your data (version 3 moved the old per-team hunt cards into the shared code pools automatically).
- Every piece of text shown on the page goes through `esc()`. Keep it that way.

## How it handles 150+ people on the free plan

Phones don't hold a live connection. They ask the database for small updates on a timer (every 8 s on the home screen, 2 s inside a game room, 4 s in the hunt, 3 s on Charades and Karaoke). The busiest realistic moment is about 65 small reads a second. That stays clear of the free plan's Realtime limits, which a live connection would hit with this many people.

- Game rules run inside the database, so a phone dying never breaks a game, and nobody's phone ever receives other players' roles or lives.
- The free plan **pauses a project after a period of no activity**. Open the Supabase dashboard in the days before the event and on the morning itself.
- Before the event, do a rehearsal with 10–20 phones.

## Known limits
- Admin password-reset emails depend on Supabase's email service (see step 4).
- The in-app camera scanner needs camera permission. If it fails, the phone's normal camera opens the code's link, or players type the short code printed under it.
- Karaoke sync is as good as the moment an admin taps "Music started" (usually within half a second); use the ±0.5 s buttons to correct it. A phone that was asleep catches up on its next check.
- "Find synced lyrics" needs LRCLIB to answer from the admin's phone. If it can't, paste the lyrics.
