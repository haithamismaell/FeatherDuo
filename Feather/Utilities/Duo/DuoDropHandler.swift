//
//  DuoDropHandler.swift
//  Feather Duo
//
//  Full-screen Split View drag & drop for iPhone Duo (iOS 27.2).
//  Proxies UICollectionView.dropDelegate (so SwiftUI List / UpdateCoalescingCollectionView
//  accepts external file drops across 100% of the screen while preserving local drags),
//  paired with SwiftUI DropDelegate and window-level UIKit UIDropInteraction.
//

import SwiftUI
import UIKit
import UniformTypeIdentifiers

@MainActor
final class DuoDropState: ObservableObject {
	static let shared = DuoDropState()
	
	@Published var isTargeted: Bool = false
	@Published var toastMessage: String? = nil
	
	private var toastDismissTask: Task<Void, Never>?
	private var targetWatchdogTask: Task<Void, Never>?
	
	private init() {}
	
	func markTargeted() {
		if !isTargeted {
			withAnimation(.snappy(duration: 0.18)) {
				isTargeted = true
			}
		}
		targetWatchdogTask?.cancel()
		targetWatchdogTask = Task { @MainActor in
			try? await Task.sleep(nanoseconds: 1_500_000_000)
			if !Task.isCancelled && isTargeted {
				clearTargeted()
			}
		}
	}
	
	func clearTargeted() {
		targetWatchdogTask?.cancel()
		targetWatchdogTask = nil
		if isTargeted {
			withAnimation(.easeOut(duration: 0.14)) {
				isTargeted = false
			}
		}
	}
	
	func showToast(_ text: String) {
		toastDismissTask?.cancel()
		withAnimation(.snappy) {
			toastMessage = text
		}
		toastDismissTask = Task { @MainActor in
			try? await Task.sleep(nanoseconds: 2_800_000_000)
			if !Task.isCancelled {
				withAnimation(.easeOut) {
					toastMessage = nil
				}
			}
		}
	}
}

// MARK: - Provider Deduplicator

private final class DuoDropDeduplicator: @unchecked Sendable {
	static let shared = DuoDropDeduplicator()
	private let lock = NSLock()
	private var recentProviderIDs: [ObjectIdentifier: Date] = [:]
	
	func claim(_ provider: NSItemProvider) -> Bool {
		let id = ObjectIdentifier(provider)
		let now = Date()
		lock.lock()
		defer { lock.unlock() }
		recentProviderIDs = recentProviderIDs.filter { now.timeIntervalSince($0.value) < 5.0 }
		if recentProviderIDs[id] != nil {
			return false
		}
		recentProviderIDs[id] = now
		return true
	}
}

// MARK: - SwiftUI DropDelegate (Covers Rows, Empty States, Inspector, ScrollViews & Tabs)

struct DuoSwiftUIDropDelegate: DropDelegate {
	static let shared = DuoSwiftUIDropDelegate()
	static let acceptedTypes: [UTType] = [.item, .data, .fileURL, .ipa, .tipa]
	
	func validateDrop(info: DropInfo) -> Bool {
		true
	}
	
	func dropEntered(info: DropInfo) {
		Task { @MainActor in
			DuoDropState.shared.markTargeted()
		}
	}
	
	func dropUpdated(info: DropInfo) -> DropProposal? {
		Task { @MainActor in
			DuoDropState.shared.markTargeted()
		}
		return DropProposal(operation: .copy)
	}
	
	func dropExited(info: DropInfo) {
		Task { @MainActor in
			DuoDropState.shared.clearTargeted()
		}
	}
	
	func performDrop(info: DropInfo) -> Bool {
		Task { @MainActor in
			DuoDropState.shared.clearTargeted()
		}
		var providers = info.itemProviders(for: [.item])
		if providers.isEmpty {
			providers = info.itemProviders(for: Self.acceptedTypes)
		}
		guard !providers.isEmpty else { return false }
		DuoWindowDropManager.importProviders(providers)
		return true
	}
}

// MARK: - UICollectionView Drop Proxy (Unblocks SwiftUI List Full-Screen Drops)

