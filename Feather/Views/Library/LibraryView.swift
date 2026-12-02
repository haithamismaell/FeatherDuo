//
//  LibraryView.swift
//  Feather Duo
//
//  Adaptive Library view: compact push/sheet flow on 5.4" outer screen,
//  NavigationSplitView with live App Inspector on 7.6" unfolded iPhone Duo display.
//

import SwiftUI
import CoreData
import NimbleViews

// MARK: - View
struct LibraryView: View {
	@ObservedObject private var duo = DuoEnvironmentState.shared
	@StateObject var downloadManager = DownloadManager.shared
	@StateObject var updateManager = UpdateManager.shared
	
	@State private var _selectedInfoAppPresenting: AnyApp?
	@State private var _selectedSigningAppPresenting: AnyApp?
	@State private var _selectedInstallAppPresenting: AnyApp?
	@State private var _inspectedAppUUID: String?
	@State private var _columnVisibility: NavigationSplitViewVisibility = .all
	
	@State private var _isImportingPresenting = false
	@State private var _isDownloadingPresenting = false
	@State private var _alertDownloadString: String = ""
	@State private var _updateCheckRotation = 0.0
	@State private var _isUpdateCheckCompleteVisible = false
	
	// MARK: Selection State
	@State private var _selectedAppUUIDs: Set<String> = []
	@State private var _editMode: EditMode = .inactive
	
	@State private var _searchText = ""
	@State private var _selectedScope: Scope = .all
	
	@Namespace private var _namespace
	
	private func filteredAndSortedApps<T>(from apps: FetchedResults<T>) -> [T] where T: NSManagedObject {
		apps.filter {
			_searchText.isEmpty ||
				(($0.value(forKey: "name") as? String)?.localizedCaseInsensitiveContains(_searchText) ?? false)
		}
	}
	
	private var _filteredSignedApps: [Signed] {
		filteredAndSortedApps(from: _signedApps)
	}
	
	private var _filteredImportedApps: [Imported] {
		filteredAndSortedApps(from: _importedApps)
	}
	
	private var _inspectedApp: AppInfoPresentable? {
		guard let uuid = _inspectedAppUUID else { return nil }
		if let signed = _signedApps.first(where: { $0.uuid == uuid }) {
			return signed
		}
		if let imported = _importedApps.first(where: { $0.uuid == uuid }) {
			return imported
		}
		return nil
	}
	
	// MARK: Fetch
	@FetchRequest(
		entity: Signed.entity(),
		sortDescriptors: [NSSortDescriptor(keyPath: \Signed.date, ascending: false)],
		animation: .snappy
	) private var _signedApps: FetchedResults<Signed>
	
	@FetchRequest(
		entity: Imported.entity(),
		sortDescriptors: [NSSortDescriptor(keyPath: \Imported.date, ascending: false)],
		animation: .snappy
	) private var _importedApps: FetchedResults<Imported>
	
	@FetchRequest(
		entity: AltSource.entity(),
		sortDescriptors: [NSSortDescriptor(keyPath: \AltSource.name, ascending: true)],
		animation: .snappy
	) private var _sources: FetchedResults<AltSource>
	
	// MARK: Body
	var body: some View {
		Group {
			if duo.shouldUseSplitLayout {
				_duoSplitBody()
			} else {
				_compactBody()
			}
		}
		.sheet(item: $_selectedInfoAppPresenting) { app in
			LibraryInfoView(app: app.base)
		}
		.sheet(item: $_selectedInstallAppPresenting) { app in
			InstallPreviewView(app: app.base, isSharing: app.archive)
				.presentationDetents([.height(220)])
				.presentationDragIndicator(.visible)
		}
		.fullScreenCover(item: $_selectedSigningAppPresenting) { app in
			SigningView(app: app.base)
				.compatNavigationTransition(id: app.base.uuid ?? "", ns: _namespace)
		}
		.duoFileImporter(
			isPresented: $_isImportingPresenting,
			allowedContentTypes: [.ipa, .tipa],
			allowsMultipleSelection: true
		) { urls in
			guard !urls.isEmpty else { return }
			
			for url in urls {
				let id = "FeatherManualDownload_\(UUID().uuidString)"
				let dl = downloadManager.startArchive(from: url, id: id)
				try? downloadManager.handlePachageFile(url: url, dl: dl)
			}
		}
		.alert(.localized("Import from URL"), isPresented: $_isDownloadingPresenting) {
			TextField(.localized("URL"), text: $_alertDownloadString)
				.textInputAutocapitalization(.never)
			Button(.localized("Cancel"), role: .cancel) {
				_alertDownloadString = ""
			}
			Button(.localized("OK")) {
				if let url = URL(string: _alertDownloadString) {
					_ = downloadManager.startDownload(from: url, id: "FeatherManualDownload_\(UUID().uuidString)")
				}
			}
		}
		.onReceive(NotificationCenter.default.publisher(for: Notification.Name("Feather.installApp"))) { _ in
			if let latest = _signedApps.first {
				_selectedInstallAppPresenting = AnyApp(base: latest)
			}
		}
		.onChange(of: _editMode) { mode in
			if mode == .inactive {
				_selectedAppUUIDs.removeAll()
			}
		}
		.onChange(of: updateManager.isChecking) { isChecking in
			_handleUpdateCheckStateChange(isChecking)
		}
	}
}

