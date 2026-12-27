import SwiftUI
import UIKit

/// Selección arrastrando el dedo, como en la app Fotos: de lado selecciona, hacia arriba o abajo desplaza.
/// Va como fondo de la cuadrícula; así sus coordenadas son las mismas que las de las miniaturas.
struct DragSelect: UIViewRepresentable {
    let count: Int
    let columns: Int
    let spacing: CGFloat
    let began: (Int) -> Void
    let moved: (Int) -> Void

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> AnchorView {
        let view = AnchorView()
        view.isUserInteractionEnabled = false
        view.coordinator = context.coordinator
        context.coordinator.anchor = view
        context.coordinator.parent = self
        return view
    }

    func updateUIView(_ view: AnchorView, context: Context) {
        context.coordinator.parent = self
    }

    static func dismantleUIView(_ view: AnchorView, coordinator: Coordinator) {
        coordinator.detach()
    }

    final class AnchorView: UIView {
        weak var coordinator: Coordinator?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            guard window != nil else {
                coordinator?.detach()
                return
            }
            var parent = superview
            while let view = parent, !(view is UIScrollView) { parent = view.superview }
            if let scroll = parent as? UIScrollView { coordinator?.attach(to: scroll) }
        }
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var parent: DragSelect?
        weak var anchor: UIView?
        private weak var scroll: UIScrollView?
        private var link: CADisplayLink?
        private let feedback = UISelectionFeedbackGenerator()
        private var last = -1

        private lazy var pan: UIPanGestureRecognizer = {
            let pan = UIPanGestureRecognizer(target: self, action: #selector(handle))
            pan.maximumNumberOfTouches = 1
            pan.delegate = self
            return pan
        }()

        func attach(to scroll: UIScrollView) {
            guard self.scroll !== scroll else { return }
            detach()
            self.scroll = scroll
            scroll.addGestureRecognizer(pan)
            // El desplazamiento espera a saber si el gesto es de lado.
            scroll.panGestureRecognizer.require(toFail: pan)
        }

        func detach() {
            stop()
            scroll?.removeGestureRecognizer(pan)
            scroll = nil
        }

        func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
            let velocity = pan.velocity(in: scroll)
            return abs(velocity.x) > abs(velocity.y)
        }

        @objc private func handle() {
            switch pan.state {
            case .began:
                guard let anchor else { return }
                // El punto donde se apoyó el dedo, no donde ya iba.
                let now = pan.location(in: anchor)
                let travel = pan.translation(in: anchor)
                guard let start = index(at: CGPoint(x: now.x - travel.x, y: now.y - travel.y)) else { return }
                last = start
                parent?.began(start)
                feedback.selectionChanged()
                update()
                link = CADisplayLink(target: self, selector: #selector(autoscroll))
                link?.add(to: .main, forMode: .common)
            case .changed:
                update()
            default:
                stop()
            }
        }

        private func stop() {
            link?.invalidate()
            link = nil
            last = -1
        }

        private func update() {
            guard last >= 0, let anchor, let index = index(at: pan.location(in: anchor)), index != last else { return }
            last = index
            parent?.moved(index)
            feedback.selectionChanged()
        }

        /// Cerca de la orilla de arriba o de abajo, la lista avanza sola.
        @objc private func autoscroll() {
            guard let scroll else { return }
            let y = pan.location(in: scroll).y - scroll.contentOffset.y
            let edge: CGFloat = 70
            var step: CGFloat = 0
            if y < edge { step = -(edge - y) / 5 }
            else if y > scroll.bounds.height - edge { step = (y - (scroll.bounds.height - edge)) / 5 }
            guard step != 0 else { return }
            let lowest = -scroll.adjustedContentInset.top
            let highest = max(lowest, scroll.contentSize.height - scroll.bounds.height + scroll.adjustedContentInset.bottom)
            scroll.contentOffset.y = min(highest, max(lowest, scroll.contentOffset.y + max(-16, min(16, step))))
            update()
        }

        private func index(at point: CGPoint) -> Int? {
            guard let parent, let anchor, parent.count > 0 else { return nil }
            let columns = CGFloat(parent.columns)
            let side = (anchor.bounds.width - parent.spacing * (columns - 1)) / columns
            let step = side + parent.spacing
            guard step > 0 else { return nil }
            let column = min(parent.columns - 1, max(0, Int(point.x / step)))
            let row = max(0, Int(floor(point.y / step)))
            return min(parent.count - 1, row * parent.columns + column)
        }
    }
}

/// Aplica la selección arrastrando a una cuadrícula de 3 columnas.
struct DragSelecting: ViewModifier {
    let list: [MediaItem]
    @Binding var selected: Set<String>
    var spacing: CGFloat

    @State private var start = 0
    @State private var adds = true
    @State private var before: Set<String> = []

    func body(content: Content) -> some View {
        content.background(
            DragSelect(count: list.count, columns: 3, spacing: spacing,
                       began: { index in
                           guard list.indices.contains(index) else { return }
                           before = selected
                           start = index
                           adds = !selected.contains(list[index].id)
                           select(index)
                       },
                       moved: { select($0) })
        )
    }

    /// Todo lo que hay entre donde empezó el dedo y donde va; al regresar, se deshace.
    private func select(_ index: Int) {
        guard list.indices.contains(index), list.indices.contains(start) else { return }
        let range = list[min(start, index)...max(start, index)].map(\.id)
        selected = adds ? before.union(range) : before.subtracting(range)
    }
}
