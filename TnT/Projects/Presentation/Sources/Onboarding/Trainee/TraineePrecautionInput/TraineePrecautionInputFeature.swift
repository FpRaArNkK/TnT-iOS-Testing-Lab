//
//  TraineePrecautionInputFeature.swift
//  Presentation
//
//  Created by 박민서 on 1/25/25.
//  Copyright © 2025 yapp25thTeamTnT. All rights reserved.
//

import ComposableArchitecture

import Domain
import DesignSystem
import DIContainer
import Data

/// 트레이너에게 전달할 주의사항 입력을 관리하는 리듀서
/// - 사용자가 자유롭게 텍스트 입력 가능
/// - 입력된 내용을 검증하여 "다음" 버튼 활성화
@Reducer
public struct TraineePrecautionInputFeature {

    @ObservableState
    public struct State: Equatable {
        // MARK: Data related state
        /// 현재 회원가입 정보
        @Shared var signUpEntity: PostSignUpEntity
        /// 사용자가 입력한 주의사항
        var precaution: String

        // MARK: UI related state
        /// 텍스트 에디터 상태 (빈 값 / 입력됨 / 유효하지 않음)
        var view_editorStatus: TTextEditor.Status
        /// 텍스트 에디터 최대 길이 제한
        var view_editorMaxCount: Int?
        /// 텍스트 에디터 포커스 여부
        var view_focusField: Bool
        /// "다음" 버튼 활성화 여부
        var view_isNextButtonEnabled: Bool
        /// 회원가입 API는 완료됐지만 이미지 캐시 삭제가 실패한 응답
        var pendingImageCachePurgeRetry: PostSignUpResEntity?
        /// 이미지 캐시는 정리됐지만 세션 저장이 실패한 응답
        var pendingSessionSaveRetry: PostSignUpResEntity?
        /// 회원가입 세션 전환 진행 여부
        var sessionTransitionInFlight: Bool

        /// `TraineePrecautionInputFeature.State`의 생성자
        /// - Parameters:
        ///   - signUpEntity: 현재 회원가입 정보 @Shared
        ///   - precaution: 입력된 주의사항 (기본값: `""`)
        ///   - view_editorStatus: 텍스트 에디터 상태 (기본값: `.empty`)
        ///   - view_editorMaxCount: 텍스트 에디터 최대 길이 제한 (기본값: `nil`)
        ///   - view_focusField: 텍스트 에디터 포커스 여부 (기본값: `false`)
        ///   - view_isNextButtonEnabled: "다음" 버튼 활성화 여부 (기본값: `true`)
        public init(
            signUpEntity: Shared<PostSignUpEntity>,
            precaution: String = "",
            view_editorStatus: TTextEditor.Status = .empty,
            view_editorMaxCount: Int? = nil,
            view_focusField: Bool = false,
            view_isNextButtonEnabled: Bool = true,
            pendingImageCachePurgeRetry: PostSignUpResEntity? = nil,
            pendingSessionSaveRetry: PostSignUpResEntity? = nil,
            sessionTransitionInFlight: Bool = false
        ) {
            self._signUpEntity = signUpEntity
            self.precaution = precaution
            self.view_editorStatus = view_editorStatus
            self.view_editorMaxCount = view_editorMaxCount
            self.view_focusField = view_focusField
            self.view_isNextButtonEnabled = view_isNextButtonEnabled
            self.pendingImageCachePurgeRetry = pendingImageCachePurgeRetry
            self.pendingSessionSaveRetry = pendingSessionSaveRetry
            self.sessionTransitionInFlight = sessionTransitionInFlight
        }
    }

    @Dependency(\.userUseCase) private var userUseCase: UserUseCase
    @Dependency(\.socialLogInUseCase) private var socialLoginUseCase: SocialLoginUseCase
    @Dependency(\.pushTokenStorageClient) var pushTokenStorageClient: PushTokenStorageClient
    @Dependency(\.sessionStorageClient) var sessionStorageClient: SessionStorageClient
    @Dependency(\.remoteImageCacheClient) private var remoteImageCacheClient

    public enum Action: Sendable, ViewAction {
        /// 뷰에서 발생한 액션을 처리합니다.
        case view(View)
        /// api 액션처리
        case api(APIAction)
        /// 네비게이션 여부 설정
        case setNavigating(PostSignUpResEntity)
        case signUpCompleted(PostSignUpResEntity)
        case retryImageCachePurge
        case imageCachePurgeSucceeded(PostSignUpResEntity)
        case imageCachePurgeFailed(PostSignUpResEntity)
        case retrySessionSave
        case sessionSaveSucceeded(PostSignUpResEntity)
        case sessionSaveFailed(PostSignUpResEntity)
        case sessionTransitionFailed

        @CasePathable
        public enum View: Sendable, BindableAction {
            /// 바인딩할 액션을 처리
            case binding(BindingAction<State>)
            /// "다음으로" 버튼이 눌렸을 때
            case tapNextButton
            /// 포커스 상태 변경
            case setFocus(Bool)
        }

