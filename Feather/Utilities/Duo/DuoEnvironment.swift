//
//  DuoEnvironment.swift
//  Feather Duo
//
//  Native iOS 27.1+ / iPhone Duo adaptive layout, hinge telemetry,
//  concentric Liquid Glass styling, and multi-scene window utilities.
//

import SwiftUI
import UIKit

// MARK: - Duo Preferences

enum DuoLayoutMode: String, CaseIterable, Identifiable {
	case automatic
	case split
	case compact
	
	var id: String { rawValue }
	
	var title: String {
		switch self {
		case .automatic: return "Automatic (Recommended)"
		case .split: return "Always Split on Inner Display"
		case .compact: return "Compact Single Column"
		}
	}
	
	var subtitle: String {
		switch self {
		case .automatic: return "Adapts seamlessly between 5.4\" outer and 7.6\" inner displays."
		case .split: return "Keeps side-by-side master-detail panes open whenever unfolded."
		case .compact: return "Uses a focused single-column layout even when unfolded."
		}
	}
}

enum DuoToolbarCompressionMode: String, CaseIterable, Identifiable {
	case automatic
	case prefersTabBar
	case prefersToolbarItems
	
	var id: String { rawValue }
	
	var title: String {
		switch self {
		case .automatic: return "Automatic"
		case .prefersTabBar: return "Prioritize Tab Bar"
		case .prefersToolbarItems: return "Prioritize Toolbar Actions"
		}
	}
}

enum DuoHingeState: String, Equatable {
	case unavailable = "Standard / Unknown"
	case closed = "Closed (Outer Display)"
	case partiallyOpen = "Partially Open (Book / Tent)"
	case fullyOpen = "Fully Open (Inner Display)"
	
	var icon: String {
		switch self {
		case .unavailable: return "iphone"
		case .closed: return "iphone"
		case .partiallyOpen: return "book.pages"
		case .fullyOpen: return "rectangle.split.2x1"
		}
	}
}

enum DuoDisplayPosture: String, Equatable {
	case outerCompact = "Outer Display • Compact"
	case innerPortrait = "Inner Display • Portrait"
	case innerLandscape = "Inner Display • Landscape"
	case bookPosture = "Book Posture • Folded"
	case splitMultitasking = "Split View • Multitasking"
	
	var shortBadge: String {
		switch self {
		case .outerCompact: return "Outer 5.4\""
		case .innerPortrait: return "Inner 7.6\""
		case .innerLandscape: return "Inner Wide"
		case .bookPosture: return "Book Pose"
		case .splitMultitasking: return "Split View"
		}
	}
	
	var systemImage: String {
		switch self {
		case .outerCompact: return "iphone"
		case .innerPortrait: return "rectangle.portrait.split.2x1"
		case .innerLandscape: return "rectangle.split.2x1"
		case .bookPosture: return "book"
		case .splitMultitasking: return "rectangle.leadinghalf.inset.filled"
		}
	}
}

// MARK: - Live Duo Metrics Observable

@MainActor
final class DuoEnvironmentState: ObservableObject {
	static let shared = DuoEnvironmentState()
	
	@Published var canvasSize: CGSize = .zero
	@Published var horizontalSizeClass: UserInterfaceSizeClass? = nil
	@Published var verticalSizeClass: UserInterfaceSizeClass? = nil
	@Published var hingeState: DuoHingeState = .unavailable
	@Published var hingeAngleDegrees: Double? = nil
	@Published var isVerticalToolbarActive: Bool = false
	
	@AppStorage("FeatherDuo.layoutMode") var layoutModeRaw: String = DuoLayoutMode.automatic.rawValue
	@AppStorage("FeatherDuo.toolbarCompression") var toolbarCompressionRaw: String = DuoToolbarCompressionMode.prefersTabBar.rawValue
	@AppStorage("FeatherDuo.glassSurfaceEnabled") var glassSurfaceEnabled: Bool = true
	@AppStorage("FeatherDuo.hingeAwarePadding") var hingeAwarePadding: Bool = true
	@AppStorage("FeatherDuo.launchTab") var launchTabRaw: String = TabEnum.library.rawValue
	
	var layoutMode: DuoLayoutMode {
		DuoLayoutMode(rawValue: layoutModeRaw) ?? .automatic
	}
	
	var toolbarCompressionMode: DuoToolbarCompressionMode {
		DuoToolbarCompressionMode(rawValue: toolbarCompressionRaw) ?? .prefersTabBar
	}
	
	/// True when running on an expanded canvas (iPhone Duo 7.6" inner display or iPad)
	var isExpandedCanvas: Bool {
		if horizontalSizeClass == .regular { return true }
		return canvasSize.width >= 560
	}
	
	/// True when multi-pane master-detail / split layouts should be active
	var shouldUseSplitLayout: Bool {
		switch layoutMode {
		case .compact:
			return false
		case .split:
			return canvasSize.width >= 520 || horizontalSizeClass == .regular
		case .automatic:
			return isExpandedCanvas && canvasSize.width >= 540
		}
	}
	
