import NotebookEditing
import NotebookFormat
import NotebookStore
import SwiftUI

/// An open notebook.
struct EditorView: View {
    let app: AppModel
    let session: NotebookSession
    @State private var editor = EditorState()
    /// A canvas that is open on top of the pages, with a state of its own.
    @State private var canvas: PageID?
    @State private var canvasEditor = EditorState()
    @State private var isShowingPages = false
    @State private var isShowingSettings = false
    @State private var isChoosingPaper = false
    @Environment(\.colorScheme) private var colorScheme

    private var isDark: Bool {
        app.settings.showsDarkPaper(for: session.pageList, isDark: colorScheme == .dark)
    }

    /// The one that is on top.
    private var active: EditorState { canvas == nil ? editor : canvasEditor }

    var body: some View {
        NavigationStack {
            pages
                .overlay(alignment: .top) { EditorNotice(session: session, editor: active) }
                .overlay(alignment: .bottom) { if canvas == nil { pageNumber } }
                .overlay { selectionBar }
                .overlay {
                    ToolOverlay(
                        tools: app.tools,
                        settings: app.settings,
                        session: session,
                        editor: active,
                        isDark: isDark,
                        undo: undo
                    )
                }
                // The tools would lie on top of what is being typed otherwise.
                .ignoresSafeArea(.keyboard)
                .navigationTitle(app.openTitle)
                .navigationBarTitleDisplayMode(.inline)
                .toolbarTitleMenu { titleMenu }
                .toolbar { toolbar }
                .tint(.primary)
        }
        .sheet(isPresented: $isShowingPages) {
            PageOverview(session: session, currentPage: editor.currentPage, isDark: isDark) { editor.showPage?($0) }
                .presentationSizing(.page)
        }
        .sheet(isPresented: $isShowingSettings) {
            SettingsView(app: app)
        }
        .sheet(isPresented: $isChoosingPaper) {
            NewPageView(paper: app.settings.newPaper) { paper in
                app.settings.newPaper = paper
                addPage(paper)
            }
        }
        .task(id: ObjectIdentifier(session)) {
            await session.run()
        }
        .onChange(of: editor.requestedCanvas) { _, page in
            guard let page else { return }
            editor.requestedCanvas = nil
            open(page)
        }
        .onChange(of: canvasEditor.isCanvasGone) { _, isGone in
            guard isGone else { return }
            canvasEditor.isCanvasGone = false
            open(nil)
        }
        .onChange(of: session.pageList.pages) { _, pages in
            // Undoing can take away the canvas that is open.
            if let canvas, !pages.contains(canvas) { open(nil) }
        }
        .onChange(of: app.openRevision) {
            Task { await session.exchangeIfIdle() }
        }
    }

    private var pages: some View {
        ZStack {
            PagesView(
                session: session,
                tools: app.tools,
                settings: app.settings,
                editor: editor,
                isCovered: canvas != nil
            )
            .accessibilityHidden(canvas != nil)
            if let canvas {
                PagesView(
                    session: session,
                    tools: app.tools,
                    settings: app.settings,
                    editor: canvasEditor,
                    canvas: canvas
                )
                .id(canvas)
                .transition(.opacity)
            }
        }
        .ignoresSafeArea()
    }

