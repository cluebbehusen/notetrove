# Notetrove

Notetrove is a notebook app for iPad, for handwriting and technical diagrams. Notebooks are folders of ordinary files in a [documented format](Format/SPECIFICATION.md), so other programs can read them.

![A page of handwriting on an iPad Pro in light, and on an iPad mini in dark appearance](.github/images/editor.png)

The app is in early development and isn't in the App Store yet. To try it, open `App/Notetrove.xcodeproj` in Xcode 27 and run it in an iPad simulator. To run it on an iPad, first create `App/Config/Local.xcconfig` with your team and an identifier of your own:

```
DEVELOPMENT_TEAM = ABCDE12345
PRODUCT_BUNDLE_IDENTIFIER = com.example.notetrove
```

[ARCHITECTURE.md](ARCHITECTURE.md) explains how the code is organized, and [CONTRIBUTING.md](CONTRIBUTING.md) how to change it.
