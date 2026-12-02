//
//  ToolbarMenuWrapper.swift
//  Stars
//
//  Created by samara on 7.04.2025.
//

import SwiftUI

public struct NBToolbarMenu<Content>: ToolbarContent where Content: View {
	private var _title: String
	private var _icon: String
	private var _style: NBToolbarMenuStyle
	private var _placement: ToolbarItemPlacement
	private var _content: Content
	
	public init(
		_ title: String = "",
		systemImage: String = "",
		style: NBToolbarMenuStyle = .icon,
		placement: ToolbarItemPlacement = .automatic,
		@ViewBuilder content: () -> Content
	) {
		self._title = title
		self._icon = systemImage
		self._style = style
		self._placement = placement
		self._content = content()
	}
	
	private var _accessibleTitle: String {
		if !_title.isEmpty { return _title }
		switch _icon {
		case "plus", "plus.circle": return "Import"
		case "line.3.horizontal.decrease": return "Sort"
		case "ellipsis", "ellipsis.circle": return "More"
		default: return "Menu"
		}
	}
	
	public var body: some ToolbarContent {
		ToolbarItem(placement: _placement) {
			Menu {
				_content
			} label: {
				if _style == .icon {
					Label(_accessibleTitle, systemImage: _icon)
						.labelStyle(.iconOnly)
				} else {
					Label(_accessibleTitle, systemImage: _icon)
						.labelStyle(.titleOnly)
				}
			}
		}
	}
}
