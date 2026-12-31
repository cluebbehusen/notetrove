import UIKit

extension PagesController: UIScrollViewDelegate {
    func viewForZooming(in scrollView: UIScrollView) -> UIView? {
        content
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        hover.hide()
        canvas.place()
        board?.move()
        updateVisiblePages()
        let isScrolling = scrollView.isDragging || scrollView.isDecelerating
        if editor.isScrolling != isScrolling {
            editor.isScrolling = isScrolling
        }
        selection.refresh()
    }

    func scrollViewDidZoom(_ scrollView: UIScrollView) {
        updateInsets()
        canvas.place()
        board?.move()
        hover.hide()
        selection.labels.place()
        selection.updateAppearance()
    }

    func scrollViewWillBeginZooming(_ scrollView: UIScrollView, with view: UIView?) {
        board?.watch()
    }

    func scrollViewDidEndZooming(_ scrollView: UIScrollView, with view: UIView?, atScale scale: CGFloat) {
        finishScrolling()
    }

    func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate: Bool) {
        if !willDecelerate { finishScrolling() }
    }

    func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) {
        finishScrolling()
    }

    func scrollViewDidEndScrollingAnimation(_ scrollView: UIScrollView) {
        finishScrolling()
    }

    private func finishScrolling() {
        editor.isScrolling = false
        sharpen()
        selection.refresh()
    }

    private func sharpen() {
        let scale = scrollView.zoomScale * traitCollection.displayScale
        for pageView in pageViews.values {
            let part = pageView.convert(visibleRect, from: content).intersection(pageView.bounds)
            pageView.showDetail(part.isNull ? nil : .init(part: part, scale: scale * pageView.placeScale))
        }
    }
}
