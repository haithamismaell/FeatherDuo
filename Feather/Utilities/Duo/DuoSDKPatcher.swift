//
//  DuoSDKPatcher.swift
//  Feather Duo
//
//  On-device Mach-O SDK 27.1 upscaler, duplicate LC_RPATH cleaner,
//  Pre-Flight Duo Readiness Scorecard, and Unsigned Duo-Patched IPA exporter.
//

import Foundation
import SwiftUI
import Zip
import OSLog

enum DuoSDKPatchError: LocalizedError {
	case invalidBundle
	case invalidBinary
	case encrypted
	case diskRead
	case integrity
	case alreadyUpToDate
	
	var errorDescription: String? {
		switch self {
		case .invalidBundle:
			return "Unable to locate the app's main executable for Duo SDK patching."
		case .invalidBinary:
			return "The app does not contain a supported arm64 iOS executable."
		case .encrypted:
			return "This app has an encrypted executable and cannot be patched for iPhone Duo SDK 27.1."
		case .diskRead:
			return "The executable ended unexpectedly while reading Mach-O headers."
		case .integrity:
			return "The patched executable failed post-patch verification."
		case .alreadyUpToDate:
			return "This app already declares iOS SDK 27.1 or later."
		}
	}
}

struct DuoSDKVersion: Equatable, Comparable, CustomStringConvertible {
	let raw: UInt32
	
	/// iOS 27.1.0 (0x001B0100) — Apple's threshold for full edge-to-edge iPhone Duo layout.
	static let duo = DuoSDKVersion(raw: (27 << 16) | (1 << 8))
	
	static func < (lhs: Self, rhs: Self) -> Bool { lhs.raw < rhs.raw }
	
	var description: String {
		let patch = raw & 255
		let version = "\(raw >> 16).\((raw >> 8) & 255)"
		return patch == 0 ? version : "\(version).\(patch)"
	}
}

// MARK: - Pre-Flight Duo Readiness Report

struct DuoAppSDKInspection {
	enum ReadinessLevel {
		case nativeReady
		case patchable
		case cautionNoScene
		case encrypted
		
		var title: String {
			switch self {
			case .nativeReady: return "Native Duo Ready"
			case .patchable: return "Ready to Patch (27.1)"
			case .cautionNoScene: return "Legacy Lifecycle (No UIScene)"
			case .encrypted: return "Encrypted Binary"
			}
		}
		
		var icon: String {
			switch self {
			case .nativeReady: return "checkmark.seal.fill"
			case .patchable: return "wand.and.stars"
			case .cautionNoScene: return "exclamationmark.triangle.fill"
			case .encrypted: return "lock.fill"
			}
		}
		
		var color: Color {
			switch self {
			case .nativeReady: return .green
			case .patchable: return .accentColor
			case .cautionNoScene: return .orange
			case .encrypted: return .red
			}
		}
	}
	
	let sdkVersions: [DuoSDKVersion]
	let minimumVersions: [DuoSDKVersion]
	let encrypted: Bool
	let duplicateRPathCount: Int
	let hasSceneManifest: Bool
	let supportsLandscapeOnPhone: Bool
	let requiresFullScreen: Bool
	
	var needsUpgrade: Bool {
		!encrypted && sdkVersions.contains { $0 < .duo }
	}
	
	var sdkText: String {
		Array(Set(sdkVersions.map(\.description))).sorted().joined(separator: ", ")
	}
	
	var minOSText: String {
		Array(Set(minimumVersions.map(\.description))).sorted().joined(separator: ", ")
	}
	
	var readinessLevel: ReadinessLevel {
		if encrypted { return .encrypted }
		if !needsUpgrade && hasSceneManifest { return .nativeReady }
		if !hasSceneManifest { return .cautionNoScene }
		return .patchable
	}
}

struct DuoSDKPatchResult {
	let patchedSlices: Int
	let removedDuplicateRPaths: Int
	let originalSDKText: String
	let skippedAlreadyUpToDate: Bool
}

// MARK: - Mach-O Inspector & Patcher

struct DuoMachOExecutable {
	struct Slice {
		let headerOffset: UInt64
		let sdkOffset: UInt64
		let sdk: DuoSDKVersion
		let minimum: DuoSDKVersion
		let encrypted: Bool
		let commandCount: Int
		let commandBytes: Int
		let duplicateRunPaths: [Range<Int>]
		