/// Wraps SwiftUI List's internal `UpdateCoalescingCollectionView.dropDelegate`.
/// External drops (Files / Safari / Telegram / Mail in Split View) are handled directly
/// across 100% of the List area; local in-app drags forward untouched to SwiftUI's delegate.
@MainActor
final class DuoCollectionDropProxy: NSObject, UICollectionViewDropDelegate {
	weak var originalDelegate: (any UICollectionViewDropDelegate)?
	
	init(originalDelegate: (any UICollectionViewDropDelegate)?) {
		self.originalDelegate = originalDelegate
		super.init()
	}
	
	private func _isExternalDrop(_ session: any UIDropSession) -> Bool {
		session.localDragSession == nil && !session.items.isEmpty
	}
	
	func collectionView(_ collectionView: UICollectionView, canHandle session: any UIDropSession) -> Bool {
		if _isExternalDrop(session) {
			return true
		}
		return originalDelegate?.collectionView?(collectionView, canHandle: session) ?? false
	}
	
	func collectionView(_ collectionView: UICollectionView, dropSessionDidEnter session: any UIDropSession) {
		if _isExternalDrop(session) {
			DuoDropState.shared.markTargeted()
			return
		}
		originalDelegate?.collectionView?(collectionView, dropSessionDidEnter: session)
	}
	
	func collectionView(
		_ collectionView: UICollectionView,
		dropSessionDidUpdate session: any UIDropSession,
		withDestinationIndexPath destinationIndexPath: IndexPath?
	) -> UICollectionViewDropProposal {
		if _isExternalDrop(session) {
			DuoDropState.shared.markTargeted()
			return UICollectionViewDropProposal(operation: .copy)
		}
		return originalDelegate?.collectionView?(
			collectionView,
			dropSessionDidUpdate: session,
			withDestinationIndexPath: destinationIndexPath
		) ?? UICollectionViewDropProposal(operation: .cancel)
	}
	
	func collectionView(_ collectionView: UICollectionView, dropSessionDidExit session: any UIDropSession) {
		if _isExternalDrop(session) {
			DuoDropState.shared.clearTargeted()
			return
		}
		originalDelegate?.collectionView?(collectionView, dropSessionDidExit: session)
	}
	
	func collectionView(_ collectionView: UICollectionView, dropSessionDidEnd session: any UIDropSession) {
		if _isExternalDrop(session) {
			DuoDropState.shared.clearTargeted()
			return
		}
		originalDelegate?.collectionView?(collectionView, dropSessionDidEnd: session)
	}
	
	func collectionView(_ collectionView: UICollectionView, performDropWith coordinator: any UICollectionViewDropCoordinator) {
		if _isExternalDrop(coordinator.session) {
			let providers = coordinator.session.items.map(\.itemProvider)
			DuoDropState.shared.clearTargeted()
			DuoWindowDropManager.importProviders(providers)
			return
		}
		originalDelegate?.collectionView(collectionView, performDropWith: coordinator)
	}
}

// MARK: - Window-Level UIKit Drop Manager + CollectionView Hook

@MainActor
final class DuoWindowDropManager: NSObject, UIDropInteractionDelegate {
	static let shared = DuoWindowDropManager()
	
	private var installedViews = NSHashTable<UIView>.weakObjects()
	private var collectionProxies = NSMapTable<UICollectionView, DuoCollectionDropProxy>.weakToStrongObjects()
	
	private override init() {
		super.init()
	}
	
	func installOnActiveWindows() {
		for scene in UIApplication.shared.connectedScenes {
			guard let windowScene = scene as? UIWindowScene else { continue }
			for window in windowScene.windows {
				install(in: window)
			}
		}
	}
	
	func install(in window: UIWindow) {
		_installInteraction(on: window)
		if let rootView = window.rootViewController?.view {
			_installInteraction(on: rootView)
		}
		_wrapCollectionViews(in: window)
	}
	
	private func _installInteraction(on view: UIView) {
		guard !installedViews.contains(view) else { return }
		let interaction = UIDropInteraction(delegate: self)
		interaction.allowsSimultaneousDropSessions = true
		view.addInteraction(interaction)
		installedViews.add(view)
	}
	