// MARK: - Duo Split Layout (7.6" Unfolded Inner Display)
extension LibraryView {
	@ViewBuilder
	private func _duoSplitBody() -> some View {
		NavigationSplitView(columnVisibility: $_columnVisibility) {
			List {
				if
					!_filteredSignedApps.isEmpty,
					_selectedScope == .all || _selectedScope == .signed
				{
					Section {
						ForEach(_filteredSignedApps, id: \.uuid) { app in
							LibraryCellView(
								app: app,
								selectedInfoAppPresenting: $_selectedInfoAppPresenting,
								selectedSigningAppPresenting: $_selectedSigningAppPresenting,
								selectedInstallAppPresenting: $_selectedInstallAppPresenting,
								selectedAppUUIDs: $_selectedAppUUIDs,
								isInspected: _inspectedAppUUID == app.uuid,
								embeddedInSplitList: true,
								onInspect: { _inspectedAppUUID = app.uuid }
							)
							.compatMatchedTransitionSource(id: app.uuid ?? "", ns: _namespace)
						}
					} header: {
						HStack {
							Text(.localized("Signed"))
							Spacer()
							Text("\(_filteredSignedApps.count)")
								.font(.caption.weight(.semibold))
								.foregroundStyle(.secondary)
						}
					}
				}
				
				if
					!_filteredImportedApps.isEmpty,
					_selectedScope == .all || _selectedScope == .imported
				{
					Section {
						ForEach(_filteredImportedApps, id: \.uuid) { app in
							LibraryCellView(
								app: app,
								selectedInfoAppPresenting: $_selectedInfoAppPresenting,
								selectedSigningAppPresenting: $_selectedSigningAppPresenting,
								selectedInstallAppPresenting: $_selectedInstallAppPresenting,
								selectedAppUUIDs: $_selectedAppUUIDs,
								isInspected: _inspectedAppUUID == app.uuid,
								embeddedInSplitList: true,
								onInspect: { _inspectedAppUUID = app.uuid }
							)
							.compatMatchedTransitionSource(id: app.uuid ?? "", ns: _namespace)
						}
					} header: {
						HStack {
							Text(.localized("Imported"))
							Spacer()
							Text("\(_filteredImportedApps.count)")
								.font(.caption.weight(.semibold))
								.foregroundStyle(.secondary)
						}
					}
				}
			}
			.listStyle(.insetGrouped)
			.navigationTitle(.localized("Library"))
			.searchable(text: $_searchText, placement: .platform())
			.compatSearchScopes($_selectedScope) {
				ForEach(Scope.allCases, id: \.displayName) { scope in
					Text(scope.displayName).tag(scope)
				}
			}
			.scrollDismissesKeyboard(.interactively)
			.overlay {
				if _filteredSignedApps.isEmpty && _filteredImportedApps.isEmpty {
					_emptyLibraryOverlay()
				}
			}
			.toolbar {
				_libraryToolbar()
			}
			.environment(\.editMode, $_editMode)
			.navigationSplitViewColumnWidth(min: 270, ideal: 315, max: 390)
		} detail: {
			NavigationStack {
				LibraryDuoInspectorView(
					app: _inspectedApp,
					signedCount: _signedApps.count,
					importedCount: _importedApps.count,
					onSign: { _selectedSigningAppPresenting = AnyApp(base: $0) },
					onInstall: { _selectedInstallAppPresenting = AnyApp(base: $0) },
					onExport: { _selectedInstallAppPresenting = AnyApp(base: $0, archive: true) },
					onInfo: { _selectedInfoAppPresenting = AnyApp(base: $0) },
					onImportFiles: { _isImportingPresenting = true },
					onImportURL: { _isDownloadingPresenting = true },
					onDelete: { app in
						if _inspectedAppUUID == app.uuid {
							_inspectedAppUUID = nil
						}
						Storage.shared.deleteApp(for: app)
					}
				)
			}
		}
		.navigationSplitViewStyle(.balanced)
	}
}