		func upgrade(in handle: FileHandle, targetSDK: DuoSDKVersion = .duo) throws {
			try handle.seek(toOffset: sdkOffset)
			try handle.write(contentsOf: Data(littleEndianWords: [targetSDK.raw]))
			
			guard !duplicateRunPaths.isEmpty else { return }
			let commandOffset = headerOffset + 32
			try handle.seek(toOffset: commandOffset)
			guard var commands = try handle.read(upToCount: commandBytes), commands.count == commandBytes else {
				throw DuoSDKPatchError.diskRead
			}
			for range in duplicateRunPaths.reversed() {
				commands.removeSubrange(range)
			}
			let newLength = commands.count
			// Keep file and segment offsets unchanged when compacting load commands.
			commands.append(Data(repeating: 0, count: commandBytes - newLength))
			try handle.seek(toOffset: commandOffset)
			try handle.write(contentsOf: commands)
			try handle.seek(toOffset: headerOffset + 16)
			try handle.write(contentsOf: Data(littleEndianWords: [
				UInt32(commandCount - duplicateRunPaths.count),
				UInt32(newLength)
			]))
		}
	}
	
	private let file: FileHandle
	private let size: UInt64
	private let arm64: UInt32 = 0x0100000c
	
	init(url: URL) throws {
		file = try FileHandle(forReadingFrom: url)
		size = try file.seekToEnd()
	}
	
	private func read(at offset: UInt64, count: Int) throws -> Data {
		guard offset <= size, UInt64(count) <= size - offset else {
			throw DuoSDKPatchError.diskRead
		}
		try file.seek(toOffset: offset)
		guard let result = try file.read(upToCount: count), result.count == count else {
			throw DuoSDKPatchError.diskRead
		}
		return result
	}
	
	func slices() throws -> [Slice] {
		defer { try? file.close() }
		let magic = try read(at: 0, count: 4).big32(at: 0)
		if magic == 0xcffaedfe {
			return [try inspect(offset: 0, length: size)]
		}
		guard magic == 0xcafebabe || magic == 0xcafebabf else {
			throw DuoSDKPatchError.invalidBinary
		}
		let fat64 = magic == 0xcafebabf
		let count = Int(try read(at: 4, count: 4).big32(at: 0))
		guard (1...64).contains(count) else {
			throw DuoSDKPatchError.invalidBinary
		}
		let stride = fat64 ? 32 : 20
		let table = try read(at: 8, count: count * stride)
		var slices: [Slice] = []
		for index in 0..<count {
			let base = index * stride
			guard table.big32(at: base) == arm64 else { continue }
			let start = fat64 ? table.big64(at: base + 8) : UInt64(table.big32(at: base + 8))
			let length = fat64 ? table.big64(at: base + 16) : UInt64(table.big32(at: base + 12))
			slices.append(try inspect(offset: start, length: length))
		}
		guard !slices.isEmpty else {
			throw DuoSDKPatchError.invalidBinary
		}
		return slices
	}
	
	private func inspect(offset: UInt64, length: UInt64) throws -> Slice {
		guard length >= 32, offset <= size, length <= size - offset else {
			throw DuoSDKPatchError.invalidBinary
		}
		let header = try read(at: offset, count: 32)
		guard header.little32(at: 0) == 0xfeedfacf,
			  header.little32(at: 4) == arm64,
			  header.little32(at: 12) == 2 else {
			throw DuoSDKPatchError.invalidBinary
		}
		let count = Int(header.little32(at: 16))
		let lengthOfCommands = Int(header.little32(at: 20))
		guard count <= lengthOfCommands / 8,
			  lengthOfCommands <= 16 * 1024 * 1024,
			  UInt64(lengthOfCommands) <= length - 32 else {
			throw DuoSDKPatchError.invalidBinary
		}
		let commands = try read(at: offset + 32, count: lengthOfCommands)
		var index = 0
		var build: (UInt64, DuoSDKVersion, DuoSDKVersion)?
		var encrypted = false
		var runPaths: Set<Data> = []
		var duplicateRunPaths: [Range<Int>] = []
		
		for _ in 0..<count {
			guard index <= commands.count - 8 else { throw DuoSDKPatchError.invalidBinary }
			let kind = commands.little32(at: index)
			let stride = Int(commands.little32(at: index + 4))
			guard stride >= 8, stride <= commands.count - index else { throw DuoSDKPatchError.invalidBinary }
			
			if kind == 0x32 {
				guard stride >= 24, commands.little32(at: index + 8) == 2, build == nil else {
					throw DuoSDKPatchError.invalidBinary
				}
				build = (
					offset + 32 + UInt64(index + 16),
					DuoSDKVersion(raw: commands.little32(at: index + 16)),
					DuoSDKVersion(raw: commands.little32(at: index + 12))
				)
			} else if kind == 0x25 {
				guard stride >= 16, build == nil else {
					throw DuoSDKPatchError.invalidBinary
				}
				build = (
					offset + 32 + UInt64(index + 12),
					DuoSDKVersion(raw: commands.little32(at: index + 12)),
					DuoSDKVersion(raw: commands.little32(at: index + 8))
				)
			} else if kind == 0x21 || kind == 0x2c {
				guard stride >= 20 else { throw DuoSDKPatchError.invalidBinary }
				encrypted = encrypted || commands.little32(at: index + 16) != 0
			} else if kind == 0x8000001c {
				guard stride >= 12 else { throw DuoSDKPatchError.invalidBinary }
				let start = Int(commands.little32(at: index + 8))
				guard (12..<stride).contains(start),
					  let end = commands[(index + start)..<(index + stride)].firstIndex(of: 0) else {
					throw DuoSDKPatchError.invalidBinary
				}
				let path = Data(commands[(index + start)..<end])
				if !runPaths.insert(path).inserted {
					duplicateRunPaths.append(index..<(index + stride))
				}
			}
			index += stride
		}
		
		guard index == lengthOfCommands, let build else {
			throw DuoSDKPatchError.invalidBinary
		}
		
		return Slice(
			headerOffset: offset,
			sdkOffset: build.0,
			sdk: build.1,
			minimum: build.2,
			encrypted: encrypted,
			commandCount: count,
			commandBytes: lengthOfCommands,
			duplicateRunPaths: duplicateRunPaths
		)
	}
}

