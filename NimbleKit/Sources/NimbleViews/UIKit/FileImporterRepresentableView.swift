//
//  FileImporterRepresentableView.swift
//  Feather Duo
//
//  Native modal UIDocumentPickerViewController presenter for iPhone Duo (iOS 27.2).
//  Presents UIDocumentPickerViewController directly via UIViewController.present(_:animated:)
//  instead of embedding DOCRemoteViewController inside a SwiftUI .sheet UIHostingController,
//  eliminating blank-screen XPC timeouts, menu-dismissal races, and dynamic-UTI stalls.
//

import SwiftUI
import UIKit
import UniformTypeIdentifiers

// MARK: - Native Modal Presenter (Fixes iPhone Duo DOCRemoteViewController blank/crash)

@MainActor
public final class DuoDocumentPickerPresenter: NSObject, UIDocumentPickerDelegate, UIAdaptivePresentationControllerDelegate {
	public static let shared = DuoDocumentPickerPresenter()
	
	private var activeOnPicked: (([URL]) -> Void)?
	private var activeOnDismiss: (() -> Void)?
	private weak var activePicker: UIDocumentPickerViewController?
	private var isPresentingOrScheduled = false
	
	private override init() {
		super.init()
	}
	
	public func present(
		allowedContentTypes: [UTType],
		allowsMultipleSelection: Bool = false,
		onPicked: @escaping ([URL]) -> Void,
		onDismiss: @escaping () -> Void
	) {
		// Prevent overlapping presentations if tapped rapidly
		guard !isPresentingOrScheduled, activePicker == nil else {
			return
		}
		isPresentingOrScheduled = true
		
		// Yield briefly so any triggering UIMenu / button highlight transition finishes cleanly
		// before attaching the out-of-process DOCRemoteViewController.
		DispatchQueue.main.asyncAfter(deadline: .now() + 0.14) { [weak self] in
			self?._attemptPresent(
				allowedContentTypes: allowedContentTypes,
				allowsMultipleSelection: allowsMultipleSelection,
				onPicked: onPicked,
				onDismiss: onDismiss,
				remainingRetries: 4
			)
		}
	}
	
	private func _attemptPresent(
		allowedContentTypes: [UTType],
		allowsMultipleSelection: Bool,
		onPicked: @escaping ([URL]) -> Void,
		onDismiss: @escaping () -> Void,
		remainingRetries: Int
	) {
		guard let presenter = _topViewController() else {
			if remainingRetries > 0 {
				DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in
					self?._attemptPresent(
						allowedContentTypes: allowedContentTypes,
						allowsMultipleSelection: allowsMultipleSelection,
						onPicked: onPicked,
						onDismiss: onDismiss,
						remainingRetries: remainingRetries - 1
					)
				}
			} else {
				isPresentingOrScheduled = false
				onDismiss()
			}
			return
		}
		
		// If the presenting controller is mid-transition (e.g. menu or sheet animating),
		// wait for the transition coordinator instead of colliding with DOCRemoteViewController.
		if presenter.isBeingPresented || presenter.isBeingDismissed || presenter.transitionCoordinator != nil {
			if let coordinator = presenter.transitionCoordinator {
				coordinator.animate(alongsideTransition: nil) { [weak self] _ in
					DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
						self?._attemptPresent(
							allowedContentTypes: allowedContentTypes,
							allowsMultipleSelection: allowsMultipleSelection,
							onPicked: onPicked,
							onDismiss: onDismiss,
							remainingRetries: max(0, remainingRetries - 1)
						)
					}
				}
				return
			} else if remainingRetries > 0 {
				DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in
					self?._attemptPresent(
						allowedContentTypes: allowedContentTypes,
						allowsMultipleSelection: allowsMultipleSelection,
						onPicked: onPicked,
						onDismiss: onDismiss,
						remainingRetries: remainingRetries - 1
					)
				}
				return
			}
		}
		
		let resolvedTypes = _normalizeContentTypes(allowedContentTypes)
		let picker = UIDocumentPickerViewController(forOpeningContentTypes: resolvedTypes, asCopy: true)
		picker.delegate = self
		picker.allowsMultipleSelection = allowsMultipleSelection
		picker.shouldShowFileExtensions = true
		picker.modalPresentationStyle = .automatic
		picker.presentationController?.delegate = self
		
		self.activeOnPicked = onPicked
		self.activeOnDismiss = onDismiss
		self.activePicker = picker
		self.isPresentingOrScheduled = false
		
		presenter.present(picker, animated: true)
	}
	
	/// Ensures dynamic/unregistered UTIs (like .ipa, .tipa, .dylib, .deb, .mobileprovision)
	/// never stall DocumentManagerUICore XPC filtering on iOS 26/27 & iPhone Duo.
	private func _normalizeContentTypes(_ types: [UTType]) -> [UTType] {
		var result: [UTType] = []
		var needsGenericFallback = false
		
		for type in types {
			if type.isDynamic {
				needsGenericFallback = true
			}
			if !result.contains(type) {
				result.append(type)
			}
		}
		
		if result.isEmpty || needsGenericFallback {
			// Include concrete system UTType.data and UTType.item so custom extensions
			// open instantaneously and are never greyed out across File Providers.
			if !result.contains(.data) {
				result.append(.data)
			}
			if !result.contains(.item) {
				result.append(.item)
			}
		}
		
		return result
	}
	
	private func _topViewController() -> UIViewController? {
		let scenes = UIApplication.shared.connectedScenes
			.compactMap { $0 as? UIWindowScene }
		
		let activeScene = scenes.first(where: { $0.activationState == .foregroundActive })
			?? scenes.first(where: { $0.activationState == .foregroundInactive })
			?? scenes.first
		
		guard let window = activeScene?.windows.first(where: { $0.isKeyWindow })
			?? activeScene?.windows.first(where: { !$0.isHidden })
			?? activeScene?.windows.first,
			  var top = window.rootViewController
		else {
			return nil
		}
		
		while let presented = top.presentedViewController, !presented.isBeingDismissed {
			// Do not present on top of a transient alert or context menu controller
			if presented is UIAlertController {
				break
			}
			top = presented
		}
		
		return top
	}
	
	private func _finish(urls: [URL]?) {
		let pickedHandler = activeOnPicked
		let dismissHandler = activeOnDismiss
		activeOnPicked = nil
		activeOnDismiss = nil
		activePicker = nil
		isPresentingOrScheduled = false
		
		dismissHandler?()
		if let urls {
			pickedHandler?(urls)
		}
	}
	
	// MARK: - UIDocumentPickerDelegate
	
	nonisolated public func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
		Task { @MainActor in
			self._finish(urls: urls)
		}
	}
	
	nonisolated public func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
		Task { @MainActor in
			self._finish(urls: [])
		}
	}
	
	// MARK: - UIAdaptivePresentationControllerDelegate
	
	nonisolated public func presentationControllerDidDismiss(_ presentationController: UIPresentationController) {
		Task { @MainActor in
			self._finish(urls: [])
		}
	}
}