// MARK: - Compact Layout (5.4" Outer Display)
extension LibraryView {
	@ViewBuilder
	private func _compactBody() -> some View {
		NBNavigationView(.localized("Library")) {
			NBListAdaptable {
				if
					!_filteredSignedApps.isEmpty,
					_selectedScope == .all || _selectedScope == .signed
				{
					NBSection(
						.localized("Signed"),
						secondary: _filteredSignedApps.count.description
					) {
						ForEach(_filteredSignedApps, id: \.uuid) { app in
							LibraryCellView(
								app: app,
								selectedInfoAppPresenting: $_selectedInfoAppPresenting,
								selectedSigningAppPresenting: $_selectedSigningAppPresenting,
								selectedInstallAppPresenting: $_selectedInstallAppPresenting,
								selectedAppUUIDs: $_selectedAppUUIDs
							)
							.compatMatchedTransitionSource(id: app.uuid ?? "", ns: _namespace)
						}
					}
				}
				
				if
					!_filteredImportedApps.isEmpty,
					_selectedScope == .all || _selectedScope == .imported
				{
					NBSection(
						.localized("Imported"),
						secondary: _filteredImportedApps.count.description
					) {
						ForEach(_filteredImportedApps, id: \.uuid) { app in
							LibraryCellView(
								app: app,
								selectedInfoAppPresenting: $_selectedInfoAppPresenting,
								selectedSigningAppPresenting: $_selectedSigningAppPresenting,
								selectedInstallAppPresenting: $_selectedInstallAppPresenting,
								selectedAppUUIDs: $_selectedAppUUIDs
							)
							.compatMatchedTransitionSource(id: app.uuid ?? "", ns: _namespace)
						}
					}
				}
			}
			.searchable(text: $_searchText, placement: .platform())
			.compatSearchScopes($_selectedScope) {
				ForEach(Scope.allCases, id: \.displayName) { scope in
					Text(scope.displayName).tag(scope)
				}
			}
			.scrollDismissesKeyboard(.interactively)
			.overlay {
				if _filteredSignedApps.isEmpty && _filteredImportedApps.isEmpty {
					_emptyLibraryOverlay()
				}
			}
			.toolbar {
				_libraryToolbar()
			}
			.environment(\.editMode, $_editMode)
		}
	}
	
	@ViewBuilder
	private func _emptyLibraryOverlay() -> some View {
		if #available(iOS 17, *) {
			ContentUnavailableView {
				Label(.localized("No Apps"), systemImage: "questionmark.app.fill")
			} description: {
				Text(.localized("Get started by importing your first IPA file."))
			} actions: {
				Menu {
					_importActions()
				} label: {
					NBButton(.localized("Import"), style: .text)
				}
			}
		}
	}
	
	@ToolbarContentBuilder
	private func _libraryToolbar() -> some ToolbarContent {
		ToolbarItem(placement: .topBarLeading) {
			EditButton()
		}
		
		if _editMode.isEditing {
			ToolbarItem(placement: .topBarTrailing) {
				let allUUIDs = Set(_getAllApps().compactMap { $0.uuid })
				let signedUUIDs = Set(_filteredSignedApps.compactMap { $0.uuid })
				let importedUUIDs = Set(_filteredImportedApps.compactMap { $0.uuid })
				let allSelected = !allUUIDs.isEmpty && allUUIDs.isSubset(of: _selectedAppUUIDs)
				let signedSelected = !signedUUIDs.isEmpty && _selectedAppUUIDs == signedUUIDs
				let importedSelected = !importedUUIDs.isEmpty && _selectedAppUUIDs == importedUUIDs
				
				Menu {
					Button {
						_selectedAppUUIDs = allUUIDs
					} label: {
						Label(
							"\(String.localized("Select All")) (\(allUUIDs.count))",
							systemImage: allSelected ? "checkmark.circle.fill" : "checklist.checked"
						)
					}
					.disabled(allUUIDs.isEmpty)
					
					Button {
						_selectedAppUUIDs = signedUUIDs
					} label: {
						Label(
							"Select All Signed (\(signedUUIDs.count))",
							systemImage: signedSelected ? "checkmark.circle.fill" : "checkmark.seal"
						)
					}
					.disabled(signedUUIDs.isEmpty)
					
					Button {
						_selectedAppUUIDs = importedUUIDs
					} label: {
						Label(
							"Select All Imported (\(importedUUIDs.count))",
							systemImage: importedSelected ? "checkmark.circle.fill" : "shippingbox"
						)
					}
					.disabled(importedUUIDs.isEmpty)
					
					if !_selectedAppUUIDs.isEmpty {
						Divider()
						Button(role: .destructive) {
							_selectedAppUUIDs.removeAll()
						} label: {
							Label(.localized("Deselect All"), systemImage: "xmark.circle")
						}
					}
				} label: {
					Text(allSelected ? .localized("Deselect") : .localized("Select All"))
				}
				.disabled(allUUIDs.isEmpty)
			}
			
			NBToolbarButton(
				_selectedAppUUIDs.isEmpty
					? .localized("Delete")
					: "\(String.localized("Delete")) (\(_selectedAppUUIDs.count))",
				systemImage: "trash",
				placement: .topBarTrailing,
				isDisabled: _selectedAppUUIDs.isEmpty
			) {
				_bulkDeleteSelectedApps()
			}
		} else {
			ToolbarItem(placement: .topBarTrailing) {
				Button {
					Task {
						await _checkForUpdates()
					}
				} label: {
					Label {
						Text(.localized("Check for Updates"))
					} icon: {
						Image(systemName: _isUpdateCheckCompleteVisible ? "checkmark.circle.fill" : "arrow.triangle.2.circlepath")
							.rotationEffect(.degrees(_updateCheckRotation))
							.animation(
								updateManager.isChecking
									? .linear(duration: 0.8).repeatForever(autoreverses: false)
									: .default,
								value: _updateCheckRotation
							)
					}
					.labelStyle(.iconOnly)
				}
				.disabled(updateManager.isChecking)
			}
			
			NBToolbarMenu(
				.localized("Import"),
				systemImage: "plus",
				style: .icon,
				placement: .topBarTrailing
			) {
				_importActions()
			}
		}
	}
}