// MARK: - Bundle-Level Entrypoints (SigningHandler, SigningView, Inspector, Unsigned IPA Export)

enum DuoSDKPatcher {
	static func executableURL(for appBundleURL: URL) -> URL? {
		let infoPlistURL = appBundleURL.appendingPathComponent("Info.plist")
		guard let dict = NSDictionary(contentsOf: infoPlistURL) as? [String: Any],
			  let executable = dict["CFBundleExecutable"] as? String,
			  !executable.isEmpty,
			  !executable.contains("/"),
			  executable != ".",
			  executable != ".." else {
			return Bundle(url: appBundleURL)?.executableURL
		}
		let url = appBundleURL.appendingPathComponent(executable)
		return FileManager.default.fileExists(atPath: url.path) ? url : nil
	}
	
	static func inspectAppBundle(at appBundleURL: URL) -> DuoAppSDKInspection? {
		guard let execURL = executableURL(for: appBundleURL),
			  let slices = try? DuoMachOExecutable(url: execURL).slices() else {
			return nil
		}
		let infoDict = NSDictionary(contentsOf: appBundleURL.appendingPathComponent("Info.plist")) as? [String: Any] ?? [:]
		let hasSceneManifest = infoDict["UIApplicationSceneManifest"] != nil
		let orientations = infoDict["UISupportedInterfaceOrientations"] as? [String] ?? []
		let supportsLandscape = orientations.contains("UIInterfaceOrientationLandscapeLeft") || orientations.contains("UIInterfaceOrientationLandscapeRight")
		let requiresFullScreen = (infoDict["UIRequiresFullScreen"] as? Bool) == true
		
		return DuoAppSDKInspection(
			sdkVersions: slices.map(\.sdk),
			minimumVersions: slices.map(\.minimum),
			encrypted: slices.contains(where: \.encrypted),
			duplicateRPathCount: slices.reduce(0) { $0 + $1.duplicateRunPaths.count },
			hasSceneManifest: hasSceneManifest,
			supportsLandscapeOnPhone: supportsLandscape,
			requiresFullScreen: requiresFullScreen
		)
	}
	
