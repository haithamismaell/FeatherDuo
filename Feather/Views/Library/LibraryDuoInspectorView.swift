//
//  LibraryDuoInspectorView.swift
//  Feather Duo
//
//  Side-by-side App Inspector & Workspace Dashboard for the 7.6" iPhone Duo inner display.
//

import SwiftUI
import NimbleViews

struct LibraryDuoInspectorView: View {
	@ObservedObject private var duo = DuoEnvironmentState.shared
	@ObservedObject private var updateManager = UpdateManager.shared
	
	let app: AppInfoPresentable?
	let signedCount: Int
	let importedCount: Int
	let onSign: (AppInfoPresentable) -> Void
	let onSignWithTweak: (AppInfoPresentable) -> Void
	let onInstall: (AppInfoPresentable) -> Void
	let onExport: (AppInfoPresentable) -> Void
	let onExportDuoPatched: (AppInfoPresentable) -> Void
	let onInfo: (AppInfoPresentable) -> Void
	let onImportFiles: () -> Void
	let onImportURL: () -> Void
	let onDelete: (AppInfoPresentable) -> Void
	
	var body: some View {
		ScrollView {
			if let app {
				_appInspector(for: app)
			} else {
				_workspaceDashboard()
			}
		}
		.background(Color(.systemGroupedBackground))
		.duoScreenDropTarget()
		.navigationTitle(app?.name ?? "Feather Duo")
		.navigationBarTitleDisplayMode(.inline)
	}
}

