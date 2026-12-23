import SwiftUI
import UIKit

/// The address bar while typing, with trending searches below it.
struct OmniboxView: View {
    let store: BrowserStore
    let layout: BrowserLayout

    @State private var text = ""
    @State private var trends: [String] = []
    @State private var highlighted: Int?

    /// What was typed comes first, then the trends that match it.
    private var suggestions: [Suggestion] {
        let query = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let currentAddress = store.selectedTab.showsHome ? nil : store.selectedTab.url?.absoluteString
        if query.isEmpty || query == currentAddress {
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
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 17))
                        .foregroundStyle(Color.icon)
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
        .onAppear {
            if !store.selectedTab.showsHome {
                text = store.selectedTab.url?.absoluteString ?? ""
            }
        }
        .onChange(of: text) { highlighted = nil }
        .task { trends = await Trends.shared.current() }
    }

    private func row(_ suggestion: Suggestion, isHighlighted: Bool) -> some View {
        HStack(spacing: 0) {
            Button { store.submit(suggestion.text) } label: {
                HStack(spacing: 16) {
                    Image(systemName: suggestion.isTrend ? "chart.line.uptrend.xyaxis" : "magnifyingglass")
                        .font(.system(size: 16))
                        .foregroundStyle(Color.icon)
                        .frame(width: 24)
                    Text(suggestion.text)
                        .font(.system(size: 17))
                        .foregroundStyle(Color.primary)
                        .lineLimit(1)
                    Spacer(minLength: 0)
                }
                .padding(.leading, 20)
                .frame(minHeight: 50)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if suggestion.isTrend {
                Button { text = suggestion.text } label: {
                    Image(systemName: "arrow.up.backward")
                        .foregroundStyle(Color.icon)
                        .frame(width: 50, height: 50)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Edit \(suggestion.text)")
            }
        }
        .background(Color.field.opacity(isHighlighted ? 1 : 0), in: RoundedRectangle(cornerRadius: 10))
        .hoverEffect(.highlight)
        .accessibilityElement(children: .contain)
    }

    private func submit() {
        if let highlighted, suggestions.indices.contains(highlighted) {
            store.submit(suggestions[highlighted].text)
        } else {
            store.submit(text)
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
        field.placeholder = "Search or type URL"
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

        @objc private func cancelEditing() { cancel() }
        @objc private func highlightNext() { move(1) }
        @objc private func highlightPrevious() { move(-1) }
    }
}