	@discardableResult
	static func patchAppBundle(at appBundleURL: URL) throws -> DuoSDKPatchResult {
		guard let execURL = executableURL(for: appBundleURL) else {
			throw DuoSDKPatchError.invalidBundle
		}
		
		let original = try DuoMachOExecutable(url: execURL).slices()
		let originalSDKText = Array(Set(original.map(\.sdk.description))).sorted().joined(separator: ", ")
		
		guard !original.contains(where: \.encrypted) else {
			DuoSigningLogger.record("Encrypted executable detected — cannot patch SDK.", level: .error)
			throw DuoSDKPatchError.encrypted
		}
		
		let upgradableSlices = original.filter { $0.sdk < .duo }
		guard !upgradableSlices.isEmpty else {
			Logger.signing.info("[DuoSDKPatcher] \(execURL.lastPathComponent) already declares SDK \(originalSDKText) (>= 27.1); skipping.")
			DuoSigningLogger.record("SDK Patcher: \(execURL.lastPathComponent) already declares SDK \(originalSDKText) (skipped).", level: .info)
			return DuoSDKPatchResult(
				patchedSlices: 0,
				removedDuplicateRPaths: 0,
				originalSDKText: originalSDKText,
				skippedAlreadyUpToDate: true
			)
		}
		
		let handle = try FileHandle(forUpdating: execURL)
		defer { try? handle.close() }
		
		var removedRPaths = 0
		for slice in upgradableSlices {
			removedRPaths += slice.duplicateRunPaths.count
			try slice.upgrade(in: handle, targetSDK: .duo)
		}
		try handle.synchronize()
		
		// Re-open and verify patched Mach-O integrity
		let verified = try DuoMachOExecutable(url: execURL).slices()
		guard verified.map(\.sdk) == original.map({ max($0.sdk, .duo) }),
			  verified.map(\.minimum) == original.map(\.minimum),
			  zip(original, verified).allSatisfy({ $0.sdk >= .duo || $1.duplicateRunPaths.isEmpty }) else {
			DuoSigningLogger.record("Post-patch Mach-O verification failed.", level: .error)
			throw DuoSDKPatchError.integrity
		}
		
		let rpathMsg = removedRPaths > 0 ? ", cleaned \(removedRPaths) duplicate LC_RPATH(s)" : ""
		Logger.signing.info("[DuoSDKPatcher] Patched \(execURL.lastPathComponent) (\(originalSDKText) -> 27.1), \(upgradableSlices.count) slice(s)\(rpathMsg).")
		DuoSigningLogger.record("Duo SDK Patcher: \(execURL.lastPathComponent) \(originalSDKText) → 27.1 (\(upgradableSlices.count) slice\(rpathMsg)).", level: .success)
		return DuoSDKPatchResult(
			patchedSlices: upgradableSlices.count,
			removedDuplicateRPaths: removedRPaths,
			originalSDKText: originalSDKText,
			skippedAlreadyUpToDate: false
		)
	}
	
	/// Exports a standalone unsigned Duo-patched IPA (SDK 27.1 + duplicate LC_RPATH cleanup)
	/// directly into Feather's Archives directory without modifying the original app in Library.
	static func exportUnsignedPatchedIPA(for app: AppInfoPresentable, unlockOrientations: Bool = false) async throws -> URL {
		guard let sourceAppURL = Storage.shared.getAppDirectory(for: app) else {
			throw DuoSDKPatchError.invalidBundle
		}
		
		let appDisplayName = (app.name ?? sourceAppURL.deletingPathExtension().lastPathComponent)
			.replacingOccurrences(of: "/", with: "-")
			.replacingOccurrences(of: ":", with: "-")
		
		await MainActor.run {
			DuoSigningLogger.shared.startSession(title: "Export Duo-Patched IPA: \(appDisplayName)")
		}
		
		return try await Task.detached(priority: .userInitiated) {
			let fm = FileManager.default
			let workDir = fm.temporaryDirectory.appendingPathComponent("FeatherDuoExport_\(UUID().uuidString)", isDirectory: true)
			defer { try? fm.removeItem(at: workDir) }
			
			let payloadDir = workDir.appendingPathComponent("Payload", isDirectory: true)
			let copiedAppURL = payloadDir.appendingPathComponent(sourceAppURL.lastPathComponent, isDirectory: true)
			try fm.createDirectory(at: payloadDir, withIntermediateDirectories: true)
			try fm.copyItem(at: sourceAppURL, to: copiedAppURL)
			
			// Strip stale code signature so re-signing tools see a clean unsigned payload
			let codeSig = copiedAppURL.appendingPathComponent("_CodeSignature")
			if fm.fileExists(atPath: codeSig.path) {
				try? fm.removeItem(at: codeSig)
			}
			
			let result = try patchAppBundle(at: copiedAppURL)
			if result.skippedAlreadyUpToDate && !unlockOrientations {
				throw DuoSDKPatchError.alreadyUpToDate
			}
			
			if unlockOrientations {
				let plistURL = copiedAppURL.appendingPathComponent("Info.plist")
				if let dict = NSDictionary(contentsOf: plistURL)?.mutableCopy() as? NSMutableDictionary {
					dict.setObject(false, forKey: "UIRequiresFullScreen" as NSCopying)
					dict.setObject([
						"UIInterfaceOrientationPortrait",
						"UIInterfaceOrientationLandscapeLeft",
						"UIInterfaceOrientationLandscapeRight"
					], forKey: "UISupportedInterfaceOrientations" as NSCopying)
					try dict.write(to: plistURL)
					DuoSigningLogger.record("Unlocked iPhone Duo orientations & Split View in Info.plist.", level: .info)
				}
			}
			
			let zipURL = workDir.appendingPathComponent("Export.zip")
			let compression = ZipCompression.allCases[ArchiveHandler.getCompressionLevel()]
			try Zip.zipFiles(paths: [payloadDir], zipFilePath: zipURL, password: nil, compression: compression, progress: nil)
			
			try fm.createDirectoryIfNeeded(at: fm.archives)
			let versionSuffix = (app.version?.isEmpty == false) ? "_\(app.version!)" : ""
			let finalName = "\(appDisplayName)\(versionSuffix)_DuoSDK27.1.ipa"
			let destURL = fm.archives.appendingPathComponent(finalName)
			if fm.fileExists(atPath: destURL.path) {
				try fm.removeItem(at: destURL)
			}
			try fm.moveItem(at: zipURL, to: destURL)
			
			await MainActor.run {
				DuoSigningLogger.shared.finishSession(success: true, message: "Exported \(finalName)")
			}
			return destURL
		}.value
	}
}

