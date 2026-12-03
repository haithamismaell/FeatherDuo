//
//  DuoDropHandler.swift
//  Feather Duo
//
//  Full-screen Split View & cross-app drag & drop for iPhone Duo (iOS 27.2).
//  Uses pure UIKit drop handling (DuoCollectionDropProxy for List/UICollectionView +
//  DuoWindowDropManager on UIWindow for empty states, Inspector, toolbars, and tabs),
//  paired with DuoFileCoordinatorGuard.m to prevent iOS 27.2.1 Foundation nil-intent crashes.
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
	private var lastWatchdogReset: CFAbsoluteTime = 0
	
	private init() {}
	
	func markTargeted() {
		let now = CFAbsoluteTimeGetCurrent()
		if !isTargeted {
			withAnimation(.snappy(duration: 0.18)) {
				isTargeted = true
			}
			lastWatchdogReset = 0
		}
		guard (now - lastWatchdogReset) >= 0.25 else { return }
		lastWatchdogReset = now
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
		lastWatchdogReset = 0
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
			try? await Task.sleep(nanoseconds: 3_200_000_000)
			if !Task.isCancelled {
				withAnimation(.easeOut) {
					toastMessage = nil
				}
			}
		}
	}
}

// MARK: - UICollectionView Drop Proxy (Unblocks SwiftUI List Full-Screen Drops)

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
			DuoDropState.shared.clearTargeted()
			DuoWindowDropManager.shared.beginDropSynchronously(items: coordinator.session.items)
			return
		}
		originalDelegate?.collectionView(collectionView, performDropWith: coordinator)
	}
}

// MARK: - Window-Level UIKit Drop Manager

@MainActor
final class DuoWindowDropManager: NSObject, UIDropInteractionDelegate {
	static let shared = DuoWindowDropManager()
	
	private var installedWindows = NSHashTable<UIWindow>.weakObjects()
	private var collectionProxies = NSMapTable<UICollectionView, DuoCollectionDropProxy>.weakToStrongObjects()
	private var recentSessionItems = NSHashTable<UIDragItem>.weakObjects()
	
	private override init() {
		super.init()
	}
	
	func installOnActiveWindows() {
		guard !DuoDropState.shared.isTargeted else { return }
		for scene in UIApplication.shared.connectedScenes {
			guard let windowScene = scene as? UIWindowScene else { continue }
			for window in windowScene.windows {
				install(in: window)
			}
		}
	}
	
	func install(in window: UIWindow) {
		guard !DuoDropState.shared.isTargeted else { return }
		if !installedWindows.contains(window) {
			let interaction = UIDropInteraction(delegate: self)
			interaction.allowsSimultaneousDropSessions = true
			window.addInteraction(interaction)
			installedWindows.add(window)
		}
		_wrapCollectionViews(in: window)
	}
	
