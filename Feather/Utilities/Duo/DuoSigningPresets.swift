//
//  DuoSigningPresets.swift
//  Feather Duo
//
//  Built-in & custom 1-tap Signing Presets for Feather Duo v1.1.0.
//

import SwiftUI

struct DuoSigningPreset: Identifiable, Codable, Equatable, Hashable {
	let id: String
	var name: String
	var icon: String
	var isBuiltIn: Bool
	
	// Key signing toggles captured by a preset
	var supportDuoSDK: Bool
	var unlockDuoOrientations: Bool
	var proMotion: Bool
	var fileSharing: Bool
	var itunesFileSharing: Bool
	var gameMode: Bool
	var ipadFullscreen: Bool
	var removeProvisioning: Bool
	var removeURLScheme: Bool
	var mergeEntitlements: Bool
	var supportLiquidGlass: Bool
	var disableLiquidGlass: Bool
	var postInstall: Bool
	var postDelete: Bool
	
	func apply(to options: inout Options) {
		options.experiment_supportDuoSDK = supportDuoSDK
		options.experiment_unlockDuoOrientations = unlockDuoOrientations
		options.proMotion = proMotion
		options.fileSharing = fileSharing
		options.itunesFileSharing = itunesFileSharing
		options.gameMode = gameMode
		options.ipadFullscreen = ipadFullscreen
		options.removeProvisioning = removeProvisioning
		options.removeURLScheme = removeURLScheme
		options.mergeEntitlements = mergeEntitlements
		options.experiment_supportLiquidGlass = supportLiquidGlass
		options.experiment_disableLiquidGlass = disableLiquidGlass
		options.post_installAppAfterSigned = postInstall
		options.post_deleteAppAfterSigned = postDelete
	}
	
	func matches(_ options: Options) -> Bool {
		options.experiment_supportDuoSDK == supportDuoSDK &&
		options.experiment_unlockDuoOrientations == unlockDuoOrientations &&
		options.proMotion == proMotion &&
		options.fileSharing == fileSharing &&
		options.gameMode == gameMode &&
		options.post_installAppAfterSigned == postInstall
	}
	
	static let builtIn: [DuoSigningPreset] = [
		DuoSigningPreset(
			id: "builtin.duo_max",
			name: "Duo Max",
			icon: "sparkles.rectangle.stack",
			isBuiltIn: true,
			supportDuoSDK: true,
			unlockDuoOrientations: true,
			proMotion: true,
			fileSharing: true,
			itunesFileSharing: false,
			gameMode: false,
			ipadFullscreen: false,
			removeProvisioning: false,
			removeURLScheme: false,
			mergeEntitlements: false,
			supportLiquidGlass: false,
			disableLiquidGlass: false,
			postInstall: true,
			postDelete: false
		),
		DuoSigningPreset(
			id: "builtin.duo_sdk_only",
			name: "Duo SDK Only",
			icon: "rectangle.split.2x1",
			isBuiltIn: true,
			supportDuoSDK: true,
			unlockDuoOrientations: false,
			proMotion: false,
			fileSharing: false,
			itunesFileSharing: false,
			gameMode: false,
			ipadFullscreen: false,
			removeProvisioning: false,
			removeURLScheme: false,
			mergeEntitlements: false,
			supportLiquidGlass: false,
			disableLiquidGlass: false,
			postInstall: false,
			postDelete: false
		),
		DuoSigningPreset(
			id: "builtin.clean_stock",
			name: "Clean Stock",
			icon: "checkmark.shield",
			isBuiltIn: true,
			supportDuoSDK: false,
			unlockDuoOrientations: false,
			proMotion: false,
			fileSharing: false,
			itunesFileSharing: false,
			gameMode: false,
			ipadFullscreen: false,
			removeProvisioning: false,
			removeURLScheme: false,
			mergeEntitlements: false,
			supportLiquidGlass: false,
			disableLiquidGlass: false,
			postInstall: false,
			postDelete: false
		)
	]
}

@MainActor
final class DuoSigningPresetsManager: ObservableObject {
	static let shared = DuoSigningPresetsManager()
	private let storageKey = "FeatherDuo.customPresets"
	
