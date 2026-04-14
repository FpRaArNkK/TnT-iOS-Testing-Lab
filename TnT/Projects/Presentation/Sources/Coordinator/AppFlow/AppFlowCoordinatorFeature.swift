//
//  AppFlowCoordinatorFeature.swift
//  Presentation
//
//  Created by 박민서 on 2/4/25.
//  Copyright © 2025 yapp25thTeamTnT. All rights reserved.
//

import Foundation
import OSLog
import SwiftUI
import ComposableArchitecture

import Domain
import DIContainer

public enum AppFlow: Sendable {
    case onboardingFlow(OnboardingFlowFeature.State)
    case traineeMainFlow(TraineeMainFlowFeature.State)
    case trainerMainFlow(TrainerMainFlowFeature.State)
}

@Reducer
public struct AppFlowCoordinatorFeature {
    @ObservableState
    public struct State: Equatable {
        // MARK: Data related state
        /// 트레이너/트레이니 연결 여부
        @Shared(.appStorage(AppStorage.isConnected)) var isConnected: Bool = false
        /// 유저 멤버 유형
        var userType: UserType?
        // MARK: UI related state
        /// 스플래시 표시 여부
        var view_isSplashActive: Bool
        /// 팝업 표시 여부
        var view_isPopUpPresented: Bool
        /// 도메인 캐시 삭제 실패 후 재시도할 세션 bootstrap 결정
        var pendingDomainCacheClearRetry: SessionBootstrapDecision?
        /// 이미지 캐시 삭제 실패 후 재시도할 세션 bootstrap 결정
        var pendingImageCachePurgeRetry: SessionBootstrapDecision?
        /// 로컬 세션 삭제 실패 후 재시도할 세션 bootstrap 결정
        var pendingStoredSessionDeletionRetry: SessionBootstrapDecision?
        /// 복구 팝업에서 세션 만료 안내를 확인했는지 여부
        var didAcknowledgeSessionExpiration: Bool
        /// 현재 앱 생명주기에서 bootstrap을 시작했는지 여부
        var didStartSessionBootstrap: Bool

        // MARK: SubFeature state
        var trainerMainState: TrainerMainFlowFeature.State?
        var traineeMainState: TraineeMainFlowFeature.State?
        var onboardingState: OnboardingFlowFeature.State?

        public init(
            userType: UserType? = nil,
            view_isSplashActive: Bool = true,
            view_isPopUpPresented: Bool = false,
            pendingDomainCacheClearRetry: SessionBootstrapDecision? = nil,
            pendingImageCachePurgeRetry: SessionBootstrapDecision? = nil,
            pendingStoredSessionDeletionRetry: SessionBootstrapDecision? = nil,
            didAcknowledgeSessionExpiration: Bool = false,
            didStartSessionBootstrap: Bool = false,
            onboardingState: OnboardingFlowFeature.State? = nil,
            trainerMainState: TrainerMainFlowFeature.State? = nil,
            traineeMainState: TraineeMainFlowFeature.State? = nil
        ) {
            self.userType = userType
            self.view_isSplashActive = view_isSplashActive
            self.view_isPopUpPresented = view_isPopUpPresented
            self.pendingDomainCacheClearRetry = pendingDomainCacheClearRetry
            self.pendingImageCachePurgeRetry = pendingImageCachePurgeRetry
            self.pendingStoredSessionDeletionRetry = pendingStoredSessionDeletionRetry
            self.didAcknowledgeSessionExpiration = didAcknowledgeSessionExpiration
            self.didStartSessionBootstrap = didStartSessionBootstrap
            self.onboardingState = onboardingState
            self.trainerMainState = trainerMainState
            self.traineeMainState = traineeMainState
        }
    }

    public enum Action: ViewAction {
        case view(View)
        /// 하위 코디네이터에서 일어나는 액션을 처리합니다
        case subFeature(SubFeatureAction)
        /// api 콜 액션을 처리합니다
        case api(APIAction)
        /// 저장 세션 정보 확인
        case checkSessionInfo
        /// 저장 세션 유무와 무관한 앱 시작 정리
        case bootstrapSession
        /// 세션 bootstrap 결정 적용
        case applySessionBootstrap(SessionBootstrapDecision)
        case sessionCacheClearSucceeded(SessionBootstrapDecision)
        case sessionCacheClearFailed(SessionBootstrapDecision)
        case retrySessionCacheClear
        case retryImageCachePurge
        case imageCachePurgeSucceeded(SessionBootstrapDecision)
        case imageCachePurgeFailed(SessionBootstrapDecision)
        case deleteStoredSession(SessionBootstrapDecision)
        case storedSessionDeletionSucceeded(SessionBootstrapDecision)
        case storedSessionDeletionFailed(SessionBootstrapDecision)
        case retryStoredSessionDeletion
        /// 현재 유저 정보 업데이트
        case updateUserInfo(type: UserType?, isConnected: Bool)
        /// 스플래시 표시 종료 시
        case splashFinished