// MARK: - Selected App Inspector
extension LibraryDuoInspectorView {
	@ViewBuilder
	private func _appInspector(for app: AppInfoPresentable) -> some View {
		let cert = Storage.shared.getCertificate(from: app)
		let certInfo = cert?.expiration?.expirationInfo()
		let certRevoked = cert?.revoked == true
		let minOS: String? = {
			guard let dir = Storage.shared.getAppDirectory(for: app) else { return nil }
			return Bundle(url: dir)?.minimumOSVersion
		}()
		let duoInspection: DuoAppSDKInspection? = {
			guard let dir = Storage.shared.getAppDirectory(for: app) else { return nil }
			return DuoSDKPatcher.inspectAppBundle(at: dir)
		}()
		
		VStack(spacing: 18) {
			// Hero Identity Card
			VStack(spacing: 14) {
				HStack(spacing: 16) {
					FRAppIconView(app: app, size: 78)
					
					VStack(alignment: .leading, spacing: 5) {
						Text(app.name ?? .localized("Unknown"))
							.font(.title2.bold())
							.lineLimit(2)
						
						Text(app.identifier ?? .localized("Unknown"))
							.font(.subheadline)
							.foregroundStyle(.secondary)
							.lineLimit(1)
						
						HStack(spacing: 8) {
							_statusBadge(
								title: app.isSigned ? .localized("Signed") : .localized("Imported"),
								icon: app.isSigned ? "checkmark.seal.fill" : "shippingbox.fill",
								color: app.isSigned ? .green : Color.accentColor
							)
							
							if let version = app.version {
								_statusBadge(title: "v\(version)", icon: "tag.fill", color: .secondary)
							}
						}
					}
					
					Spacer(minLength: 0)
				}
				
				// Primary Action Bar
				HStack(spacing: 10) {
					if app.isSigned {
						Button {
							onInstall(app)
						} label: {
							Label(.localized("Install"), systemImage: "square.and.arrow.down.fill")
								.font(.subheadline.weight(.semibold))
								.frame(maxWidth: .infinity)
								.padding(.vertical, 11)
						}
						.buttonStyle(.borderedProminent)
						
						Button {
							onSign(app)
						} label: {
							Label(.localized("Re-sign"), systemImage: "signature")
								.font(.subheadline.weight(.semibold))
								.frame(maxWidth: .infinity)
								.padding(.vertical, 11)
						}
						.buttonStyle(.bordered)
					} else {
						Button {
							onSign(app)
						} label: {
							Label(.localized("Sign"), systemImage: "signature")
								.font(.subheadline.weight(.semibold))
								.frame(maxWidth: .infinity)
								.padding(.vertical, 11)
						}
						.buttonStyle(.borderedProminent)
						
						Button {
							onInstall(app)
						} label: {
							Label(.localized("Install"), systemImage: "square.and.arrow.down")
								.font(.subheadline.weight(.semibold))
								.frame(maxWidth: .infinity)
								.padding(.vertical, 11)
						}
						.buttonStyle(.bordered)
					}
				}
			}
			.padding(18)
			.duoConcentricCard(useGlass: duo.glassSurfaceEnabled)
			
			// Quick Utilities Grid
			LazyVGrid(columns: [GridItem(.adaptive(minimum: 130), spacing: 10)], spacing: 10) {
				if app.isSigned, let id = app.identifier {
					_utilityButton(title: .localized("Open"), icon: "app.badge.checkmark") {
						UIApplication.openApp(with: id)
					}
				}
				
				if app.isSigned {
					_utilityButton(title: .localized("Export"), icon: "square.and.arrow.up") {
						onExport(app)
					}
				}
				
				_utilityButton(title: "Sign + Tweak", icon: "syringe") {
					onSignWithTweak(app)
				}
				
				_utilityButton(title: "Duo IPA (27.1)", icon: "wand.and.stars") {
					onExportDuoPatched(app)
				}
				
				_utilityButton(title: .localized("Get Info"), icon: "info.circle") {
					onInfo(app)
				}
				
				if let dir = Storage.shared.getUuidDirectory(for: app)?.toSharedDocumentsURL() {
					_utilityButton(title: .localized("Open in Files"), icon: "folder") {
						UIApplication.open(dir)
					}
				}
			}
			
			// Pre-Flight Duo Readiness Card
			if let duoInspection {
				DuoReadinessCardView(inspection: duoInspection)
			}
			
			// Certificate Card (if signed)
			if let cert {
				VStack(alignment: .leading, spacing: 10) {
					HStack {
						Label(.localized("Certificate"), systemImage: "checkmark.seal")
							.font(.headline)
						Spacer()
						if certRevoked {
							_statusBadge(title: .localized("Revoked"), icon: "exclamationmark.triangle.fill", color: .red)
						} else if let certInfo {
							_statusBadge(title: certInfo.formatted, icon: "clock", color: certInfo.color)
						}
					}
					
					CertificatesCellView(cert: cert)
				}
				.padding(16)
				.duoConcentricCard(useGlass: duo.glassSurfaceEnabled)
			}
			
			// Metadata Card
			VStack(alignment: .leading, spacing: 10) {
				Label(.localized("Package Details"), systemImage: "doc.text.magnifyingglass")
					.font(.headline)
				
				Divider()
				
				if let id = app.identifier {
					_metaRow(title: .localized("Identifier"), value: id)
				}
				if let version = app.version {
					_metaRow(title: .localized("Version"), value: version)
				}
				if let minOS {
					_metaRow(title: .localized("Minimum OS"), value: "iOS \(minOS)")
				}
				if let date = app.date {
					_metaRow(title: .localized("Date Added"), value: date.formatted(date: .abbreviated, time: .shortened))
				}
			}
			.padding(16)
			.duoConcentricCard(useGlass: duo.glassSurfaceEnabled)
			
			// Destructive Action
			Button(role: .destructive) {
				onDelete(app)
			} label: {
				Label(.localized("Delete"), systemImage: "trash")
					.font(.subheadline.weight(.semibold))
					.frame(maxWidth: .infinity)
					.padding(.vertical, 12)
			}
			.buttonStyle(.bordered)
			.tint(.red)
		}
		.padding(20)
		.duoReadableWidth(640)
	}
}

