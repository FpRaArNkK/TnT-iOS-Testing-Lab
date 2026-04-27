//
//  TraineeHomeView.swift
//  Presentation
//
//  Created by 박민서 on 2/2/25.
//  Copyright © 2025 yapp25thTeamTnT. All rights reserved.
//

import SwiftUI
import ComposableArchitecture

import Domain
import DesignSystem

enum TraineeRecordImageLoadingPolicy: Equatable {
    case cachedRemoteImage
    #if TNT_PERFORMANCE_VARIANTS
    case systemAsyncImage
    #endif

    static var current: Self {
        #if TNT_PERFORMANCE_VARIANTS
        ImagePerformanceMeasurementRuntime.configuration.usesTraineeCurrentBaseline
            ? .systemAsyncImage
            : .cachedRemoteImage
        #else
        .cachedRemoteImage
        #endif
    }
}

/// 트레이니의 메인 홈 뷰입니다
@ViewAction(for: TraineeHomeFeature.self)
public struct TraineeHomeView: View {
    
    @Bindable public var store: StoreOf<TraineeHomeFeature>
    #if TNT_PERFORMANCE_VARIANTS
    @State private var imagePerformanceScrollTarget: String?
    #endif
    
    public init(store: StoreOf<TraineeHomeFeature>) {
        self.store = store
    }
    
    public var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                #if TNT_PERFORMANCE_VARIANTS
                Color.clear
                    .frame(height: 0)
                    .id("trainee-image-performance-top")
                #endif
                CalendarSection()
                    .background(Color.common0)
                
                RecordListSection()
                    .frame(maxWidth: .infinity)
                    .background(Color.neutral100)
                    