        @CasePathable
        public enum View: Sendable, BindableAction {
            /// 바인딩할 액션을 처리
            case binding(BindingAction<State>)
            /// 첫 진입 시
            case onAppear
            /// 세션 만료 팝업 표시 여부 변경
            case setSessionExpiredPopup(Bool)
            /// 세션 만료 팝업 확인 버튼 탭
            case tapSessionExpiredPopupConfirmButton
            /// Notification 액션 처리
            case notification(NotificationAction)
        }

        @CasePathable
        public enum SubFeatureAction: Sendable {
            /// 온보딩 플로우 코디네이터에서 발생하는 액션 처리
            case onboardingFlow(OnboardingFlowFeature.Action)
            /// 트레이너 메인탭 플로우 코디네이터에서 발생하는 액션 처리
            case trainerMainFlow(TrainerMainFlowFeature.Action)
            /// 트레이니 메인탭 플로우 코디네이터에서 발생하는 액션 처리
            case traineeMainFlow(TraineeMainFlowFeature.Action)
        }

        @CasePathable
        public enum APIAction: Sendable {
            /// 로그인 세션 유효 확인 API
            case checkSession
        }

        @CasePathable
        public enum NotificationAction: Sendable {
            /// 세션 만료 팝업 표시
            case showSessionExpiredPopup
            /// 트레이너/트레이니 연결 완료 알림 탭 시
            case showConnectCompletion(trainerId: Int64, traineeId: Int64)
        }
    }

    @Dependency(\.userUseCase) private var userUseCase: UserUseCase
    @Dependency(\.sessionStorageClient) private var sessionStorageClient
    @Dependency(\.remoteImageCacheClient) private var remoteImageCacheClient

    public init() {}