// MARK: - Pre-Flight Duo Readiness Card (Reusable across Inspector, Info & Signing)

struct DuoReadinessCardView: View {
	let inspection: DuoAppSDKInspection
	@ObservedObject private var duo = DuoEnvironmentState.shared
	
	var body: some View {
		VStack(alignment: .leading, spacing: 10) {
			HStack {
				Label("Duo Readiness", systemImage: "rectangle.split.2x1")
					.font(.headline)
				Spacer()
				Label(inspection.readinessLevel.title, systemImage: inspection.readinessLevel.icon)
					.font(.caption.weight(.semibold))
					.foregroundStyle(inspection.readinessLevel.color)
					.padding(.horizontal, 9)
					.padding(.vertical, 4)
					.background(inspection.readinessLevel.color.opacity(0.14), in: Capsule())
			}
			
			Divider()
			
			VStack(spacing: 7) {
				_row(
					title: "Executable SDK",
					value: inspection.needsUpgrade ? "\(inspection.sdkText) (below 27.1)" : inspection.sdkText,
					ok: !inspection.needsUpgrade && !inspection.encrypted
				)
				_row(
					title: "UIScene Lifecycle",
					value: inspection.hasSceneManifest ? "Configured" : "Missing (may stall on Duo)",
					ok: inspection.hasSceneManifest
				)
				_row(
					title: "Orientations",
					value: inspection.supportsLandscapeOnPhone ? "Portrait + Landscape" : "Portrait Only",
					ok: inspection.supportsLandscapeOnPhone
				)
				if inspection.duplicateRPathCount > 0 {
					_row(
						title: "Duplicate LC_RPATH",
						value: "\(inspection.duplicateRPathCount) found (auto-cleaned)",
						ok: false
					)
				}
			}
		}
		.padding(16)
		.duoConcentricCard(useGlass: duo.glassSurfaceEnabled)
	}
	
	@ViewBuilder
	private func _row(title: String, value: String, ok: Bool) -> some View {
		HStack {
			Image(systemName: ok ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
				.font(.caption)
				.foregroundStyle(ok ? .green : .orange)
			Text(title)
				.font(.subheadline)
			Spacer()
			Text(value)
				.font(.caption.weight(.medium))
				.foregroundStyle(.secondary)
		}
	}
}

// MARK: - Little/Big Endian Data Helpers

private extension Data {
	init(littleEndianWords words: [UInt32]) {
		self = words.map(\.littleEndian).withUnsafeBufferPointer { Data(buffer: $0) }
	}
	func little32(at offset: Int) -> UInt32 {
		UInt32(littleEndian: withUnsafeBytes { $0.loadUnaligned(fromByteOffset: offset, as: UInt32.self) })
	}
	func big32(at offset: Int) -> UInt32 {
		UInt32(bigEndian: withUnsafeBytes { $0.loadUnaligned(fromByteOffset: offset, as: UInt32.self) })
	}
	func big64(at offset: Int) -> UInt64 {
		UInt64(bigEndian: withUnsafeBytes { $0.loadUnaligned(fromByteOffset: offset, as: UInt64.self) })
	}
}
