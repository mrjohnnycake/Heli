# PinePods

Built into Heli. Plays podcasts from a self-hosted [PinePods](https://github.com/madeofpendletonwool/PinePods) server.

- **Podcasts:** your subscriptions; open one for its episodes, newest first.
- **Lists:** your PinePods Queue, Saved episodes and History.
- **Episodes:** the newest episodes across all your subscriptions.
- **Home:** Continue Listening, Up Next, New Episodes and Your Podcasts.

Episodes resume where you left off on any device, and Heli reports your place back to PinePods (`POST /api/data/progress`, or the older `record_listen_duration` on servers without it). Playback speed is remembered per podcast. The track menu marks episodes played or unplayed, saves them, and adds them to or removes them from the PinePods queue.

## Setup

In PinePods open **Settings → API Keys** and create a key. In Heli open **Settings → Plugins → PinePods**, fill in the server address (for example `http://192.168.1.10:8040`) and the API key, and use **Test Connection**.

The icon is the PinePods logo by madeofpendletonwool, from [madeofpendletonwool/PinePods](https://github.com/madeofpendletonwool/PinePods) (GPL-3.0), made round with the pink ring from its round version.
