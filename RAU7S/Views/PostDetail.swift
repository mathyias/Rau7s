import SwiftUI

struct PostDetail: View {
    @EnvironmentObject private var store: SocialStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var draft = ""
    @State private var sending = false
    @State private var replyTarget: Comment?
    @State private var tint: Color?
    @FocusState private var writing: Bool
    let id: String
    let jumpToComments: Bool

    var body: some View {
        Group {
            if let post = store.library.post(id) {
                GeometryReader { proxy in
                    let wide = proxy.size.width >= 680 && !typeSize.isAccessibilitySize
                    HStack(spacing: 0) {
                        if wide {
                            // The picture is 4:5, so the pane is as wide as the screen's height lets it be:
                            // byline, picture, action row and caption then fit without cutting the actions off.
                            let paneWidth = min(proxy.size.width / 2, 540, max(300, (proxy.size.height - 200) * 0.8))
                            ScrollView { PostContent(post: post, detail: true).padding(.bottom) }
                                .frame(width: paneWidth)
                            Rectangle().fill(Color.hairline).frame(width: 1)
                        }
                        conversation(post, wide: wide)
                            .frame(maxWidth: 540)
                    }
                    .frame(maxWidth: .infinity)
                }
            } else {
                Color.clear.onAppear { dismiss() }
            }
        }
        .background(NightBackdrop(tint: tint))
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
    }

