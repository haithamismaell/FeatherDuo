//
//  DuoCertHealthBanner.swift
//  Feather Duo
//
//  Certificate expiry / revocation warning banner with 1-tap "Re-Sign All" shortcut.
//

import SwiftUI

struct DuoCertHealthBanner: View {
	let certificate: CertificatePair
	let signedAppsCount: Int
	let onResignAll: () -> Void
	let onDismiss: () -> Void
	
	private var daysRemaining: Int? {
		guard let exp = certificate.expiration else { return nil }
		return Calendar.current.dateComponents([.day], from: Date(), to: exp).day
	}
	
	var shouldDisplay: Bool {
		if certificate.revoked == true { return true }
		if let days = daysRemaining, days <= 7 { return true }
		return false
	}
	
	private var isCritical: Bool {
		certificate.revoked == true || (daysRemaining ?? 99) <= 0
	}
	
	private var headline: String {
		if certificate.revoked == true {
			return "Active Certificate Revoked"
		}
		if let days = daysRemaining {
			if days <= 0 { return "Active Certificate Expired" }
			return "Certificate Expires in \(days) \(days == 1 ? "Day" : "Days")"
		}
		return "Certificate Attention Needed"
	}
	
	var body: some View {
		if shouldDisplay {
			HStack(spacing: 12) {
				Image(systemName: isCritical ? "exclamationmark.octagon.fill" : "exclamationmark.triangle.fill")
					.font(.title3)
					.foregroundStyle(isCritical ? .red : .orange)
				
				VStack(alignment: .leading, spacing: 2) {
					Text(headline)
						.font(.subheadline.weight(.semibold))
					Text(certificate.nickname ?? "Switch certificates in Settings and re-sign your library.")
						.font(.caption)
						.foregroundStyle(.secondary)
						.lineLimit(1)
				}
				
				Spacer(minLength: 4)
				
				if signedAppsCount > 0 {
					Button("Re-Sign All", action: onResignAll)
						.font(.caption.weight(.bold))
						.buttonStyle(.borderedProminent)
						.tint(isCritical ? .red : .orange)
						.controlSize(.small)
				}
				
				Button(action: onDismiss) {
					Image(systemName: "xmark")
						.font(.caption.weight(.bold))
						.foregroundStyle(.secondary)
						.padding(6)
				}
				.buttonStyle(.plain)
			}
			.padding(12)
			.background(
				(isCritical ? Color.red : Color.orange).opacity(0.12),
				in: RoundedRectangle(cornerRadius: 16, style: .continuous)
			)
			.overlay(
				RoundedRectangle(cornerRadius: 16, style: .continuous)
					.strokeBorder((isCritical ? Color.red : Color.orange).opacity(0.35), lineWidth: 1)
			)
		}
	}
}
