import FootnoteKit
import SwiftUI

/// The split view's detail selection for an answer: `ask:<intent>` beside filing ids, for
/// the company the sidebar shows.
enum AskSelection {
    private static let prefix = "ask:"

    static func id(_ intent: QuestionIntent) -> String { prefix + intent.rawValue }

    static func intent(_ id: String?) -> QuestionIntent? {
        guard let id, id.hasPrefix(prefix) else { return nil }
        return QuestionIntent(rawValue: String(id.dropFirst(prefix.count)))
    }
}

/// The company page's question section (D99, D137): one button per fixed question, wrapping like words.
/// A button opens the answer: pushed on iPhone, in the detail column on iPad and Mac, where
/// the question being answered stays filled.
struct AskSection: View {
    @Environment(\.language) private var language
    @Environment(\.navigate) private var navigate
    @Environment(\.filingSelection) private var selection
    @Environment(\.questionRouter) private var router
    @State private var headingWidth: CGFloat?
    @State private var rowWidth: CGFloat?
    let companyID: String

    /// Where the section's heading starts inside its card, for the notes in the row, which is
    /// as wide as the card. A list has no API for it: it is 20 points on iOS 27.2 and mostly
    /// 16 before. On the Mac both start at the same edge.
    private var noteInset: CGFloat {
        #if os(iOS)
        guard let headingWidth, let rowWidth else { return 20 }
        // Off the screen, the heading may keep its width from before a turn: hence the limits.
        return min(max((rowWidth - headingWidth) / 2, 16), 20)
        #else
        return 0
        #endif
    }

    var body: some View {
        Section {
            // The note is part of the row, not the section footer: a plain list (the iPad's
            // content column) pins a footer to the bottom edge, over the questions at large
            // text sizes.
            VStack(alignment: .leading, spacing: 12) {
                if let router {
                    TypedQuestionField(router: router, noteInset: noteInset, open: open)
                }
                questions
                SectionNote(text: AskCopy.sectionNote(language))
                    .padding(.horizontal, noteInset)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { rowWidth = $0 }
            .buttonRow()
        } header: {
            SectionTitle(AskCopy.sectionTitle(language))
                .accessibilityAddTraits(.isHeader)
                .frame(maxWidth: .infinity, alignment: .leading)
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { headingWidth = $0 }
        }
    }

    private var questions: some View {
        FlowLayout(spacing: 8, lineSpacing: 8) {
            ForEach(QuestionIntent.offered) { intent in
                QuestionButton(
                    title: intent.question(language),
                    isSelected: AskSelection.intent(selection?.wrappedValue) == intent
                ) {
                    open(intent)
                }
                .accessibilityIdentifier("ask-\(intent.rawValue)")
            }
        }
    }

    /// Opens a question's answer, from its button or from a typed question.
    private func open(_ intent: QuestionIntent) {
        if let selection {
            selection.wrappedValue = AskSelection.id(intent)
        } else {
            navigate(.answer(companyID, intent))
        }
    }
}

/// A typed question (D108), on iPad and Mac where the on-device model runs: the router picks
/// one of the fixed questions and its answer opens as if its button had been tapped, or, when
/// none fits, a line says so above the questions. A question about advice or a future figure
/// opens the no-advice or no-estimates answer. The text stays in the field.
private struct TypedQuestionField: View {
    @Environment(\.language) private var language
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.openPages) private var openPages
    let router: any QuestionRouter
    let noteInset: CGFloat
    let open: (QuestionIntent) -> Void
    @State private var text = QuestionRouting.launchQuestion ?? ""
    @State private var isRouting = false
    @State private var showsNone = false
    @FocusState private var isFocused: Bool

