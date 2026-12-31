import NotebookEditing
import NotebookFormat
import PencilKit
import Testing
import UIKit

@testable import NotebookUI

/// PencilKit's canvas over pages that are laid out as on the screen.
@MainActor
@Suite struct CanvasControllerTests {
    private let setting: PagesSetting
    private let pages: PagesController

    init() async throws {
        setting = try PagesSetting()
        pages = try await setting.pages()
    }

    private var canvas: LiveCanvas { pages.canvas.view }

    /// Draws a line on the canvas between two points of the content.
    private func report(from start: CGPoint, to end: CGPoint) {
        let points = [start, end].map { point in
            PKStrokePoint(
                location: canvas.convert(point, from: pages.content).applying(
                    CGAffineTransform(scaleX: 1 / canvas.zoomScale, y: 1 / canvas.zoomScale)
                ),
                timeOffset: 0,
                size: CGSize(width: 4, height: 4),
                opacity: 1,
                force: 1,
                azimuth: 0,
                altitude: .pi / 2
            )
        }
        let path = PKStrokePath(controlPoints: points, creationDate: .now)
        canvas.drawing = PKDrawing(strokes: [PKStroke(ink: PKInk(.pen, color: .black), path: path)])
    }

    /// PencilKit takes strokes only at positive coordinates, and only inside of its content.
    @Test(arguments: [0.1, 0.5, 1, 4]) func strokesCanBeginEverywhere(zoom: CGFloat) {
        pages.scrollView.minimumZoomScale = 0.1
        pages.scrollView.maximumZoomScale = 4
        pages.scrollView.zoomScale = zoom
        for y in [0, 300, 900] {
            pages.scrollView.contentOffset = CGPoint(x: 0, y: y)
            pages.canvas.place()
            #expect(canvas.contentOffset.x >= 1000 && canvas.contentOffset.y >= 1000)
            #expect(canvas.contentSize.width >= canvas.bounds.maxX && canvas.contentSize.height >= canvas.bounds.maxY)
        }
    }

    @Test func aStrokeLandsWhereItWasDrawn() throws {
        for (number, page) in [0, 1, 2].enumerated() {
            let (start, end) = (
                try setting.place(100, 150, on: page, in: pages), try setting.place(300, 150, on: page, in: pages)
            )
            report(from: start, to: end)
            let stroke = try #require(try setting.strokes(on: page, in: pages).first)
            let point = stroke.transform.applied(to: PagePoint(x: stroke.points[0].x, y: stroke.points[0].y))
            #expect(abs(point.x - 100) < 0.5 && abs(point.y - 150) < 0.5, "stroke \(number)")
        }
    }

    /// Someone scrolls on before PencilKit has reported the stroke.
    @Test func aLateStrokeIsKept() throws {
        pages.view.frame.size.height = 400
        pages.view.layoutIfNeeded()
        pages.updateProperties()
        let (start, end) = (try setting.place(100, 150, in: pages), try setting.place(300, 150, in: pages))
        pages.session.isPenDown = true
        pages.scrollView.contentOffset.y = pages.scrollView.contentSize.height - 400
        pages.updateProperties()
        report(from: start, to: end)
        #expect(try setting.strokes(on: 0, in: pages).count == 1)
        #expect(!pages.editor.hasLostStroke)
        pages.updateProperties()
        #expect(pages.pageViews[pages.session.pageList.pages[0]] == nil)
    }
}