	/// Recommended safe center gutter between split panes to avoid placing content over the physical hinge
	var hingeSafeGutter: CGFloat {
		guard hingeAwarePadding else { return 12 }
		if hingeState == .partiallyOpen { return 28 }
		if isExpandedCanvas { return 20 }
		return 12
	}
	
	/// Current human-readable display posture for telemetry and adaptive styling
	var posture: DuoDisplayPosture {
		if hingeState == .partiallyOpen {
			return .bookPosture
		}
		if horizontalSizeClass == .regular || canvasSize.width >= 560 {
			return canvasSize.width >= canvasSize.height ? .innerLandscape : .innerPortrait
		}
		if canvasSize.width > 0 && canvasSize.width < 380 && canvasSize.height > 700 {
			return .splitMultitasking
		}
		return .outerCompact
	}
	
	var canvasDimensionsDescription: String {
		guard canvasSize.width > 0 && canvasSize.height > 0 else { return "Measuring…" }
		return "\(Int(canvasSize.width.rounded())) × \(Int(canvasSize.height.rounded())) pt"
	}
}

// MARK: - Multi-Scene Appearance Helper

enum DuoSceneWindowHelper {
	@MainActor
	static func applyAppearance(styleRaw: Int? = nil, tintHex: String? = nil) {
		let resolvedStyleRaw = styleRaw ?? UserDefaults.standard.integer(forKey: "Feather.userInterfaceStyle")
		let resolvedTintHex = tintHex ?? UserDefaults.standard.string(forKey: "Feather.userTintColor") ?? "#6372FF"
		let style = UIUserInterfaceStyle(rawValue: resolvedStyleRaw) ?? .unspecified
		let tintColor = UIColor(Color(hex: resolvedTintHex))
		
		for scene in UIApplication.shared.connectedScenes {
			guard let windowScene = scene as? UIWindowScene else { continue }
			for window in windowScene.windows {
				window.overrideUserInterfaceStyle = style
				window.tintColor = tintColor
			}
		}
	}
	
	@MainActor
	static func preferredColorScheme(from rawValue: Int) -> ColorScheme? {
		switch UIUserInterfaceStyle(rawValue: rawValue) {
		case .dark: return .dark
		case .light: return .light
		default: return nil
		}
	}
	
	@MainActor
	static var isActiveSceneRegularWidth: Bool {
		for scene in UIApplication.shared.connectedScenes {
			guard let windowScene = scene as? UIWindowScene,
				  scene.activationState == .foregroundActive else { continue }
			if let window = windowScene.windows.first(where: { $0.isKeyWindow }) ?? windowScene.windows.first {
				return window.traitCollection.horizontalSizeClass == .regular
			}
		}
		return DuoEnvironmentState.shared.isExpandedCanvas
	}
}

// MARK: - Root Observer Modifier (Geometry + iOS 27.1 Hinge + Vertical Toolbar)

struct DuoMetricsObserverModifier: ViewModifier {
	@Environment(\.horizontalSizeClass) private var horizontalSizeClass
	@Environment(\.verticalSizeClass) private var verticalSizeClass
	@ObservedObject private var duo = DuoEnvironmentState.shared
	
	func body(content: Content) -> some View {
		content
			.background(
				GeometryReader { proxy in
					Color.clear
						.onAppear {
							_updateGeometry(proxy.size)
						}
						.onChange(of: proxy.size) { newSize in
							_updateGeometry(newSize)
						}
				}
			)
			.onAppear {
				duo.horizontalSizeClass = horizontalSizeClass
				duo.verticalSizeClass = verticalSizeClass
			}
			.onChange(of: horizontalSizeClass) { newValue in
				duo.horizontalSizeClass = newValue
			}
			.onChange(of: verticalSizeClass) { newValue in
				duo.verticalSizeClass = newValue
			}
			.modifier(DuoHingeObserverModifier())
			.modifier(DuoVerticalToolbarObserverModifier())
	}
	
	private func _updateGeometry(_ size: CGSize) {
		guard size.width > 0, size.height > 0 else { return }
		if abs(duo.canvasSize.width - size.width) > 0.5 || abs(duo.canvasSize.height - size.height) > 0.5 {
			duo.canvasSize = size
		}
	}
}

private struct DuoHingeObserverModifier: ViewModifier {
	@ObservedObject private var duo = DuoEnvironmentState.shared
	
	func body(content: Content) -> some View {
		if #available(iOS 27.1, *) {
			content.onHingeChange { _, newContext in
				guard let hinge = newContext.hinge else {
					duo.hingeState = .unavailable
					duo.hingeAngleDegrees = nil
					return
				}
				duo.hingeAngleDegrees = hinge.angle.degrees
				switch hinge.status {
				case .closed:
					duo.hingeState = .closed
				case .partiallyOpen:
					duo.hingeState = .partiallyOpen
				case .fullyOpen:
					duo.hingeState = .fullyOpen
				default:
					duo.hingeState = .unavailable
				}
			}
		} else {
			content
		}
	}
}

