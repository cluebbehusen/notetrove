import NotebookStore

/// Following iCloud Drive, and moving a library there.
extension AppModel {
    static let cloudIsMissing = Failure(title: "iCloud Drive is not available.", message: "Please try again later.")

    /// Changes to iCloud Drive or back if someone has turned it on or off.
    func updateLibrary() async {
        guard session == nil, !isBusy else { return }
        isBusy = true
        await changeIfOutdated()
        isBusy = false
        await finishMoving()
    }

    private func changeIfOutdated() async {
        guard await folder.isOutdated(library.place) else { return }
        library = library(at: await folder.current())
        failure = folder.failure ?? failure
    }

    /// Whether the library that is shown can be moved to iCloud Drive.
    var canMoveToCloud: Bool { library.place.kind == .device && library.isAdded && folder.cloud.isAvailable }

    /// Moves the library that is shown from this iPad to iCloud Drive.
    func moveLibraryToCloud() async {
        guard session == nil, !isBusy, canMoveToCloud else { return }
        isBusy = true
        defer { isBusy = false }
        let device = library
        let name = device.root
        await finishClosing()
        await device.sendUnsent()
        // From here on, a new start of the app goes on with moving.
        folder.movingToCloud = name
        guard let place = await folder.place(.cloud) else {
            folder.movingToCloud = nil
            failure = Self.cloudIsMissing
            return
        }
        folder.use(place)
        library = library(at: place)
        library.show(name)
        await moveLibrary(name, from: device, to: library)
    }

    /// Goes on if the app was ended while a library was moved.
    func finishMoving() async {
        guard let name = folder.movingToCloud, library.place.kind == .cloud, session == nil, !isBusy else { return }
        isBusy = true
        defer { isBusy = false }
        await finishClosing()
        library.show(name)
        await moveLibrary(name, from: library(at: folder.devicePlace), to: library)
    }

    /// One notebook after the other. Each stays on this iPad until it has arrived.
    private func moveLibrary(_ name: String, from device: LibraryModel, to cloud: LibraryModel) async {
        await device.refresh()
        let entries = device.allEntries.filter { $0.reference.isInside(name) }
        move = Move(total: entries.count)
        var left: [String] = []
        do {
            for path in device.allFolders where FolderPath.isSame(path, orInside: name) {
                guard folder.movingToCloud != nil else { return await stopMoving() }
                try await cloud.library.addFolders(path)
            }
        } catch {
            left.append(Wording.explanation(of: error))
        }
        for entry in entries {
            guard folder.movingToCloud != nil else { return await stopMoving() }
            do {
                try await device.library.move(entry.reference, to: cloud.library)
            } catch {
                left.append("“\(entry.reference.title)”: " + Wording.explanation(of: error))
            }
            move?.done += 1
        }
        if let reason = device.failure { left.append(reason) }
        guard folder.movingToCloud != nil else { return await stopMoving() }
        if left.isEmpty {
            await removeEmptyLibrary(name, on: device)
        }
        folder.movingToCloud = nil
        move = nil
        await cloud.refresh()
        cloud.showLibrary()
        await findOtherLibraries()
        guard !left.isEmpty else { return }
        failure = Failure(
            title: "Some notebooks could not be moved.",
            message: left.joined(separator: "\n")
        )
    }

    /// Someone can have other files in the folder, and then it stays.
    private func removeEmptyLibrary(_ name: String, on device: LibraryModel) async {
        do {
            guard let files = await folder.filesOnDevice(in: name) else { throw FileError.changed(name) }
            guard files == 0 else { throw FileError.notEmpty }
            try await device.library.removeFolder(name)
        } catch {
            let isInUse = error as? FileError == .notEmpty
            failure = Failure(
                title: "“\(name)” is still on this iPad, too.",
                message: isInUse ? "It contains other files." : Wording.explanation(of: error)
            )
        }
    }

    /// Someone has signed out, or in with another account. Moving goes on when the same account is back.
    private func stopMoving() async {
        move = nil
        failure = Failure(
            title: "Some notebooks could not be moved.",
            message: "Your iCloud account has changed."
        )
        await changeIfOutdated()
        await library.refresh()
    }
}