	@Published private(set) var customPresets: [DuoSigningPreset] = []
	
	var allPresets: [DuoSigningPreset] {
		DuoSigningPreset.builtIn + customPresets
	}
	
	private init() {
		load()
	}
	
	func saveCustomPreset(name: String, from options: Options) {
		let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
		guard !trimmed.isEmpty else { return }
		let preset = DuoSigningPreset(
			id: "custom.\(UUID().uuidString)",
			name: trimmed,
			icon: "slider.horizontal.3",
			isBuiltIn: false,
			supportDuoSDK: options.experiment_supportDuoSDK,
			unlockDuoOrientations: options.experiment_unlockDuoOrientations,
			proMotion: options.proMotion,
			fileSharing: options.fileSharing,
			itunesFileSharing: options.itunesFileSharing,
			gameMode: options.gameMode,
			ipadFullscreen: options.ipadFullscreen,
			removeProvisioning: options.removeProvisioning,
			removeURLScheme: options.removeURLScheme,
			mergeEntitlements: options.mergeEntitlements,
			supportLiquidGlass: options.experiment_supportLiquidGlass,
			disableLiquidGlass: options.experiment_disableLiquidGlass,
			postInstall: options.post_installAppAfterSigned,
			postDelete: options.post_deleteAppAfterSigned
		)
		customPresets.append(preset)
		persist()
	}
	
	func deleteCustomPreset(_ preset: DuoSigningPreset) {
		guard !preset.isBuiltIn else { return }
		customPresets.removeAll { $0.id == preset.id }
		persist()
	}
	
	private func load() {
		guard let data = UserDefaults.standard.data(forKey: storageKey),
			  let decoded = try? JSONDecoder().decode([DuoSigningPreset].self, from: data) else {
			return
		}
		customPresets = decoded
	}
	
	private func persist() {
		if let encoded = try? JSONEncoder().encode(customPresets) {
			UserDefaults.standard.set(encoded, forKey: storageKey)
		}
	}
}

// MARK: - 1-Tap Horizontal Preset Strip

struct DuoPresetPickerStrip: View {
	@ObservedObject private var manager = DuoSigningPresetsManager.shared
	@Binding var options: Options
	@State private var _isSavingPreset = false
	@State private var _newPresetName = ""
	
	var body: some View {
		ScrollView(.horizontal, showsIndicators: false) {
			HStack(spacing: 8) {
				ForEach(manager.allPresets) { preset in
					let active = preset.matches(options)
					Button {
						withAnimation(.snappy) {
							preset.apply(to: &options)
						}
						UIImpactFeedbackGenerator(style: .light).impactOccurred()
					} label: {
						Label(preset.name, systemImage: preset.icon)
							.font(.caption.weight(.semibold))
							.padding(.horizontal, 12)
							.padding(.vertical, 8)
							.foregroundStyle(active ? .white : .primary)
							.background(
								active
									? AnyShapeStyle(Color.accentColor.gradient)
									: AnyShapeStyle(Color(.tertiarySystemFill)),
								in: Capsule()
							)
					}
					.buttonStyle(.plain)
					.contextMenu {
						if !preset.isBuiltIn {
							Button("Delete Preset", systemImage: "trash", role: .destructive) {
								manager.deleteCustomPreset(preset)
							}
						}
					}
				}
				
				Button {
					_newPresetName = ""
					_isSavingPreset = true
				} label: {
					Label("Save Preset", systemImage: "plus")
						.font(.caption.weight(.semibold))
						.padding(.horizontal, 12)
						.padding(.vertical, 8)
						.foregroundStyle(Color.accentColor)
						.background(Color.accentColor.opacity(0.14), in: Capsule())
				}
				.buttonStyle(.plain)
			}
			.padding(.vertical, 4)
		}
		.alert("Save Signing Preset", isPresented: $_isSavingPreset) {
			TextField("Preset Name", text: $_newPresetName)
			Button("Cancel", role: .cancel) {}
			Button("Save") {
				manager.saveCustomPreset(name: _newPresetName, from: options)
			}
		} message: {
			Text("Saves your current signing toggles as a 1-tap preset.")
		}
	}
}
