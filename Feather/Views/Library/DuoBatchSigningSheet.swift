//
//  DuoBatchSigningSheet.swift
//  Feather Duo
//
//  Batch Sign & Re-Sign Studio for Feather Duo v1.1.0.
//

import SwiftUI
import NimbleViews

struct DuoBatchSigningSheet: View {
	@Environment(\.dismiss) private var dismiss
	@StateObject private var _optionsManager = OptionsManager.shared
	@ObservedObject private var logger = DuoSigningLogger.shared
	
	let apps: [AppInfoPresentable]
	var onComplete: (() -> Void)? = nil
	
	@State private var _batchOptions: Options = OptionsManager.shared.options
	@State private var _selectedCertIndex: Int = UserDefaults.standard.integer(forKey: "feather.selectedCert")
	@State private var _isRunning = false
	@State private var _isFinished = false
	@State private var _completedCount = 0
	@State private var _itemStates: [String: BatchItemState] = [:]
	@State private var _isLogSheetPresenting = false
	
	enum BatchItemState: Equatable {
		case pending
		case signing
		case succeeded
		case failed(String)
	}
	
	@FetchRequest(
		entity: CertificatePair.entity(),
		sortDescriptors: [NSSortDescriptor(keyPath: \CertificatePair.date, ascending: false)],
		animation: .snappy
	) private var certificates: FetchedResults<CertificatePair>
	
	private var _selectedCert: CertificatePair? {
		guard certificates.indices.contains(_selectedCertIndex) else { return nil }
		return certificates[_selectedCertIndex]
	}
	
	private var _progress: Double {
		guard !apps.isEmpty else { return 0 }
		return Double(_completedCount) / Double(apps.count)
	}
	
	var body: some View {
		NavigationStack {
			Form {
				Section("1-Tap Presets") {
					DuoPresetPickerStrip(options: $_batchOptions)
						.listRowInsets(EdgeInsets(top: 6, leading: 12, bottom: 6, trailing: 12))
				}
				.disabled(_isRunning)
				
				Section("iPhone Duo Options") {
					Toggle(isOn: $_batchOptions.experiment_supportDuoSDK) {
						Label("Upscale SDK to 27.1", systemImage: "rectangle.split.2x1")
					}
					Toggle(isOn: $_batchOptions.experiment_unlockDuoOrientations) {
						Label("Unlock Duo Orientations & Split View", systemImage: "arrow.up.left.and.arrow.down.right")
					}
				}
				.disabled(_isRunning)
				
				Section(.localized("Certificate")) {
					if let cert = _selectedCert {
						NavigationLink {
							CertificatesView(selectedCert: $_selectedCertIndex)
						} label: {
							CertificatesCellView(cert: cert)
						}
						.disabled(_isRunning)
					} else {
						Text(.localized("No Certificate"))
							.font(.footnote)
							.foregroundStyle(.secondary)
					}
				}
				
				if _isRunning || _isFinished {
					Section("Progress") {
						VStack(alignment: .leading, spacing: 8) {
							HStack {
								Text(_isFinished ? "Batch Complete" : "Signing \(_completedCount) of \(apps.count)…")
									.font(.subheadline.weight(.semibold))
								Spacer()
								Text("\(Int(_progress * 100))%")
									.font(.caption.monospacedDigit())
									.foregroundStyle(.secondary)
							}
							ProgressView(value: _progress)
								.tint(Color.accentColor)
						}
						.padding(.vertical, 4)
					}
				}
				
				Section("Queue (\(apps.count))") {
					ForEach(apps, id: \.uuid) { app in
						let key = app.uuid ?? app.name ?? UUID().uuidString
						let state = _itemStates[key] ?? .pending
						HStack(spacing: 12) {
							FRAppIconView(app: app, size: 38)
							VStack(alignment: .leading, spacing: 2) {
								Text(app.name ?? .localized("Unknown"))
									.font(.subheadline.weight(.medium))
									.lineLimit(1)
								if case .failed(let msg) = state {
									Text(msg)
										.font(.caption2)
										.foregroundStyle(.red)
										.lineLimit(2)
								} else {
									Text(app.version ?? "")
										.font(.caption)
										.foregroundStyle(.secondary)
								}
							}
							Spacer()
							_stateIcon(for: state)
						}
					}
				}
			}
			.navigationTitle("Batch Sign (\(apps.count))")
			.navigationBarTitleDisplayMode(.inline)
			.toolbar {
				ToolbarItem(placement: .topBarLeading) {
					Button(_isFinished ? "Done" : "Close") {
						if _isFinished { onComplete?() }
						dismiss()
					}
					.disabled(_isRunning)
				}
				ToolbarItem(placement: .topBarTrailing) {
					Button {
						_isLogSheetPresenting = true
					} label: {
						Label("Console", systemImage: "terminal")
					}
				}
			}
			.safeAreaInset(edge: .bottom) {
				if !_isFinished {
					HStack {
						Button {
							Task { await _runBatch() }
						} label: {
							HStack(spacing: 8) {
								if _isRunning {
									ProgressView().tint(.white)
								} else {
									Image(systemName: "signature")
								}
								Text(_isRunning ? "Signing…" : "Sign \(apps.count) \(apps.count == 1 ? "App" : "Apps")")
									.font(.headline)
							}
							.foregroundStyle(.white)
							.frame(maxWidth: 360)
							.padding(.vertical, 14)
							.padding(.horizontal, 24)
							.background(Color.accentColor.gradient, in: Capsule())
							.duoLiquidGlassCapsule(tint: Color.accentColor)
						}
						.buttonStyle(.plain)
						.disabled(_isRunning || apps.isEmpty || (_selectedCert == nil && _batchOptions.signingOption == .default))
					}
					.padding(.horizontal, 18)
					.padding(.vertical, 10)
					.frame(maxWidth: .infinity)
				}
			}
			.sheet(isPresented: $_isLogSheetPresenting) {
				DuoSigningLogSheet()
			}
		}
	}
	
