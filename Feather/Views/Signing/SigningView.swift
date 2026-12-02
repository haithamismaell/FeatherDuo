//
//  SigningView.swift
//  Feather Duo
//
//  Adaptive Signing Studio: streamlined form on 5.4" outer screen,
//  hinge-aware Two-Pane Signing Studio on 7.6" unfolded iPhone Duo display
//  with Liquid Glass bottom safe-area signing bar.
//

import SwiftUI
import PhotosUI
import NimbleViews

// MARK: - View
struct SigningView: View {
	@Environment(\.dismiss) var dismiss
	@ObservedObject private var duo = DuoEnvironmentState.shared
	@StateObject private var _optionsManager = OptionsManager.shared
	
	@State private var _temporaryOptions: Options = OptionsManager.shared.options
	@State private var _temporaryCertificate: Int
	@State private var _isAltPickerPresenting = false
	@State private var _isFilePickerPresenting = false
	@State private var _isImagePickerPresenting = false
	@State private var _isSigning = false
	@State private var _selectedPhoto: PhotosPickerItem? = nil
	@State var appIcon: UIImage?
	
	// MARK: Fetch
	@FetchRequest(
		entity: CertificatePair.entity(),
		sortDescriptors: [NSSortDescriptor(keyPath: \CertificatePair.date, ascending: false)],
		animation: .snappy
	) private var certificates: FetchedResults<CertificatePair>
	
	private func _selectedCert() -> CertificatePair? {
		guard certificates.indices.contains(_temporaryCertificate) else { return nil }
		return certificates[_temporaryCertificate]
	}
	
	var app: AppInfoPresentable
	
	init(app: AppInfoPresentable) {
		self.app = app
		let storedCert = UserDefaults.standard.integer(forKey: "feather.selectedCert")
		__temporaryCertificate = State(initialValue: storedCert)
	}
	
	// MARK: Body
	var body: some View {
		NBNavigationView("", displayMode: .inline) {
			Group {
				if duo.shouldUseSplitLayout {
					_duoSplitSigningCanvas()
				} else {
					_compactSigningForm()
				}
			}
			.safeAreaInset(edge: .bottom) {
				_liquidGlassSigningBar()
			}
			.toolbar {
				NBToolbarButton(role: .dismiss)
				ToolbarItem(placement: .principal) {
					HStack(spacing: 8) {
						Image("Glyph")
							.resizable()
							.scaledToFit()
							.frame(height: 30)
						if duo.shouldUseSplitLayout {
							DuoPosturePill()
						}
					}
				}
				NBToolbarButton(
					.localized("Reset"),
					systemImage: "arrow.counterclockwise",
					style: .text,
					placement: .topBarTrailing
				) {
					_temporaryOptions = OptionsManager.shared.options
					appIcon = nil
				}
			}
			.sheet(isPresented: $_isAltPickerPresenting) {
				SigningAlternativeIconView(app: app, appIcon: $appIcon, isModifing: .constant(true))
			}
			.duoFileImporter(
				isPresented: $_isFilePickerPresenting,
				allowedContentTypes: [.image]
			) { urls in
				guard let selectedFileURL = urls.first else { return }
				self.appIcon = UIImage.fromFile(selectedFileURL)?.resizeToSquare()
			}
			.photosPicker(isPresented: $_isImagePickerPresenting, selection: $_selectedPhoto)
			.onChange(of: _selectedPhoto) { newValue in
				guard let newValue else { return }
				
				Task {
					if let data = try? await newValue.loadTransferable(type: Data.self),
					   let image = UIImage(data: data)?.resizeToSquare() {
						appIcon = image
					}
				}
			}
			.disabled(_isSigning)
			.animation(.smooth, value: _isSigning)
		}
		.onAppear {
			// ppq protection
			if
				_optionsManager.options.ppqProtection,
				let identifier = app.identifier,
				let cert = _selectedCert(),
				cert.ppQCheck
			{
				_temporaryOptions.appIdentifier = "\(identifier).\(_optionsManager.options.ppqString)"
			}
			
			if
				let currentBundleId = app.identifier,
				let newBundleId = _temporaryOptions.identifiers[currentBundleId]
			{
				_temporaryOptions.appIdentifier = newBundleId
			}
			
			if
				let currentName = app.name,
				let newName = _temporaryOptions.displayNames[currentName]
			{
				_temporaryOptions.appName = newName
			}
		}
	}
}

