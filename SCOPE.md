# Cour for iOS — SideStore client for Adrian's iPhone

Ordered by Jacob 2026-12-14. Target: Adrian's iPhone 13, iOS 26.1.
Delivery: unsigned .ipa built on GitHub Actions macOS runners (public repo
okwurt/cour), installed via SideStore (free Apple ID signing, self-refresh).
No paid developer account (Jacob declined, 2026-12-14). TrollStore is closed
on iOS 26.1.

## M1 scope
- SwiftUI app, bundle id com.okwurt.courios, name "Cour".
- Home: Trending (AniList) + Search, with the house consolidation rules
  ported from Franchise.java (colon-prefix groups, season markers, stem rule).
- Show page: poster/banner, synopsis, episode list (provider episodes).
- Player: Miruro resolver ported from Resolver.java; AVPlayer for HLS;
  subtitle overlay ported from Subs.java/PlayerActivity behavior —
  white text, black outline, NO background box, ever. Track choice rules:
  Dub prefers the SDH file, Sub prefers non-SDH (cue-count scoring).
- Store: store.json schema byte-compatible with the Android/PC clients
  (Settings, Positions "title<TAB>ep" -> ms, History newest first, Library).
  Local only in M1.
- Library: add/remove shelves; Continue Watching from History + Positions.
- Settings stub (no TMDB key, no sync in M1).

## Later milestones
- M2: cour-sync (GitHub device flow, state.json three-way merge, identical
  protocol to Sync.java), AniSkip read side.
- M3: episode cards (AniList/TMDB/MAL pipeline), Forge client.

## Build route
- XcodeGen project (project.yml); CI: brew xcodegen, generate, xcodebuild
  unsigned (CODE_SIGNING_ALLOWED=NO), zip Payload into Cour-unsigned.ipa.
- Release pattern mirrors Android: tag ios-v<x>, prerelease, on okwurt/cour.
- SideStore signs the unsigned IPA at install with Adrian's own Apple ID;
  iloader does the one-time SideStore install from a Windows PC.
