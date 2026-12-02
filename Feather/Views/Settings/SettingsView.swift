//
//  SettingsView.swift
//  Feather Duo
//
//  Adaptive Settings: single-column Form on 5.4" outer screen,
//  NavigationSplitView Settings Studio on 7.6" unfolded iPhone Duo display.
//

import SwiftUI
import NimbleViews
import UIKit
import Darwin
import IDeviceSwift

// MARK: - Split Settings Destination
enum DuoSettingsDestination: String, CaseIterable, Hashable {
	case duoStudio
	case appearance
	case appIcon
	case certificates
	case signingOptions
	case archive
	case installation
	case reset
	case about
}

// MARK: - View
struct SettingsView: View {
	@ObservedObject private var duo = DuoEnvironmentState.shared
	@AppStorage("feather.selectedCert") private var _storedSelectedCert: Int = 0
	@State private var _currentIcon: String? = UIApplication.shared.alternateIconName
	@State private var _selectedDestination: DuoSettingsDestination? = .duoStudio
	@State private var _columnVisibility: NavigationSplitViewVisibility = .all
	
	// MARK: Fetch
	@FetchRequest(
		entity: CertificatePair.entity(),
		sortDescriptors: [NSSortDescriptor(keyPath: \CertificatePair.date, ascending: false)],
		animation: .snappy
	) private var _certificates: FetchedResults<CertificatePair>
	
	private var selectedCertificate: CertificatePair? {
		guard
			_storedSelectedCert >= 0,
			_storedSelectedCert < _certificates.count
		else {
			return nil
		}
		return _certificates[_storedSelectedCert]
	}
	
	// MARK: Body
	var body: some View {
		if duo.shouldUseSplitLayout {
			_duoSplitSettings()
		} else {
			_compactSettings()
		}
	}
}

// MARK: - Duo Split Settings (7.6" Inner Display)
extension SettingsView {
	@ViewBuilder
	private func _duoSplitSettings() -> some View {
		NavigationSplitView(columnVisibility: $_columnVisibility) {
			List(selection: $_selectedDestination) {
				Section {
					NavigationLink(value: DuoSettingsDestination.about) {
						Label {
							VStack(alignment: .leading, spacing: 2) {
								Text("Feather Duo")
									.font(.headline)
								Text("Version \(Bundle.main.version) • iPhone Duo")
									.font(.caption)
									.foregroundStyle(.secondary)
							}
						} icon: {
							FRAppIconView(size: 32)
						}
					}
				}
				
				Section("Display & Style") {
					NavigationLink(value: DuoSettingsDestination.duoStudio) {
						Label("Duo Display & Style", systemImage: "rectangle.split.2x1")
					}
					NavigationLink(value: DuoSettingsDestination.appearance) {
						Label(.localized("Appearance"), systemImage: "paintbrush")
					}
					NavigationLink(value: DuoSettingsDestination.appIcon) {
						Label(.localized("App Icon"), systemImage: "app.badge")
					}
				}
				
				Section(.localized("Certificates")) {
					NavigationLink(value: DuoSettingsDestination.certificates) {
						Label(.localized("Certificates"), systemImage: "checkmark.seal")
					}
				}
				
				Section(.localized("Features")) {
					NavigationLink(value: DuoSettingsDestination.signingOptions) {
						Label(.localized("Signing Options"), systemImage: "signature")
					}
					NavigationLink(value: DuoSettingsDestination.archive) {
						Label(.localized("Archive & Compression"), systemImage: "archivebox")
					}
					NavigationLink(value: DuoSettingsDestination.installation) {
						Label(.localized("Installation"), systemImage: "arrow.down.circle")
					}
				}
				
				_directories()
				
				Section {
					NavigationLink(value: DuoSettingsDestination.reset) {
						Label(.localized("Reset"), systemImage: "trash")
					}
				}
			}
			.listStyle(.sidebar)
			.navigationTitle(.localized("Settings"))
			.navigationSplitViewColumnWidth(min: 250, ideal: 295, max: 350)
		} detail: {
			NavigationStack {
				_detailView(for: _selectedDestination ?? .duoStudio)
			}
		}
		.navigationSplitViewStyle(.balanced)
	}
	