    private func conversation(_ post: Post, wide: Bool) -> some View {
        ScrollViewReader { reader in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    if !wide { summary(post) }
                    VStack(alignment: .leading, spacing: 22) {
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Text("Komentarze").font(.title3.weight(.bold))
                            Text(post.comments.count, format: .number)
                                .font(.subheadline.weight(.medium).monospacedDigit())
                                .foregroundStyle(Color.textSecondary)
                        }
                        .accessibilityElement(children: .combine)
                        .accessibilityAddTraits(.isHeader)
                        .id("thread")
                        if post.comments.isEmpty {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("Jeszcze nikt nie skomentował").font(.subheadline.weight(.semibold))
                                Text("Napisz pierwszy komentarz. Oznacz znajomego przez @.")
                                    .font(.subheadline).foregroundStyle(Color.textSecondary)
                            }
                            .padding(.vertical, 6)
                        }
                        ForEach(post.topLevelComments) { item in
                            VStack(alignment: .leading, spacing: 16) {
                                comment(item, on: post)
                                let replies = post.replies(to: item)
                                if !replies.isEmpty {
                                    // A thin line down the left joins the answers to the comment above them.
                                    HStack(alignment: .top, spacing: 0) {
                                        Rectangle().fill(Color.hairline).frame(width: 2)
                                            .clipShape(Capsule())
                                            .padding(.leading, 17).padding(.trailing, 17)
                                        VStack(alignment: .leading, spacing: 16) {
                                            ForEach(replies) { reply in
                                                comment(reply, on: post, root: item).id(reply.id)
                                            }
                                        }
                                    }
                                }
                            }
                            .id(item.id)
                        }
                    }
                    .padding(.horizontal, 16).padding(.vertical, 20)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .safeAreaInset(edge: .bottom, spacing: 0) { composer }
            .onAppear {
                if jumpToComments && !wide { reader.scrollTo("thread", anchor: .top) }
            }
            .onChange(of: post.comments.count) { old, new in
                if new > old, let last = post.comments.last {
                    withAnimation { reader.scrollTo(last.id, anchor: .bottom) }
                }
            }
        }
    }

    /// The post in one line: the conversation is the point, the picture only reminds what it is about.
    private func summary(_ post: Post) -> some View {
        HStack(alignment: .center, spacing: 14) {
            Photo(url: store.preview(post), maxSide: 240, onReady: { _, bitmap in
                if let wash = Tint.wash(from: bitmap) { tint = wash }
            })
            .frame(width: 52, height: 65)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay { RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.ink.opacity(0.14)) }
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(store.handle(post.author)).font(.subheadline.weight(.semibold))
                if !post.caption.isEmpty {
                    MentionText(post.caption).font(.subheadline).lineLimit(2)
                        .foregroundStyle(Color.textSecondary)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16).padding(.top, 6).padding(.bottom, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(alignment: .bottom) { Rectangle().fill(Color.hairline).frame(height: 1) }
        .accessibilityElement(children: .combine)
    }

    private func comment(_ item: Comment, on post: Post, root: Comment? = nil) -> some View {
        HStack(alignment: .top, spacing: 12) {
            NavigationLink(value: Route.profile(item.author)) {
                Avatar(person: item.author, size: root == nil ? 36 : 32)
            }
            .accessibilityLabel("Profil \(store.name(item.author))")
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 8) {
                    Text(store.handle(item.author)).font(.subheadline.weight(.semibold))
                    if let created = item.created {
                        Text(created, style: .relative)
                            .font(.caption).foregroundStyle(Color.textSecondary)
                    }
                }
                MentionText(item.text)
                    .font(.subheadline)
                    .foregroundStyle(Color.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
                Button {
                    replyTarget = root ?? item
                    writing = true
                } label: {
                    Text("Odpowiedz").font(.caption.weight(.semibold))
                        .foregroundStyle(Color.textSecondary)
                        .frame(minHeight: 32, alignment: .leading)
                }
                .accessibilityLabel("Odpowiedz użytkownikowi \(store.handle(item.author))")
            }
            Spacer(minLength: 0)
            if item.author == store.viewer || post.author == store.viewer {
                Menu {
                    Button(role: .destructive) {
                        store.removeComment(item.id, on: post.id)
                    } label: {
                        Label("Usuń komentarz", systemImage: "trash")
                    }
                } label: {
                    Image(systemName: "ellipsis").foregroundStyle(.secondary)
                        .frame(width: 40, height: 36)
                }
                .accessibilityLabel("Opcje komentarza")
            }
        }
        .buttonStyle(.plain)
    }

    private var composer: some View {
        VStack(spacing: 0) {
            if let target = replyTarget {
                HStack {
                    Text("Odpowiadasz \(store.handle(target.author))")
                        .font(.footnote).foregroundStyle(.secondary).lineLimit(1)
                    Spacer()
                    Button { replyTarget = nil } label: {
                        Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                            .frame(width: 44, height: 32)
                    }
                    .accessibilityLabel("Anuluj odpowiedź")
                }
                .padding(.leading, 18).padding(.trailing, 6).padding(.top, 6)
            }
            MentionSuggestions(text: $draft).padding(.top, 8)
            composerRow
        }
        .background(.ultraThinMaterial, ignoresSafeAreaEdges: .bottom)
        .overlay(alignment: .top) { Rectangle().fill(Color.hairline).frame(height: 1) }
    }

    private var composerRow: some View {
        let empty = draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        return HStack(alignment: .center, spacing: 10) {
            Avatar(person: store.viewer, size: 34)
            HStack(alignment: .center, spacing: 6) {
                TextField(replyTarget == nil ? LocalizedStringKey("Dodaj komentarz…") : LocalizedStringKey("Napisz odpowiedź…"), text: $draft, axis: .vertical)
                    .lineLimit(1...4).focused($writing)
                    .padding(.vertical, 10)
                Button {
                    guard !sending else { return }
                    let text = draft
                    sending = true
                    Task {
                        defer { sending = false }
                        if await store.comment(text, on: id, parent: replyTarget?.id), draft == text {
                            draft = ""
                            replyTarget = nil
                            writing = false
                        }
                    }
                } label: {
                    ZStack {
                        Circle().fill(empty ? Color.ink.opacity(0.10) : Color.brand)
                        if sending { ProgressView().tint(.white) }
                        else { Image(systemName: "arrow.up").font(.subheadline.weight(.bold)).foregroundStyle(.white) }
                    }
                    .frame(width: 32, height: 32)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
                }
                .disabled(sending || empty)
                .animation(.easeOut(duration: 0.15), value: empty)
                .accessibilityLabel("Wyślij komentarz")
            }
            .padding(.leading, 16).padding(.trailing, 2)
            .background(Color.surface, in: Capsule())
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
    }
}
