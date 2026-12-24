import SwiftUI
import UIKit

/// The address bar while typing, with trending searches below it.
struct OmniboxView: View {
    let store: BrowserStore
    let layout: BrowserLayout

    @State private var text: String
    @State private var trends: [String] = []
    @State private var highlighted: Int?

    init(store: BrowserStore, layout: BrowserLayout) {
        self.store = store
        self.layout = layout
        _text = State(initialValue: Self.address(of: store.selectedTab) ?? "")
    }

    /// The open page's address, if it is one that can be typed.
    private static func address(of tab: BrowserTab) -> String? {
        guard !tab.showsHome, let url = tab.url, ["http", "https"].contains(url.scheme) else { return nil }
        return url.absoluteString
    }

    /// What was typed comes first, then the trends that match it.
    private var suggestions: [Suggestion] {
        let query = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if query.isEmpty || query == Self.address(of: store.selectedTab) {
            return trends.map { Suggestion(text: $0, isTrend: true) }
        }
        let matches = trends.filter {
            $0.localizedCaseInsensitiveContains(query)
                && $0.localizedCaseInsensitiveCompare(query) != .orderedSame
        }
        return [Suggestion(text: query, isTrend: false)]
            + matches.map { Suggestion(text: $0, isTrend: true) }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 4) {
                HStack(spacing: 8) {
                    Image("GoogleG")
                        .resizable()
                        .frame(width: 18, height: 18)
                        .accessibilityHidden(true)
                    OmniboxField(
                        text: $text,
                        submit: submit,
                        cancel: store.stopEditing,
                        move: moveHighlight
                    )
                    if !text.isEmpty {
                        Button { text = "" } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(.secondary)
                                .frame(width: 40, height: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .hoverEffect()
                        .accessibilityLabel("Clear")
                    }
                }
                .padding(.leading, 14)
                .padding(.trailing, 4)
                .frame(height: layout == .phone ? Metrics.locationBar : Metrics.locationBarWide)
                .background(Color.field, in: Capsule())

                Button("Cancel", action: store.stopEditing)
                    .keyboardShortcut(.cancelAction)
                    .padding(.horizontal, 8)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                    .hoverEffect()
            }
            .padding(.leading, 10)
            .padding(.trailing, 4)
            .frame(height: layout == .phone ? Metrics.topBar : Metrics.topBarWide)

            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(Array(suggestions.enumerated()), id: \.element) { index, suggestion in
                        row(suggestion, isHighlighted: index == highlighted)
                    }
                }
                .padding(.vertical, 8)
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .frame(maxWidth: layout == .phone ? .infinity : Metrics.locationBarMaxWidth + 80)
        .frame(maxWidth: .infinity)
        .background(Color.page.ignoresSafeArea())
        .onChange(of: text) { highlighted = nil }
        .task { trends = await Trends.shared.current() }
    }

    private func row(_ suggestion: Suggestion, isHighlighted: Bool) -> some View {
        HStack(spacing: 0) {
            Button { open(suggestion) } label: {
                HStack(spacing: 14) {
                    Image(systemName: suggestion.isTrend ? "chart.line.uptrend.xyaxis" : "magnifyingglass")
                        .font(.system(size: 18))
                        .foregroundStyle(isHighlighted ? Color.white : Color.icon)
                        .frame(width: 30)
                    Text(suggestion.text)
                        .font(.system(size: 17))
                        .foregroundStyle(isHighlighted ? Color.white : Color.primary)
                        .lineLimit(1)
                    Spacer(minLength: 0)
                }
                .padding(.leading, 17)
                .frame(minHeight: Metrics.suggestionRow)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if suggestion.isTrend {
                Button { text = suggestion.text } label: {
                    Image(systemName: "arrow.up.backward")
                        .foregroundStyle(isHighlighted ? Color.white : Color.highlight)
                        .frame(width: 52, height: Metrics.suggestionRow)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Edit \(suggestion.text)")
            }
        }
        .background(Color.highlight.opacity(isHighlighted ? 1 : 0))
        .overlay(alignment: .bottom) {
            Divider().padding(.leading, 61)
        }
        .hoverEffect(.highlight)
        .accessibilityElement(children: .contain)
    }

    private func submit() {
        if let highlighted, suggestions.indices.contains(highlighted) {
            open(suggestions[highlighted])
        } else {
            store.submit(text)
        }
    }

    /// A trend is always a search, even if it looks like an address.
    private func open(_ suggestion: Suggestion) {
        if suggestion.isTrend {
            store.search(suggestion.text)
        } else {
            store.submit(suggestion.text)
        }
    }

    private func moveHighlight(by step: Int) {
        guard !suggestions.isEmpty else { return }
        guard let current = highlighted else {
            highlighted = step > 0 ? 0 : nil
            return
        }
        let next = current + step
        highlighted = next < 0 ? nil : min(next, suggestions.count - 1)
    }
}

private struct Suggestion: Hashable {
    let text: String
    let isTrend: Bool
}

/// A text field that selects its text when it opens, and handles Return, Escape and the arrow keys.
private struct OmniboxField: UIViewRepresentable {
    @Binding var text: String
    let submit: () -> Void
    let cancel: () -> Void
    let move: (Int) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> Field {
        let field = Field()
        field.delegate = context.coordinator
        field.placeholder = "Search Google or type URL"
        field.font = .systemFont(ofSize: 17)
        field.keyboardType = .webSearch
        field.returnKeyType = .go
        field.autocapitalizationType = .none
        field.autocorrectionType = .no
        field.spellCheckingType = .no
        field.setContentHuggingPriority(.defaultLow, for: .horizontal)
        field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        field.addTarget(context.coordinator, action: #selector(Coordinator.changed(_:)), for: .editingChanged)
        return field
    }

    func updateUIView(_ field: Field, context: Context) {
        context.coordinator.parent = self
        field.cancel = cancel
        field.move = move
        if field.text != text { field.text = text }
    }

    final class Coordinator: NSObject, UITextFieldDelegate {
        var parent: OmniboxField

        init(_ parent: OmniboxField) { self.parent = parent }

        @objc func changed(_ field: UITextField) { parent.text = field.text ?? "" }

        func textFieldDidBeginEditing(_ field: UITextField) {
            DispatchQueue.main.async { field.selectAll(nil) }
        }

        func textField(
            _ field: UITextField, shouldChangeCharactersIn range: NSRange, replacementString string: String
        ) -> Bool {
            guard string == "\u{1B}" else { return true }
            parent.cancel()
            return false
        }

        func textFieldShouldReturn(_ field: UITextField) -> Bool {
            parent.submit()
            return false
        }
    }

    final class Field: UITextField {
        var cancel: () -> Void = {}
        var move: (Int) -> Void = { _ in }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            if window != nil { becomeFirstResponder() }
        }

        override var keyCommands: [UIKeyCommand]? {
            let commands = [
                UIKeyCommand(input: UIKeyCommand.inputEscape, modifierFlags: [], action: #selector(cancelEditing)),
                UIKeyCommand(input: UIKeyCommand.inputDownArrow, modifierFlags: [], action: #selector(highlightNext)),
                UIKeyCommand(input: UIKeyCommand.inputUpArrow, modifierFlags: [], action: #selector(highlightPrevious)),
            ]
            commands.forEach { $0.wantsPriorityOverSystemBehavior = true }
            return commands
        }

        // iOS does not always send Escape as a key command while text is being edited.
        override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
            if presses.contains(where: { $0.key?.keyCode == .keyboardEscape }) {
                cancel()
            } else {
                super.pressesBegan(presses, with: event)
            }
        }

        override func accessibilityPerformEscape() -> Bool {
            cancel()
            return true
        }

        @objc private func cancelEditing() { cancel() }
        @objc private func highlightNext() { move(1) }
        @objc private func highlightPrevious() { move(-1) }
    }
}
