import SwiftUI
import Foundation
import UIKit

// MARK: - Linkable post text

/// Renders post text with tappable links (open in the in-app browser) and
/// tappable #hashtags (open the tag's posts), like cum.st captions. The text
/// uses a native selectable text view, so long-press highlight, drag handles
/// and the Copy / Look Up menu work like on a website.
struct LinkablePostText: View {
    let text: String
    var onOpenURL: (URL) -> Void = { _ in }
    var onTag: (String) -> Void = { _ in }
    @EnvironmentObject private var theme: AppTheme

    var body: some View {
        SelectablePostTextView(
            attributed: attributed,
            textColor: UIColor(theme.palette.textPrimary),
            linkColor: UIColor(theme.palette.accent),
            onOpen: { url in
                if url.scheme == "zerochill-tag" {
                    let components = URLComponents(url: url, resolvingAgainstBaseURL: false)
                    if let name = components?.queryItems?.first(where: { $0.name == "name" })?.value, !name.isEmpty {
                        onTag(name)
                    }
                    return
                }
                if url.scheme == "http" || url.scheme == "https" {
                    onOpenURL(url)
                }
            }
        )
        .fixedSize(horizontal: false, vertical: true)
    }

    private var uiFont: UIFont {
        let size = max(9, 15 * theme.textScale)
        if !theme.useSystemFont, let descriptor = UIFont.systemFont(ofSize: size).fontDescriptor.withDesign(.rounded) {
            return UIFont(descriptor: descriptor, size: size)
        }
        return UIFont.systemFont(ofSize: size)
    }

    private var attributed: NSAttributedString {
        let parsed = PostText.segments(from: text)
        let source = parsed.map(\.text).joined()
        let ns = source as NSString
        let full = NSRange(location: 0, length: ns.length)
        guard full.length > 0 else { return NSAttributedString(string: "") }
        var spans: [(range: NSRange, url: URL)] = []
        var offset = 0
        for segment in parsed {
            let length = (segment.text as NSString).length
            if let url = segment.url, length > 0 {
                spans.append((NSRange(location: offset, length: length), url))
            }
            offset += length
        }
        if let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) {
            for match in detector.matches(in: source, options: [], range: full) {
                guard let url = match.url, match.range.length > 0 else { continue }
                let scheme = url.scheme?.lowercased() ?? ""
                if scheme == "http" || scheme == "https",
                   !spans.contains(where: { NSIntersectionRange($0.range, match.range).length > 0 }) {
                    spans.append((match.range, url))
                }
            }
        }
        if let regex = try? NSRegularExpression(pattern: "(?<![\\p{L}\\p{N}_/])#([\\p{L}\\p{N}_]{2,48})") {
            for match in regex.matches(in: source, options: [], range: full) {
                let range = match.range
                if spans.contains(where: { NSIntersectionRange($0.range, range).length > 0 }) { continue }
                let tag = ns.substring(with: match.range(at: 1))
                var components = URLComponents()
                components.scheme = "zerochill-tag"
                components.host = "tag"
                components.queryItems = [URLQueryItem(name: "name", value: tag)]
                guard let url = components.url else { continue }
                spans.append((range, url))
            }
        }
        spans.sort { $0.range.location < $1.range.location }
        let output = NSMutableAttributedString(
            string: source,
            attributes: [
                .font: uiFont,
                .foregroundColor: UIColor(theme.palette.textPrimary)
            ]
        )
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = 2
        output.addAttribute(.paragraphStyle, value: paragraph, range: full)
        for span in spans {
            output.addAttributes([
                .link: span.url,
                .foregroundColor: UIColor(theme.palette.accent)
            ], range: span.range)
        }
        return output
    }
}

