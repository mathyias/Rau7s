import SwiftUI

/// The comments of one post with their composer. It is the page of the discussion on a phone, and the panel to the
/// right of the photo on the unfolded Duo, where the conversation is read next to the picture without leaving it.
struct DiscussionPanel<Top: View>: View {
    @EnvironmentObject private var store: SocialStore
    @State private var draft = ""
    @State private var sending = false
    /// Set while a comment written here is on its way, so that the list goes to it when it shows.
    @State private var justSent = false
    @State private var replyTarget: Comment?
    @AppStorage("commentOrder") private var orderRaw = CommentOrder.newest.rawValue
    @State private var writing = false
    @State private var picking = false
    @Environment(\.colorScheme) private var scheme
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
            .onChange(of: focusTick) { _, _ in writing = !post.closed }
    }

    private var conversation: some View {
        ScrollViewReader { reader in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    top()
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text("Komentarze").font(.headline)
                        Text(post.commentsCount, format: .number)
                            .font(.subheadline.monospacedDigit()).foregroundStyle(Color.textSecondary)
                        Spacer(minLength: 0)
                        if post.commentsCount > 1 { CommentOrderChips(raw: $orderRaw) }
                    }
                    .padding(.horizontal, 16).padding(.top, 14).padding(.bottom, 10)
                    .id("thread")
                    // Until the thread has come, the comments the card already showed stand in for it.
                    let roots = post.commentsLoaded ? post.topLevelComments : post.previewSource
                    if roots.isEmpty && post.commentsCount == 0 && !post.closed {
                        VStack(spacing: 8) {
                            Image(systemName: "bubble.left.and.bubble.right")
                                .font(.system(size: 30, weight: .light)).foregroundStyle(Color.textSecondary)
                            Text("Jeszcze nikt nie skomentował").font(.subheadline.weight(.semibold))
                            Text("Napisz pierwszy komentarz. Oznacz znajomego przez @.")
                                .font(.footnote).foregroundStyle(Color.textSecondary)
                                .multilineTextAlignment(.center)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.horizontal, 24).padding(.vertical, 36)
                    }
                    ForEach((CommentOrder(rawValue: orderRaw) ?? .newest).sorted(roots)) { item in
                        VStack(alignment: .leading, spacing: 0) {
                            comment(item, on: post)
                            ForEach(post.replies(to: item)) { reply in
                                comment(reply, on: post, root: item).id(reply.id)
                                    .padding(.leading, 44)
                            }
                        }
                        .id(item.id)
                        .overlay(alignment: .bottom) {
                            Rectangle().fill(Color.hairline).frame(height: 0.5).padding(.leading, 62).padding(.trailing, 16)
                        }
                    }
                    if post.moreComments { LoadsMore { await store.olderComments(post.id) } }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollDismissesKeyboard(.interactively)
            .softFooter {
                if post.closed {
                    Label("Komentarze są wyłączone", systemImage: "lock.fill")
                        .font(.footnote.weight(.semibold)).foregroundStyle(Color.textSecondary)
                        .frame(maxWidth: .infinity, minHeight: 52)
                } else { composer }
            }
            .onAppear {
                if jumpToComments { reader.scrollTo("thread", anchor: .top) }
            }
            .onChange(of: post.comments.count) { old, new in
                // Only to a comment just written here. The thread arriving, or somebody else writing, moves nothing.
                guard new > old, justSent, let mine = post.comments.last(where: { $0.author == store.viewer }) else { return }
                justSent = false
                withAnimation { reader.scrollTo(mine.id, anchor: .center) }
            }
        }
    }

    /// A row like the ones of the system apps: picture, name and age on one line, the text under it, a quiet "reply".
    private func comment(_ item: Comment, on post: Post, root: Comment? = nil) -> some View {
        HStack(alignment: .top, spacing: 12) {
            NavigationLink(value: Route.profile(item.author)) {
                Avatar(person: item.author, size: root == nil ? 34 : 28)
            }
            .accessibilityLabel("Profil \(store.name(item.author))")
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    PersonText(person: item.author).font(.subheadline.weight(.semibold)).lineLimit(1)
                    if let created = item.created {
                        AgeText(date: created, short: true)
                            .font(.footnote).foregroundStyle(Color.textSecondary).lineLimit(1)
                    }
                }
                if let gif = item.gif {
                    SentGif(gif: gif, widest: 180).padding(.vertical, 4)
                } else {
                    MentionText(item.text)
                        .font(.subheadline)
                        .foregroundStyle(Color.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                        .textSelection(.enabled)
                }
                HStack(spacing: 10) {
                    if !post.closed {
                        Button {
                            replyTarget = root ?? item
                            writing = true
                        } label: {
                            Text("Odpowiedz").font(.footnote.weight(.semibold))
                                .foregroundStyle(Color.textSecondary)
                                .frame(minHeight: 30, alignment: .leading)
                        }
                        .accessibilityLabel("Odpowiedz użytkownikowi \(store.nick(item.author))")
                    }
                    // Beside the reply, not beside the heart: the name and the text get the width of the row.
                    if item.author == store.viewer || post.author == store.viewer {
                        ChoiceMenu {
                            Choice("Usuń komentarz", "trash", .destructive) { store.removeComment(item.id, on: post.id) }
                        } label: {
                            Image(systemName: "ellipsis").font(.footnote).foregroundStyle(Color.textSecondary)
                                .frame(width: 40, height: 30).contentShape(Rectangle())
                        }
                        .accessibilityLabel("Opcje komentarza")
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            CommentLikeButton(comment: item, postID: post.id)
        }
        .padding(.horizontal, 16).padding(.vertical, 8)
        .buttonStyle(.plain)
    }

    private var composer: some View {
        VStack(spacing: 0) {
            if let target = replyTarget {
                HStack {
                    Text("Odpowiadasz \(store.nick(target.author))")
                        .font(.footnote).foregroundStyle(Color.textSecondary).lineLimit(1)
                    Spacer()
                    Button { replyTarget = nil } label: {
                        Image(systemName: "xmark.circle.fill").foregroundStyle(Color.textSecondary)
                            .frame(width: 44, height: 30)
                    }
                    .accessibilityLabel("Anuluj odpowiedź")
                }
                .padding(.leading, 18).padding(.trailing, 6).padding(.top, 4)
            }
            MentionSuggestions(text: $draft).padding(.top, 4)
            TagSuggestions(text: $draft)
            composerRow
        }
    }

    /// A field like the one of Messages: a rounded fill, the send arrow inside it on the right.
    private var composerRow: some View {
        let empty = draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        return HStack(alignment: .bottom, spacing: 8) {
            MentionButton(text: $draft).padding(.bottom, 1)
            TagButton(text: $draft).padding(.bottom, 1)
            HStack(alignment: .bottom, spacing: 4) {
                TagField(placeholder: replyTarget == nil ? LocalizedStringKey("Dodaj komentarz…") : LocalizedStringKey("Napisz odpowiedź…"),
                         text: $draft, focused: $writing, maxLines: 3)
                if Klipy.available, empty { GifButton { writing = false; picking = true }.padding(.bottom, -2) }
                Button {
                    guard !sending else { return }
                    let text = draft
                    sending = true
                    justSent = true
                    Task {
                        defer { sending = false; justSent = false }
                        if await store.comment(text, on: post.id, parent: replyTarget?.id), draft == text {
                            draft = ""
                            replyTarget = nil
                            writing = false
                        }
                    }
                } label: {
                    Group {
                        if sending { TrendyLoader() }
                        else {
                            Image(systemName: "arrow.up.circle.fill")
                                .font(.system(size: 28))
                                .foregroundStyle(empty ? Color.textSecondary.opacity(0.5) : Color.brand)
                        }
                    }
                    .frame(width: 34, height: 34)
                    .contentShape(Rectangle())
                }
                .disabled(sending || empty)
                .padding(.bottom, 1)
                .accessibilityLabel("Wyślij komentarz")
            }
            .padding(.leading, 14).padding(.trailing, 3)
            .liquidGlass(RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
        .sheet(isPresented: $picking) { GifPicker { send($0) }.optionSheet(scheme) }
    }

    private func send(_ gif: Gif) {
        guard !sending else { return }
        sending = true
        justSent = true
        Task {
            defer { sending = false; justSent = false }
            if await store.comment(Gif.word, gif: gif, on: post.id, parent: replyTarget?.id) { replyTarget = nil }
        }
    }
}

extension CommentOrder {
    var title: LocalizedStringKey {
        switch self {
        case .newest: return "Najnowsze"
        case .popular: return "Popularne"
        }
    }
}

/// The two words that choose how comments are ordered; the choice is remembered and the same everywhere.
struct CommentOrderChips: View {
    @Binding var raw: String

    var body: some View {
        HStack(spacing: 6) {
            ForEach(CommentOrder.allCases) { item in
                let on = raw == item.rawValue
                Button { raw = item.rawValue } label: {
                    Text(item.title).font(.caption.weight(.semibold))
                        .foregroundStyle(on ? Color.textPrimary : Color.textSecondary)
                        .padding(.horizontal, 8).frame(minHeight: 32)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
    }
}

/// The heart of a comment with the number of its likes.
struct CommentLikeButton: View {
    @EnvironmentObject private var store: SocialStore
    let comment: Comment
    let postID: String
    /// In the preview on a card: the number beside the heart, so that a row is no higher than its text.
    var compact = false

    var body: some View {
        let layout = compact ? AnyLayout(HStackLayout(spacing: 4)) : AnyLayout(VStackLayout(spacing: 0))
        let liked = comment.liked(by: store.viewer)
        Button { store.toggleCommentLike(comment, on: postID) } label: {
            layout {
                Image(systemName: liked ? "heart.fill" : "heart")
                    .font(.system(size: 14))
                    .foregroundStyle(liked ? Color.liked : Color.textSecondary)
                    .contentTransition(.symbolEffect(.replace))
                if !compact || comment.likeCount > 0 {
                    Text(comment.likeCount, format: .number.notation(.compactName))
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(Color.textSecondary)
                        .opacity(comment.likeCount > 0 ? 1 : 0)
                }
            }
            .frame(minWidth: 34, minHeight: compact ? 26 : 40)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(liked ? LocalizedStringKey("Cofnij polubienie") : LocalizedStringKey("Polub komentarz"))
        .accessibilityValue("\(comment.likeCount)")
    }
}
