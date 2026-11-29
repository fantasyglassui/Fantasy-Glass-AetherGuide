# Changelog

## v1.15.0
* First release from this repository. Engine and free starter routes as of v1.15.
* AG1 strings now use `~` between header fields (older `|` strings still import).
* Route validator: removed the `>= 90000` quest ID check (Forever uses 9xxxx IDs), added `placeholder = true` step detection, and flags the placeholder Zephras Isle map ID 1600.
* Zephras Isle: *The Anchors of Zephras* (#94414) now starts, completes and turns in at Halaan Hawk-Eye's tower in Thendal Village; Horde routes renamed to Skyshaper and hand off to The Barrens campaign.
* Teldrassil: optional travel step toward Darkshore at the end of the route.
* Starter pack title now carries the Fantasy Glass branding.

### Known issues
* Zephras Isle steps still use placeholder map ID 1600, so waypoints and map pins don't work on the island yet.