                Spacer()
                #if TNT_PERFORMANCE_VARIANTS
                Color.clear
                    .frame(height: 0)
                    .id("trainee-image-performance-bottom")
                #endif
            }
            #if TNT_PERFORMANCE_VARIANTS
            .scrollTargetLayout()
            #endif
        }
        .background(
            VStack {
                Color.common0
                Color.neutral100
            }
        )
        .overlay(alignment: .bottomTrailing) {
            Button(action: {
                send(.tapAddRecordButton)
            }, label: {
                Image(.icnPlus)
                    .renderingMode(.template)
                    .resizable()
                    .tint(Color.common0)
                    .frame(width: 24, height: 24)
                    .padding(16)
                    .background(Color.neutral900)
                    .clipShape(.rect(cornerRadius: 16))
            })
            .padding(.bottom, 20)
            .padding(.trailing, 12)
        }
        .navigationBarBackButtonHidden()
        .sheet(isPresented: $store.view_isBottomSheetPresented) {
            TraineeRecordStartView(itemContents: [
//                ("🏋🏻‍♀️", "개인 운동", { send(.tapAddWorkoutRecordButton) }),
                ("🥗", "식단", { send(.tapAddDietRecordButton) })
            ])
            .padding(.bottom, 20)
            .autoSizingBottomSheet()
        }
        .tPopUp(isPresented: $store.view_isPopUpPresented) {
            PopUpView()
        }
        .onAppear {
            send(.onAppear)
            #if TNT_PERFORMANCE_VARIANTS
            ScreenCacheAutomationController.shared.consume(.homeAppeared)
            #endif
        }
        #if TNT_PERFORMANCE_VARIANTS
        .onReceive(NotificationCenter.default.publisher(for: .screenCachePerformanceOpenDietDetail)) { notification in
            guard let dietID: Int = notification.object as? Int,
                  store.records.contains(where: { $0.id == dietID }) else {
                return
            }
            send(.tapRecordItem(type: .diet(type: .breakfast), id: dietID))
        }
        .scrollPosition(id: $imagePerformanceScrollTarget)
        .onReceive(NotificationCenter.default.publisher(for: .imagePerformanceScrollToBottom)) { _ in
            withAnimation(.linear(duration: 0.5)) {
                imagePerformanceScrollTarget = "trainee-image-performance-bottom"
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .imagePerformanceScrollToTop)) { _ in
            withAnimation(.linear(duration: 0.5)) {
                imagePerformanceScrollTarget = "trainee-image-performance-top"
            }
        }
        .simultaneousGesture(
            DragGesture(minimumDistance: 10)
                .onChanged { _ in
                    ImagePerformanceScenarioRecorder.shared.scrollChanged(screen: .traineeHome)
                }
                .onEnded { _ in
                    ImagePerformanceScenarioRecorder.shared.scrollEnded(screen: .traineeHome)
                }
        )
        .onDisappear {
            ImagePerformanceScenarioRecorder.shared.endScenario(screen: .traineeHome)
        }
        #endif
    }
    
    // MARK: - Sections
    @ViewBuilder
    private func CalendarSection() -> some View {
        VStack(spacing: 16) {
            TCalendarHeader(
                currentPage: $store.view_currentPage,
                formatter: { TDateFormatUtility.formatter(for: .yyyy년_MM월).string(from: $0) },
                rightView: {
                    Button(action: {
                        send(.tapAlarmPageButton)
                    }, label: {
                        Image(.icnAlarm)
                            .resizable()
                            .scaledToFit()
                            .frame(width: 24, height: 24)
                    })
                }
            )
            
            // Calendar + 금일 수업 카드
            VStack(spacing: 12) {
                TCalendarView(
                    selectedDate: $store.selectedDate,
                    currentPage: $store.view_currentPage,
                    events: store.events,
                    mode: .week
                )
                .padding(.horizontal, 20)
                
                if let sessionInfo = store.sessionInfo {
                    TWorkoutCard(
                        chipUIInfo: RecordType.session(count: sessionInfo.currentCount).chipInfo,
                        timeText: store.view_sessionCardTimeString,
                        title: "\(sessionInfo.trainerName) 트레이너",
                        imgURL: .init(string: sessionInfo.trainerProfileImageUrl ?? ""),
                        hasRecord: sessionInfo.hasRecord,
                        footerTapAction: {
                            send(.tapShowSessionRecordButton(id: sessionInfo.id))
                        },
                        imageSection: { url in
                            WorkoutTrainerImage(url: url)
                        }
                    )
                    .padding(.horizontal, 20)
                    .padding(.bottom, 16)
                } else {
                    SessionEmptyView()
                        .padding(.horizontal, 20)
                        .padding(.vertical, 16)
                }
            }
            
        }
        .padding(.vertical, 12)
        
    }
    
    @ViewBuilder
    private func RecordListSection() -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(store.view_recordTitleString)
                    .typographyStyle(.heading3, with: .neutral800)
                    .padding(20)
                Spacer()
            }
            
            VStack(spacing: 12) {
                if !store.records.isEmpty {
                    ForEach(store.records, id: \.id) { item in
                        recordCard(item: item)
                    }
                } else {
                    RecordEmptyView()
                        .padding(.top, 80)
                        .padding(.bottom, 100)
                }
            }
            .padding(.horizontal, 16)
            #if TNT_PERFORMANCE_VARIANTS
            .onAppear {
                beginImageScenarioIfReady()
            }
            .onChange(of: traineeImageResourceIDs) { _, _ in
                beginImageScenarioIfReady()
            }
            #endif
            
            Spacer()
        }
    }

    @ViewBuilder
    private func recordCard(item: RecordListItemEntity) -> some View {
        switch TraineeRecordImageLoadingPolicy.current {
        case .cachedRemoteImage:
            cachedRecordCard(item: item)
        #if TNT_PERFORMANCE_VARIANTS
        case .systemAsyncImage:
            baselineRecordCard(item: item)
        #endif
        }
    }

    private func cachedRecordCard(item: RecordListItemEntity) -> some View {
        TRecordCard(
            chipUIInfo: item.type?.chipInfo,
            timeText: item.date?.toString(format: .a_HHmm) ?? "",
            title: item.title,
            imgURL: URL(string: item.imageUrl ?? ""),
            hasFeedback: item.hasFeedBack,
            footerTapAction: {
                send(.tapShowRecordFeedbackButton(id: item.id))
            },
            imageSection: { url in
                RecordImage(
                    url: url,
                    resourceID: String(describing: item.id)
                )
            }
        )
        .onTapGesture {
            send(.tapRecordItem(type: item.type, id: item.id))
        }
    }

    #if TNT_PERFORMANCE_VARIANTS
    private func baselineRecordCard(item: RecordListItemEntity) -> some View {
        TRecordCard(
            chipUIInfo: item.type?.chipInfo,
            timeText: item.date?.toString(format: .a_HHmm) ?? "",
            title: item.title,
            imgURL: URL(string: item.imageUrl ?? ""),
            hasFeedback: item.hasFeedBack,
            footerTapAction: {
                send(.tapShowRecordFeedbackButton(id: item.id))
            },
            imageSection: { url in
                BaselineRecordImage(
                    url: url,
                    resourceID: String(describing: item.id)
                )
            }
        )
        .onTapGesture {
            send(.tapRecordItem(type: item.type, id: item.id))
        }
    }

    private var traineeImageResourceIDs: [String] {
        store.records.compactMap { item in
            guard let imageURL: String = item.imageUrl,
                  URL(string: imageURL) != nil else {
                return nil
            }
            return String(describing: item.id)
        }
    }

    private func beginImageScenarioIfReady() {
        ImagePerformanceScenarioRecorder.shared.beginScenario(
            screen: .traineeHome,
            resourceIDs: traineeImageResourceIDs
        )
    }
    #endif

    #if TNT_PERFORMANCE_VARIANTS
    private struct BaselineRecordImage: View {
        let url: URL
        let resourceID: String

        var body: some View {
            AsyncImage(url: url) { phase in
                switch phase {
                case .empty:
                    ProgressView()
                        .tint(.red500)
                        .frame(width: 140, height: 140)
                        .padding(.leading, 12)
                        .padding(.vertical, 12)

                case .success(let image):
                    image
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                        .frame(width: 140, height: 140)
                        .clipShape(.rect(cornerRadius: 16))
                        .padding(.leading, 12)
                        .padding(.vertical, 12)
                        .onAppear {
                            recordTerminal(succeeded: true)
                        }

                case .failure:
                    EmptyView()
                        .onAppear {
                            recordTerminal(succeeded: false)
                        }

                @unknown default:
                    EmptyView()
                }
            }
        }

        private func recordTerminal(succeeded: Bool) {
            ImagePerformanceScenarioRecorder.shared.recordTerminal(
                screen: .traineeHome,
                resourceID: resourceID,
                succeeded: succeeded
            )
        }
    }
    #endif

    private struct WorkoutTrainerImage: View {
        let url: URL

        var body: some View {
            CachedRemoteImage(url: url) { phase in
                switch phase {
                case .empty:
                    ProgressView()
                        .tint(.red500)
                        .frame(width: 24, height: 24)

                case .success(let image):
                    image
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                        .frame(width: 24, height: 24)
                        .clipShape(Circle())

                case .failure:
                    defaultImage

                @unknown default:
                    defaultImage
                }
            }
        }

        private var defaultImage: some View {
            Image(.imgDefaultTrainerImage)
                .resizable()
                .frame(width: 24, height: 24)
                .scaledToFill()
                .clipShape(Circle())
        }
    }

    private struct RecordImage: View {
        let url: URL
        let resourceID: String

        var body: some View {
            CachedRemoteImage(
                url: url,
                measurementResourceID: resourceID
            ) { phase in
                switch phase {
                case .empty:
                    ProgressView()
                        .tint(.red500)
                        .frame(width: 140, height: 140)
                        .padding(.leading, 12)
                        .padding(.vertical, 12)

                case .success(let image):
                    image
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                        .frame(width: 140, height: 140)
                        .clipShape(.rect(cornerRadius: 16))
                        .padding(.leading, 12)
                        .padding(.vertical, 12)
                        #if TNT_PERFORMANCE_VARIANTS
                        .onAppear {
                            recordTerminal(succeeded: true)
                        }
                        #endif

                case .failure:
                    EmptyView()
                        #if TNT_PERFORMANCE_VARIANTS
                        .onAppear {
                            recordTerminal(succeeded: false)
                        }
                        #endif

                @unknown default:
                    EmptyView()
                }
            }
        }

        #if TNT_PERFORMANCE_VARIANTS
        private func recordTerminal(succeeded: Bool) {
            ImagePerformanceScenarioRecorder.shared.recordTerminal(
                screen: .traineeHome,
                resourceID: resourceID,
                succeeded: succeeded
            )
        }
        #endif
    }
    
    @ViewBuilder
    private func PopUpView() -> some View {
        VStack(spacing: 20) {
            VStack(spacing: 8) {
                Text("트레이너를 연결해 주세요")
                    .typographyStyle(.heading3, with: .neutral900)
                    .multilineTextAlignment(.center)
                    .padding(.top, 20)
                
                Text("연결하지 않을 경우 일부 기능이 제한돼요\n초대 코드를 입력해 연결해주시겠어요?")
                    .typographyStyle(.body2Medium, with: .neutral500)
                    .multilineTextAlignment(.center)
            }
            
            Button(action: {
                send(.tapPopUpDontShowUntilThreeDaysButton(!store.isHideUntilSelected))
            }) {
                HStack(spacing: 4) {
                    Image(store.isHideUntilSelected ? .icnCheckMarkFilled : .icnCheckMarkEmpty)
                        .resizable()
                        .frame(width: 24, height: 24)
                    Text("3일 동안 보지 않기")
                        .typographyStyle(.body2Medium, with: .neutral500)
                    Spacer()
                }
            }
            
            HStack(spacing: 8) {
                TPopUpAlertView.AlertButton(
                    title: "다음에",
                    style: .secondary,
                    action: {
                        send(.tapPopUpNextButton)
                    }
                )
                
                TPopUpAlertView.AlertButton(
                    title: "연결하기",
                    style: .primary,
                    action: {
                        send(.tapPopUpConnectButton)
                    }
                )
            }
        }
    }
}

private extension TraineeHomeView {
    /// 예정된 수업이 없어요
    struct SessionEmptyView: View {
        var body: some View {
            Text("예정된 수업이 없어요")
                .typographyStyle(.label1Medium, with: .neutral400)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
        }
    }
    
    /// 아직 기록이 없어요
    struct RecordEmptyView: View {
        var body: some View {
            VStack(spacing: 4) {
                Text("아직 기록이 없어요")
                    .typographyStyle(.body2Bold, with: .neutral600)
                    .frame(maxWidth: .infinity)
                
                Text("추가 버튼을 눌러 식사와 운동을 기록해보세요")
                    .typographyStyle(.label1Medium, with: .neutral400)
                    .frame(maxWidth: .infinity)
            }
        }
    }
}
