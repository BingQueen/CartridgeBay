import AppKit
import CartridgeBayCore
import SwiftUI

/// Asynchronously renders cover artwork via `CoverImageCache`, falling back to a crisp
/// OpenEmu-style cartridge/box placeholder card when no image file exists.
struct AsyncCoverImage: View {
    let url: URL?
    let title: String
    let systemName: String
    var cornerRadius: CGFloat = 10

    @State private var image: NSImage?

    var body: some View {
        Color.clear
            .overlay {
                if let image {
                    Image(nsImage: image)
                        .resizable()
                        .scaledToFill()
                        .blur(radius: 18)
                        .scaleEffect(1.15)
                        .overlay(Color.black.opacity(0.26))
                }
            }
            .overlay {
                if let image {
                    Image(nsImage: image)
                        .resizable()
                        .scaledToFit()
                } else {
                    PlaceholderCoverCard(title: title, systemName: systemName)
                }
            }
            .clipped()
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .task(id: url) {
            guard let url else {
                image = nil
                return
            }
            if let cached = CoverImageCache.shared.cachedImage(for: url) {
                image = cached
                return
            }
            image = await CoverImageCache.shared.loadImage(from: url)
        }
    }
}

private struct PlaceholderCoverCard: View {
    let title: String
    let systemName: String

    private var palette: (Color, Color) {
        let palettes: [(Color, Color)] = [
            (Color(red: 0.16, green: 0.24, blue: 0.45), Color(red: 0.08, green: 0.11, blue: 0.22)),
            (Color(red: 0.34, green: 0.17, blue: 0.42), Color(red: 0.13, green: 0.08, blue: 0.20)),
            (Color(red: 0.11, green: 0.34, blue: 0.33), Color(red: 0.06, green: 0.15, blue: 0.18)),
            (Color(red: 0.45, green: 0.22, blue: 0.18), Color(red: 0.18, green: 0.09, blue: 0.09)),
            (Color(red: 0.20, green: 0.30, blue: 0.19), Color(red: 0.09, green: 0.14, blue: 0.10)),
            (Color(red: 0.32, green: 0.26, blue: 0.13), Color(red: 0.14, green: 0.11, blue: 0.06))
        ]
        var hash = 0
        for scalar in systemName.lowercased().unicodeScalars {
            hash = (hash &* 31) &+ Int(scalar.value)
        }
        return palettes[abs(hash) % palettes.count]
    }

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            LinearGradient(
                colors: [palette.0, palette.1],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

            // Subtle top sheen
            LinearGradient(
                colors: [Color.white.opacity(0.14), Color.clear],
                startPoint: .top,
                endPoint: .center
            )

            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text(systemName.uppercased())
                        .font(.system(size: 10, weight: .bold, design: .rounded))
                        .tracking(0.8)
                        .foregroundStyle(.white.opacity(0.9))
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(.white.opacity(0.16), in: Capsule())
                    Spacer()
                }

                Spacer()

                Text(title)
                    .font(.system(size: 14, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white.opacity(0.95))
                    .lineLimit(3)
                    .multilineTextAlignment(.leading)
                    .shadow(color: .black.opacity(0.35), radius: 2, y: 1)
            }
            .padding(12)
        }
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(.white.opacity(0.12), lineWidth: 1)
        )
    }
}
