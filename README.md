# cour

Cour - a personal anime client. Release feed for the PC app auto-updater.

# Cour for iOS

The iOS client for Cour, built for Adrian's iPhone 13 (iOS 26.1) and
delivered through **SideStore** — no App Store, no paid Apple Developer
account, no jailbreak. Scope and milestone history live in
[SCOPE.md](SCOPE.md); this is M1.

M1 is a faithful Swift port of the Android client's core:

- **Home** — AniList Trending grid plus Miruro search, with the house
  franchise consolidation (colon-prefix groups, season-marker cuts,
  prefix/stem/containment merges) ported from `Franchise.java`.
- **Show page** — banner/poster, AniList synopsis and metadata line,
  franchise entry chips, Sub/Dub mode picker, provider episode list.
- **Player** — the Miruro resolver ported from `Resolver.java` (same
  endpoints, headers and referers), AVPlayer for HLS, and the cue-count
  subtitle scoring from `PlayerActivity`: the candidate list is the
  episode-level union across providers; Dub prefers the SDH track
  (≥ 40 cues, ≥ 25% of cue texts containing `[`), Sub prefers non-SDH.
  Subtitles render as white text with a black outline and **no
  background box**, as on every Cour client.
- **Store** — one local `store.json` with the exact schema the PC and
  Android clients use (`Settings`, `Positions` keyed `"<title>\t<ep>"`
  → ms, `History` newest-first, `Library`), so a later sync milestone
  can pick the file up unchanged.
- **Library & Continue Watching** — shelves added from the show page;
  Continue rows come from History + saved resume positions.
- **Settings** — a stub in M1 (no TMDB key, no sync; see SCOPE.md for
  the M2/M3 roadmap).

## How CI builds it

There is no Mac in the house, so the IPA is built on GitHub Actions
(`.github/workflows/build-ipa.yml`, `macos-14` runner):

1. `brew install xcodegen`
2. `xcodegen generate` — the Xcode project is generated from
   `project.yml` (bundle id `com.okwurt.courios`, deployment target
   iOS 17, signing fully disabled).
3. `xcodebuild build` with `CODE_SIGNING_ALLOWED=NO` produces an
   unsigned `Cour.app`.
4. The app is zipped into `Payload/` as **Cour-unsigned.ipa** and
   uploaded as the `Cour-unsigned-ipa` workflow artifact.

The workflow runs on `workflow_dispatch` and on `ios-v*` tags. It
expects this project at the root of the checkout. The release pattern
mirrors Android: tag `ios-v<x>`, prerelease, on `okwurt/cour`.

> First compile proof is the first CI run — the sources are written to
> compile clean, but they have not been through `xcodebuild` yet.

## How Adrian installs it

SideStore signs the unsigned IPA at install time with Adrian's own
free Apple ID, so nothing here needs a certificate.

1. **One-time SideStore install (iloader, ~10 minutes, Windows PC):**
   cable the iPhone to the PC, run iloader, sign in with an Apple ID
   (a secondary/burner ID is the community recommendation), install
   SideStore, and let iloader place the pairing file. On the phone:
   passcode on, Wi-Fi on, Developer Mode on (Settings → Privacy &
   Security → Developer Mode, iOS 16+), and install the free
   **LocalDevVPN** app from the App Store.
2. **Add Cour:** open SideStore on the phone, add `Cour-unsigned.ipa`
   (from the CI artifact or the GitHub release). SideStore signs and
   installs it.
3. **Refresh:** free Apple ID signatures last 7 days. With LocalDevVPN
   connected and the phone on Wi-Fi, SideStore re-signs its apps in the
   background before they expire — no computer, no cable, nothing for
   Adrian to remember. The free account holds 3 sideloaded apps per
   device and SideStore itself takes one slot; Cour takes one of the
   remaining two.
