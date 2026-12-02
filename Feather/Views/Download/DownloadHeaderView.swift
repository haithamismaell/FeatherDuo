//
//  DownloadHeaderView.swift
//  Feather Duo
//
//  Floating Liquid Glass download progress capsule for iPhone Duo.
//

import SwiftUI
import Combine
import NimbleExtensions

struct DownloadHeaderView: View {
	@ObservedObject var downloadManager: DownloadManager
	
	var body: some View {
		ZStack {
			if !downloadManager.manualDownloads.isEmpty {
				VStack(spacing: 8) {
					if let firstDownload = downloadManager.manualDownloads.first {
						DownloadItemView(
							download: firstDownload,
							queuedCount: max(0, downloadManager.manualDownloads.count - 1)
						)
					}
				}
				.padding(.horizontal, 16)
				.padding(.vertical, 12)
				.duoLiquidGlassSurface(cornerRadius: 22)
				.shadow(color: Color.black.opacity(0.14), radius: 14, y: 6)
				.padding(.horizontal, 16)
				.transition(.move(edge: .top).combined(with: .opacity))
			}
		}
		.animation(.spring(response: 0.35, dampingFraction: 0.85), value: downloadManager.manualDownloads.count)
	}
}

struct DownloadItemView: View {
	let download: Download
	var queuedCount: Int = 0
	@State private var progress: Double = 0
	@State private var bytesDownloaded: Int64 = 0
	@State private var totalBytes: Int64 = 0
	@State private var unpackageProgress: Double = 0
	
	var body: some View {
		VStack(alignment: .leading, spacing: 6) {
			HStack(spacing: 8) {
				Image(systemName: download.onlyArchiving ? "archivebox.fill" : "arrow.down.circle.fill")
					.foregroundStyle(Color.accentColor)
					.font(.subheadline)
				
				Text(download.fileName)
					.font(.subheadline.weight(.semibold))
					.lineLimit(1)
				
				Spacer()
				
				if queuedCount > 0 {
					Text("+\(queuedCount)")
						.font(.caption2.weight(.bold))
						.padding(.horizontal, 7)
						.padding(.vertical, 2)
						.background(Color.accentColor.opacity(0.16), in: Capsule())
						.foregroundStyle(Color.accentColor)
				}
			}
			
			ProgressView(value: overallProgress)
				.progressViewStyle(.linear)
				.tint(Color.accentColor)
			
			HStack {
				Text(verbatim: "\(Int(overallProgress * 100))%")
					.contentTransition(.numericText())
					.fontWeight(.medium)
				Spacer()
				if totalBytes > 0 {
					Text(verbatim: "\(bytesDownloaded.formattedByteCount) / \(totalBytes.formattedByteCount)")
						.contentTransition(.numericText())
				}
			}
			.font(.caption)
			.foregroundStyle(.secondary)
		}
		.onReceive(download.$progress) { self.progress = $0 }
		.onReceive(download.$bytesDownloaded) { self.bytesDownloaded = $0 }
		.onReceive(download.$totalBytes) { self.totalBytes = $0 }
		.onReceive(download.$unpackageProgress) { self.unpackageProgress = $0 }
	}
	
	private var overallProgress: Double {
		download.onlyArchiving
			? unpackageProgress
			: (0.3 * unpackageProgress) + (0.7 * progress)
	}
}
