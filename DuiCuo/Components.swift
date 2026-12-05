//
//  Components.swift
//  DuiCuo
//

import SwiftUI

struct Hairline: View {
    var body: some View {
        Rectangle()
            .fill(AppPalette.subtleLine)
            .frame(height: 1)
            .accessibilityHidden(true)
    }
}

struct ForestButton: View {
    let title: String
    var enabled: Bool = true
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(AppFont.body(17))
                .fontWeight(.semibold)
                .foregroundStyle(enabled ? Color.white : Color.white.opacity(0.62))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
                .background(enabled ? AppPalette.forestFill : AppPalette.forestFill.opacity(0.45), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .disabled(!enabled)
        .accessibilityLabel(title)
    }
}

struct QuietButton: View {
    let title: String
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(AppFont.body(16))
                .foregroundStyle(AppPalette.forest)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
        }
        .accessibilityLabel(title)
    }
}

struct ToastBanner: View {
    let text: String

    var body: some View {
        Text(text)
            .font(AppFont.caption(14))
            .foregroundStyle(AppPalette.ink)
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(AppPalette.apricot, in: Capsule())
            .accessibilityAddTraits(.updatesFrequently)
    }
}

struct CopyableLine: View {
    let speaker: String
    let text: String
    let onCopy: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(speaker)
                    .font(AppFont.caption(13))
                    .foregroundStyle(AppPalette.secondaryInk)
                Spacer()
                Button("复制", action: onCopy)
                    .font(AppFont.caption(13))
                    .foregroundStyle(AppPalette.forest)
                    .accessibilityLabel("复制\(speaker)的建议")
            }
            Text(text)
                .font(AppFont.quote(17))
                .foregroundStyle(AppPalette.ink)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

struct StoredPhoto: View {
    let fileName: String?
    var maxHeight: CGFloat = 220

    var body: some View {
        if let fileName, let image = MediaStore.image(named: fileName) {
            Image(uiImage: image)
                .resizable()
                .scaledToFit()
                .frame(maxWidth: .infinity, maxHeight: maxHeight, alignment: .center)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .accessibilityLabel("聊天图片")
        }
    }
}

struct EmptyNote: View {
    let text: String

    var body: some View {
        Text(text)
            .font(AppFont.body(16))
            .foregroundStyle(AppPalette.secondaryInk)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 8)
    }
}
