//
//  View+platformDrawerPlacement.swift
//  NimbleKit
//
//  Created by samara on 5.05.2025.
//

import SwiftUI

extension SearchFieldPlacement {
	@MainActor public static func platform() -> SearchFieldPlacement {
		// Always dock Search in the navigation bar drawer instead of iOS 26/27's
		// floating bottom-bar search pill, which mis-sizes horizontally inside
		// iPhone Duo's vertical side bar after modal/Safari dismissals.
		return .navigationBarDrawer(displayMode: .always)
	}
}