    public var body: some Reducer<State, Action> {
        BindingReducer(action: \.view)

        Reduce { state, action in
            switch action {
            case .view(let action):
                switch action {
                case .binding:
                    return .none

                case .onAppear:
                    guard state.didStartSessionBootstrap == false else { return .none }
                    state.didStartSessionBootstrap = true
                    return .merge(
                        .run { send in
                            try await Task.sleep(for: .seconds(1))
                            await send(.splashFinished)
                        },
                        .send(.bootstrapSession)
                    )

                case .setSessionExpiredPopup(let isPresented):
                    state.view_isPopUpPresented = isPresented
                    return .none

                case .tapSessionExpiredPopupConfirmButton:
                    if state.pendingDomainCacheClearRetry != nil {
                        state.view_isPopUpPresented = false
                        state.didAcknowledgeSessionExpiration = true
                        return .send(.retrySessionCacheClear)
                    }
                    if state.pendingImageCachePurgeRetry != nil {
                        state.view_isPopUpPresented = false
                        state.didAcknowledgeSessionExpiration = true
                        return .send(.retryImageCachePurge)
                    }
                    if state.pendingStoredSessionDeletionRetry != nil {
                        state.view_isPopUpPresented = false
                        state.didAcknowledgeSessionExpiration = true
                        return .send(.retryStoredSessionDeletion)
                    }
                    state.view_isPopUpPresented = false
                    return self.setFlow(.onboardingFlow(.init()), state: &state)

                case .notification(let action):
                    switch action {
                    case .showSessionExpiredPopup:
                        state.view_isPopUpPresented = true
                        return .none

                    case let .showConnectCompletion(trainerId, traineeId):
                        return self.setFlow(.trainerMainFlow(.init(path:
                                .init([
                                    .mainTab(.home(.init())),
                                    .connectionComplete(.init(traineeId: traineeId, trainerId: trainerId))
                                ])
                        )), state: &state)
                    }
                }

            case .subFeature(let internalAction):
                switch internalAction {
                case .onboardingFlow(.switchFlow(let flow)),
                        .traineeMainFlow(.switchFlow(let flow)),
                        .trainerMainFlow(.switchFlow(let flow)):
                    return self.setFlow(flow, state: &state)
                default:
                    return .none
                }

            case .api(let action):
                switch action {
                case .checkSession:
                    return .run { send in
                        let outcome: SessionCheckOutcome = await userUseCase.getSessionCheckOutcome()
                        let decision: SessionBootstrapDecision = SessionBootstrapPolicy.resolve(outcome: outcome)
                        await send(.applySessionBootstrap(decision))
                    }
                }

            case .bootstrapSession:
                return .run { send in
                    #if TNT_PERFORMANCE_VARIANTS
                    ScreenUseCasePerformanceDomainBypassGate.reset()
                    do {
                        try await ImagePerformanceMeasurementRuntime.resetCachesIfRequested()
                    } catch {
                        PerformanceMetricLog.emit(
                            kind: "image",
                            name: "ImageCacheResetFailed",
                            attributes: ["error.type": String(reflecting: type(of: error))]
                        )
                        return
                    }
                    #endif
                    try? await userUseCase.performSessionCacheMaintenance()
                    await send(.checkSessionInfo)
                }

            case .checkSessionInfo:
                let environment: [String: String] = ProcessInfo.processInfo.environment
                let session: String? = try? sessionStorageClient.readSessionId()
                let bootstrapPlan: SessionBootstrapPlan = MeasurementSessionBootstrapPolicy.plan(
                    hasStoredSession: session != nil,
                    environment: environment
                )
                switch bootstrapPlan {
                case .requiresSessionCheck:
                    return .send(.api(.checkSession))
                case .complete(let decision):
                    return .send(.applySessionBootstrap(decision))
                }

            case let .applySessionBootstrap(decision):
                state.didAcknowledgeSessionExpiration = false
                if decision.shouldDeleteStoredSession {
                    return clearSessionCaches(decision: decision)
                }
                return completeSessionBootstrap(decision)

            case let .sessionCacheClearSucceeded(decision):
                state.pendingDomainCacheClearRetry = nil
                return .run { send in
                    await purgeImageCache(decision: decision, send: send)
                }

            case let .sessionCacheClearFailed(decision):
                state.pendingDomainCacheClearRetry = decision
                state.pendingImageCachePurgeRetry = nil
                state.pendingStoredSessionDeletionRetry = nil
                state.view_isPopUpPresented = true
                return .none

            case .retrySessionCacheClear:
                guard let decision = state.pendingDomainCacheClearRetry else { return .none }
                return clearSessionCaches(decision: decision)

            case .retryImageCachePurge:
                guard let decision = state.pendingImageCachePurgeRetry else { return .none }
                return .run { send in
                    await purgeImageCache(decision: decision, send: send)
                }

            case let .imageCachePurgeSucceeded(decision):
                state.pendingDomainCacheClearRetry = nil
                state.pendingImageCachePurgeRetry = nil
                state.pendingStoredSessionDeletionRetry = nil
                return .send(.deleteStoredSession(decision))

            case let .imageCachePurgeFailed(decision):
                state.pendingDomainCacheClearRetry = nil
                state.pendingImageCachePurgeRetry = decision
                state.pendingStoredSessionDeletionRetry = nil
                state.view_isPopUpPresented = true
                return .none

            case let .deleteStoredSession(decision):
                return .run { send in
                    do {
                        try sessionStorageClient.deleteSessionId()
                        await send(.storedSessionDeletionSucceeded(decision))
                    } catch {
                        SessionLifecycleLog.sessionDeletionFailed(
                            boundary: "app_bootstrap",
                            error: error
                        )
                        await send(.storedSessionDeletionFailed(decision))
                    }
                }

            case let .storedSessionDeletionSucceeded(decision):
                state.pendingDomainCacheClearRetry = nil
                state.pendingImageCachePurgeRetry = nil
                state.pendingStoredSessionDeletionRetry = nil
                let shouldPresentSessionExpiredPopup: Bool =
                    decision.shouldPresentSessionExpiredPopup &&
                    state.didAcknowledgeSessionExpiration == false
                state.didAcknowledgeSessionExpiration = false
                return completeSessionBootstrap(
                    decision,
                    shouldPresentSessionExpiredPopup: shouldPresentSessionExpiredPopup
                )

            case let .storedSessionDeletionFailed(decision):
                state.pendingDomainCacheClearRetry = nil
                state.pendingImageCachePurgeRetry = nil
                state.pendingStoredSessionDeletionRetry = decision
                state.view_isPopUpPresented = true
                return .none

            case .retryStoredSessionDeletion:
                guard let decision = state.pendingStoredSessionDeletionRetry else { return .none }
                return .send(.deleteStoredSession(decision))

            case let .updateUserInfo(userType, isConnected):
                state.$isConnected.withLock { $0 = isConnected }

                switch userType {
                case .trainee:
                    return self.setFlow(.traineeMainFlow(.init()), state: &state)
                case .trainer:
                    return self.setFlow(.trainerMainFlow(.init()), state: &state)
                default:
                    return self.setFlow(.onboardingFlow(.init()), state: &state)
                }

            case .splashFinished:
                state.view_isSplashActive = false
                return .none
            }
        }
        .ifLet(\.onboardingState, action: \.subFeature.onboardingFlow) { OnboardingFlowFeature() }
        .ifLet(\.trainerMainState, action: \.subFeature.trainerMainFlow) { TrainerMainFlowFeature() }
        .ifLet(\.traineeMainState, action: \.subFeature.traineeMainFlow) { TraineeMainFlowFeature() }
    }