        @CasePathable
        public enum APIAction: Sendable {
            /// FCM 토큰 get
            case getFCMToken
            /// 회원가입 POST
            case postSignUp(fcmToken: String)
        }
    }

    public init() {}

    public var body: some ReducerOf<Self> {
        BindingReducer(action: \.view)

        Reduce { state, action in
            switch action {
            case .view(let action):
                switch action {
                case .binding(\.precaution):
                    return self.validateInput(&state)

                case .binding:
                    return .none

                case .setFocus(let isOn):
                    state.view_focusField = isOn
                    return .none

                case .tapNextButton:
                    guard state.sessionTransitionInFlight == false else { return .none }
                    state.sessionTransitionInFlight = true
                    state.$signUpEntity.withLock { $0.cautionNote = state.precaution }
                    if state.pendingSessionSaveRetry != nil {
                        return .send(.retrySessionSave)
                    }
                    return state.pendingImageCachePurgeRetry == nil
                        ? .send(.api(.getFCMToken))
                        : .send(.retryImageCachePurge)
                }

            case .api(let action):
                switch action {
                case .getFCMToken:
                    return .run { send in
                        if let fcmToken = try? await socialLoginUseCase.getFCMToken() {
                            await send(.api(.postSignUp(fcmToken: fcmToken)))
                        } else {
                            let fcmToken: String? = try? pushTokenStorageClient.read()
                            await send(.api(.postSignUp(fcmToken: fcmToken ?? "")))
                        }
                    }

                case .postSignUp(let fcmToken):
                    state.$signUpEntity.withLock { $0.fcmToken = fcmToken }
                    let signUpEntity = state.signUpEntity
                    return .run { send in
                        do {
                            let result: PostSignUpResEntity = try await userUseCase.postSignUp(signUpEntity)
                            await send(.signUpCompleted(result))
                        } catch {
                            SessionLifecycleLog.remoteMutationFailed(boundary: "trainee_sign_up", error: error)
                            await send(.sessionTransitionFailed)
                        }
                    }
                }

            case let .signUpCompleted(result):
                return purgeImageCache(for: result)

            case .retryImageCachePurge:
                guard let result = state.pendingImageCachePurgeRetry else {
                    state.sessionTransitionInFlight = false
                    return .none
                }
                return purgeImageCache(for: result)

            case let .imageCachePurgeSucceeded(result):
                state.pendingImageCachePurgeRetry = nil
                return saveSession(for: result)

            case .retrySessionSave:
                guard let result = state.pendingSessionSaveRetry else {
                    state.sessionTransitionInFlight = false
                    return .none
                }
                return saveSession(for: result)

            case let .sessionSaveSucceeded(result):
                state.pendingSessionSaveRetry = nil
                state.sessionTransitionInFlight = false
                return .send(.setNavigating(result))

            case let .sessionSaveFailed(result):
                state.pendingSessionSaveRetry = result
                state.sessionTransitionInFlight = false
                return .none

            case let .imageCachePurgeFailed(result):
                state.pendingImageCachePurgeRetry = result
                state.sessionTransitionInFlight = false
                return .none

            case .sessionTransitionFailed:
                state.sessionTransitionInFlight = false
                return .none

            case .setNavigating:
                return .none
            }
        }
    }

    private func purgeImageCache(for result: PostSignUpResEntity) -> Effect<Action> {
        .run { send in
            do {
                try await remoteImageCacheClient.purgeUserData()
                await send(.imageCachePurgeSucceeded(result))
            } catch {
                SessionLifecycleLog.purgeFailed(boundary: "trainee_sign_up", error: error)
                await send(.imageCachePurgeFailed(result))
            }
        }
    }

    private func saveSession(for result: PostSignUpResEntity) -> Effect<Action> {
        .run { send in
            let sessionId: String = result.sessionId.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !sessionId.isEmpty else {
                await send(.sessionTransitionFailed)
                return
            }

            do {
                try sessionStorageClient.saveSessionId(sessionId)
                await send(.sessionSaveSucceeded(result))
            } catch {
                SessionLifecycleLog.sessionSaveFailed(boundary: "trainee_sign_up", error: error)
                await send(.sessionSaveFailed(result))
            }
        }
    }
}

// MARK: Internal Logic
private extension TraineePrecautionInputFeature {
    /// 텍스트 에디터 입력값을 검증하고 상태를 업데이트
    func validateInput(_ state: inout State) -> Effect<Action> {
        let result: TextInputValidationResult = userUseCase.validatePrecautionInput(state.precaution)
        state.view_editorStatus = result.fieldState.toTextEditorStatus(validValue: .filled)
        state.view_isNextButtonEnabled = result.isActionEnabled
        return .none
    }

}

private extension InputFieldState {
    func toTextEditorStatus(validValue: TTextEditor.Status) -> TTextEditor.Status {
        switch self {
        case .empty:
            return .empty
        case .valid:
            return validValue
        case .invalid:
            return .invalid
        }
    }
}