    private func open(_ new: PageID?) {
        guard new != canvas else { return }
        // What has just been drawn belongs to the page that is open now.
        guard !session.isPenDown else { return afterStroke { open(new) } }
        editor.palette = nil
        canvasEditor.palette = nil
        // Someone who comes back looks for the canvas between the pages.
        if new == nil, let canvas { editor.revealPage?(canvas) }
        withAnimation(.easeOut(duration: 0.2)) { canvas = new }
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        if canvas == nil {
            ToolbarItemGroup(placement: .navigation) {
                Button("Library", systemImage: "chevron.backward") {
                    Task { await app.close() }
                }
                .accessibilityIdentifier("closeNotebook")
                Button("Pages", systemImage: "rectangle.grid.2x2") { isShowingPages = true }
                    .accessibilityIdentifier("showPages")
            }
        } else {
            ToolbarItemGroup(placement: .navigation) {
                Button("Back to the Notebook", systemImage: "chevron.backward") { open(nil) }
                    .accessibilityIdentifier("closeCanvas")
                Button("Show Everything", systemImage: "arrow.up.left.and.down.right.magnifyingglass") {
                    afterStroke { canvasEditor.showEverything?() }
                }
                .accessibilityIdentifier("showEverything")
            }
        }
        ToolbarItemGroup(placement: .primaryAction) {
            Button("Undo", systemImage: "arrow.uturn.backward", action: undo)
                .disabled(!session.canUndo && !session.isTyping)
                .keyboardShortcut("z")
                .accessibilityIdentifier("undo")
            Button("Redo", systemImage: "arrow.uturn.forward") { step { await session.redo() } }
                .disabled(!session.canRedo)
                .keyboardShortcut("z", modifiers: [.command, .shift])
                .accessibilityIdentifier("redo")
        }
        if canvas == nil {
            ToolbarSpacer(.fixed, placement: .primaryAction)
            ToolbarItem(placement: .primaryAction) {
                Menu("Add Page", systemImage: "plus") {
                    Button("Other Paper…", systemImage: "doc.badge.plus") { isChoosingPaper = true }
                    Button("Canvas", systemImage: "scribble.variable", action: addCanvas)
                } primaryAction: {
                    addPage()
                }
                .accessibilityIdentifier("addPage")
            }
        }
    }

    private var titleMenu: some View {
        Section(status) {
            Toggle("Always Light Paper", isOn: isAlwaysLight)
            Button("Add Page with Other Paper…", systemImage: "doc.badge.plus") { isChoosingPaper = true }
            Button("Settings…", systemImage: "gearshape") { isShowingSettings = true }
            #if DEBUG
                // The simulator can't squeeze.
                Button("Show Pencil Palette") { active.togglePalette?() }
            #endif
        }
    }

    private var isAlwaysLight: Binding<Bool> {
        Binding(
            get: { session.pageList.isAlwaysLight },
            set: { session.perform(.paper(isAlwaysLight: $0)) }
        )
    }

    private var status: String {
        if session.hasUnsavedChanges { return "Saving…" }
        return session.isWaitingToSync ? "Saved on this iPad, not yet in the library" : "Saved in the library"
    }

    private func step(_ step: @escaping () async -> PageID?) {
        // The typed text is the last step then.
        session.finishTyping?()
        // The page that is being drawn on could go away otherwise.
        afterStroke { show(await step()) }
    }

    private func afterStroke(_ action: @escaping () async -> Void) {
        Task {
            await session.waitForPen()
            await action()
        }
    }

    private func undo() {
        step { await session.undo() }
    }

    /// With the paper of the current page if no other is given.
    private func addPage(_ paper: PaperChoice? = nil) {
        let pages = session.pageList.pages
        guard pages.indices.contains(editor.currentPage - 1) else { return }
        let current = pages[editor.currentPage - 1]
        if let paper {
            session.addPage(after: current, size: paper.size, pattern: paper.pattern.kind)
        } else {
            session.addPage(after: current)
        }
        guard session.pageList.pages.indices.contains(editor.currentPage) else { return }
        let new = session.pageList.pages[editor.currentPage]
        // The new page has a place only after the next update.
        Task { show(new) }
    }

    /// It opens at once, because an empty one is good for nothing else.
    private func addCanvas() {
        let pages = session.pageList.pages
        guard pages.indices.contains(editor.currentPage - 1),
            let new = session.addCanvas(after: pages[editor.currentPage - 1])
        else { return }
        open(new)
    }

