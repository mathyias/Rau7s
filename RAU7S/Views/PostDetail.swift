import SwiftUI

struct PostDetail: View {
    @EnvironmentObject private var store: SocialStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var draft = ""
    @State private var sending = false
    @State private var replyTarget: Comment?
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
                            ScrollView { PostContent(post: post, detail: true).padding(.bottom) }
                                .frame(width: min(proxy.size.width / 2, 540))
                            Divider()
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
        .background(NightBackdrop())
        .navigationTitle(jumpToComments ? "Komentarze" : "Post")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
    }

    private func conversation(_ post: Post, wide: Bool) -> some View {
        ScrollViewReader { reader in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    if !wide { summary(post) }
                    VStack(alignment: .leading, spacing: 20) {
                        HStack {
                            Text("Komentarze").font(.headline)
                            Text(post.comments.count, format: .number)
                                .font(.subheadline.monospacedDigit()).foregroundStyle(.secondary)
                        }
                        .accessibilityElement(children: .combine)
                        .accessibilityAddTraits(.isHeader)
                        .id("thread")
                        if post.comments.isEmpty {
                            ContentUnavailableView("Jeszcze cicho", systemImage: "bubble.left",
                                description: Text("Napisz pierwszy komentarz."))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 24)
                        }
                        ForEach(post.topLevelComments) { item in
                            VStack(alignment: .leading, spacing: 14) {
                                comment(item, on: post)
                                ForEach(post.replies(to: item)) { reply in
                                    comment(reply, on: post, root: item).padding(.leading, 44).id(reply.id)
                                }
                            }
                            .id(item.id)
                        }
                    }
                    .padding(16)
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

    /// A small header: the conversation is the point, the picture is only a reminder of what it is about.
    private func summary(_ post: Post) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Photo(url: store.preview(post), maxSide: 240)
                .frame(width: 56, height: 70)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(store.handle(post.author)).font(.subheadline.weight(.semibold))
                if !post.caption.isEmpty {
                    Text(post.caption).font(.subheadline).lineLimit(3)
                        .foregroundStyle(Color.textSecondary)
                }
                HStack(spacing: 14) {
                    Label("\(post.likeCount)", systemImage: "heart")
                    Label("\(post.comments.count)", systemImage: "bubble.left")
                }
                .font(.caption.monospacedDigit())
                .foregroundStyle(Color.textSecondary)
            }
            Spacer(minLength: 0)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.surface.opacity(0.6))
        .overlay(alignment: .bottom) { Divider() }
        .accessibilityElement(children: .combine)
    }

    private func comment(_ item: Comment, on post: Post, root: Comment? = nil) -> some View {
        HStack(alignment: .top, spacing: 12) {
            NavigationLink(value: Route.profile(item.author)) {
                Avatar(person: item.author, size: root == nil ? 36 : 28)
            }
            .accessibilityLabel("Profil \(store.name(item.author))")
            VStack(alignment: .leading, spacing: 4) {
                (Text(store.handle(item.author)).fontWeight(.semibold) + Text("  ") + Text(item.text))
                    .font(.subheadline)
                    .textSelection(.enabled)
                HStack(spacing: 16) {
                    if let created = item.created {
                        Text(created, style: .relative)
                    }
                    Button {
                        replyTarget = root ?? item
                        writing = true
                    } label: {
                        Text("Odpowiedz").fontWeight(.semibold)
                            .frame(minHeight: 32, alignment: .leading)
                    }
                    .accessibilityLabel("Odpowiedz użytkownikowi \(store.handle(item.author))")
                }
                .font(.caption)
                .foregroundStyle(Color.textSecondary)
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
            composerRow
        }
        .background(.regularMaterial)
        .overlay(alignment: .top) { Divider() }
    }

    private var composerRow: some View {
        HStack(alignment: .center, spacing: 10) {
            Avatar(person: store.viewer, size: 34)
            HStack(alignment: .center, spacing: 8) {
                TextField(replyTarget == nil ? "Dodaj komentarz…" : "Napisz odpowiedź…", text: $draft, axis: .vertical)
                    .lineLimit(1...4).focused($writing)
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
                    Group {
                        if sending { ProgressView() }
                        else { Text("Opublikuj").font(.subheadline.weight(.semibold)) }
                    }
                    .frame(minWidth: 44, minHeight: 44)
                }
                .foregroundStyle(Color.brand)
                .disabled(sending || draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                .accessibilityLabel("Wyślij komentarz")
            }
            .padding(.leading, 14).padding(.trailing, 4)
            .background(Color.surface, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay { RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(Color.hairline) }
        }
        .padding(.horizontal, 14).padding(.vertical, 8)
    }
}