// MARK: - SwiftUI Modifier

private struct DuoFileImporterModifier: ViewModifier {
	@Binding var isPresented: Bool
	let allowedContentTypes: [UTType]
	let allowsMultipleSelection: Bool
	let onDocumentsPicked: ([URL]) -> Void
	
	func body(content: Content) -> some View {
		content
			.onChange(of: isPresented) { presented in
				guard presented else { return }
				DuoDocumentPickerPresenter.shared.present(
					allowedContentTypes: allowedContentTypes,
					allowsMultipleSelection: allowsMultipleSelection,
					onPicked: { urls in
						onDocumentsPicked(urls)
					},
					onDismiss: {
						if isPresented {
							isPresented = false
						}
					}
				)
			}
	}
}

public extension View {
	/// Presents a native modal UIDocumentPickerViewController directly on the active window scene,
	/// avoiding SwiftUI .sheet child-embedding crashes on iPhone Duo.
	func duoFileImporter(
		isPresented: Binding<Bool>,
		allowedContentTypes: [UTType],
		allowsMultipleSelection: Bool = false,
		onDocumentsPicked: @escaping ([URL]) -> Void
	) -> some View {
		modifier(
			DuoFileImporterModifier(
				isPresented: isPresented,
				allowedContentTypes: allowedContentTypes,
				allowsMultipleSelection: allowsMultipleSelection,
				onDocumentsPicked: onDocumentsPicked
			)
		)
	}
}

// MARK: - Legacy Representable (retained for source compatibility)

public struct FileImporterRepresentableView: UIViewControllerRepresentable {
	public var allowedContentTypes: [UTType]
	public var allowsMultipleSelection: Bool = false
	public var onDocumentsPicked: ([URL]) -> Void
	
	public init(
		allowedContentTypes: [UTType],
		allowsMultipleSelection: Bool = false,
		onDocumentsPicked: @escaping ([URL]) -> Void
	) {
		self.allowedContentTypes = allowedContentTypes
		self.allowsMultipleSelection = allowsMultipleSelection
		self.onDocumentsPicked = onDocumentsPicked
	}
	
	public func makeCoordinator() -> Coordinator {
		Coordinator(onDocumentsPicked: onDocumentsPicked)
	}
	
	public func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
		var types = allowedContentTypes
		if types.contains(where: { $0.isDynamic }) || types.isEmpty {
			if !types.contains(.data) { types.append(.data) }
			if !types.contains(.item) { types.append(.item) }
		}
		let picker = UIDocumentPickerViewController(forOpeningContentTypes: types, asCopy: true)
		picker.delegate = context.coordinator
		picker.allowsMultipleSelection = allowsMultipleSelection
		picker.shouldShowFileExtensions = true
		return picker
	}
	
	public func updateUIViewController(_ uiViewController: UIDocumentPickerViewController, context: Context) {}
	
	public class Coordinator: NSObject, UIDocumentPickerDelegate {
		var onDocumentsPicked: ([URL]) -> Void
		
		init(onDocumentsPicked: @escaping ([URL]) -> Void) {
			self.onDocumentsPicked = onDocumentsPicked
		}
		
		public func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
			onDocumentsPicked(urls)
		}
		
		public func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
			onDocumentsPicked([])
		}
	}
}