/// Non-editable, selectable UITextView used for post text. Text selection,
/// highlight handles and the system Copy / Look Up / Translate menu match Safari.
private struct SelectablePostTextView: UIViewRepresentable {
    let attributed: NSAttributedString
    let textColor: UIColor
    let linkColor: UIColor
    let onOpen: (URL) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onOpen: onOpen)
    }

    func makeUIView(context: Context) -> UITextView {
        let view = UITextView()
        view.isEditable = false
        view.isSelectable = true
        view.isScrollEnabled = false
        view.backgroundColor = .clear
        view.textContainerInset = .zero
        view.textContainer.lineFragmentPadding = 0
        view.dataDetectorTypes = []
        view.overrideUserInterfaceStyle = .dark
        view.delegate = context.coordinator
        view.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return view
    }

    func updateUIView(_ uiView: UITextView, context: Context) {
        context.coordinator.onOpen = onOpen
        if !uiView.attributedText.isEqual(to: attributed) {
            uiView.attributedText = attributed
        }
        uiView.textColor = textColor
        uiView.linkTextAttributes = [.foregroundColor: linkColor]
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: UITextView, context: Context) -> CGSize? {
        let width = proposal.width ?? 340
        guard width > 0, width.isFinite else { return nil }
        let size = uiView.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude))
        return CGSize(width: width, height: ceil(size.height))
    }

    final class Coordinator: NSObject, UITextViewDelegate {
        var onOpen: (URL) -> Void

        init(onOpen: @escaping (URL) -> Void) {
            self.onOpen = onOpen
        }

        func textView(_ textView: UITextView, shouldInteractWith URL: URL, in characterRange: NSRange, interaction: UITextItemInteraction) -> Bool {
            if interaction == .invokeDefaultAction {
                onOpen(URL)
                return false
            }
            return URL.scheme == "http" || URL.scheme == "https"
        }
    }
}

// MARK: - Numbered pagination

/// Numbered pager (`‹ 1 2 3 … 27 › »`) used under creator post pages.
struct PaginationBar: View {
    let currentPage: Int
    let totalPages: Int
    let onSelect: (Int) -> Void
    @EnvironmentObject private var theme: AppTheme

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                button(title: "‹", active: false, enabled: currentPage > 1, label: "Previous page") {
                    onSelect(currentPage - 1)
                }
                ForEach(pages, id: \.self) { value in
                    if value == 0 {
                        Text("…")
                            .font(theme.font(size: 13, weight: .bold))
                            .foregroundStyle(theme.palette.textMuted)
                            .frame(minWidth: 22)
                    } else {
                        button(title: String(value), active: value == currentPage, enabled: true, label: "Page \(value)") {
                            onSelect(value)
                        }
                    }
                }
                button(title: "›", active: false, enabled: currentPage < totalPages, label: "Next page") {
                    onSelect(currentPage + 1)
                }
                if totalPages > 1 {
                    button(title: "»", active: false, enabled: currentPage < totalPages, label: "Last page") {
                        onSelect(totalPages)
                    }
                }
            }
            .padding(.vertical, 2)
        }
        .frame(maxWidth: .infinity, alignment: .center)
    }

    private var pages: [Int] {
        guard totalPages > 1 else { return [1] }
        if totalPages <= 7 { return Array(1...totalPages) }
        var result: [Int] = [1]
        let start = max(2, currentPage - 1)
        let end = min(totalPages - 1, currentPage + 1)
        if start > 2 { result.append(0) }
        if start <= end {
            for value in start...end { result.append(value) }
        }
        if end < totalPages - 1 { result.append(0) }
        result.append(totalPages)
        return result
    }

    private func button(title: String, active: Bool, enabled: Bool, label: String, action: @escaping () -> Void) -> some View {
        Button {
            theme.tapFeedback()
            action()
        } label: {
            Text(title)
                .font(theme.font(size: 13, weight: active ? .bold : .semibold))
                .foregroundStyle(active ? theme.palette.onAccent : (enabled ? theme.palette.textPrimary : theme.palette.textMuted))
                .frame(minWidth: 36, minHeight: 36)
                .padding(.horizontal, 3)
                .background(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(active ? theme.palette.accent : (theme.glassEnabled ? Color.white.opacity(0.06) : theme.palette.raised))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(Color.white.opacity(active ? 0 : 0.08), lineWidth: 0.7)
                )
                .opacity(enabled ? 1 : 0.38)
                .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .accessibilityLabel(label)
        .accessibilityAddTraits(active ? [.isButton, .isSelected] : .isButton)
    }
}