// MARK: - Duo Two-Pane Signing Studio & Compact Form
extension SigningView {
	@ViewBuilder
	private func _duoSplitSigningCanvas() -> some View {
		HStack(spacing: duo.hingeSafeGutter) {
			// Left Pane: App Identity & Certificate (left of fold)
			Form {
				_customizationOptions(for: app)
				_cert()
			}
			.scrollContentBackground(.hidden)
			.background(Color(.systemGroupedBackground))
			
			// Right Pane: Tweaks, Injection & Signing Properties (right of fold)
			Form {
				_customizationProperties(for: app)
				SigningOptionsView(
					options: $_temporaryOptions,
					temporaryOptions: _optionsManager.options
				)
			}
			.scrollContentBackground(.hidden)
			.background(Color(.systemGroupedBackground))
		}
		.background(Color(.systemGroupedBackground))
	}
	
	@ViewBuilder
	private func _compactSigningForm() -> some View {
		Form {
			_customizationOptions(for: app)
			_cert()
			_customizationProperties(for: app)
		}
	}
	
	@ViewBuilder
	private func _liquidGlassSigningBar() -> some View {
		HStack {
			Button {
				_start()
			} label: {
				HStack(spacing: 10) {
					if _isSigning {
						ProgressView()
							.tint(.white)
					} else {
						Image(systemName: "signature")
							.font(.headline)
					}
					Text(_isSigning ? .localized("Signing…") : .localized("Start Signing"))
						.font(.headline)
				}
				.foregroundStyle(.white)
				.frame(maxWidth: duo.shouldUseSplitLayout ? 360 : .infinity)
				.padding(.vertical, 14)
				.padding(.horizontal, 24)
				.background(Color.accentColor.gradient, in: Capsule())
				.duoLiquidGlassCapsule(tint: Color.accentColor)
				.shadow(color: Color.accentColor.opacity(0.28), radius: 12, y: 4)
			}
			.buttonStyle(.plain)
			.disabled(_isSigning)
		}
		.padding(.horizontal, 18)
		.padding(.vertical, 10)
		.frame(maxWidth: .infinity)
		.background(
			LinearGradient(
				colors: [Color(.systemGroupedBackground).opacity(0), Color(.systemGroupedBackground).opacity(0.92)],
				startPoint: .top,
				endPoint: .bottom
			)
			.ignoresSafeArea(edges: .bottom)
		)
	}
}

// MARK: - Extension: View
extension SigningView {
	@ViewBuilder
	private func _customizationOptions(for app: AppInfoPresentable) -> some View {
		NBSection(.localized("Customization")) {
			Menu {
				Button(.localized("Select Alternative Icon"), systemImage: "app.dashed") { _isAltPickerPresenting = true }
				Button(.localized("Choose from Files"), systemImage: "folder") { _isFilePickerPresenting = true }
				Button(.localized("Choose from Photos"), systemImage: "photo") { _isImagePickerPresenting = true }
			} label: {
				HStack(spacing: 14) {
					if let icon = appIcon {
						Image(uiImage: icon)
							.appIconStyle()
					} else {
						FRAppIconView(app: app, size: 56)
					}
					VStack(alignment: .leading, spacing: 2) {
						Text(_temporaryOptions.appName ?? app.name ?? .localized("Unknown"))
							.font(.headline)
							.foregroundStyle(.primary)
						Text("Tap icon to customize")
							.font(.caption)
							.foregroundStyle(.secondary)
					}
				}
			}
			
			_infoCell(.localized("Name"), desc: _temporaryOptions.appName ?? app.name) {
				SigningPropertiesView(
					title: .localized("Name"),
					initialValue: _temporaryOptions.appName ?? (app.name ?? ""),
					bindingValue: $_temporaryOptions.appName
				)
			}
			_infoCell(.localized("Identifier"), desc: _temporaryOptions.appIdentifier ?? app.identifier) {
				SigningPropertiesView(
					title: .localized("Identifier"),
					initialValue: _temporaryOptions.appIdentifier ?? (app.identifier ?? ""),
					bindingValue: $_temporaryOptions.appIdentifier
				)
			}
			_infoCell(.localized("Version"), desc: _temporaryOptions.appVersion ?? app.version) {
				SigningPropertiesView(
					title: .localized("Version"),
					initialValue: _temporaryOptions.appVersion ?? (app.version ?? ""),
					bindingValue: $_temporaryOptions.appVersion
				)
			}
		}
	}
	