    private var canSubmit: Bool { !isRouting && TypedQuestion.cleaned(text) != nil }
    private var isActive: Bool { canSubmit || isRouting }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            let layout = typeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
                : AnyLayout(HStackLayout(alignment: .center, spacing: 8))
            layout {
                field
                submitButton
            }
            // The field lines up with the question buttons; text lines up with the heading.
            Group {
                if showsNone {
                    Text(words: wrapped(AskCopy.typedNone(language)))
                        .font(.subheadline)
                        .foregroundStyle(Theme.ink)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("typed-none")
                }
                SectionNote(text: wrapped(AskCopy.typedNote(language)))
                    .accessibilityIdentifier("typed-note")
            }
            .padding(.horizontal, noteInset)
        }
        .task {
            // `-FootnoteAsk` (debug): submit the launch question once the page is open.
            if QuestionRouting.launchQuestion != nil { submit() }
        }
    }

    private var field: some View {
        // The prompt in Muted: the system placeholder colour is too faint to read on Surface.
        TextField(AskCopy.typedFieldLabel(language), text: $text,
                  prompt: Text(AskCopy.typedPlaceholder(language)).foregroundStyle(Theme.muted))
            .textFieldStyle(.plain)
            .font(.body)
            .foregroundStyle(Theme.ink)
            .focused($isFocused)
            // Loading the model takes a moment the first time; start while the reader types.
            .onChange(of: isFocused) { if isFocused { router.prewarm() } }
            .submitLabel(.search)
            .onSubmit(submit)
            .onChange(of: text) { showsNone = false }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, minHeight: Theme.minTarget, alignment: .leading)
            .background(Theme.surface, in: shape)
            // Pine while focused, so keyboard focus is always visible.
            .overlay { shape.strokeBorder(isFocused ? Theme.pine : Theme.line, lineWidth: isFocused ? 2 : 1) }
            .accessibilityLabel(AskCopy.typedFieldLabel(language))
            .accessibilityIdentifier("typed-question")
    }

    private var submitButton: some View {
        Button(action: submit) {
            ZStack {
                // The label keeps its width while the progress view shows, so nothing moves.
                Text(words: AskCopy.typedSubmit(language))
                    .font(.body.weight(.semibold))
                    .opacity(isRouting ? 0 : 1)
                if isRouting {
                    ProgressView().controlSize(.small).tint(Theme.onPine)
                        .accessibilityHidden(true)
                }
            }
            // Pine when there is something to ask; before that, Muted on Surface like an
            // unselected control, which keeps its text readable (no faded Pine).
            .foregroundStyle(isActive ? Theme.onPine : Theme.muted)
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .frame(minWidth: Theme.minTarget, minHeight: Theme.minTarget)
            .background(isActive ? Theme.pine : Theme.surface, in: shape)
            .overlay { shape.strokeBorder(isActive ? Theme.pine : Theme.line) }
            .contentShape(shape)
        }
        // The style draws the states itself: SwiftUI's dimming of a disabled plain button
        // would put white on pale Pine while the model works.
        .buttonStyle(UndimmedButtonStyle())
        .disabled(!isActive)
        .accessibilityLabel(isRouting ? AskCopy.typedWorking(language) : AskCopy.typedSubmit(language))
        .accessibilityIdentifier("typed-submit")
    }

    private func submit() {
        guard canSubmit else { return }
        isRouting = true
        showsNone = false
        let question = text
        let pages = openPages()
        Task {
            let route = await TypedQuestion.route(question, with: router)
            isRouting = false
            // The reader may have gone back or opened something else meanwhile.
            let stayed = openPages() == pages
            switch route {
            case .intent(let intent):
                if stayed { open(intent) }
            case .none:
                showsNone = true
                if stayed { AccessibilityNotification.Announcement(AskCopy.typedNone(language)).post() }
            }
        }
    }

    /// Below accessibility sizes, a wrapped line never ends with one or two words alone.
    private func wrapped(_ text: String) -> String {
        typeSize.isAccessibilitySize ? text : AskCopy.keepingTail(text)
    }

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: 10, style: .continuous) }
}

/// A button whose label is drawn the same whether or not it is enabled; the label shows the
/// state itself.
private struct UndimmedButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.opacity(configuration.isPressed ? 0.8 : 1)
    }
}

