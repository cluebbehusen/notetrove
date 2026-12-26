# Contributing

You need Xcode 27 and Python 3.11.

```sh
git config core.hooksPath .githooks   # checks formatting and lint before each commit
./check                               # everything a pull request has to pass
```

## Code

- `swift format` decides the formatting: `swift format format -i -r App Packages`.
- Compiler and lint warnings are errors. If a lint rule has to be turned off for a line, say why next to it.
- `NotebookFormat` contains no Apple frameworks except Foundation and CryptoKit, and its tests also run on Linux.
- New dependencies need a discussion in an issue first.

## Notebook format

`Format/SPECIFICATION.md` defines the files. A change to the format changes the specification, the schemas, the examples, the reference tool, and the Swift code in the same pull request. Explain what it costs in bytes per page.

## Tests

- A bug fix starts with a test that fails without the fix.
- `NotebookFormat` needs full line and region coverage. `./check` lists the places that never ran. Coverage can't tell whether a comparison such as `count > 0` was tested with both results, so check that yourself.
- `./check` builds the UI tests in `App/NotetroveUITests` and doesn't run them, because they take several minutes. Run them in Xcode after a change to the user interface, on an iPad mini and on a 13-inch iPad.
- Remove code that can't be reached instead of excluding it from coverage.

## Pull requests

- Keep them small. Each commit should build and make sense without the others, because pull requests are merged with a merge commit.
- Start commit messages with a [conventional prefix](https://www.conventionalcommits.org), such as `feat:` or `fix:`.
- Describe why the change is needed. The diff already shows what changed.
