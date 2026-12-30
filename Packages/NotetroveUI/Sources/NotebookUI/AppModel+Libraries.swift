import Foundation
import NotebookStore

/// A library that someone can change to.
struct LibraryChoice: Hashable {
    let place: LibraryFolder.Kind
    let name: String
}

/// Changing between libraries, and what can be done with a whole one.
extension AppModel {
    var shownLibrary: LibraryChoice { LibraryChoice(place: library.place.kind, name: library.name) }

    /// The libraries in a place, or all folders that were opened by themselves for `nil`.
    func libraries(in place: LibraryFolder.Kind?) -> [LibraryChoice] {
        let kind = library.place.kind
        var choices = otherLibraries.filter {
            $0.place != kind && ($0.place.isChosen ? place == nil : $0.place == place)
        }
        if kind.isChosen ? place == nil : kind == place {
            let names = library.libraries
            // The first library is shown before it has a folder.
            choices += (names.contains(library.name) ? names : names + [library.name]).map {
                LibraryChoice(place: kind, name: $0)
            }
        }
        return choices.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    /// Where a new library can be.
    var placesForLibraries: [LibraryFolder.Kind] { folder.cloud.isAvailable ? [.cloud, .device] : [.device] }

    /// Looks for the libraries in the places that aren't shown.
    func findOtherLibraries() async {
        let shown = library.place.kind
        var found: [LibraryChoice] = []
        for place in placesForLibraries where place != shown {
            if let names = await folder.libraries(in: place) {
                found += names.map { LibraryChoice(place: place, name: $0) }
            } else {
                // It can't be read at the moment.
                found += otherLibraries.filter { $0.place == place }
            }
        }
        found += folder.chosenFolders.filter { $0.kind != shown }.map { LibraryChoice(place: $0.kind, name: $0.name) }
        // The app can have changed to another place in the meantime, and then this is done again.
        if library.place.kind == shown, otherLibraries != found { otherLibraries = found }
    }

    func show(_ choice: LibraryChoice) async {
        guard session == nil, !isBusy else { return }
        isBusy = true
        if await change(to: choice.place), library.place.holdsLibraries {
            // Another device can have renamed it since the menu was filled.
            if library.failure != nil || library.holds(choice.name) {
                library.show(choice.name)
            } else {
                failure = Failure(title: "“\(choice.name)” cannot be opened.", message: "It was moved or deleted.")
            }
        }
        isBusy = false
        await finishMoving()
    }

    /// Shows a folder that isn't in one of the places of the app.
    func openFolder(_ url: URL) async {
        guard session == nil, !isBusy else { return }
        isBusy = true
        defer { isBusy = false }
        await attempt("This folder cannot be used.") {
            await replaceLibrary(with: try folder.choose(url))
        }
    }

    func addLibrary(_ name: String, in place: LibraryFolder.Kind) async {
        guard session == nil, !isBusy, !FolderPath.fileName(name).isEmpty else { return }
        isBusy = true
        defer { isBusy = false }
        guard await change(to: place) else { return }
        await attempt("The library could not be added.") { _ = try await library.addLibrary(name) }
    }

    /// Moves a notebook to the top of another library.
    func move(_ reference: NotebookReference, to choice: LibraryChoice) async {
        await change("“\(reference.title)” could not be moved.") { library in
            let target = choice.place.isChosen ? "" : choice.name
            guard choice.place != library.place.kind else { return try await library.move(reference, to: target) }
            guard let place = await folder.place(choice.place) else { throw FileError.notFound(choice.name) }
            let other = self.library(at: place)
            await other.refresh()
            guard target.isEmpty || other.holds(target) else { throw FileError.notFound(target) }
            try await library.library.move(reference, to: other.library, in: target)
            await library.refreshAfterChange()
        }
    }

    /// Returns whether this place is shown now.
    private func change(to kind: LibraryFolder.Kind) async -> Bool {
        guard kind != library.place.kind else {
            // It may only have been shown because another one was not available.
            folder.use(library.place)
            return true
        }
        guard let place = await folder.place(kind) else {
            failure =
                kind == .cloud
                ? Self.cloudIsMissing
                : Failure(title: "This folder cannot be used.", message: "It was moved or deleted.")
            return false
        }
        folder.use(place)
        await replaceLibrary(with: place)
        return true
    }

    private func replaceLibrary(with place: LibraryFolder.Place) async {
        await finishClosing()
        let old = library
        await old.sendUnsent()
        library = library(at: place)
        warnAboutUnsent(in: old)
        await library.refresh()
        await findOtherLibraries()
    }

    private func warnAboutUnsent(in old: LibraryModel) {
        Task {
            await old.refresh()
            guard !old.unsent.isEmpty else { return }
            failure = Failure(
                title: "Some changes in “\(old.name)” are not synced yet.",
                message: "They will sync when you open this library again."
            )
        }
    }
}