/// A question as a rounded-rectangle button (DESIGN.md: no pills): Surface with a Line
/// border and Pine text; Pine filled while its answer is in the detail column.
private struct QuestionButton: View {
    @Environment(\.language) private var language
    let title: String
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(words: AskCopy.balanced(title))
                .fixedSize(horizontal: false, vertical: true)
                .font(.body.weight(.medium))
                .multilineTextAlignment(.leading)
                .foregroundStyle(isSelected ? Theme.onPine : Theme.pine)
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .frame(minWidth: Theme.minTarget, minHeight: Theme.minTarget)
                .background(isSelected ? Theme.pine : Theme.surface, in: shape)
                .overlay { shape.strokeBorder(isSelected ? Theme.pine : Theme.line) }
                .contentShape(shape)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityHint(AskCopy.chipHint(language))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: 10, style: .continuous) }
}

/// An answer (D99): the question as the title, then the fixed sentences, quoted summary
/// lines and exact figures the answerer chose, each block with the filing it comes from.
struct AnswerView: View {
    @Environment(\.language) private var language
    @Environment(\.navigate) private var navigate
    @Environment(\.dynamicTypeSize) private var typeSize
    let store: BundleStore
    let answer: Answer

    var body: some View {
        ScrollViewReader { proxy in
            List {
                ScreenHeader(
                    context: Titles.name(of: answer.company, language: language),
                    title: wrapped(answer.intent.question(language)))
                ForEach(Array(groups.enumerated()), id: \.offset) { _, group in
                    switch group {
                    case .statements(let sentences): statements(sentences)
                    case .part(let part): partSection(part)
                    }
                }
                if !answer.related.isEmpty {
                    Section {
                        ForEach(answer.related) { intent in
                            LinkRow(title: intent.question(language)) { navigate(.answer(answer.company.id, intent)) }
                                .accessibilityIdentifier("related-\(intent.rawValue)")
                        }
                    } header: {
                        SectionTitle(AskCopy.related(language))
                    }
                }
                Section {} footer: {
                    SectionNote(text: wrapped(AnswerSentence.howAnswered.text(language))).footerWithoutLine()
                }
                PageEndMarker()
            }
            .launchScroll(proxy)
        }
        .groupedScreen()
        .screenTitle(answer.intent.question(language))
        .languageToolbar()
        .accessibilityIdentifier("answer-page")
    }

    /// Below accessibility sizes, a wrapped line never ends with one or two words alone. At
    /// those sizes the joined words could be wider than the line, so text wraps by word.
    private func wrapped(_ text: String) -> String {
        typeSize.isAccessibilitySize ? text : AskCopy.keepingTail(text)
    }

    /// Consecutive statements share one card; every other part is its own section.
    private enum Group {
        case statements([AnswerSentence])
        case part(AnswerPart)
    }

    private var groups: [Group] {
        var groups: [Group] = []
        for part in answer.parts {
            if case .statement(let sentence) = part {
                if case .statements(let previous)? = groups.last {
                    groups[groups.count - 1] = .statements(previous + [sentence])
                } else {
                    groups.append(.statements([sentence]))
                }
            } else {
                groups.append(.part(part))
            }
        }
        return groups
    }

    private func statements(_ sentences: [AnswerSentence]) -> some View {
        Section {
            SentenceRows(lines: sentences.map { wrapped($0.text(language)) })
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("answer-statements")
        }
    }

