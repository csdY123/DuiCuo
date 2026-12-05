//
//  Theme.swift
//  DuiCuo
//

import SwiftUI

enum AppPalette {
    static let canvas = Color("CanvasColor")
    static let ink = Color("InkColor")
    static let forest = Color("ForestColor")
    static let forestFill = Color("ForestFillColor")
    static let apricot = Color("ApricotColor")
    static let meTint = Color("MeTintColor")
    static let otherTint = Color("OtherTintColor")
    static let subtleLine = Color("LineColor")
    static let secondaryInk = Color("SecondaryInkColor")
    static let raised = Color("RaisedColor")
}

enum AppFont {
    static func title(_ size: CGFloat) -> Font {
        .system(size: size, weight: .semibold, design: .default)
    }

    static func section(_ size: CGFloat = 21) -> Font {
        .system(size: size, weight: .semibold, design: .default)
    }

    static func body(_ size: CGFloat = 16.5) -> Font {
        .system(size: size, weight: .regular, design: .default)
    }

    static func quote(_ size: CGFloat = 18) -> Font {
        .system(size: size, weight: .medium, design: .default)
    }

    static func caption(_ size: CGFloat = 13) -> Font {
        .system(size: size, weight: .regular, design: .default)
    }
}

struct ScreenPadding: ViewModifier {
    func body(content: Content) -> some View {
        content.padding(.horizontal, 20)
    }
}

extension View {
    func screenPadding() -> some View {
        modifier(ScreenPadding())
    }
}
