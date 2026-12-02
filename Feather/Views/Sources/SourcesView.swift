//
//  SourcesView.swift
//  Feather Duo
//
//  Adaptive Sources view: compact push stack on 5.4" outer screen,
//  hinge-aware NavigationSplitView master-detail on 7.6" unfolded inner display.
//

import CoreData
import AltSourceKit
import SwiftUI
import NimbleViews

// MARK: - Selection Model
enum DuoSourceSelection: Hashable {
	case allRepositories
	case repository(NSManagedObjectID)
}

// MARK: - View
struct SourcesView: View {
	@Environment(\.horizontalSizeClass) private var horizontalSizeClass
	@ObservedObject private var duo = DuoEnvironmentState.shared
	@StateObject var viewModel = SourcesViewModel.shared
	
	@State private var _isAddingPresenting = false
	@State private var _addingSourceLoading = false
	@State private var _searchText = ""
	@State private var _splitSelection: DuoSourceSelection? = .allRepositories
	@State private var _columnVisibility: NavigationSplitViewVisibility = .all
	
	private var _filteredSources: [AltSource] {
		_sources.filter { _searchText.isEmpty || ($0.name?.localizedCaseInsensitiveContains(_searchText) ?? false) }
	}
	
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
		.sheet(isPresented: $_isAddingPresenting) {
			SourcesAddView()
		}
		.task(id: Array(_sources)) {
			await viewModel.fetchSources(_sources)
		}
	}
}

// MARK: - Duo Split Layout (7.6" Inner Display)
extension SourcesView {
	@ViewBuilder
	private func _duoSplitBody() -> some View {
		NavigationSplitView(columnVisibility: $_columnVisibility) {
			List(selection: $_splitSelection) {
				if !_filteredSources.isEmpty {
					Section {
						NavigationLink(value: DuoSourceSelection.allRepositories) {
							HStack(spacing: 14) {
								Image("Repositories").appIconStyle(size: 44)
								NBTitleWithSubtitleView(
									title: .localized("All Repositories"),
									subtitle: "\(_sources.count) \(_sources.count == 1 ? "source" : "sources")"
								)
							}
							.padding(.vertical, 4)
						}
					}
					
					Section {
						ForEach(_filteredSources) { source in
							NavigationLink(value: DuoSourceSelection.repository(source.objectID)) {
								SourcesCellView(source: source, embeddedInList: true)
							}
						}
					} header: {
						HStack {
							Text(.localized("Repositories"))
							Spacer()
							Text("\(_filteredSources.count)")
								.font(.caption.weight(.semibold))
								.foregroundStyle(.secondary)
						}
					}
				}
			}
			.listStyle(.sidebar)
			.navigationTitle(.localized("Sources"))
			.searchable(text: $_searchText, placement: .platform())
			.refreshable {
				await viewModel.fetchSources(_sources, refresh: true)
			}
			.overlay {
				if _filteredSources.isEmpty {
					_emptyState()
				}
			}
			.toolbar {
				ToolbarItem(placement: .topBarTrailing) {
					Button {
						_isAddingPresenting = true
					} label: {
						Label(.localized("Add Source"), systemImage: "plus")
					}
					.disabled(_addingSourceLoading)
				}
			}
			.navigationSplitViewColumnWidth(min: 250, ideal: 295, max: 350)
		} detail: {
			NavigationStack {
				_detailPane()
			}
		}
		.navigationSplitViewStyle(.balanced)
	}
	
	@ViewBuilder
	private func _detailPane() -> some View {
		if _sources.isEmpty {
			_duoEmptyDetailHero()
		} else {
			switch _splitSelection {
			case .repository(let objectID):
				if let source = _sources.first(where: { $0.objectID == objectID }) {
					SourceAppsView(object: [source], viewModel: viewModel)
						.id(objectID)
				} else {
					SourceAppsView(object: Array(_sources), viewModel: viewModel)
						.id("all-fallback")
				}
			case .allRepositories, .none:
				SourceAppsView(object: Array(_sources), viewModel: viewModel)
					.id("all-repos-\(_sources.count)")
			}
		}
	}
	
	@ViewBuilder
	private func _duoEmptyDetailHero() -> some View {
		VStack(spacing: 20) {
			Image(systemName: "globe.desk.fill")
				.font(.system(size: 52))
				.foregroundStyle(Color.accentColor.gradient)
				.padding(22)
				.duoLiquidGlassSurface(cornerRadius: 28)
			
			VStack(spacing: 6) {
				Text("Feather Duo Sources")
					.font(.title2.bold())
				Text("Add AltStore-compatible repositories to browse apps side-by-side on your iPhone Duo.")
					.font(.subheadline)
					.foregroundStyle(.secondary)
					.multilineTextAlignment(.center)
			}
			.frame(maxWidth: 360)
			
			DuoPosturePill()
			
			Button {
				_isAddingPresenting = true
			} label: {
				Label(.localized("Add Source"), systemImage: "plus.circle.fill")
					.font(.headline)
					.padding(.horizontal, 22)
					.padding(.vertical, 12)
			}
			.duoLiquidGlassCapsule(tint: Color.accentColor)
		}
		.padding(28)
		.frame(maxWidth: .infinity, maxHeight: .infinity)
		.navigationTitle(.localized("Repositories"))
	}
}

// MARK: - Compact Layout (5.4" Outer Display / Narrow Split View)
extension SourcesView {
	@ViewBuilder
	private func _compactBody() -> some View {
		NBNavigationView(.localized("Sources")) {
			NBListAdaptable {
				if !_filteredSources.isEmpty {
					Section {
						NavigationLink {
							SourceAppsView(object: Array(_sources), viewModel: viewModel)
						} label: {
							let isRegular = horizontalSizeClass != .compact
							HStack(spacing: 16) {
								Image("Repositories").appIconStyle()
								NBTitleWithSubtitleView(
									title: .localized("All Repositories"),
									subtitle: .localized("See all apps from your sources")
								)
							}
							.padding(isRegular ? 12 : 0)
							.background(
								isRegular
									? RoundedRectangle(cornerRadius: 20, style: .continuous)
										.fill(Color(.quaternarySystemFill))
									: nil
							)
						}
						.buttonStyle(.plain)
					}
					
					NBSection(
						.localized("Repositories"),
						secondary: _filteredSources.count.description
					) {
						ForEach(_filteredSources) { source in
							NavigationLink {
								SourceAppsView(object: [source], viewModel: viewModel)
							} label: {
								SourcesCellView(source: source)
							}
							.buttonStyle(.plain)
						}
					}
				}
			}
			.searchable(text: $_searchText, placement: .platform())
			.overlay {
				if _filteredSources.isEmpty {
					_emptyState()
				}
			}
			.toolbar {
				NBToolbarButton(
					.localized("Add Source"),
					systemImage: "plus",
					style: .icon,
					placement: .topBarTrailing,
					isDisabled: _addingSourceLoading
				) {
					_isAddingPresenting = true
				}
			}
			.refreshable {
				await viewModel.fetchSources(_sources, refresh: true)
			}
		}
	}
	
	@ViewBuilder
	private func _emptyState() -> some View {
		if #available(iOS 17, *) {
			ContentUnavailableView {
				Label(.localized("No Repositories"), systemImage: "globe.desk.fill")
			} description: {
				Text(.localized("Get started by adding your first repository."))
			} actions: {
				Button {
					_isAddingPresenting = true
				} label: {
					NBButton(.localized("Add Source"), style: .text)
				}
			}
		}
	}
}