    @ViewBuilder private func partSection(_ part: AnswerPart) -> some View {
        switch part {
        case .statement(let sentence):
            statements([sentence])
        case .summary(let summary):
            let lines = summary.lines(language)
            if lines.isEmpty {
                statements([.businessMissing])
            } else {
                Section {
                    SentenceRows(lines: lines.map(wrapped))
                        .accessibilityElement(children: .combine)
                    SourceRow(filing: summary.filing)
                } header: {
                    SectionTitle(AskCopy.business(language))
                }
            }
        case .figures(let figures):
            FiguresSection(figures: figures, wrapped: wrapped)
        case .outlook(let outlook):
            Section {
                let lines = outlook.lines(language)
                if !lines.isEmpty {
                    SentenceRows(lines: lines.map(wrapped))
                        .accessibilityElement(children: .combine)
                }
                SourceRow(filing: outlook.filing)
            } header: {
                SectionTitle(AskCopy.outlookAttribution(outlook.filing.filedOn, language))
                    .accessibilityAddTraits(.isHeader)
            }
        case .filing(let sentence, let filing):
            Section {
                SentenceRows(lines: [wrapped(sentence.text(language))])
                PageLink(route: .filing(filing.id)) {
                    FilingRow(filing: filing, dataAsOf: answer.dataAsOf)
                }
                .listRowBackground(Theme.surface)
                .accessibilityIdentifier("answer-outlook")
            } header: {
                SectionTitle(AskCopy.outlook(language))
            }
        }
    }
}

/// One report's figures: the sentence that reads them, each figure against the same period
/// a year earlier, then the report itself.
private struct FiguresSection: View {
    @Environment(\.language) private var language
    let figures: AnswerFigures
    let wrapped: (String) -> String

    var body: some View {
        Section {
            if let statement = figures.statement {
                SentenceRows(lines: [wrapped(statement.text(language))])
            }
            ForEach(figures.rows) { row in
                if let current = row.current {
                    FactRow(
                        label: row.metric.name(language),
                        value: AskCopy.shortened(current, language),
                        details: AskCopy.change(row, language).map { [$0] } ?? [],
                        spoken: AskCopy.spoken(row, language),
                        exact: AskCopy.exactLines(row, language))
                        .accessibilityIdentifier("answer-\(spanKey)-\(row.metric.rawValue)")
                } else {
                    FactRow(label: row.metric.name(language), value: AskCopy.notInReport(language))
                        .accessibilityIdentifier("answer-\(spanKey)-\(row.metric.rawValue)")
                }
            }
            SourceRow(filing: figures.filing)
        } header: {
            SectionTitle(heading)
        } footer: {
            SectionNote(text: wrapped(AskCopy.figuresNote(prior: figures.priorPeriod, language))).spacedFooter()
        }
    }

    private var spanKey: String {
        if case .quarter = figures.span { return "quarter" }
        return "year"
    }

    private var heading: String {
        switch figures.span {
        case .quarter: AskCopy.quarterHeading(figures, language)
        case .year(let fiscalYear): AskCopy.yearHeading(fiscalYear, basis: figures.basis, language)
        }
    }
}

/// The filing a block cites: its title and filed date, opening the filing's page.
private struct SourceRow: View {
    @Environment(\.language) private var language
    let filing: Filing

    var body: some View {
        PageLink(route: .filing(filing.id)) {
            VStack(alignment: .leading, spacing: 2) {
                Text(words: AskCopy.source(language) + Copy.dot + Titles.title(for: filing, language: language))
                    .font(.subheadline)
                    .foregroundStyle(Theme.pine)
                    .fixedSize(horizontal: false, vertical: true)
                BalancedText(text: Copy.wrappingFiledOn(filing.filedOn, language))
                    .font(.footnote)
                    .monospacedDigit()
                    .foregroundStyle(Theme.muted)
            }
            .frame(minHeight: Theme.minTarget, alignment: .leading)
        }
        .listRowBackground(Theme.surface)
        .accessibilityElement(children: .combine)
        .accessibilityHint(language("공시를 열어요", "Opens the filing"))
        .accessibilityIdentifier("answer-source-\(filing.id)")
    }
}

/// Resolves an answer route; nothing for a company the bundle does not hold.
struct AnswerDestination: View {
    let store: BundleStore
    let companyID: String
    let intent: QuestionIntent

    var body: some View {
        if let answer = CompanyAnswerer.answer(intent, store: store, companyID: companyID) {
            AnswerView(store: store, answer: answer)
        }
    }
}