// MARK: - Empty Selection Workspace Dashboard
extension LibraryDuoInspectorView {
	@ViewBuilder
	private func _workspaceDashboard() -> some View {
		VStack(spacing: 18) {
			VStack(spacing: 14) {
				HStack(spacing: 14) {
					FRAppIconView(size: 56)
					VStack(alignment: .leading, spacing: 4) {
						Text("Feather Duo")
							.font(.title2.bold())
						Text("Select an app from your library to inspect, re-sign, or install.")
							.font(.subheadline)
							.foregroundStyle(.secondary)
					}
					Spacer()
				}
				
				HStack(spacing: 8) {
					DuoPosturePill()
					
					Text(duo.canvasDimensionsDescription)
						.font(.caption2.monospacedDigit())
						.foregroundStyle(.secondary)
						.padding(.horizontal, 9)
						.padding(.vertical, 4)
						.background(Color(.tertiarySystemFill), in: Capsule())
					
					Spacer()
				}
			}
			.padding(18)
			.duoConcentricCard(useGlass: duo.glassSurfaceEnabled)
			
			HStack(spacing: 12) {
				_statCard(title: .localized("Signed"), count: signedCount, icon: "checkmark.seal.fill", color: .green)
				_statCard(title: .localized("Imported"), count: importedCount, icon: "shippingbox.fill", color: Color.accentColor)
			}
			
			VStack(alignment: .leading, spacing: 12) {
				Text("Quick Import")
					.font(.headline)
				
				HStack(spacing: 10) {
					Button(action: onImportFiles) {
						Label(.localized("Import from Files"), systemImage: "folder.badge.plus")
							.font(.subheadline.weight(.semibold))
							.frame(maxWidth: .infinity)
							.padding(.vertical, 12)
					}
					.buttonStyle(.borderedProminent)
					
					Button(action: onImportURL) {
						Label(.localized("Import from URL"), systemImage: "globe")
							.font(.subheadline.weight(.semibold))
							.frame(maxWidth: .infinity)
							.padding(.vertical, 12)
					}
					.buttonStyle(.bordered)
				}
			}
			.padding(18)
			.duoConcentricCard(useGlass: duo.glassSurfaceEnabled)
		}
		.padding(20)
		.duoReadableWidth(640)
	}
	
	@ViewBuilder
	private func _statCard(title: String, count: Int, icon: String, color: Color) -> some View {
		VStack(alignment: .leading, spacing: 8) {
			HStack {
				Image(systemName: icon)
					.foregroundStyle(color)
				Spacer()
				Text("\(count)")
					.font(.title2.bold().monospacedDigit())
			}
			Text(title)
				.font(.subheadline)
				.foregroundStyle(.secondary)
		}
		.padding(16)
		.frame(maxWidth: .infinity, alignment: .leading)
		.duoConcentricCard(useGlass: duo.glassSurfaceEnabled)
	}
	
	@ViewBuilder
	private func _utilityButton(title: String, icon: String, action: @escaping () -> Void) -> some View {
		Button(action: action) {
			VStack(spacing: 6) {
				Image(systemName: icon)
					.font(.title3)
					.foregroundStyle(Color.accentColor)
				Text(title)
					.font(.caption.weight(.medium))
					.foregroundStyle(.primary)
					.lineLimit(1)
			}
			.frame(maxWidth: .infinity)
			.padding(.vertical, 12)
			.padding(.horizontal, 8)
		}
		.buttonStyle(.plain)
		.duoConcentricCard(useGlass: duo.glassSurfaceEnabled, fallbackRadius: 16)
	}
	
	@ViewBuilder
	private func _statusBadge(title: String, icon: String, color: Color) -> some View {
		Label(title, systemImage: icon)
			.font(.caption.weight(.semibold))
			.foregroundStyle(color)
			.padding(.horizontal, 8)
			.padding(.vertical, 3)
			.background(color.opacity(0.14), in: Capsule())
	}
	
	@ViewBuilder
	private func _metaRow(title: String, value: String) -> some View {
		LabeledContent(title) {
			Text(value)
				.foregroundStyle(.secondary)
				.multilineTextAlignment(.trailing)
		}
		.font(.subheadline)
		.copyableText(value)
	}
}
