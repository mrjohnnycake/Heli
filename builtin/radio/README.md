# Internet Radio

Built into Heli: live internet radio from the [Radio Browser](https://www.radio-browser.info) directory, a free, community-run list of stations.

- **Home:** your favorites, stations near you (set your country in the plugin's settings), most popular and trending.
- **Explore:** Stations, Genres and Countries tabs.
- **Search:** find stations by name.
- **My Stations:** the heart button saves a station. Saved stations show on Home and in the Library's My Stations tab. It sorts by date added, station name, country or genre (Genres A-Z lists a station under each of its genres) (`libraryLabels.tracks.sorts` in plugin.json; the country is stored as the album).
- **Genres:** a station's genres are its directory tags minus places (countries, regions, US and German states, big cities), stream formats and bitrates, and two-letter codes. Anything else that isn't a genre, such as a small town, can be added to the **Hidden tags** setting. A station with no genre tags gets genres named in its own name instead ("Comedy Beast Radio" is Comedy, "Radiofreeform" is Freeform).
- **Edit:** right-click a station and choose **Edit** to set your own artwork, click genres to hide them, or type your own genres. Edits are kept per station (storage key `edits`) and apply everywhere the station shows: My Stations, Home, search and browsing. Your artwork is copied into the plugin's data folder (`covers/`).
- **Now playing:** when a station announces its song (ICY metadata) it shows under the station, with an optional notification on each change.

Streams are marked `live`, so the app never downloads or caches them. The queue, shuffle, repeat, previous and next are hidden while a station plays (`"queue": false`); the player keeps just play/pause.

The plugin id stays `mrjohnnycake.radio`: favorites and edits are stored under it.
