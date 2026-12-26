import NotebookStore

/// Keeping the library in iCloud Drive.
extension AppModel {
    /// Changes to iCloud Drive or back if someone has turned it on or off.
    func updateLibrary() async {
        guard session == nil, !isBusy else { return }
        isBusy = true
        await changeIfOutdated()
        if await folder.canOfferCloud() {
            isOfferingCloud = true
        }
        isBusy = false
        await finishMoving()
    }

    private func changeIfOutdated() async {
        guard await folder.isOutdated(library.place) else { return }
        library = LibraryModel(await folder.current())
        failure = folder.failure ?? failure
    }

    func useCloud(movingNotebooks: Bool) async {
        guard session == nil, !isBusy else { return }
        isBusy = true
        defer { isBusy = false }
        let old = library
        await old.sendUnsent()
        // From here on, a new start of the app goes on with moving.
        folder.isMovingToCloud = movingNotebooks
        guard let place = await folder.useCloud() else {
            folder.isMovingToCloud = false
            failure = Failure(
                title: "iCloud Drive can’t be reached.",
                message: "Your notebooks stay where they are. Try again later."
            )
            return
        }
        if old.place.kind != .cloud {
            library = LibraryModel(place)
            if !movingNotebooks || old.place.kind != .device {
                warnAboutUnsent(in: old)
            }
        }
        if movingNotebooks {
            // Two objects for the same library could work on the same private copy.
            await moveNotebooks(from: old.place.kind == .device ? old : LibraryModel(folder.devicePlace), to: library)
        }
    }

    /// Someone who wants to keep the notebooks on this iPad isn't asked again.
    func keepOnDevice() {
        _ = folder.useDevice()
    }

    /// Goes on if the app was ended while notebooks were moved.
    func finishMoving() async {
        guard folder.isMovingToCloud, library.place.kind == .cloud, session == nil, !isBusy else { return }
        isBusy = true
        defer { isBusy = false }
        await moveNotebooks(from: LibraryModel(folder.devicePlace), to: library)
    }

    /// One notebook after the other. Each stays on this iPad until it has arrived.
    private func moveNotebooks(from device: LibraryModel, to cloud: LibraryModel) async {
        for task in closing.values {
            await task.value
        }
        await device.refresh()
        let entries = device.entries(in: .recents)
        move = Move(total: entries.count)
        var left: [String] = []
        for entry in entries {
            guard folder.isMovingToCloud else {
                await stopMoving()
                return
            }
            do {
                try await device.library.move(entry.reference, to: cloud.library)
            } catch {
                left.append("“\(entry.reference.title)”: " + Wording.explanation(of: error))
            }
            move?.done += 1
        }
        folder.isMovingToCloud = false
        move = nil
        await cloud.refresh()
        if let reason = device.failure { left.append(reason) }
        guard !left.isEmpty else { return }
        failure = Failure(
            title: "Some notebooks are still on this iPad.",
            message: left.joined(separator: "\n") + "\nNothing is lost. You can try again in the settings."
        )
    }

    /// Someone has signed out, or in with another account. Moving goes on when the same account is back.
    private func stopMoving() async {
        move = nil
        failure = Failure(
            title: "Some notebooks are still on this iPad.",
            message: "Your iCloud account has changed. The notebooks that haven’t been moved stay where they are."
        )
        await changeIfOutdated()
        await library.refresh()
    }
}