// MARK: - Extension: View
extension LibraryView {
	@ViewBuilder
	private func _importActions() -> some View {
		Button(.localized("Import from Files"), systemImage: "folder") {
			_isImportingPresenting = true
		}
		Button(.localized("Import from URL"), systemImage: "globe") {
			_isDownloadingPresenting = true
		}
	}
}

// MARK: - Extension: Bulk Delete & Updates
extension LibraryView {
	private func _bulkDeleteSelectedApps() {
		let selectedApps = _getAllApps().filter { app in
			guard let uuid = app.uuid else { return false }
			return _selectedAppUUIDs.contains(uuid)
		}
		
		for app in selectedApps {
			if _inspectedAppUUID == app.uuid {
				_inspectedAppUUID = nil
			}
			Storage.shared.deleteApp(for: app)
		}
		
		_selectedAppUUIDs.removeAll()
	}
	
	private func _getAllApps() -> [AppInfoPresentable] {
		var allApps: [AppInfoPresentable] = []
		
		if _selectedScope == .all || _selectedScope == .signed {
			allApps.append(contentsOf: _filteredSignedApps)
		}
		
		if _selectedScope == .all || _selectedScope == .imported {
			allApps.append(contentsOf: _filteredImportedApps)
		}
		
		return allApps
	}
	
	private func _checkForUpdates() async {
		let localApps = _signedApps.map { $0 as AppInfoPresentable } + _importedApps.map { $0 as AppInfoPresentable }
		await updateManager.checkForUpdates(
			sources: Array(_sources),
			localApps: localApps
		)
	}
	
	private func _handleUpdateCheckStateChange(_ isChecking: Bool) {
		if isChecking {
			_isUpdateCheckCompleteVisible = false
			_updateCheckRotation = 0
			withAnimation(.linear(duration: 0.8).repeatForever(autoreverses: false)) {
				_updateCheckRotation = 360
			}
		} else {
			withAnimation(.none) {
				_updateCheckRotation = 0
			}
			
			_isUpdateCheckCompleteVisible = true
			Task { @MainActor in
				try? await Task.sleep(nanoseconds: 900_000_000)
				if !updateManager.isChecking {
					_isUpdateCheckCompleteVisible = false
				}
			}
		}
	}
}

// MARK: - Extension: View (Sort)
extension LibraryView {
	enum Scope: CaseIterable {
		case all
		case signed
		case imported
		
		var displayName: String {
			switch self {
			case .all: return .localized("All")
			case .signed: return .localized("Signed")
			case .imported: return .localized("Imported")
			}
		}
	}
}