    private func purgeImageCache(
        decision: SessionBootstrapDecision,
        send: Send<Action>
    ) async {
        do {
            try await remoteImageCacheClient.purgeUserData()
            await send(.imageCachePurgeSucceeded(decision))
        } catch {
            SessionLifecycleLog.purgeFailed(boundary: "app_bootstrap", error: error)
            await send(.imageCachePurgeFailed(decision))
        }
    }

    private func clearSessionCaches(decision: SessionBootstrapDecision) -> Effect<Action> {
        .run { send in
            do {
                try await userUseCase.clearSessionCaches()
                await send(.sessionCacheClearSucceeded(decision))
            } catch {
                SessionLifecycleLog.domainCacheClearFailed(
                    boundary: "app_bootstrap",
                    error: error
                )
                await send(.sessionCacheClearFailed(decision))
            }
        }
    }

    private func completeSessionBootstrap(
        _ decision: SessionBootstrapDecision,
        shouldPresentSessionExpiredPopup: Bool? = nil
    ) -> Effect<Action> {
        .concatenate(
            .send(
                .view(
                    .setSessionExpiredPopup(
                        shouldPresentSessionExpiredPopup ?? decision.shouldPresentSessionExpiredPopup
                    )
                )
            ),
            .send(
                .updateUserInfo(
                    type: decision.userType,
                    isConnected: decision.isConnected
                )
            )
        )
    }
}

enum SessionLifecycleLog {
    private static let logger: Logger = Logger(
        subsystem: Bundle.main.bundleIdentifier ?? "TnT",
        category: "SessionLifecycle"
    )

    static func purgeFailed(boundary: String, error: Error) {
        failure(operation: "Image cache purge", boundary: boundary, error: error)
    }

    static func domainCacheClearFailed(boundary: String, error: Error) {
        failure(operation: "Domain cache clear", boundary: boundary, error: error)
    }

    static func sessionDeletionFailed(boundary: String, error: Error) {
        failure(operation: "Session deletion", boundary: boundary, error: error)
    }

    static func sessionSaveFailed(boundary: String, error: Error) {
        failure(operation: "Session save", boundary: boundary, error: error)
    }

    static func remoteMutationFailed(boundary: String, error: Error) {
        failure(operation: "Remote session mutation", boundary: boundary, error: error)
    }

    private static func failure(operation: String, boundary: String, error: Error) {
        logger.error(
            "\(operation, privacy: .public) failed at \(boundary, privacy: .public); error=\(String(reflecting: type(of: error)), privacy: .public)"
        )
    }
}

enum MeasurementSessionBootstrapPolicy {
    private static let environmentKeys: [String] = [
        "TNT_PERFORMANCE_MEASUREMENT_REMOTE_BASE_URL",
        "TNT_PERFORMANCE_MEASUREMENT_RUN_ID",
        "TNT_PERFORMANCE_MEASUREMENT_COHORT_ID",
        "TNT_PERFORMANCE_MEASUREMENT_FLOW_ID",
        "TNT_PERFORMANCE_MEASUREMENT_ITERATION_ID"
    ]

    static func plan(
        hasStoredSession: Bool,
        environment: [String: String]
    ) -> SessionBootstrapPlan {
        #if TNT_REAL_DEVICE_PERFORMANCE_MEASUREMENT
        if hasCompleteMeasurementContext(environment) {
            return .requiresSessionCheck
        }
        #endif

        return SessionBootstrapPolicy.plan(hasStoredSession: hasStoredSession)
    }

    private static func hasCompleteMeasurementContext(_ environment: [String: String]) -> Bool {
        environmentKeys.allSatisfy { key in
            guard let value: String = environment[key] else { return false }
            return value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
        }
    }
}

extension AppFlowCoordinatorFeature {
    /// 앱의 흐름을 조절합니다
    /// 선택된 플로우에 따라 유저타입도 분기처리됩니다
    private func setFlow(_ flow: AppFlow, state: inout State) -> Effect<Action> {
        state.onboardingState = nil
        state.traineeMainState = nil
        state.trainerMainState = nil

        switch flow {
        case .onboardingFlow(let flowState):
            state.userType = nil
            state.onboardingState = flowState
        case .traineeMainFlow(let flowState):
            state.userType = .trainee
            state.traineeMainState = flowState
        case .trainerMainFlow(let flowState):
            state.userType = .trainer
            state.trainerMainState = flowState
        }

        return .none
    }
}
