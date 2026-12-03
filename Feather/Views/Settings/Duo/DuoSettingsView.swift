//
//  DuoSettingsView.swift
//  Feather Duo
//
//  Live iPhone Duo hardware telemetry and adaptive layout controls.
//

import SwiftUI
import NimbleViews

struct DuoSettingsView: View {
	@ObservedObject private var duo = DuoEnvironmentState.shared
	@ObservedObject private var optionsManager = OptionsManager.shared
	@AppStorage("FeatherDuo.glassIcons") private var _glassIcons: Bool = false
	@AppStorage(DuoDocumentPickerPresenter.multiSelectSettingKey) private var _filePickerMultiSelect: Bool = false
	@State private var _isLogSheetPresenting = false
	
	var body: some View {
		NBList("Duo Display & Style") {
			Section {
				_liveTelemetryCard()
					.listRowInsets(EdgeInsets())
					.listRowBackground(Color.clear)
			}
			
			NBSection("Duo SDK Patcher (Signing Default)") {
				Toggle(isOn: $optionsManager.options.experiment_supportDuoSDK) {
					Label("Force iPhone Duo Display (SDK 27.1)", systemImage: "rectangle.split.2x1")
				}
				Toggle(isOn: $optionsManager.options.experiment_unlockDuoOrientations) {
					Label("Unlock Duo Orientations & Split View", systemImage: "arrow.up.left.and.arrow.down.right")
				}
				Button {
					_isLogSheetPresenting = true
				} label: {
					Label("View Signing Console", systemImage: "terminal")
				}
			} footer: {
				Text("Automatically upgrades arm64 executables below SDK 27.1 to iOS 27.1 (0x001B0100) and cleans duplicate LC_RPATH entries during signing. Can also be toggled per-app or via 1-tap Presets.")
			}
			
			NBSection("Startup") {
				Picker("Launch Page", selection: $duo.launchTabRaw) {
					ForEach(TabEnum.defaultTabs, id: \.rawValue) { tab in
						Label(tab.title, systemImage: tab.icon).tag(tab.rawValue)
					}
				}
			} footer: {
				Text("Choose which tab Feather Duo opens on launch. Defaults to Library.")
			}
			
			NBSection("Files Picker") {
				Toggle(isOn: $_filePickerMultiSelect) {
					Label("Multi-Select in Files Picker", systemImage: "checklist")
				}
			} footer: {
				Text("Off (recommended): tapping a file imports immediately in 1 tap and iOS automatically remembers the last folder you visited. Turn on if you want to select multiple files at once.")
			}
			
			NBSection("Adaptive Layout") {
				Picker("Inner Display Mode", selection: $duo.layoutModeRaw) {
					ForEach(DuoLayoutMode.allCases) { mode in
						Text(mode.title).tag(mode.rawValue)
					}
				}
				.pickerStyle(.inline)
				.labelsHidden()
			} footer: {
				Text(duo.layoutMode.subtitle)
			}
			
			NBSection("iOS 27 Vertical Bar Priority") {
				Picker("Compression Behavior", selection: $duo.toolbarCompressionRaw) {
					ForEach(DuoToolbarCompressionMode.allCases) { mode in
						Text(mode.title).tag(mode.rawValue)
					}
				}
			} footer: {
				Text("Controls whether iPhone Duo prioritizes keeping tabs or toolbar action buttons visible when vertical side bar space tightens.")
			}
			
			NBSection("Duo Craft & Surfaces") {
				Toggle("Liquid Glass & Concentric Cards", isOn: $duo.glassSurfaceEnabled)
				Toggle("Hinge-Aware Center Gutter", isOn: $duo.hingeAwarePadding)
				if #available(iOS 18.2, *) {
					Toggle("Liquid Glass App Icons", isOn: $_glassIcons)
				}
			} footer: {
				Text("Uses iOS 27 concentric corner geometry, Liquid Glass materials, and hinge-safe pane spacing on the 7.6-inch inner display.")
			}
			
			NBSection("Apple iPhone Duo Specs") {
				LabeledContent("Outer Display", value: "5.4\" • 1398 × 2034 (460 ppi)")
				LabeledContent("Inner Display", value: "7.6\" • 1878 × 2670 (430 ppi)")
				LabeledContent("SDK Target", value: "iOS 27.2 Native Edge-to-Edge")
				LabeledContent("Multitasking", value: "Split View & Multi-Scene Enabled")
			}
		}
		.sheet(isPresented: $_isLogSheetPresenting) {
			DuoSigningLogSheet()
		}
	}
	
	@ViewBuilder
	private func _liveTelemetryCard() -> some View {
		VStack(alignment: .leading, spacing: 14) {
			HStack {
				Label("Live Hardware Telemetry", systemImage: duo.posture.systemImage)
					.font(.headline)
				Spacer()
				DuoPosturePill()
			}
			
			Divider()
			
			LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
				_metricTile(title: "Canvas", value: duo.canvasDimensionsDescription, icon: "aspectratio")
				_metricTile(
					title: "Size Class",
					value: duo.horizontalSizeClass == .regular ? "Regular Width" : "Compact Width",
					icon: "rectangle.split.2x1"
				)
				_metricTile(
					title: "Hinge State",
					value: duo.hingeState.rawValue,
					icon: duo.hingeState.icon
				)
				_metricTile(
					title: "Vertical Bar",
					value: duo.isVerticalToolbarActive ? "Active (Side Edge)" : "Standard Bar",
					icon: "sidebar.trailing"
				)
			}
			
			if let angle = duo.hingeAngleDegrees {
				HStack {
					Label("Hinge Angle", systemImage: "angle")
						.font(.caption.weight(.medium))
						.foregroundStyle(.secondary)
					Spacer()
					Text("\(Int(angle.rounded()))°")
						.font(.caption.bold().monospacedDigit())
						.foregroundStyle(Color.accentColor)
				}
				.padding(.top, 2)
			}
		}
		.padding(16)
		.duoConcentricCard(useGlass: duo.glassSurfaceEnabled)
	}
	
	@ViewBuilder
	private func _metricTile(title: String, value: String, icon: String) -> some View {
		VStack(alignment: .leading, spacing: 4) {
			Label(title, systemImage: icon)
				.font(.caption2.weight(.semibold))
				.foregroundStyle(.secondary)
			Text(value)
				.font(.caption.weight(.semibold))
				.lineLimit(1)
				.minimumScaleFactor(0.8)
		}
		.frame(maxWidth: .infinity, alignment: .leading)
		.padding(10)
		.background(Color(.tertiarySystemFill).opacity(0.6), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
	}
}
