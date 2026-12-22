# Changelog

## 1.1.5 (build 13)

### Added
- **DXCC, grid and "new" icons in the confirmations list.** Each confirmed QSO shows its DXCC entity and gridsquare, with an icon when it is your first confirmed contact with that call, grid, DXCC, or DXCC on that band. The DXCC comes from Wavelog's callsign lookup for the QSO date, since its QSO list carries no DXCC.
- **Confirmations in the recent contacts list.** With an API v2 key, confirmed contacts get a check and the same "new" icons. Here "new" means no older confirmed contact has that call, grid, DXCC, or DXCC on that band.

### Changed
- The confirmations popup closes only from its Close button, so a stray tap can't dismiss it.

### Play Store "What's new" (under 500 characters)

```
New in 1.1.5:
• The new confirmations list shows each contact's DXCC and grid, with an icon for a new call, grid, DXCC or DXCC on band
• The recent contacts list now marks confirmed contacts, with the same icons
• A stray tap no longer closes the confirmations list
```

## 1.1.4 (build 10)

### Added
- **New confirmations on open.** With an API v2 (wl2_) key, the app lists QSOs newly confirmed (LoTW, paper QSL, eQSL, QRZ or Clublog) since you last opened it. The first launch only records what is already confirmed.

### Play Store "What's new" (under 500 characters)

```
New in 1.1.4:
• With a Wavelog API v2 key, the app now shows the contacts that were confirmed since you last opened it
```

## 1.1.3 (build 9)

### Fixed
- **No more false streak alerts.** The 21:45 UTC reminder no longer warns when it couldn't reach Wavelog, which could happen even after a QSO logged by another program (such as FT8). It also now sees contacts logged in the app since its last run.

### Play Store "What's new" (under 500 characters)

```
New in 1.1.3:
• Fixed streak reminders that could warn even though you had already made a contact today
```

## 1.1.2 (build 8)

### Changed
- **Built with Flutter 3.50.** Updated the app framework, Android build tools and plugins. On iPhone, the app now needs iOS 15 or later.

### Fixed
- A network error while retrying a QRZ lookup after logging in again is now handled, so the lookup can carry on.

### Play Store "What's new" (under 500 characters)

```
New in 1.1.2:
• Updated app framework and Android components
• More reliable QRZ lookups when the login has expired
```

## 1.1.1 (build 7)

### Changed
- **Streak banner always on with a v2 key.** The daily streak shows on the main screen whenever you use a `wl2_` key. The Settings switch is now **Streak reminder** and only turns the 21:45 UTC notification on or off. If you had the streak tracker switched off, the reminder stays off.

### Play Store "What's new" (under 500 characters)

```
New in 1.1.1:
• Your daily QSO streak now always shows on the main screen when you use an API v2 (wl2_) key
• Settings → Daily Streak → Streak reminder turns just the 21:45 UTC notification on or off
```

## 1.1.0 (build 6)

### New
- **API v2 keys.** Wavelog `wl2_` keys work alongside v1 keys; the key field shows which version and scopes were detected.
- **Contact history.** The WORKED badge shows how many times you've worked the call ("WORKED 5×"); tap it for your 5 most recent contacts with that station (v2 key).
- **Logbook viewer.** The book icon shows your last 10–100 contacts, from Wavelog (v2 key) or from the phone.
- **Daily streak.** A banner shows your Wavelog QSO streak and today's count, and a reminder at 21:45 UTC warns on days you haven't logged yet. The banner shows whenever you use a v2 key; the reminder can be switched off in Settings.
- **Recall last parks.** A button in Select Activity adds the parks from the contact you just logged, for when two operators share a park.
- **FreeDV** is now a loggable mode (sent to Wavelog as DIGITALVOICE / FREEDV).
- **Lookups through Wavelog.** If the phone has no QRZ login, or QRZ doesn't know the call, names and locations come from the callbook set up on your Wavelog server, then from your last contact with the call.
- **Better map.** Labels are in English everywhere, and a built-in world map keeps the map working without a signal.

### Improved
- Park search accepts 5-digit references and is more forgiving; Settings shows when the park list was downloaded.
- Polished app icon (same hand-drawn artwork).

### Fixed
- Looking up a call QRZ doesn't know no longer retries forever in the background.
- The sync spinner in the menu no longer gets stuck.
- The location line no longer starts with a stray comma when the city is unknown.

### Play Store "What's new" (under 500 characters)

```
New in 1.1:
• Daily QSO streak banner, with an evening reminder before it ends
• Tap WORKED to see your past contacts with a station (API v2 key)
• Logbook viewer for your latest contacts
• Recall the last parks with one tap when hunting two-op activations
• FreeDV mode
• Callsign lookups through your Wavelog server's callbook
• English map labels, and a built-in map that works offline
• Fixes for QRZ lookups and the sync spinner
```

## 1.0.2 (build 5)

Earlier releases: see the git tags `v1.0.0+2`, `v1.0.1+4` and `v1.0.2+5`.
