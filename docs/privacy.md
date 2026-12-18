# Jamra's privacy

Jamra has no server of its own, no account of its own, no analytics and no advertising. Nothing
you read, save or type is sent to its developer.

**What stays on your device.** Your saved, read and hidden stories, your filters and preferences,
the stories and replies kept for reading offline, and the pages cached to make it quick. All of it
in the app's own data folder; Settings > Offline storage clears it, and uninstalling removes it.

**Who Jamra talks to.**

- **Hacker News** (`hacker-news.firebaseio.com`, `news.ycombinator.com`): to read stories, replies
  and profiles; and, when you sign in, to reply, vote and submit as you.
- **Algolia** (`hn.algolia.com`): when you search.
- **The sites that are linked.** With *Link previews* on, the first links in a reply are asked for
  their title and picture as the reply comes into view; *Reader* and *In Jamra* open the page you
  chose. Each of those sites sees your address as any site you visit does. Turn *Link previews*
  off in Settings to ask no site you did not open.

**Your Hacker News account.** Your password goes to Hacker News's own sign-in, once, over HTTPS,
and is not kept. Jamra keeps the session Hacker News answers with in the system's keyring, on the
device, until you sign out. It is in no backup.

**Notifications.** With them on, Jamra asks Hacker News now and then, also while it is closed,
whether the stories you follow or your own comments have something new. Nothing else is sent.

**Permissions (Android).** Internet; vibration (a tap you can feel); notifications, asked when the
first one is due.

Jamra is not affiliated with Hacker News or Y Combinator.

Contact: Sultan Al Isaiee, www.foxoman.net
