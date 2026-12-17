# Audiobookshelf

Built into Heli: audiobooks from your own [Audiobookshelf](https://www.audiobookshelf.org) server.

- **Audiobooks only.** Only libraries of books are used, never podcast libraries, and books with no audio (ebooks) are left out everywhere.
- **Sign in:** fill in the server address and an API key in the plugin's settings (Audiobookshelf → Settings → API Keys; older servers: the API token on your account page). Pick one library by name or ID, or leave it empty for every audiobook library.
- **Home:** the server's own shelves (Continue Listening, Recently Added, series, authors…).
- **Library:** Books (sort by date added, title, author or series), Authors and Series. A series opens like a playlist, in reading order.
- **Playing:** a book is one item with its chapters. Previous/Next move between chapters, Now Playing lists them, and the speed button (0.75× to 3×) remembers its speed per book. Books split into several files play as one.
- **Progress:** a book starts where the server says you are (so it picks up after the phone app), and the app reports your place back every 15 seconds and when you pause, skip or quit, as a listening session. Reaching the end marks it finished; right-click a book to mark it finished or not.

The icon is the Audiobookshelf logo by advplyr, from [advplyr/audiobookshelf](https://github.com/advplyr/audiobookshelf) (GPL-3.0).
