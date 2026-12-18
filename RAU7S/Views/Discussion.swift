import SwiftUI

/// The comments of one post with their composer. It is the page of the discussion on a phone, and the panel to the
/// right of the photo on the unfolded Duo, where the conversation is read next to the picture without leaving it.
struct DiscussionPanel<Top: View>: View {
    @EnvironmentObject private var store: SocialStore
    @State private var draft = ""
    @State private var sending = false
    @State private var replyTarget: Comment?
    @FocusState private var writing: Bool
    let post: Post
    let jumpToComments: Bool
    /// Changing this value puts the cursor in the comment field (the speech bubble on the photo does it).
    let focusTick: Int
    private let top: () -> Top

    init(post: Post, jumpToComments: Bool = false, focusTick: Int = 0, @ViewBuilder top: @escaping () -> Top) {
        self.post = post
        self.jumpToComments = jumpToComments
        self.focusTick = focusTick
        self.top = top
    }

    var body: some View {
        conversation
            .onChange(of: focusTick) { _, _ in writing = true }
    }

    private var conversation: some View {
        ScrollViewReader { reader in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    top()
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
                if jumpToComments { reader.scrollTo("thread", anchor: .top) }
            }
            .onChange(of: post.comments.count) { old, new in
                if new > old, let last = post.comments.last {
                    withAnimation { reader.scrollTo(last.id, anchor: .bottom) }
                }
            }
        }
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
                        if await store.comment(text, on: post.id, parent: replyTarget?.id), draft == text {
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
