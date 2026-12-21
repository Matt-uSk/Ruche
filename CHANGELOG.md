# Changelog

## 0.9.5-beta.1

- Unread counts are no longer reset to 0 when a service hibernates (0.9.4 regression), which could also cause false “new messages” notifications with periodic wake-ups
- “Hibernate” works again on the displayed service (0.9.4 regression)
- A page that could not load (no network yet at launch) is retried automatically
- A service is no longer hibernated automatically during a call or while one of its windows is open
- Lock: now applied as soon as the inactivity delay has passed, not only when coming back to Ruche; also covers the settings, edit sheets and service windows
- Gmail: older unread mails are no longer announced as new; the count is no longer read from the subject of an open mail; no leftover count after deleting or resetting a service
- Service windows are released when closed, no longer affect the unread count, and support downloads, file uploads, alerts and links opening a new window
- Service list: backup copy, and recovery if the file is damaged instead of starting empty
- Updates: also checked while Ruche stays open (only when it is in front); a release without a SHA-256 checksum is refused
- App Nap is prevented only when a hibernated Gmail or a periodic wake-up needs it

## 0.9.4

- Graceful hibernation: an inactive service now leaves its page like a browser does before being unloaded, so it can finish sending pending actions (e.g. a Gmail delete); hibernation is postponed if the page still has unsaved work. Fixes deleted Gmail mails coming back after switching services for a while
- Debug log (when enabled) now records hibernations, “Leave page?” prompts and web process crashes

## 0.9.3

- “Leave page?” confirmation (beforeunload) is now supported: reloading Gmail while it is still saving an action (delete, archive…) asks first, instead of silently losing it — deleted mails no longer come back after a quick reload

## 0.9.2

- Gmail: new-mail notifications and unread count now work while the service is hibernated. The inbox feed request was rejected by Google (cookie mismatch) and read as an empty inbox; cookies are now handled by the system, and a non-feed answer no longer resets the count to 0

## 0.9.1

- No more double notification sounds: services in the background no longer play their own sound (it is played muted), Ruche plays its notification sound once. The displayed service keeps its own sounds
- Fixed crackling on the Mac's speakers while Ruche was running: background pages (and Messenger's hidden frame) kept a WebAudio stream open; it is now suspended, except during a call. Videos and GIFs are not affected

## 0.9.0

- Choose the notification sound (Settings › Notifications), with a per-service override; macOS sounds and your own sounds in ~/Library/Sounds

## 0.8.15

- Drag and drop files, images, links and text from the Finder into any service (WhatsApp, Messenger, Discord, Gmail…)
- WhatsApp / Messenger: scrollbars follow the dark theme
- build.sh: reliable universal build with recent Swift tools

## 0.8.0

- Built-in updater: checks GitHub Releases (automatically once a day, or Ruche › Check for Updates…), shows what's new, then downloads, verifies (SHA-256 + app identifier), replaces and relaunches Ruche — administrator password only if needed. Stable or beta channel, “Skip this version”
- New “About” settings tab: version, updates, credits, links and Ko-fi

## 0.7.1

- “Add service” grid: services grouped by category (Messaging, Social, Mail, Productivity, Other) with a search field
- Recipes: new optional `category` field
- Shared Facebook links (and other non-login Facebook / Discord pages) now open in the default browser instead of a Ruche window

## 0.7.0

First public release.

- Web services in a sidebar, rendered with WebKit (no Chromium), each with its own isolated storage — several accounts of the same service side by side
- Automatic hibernation of inactive services, “Always on” per service, optional periodic wake-up per service
- Gmail unread count and new-mail notifications while hibernated (inbox Atom feed, no page loaded)
- Native notifications (click opens the conversation), service icon attached, per-service notifications and sound, Do Not Disturb (timed), silent mode
- Unread badges in the sidebar, Dock and optional menu bar icon
- Recipes: per-service unread counters (WhatsApp, Infomaniak Mail…) and shareable custom recipes
- Touch ID lock (on Mac lock, after inactivity, or instantly), message previews hidden while locked
- Per-service zoom, custom icon, colour tag, drag-and-drop reordering, resizable sidebar
- External links open in the default browser (setting: or in a Ruche window); login pages stay in-app
- Reset a service's session (keeps its settings); no Keychain prompt (Ruche provides WebKit's WebCrypto key)
- Tabbed settings with a Services list/detail editor, launch at login, start hidden, configuration export/import (sessions are never exported)
