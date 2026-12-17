//
//  PopoversScreen.swift
//  SampleApp
//
//  Every kind of popover-style presentation, in UIKit and SwiftUI, for checking how
//  replay captures and masks them. From iOS 26 several of these show as popovers on
//  iPhone too, and on iOS 27 their content sits inside the glass chrome. Each one
//  shows the same recognizable text, so an unmasked leak is easy to spot.
//

import SwiftUI
import UIKit

private enum PopoverText {
    static let title = "Popover title"
    static let message = "Card 4111 1111 1111 1111"
}

struct PopoversScreen: View {
    private enum Framework: String, CaseIterable {
        case uiKit = "UIKit"
        case swiftUI = "SwiftUI"
    }

    @State private var framework: Framework = .uiKit

    var body: some View {
        VStack(spacing: 0) {
            Picker("Framework", selection: $framework) {
                ForEach(Framework.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .padding()

            switch framework {
                case .uiKit: UIKitPopoversScreen()
                case .swiftUI: SwiftUIPopoversList()
            }
        }
        .navigationTitle("Popovers")
    }
}

// MARK: - SwiftUI

private struct SwiftUIPopoversList: View {
    @State private var showAlert = false
    @State private var showDialog = false
    @State private var showPopover = false
    @State private var showSheet = false
    @State private var date = Date()
    @State private var color = Color.orange

    var body: some View {
        List {
            Section("Alerts") {
                Button("Alert") { showAlert = true }
                    .alert(PopoverText.title, isPresented: $showAlert) {
                        Button("OK") {}
                        Button("Delete", role: .destructive) {}
                    } message: {
                        Text(PopoverText.message)
                    }

                Button("Confirmation dialog") { showDialog = true }
                    .confirmationDialog(PopoverText.title, isPresented: $showDialog, titleVisibility: .visible) {
                        Button("OK") {}
                        Button("Delete", role: .destructive) {}
                    } message: {
                        Text(PopoverText.message)
                    }
            }

            Section("Popovers") {
                Button("Popover") { showPopover = true }
                    .popover(isPresented: $showPopover) { popoverContent }

                Menu("Menu") {
                    Button(PopoverText.title) {}
                    Button(PopoverText.message) {}
                    Button("Delete", role: .destructive) {}
                }

                DatePicker("Compact date picker", selection: $date)
                    .datePickerStyle(.compact)

                ColorPicker("Color picker", selection: $color)

                if #available(iOS 16.0, *) {
                    ShareLink("Share link", item: PopoverText.message)
                }
            }

            Section("Not a popover (baseline)") {
                Button("Sheet") { showSheet = true }
                    .sheet(isPresented: $showSheet) { popoverContent }
            }
        }
    }

    @ViewBuilder private var popoverContent: some View {
        let content = VStack(alignment: .leading, spacing: 8) {
            Text(PopoverText.title).font(.headline)
            Text(PopoverText.message)
        }
        .padding()

        if #available(iOS 16.4, *) {
            // Without this a popover adapts into a sheet on iPhone.
            content.presentationCompactAdaptation(.popover)
        } else {
            content
        }
    }
}

// MARK: - UIKit

private struct UIKitPopoversScreen: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> UIKitPopoversVC { UIKitPopoversVC() }
    func updateUIViewController(_ vc: UIKitPopoversVC, context: Context) {}
}

final class UIKitPopoversVC: UIViewController, UIPopoverPresentationControllerDelegate {
    private let stack = UIStackView()

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemGroupedBackground

