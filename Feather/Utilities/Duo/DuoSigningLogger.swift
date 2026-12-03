//
//  DuoSigningLogger.swift
//  Feather Duo
//
//  Live signing console logger & collapsible log viewer for Feather Duo v1.1.0.
//

import SwiftUI
import UIKit

struct DuoLogEntry: Identifiable, Equatable {
	enum Level: String {
		case info
		case success
		case warning
		case error
		
		var icon: String {
			switch self {
			case .info: return "info.circle.fill"
			case .success: return "checkmark.circle.fill"
			case .warning: return "exclamationmark.triangle.fill"
			case .error: return "xmark.octagon.fill"
			}
		}
		
		var color: Color {
			switch self {
			case .info: return .secondary
			case .success: return .green
			case .warning: return .orange
			case .error: return .red
			}
		}
	}
	
	let id = UUID()
	let timestamp = Date()
	let level: Level
	let message: String
	
	var formattedTime: String {
		Self.formatter.string(from: timestamp)
	}
	
	private static let formatter: DateFormatter = {
		let f = DateFormatter()
		f.dateFormat = "HH:mm:ss"
		return f
	}()
}

@MainActor
final class DuoSigningLogger: ObservableObject {
	static let shared = DuoSigningLogger()
	
	@Published private(set) var entries: [DuoLogEntry] = []
	@Published var isSessionActive: Bool = false
	
	private init() {}
	
	func startSession(title: String) {
		entries.removeAll()
		isSessionActive = true
		append(title, level: .info)
	}
	
	func append(_ message: String, level: DuoLogEntry.Level = .info) {
		entries.append(DuoLogEntry(level: level, message: message))
		if entries.count > 250 {
			entries.removeFirst(entries.count - 250)
		}
	}
	
	func finishSession(success: Bool, message: String) {
		append(message, level: success ? .success : .error)
		isSessionActive = false
	}
	
	func clear() {
		entries.removeAll()
	}
	
	var plainTextExport: String {
		entries.map { "[\($0.formattedTime)] [\($0.level.rawValue.uppercased())] \($0.message)" }
			.joined(separator: "\n")
	}
	
	nonisolated static func record(_ message: String, level: DuoLogEntry.Level = .info) {
		Task { @MainActor in
			DuoSigningLogger.shared.append(message, level: level)
		}
	}
}

// MARK: - Live Signing Console Sheet

struct DuoSigningLogSheet: View {
	@Environment(\.dismiss) private var dismiss
	@ObservedObject private var logger = DuoSigningLogger.shared
	
	var body: some View {
		NavigationStack {
			Group {
				if logger.entries.isEmpty {
					if #available(iOS 17, *) {
						ContentUnavailableView {
							Label("No Signing Logs Yet", systemImage: "terminal")
						} description: {
							Text("Sign, batch-sign, or Duo-patch an app to inspect live Mach-O and Zsign steps here.")
						}
					} else {
						VStack(spacing: 10) {
							Image(systemName: "terminal")
								.font(.largeTitle)
								.foregroundStyle(.secondary)
							Text("No Signing Logs Yet")
								.font(.headline)
							Text("Sign, batch-sign, or Duo-patch an app to inspect live Mach-O and Zsign steps here.")
								.font(.subheadline)
								.foregroundStyle(.secondary)
								.multilineTextAlignment(.center)
						}
						.padding()
					}
				} else {
					ScrollViewReader { proxy in
						ScrollView {
							LazyVStack(alignment: .leading, spacing: 8) {
								ForEach(logger.entries) { entry in
									HStack(alignment: .top, spacing: 10) {
										Image(systemName: entry.level.icon)
											.foregroundStyle(entry.level.color)
											.font(.caption)
											.padding(.top, 2)
										
										VStack(alignment: .leading, spacing: 2) {
											Text(entry.message)
												.font(.system(.caption, design: .monospaced))
												.foregroundStyle(.primary)
												.textSelection(.enabled)
											Text(entry.formattedTime)
												.font(.caption2.monospacedDigit())
												.foregroundStyle(.secondary)
										}
										Spacer(minLength: 0)
									}
									.padding(10)
									.background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
									.id(entry.id)
								}
							}
							.padding()
						}
						.background(Color(.systemGroupedBackground))
						.onChange(of: logger.entries.count) { _ in
							if let last = logger.entries.last {
								withAnimation(.easeOut(duration: 0.2)) {
									proxy.scrollTo(last.id, anchor: .bottom)
								}
							}
						}
					}
				}
			}
			.navigationTitle("Signing Console")
			.navigationBarTitleDisplayMode(.inline)
			.toolbar {
				ToolbarItem(placement: .topBarLeading) {
					Button("Close") { dismiss() }
				}
				ToolbarItem(placement: .topBarTrailing) {
					HStack(spacing: 12) {
						Button {
							UIPasteboard.general.string = logger.plainTextExport
						} label: {
							Label("Copy Logs", systemImage: "doc.on.doc")
						}
						.disabled(logger.entries.isEmpty)
						
						Button(role: .destructive) {
							logger.clear()
						} label: {
							Label("Clear", systemImage: "trash")
						}
						.disabled(logger.entries.isEmpty)
					}
				}
			}
		}
	}
}
