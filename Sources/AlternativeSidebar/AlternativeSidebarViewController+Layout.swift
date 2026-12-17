import UIKit

@MainActor
extension AlternativeSidebarViewController {
    func makeBackgroundEffectView() -> UIVisualEffectView {
        if #available(iOS 26.0, *) {
            UIVisualEffectView(effect: UIGlassEffect(style: .regular))
        } else {
            UIVisualEffectView(effect: UIBlurEffect(style: .systemMaterial))
        }
    }

    func configureLayout() {
        materialBackgroundView.contentView.addSubview(contentContainerView)
        contentContainerView.addSubview(collectionView)
        contentContainerView.addSubview(topBarViewContainer)
        topBarViewContainer.addSubview(closeButton)
        contentContainerView.addSubview(bottomBarViewContainer)

        topBarViewContainer.directionalLayoutMargins = NSDirectionalEdgeInsets(
            top: 8,
            leading: 16,
            bottom: 8,
            trailing: 16
        )
        bottomBarViewContainer.directionalLayoutMargins = NSDirectionalEdgeInsets(
            top: 8,
            leading: 12,
            bottom: 0,
            trailing: 12
        )

        contentContainerView.translatesAutoresizingMaskIntoConstraints = false
        collectionView.translatesAutoresizingMaskIntoConstraints = false
        topBarViewContainer.translatesAutoresizingMaskIntoConstraints = false
        closeButton.translatesAutoresizingMaskIntoConstraints = false
        bottomBarViewContainer.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            contentContainerView.topAnchor.constraint(
                equalTo: materialBackgroundView.contentView.topAnchor
            ),
            contentContainerView.leadingAnchor.constraint(
                equalTo: materialBackgroundView.contentView.leadingAnchor
            ),
            contentContainerView.trailingAnchor.constraint(
                equalTo: materialBackgroundView.contentView.trailingAnchor
            ),
            contentContainerView.bottomAnchor.constraint(
                equalTo: view.bottomAnchor
            ),
            collectionView.topAnchor.constraint(equalTo: contentContainerView.topAnchor),
            collectionView.leadingAnchor.constraint(equalTo: contentContainerView.leadingAnchor),
            collectionView.trailingAnchor.constraint(equalTo: contentContainerView.trailingAnchor),
            collectionView.bottomAnchor.constraint(equalTo: contentContainerView.bottomAnchor),
            topBarViewContainer.topAnchor.constraint(
                equalTo: contentContainerView.safeAreaLayoutGuide.topAnchor
            ),
            topBarViewContainer.leadingAnchor.constraint(
                equalTo: contentContainerView.leadingAnchor
            ),
            topBarViewContainer.trailingAnchor.constraint(
                equalTo: contentContainerView.trailingAnchor
            ),
            closeButton.topAnchor.constraint(
                equalTo: topBarViewContainer.layoutMarginsGuide.topAnchor
            ),
            closeButton.bottomAnchor.constraint(
                equalTo: topBarViewContainer.layoutMarginsGuide.bottomAnchor
            ),
            closeButton.trailingAnchor.constraint(
                equalTo: topBarViewContainer.layoutMarginsGuide.trailingAnchor
            ),
            closeButton.widthAnchor.constraint(equalToConstant: 44),
            closeButton.heightAnchor.constraint(equalToConstant: 44),
            bottomBarViewContainer.leadingAnchor.constraint(
                equalTo: contentContainerView.leadingAnchor
            ),
            bottomBarViewContainer.trailingAnchor.constraint(
                equalTo: contentContainerView.trailingAnchor
            ),
            bottomBarViewContainer.bottomAnchor.constraint(
                equalTo: contentContainerView.safeAreaLayoutGuide.bottomAnchor
            ),
        ])
        bottomBarViewContainer.isHidden = true

        if #available(iOS 26.0, *) {
            let topInteraction = UIScrollEdgeElementContainerInteraction()
            topInteraction.scrollView = collectionView
            topInteraction.edge = .top
            topBarViewContainer.addInteraction(topInteraction)

            let bottomInteraction = UIScrollEdgeElementContainerInteraction()
            bottomInteraction.scrollView = collectionView
            bottomInteraction.edge = .bottom
            bottomBarViewContainer.addInteraction(bottomInteraction)
        }
    }

    func updateBottomBarViewLayout() {
        bottomBarViewConstraints.forEach { $0.isActive = false }
        bottomBarViewConstraints.removeAll()
        bottomBarViewContainer.subviews.forEach { $0.removeFromSuperview() }

        guard let bottomBarView else {
            bottomBarViewContainer.isHidden = true
            return
        }

        bottomBarViewContainer.isHidden = false
        bottomBarViewContainer.addSubview(bottomBarView)
        bottomBarView.translatesAutoresizingMaskIntoConstraints = false

        bottomBarViewConstraints = [
            bottomBarView.topAnchor.constraint(
                equalTo: bottomBarViewContainer.layoutMarginsGuide.topAnchor
            ),
            bottomBarView.leadingAnchor.constraint(
                equalTo: bottomBarViewContainer.layoutMarginsGuide.leadingAnchor
            ),
            bottomBarView.bottomAnchor.constraint(
                equalTo: bottomBarViewContainer.layoutMarginsGuide.bottomAnchor
            ),
            bottomBarView.trailingAnchor.constraint(
                equalTo: bottomBarViewContainer.layoutMarginsGuide.trailingAnchor
            ),
        ]
        NSLayoutConstraint.activate(bottomBarViewConstraints)
    }

    func updateBottomBarView() {
        guard isViewLoaded else { return }
        updateBottomBarViewLayout()
        updateCollectionViewInsetsForBars()
        view.setNeedsLayout()
    }
}