	@ViewBuilder
	private func _cert() -> some View {
		NBSection(.localized("Signing")) {
			if let cert = _selectedCert() {
				NavigationLink {
					CertificatesView(selectedCert: $_temporaryCertificate)
				} label: {
					CertificatesCellView(cert: cert)
				}
			} else {
				Text(.localized("No Certificate"))
					.font(.footnote)
					.foregroundColor(.disabled())
			}
		}
	}
	
	@ViewBuilder
	private func _customizationProperties(for app: AppInfoPresentable) -> some View {
		NBSection(.localized("Advanced")) {
			DisclosureGroup(.localized("Modify")) {
				NavigationLink(.localized("Existing Dylibs")) {
					SigningDylibView(
						app: app,
						options: $_temporaryOptions.optional()
					)
				}
				
				NavigationLink(.localized("Frameworks & PlugIns")) {
					SigningFrameworksView(
						app: app,
						options: $_temporaryOptions.optional()
					)
				}
				
				NavigationLink(.localized("Entitlements") + " (BETA)") {
					SigningEntitlementsView(
						bindingValue: $_temporaryOptions.appEntitlementsFile
					)
				}
				
				NavigationLink(.localized("Tweaks")) {
					SigningTweaksView(
						options: $_temporaryOptions
					)
				}
			}
			
			if !duo.shouldUseSplitLayout {
				NavigationLink(.localized("Properties")) {
					Form {
						SigningOptionsView(
							options: $_temporaryOptions,
							temporaryOptions: _optionsManager.options
						)
					}
					.navigationTitle(.localized("Properties"))
				}
			}
		}
	}
	
	@ViewBuilder
	private func _infoCell<V: View>(_ title: String, desc: String?, @ViewBuilder destination: () -> V) -> some View {
		NavigationLink {
			destination()
		} label: {
			LabeledContent(title) {
				Text(desc ?? .localized("Unknown"))
			}
		}
	}
}

// MARK: - Extension: View (Signing Execution)
extension SigningView {
	private func _start() {
		guard
			_selectedCert() != nil || _temporaryOptions.signingOption != .default
		else {
			UIAlertController.showAlertWithOk(
				title: .localized("No Certificate"),
				message: .localized("Please go to settings and import a valid certificate"),
				isCancel: true
			)
			return
		}

		let generator = UIImpactFeedbackGenerator(style: .light)
		generator.impactOccurred()
		_isSigning = true
		
		FR.signPackageFile(
			app,
			using: _temporaryOptions,
			icon: appIcon,
			certificate: _selectedCert()
		) { error in
			if let error {
				let ok = UIAlertAction(title: .localized("Dismiss"), style: .cancel) { _ in
					dismiss()
				}
				
				UIAlertController.showAlert(
					title: "Error",
					message: error.localizedDescription,
					actions: [ok]
				)
			} else {
				if
					_temporaryOptions.post_deleteAppAfterSigned,
					!app.isSigned
				{
					Storage.shared.deleteApp(for: app)
				}
				
				if _temporaryOptions.post_installAppAfterSigned {
					DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
						NotificationCenter.default.post(name: Notification.Name("Feather.installApp"), object: nil)
					}
				}
				dismiss()
			}
		}
	}
}
