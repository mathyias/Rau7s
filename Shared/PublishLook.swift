import SwiftUI

/// How something being published looks outside the app: in the Dynamic Island and on the lock screen.
enum PublishLook {
    static let accent = Color(red: 0.95, green: 0.27, blue: 0.08)

    static func title(_ item: PublishAttributes, _ state: PublishAttributes.ContentState) -> String {
        switch state.phase {
        case .uploading: item.drop ? String(localized: "Wrzucam Dropa") : String(localized: "Publikuję post")
        case .done: item.drop ? String(localized: "Drop wrzucony") : String(localized: "Post opublikowany")
        case .failed: item.drop ? String(localized: "Drop nie poszedł") : String(localized: "Post nie poszedł")
        }
    }

    static func line(_ item: PublishAttributes, _ state: PublishAttributes.ContentState) -> String {
        switch state.phase {
        case .uploading: item.drop ? String(localized: "Będzie widoczny przez 24 godziny") : String(localized: "Możesz dalej korzystać z telefonu")
        case .done: item.drop ? String(localized: "Zniknie za 24 godziny") : String(localized: "Jest już w Trendy")
        case .failed: String(localized: "Otwórz Trendy i spróbuj ponownie")
        }
    }
}

/// The picture of what goes out, in the shape it has in the app: a Drop is round with a ring that fills, a post is a card.
struct PublishPicture: View {
    let item: PublishAttributes
    let state: PublishAttributes.ContentState
    let size: CGFloat

    var body: some View {
        let line = max(2, size * 0.065)
        if item.drop {
            picture.frame(width: size - line * 4, height: size - line * 4).clipShape(Circle())
                .frame(width: size, height: size)
                .overlay {
                    Circle().inset(by: line / 2).stroke(.white.opacity(0.22), lineWidth: line)
                    Circle().inset(by: line / 2).trim(from: 0, to: state.phase == .uploading ? max(0.03, state.progress) : 1)
                        .stroke(state.phase == .failed ? Color.white.opacity(0.4) : PublishLook.accent, style: StrokeStyle(lineWidth: line, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                }
        } else {
            picture.frame(width: size * 0.8, height: size)
                .clipShape(RoundedRectangle(cornerRadius: size * 0.22, style: .continuous))
        }
    }

    @ViewBuilder private var picture: some View {
        if let data = item.picture, let image = UIImage(data: data) {
            Image(uiImage: image).resizable().scaledToFill()
        } else {
            PublishLook.accent.overlay {
                Image(systemName: "photo.fill").font(.system(size: size * 0.32, weight: .semibold)).foregroundStyle(.white)
            }
        }
    }
}

/// How far it is, or how it ended.
struct PublishMark: View {
    let state: PublishAttributes.ContentState
    let size: CGFloat

    var body: some View {
        switch state.phase {
        case .uploading:
            Text(state.progress, format: .percent.precision(.fractionLength(0)))
                .font(.system(size: size, weight: .semibold).monospacedDigit()).foregroundStyle(.white)
                .lineLimit(1).fixedSize()
        case .done: Image(systemName: "checkmark").font(.system(size: size, weight: .semibold)).foregroundStyle(PublishLook.accent)
        case .failed: Image(systemName: "exclamationmark").font(.system(size: size, weight: .semibold)).foregroundStyle(PublishLook.accent)
        }
    }
}

struct PublishWords: View {
    let item: PublishAttributes
    let state: PublishAttributes.ContentState

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(PublishLook.title(item, state)).font(.system(size: 17, weight: .semibold)).fontWidth(.expanded).foregroundStyle(.white)
            Text(PublishLook.line(item, state)).font(.system(size: 13, weight: .medium)).foregroundStyle(.white.opacity(0.62))
        }
        .lineLimit(1).minimumScaleFactor(0.75)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct PublishBar: View {
    let state: PublishAttributes.ContentState

    var body: some View {
        Capsule().fill(.white.opacity(0.16)).frame(height: 5)
            .overlay(alignment: .leading) {
                GeometryReader { proxy in
                    Capsule().fill(state.phase == .failed ? Color.white.opacity(0.4) : PublishLook.accent)
                        .frame(width: max(5, proxy.size.width * (state.phase == .done ? 1 : state.progress)))
                }
            }
    }
}

/// The whole of it, as on the lock screen.
struct PublishBanner: View {
    let item: PublishAttributes
    let state: PublishAttributes.ContentState

    var body: some View {
        HStack(spacing: 14) {
            PublishPicture(item: item, state: state, size: 56)
            VStack(alignment: .leading, spacing: 9) {
                HStack(spacing: 10) {
                    PublishWords(item: item, state: state)
                    PublishMark(state: state, size: 18)
                }
                // The ring round a Drop says it already.
                if !item.drop, state.phase == .uploading { PublishBar(state: state) }
            }
        }
        .padding(16)
    }
}
