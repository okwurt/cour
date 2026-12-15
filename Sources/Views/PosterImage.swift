import SwiftUI

/// Poster art with a plain placeholder while it loads (or when a show has
/// no art at all). AniList CDN URLs come straight from the resolver/meta.
struct PosterImage: View {
    let urlString: String?
    var aspect: CGFloat = 2.0 / 3.0

    var body: some View {
        Group {
            if let urlString, !urlString.isEmpty, let url = URL(string: urlString) {
                AsyncImage(url: url) { phase in
                    switch phase {
                    case .success(let image):
                        image.resizable().scaledToFill()
                    case .failure:
                        placeholder
                    case .empty:
                        placeholder.overlay(ProgressView().tint(.white))
                    @unknown default:
                        placeholder
                    }
                }
            } else {
                placeholder
            }
        }
        .aspectRatio(aspect, contentMode: .fit)
        .clipped()
    }

    private var placeholder: some View {
        Rectangle().fill(Color(white: 0.15))
            .overlay(Image(systemName: "film").foregroundStyle(.secondary))
    }
}