	private func _wrapCollectionViews(in view: UIView) {
		if let collectionView = view as? UICollectionView {
			if !(collectionView.dropDelegate is DuoCollectionDropProxy) {
				let proxy = DuoCollectionDropProxy(originalDelegate: collectionView.dropDelegate)
				collectionProxies.setObject(proxy, forKey: collectionView)
				collectionView.dropDelegate = proxy
			}
		}
		for subview in view.subviews {
			_wrapCollectionViews(in: subview)
		}
	}
	
	// MARK: - UIDropInteractionDelegate
	
	func dropInteraction(_ interaction: UIDropInteraction, canHandle session: any UIDropSession) -> Bool {
		session.localDragSession == nil && !session.items.isEmpty
	}
	
	func dropInteraction(_ interaction: UIDropInteraction, sessionDidEnter session: any UIDropSession) {
		DuoDropState.shared.markTargeted()
	}
	
	func dropInteraction(_ interaction: UIDropInteraction, sessionDidUpdate session: any UIDropSession) -> UIDropProposal {
		DuoDropState.shared.markTargeted()
		return UIDropProposal(operation: .copy)
	}
	
	func dropInteraction(_ interaction: UIDropInteraction, sessionDidExit session: any UIDropSession) {
		DuoDropState.shared.clearTargeted()
	}
	
	func dropInteraction(_ interaction: UIDropInteraction, sessionDidEnd session: any UIDropSession) {
		DuoDropState.shared.clearTargeted()
	}
	
	func dropInteraction(_ interaction: UIDropInteraction, performDrop session: any UIDropSession) {
		let providers = session.items.map(\.itemProvider)
		DuoDropState.shared.clearTargeted()
		Self.importProviders(providers)
	}
	
	// MARK: - Multi-Tier File Loader (Zero-RAM-Buffer for >100MB IPAs, Deduplicated)
	
	nonisolated static func importProviders(_ providers: [NSItemProvider]) {
		for provider in providers {
			guard DuoDropDeduplicator.shared.claim(provider) else { continue }
			importProvider(provider)
		}
	}
	
	private nonisolated static func importProvider(_ provider: NSItemProvider) {
		if let name = provider.suggestedName, !name.isEmpty {
			Task { @MainActor in
				DuoDropState.shared.showToast("Loading \(name)…")
			}
		}
		
		// Prioritize concrete file/IPA/archive UTIs ahead of public.data so iOS never
		// buffers a >100MB IPA into RAM over XPC before writing it to disk.
		var candidates: [String] = []
		let registered = provider.registeredTypeIdentifiers
		let deferredGeneric = Set([UTType.data.identifier, UTType.content.identifier])
		for id in registered where !deferredGeneric.contains(id) {
			if !candidates.contains(id) {
				candidates.append(id)
			}
		}
		for fallback in [UTType.fileURL.identifier, UTType.item.identifier, UTType.zip.identifier] {
			if !candidates.contains(fallback) && provider.hasItemConformingToTypeIdentifier(fallback) {
				candidates.append(fallback)
			}
		}
		for id in registered where deferredGeneric.contains(id) {
			if !candidates.contains(id) {
				candidates.append(id)
			}
		}
		if !candidates.contains(UTType.data.identifier) && provider.hasItemConformingToTypeIdentifier(UTType.data.identifier) {
			candidates.append(UTType.data.identifier)
		}
		
		// Try loadInPlaceFileRepresentation first (zero memory spike & APFS CoW clone for huge IPAs),
		// falling back to loadFileRepresentation only if in-place access fails.
		_loadNextCandidate(provider: provider, candidates: candidates, index: 0, preferInPlace: true)
	}
	