private struct DuoVerticalToolbarObserverModifier: ViewModifier {
	func body(content: Content) -> some View {
		if #available(iOS 27.1, *) {
			content.modifier(_VerticalEdgeReader())
		} else {
			content
		}
	}
	
	@available(iOS 27.1, *)
	private struct _VerticalEdgeReader: ViewModifier {
		@Environment(\.toolbarVerticalEdge) private var verticalEdge
		@ObservedObject private var duo = DuoEnvironmentState.shared
		
		func body(content: Content) -> some View {
			content
				.onAppear {
					duo.isVerticalToolbarActive = (verticalEdge != nil)
				}
				.onChange(of: verticalEdge) { newEdge in
					duo.isVerticalToolbarActive = (newEdge != nil)
				}
		}
	}
}

// MARK: - Duo Style & Toolbar Modifiers

extension View {
	func observeDuoEnvironment() -> some View {
		modifier(DuoMetricsObserverModifier())
	}
	
	@ViewBuilder
	func duoAdaptiveToolbar(compression: DuoToolbarCompressionMode = .prefersTabBar) -> some View {
		if #available(iOS 27.1, *) {
			let behavior: ToolbarVerticalCompressionBehavior = {
				switch compression {
				case .automatic: return .automatic
				case .prefersTabBar: return .prefersTabBar
				case .prefersToolbarItems: return .prefersToolbarItems
				}
			}()
			self
				.toolbarVerticalBehavior(.automatic)
				.toolbarVerticalCompressionBehavior(behavior)
		} else {
			self
		}
	}
	
	@ViewBuilder
	func duoConcentricCard(
		isSelected: Bool = false,
		useGlass: Bool = true,
		fallbackRadius: CGFloat = 22
	) -> some View {
		if #available(iOS 26.0, *) {
			self
				.background {
					if useGlass {
						ConcentricRectangle(corners: .concentric(minimum: 18), isUniform: true)
							.fill(isSelected ? Color.accentColor.opacity(0.14) : Color(.secondarySystemGroupedBackground).opacity(0.88))
					} else {
						ConcentricRectangle(corners: .concentric(minimum: 18), isUniform: true)
							.fill(isSelected ? Color.accentColor.opacity(0.14) : Color(.quaternarySystemFill))
					}
				}
				.overlay {
					ConcentricRectangle(corners: .concentric(minimum: 18), isUniform: true)
						.stroke(
							isSelected ? Color.accentColor.opacity(0.75) : Color.primary.opacity(0.08),
							lineWidth: isSelected ? 1.5 : 0.75
						)
				}
				.clipShape(ConcentricRectangle(corners: .concentric(minimum: 18), isUniform: true))
		} else {
			self
				.background(
					RoundedRectangle(cornerRadius: fallbackRadius, style: .continuous)
						.fill(isSelected ? Color.accentColor.opacity(0.14) : Color(.quaternarySystemFill))
				)
				.overlay(
					RoundedRectangle(cornerRadius: fallbackRadius, style: .continuous)
						.strokeBorder(
							isSelected ? Color.accentColor.opacity(0.75) : Color.primary.opacity(0.08),
							lineWidth: isSelected ? 1.5 : 0.75
						)
				)
		}
	}
	
	@ViewBuilder
	func duoLiquidGlassCapsule(tint: Color? = nil) -> some View {
		if #available(iOS 26.0, *) {
			if let tint {
				self.glassEffect(.regular.tint(tint).interactive(), in: .capsule)
			} else {
				self.glassEffect(.regular.interactive(), in: .capsule)
			}
		} else {
			self
				.background(.ultraThinMaterial, in: Capsule())
				.overlay(
					Capsule().strokeBorder(Color.primary.opacity(0.1), lineWidth: 0.75)
				)
		}
	}
	
	@ViewBuilder
	func duoLiquidGlassSurface(cornerRadius: CGFloat = 24) -> some View {
		if #available(iOS 26.0, *) {
			self.glassEffect(.regular, in: ConcentricRectangle(corners: .concentric(minimum: 18), isUniform: true))
		} else {
			self
				.background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
				.overlay(
					RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
						.strokeBorder(Color.primary.opacity(0.1), lineWidth: 0.75)
				)
		}
	}
	
	/// Prevents prose & forms from stretching edge-to-edge on the 7.6" unfolded inner screen.
	func duoReadableWidth(_ maxWidth: CGFloat = 720) -> some View {
		frame(maxWidth: maxWidth)
			.frame(maxWidth: .infinity)
	}
}

// MARK: - Duo Posture Badge Pill

struct DuoPosturePill: View {
	@ObservedObject private var duo = DuoEnvironmentState.shared
	
	var body: some View {
		HStack(spacing: 5) {
			Image(systemName: duo.posture.systemImage)
				.font(.caption2.weight(.semibold))
			Text(duo.posture.shortBadge)
				.font(.caption2.weight(.semibold))
		}
		.foregroundStyle(Color.accentColor)
		.padding(.horizontal, 9)
		.padding(.vertical, 4)
		.background(Color.accentColor.opacity(0.12), in: Capsule())
	}
}
