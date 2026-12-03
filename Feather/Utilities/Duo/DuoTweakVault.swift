//
//  DuoTweakVault.swift
//  Feather Duo
//
//  Persistent on-device Tweak Vault (.dylib / .deb) + Inline Quick Tweaks UI
//  so adding or reusing tweaks during signing takes 1–2 taps instead of 7.
//

import SwiftUI
import NimbleViews

extension Notification.Name {
	static let duoTweakDropped = Notification.Name("FeatherDuo.tweakDropped")
}

@MainActor
final class DuoTweakVault: ObservableObject {
	static let shared = DuoTweakVault()
	
	@Published private(set) var savedTweaks: [URL] = []
	
	private let fm = FileManager.default
	
	private var vaultDirectory: URL {
		let docs = fm.urls(for: .documentDirectory, in: .userDomainMask).first ?? fm.temporaryDirectory
		let dir = docs.appendingPathComponent("FeatherDuoTweaks", isDirectory: true)
		if !fm.fileExists(atPath: dir.path) {
			try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
		}
		return dir
	}
	
	private init() {
		reload()
	}
	
	func reload() {
		let dir = vaultDirectory
		guard let items = try? fm.contentsOfDirectory(
			at: dir,
			includingPropertiesForKeys: [.contentModificationDateKey],
			options: [.skipsHiddenFiles]
		) else {
			savedTweaks = []
			return
		}
		
		savedTweaks = items
			.filter { ["dylib", "deb"].contains($0.pathExtension.lowercased()) }
			.sorted { a, b in
				let dateA = (try? a.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
				let dateB = (try? b.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
				return dateA > dateB
			}
	}
	
	/// Saves a copy of a .dylib / .deb into the persistent vault for future 1-tap reuse.
	@discardableResult
	func saveToVault(from sourceURL: URL) -> URL? {
		let ext = sourceURL.pathExtension.lowercased()
		guard ext == "dylib" || ext == "deb" else { return nil }
		
		let dest = vaultDirectory.appendingPathComponent(sourceURL.lastPathComponent)
		if sourceURL.standardizedFileURL != dest.standardizedFileURL {
			try? fm.removeItem(at: dest)
			do {
				try fm.copyItem(at: sourceURL, to: dest)
			} catch {
				return nil
			}
		}
		try? fm.setAttributes([.modificationDate: Date()], ofItemAtPath: dest.path)
		reload()
		return dest
	}
	
	/// Copies a tweak into a fresh temporary staging directory so TweakHandler's
	/// moveFileIfNeeded never consumes or deletes the persistent vault file.
	func stageForInjection(from sourceURL: URL, completion: @escaping (URL) -> Void) {
		fm.moveAndStore(sourceURL, with: "FeatherTweak", completion: completion)
	}
	
	func removeFromVault(_ vaultURL: URL) {
		try? fm.removeItem(at: vaultURL)
		reload()
	}
}

// MARK: - Inline Quick Tweaks Section (Right on SigningView — Zero Digging!)

struct DuoQuickTweaksSection: View {
	@ObservedObject private var vault = DuoTweakVault.shared
	@Binding var options: Options
	var onPickFromFiles: () -> Void
	
	private func _isAttached(fileName: String) -> Bool {
		options.injectionFiles.contains { $0.lastPathComponent == fileName }
	}
	
	private func _toggleVaultTweak(_ vaultURL: URL) {
		let name = vaultURL.lastPathComponent
		if let existingIdx = options.injectionFiles.firstIndex(where: { $0.lastPathComponent == name }) {
			let removed = options.injectionFiles.remove(at: existingIdx)
			FileManager.default.deleteStored(removed) { _ in }
		} else {
			vault.stageForInjection(from: vaultURL) { stagedURL in
				DispatchQueue.main.async {
					if !options.injectionFiles.contains(where: { $0.lastPathComponent == stagedURL.lastPathComponent }) {
						options.injectionFiles.append(stagedURL)
					}
				}
			}
		}
	}
	
	var body: some View {
		Section {
			// Primary 1-tap Add button right on the Signing screen
			Button {
				onPickFromFiles()
			} label: {
				HStack(spacing: 10) {
					Image(systemName: "plus.circle.fill")
						.font(.title3)
						.foregroundStyle(Color.accentColor)
					VStack(alignment: .leading, spacing: 2) {
						Text("Add .dylib / .deb from Files")
							.font(.subheadline.weight(.semibold))
							.foregroundStyle(.primary)
						Text("1-tap import • Saved automatically to Recent Tweaks")
							.font(.caption)
							.foregroundStyle(.secondary)
					}
					Spacer()
				}
				.contentShape(Rectangle())
			}
			.buttonStyle(.plain)
			
			// Saved Tweak Vault (1-tap toggle without even opening Files!)
			if !vault.savedTweaks.isEmpty {
				VStack(alignment: .leading, spacing: 8) {
					HStack {
						Label("Recent Tweaks (1-Tap)", systemImage: "bolt.fill")
							.font(.caption.weight(.semibold))
							.foregroundStyle(.secondary)
						Spacer()
						Text("Hold to remove")
							.font(.caption2)
							.foregroundStyle(.tertiary)
					}
					
					ScrollView(.horizontal, showsIndicators: false) {
						HStack(spacing: 8) {
							ForEach(vault.savedTweaks, id: \.absoluteString) { tweakURL in
								let attached = _isAttached(fileName: tweakURL.lastPathComponent)
								Button {
									withAnimation(.snappy(duration: 0.2)) {
										_toggleVaultTweak(tweakURL)
									}
								} label: {
									HStack(spacing: 5) {
										Image(systemName: attached ? "checkmark.circle.fill" : "plus.circle")
											.font(.caption)
										Text(tweakURL.lastPathComponent)
											.font(.caption.weight(.semibold))
											.lineLimit(1)
									}
									.padding(.horizontal, 11)
									.padding(.vertical, 6)
									.foregroundStyle(attached ? .white : .primary)
									.background(
										attached
											? AnyShapeStyle(Color.accentColor.gradient)
											: AnyShapeStyle(Color(.tertiarySystemFill)),
										in: Capsule()
									)
								}
								.buttonStyle(.plain)
								.contextMenu {
									Button(role: .destructive) {
										vault.removeFromVault(tweakURL)
									} label: {
										Label("Remove from Recent Tweaks", systemImage: "trash")
									}
								}
							}
						}
						.padding(.vertical, 2)
					}
				}
				.listRowInsets(EdgeInsets(top: 8, leading: 14, bottom: 8, trailing: 14))
			}
			
			// Currently attached tweaks inline with 1-tap remove
			ForEach(options.injectionFiles, id: \.absoluteString) { tweak in
				HStack(spacing: 10) {
					Image(systemName: "syringe.fill")
						.foregroundStyle(Color.accentColor)
						.font(.subheadline)
					Text(tweak.lastPathComponent)
						.font(.subheadline)
						.lineLimit(1)
					Spacer()
					Button {
						withAnimation(.snappy) {
							FileManager.default.deleteStored(tweak) { url in
								options.injectionFiles.removeAll { $0 == url }
							}
						}
					} label: {
						Image(systemName: "xmark.circle.fill")
							.foregroundStyle(.secondary)
					}
					.buttonStyle(.plain)
				}
			}
			
			NavigationLink {
				SigningTweaksView(options: $options)
			} label: {
				HStack {
					Label("Injection Path & Settings", systemImage: "slider.horizontal.3")
						.font(.subheadline)
					Spacer()
					Text(options.injectPath.rawValue)
						.font(.caption)
						.foregroundStyle(.secondary)
				}
			}
		} header: {
			HStack {
				Text("Tweaks & Dylibs")
				if !options.injectionFiles.isEmpty {
					Text("\(options.injectionFiles.count)")
						.font(.caption2.bold())
						.foregroundStyle(.white)
						.padding(.horizontal, 6)
						.padding(.vertical, 1)
						.background(Color.accentColor, in: Capsule())
				}
			}
		}
	}
}