	@ViewBuilder
	private func _detailView(for destination: DuoSettingsDestination) -> some View {
		switch destination {
		case .duoStudio: DuoSettingsView()
		case .appearance: AppearanceView()
		case .appIcon: AppIconView(currentIcon: $_currentIcon)
		case .certificates: CertificatesView()
		case .signingOptions: ConfigurationView()
		case .archive: ArchiveView()
		case .installation: InstallationView()
		case .reset: ResetView()
		case .about: AboutView()
		}
	}
}

// MARK: - Compact Settings (5.4" Outer Display)
extension SettingsView {
	@ViewBuilder
	private func _compactSettings() -> some View {
		NBNavigationView(.localized("Settings")) {
			Form {
				Section {
					NavigationLink(destination: AboutView()) {
						Label {
							VStack(alignment: .leading, spacing: 2) {
								Text("Feather Duo")
									.font(.headline)
								Text("Version \(Bundle.main.version) • Built for iPhone Duo")
									.font(.caption)
									.foregroundStyle(.secondary)
							}
						} icon: {
							FRAppIconView(size: 32)
						}
					}
				}
				
				Section("Display & Style") {
					NavigationLink(destination: DuoSettingsView()) {
						HStack {
							Label("Duo Display & Style", systemImage: "rectangle.split.2x1")
							Spacer()
							DuoPosturePill()
						}
					}
					NavigationLink(destination: AppearanceView()) {
						Label(.localized("Appearance"), systemImage: "paintbrush")
					}
					NavigationLink(destination: AppIconView(currentIcon: $_currentIcon)) {
						Label(.localized("App Icon"), systemImage: "app.badge")
					}
				}
				
				NBSection(.localized("Certificates")) {
					if let cert = selectedCertificate {
						CertificatesCellView(cert: cert)
					} else {
						Text(.localized("No Certificate"))
							.font(.footnote)
							.foregroundColor(.disabled())
					}
					NavigationLink(destination: CertificatesView()) {
						Label(.localized("Certificates"), systemImage: "checkmark.seal")
					}
				} footer: {
					Text(.localized("Add and manage certificates used for signing applications."))
				}
				
				NBSection(.localized("Features")) {
					NavigationLink(destination: ConfigurationView()) {
						Label(.localized("Signing Options"), systemImage: "signature")
					}
					NavigationLink(destination: ArchiveView()) {
						Label(.localized("Archive & Compression"), systemImage: "archivebox")
					}
					NavigationLink(destination: InstallationView()) {
						Label(.localized("Installation"), systemImage: "arrow.down.circle")
					}
				} footer: {
					Text(.localized("Configure the apps way of installing, its zip compression levels, and custom modifications to apps."))
				}
				
				_directories()
				
				Section {
					NavigationLink(destination: ResetView()) {
						Label(.localized("Reset"), systemImage: "trash")
					}
				} footer: {
					Text(.localized("Reset the applications sources, certificates, apps, and general contents."))
				}
			}
		}
	}
	
	@ViewBuilder
	private func _directories() -> some View {
		NBSection(.localized("Misc")) {
			Button(.localized("Open Documents"), systemImage: "folder") {
				UIApplication.open(URL.documentsDirectory.toSharedDocumentsURL()!)
			}
			Button(.localized("Open Archives"), systemImage: "folder") {
				UIApplication.open(FileManager.default.archives.toSharedDocumentsURL()!)
			}
			Button(.localized("Open Certificates"), systemImage: "folder") {
				UIApplication.open(FileManager.default.certificates.toSharedDocumentsURL()!)
			}
		} footer: {
			Text(.localized("All of the apps files are contained in the documents directory, here are some quick links to these."))
		}
	}
}