        let scroll = UIScrollView()
        scroll.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(scroll)
        stack.axis = .vertical
        stack.spacing = 12
        stack.translatesAutoresizingMaskIntoConstraints = false
        scroll.addSubview(stack)
        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo: view.topAnchor),
            scroll.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            scroll.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            stack.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor, constant: 8),
            stack.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor, constant: -8),
            stack.leadingAnchor.constraint(equalTo: scroll.frameLayoutGuide.leadingAnchor, constant: 20),
            stack.trailingAnchor.constraint(equalTo: scroll.frameLayoutGuide.trailingAnchor, constant: -20),
        ])

        addButton("Alert") { [weak self] in self?.presentAlert(style: .alert, from: $0) }
        addButton("Action sheet") { [weak self] in self?.presentAlert(style: .actionSheet, from: $0) }
        addButton("Popover view controller") { [weak self] in
            self?.presentPopover(self?.contentController() ?? UIViewController(), from: $0)
        }
        addButton("Popover with navigation bar") { [weak self] in
            guard let self else { return }
            let content = contentController()
            content.title = PopoverText.title
            presentPopover(UINavigationController(rootViewController: content), from: $0)
        }
        addButton("Color picker") { [weak self] in
            self?.presentPopover(UIColorPickerViewController(), from: $0)
        }
        addButton("Share sheet") { [weak self] in
            let share = UIActivityViewController(activityItems: [PopoverText.message], applicationActivities: nil)
            share.popoverPresentationController?.sourceView = $0
            self?.present(share, animated: true)
        }

        let menuButton = UIButton(type: .system)
        menuButton.setTitle("Menu", for: .normal)
        menuButton.contentHorizontalAlignment = .leading
        menuButton.showsMenuAsPrimaryAction = true
        menuButton.menu = UIMenu(
            title: PopoverText.title,
            children: [
                UIAction(title: PopoverText.message) { _ in },
                UIAction(title: "Delete", attributes: .destructive) { _ in },
            ])
        stack.addArrangedSubview(menuButton)

        // Long-press lifts a preview of the row above the menu.
        let previewRow = label("Long-press: \(PopoverText.message)")
        previewRow.isUserInteractionEnabled = true
        previewRow.addInteraction(UIContextMenuInteraction(delegate: self))
        stack.addArrangedSubview(previewRow)

        let datePicker = UIDatePicker()
        datePicker.preferredDatePickerStyle = .compact
        let dateRow = UIStackView(arrangedSubviews: [label("Compact date picker"), datePicker])
        dateRow.spacing = 8
        stack.addArrangedSubview(dateRow)
    }

    private func label(_ text: String) -> UILabel {
        let label = UILabel()
        label.text = text
        return label
    }

    private func addButton(_ title: String, action: @escaping (UIView) -> Void) {
        let button = UIButton(type: .system)
        button.setTitle(title, for: .normal)
        button.contentHorizontalAlignment = .leading
        button.addAction(UIAction { [weak button] _ in button.map(action) }, for: .touchUpInside)
        stack.addArrangedSubview(button)
    }

    private func contentController() -> UIViewController {
        let vc = UIViewController()
        vc.view.backgroundColor = .clear
        let title = label(PopoverText.title)
        title.font = .preferredFont(forTextStyle: .headline)
        let column = UIStackView(arrangedSubviews: [title, label(PopoverText.message)])
        column.axis = .vertical
        column.spacing = 8
        column.translatesAutoresizingMaskIntoConstraints = false
        vc.view.addSubview(column)
        NSLayoutConstraint.activate([
            column.topAnchor.constraint(equalTo: vc.view.safeAreaLayoutGuide.topAnchor, constant: 16),
            column.leadingAnchor.constraint(equalTo: vc.view.leadingAnchor, constant: 16),
            column.trailingAnchor.constraint(equalTo: vc.view.trailingAnchor, constant: -16),
        ])
        vc.preferredContentSize = CGSize(width: 300, height: 120)
        return vc
    }

    private func presentAlert(style: UIAlertController.Style, from source: UIView) {
        let alert = UIAlertController(title: PopoverText.title, message: PopoverText.message, preferredStyle: style)
        alert.addAction(UIAlertAction(title: "OK", style: .default))
        alert.addAction(UIAlertAction(title: "Delete", style: .destructive))
        if style == .actionSheet {
            alert.addAction(UIAlertAction(title: "Cancel", style: .cancel))
            alert.popoverPresentationController?.sourceView = source
        }
        present(alert, animated: true)
    }

    private func presentPopover(_ vc: UIViewController, from source: UIView) {
        vc.modalPresentationStyle = .popover
        vc.popoverPresentationController?.sourceView = source
        vc.popoverPresentationController?.delegate = self
        present(vc, animated: true)
    }

    // Keep popovers as popovers on iPhone instead of adapting them into sheets.
    func adaptivePresentationStyle(for controller: UIPresentationController, traitCollection: UITraitCollection)
        -> UIModalPresentationStyle
    {
        .none
    }
}

extension UIKitPopoversVC: UIContextMenuInteractionDelegate {
    func contextMenuInteraction(
        _ interaction: UIContextMenuInteraction, configurationForMenuAtLocation location: CGPoint
    ) -> UIContextMenuConfiguration? {
        UIContextMenuConfiguration(identifier: nil, previewProvider: nil) { _ in
            UIMenu(children: [
                UIAction(title: "Copy") { _ in },
                UIAction(title: "Delete", attributes: .destructive) { _ in },
            ])
        }
    }
}