	private nonisolated static func _loadNextCandidate(
		provider: NSItemProvider,
		candidates: [String],
		index: Int,
		preferInPlace: Bool
	) {
		guard index < candidates.count else {
			if preferInPlace {
				_loadNextCandidate(provider: provider, candidates: candidates, index: 0, preferInPlace: false)
				return
			}
			// Final fallback: loadObject(ofClass: URL.self)
			if provider.canLoadObject(ofClass: URL.self) {
				_ = provider.loadObject(ofClass: URL.self) { url, _ in
					guard let url else {
						Task { @MainActor in
							DuoDropState.shared.showToast("Could not read dropped file")
						}
						return
					}
					DispatchQueue.global(qos: .userInitiated).async {
						autoreleasepool {
							let scoped = url.startAccessingSecurityScopedResource()
							defer { if scoped { url.stopAccessingSecurityScopedResource() } }
							_stageAndRoute(sourceURL: url, suggestedName: provider.suggestedName, canMoveDirectly: false)
						}
					}
				}
			} else {
				Task { @MainActor in
					DuoDropState.shared.showToast("Could not read dropped file")
				}
			}
			return
		}
		
		let typeID = candidates[index]
		if preferInPlace {
			_ = provider.loadInPlaceFileRepresentation(forTypeIdentifier: typeID) { fileURL, isInPlace, _ in
				guard let fileURL else {
					_loadNextCandidate(provider: provider, candidates: candidates, index: index + 1, preferInPlace: true)
					return
				}
				// IMPORTANT: NSItemProvider deletes non-in-place temp files as soon as this closure returns,
				// so perform the APFS move/clone synchronously here inside an autoreleasepool.
				autoreleasepool {
					let scoped = isInPlace ? fileURL.startAccessingSecurityScopedResource() : false
					defer { if scoped { fileURL.stopAccessingSecurityScopedResource() } }
					_stageAndRoute(sourceURL: fileURL, suggestedName: provider.suggestedName, canMoveDirectly: !isInPlace)
				}
			}
		} else {
			_ = provider.loadFileRepresentation(forTypeIdentifier: typeID) { tempURL, _ in
				guard let tempURL else {
					_loadNextCandidate(provider: provider, candidates: candidates, index: index + 1, preferInPlace: false)
					return
				}
				autoreleasepool {
					_stageAndRoute(sourceURL: tempURL, suggestedName: provider.suggestedName, canMoveDirectly: true)
				}
			}
		}
	}
	
	private nonisolated static func _stageAndRoute(sourceURL: URL, suggestedName: String?, canMoveDirectly: Bool) {
		let fm = FileManager.default
		var fileName = sourceURL.lastPathComponent
		var ext = sourceURL.pathExtension.lowercased()
		
		// If temp file lacks an extension, preserve extension from provider.suggestedName
		if ext.isEmpty, let suggested = suggestedName, !suggested.isEmpty {
			let suggestedExt = (suggested as NSString).pathExtension.lowercased()
			if !suggestedExt.isEmpty {
				ext = suggestedExt
				fileName = suggested
			}
		}
		
		let copyDir = fm.temporaryDirectory.appendingPathComponent("FeatherDrop_\(UUID().uuidString)", isDirectory: true)
		do {
			try fm.createDirectory(at: copyDir, withIntermediateDirectories: true)
			let stagedURL = copyDir.appendingPathComponent(fileName)
			if canMoveDirectly {
				// Instant 0-byte rename for temporary provider copies (no 100MB+ extra disk copy)
				do {
					try fm.moveItem(at: sourceURL, to: stagedURL)
				} catch {
					try fm.copyItem(at: sourceURL, to: stagedURL)
				}
			} else {
				// Coordinated read + APFS clone for in-place File Provider URLs
				var coordError: NSError?
				var copyError: Error?
				let coordinator = NSFileCoordinator()
				coordinator.coordinate(readingItemAt: sourceURL, options: [], error: &coordError) { readableURL in
					do {
						try fm.copyItem(at: readableURL, to: stagedURL)
					} catch {
						copyError = error
					}
				}
				if let copyError {
					throw copyError
				}
				if !fm.fileExists(atPath: stagedURL.path) {
					try fm.copyItem(at: sourceURL, to: stagedURL)
				}
			}
			
			Task { @MainActor in
				DuoDropState.shared.clearTargeted()
				switch ext {
				case "ipa", "tipa":
					// Use "FeatherManualDownload" prefix so DownloadHeaderView displays live unpack progress
					let id = "FeatherManualDownload_Drop_\(UUID().uuidString)"
					let dl = DownloadManager.shared.startArchive(from: stagedURL, id: id)
					try? DownloadManager.shared.handlePachageFile(url: stagedURL, dl: dl) {
						try? FileManager.default.removeItem(at: copyDir)
					}
					DuoDropState.shared.showToast("Importing \(fileName)")
				case "dylib", "deb":
					let savedVaultURL = DuoTweakVault.shared.saveToVault(from: stagedURL)
					NotificationCenter.default.post(name: .duoTweakDropped, object: savedVaultURL ?? stagedURL)
					DuoDropState.shared.showToast("Saved tweak: \(fileName)")
					try? fm.removeItem(at: copyDir)
				default:
					DuoDropState.shared.showToast("Unsupported file: .\(ext.isEmpty ? "unknown" : ext)")
					try? fm.removeItem(at: copyDir)
				}
			}
		} catch {
			try? fm.removeItem(at: copyDir)
			Task { @MainActor in
				DuoDropState.shared.showToast("Drop copy failed: \(error.localizedDescription)")
			}
		}
	}
}