// MARK: - Duration range slider

/// Two-thumb slider for video length. 0 = Any minimum, upper bound = Any maximum.
struct DurationRangeSlider: View {
    @Binding var lower: Double
    @Binding var upper: Double
    var bounds: ClosedRange<Double> = 0...7200
    var step: Double = 5
    @EnvironmentObject private var theme: AppTheme

    var body: some View {
        GeometryReader { proxy in
            let width = max(proxy.size.width, 1)
            let span = max(bounds.upperBound - bounds.lowerBound, 1)
            let lowX = CGFloat((lower - bounds.lowerBound) / span) * width
            let highX = CGFloat((upper - bounds.lowerBound) / span) * width
            let lowerOnTop = upper >= bounds.upperBound - step
            ZStack(alignment: .leading) {
                Capsule(style: .continuous)
                    .fill(theme.palette.raised)
                    .frame(height: 5)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                Capsule(style: .continuous)
                    .fill(theme.palette.accent)
                    .frame(width: max(0, highX - lowX), height: 5)
                    .offset(x: lowX)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                thumb
                    .position(x: lowX, y: proxy.size.height / 2)
                    .zIndex(lowerOnTop ? 2 : 1)
                    .gesture(
                        DragGesture(minimumDistance: 0, coordinateSpace: .named("durationSlider"))
                            .onChanged { value in
                                let raw = bounds.lowerBound + Double(max(0, min(width, value.location.x)) / width) * span
                                let snapped = (raw / step).rounded() * step
                                lower = min(max(bounds.lowerBound, snapped), max(bounds.lowerBound, upper - step))
                            }
                    )
                    .accessibilityLabel("Minimum video length")
                    .accessibilityValue(label(lower, isMinimum: true))
                thumb
                    .position(x: highX, y: proxy.size.height / 2)
                    .zIndex(lowerOnTop ? 1 : 2)
                    .gesture(
                        DragGesture(minimumDistance: 0, coordinateSpace: .named("durationSlider"))
                            .onChanged { value in
                                let raw = bounds.lowerBound + Double(max(0, min(width, value.location.x)) / width) * span
                                let snapped = (raw / step).rounded() * step
                                upper = max(min(bounds.upperBound, snapped), min(bounds.upperBound, lower + step))
                            }
                    )
                    .accessibilityLabel("Maximum video length")
                    .accessibilityValue(label(upper, isMinimum: false))
            }
            .coordinateSpace(name: "durationSlider")
        }
        .frame(height: 36)
    }

    private var thumb: some View {
        ZStack {
            Circle().fill(Color.white)
            Circle().strokeBorder(theme.palette.accent.opacity(0.65), lineWidth: 2)
            Circle().fill(theme.palette.accent).frame(width: 8, height: 8)
        }
        .frame(width: 22, height: 22)
        .frame(width: 44, height: 40)
        .contentShape(Rectangle())
    }

    private func label(_ value: Double, isMinimum: Bool) -> String {
        if isMinimum, value <= bounds.lowerBound + 0.5 { return "Any" }
        if !isMinimum, value >= bounds.upperBound - 0.5 { return "Any" }
        return PostText.durationString(value)
    }
}

// MARK: - Filter and sort sheet (cum.st style)

/// Sheet with Sort by and Filters: Type grid, video-length range, exact match
/// and tag choice. Apply with Show; Reset clears every option.
struct PostFilterSheet: View {
    @Binding var request: PostRequest
    var tagOptions: [String] = []
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var theme: AppTheme
    @State private var draft: PostRequest
    @State private var lower: Double
    @State private var upper: Double

    private let durationMax: Double = 7200

