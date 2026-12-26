public import NotebookFormat

public enum StoreError: Error, Hashable {
    case file(FileError)
    /// The page list can't be read, so the notebook can't be opened for editing.
    case unreadablePageList(DocumentError)
    /// A new notebook contains something that can't be written.
    case notWritable(FileProblem)
    /// There is a page list, but it belongs to another notebook.
    case differentNotebook
    /// The shared notebook was deleted or moved. It isn't written again unless someone asks for it.
    case sharedNotebookIsGone
    /// Others have changed the shared notebook again and again. Trying later will help.
    case keepsChanging
    /// The library couldn't take everything, for example because one of its files is damaged.
    case changesNotSent
}
