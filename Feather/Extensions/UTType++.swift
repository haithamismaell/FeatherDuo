//
//  UTType+ipa.swift
//  Feather
//
//  Created by samara on 11.04.2025.
//

import UniformTypeIdentifiers

extension UTType {
	static var dylib: UTType = .init(filenameExtension: "dylib", conformingTo: .data) ?? .data
	static var deb: UTType = .init(filenameExtension: "deb", conformingTo: .data) ?? .data
	static var ipa: UTType = .init(filenameExtension: "ipa", conformingTo: .data) ?? .data
	static var tipa: UTType = .init(filenameExtension: "tipa", conformingTo: .data) ?? .data
	static var entitlements: UTType = .init(filenameExtension: "entitlements", conformingTo: .propertyList) ?? .propertyList
	static var p12: UTType = .pkcs12
	static var mobileProvision: UTType = .init(filenameExtension: "mobileprovision", conformingTo: .data) ?? .data
}