    init(request: Binding<PostRequest>, tagOptions: [String] = []) {
        self._request = request
        self.tagOptions = tagOptions
        let initial = request.wrappedValue
        self._draft = State(initialValue: initial)
        self._lower = State(initialValue: max(0, min(7200, initial.minDuration ?? 0)))
        self._upper = State(initialValue: max(5, min(7200, initial.maxDuration ?? 7200)))
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    sortSection
                    typeSection
                    durationSection
                    exactMatchSection
                    if !allTags.isEmpty { tagSection }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 14)
            }
            footer
        }
        .background(theme.palette.background.ignoresSafeArea())
        .preferredColorScheme(.dark)
    }

    private var header: some View {
        HStack {
            Text("Filters")
                .font(theme.font(size: 19, weight: .bold))
                .foregroundStyle(theme.palette.textPrimary)
            Spacer(minLength: 0)
            Button {
                theme.tapFeedback()
                dismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(theme.palette.textPrimary)
                    .frame(width: 36, height: 36)
                    .background(Circle().fill(theme.palette.raised))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Close filters")
        }
        .padding(.horizontal, 16)
        .padding(.top, 16)
        .padding(.bottom, 10)
    }

    private var sortSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionTitle("Sort by")
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                ForEach(PostSortOrder.allCases) { order in
                    Button {
                        theme.tapFeedback()
                        draft.sort = order
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: sortIcon(order))
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(draft.sort == order ? theme.palette.accent : theme.palette.textMuted)
                                .frame(width: 18)
                            Text(order.title)
                                .font(theme.font(size: 13, weight: .semibold))
                                .foregroundStyle(theme.palette.textPrimary)
                                .lineLimit(1)
                            Spacer(minLength: 0)
                            if draft.sort == order {
                                Image(systemName: "checkmark.circle.fill")
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundStyle(theme.palette.accent)
                            }
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(draft.sort == order ? theme.palette.accent.opacity(0.12) : (theme.glassEnabled ? Color.white.opacity(0.05) : theme.palette.raised))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .strokeBorder(draft.sort == order ? theme.palette.accent : theme.palette.divider, lineWidth: draft.sort == order ? 1.2 : 0.7)
                        )
                        .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(draft.sort == order ? [.isButton, .isSelected] : .isButton)
                }
            }
        }
    }

    private var typeSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionTitle("Type")
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
                ForEach(PostTypeFilter.allCases) { type in
                    Button {
                        theme.tapFeedback()
                        draft.type = type
                    } label: {
                        VStack(spacing: 6) {
                            Image(systemName: typeIcon(type))
                                .font(.system(size: 17, weight: .semibold))
                                .foregroundStyle(draft.type == type ? theme.palette.accent : theme.palette.textSecondary)
                            Text(type.title)
                                .font(theme.font(size: 12, weight: .semibold))
                                .foregroundStyle(theme.palette.textPrimary)
                                .lineLimit(1)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .padding(.horizontal, 6)
                        .background(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(draft.type == type ? theme.palette.accent.opacity(0.14) : (theme.glassEnabled ? Color.white.opacity(0.05) : theme.palette.raised))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .strokeBorder(draft.type == type ? theme.palette.accent : theme.palette.divider, lineWidth: draft.type == type ? 1.3 : 0.7)
                        )
                        .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(draft.type == type ? [.isButton, .isSelected] : .isButton)
                }
            }
        }
    }

    private var durationSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionTitle("Filters")
            HStack {
                Text("Video length")
                    .font(theme.font(size: 14, weight: .semibold))
                    .foregroundStyle(theme.palette.textPrimary)
                Spacer(minLength: 0)
                Text("\(durationLabel(lower, isMinimum: true)) – \(durationLabel(upper, isMinimum: false))")
                    .font(theme.font(size: 12, weight: .semibold))
                    .foregroundStyle(theme.palette.accent)
            }
            DurationRangeSlider(lower: $lower, upper: $upper, bounds: 0...durationMax, step: 5)
            HStack {
                Text(durationLabel(lower, isMinimum: true))
                    .font(theme.font(size: 11, weight: .semibold))
                    .foregroundStyle(theme.palette.textSecondary)
                Spacer(minLength: 0)
                Text(durationLabel(upper, isMinimum: false))
                    .font(theme.font(size: 11, weight: .semibold))
                    .foregroundStyle(theme.palette.textSecondary)
            }
            HStack {
                Text("0s")
                Spacer(minLength: 0)
                Text("2h+ (Any)")
            }
            .font(theme.font(size: 10, weight: .medium))
            .foregroundStyle(theme.palette.textMuted)
            Text("Posts with a video length inside the range are shown. Leave a side on Any to skip that limit.")
                .font(theme.font(size: 11))
                .foregroundStyle(theme.palette.textMuted)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(12)
        .glassSurface(14)
    }

    private var exactMatchSection: some View {
        CheckRow(
            title: "Exact match (the search text must match exactly)",
            isOn: Binding(get: { draft.exactMatch }, set: { draft.exactMatch = $0 })
        )
    }

    private var tagSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionTitle("Tag")
            FlowLayout(spacing: 8) {
                ZChip(title: "Any tag", isSelected: draft.tag == nil) {
                    draft.tag = nil
                }
                ForEach(allTags, id: \.self) { tag in
                    ZChip(title: "#" + tag, isSelected: tagKey(draft.tag) == PostText.tagKey(tag)) {
                        draft.tag = tagKey(draft.tag) == PostText.tagKey(tag) ? nil : tag
                    }
                }
            }
        }
    }

    private var footer: some View {
        HStack(spacing: 10) {
            Button {
                theme.tapFeedback()
                reset()
            } label: {
                Text("Reset")
                    .font(theme.font(size: 15, weight: .bold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 13)
                    .foregroundStyle(theme.palette.textPrimary)
                    .background(theme.palette.raised, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .strokeBorder(theme.palette.divider, lineWidth: 0.8)
                    )
            }
            .buttonStyle(.plain)
            Button {
                theme.tapFeedback()
                apply()
            } label: {
                Text("Show")
                    .font(theme.font(size: 15, weight: .bold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 13)
                    .foregroundStyle(theme.palette.onAccent)
                    .background(theme.palette.accent, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 16)
        .padding(.top, 10)
        .padding(.bottom, 14)
        .background(theme.palette.surface)
    }

    private var allTags: [String] {
        var list = tagOptions
        if let current = draft.tag, !current.isEmpty,
           !list.contains(where: { PostText.tagKey($0) == PostText.tagKey(current) }) {
            list.insert(current, at: 0)
        }
        return list
    }

    private func tagKey(_ value: String?) -> String {
        guard let value = value, !value.isEmpty else { return "" }
        return PostText.tagKey(value)
    }

    private func reset() {
        draft = PostRequest()
        lower = 0
        upper = durationMax
    }

    private func apply() {
        var updated = draft
        updated.page = 1
        updated.minDuration = lower > 0.5 ? lower : nil
        updated.maxDuration = upper < durationMax - 0.5 ? upper : nil
        request = updated
        dismiss()
    }

    private func durationLabel(_ value: Double, isMinimum: Bool) -> String {
        if isMinimum, value <= 0.5 { return "Min: Any" }
        if !isMinimum, value >= durationMax - 0.5 { return "Max: Any" }
        return "\(isMinimum ? "Min" : "Max"): \(PostText.durationString(value))"
    }

    private func sectionTitle(_ title: String) -> some View {
        Text(title.uppercased())
            .font(theme.font(size: 11, weight: .heavy))
            .tracking(0.8)
            .foregroundStyle(theme.palette.textMuted)
    }

    private func sortIcon(_ order: PostSortOrder) -> String {
        switch order {
        case .bestMatch: return "sparkles"
        case .mostRecent: return "clock"
        case .oldest: return "clock.arrow.circlepath"
        case .importDate: return "square.and.arrow.down"
        case .popular: return "flame"
        case .attachments: return "paperclip"
        case .duration: return "timer"
        }
    }

    private func typeIcon(_ type: PostTypeFilter) -> String {
        switch type {
        case .all: return "square.grid.2x2"
        case .photos: return "photo"
        case .videos: return "video"
        case .audio: return "waveform"
        case .text: return "text.alignleft"
        case .nonText: return "photo.on.rectangle.angled"
        }
    }
}
