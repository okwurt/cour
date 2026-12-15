import SwiftUI

struct PlayerView: View {
    let route: PlayerRoute
    @EnvironmentObject private var store: Store
    @StateObject private var ctl: PlayerController

    init(route: PlayerRoute) {
        self.route = route
        _ctl = StateObject(wrappedValue: PlayerController(route: route))
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            VideoSurface(player: ctl.player)
                .ignoresSafeArea()

            // Subtitle line rides above the video, clear of the control bar.
            VStack {
                Spacer()
                SubtitleText(text: ctl.cueText)
                    .padding(.horizontal, 24)
                    .padding(.bottom, 108)
            }
            .ignoresSafeArea()

            if ctl.loading {
                ProgressView().tint(.white).scaleEffect(1.4)
            }

            VStack {
                Spacer()
                controls
            }
        }
        .navigationTitle("\(route.title) — Ep \(ctl.currentEp)")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarColorScheme(.dark, for: .navigationBar)
        .onAppear {
            ctl.attach(store: store)
            ctl.start()
        }
        .onDisappear {
            ctl.teardown()
        }
    }

    private var controls: some View {
        VStack(spacing: 8) {
            if !ctl.status.isEmpty {
                Text(ctl.status)
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.85))
                    .lineLimit(1)
            }
            HStack(spacing: 6) {
                Text(timeLabel(ctl.timeMs))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.white)
                Slider(
                    value: Binding(
                        get: { Double(ctl.timeMs) },
                        set: { ctl.scrub(toMs: Int($0)) }
                    ),
                    in: 0...Double(max(ctl.durationMs, 1))
                )
                .tint(.white)
                Text(timeLabel(ctl.durationMs))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.white)
            }
            HStack(spacing: 22) {
                Button {
                    ctl.prevEpisode()
                } label: {
                    Image(systemName: "backward.end.fill")
                }
                .disabled(!ctl.hasPrev)

                Button {
                    ctl.togglePlay()
                } label: {
                    Image(systemName: ctl.isPlaying ? "pause.fill" : "play.fill")
                        .font(.title2)
                }

                Button {
                    ctl.nextEpisode()
                } label: {
                    Image(systemName: "forward.end.fill")
                }
                .disabled(!ctl.hasNext)

                Spacer()

                Text(ctl.mode == "dub" ? "Dub" : "Sub")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.white.opacity(0.85))

                Menu {
                    ForEach(Array(ctl.rows.enumerated()), id: \.offset) { idx, row in
                        Button {
                            ctl.switchSource(idx)
                        } label: {
                            if idx == ctl.rowIndex {
                                Label("\(row.server) — \(row.meta)", systemImage: "checkmark")
                            } else {
                                Text("\(row.server) — \(row.meta)")
                            }
                        }
                    }
                } label: {
                    Label("Source", systemImage: "server.rack")
                        .font(.caption.weight(.semibold))
                }
                .disabled(ctl.rows.isEmpty)
            }
            .foregroundStyle(.white)
        }
        .padding(.horizontal, 16)
        .padding(.top, 10)
        .padding(.bottom, 22)
        .background(
            LinearGradient(colors: [.clear, .black.opacity(0.75)],
                           startPoint: .top, endPoint: .bottom)
        )
    }

    private func timeLabel(_ ms: Int) -> String {
        let total = max(ms, 0) / 1000
        let h = total / 3600
        let m = (total % 3600) / 60
        let s = total % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%d:%02d", m, s)
    }
}
