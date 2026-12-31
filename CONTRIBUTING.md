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

## Notebook format

`Format/SPECIFICATION.md` defines the files. A change to the format changes the specification, the schemas, the examples, the reference tool, and the Swift code in the same pull request. Explain what it costs in bytes per page.

## Covers

The covers are SVG files in `Covers`, and `covers.json` says what they are called and where the title goes. The app contains pictures of them. Run `scripts/covers` after a change, because it draws them. Notebooks refer to the `id` of a cover, so never change or remove one.

## Tests

- `NotebookFormat` and `NotebookGeometry` need full line and region coverage, and `NotebookStore` needs 90%. `./check` lists the places that never ran. Coverage can't tell whether a comparison such as `count > 0` was tested with both results, so check that yourself.
- `./check` builds the UI tests in `App/NotetroveUITests` and doesn't run them, because they take several minutes. Run them in Xcode. GitHub Actions also leaves out the tests in `Packages/NotetroveUI`, which need a simulator.
- Remove code that can't be reached instead of excluding it from coverage.

## Pull requests

- Keep them small. Each commit should build and make sense without the others, because pull requests are merged with a merge commit.
- Start commit messages with a [conventional prefix](https://www.conventionalcommits.org), such as `feat:` or `fix:`.
- Describe why the change is needed. The diff already shows what changed.