	private func _wrapCollectionViews(in view: UIView) {
		if let collectionView = view as? UICollectionView {
			if !collectionView.hasActiveDrop && !(collectionView.dropDelegate is DuoCollectionDropProxy) {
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
		DuoDropState.shared.clearTargeted()
		beginDropSynchronously(items: session.items)
	}
	
	// MARK: - Crash-Protected Multi-Method Drop Loader
	
	func beginDropSynchronously(items: [UIDragItem]) {
		for dragItem in items {
			guard !recentSessionItems.contains(dragItem) else { continue }
			recentSessionItems.add(dragItem)
			
			let provider = dragItem.itemProvider
			let suggestedName = provider.suggestedName
			let registered = provider.registeredTypeIdentifiers
			DuoSigningLogger.record("Drop received: name=\(suggestedName ?? "nil") types=[\(registered.joined(separator: ", "))]", level: .info)
			
			if let name = suggestedName, !name.isEmpty {
				DuoDropState.shared.showToast("Loading \(name)…")
			}
			
			let candidates = Self._orderedFileTypes(for: provider)
			Self._attemptLoad(provider: provider, candidates: candidates, index: 0, phase: 0, suggestedName: suggestedName)
		}
	}
	
	/// Phases:
	/// 0 = loadFileRepresentation across candidates
	/// 1 = loadInPlaceFileRepresentation across candidates
	/// 2 = loadDataRepresentation across candidates
	/// 3 = loadObject(ofClass: URL.self) / loadItem(public.file-url)
	private nonisolated static func _attemptLoad(
		provider: NSItemProvider,
		candidates: [String],
		index: Int,
		phase: Int,
		suggestedName: String?
	) {
		if phase < 3 && index >= candidates.count {
			_attemptLoad(provider: provider, candidates: candidates, index: 0, phase: phase + 1, suggestedName: suggestedName)
			return
		}
		
		switch phase {
		case 0:
			let typeID = candidates[index]
			_ = provider.loadFileRepresentation(forTypeIdentifier: typeID) { tempURL, error in
				if let tempURL {
					autoreleasepool {
						_copyAndRoute(sourceURL: tempURL, typeID: typeID, suggestedName: suggestedName)
					}
				} else {
					DuoSigningLogger.record("Drop p0 loadFile(\(typeID)) failed: \(error?.localizedDescription ?? "nil")", level: .warning)
					_attemptLoad(provider: provider, candidates: candidates, index: index + 1, phase: 0, suggestedName: suggestedName)
				}
			}
			
		case 1:
			let typeID = candidates[index]
			_ = provider.loadInPlaceFileRepresentation(forTypeIdentifier: typeID) { fileURL, isInPlace, error in
				if let fileURL {
					autoreleasepool {
						let scoped = isInPlace ? fileURL.startAccessingSecurityScopedResource() : false
						defer { if scoped { fileURL.stopAccessingSecurityScopedResource() } }
						_copyAndRoute(sourceURL: fileURL, typeID: typeID, suggestedName: suggestedName)
					}
				} else {
					DuoSigningLogger.record("Drop p1 loadInPlace(\(typeID)) failed: \(error?.localizedDescription ?? "nil")", level: .warning)
					_attemptLoad(provider: provider, candidates: candidates, index: index + 1, phase: 1, suggestedName: suggestedName)
				}
			}
			
		case 2:
			let typeID = candidates[index]
			_ = provider.loadDataRepresentation(forTypeIdentifier: typeID) { data, error in
				if let data, !data.isEmpty {
					autoreleasepool {
						_writeDataAndRoute(data: data, typeID: typeID, suggestedName: suggestedName)
					}
				} else {
					DuoSigningLogger.record("Drop p2 loadData(\(typeID)) failed: \(error?.localizedDescription ?? "nil")", level: .warning)
					_attemptLoad(provider: provider, candidates: candidates, index: index + 1, phase: 2, suggestedName: suggestedName)
				}
			}
			
		default:
			if provider.canLoadObject(ofClass: URL.self) {
				_ = provider.loadObject(ofClass: URL.self) { url, error in
					if let url, url.isFileURL {
						autoreleasepool {
							let scoped = url.startAccessingSecurityScopedResource()
							defer { if scoped { url.stopAccessingSecurityScopedResource() } }
							_copyAndRoute(sourceURL: url, typeID: nil, suggestedName: suggestedName)
						}
					} else {
						DuoSigningLogger.record("Drop p3 loadObject(URL) failed: \(error?.localizedDescription ?? "nil")", level: .error)
						Task { @MainActor in
							DuoDropState.shared.showToast("Files drag unavailable on iOS 27.2 — use + Import or Share → Feather Duo")
						}
					}
				}
			} else {
				Task { @MainActor in
					DuoDropState.shared.showToast("Files drag unavailable on iOS 27.2 — use + Import or Share → Feather Duo")
				}
			}
		}
	}
	
	private nonisolated static func _orderedFileTypes(for provider: NSItemProvider) -> [String] {
		let registered = provider.registeredTypeIdentifiers
		var result: [String] = []
		
		for id in registered {
			let lower = id.lowercased()
			if lower.hasPrefix("com.apple.pasteboard") || lower.hasPrefix("com.apple.uikit") || lower.contains("url") {
				continue
			}
			if let ut = UTType(id), ut.conforms(to: .url) {
				continue
			}
			if !result.contains(id) {
				result.append(id)
			}
		}
		
		for fallback in [UTType.data.identifier, UTType.item.identifier] {
			if !result.contains(fallback) && provider.hasItemConformingToTypeIdentifier(fallback) {
				result.append(fallback)
			}
		}
		
		return result
	}
	
	private nonisolated static func _writeDataAndRoute(
		data: Data,
		typeID: String?,
		suggestedName: String?
	) {
		let fm = FileManager.default
		var fileName = suggestedName ?? "DroppedFile"
		var ext = (fileName as NSString).pathExtension.lowercased()
		if ext.isEmpty, let typeID, let ut = UTType(typeID), let preferredExt = ut.preferredFilenameExtension?.lowercased() {
			ext = preferredExt
			fileName += ".\(preferredExt)"
		}
		
		let copyDir = fm.temporaryDirectory.appendingPathComponent("FeatherDrop_\(UUID().uuidString)", isDirectory: true)
		do {
			try fm.createDirectory(at: copyDir, withIntermediateDirectories: true)
			let copyURL = copyDir.appendingPathComponent(fileName)
			try data.write(to: copyURL, options: .atomic)
			_finalizeAndRoute(copyURL: copyURL, copyDir: copyDir, fileName: fileName, ext: ext)
		} catch {
			try? fm.removeItem(at: copyDir)
			Task { @MainActor in
				DuoDropState.shared.showToast("Drop write failed: \(error.localizedDescription)")
			}
		}
	}
	
	private nonisolated static func _copyAndRoute(
		sourceURL: URL,
		typeID: String?,
		suggestedName: String?
	) {
		let fm = FileManager.default
		var fileName = sourceURL.lastPathComponent
		var ext = sourceURL.pathExtension.lowercased()
		
		if ext.isEmpty, let suggested = suggestedName, !suggested.isEmpty {
			let suggestedExt = (suggested as NSString).pathExtension.lowercased()
			if !suggestedExt.isEmpty {
				ext = suggestedExt
				fileName = suggested
			}
		}
		if ext.isEmpty, let typeID, let ut = UTType(typeID), let preferredExt = ut.preferredFilenameExtension?.lowercased() {
			ext = preferredExt
			fileName = (fileName.isEmpty ? "DroppedFile" : fileName) + ".\(preferredExt)"
		}
		
		let copyDir = fm.temporaryDirectory.appendingPathComponent("FeatherDrop_\(UUID().uuidString)", isDirectory: true)
		do {
			try fm.createDirectory(at: copyDir, withIntermediateDirectories: true)
			let copyURL = copyDir.appendingPathComponent(fileName)
			try fm.copyItem(at: sourceURL, to: copyURL)
			_finalizeAndRoute(copyURL: copyURL, copyDir: copyDir, fileName: fileName, ext: ext)
		} catch {
			try? fm.removeItem(at: copyDir)
			Task { @MainActor in
				DuoDropState.shared.showToast("Drop copy failed: \(error.localizedDescription)")
			}
		}
	}
	
	private nonisolated static func _finalizeAndRoute(
		copyURL: URL,
		copyDir: URL,
		fileName: String,
		ext: String
	) {
		let fm = FileManager.default
		let resolvedExt: String
		let finalURL: URL
		if ext.isEmpty,
		   let fh = try? FileHandle(forReadingFrom: copyURL),
		   let magic = try? fh.read(upToCount: 4),
		   magic == Data([0x50, 0x4B, 0x03, 0x04]) {
			resolvedExt = "ipa"
			let renamed = copyDir.appendingPathComponent(fileName + ".ipa")
			try? fm.moveItem(at: copyURL, to: renamed)
			finalURL = fm.fileExists(atPath: renamed.path) ? renamed : copyURL
		} else {
			resolvedExt = ext
			finalURL = copyURL
		}
		
		Task { @MainActor in
			DuoDropState.shared.clearTargeted()
			switch resolvedExt {
			case "ipa", "tipa":
				let id = "FeatherManualDownload_Drop_\(UUID().uuidString)"
				let dl = DownloadManager.shared.startArchive(from: finalURL, id: id)
				try? DownloadManager.shared.handlePachageFile(url: finalURL, dl: dl) {
					try? FileManager.default.removeItem(at: copyDir)
				}
				DuoDropState.shared.showToast("Importing \(finalURL.lastPathComponent)")
			case "dylib", "deb":
				let savedVaultURL = DuoTweakVault.shared.saveToVault(from: finalURL)
				NotificationCenter.default.post(name: .duoTweakDropped, object: savedVaultURL ?? finalURL)
				DuoDropState.shared.showToast("Saved tweak: \(finalURL.lastPathComponent)")
				try? FileManager.default.removeItem(at: copyDir)
			default:
				DuoDropState.shared.showToast("Unsupported file: .\(resolvedExt.isEmpty ? "unknown" : resolvedExt)")
				try? FileManager.default.removeItem(at: copyDir)
			}
		}
	}
}

// MARK: - Zero-Size UIKit Hook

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
			guard !DuoDropState.shared.isTargeted, let window else { return }
			DuoWindowDropManager.shared.install(in: window)
			DispatchQueue.main.async { [weak window] in
				guard !DuoDropState.shared.isTargeted, let window else { return }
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
	func duoDropTarget() -> some View {
		modifier(DuoSplitViewDropModifier())
	}
	
	func duoScreenDropTarget() -> some View {
		background(DuoCollectionDropHook())
	}
}
