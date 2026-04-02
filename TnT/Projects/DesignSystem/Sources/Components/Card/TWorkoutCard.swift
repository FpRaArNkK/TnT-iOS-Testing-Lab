//
//  TWorkoutCard.swift
//  DesignSystem
//
//  Created by 박민서 on 2/2/25.
//  Copyright © 2025 yapp25thTeamTnT. All rights reserved.
//

import SwiftUI

/// 트레이니 - PT 운동 카드
public struct TWorkoutCard<ImageSection: View>: View {
    private let chipUIInfo: TChip.UIInfo
    private let timeText: String
    private let title: String
    private let imgURL: URL?
    private let hasRecord: Bool
    private let footerTapAction: (() -> Void)?
    private let imageSection: (URL) -> ImageSection
    
    public init(
        chipUIInfo: TChip.UIInfo,
        timeText: String,
        title: String,
        hasRecord: Bool,
        footerTapAction: (() -> Void)? = nil
    ) where ImageSection == EmptyView {
        self.chipUIInfo = chipUIInfo
        self.timeText = timeText
        self.title = title
        self.imgURL = nil
        self.hasRecord = hasRecord
        self.footerTapAction = footerTapAction
        self.imageSection = { _ in EmptyView() }
    }

    public init(
        chipUIInfo: TChip.UIInfo,
        timeText: String,
        title: String,
        imgURL: URL?,
        hasRecord: Bool,
        footerTapAction: (() -> Void)? = nil,
        @ViewBuilder imageSection: @escaping (URL) -> ImageSection
    ) {
        self.chipUIInfo = chipUIInfo
        self.timeText = timeText
        self.title = title
        self.imgURL = imgURL
        self.hasRecord = hasRecord
        self.footerTapAction = footerTapAction
        self.imageSection = imageSection
    }
    
    public var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Header()
            
            MainBody()
            
            if hasRecord {
                Footer()
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 16)
        .background(Color.neutral100)
        .clipShape(.rect(cornerRadius: 12))
    }
    
    // MARK: Section
    @ViewBuilder
    public func Header() -> some View {
        HStack {
            TChip(uiInfo: chipUIInfo)
            Spacer()
            TimeIndicator(timeText: timeText)
        }
    }
    
    @ViewBuilder
    public func MainBody() -> some View {
        HStack(spacing: 6) {
            if let imgURL {
                imageSection(imgURL)
            } else {
                defaultTrainerImage()
            }
            
            Text(title)
                .typographyStyle(.body1Bold, with: .neutral800)
            
            Spacer()
        }
    }
    
    @ViewBuilder
    public func Footer() -> some View {
        HStack {
            Button(action: {
                footerTapAction?()
            }, label: {
                HStack(spacing: 2) {
                    Image(.icnStarSmile)
                        .resizable()
                        .frame(width: 24, height: 24)
                    Text("수업 기록 보기")
                        .typographyStyle(.label2Medium)
                }
            })
            Spacer()
        }
    }
}

private extension TWorkoutCard {
    @ViewBuilder
    func defaultTrainerImage() -> some View {
        Image(.imgDefaultTrainerImage)
            .resizable()
            .frame(width: 24, height: 24)
            .scaledToFill()
            .clipShape(Circle())
    }
}
