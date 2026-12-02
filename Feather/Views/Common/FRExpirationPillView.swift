//
//  FRExpirationPillView.swift
//  Feather
//
//  Created by samara on 7.05.2025.
//

import SwiftUI

// MARK: - View
struct FRExpirationPillView: View {
	let title: String
	let revoked: Bool
	let expiration: Date.ExpirationInfo?
	
	var body: some View {
		let textLabel = revoked
			? .localized("Revoked")
			: expiration?.formatted ?? title
		
		let textForeground = (expiration == nil)
			? Color.accentColor
			: .white
		
		let textBackground = revoked
			? .red
			: expiration?.color.opacity(0.85) ?? Color(uiColor: .quaternarySystemFill)
		
		Text(textLabel)
			.lineLimit(1)
			.fixedSize(horizontal: true, vertical: false)
			.font(.subheadline.bold())
			.foregroundStyle(textForeground)
			.padding(.horizontal, 11)
			.padding(.vertical, 6)
			.background(textBackground)
			.clipShape(Capsule())
	}
}