	@ViewBuilder
	private func _stateIcon(for state: BatchItemState) -> some View {
		switch state {
		case .pending:
			Image(systemName: "clock")
				.foregroundStyle(.secondary)
		case .signing:
			ProgressView()
		case .succeeded:
			Image(systemName: "checkmark.circle.fill")
				.foregroundStyle(.green)
		case .failed:
			Image(systemName: "xmark.circle.fill")
				.foregroundStyle(.red)
		}
	}
	
	private func _runBatch() async {
		guard !_isRunning else { return }
		_isRunning = true
		_isFinished = false
		_completedCount = 0
		
		logger.startSession(title: "Batch Signing \(apps.count) app(s)…")
		let cert = _selectedCert
		var successCount = 0
		var failCount = 0
		
		for app in apps {
			let key = app.uuid ?? app.name ?? UUID().uuidString
			_itemStates[key] = .signing
			logger.append("Starting \(app.name ?? "App")…", level: .info)
			
			// Prepare per-app options copy (without auto-popping install sheets mid-batch)
			var perAppOptions = _batchOptions
			perAppOptions.post_installAppAfterSigned = false
			if perAppOptions.ppqProtection,
			   let identifier = app.identifier,
			   let cert,
			   cert.ppQCheck {
				perAppOptions.appIdentifier = "\(identifier).\(perAppOptions.ppqString)"
			}
			
			let error: Error? = await withCheckedContinuation { continuation in
				FR.signPackageFile(
					app,
					using: perAppOptions,
					icon: nil,
					certificate: cert
				) { err in
					continuation.resume(returning: err)
				}
			}
			
			if let error {
				failCount += 1
				_itemStates[key] = .failed(error.localizedDescription)
				logger.append("Failed \(app.name ?? "App"): \(error.localizedDescription)", level: .error)
			} else {
				successCount += 1
				_itemStates[key] = .succeeded
				if perAppOptions.post_deleteAppAfterSigned && !app.isSigned {
					Storage.shared.deleteApp(for: app)
				}
			}
			_completedCount += 1
		}
		
		logger.finishSession(
			success: failCount == 0,
			message: "Batch finished: \(successCount) succeeded, \(failCount) failed."
		)
		UINotificationFeedbackGenerator().notificationOccurred(failCount == 0 ? .success : .warning)
		_isRunning = false
		_isFinished = true
	}
}
