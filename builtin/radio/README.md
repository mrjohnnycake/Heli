# Internet Radio for YesPlayMusic

Live internet radio from the [Radio Browser](https://www.radio-browser.info) directory, a free, community-run list of stations.

- **Home:** your favorites, stations near you (set your country in the plugin's settings), most popular and trending.
- **Explore:** Stations, Genres and Countries tabs.
- **Search:** find stations by name.
- **My Stations:** the heart button saves a station. Saved stations show on Home and in the Library's My Stations tab. It sorts by date added, station name, country or genre (Genres A-Z lists a station under each of its genres) (`libraryLabels.tracks.sorts` in plugin.json; the country is stored as the album).

Streams are marked `live`, so the app never tries to download or cache them. The queue, shuffle, repeat, previous and next are hidden while a station plays (`"queue": false`), since they mean nothing for radio; the player keeps just play/pause.

## Needs

A YesPlayMusic build with the `live` stream flag, `libraryKinds`, `libraryLabels` and `queue` (the mrjohnnycake fork, `development` branch). On the stock app, playing a station would also download the stream into the audio cache, and the Library would show empty Artists, Albums and Playlists tabs.

## Development

Link this folder into the plugin directory, then click Reload in Settings → Plugins:

```bash
ln -s "$PWD" ~/.local/share/YesPlayMusic/plugins/mrjohnnycake.radio
```
- **Genres:** a station's genres are its directory tags minus places (countries, regions, US and German states, big cities), stream formats and bitrates, and two-letter codes. Anything else that isn't a genre, such as a small town, can be added to the **Hidden tags** setting. A station with no genre tags gets genres named in its own name instead ("Comedy Beast Radio" is Comedy, "Radiofreeform" is Freeform).
- **Edit:** right-click a station and choose **Edit** to set your own artwork, click genres to hide them, or type your own genres. Edits are kept per station (storage key `edits`) and apply everywhere the station shows: My Stations, Home, search and browsing. Your artwork is copied into the plugin's data folder (`covers/`).
