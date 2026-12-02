//
//  SafariRepresentableView.swift
//  Feather Duo
//
//  Native modal SFSafariViewController presenter for iPhone Duo (iOS 27.2).
//  Presents SFSafariViewController directly on the active UIWindowScene instead of
//  nesting SFBrowserRemoteViewController inside a SwiftUI .sheet over a custom detent sheet.
//

import SwiftUI
import UIKit
import SafariServices

@MainActor
public final class DuoSafariPresenter: NSObject, SFSafariViewControllerDelegate, UIAdaptivePresentationControllerDelegate {
	public static let shared = DuoSafariPresenter()
	
	private weak var activeSafari: SFSafariViewController?
	private var activeOnDismiss: (() -> Void)?
	
	private override init() {
		super.init()
	}
	
	public func present(url: URL, onDismiss: @escaping () -> Void) {
		guard activeSafari == nil else { return }
		
		DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { [weak self] in
			guard let self, self.activeSafari == nil else { return }
			guard let presenter = self._topViewController() else {
				onDismiss()
				return
			}
			
			let safari = SFSafariViewController(url: url)
			safari.delegate = self
			safari.modalPresentationStyle = .pageSheet
			safari.presentationController?.delegate = self
			
			self.activeSafari = safari
			self.activeOnDismiss = onDismiss
			presenter.present(safari, animated: true)
		}
	}
	
	public func dismissIfPresented() {
		guard let safari = activeSafari else { return }
		let onDismiss = activeOnDismiss
		activeSafari = nil
		activeOnDismiss = nil
		
		if safari.presentingViewController != nil && !safari.isBeingDismissed {
			safari.dismiss(animated: true) {
				onDismiss?()
			}
		} else {
			onDismiss?()
		}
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
			if presented is UIAlertController { break }
			top = presented
		}
		
		return top
	}
	
	private func _didDismiss() {
		let onDismiss = activeOnDismiss
		activeSafari = nil
		activeOnDismiss = nil
		onDismiss?()
	}
	
	nonisolated public func safariViewControllerDidFinish(_ controller: SFSafariViewController) {
		Task { @MainActor in
			self._didDismiss()
		}
	}
	
	nonisolated public func presentationControllerDidDismiss(_ presentationController: UIPresentationController) {
		Task { @MainActor in
			self._didDismiss()
		}
	}
}

private struct DuoSafariSheetModifier: ViewModifier {
	@Binding var isPresented: Bool
	let url: URL
	
	func body(content: Content) -> some View {
		content
			.onChange(of: isPresented) { presented in
				if presented {
					DuoSafariPresenter.shared.present(url: url) {
						if isPresented {
							isPresented = false
						}
					}
				} else {
					DuoSafariPresenter.shared.dismissIfPresented()
				}
			}
			.onDisappear {
				if isPresented {
					DuoSafariPresenter.shared.dismissIfPresented()
				}
			}
	}
}

public extension View {
	func duoSafariSheet(isPresented: Binding<Bool>, url: URL) -> some View {
		modifier(DuoSafariSheetModifier(isPresented: isPresented, url: url))
	}
}

public struct SafariRepresentableView: UIViewControllerRepresentable {
	public let url: URL
	
	public init(url: URL) {
		self.url = url
	}
	
	public func makeUIViewController(context: Context) -> SFSafariViewController {
		SFSafariViewController(url: url)
	}
	
	public func updateUIViewController(_ uiViewController: SFSafariViewController, context: Context) {}
}