    /// Someone who undoes a change on another page wants to see it.
    private func show(_ page: PageID?) {
        guard page != canvas else { return }
        if canvas != nil, page != nil { open(nil) }
        guard let page, let index = session.pageList.pages.firstIndex(of: page), index + 1 != editor.currentPage else {
            return
        }
        editor.showPage?(page)
    }

    /// Appears while scrolling, and fades afterwards.
    private var pageNumber: some View {
        Text("\(editor.currentPage) of \(session.pageList.pages.count)")
            .font(.footnote.weight(.medium).monospacedDigit())
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .glassEffect(.regular, in: .capsule)
            .opacity(editor.isScrolling ? 1 : 0)
            .animation(.easeOut(duration: 0.25).delay(editor.isScrolling ? 0 : 1.2), value: editor.isScrolling)
            .padding(.bottom, app.settings.railEdge == .bottom ? PageMargins.gutter + 8 : 16)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    @ViewBuilder
    private var selectionBar: some View {
        if let selection = active.selection {
            GeometryReader { geometry in
                let origin = geometry.frame(in: .global).origin
                let place = selection.offsetBy(dx: -origin.x, dy: -origin.y)
                let bar = SelectionBar(isDark: isDark, style: active.selectionStyle) { active.selectionActions?($0) }
                // In a very narrow window, the buttons scroll.
                ViewThatFits(in: .horizontal) {
                    bar.fixedSize()
                    ScrollView(.horizontal) { bar.fixedSize() }
                        .scrollIndicators(.hidden)
                        .clipShape(.capsule)
                }
                .frame(maxWidth: geometry.size.width - 16, maxHeight: SelectionBar.height)
                .position(bar.position(for: place, in: geometry.size, tools: app.settings.railEdge))
            }
            .transition(.opacity)
        }
    }
}

/// Says in words when something needs attention, and nothing otherwise.
private struct EditorNotice: View {
    let session: NotebookSession
    let editor: EditorState

    var body: some View {
        if let text {
            HStack(spacing: 10) {
                Image(systemName: isSerious ? "exclamationmark.triangle.fill" : "arrow.triangle.merge")
                    .foregroundStyle(isSerious ? Theme.margin : Theme.accent)
                Text(text)
                    .font(.footnote)
                if !isSerious || editor.hasLostStroke {
                    Button("OK", action: dismiss)
                        .font(.footnote.weight(.semibold))
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .glassEffect(.regular, in: .capsule)
            .padding(.top, 8)
            .padding(.horizontal, PageMargins.gutter)
            .accessibilityElement(children: .combine)
        }
    }

    private func dismiss() {
        if editor.hasLostStroke {
            editor.hasLostStroke = false
        } else {
            session.dismissNotes()
        }
    }

    private var isSerious: Bool {
        editor.hasLostStroke || session.saveError != nil || !unsaved.isEmpty
            || session.exchangeError == .sharedNotebookIsGone
            || session.exchangeError == .differentNotebook || isLibraryUnreadable
    }

    private var isLibraryUnreadable: Bool {
        if case .unreadablePageList = session.exchangeError { true } else { false }
    }

    private var unsaved: [FileProblem] {
        session.problems.filter { problem in
            switch problem.reason {
            case .notWritable, .waitsForOtherPage: true
            default: false
            }
        }
    }

    private var text: String? {
        if editor.hasLostStroke {
            return "The last stroke could not be added."
        }
        if let error = session.saveError {
            return "The last changes are not saved. " + Wording.explanation(of: error)
        }
        if !unsaved.isEmpty { return "A page could not be saved." }
        switch session.exchangeError {
        case .sharedNotebookIsGone, .differentNotebook: return "This notebook was moved or deleted in the library."
        case .unreadablePageList(let error):
            return "This notebook cannot be synced. " + Wording.explanation(of: error)
        default: break
        }
        if let kept = Wording.keptVersions(session.notes) { return kept + " Both versions were kept." }
        let hasCombined = session.notes.contains { if case .combined = $0 { true } else { false } }
        return hasCombined ? "Writing from another device was added." : nil
    }
}