// MARK: - Zero-Size UIKit Hook (Wraps newly created List/UICollectionViews on layout/fold/tab changes)

private struct DuoCollectionDropHook: UIViewRepresentable {
	func makeUIView(context: Context) -> _HookView {
		_HookView()
	}
	
	func updateUIView(_ uiView: _HookView, context: Context) {
		uiView.installIfNeeded()
	}
	
	final class _HookView: UIView {
		override init(frame: CGRect) {
			super.init(frame: frame)
			isUserInteractionEnabled = false
			isHidden = true
		}
		
		required init?(coder: NSCoder) { nil }
		
		override func didMoveToWindow() {
			super.didMoveToWindow()
			installIfNeeded()
		}
		
		func installIfNeeded() {
			guard let window else { return }
			DuoWindowDropManager.shared.install(in: window)
			DispatchQueue.main.async { [weak window] in
				guard let window else { return }
				DuoWindowDropManager.shared.install(in: window)
			}
		}
	}
}

// MARK: - SwiftUI Root Hook & Overlay

private struct DuoSplitViewDropModifier: ViewModifier {
	@ObservedObject private var state = DuoDropState.shared
	
	func body(content: Content) -> some View {
		content
			.onDrop(of: DuoSwiftUIDropDelegate.acceptedTypes, delegate: DuoSwiftUIDropDelegate.shared)
			.background(DuoCollectionDropHook())
			.onAppear {
				DuoWindowDropManager.shared.installOnActiveWindows()
			}
			.onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in
				DuoWindowDropManager.shared.installOnActiveWindows()
				DuoDropState.shared.clearTargeted()
			}
			.onReceive(NotificationCenter.default.publisher(for: UIScene.didActivateNotification)) { _ in
				DuoWindowDropManager.shared.installOnActiveWindows()
			}
			.overlay {
				if state.isTargeted {
					ZStack {
						Color.accentColor.opacity(0.10)
							.ignoresSafeArea()
						VStack(spacing: 12) {
							Image(systemName: "square.and.arrow.down.on.square.fill")
								.font(.system(size: 42))
								.foregroundStyle(Color.accentColor)
							Text("Drop to Import into Feather Duo")
								.font(.headline)
							Text(".ipa, .tipa, .dylib, or .deb")
								.font(.caption)
								.foregroundStyle(.secondary)
						}
						.padding(.horizontal, 28)
						.padding(.vertical, 22)
						.duoLiquidGlassSurface(cornerRadius: 26)
					}
					.allowsHitTesting(false)
					.transition(.opacity)
				}
			}
			.overlay(alignment: .bottom) {
				if let msg = state.toastMessage {
					Label(msg, systemImage: "checkmark.circle.fill")
						.font(.subheadline.weight(.semibold))
						.foregroundStyle(.primary)
						.padding(.horizontal, 16)
						.padding(.vertical, 10)
						.duoLiquidGlassCapsule()
						.shadow(color: .black.opacity(0.15), radius: 10, y: 4)
						.padding(.bottom, 22)
						.transition(.move(edge: .bottom).combined(with: .opacity))
				}
			}
	}
}

extension View {
	/// Root window drop target + full-screen glass drop overlay & toast.
	func duoDropTarget() -> some View {
		modifier(DuoSplitViewDropModifier())
	}
	
	/// Attaches SwiftUI DropDelegate + UICollectionView drop proxy hook directly to
	/// scrollable/list/inspector/row subviews so dropping anywhere on screen works.
	func duoScreenDropTarget() -> some View {
		self
			.onDrop(of: DuoSwiftUIDropDelegate.acceptedTypes, delegate: DuoSwiftUIDropDelegate.shared)
			.background(DuoCollectionDropHook())
	}
}
