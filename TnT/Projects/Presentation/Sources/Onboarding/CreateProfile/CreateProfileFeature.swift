//
//  CreateProfileFeature.swift
//  Presentation
//
//  Created by 박민서 on 1/17/25.
//  Copyright © 2025 yapp25thTeamTnT. All rights reserved.
//

import UIKit
import _PhotosUI_SwiftUI
import ComposableArchitecture

import Domain
import DesignSystem
import DIContainer
import Data

/// 역할 선택 화면의 상태 및 로직을 관리하는 리듀서입니다.
@Reducer
public struct CreateProfileFeature {

    @ObservableState
    public struct State: Equatable {
        // MARK: Data related state
        /// 현재 회원가입 정보
        @Shared var signUpEntity: PostSignUpEntity
        /// 현재 선택된 유저 타입 (트레이너/트레이니)
        var userType: UserType
        /// 현재 입력된 사용자 이름
        var userName: String
        /// 선택된 프로필 이미지 (데이터 형식)
        var userImageData: Data?

        // MARK: UI related state
        /// 텍스트 필드 상태 (빈 값 / 입력됨 / 유효하지 않음)
        var view_textFieldStatus: TTextField.Status
        /// 텍스트 필드 최대 길이 제한
        var view_textFieldMaxCount: Int?
        /// 포토 피커 표시 여부
        var view_isPhotoPickerPresented: Bool
        /// "다음" 버튼 활성화 여부
        var view_isNextButtonEnabled: Bool
        /// 네비게이션 여부 (다음 화면 이동)
        var view_isNavigating: Bool
        /// 현재 선택된 이미지 (PhotosPickerItem)
        var view_photoPickerItem: PhotosPickerItem?
        /// 하단 푸터 텍스트 표시 여부 (이름이 유효하지 않을 경우 표시)
        var view_isFooterTextVisible: Bool {
            return view_textFieldStatus == .invalid
        }
        /// 유저의 최대 이름 길이
        var view_nameMaxLength: Int?
        /// 표시되는 팝업
        var view_popUp: PopUp?
        /// 팝업 표시 여부
        var view_isPopUpPresented: Bool
        /// 회원가입 API는 완료됐지만 이미지 캐시 삭제가 실패한 응답
        var pendingImageCachePurgeRetry: PostSignUpResEntity?
        /// 이미지 캐시는 정리됐지만 세션 저장이 실패한 응답
        var pendingSessionSaveRetry: PostSignUpResEntity?
        /// 회원가입 세션 전환 진행 여부
        var sessionTransitionInFlight: Bool

        // MARK: SubFeature state
        var photoLibraryState = PhotoLibraryFeature.State()

        /// `CreateProfileFeature.State`의 생성자
        /// - Parameters:
        ///   - signUpEntity: 현재 회원가입 정보 @Shared
        ///   - userType: 현재 선택된 유저 타입 (기본값: `.trainer`)
        ///   - userName: 입력된 유저 이름  (기본값: 공백)
        ///   - userImageData: 선택된 이미지 데이터 (기본값: `nil`)
        ///   - viewState: UI 관련 상태 (기본값: `ViewState()`).
        ///   - view_textFieldStatus: 텍스트 필드 상태  (기본값: `.empty`)
        ///   - view_textFieldMaxCount: 텍스트 필드 최대 길이 제한 (기본값: `nil`)
        ///   - view_isPhotoPickerPresented: 포토 피커 표시 여부  (기본값: `false`)
        ///   - view_isNextButtonEnabled: "다음" 버튼 활성화 여부  (기본값: `false`)
        ///   - view_isNavigating: 네비게이션 여부  (기본값: `false`)
        ///   - view_photoPickerItem: 현재 선택된 이미지 아이템 (기본값: `nil`)
        ///   - view_nameMaxLength:유저의 최대 이름 길이 (기본값: `nil`)
        public init(
            signUpEntity: Shared<PostSignUpEntity>,
            userType: UserType,
            userImageData: Data? = nil,
            userName: String = "",
            view_textFieldStatus: TTextField.Status = .empty,
            view_textFieldMaxCount: Int? = nil,
            view_isPhotoPickerPresented: Bool = false,
            view_isNextButtonEnabled: Bool = false,
            view_isNavigating: Bool = false,
            view_photoPickerItem: PhotosPickerItem? = nil,
            view_nameMaxLength: Int? = nil,
            view_popUp: PopUp? = nil,
            view_isPopUpPresented: Bool = false,
            pendingImageCachePurgeRetry: PostSignUpResEntity? = nil,
            pendingSessionSaveRetry: PostSignUpResEntity? = nil,
            sessionTransitionInFlight: Bool = false
        ) {
            self._signUpEntity = signUpEntity
            self.userType = userType
            self.userImageData = userImageData
            self.userName = userName
            self.view_textFieldStatus = view_textFieldStatus
            self.view_textFieldMaxCount = view_textFieldMaxCount
            self.view_isPhotoPickerPresented = view_isPhotoPickerPresented
            self.view_isNextButtonEnabled = view_isNextButtonEnabled
            self.view_isNavigating = view_isNavigating
            self.view_photoPickerItem = view_photoPickerItem
            self.view_nameMaxLength = view_nameMaxLength
            self.view_popUp = view_popUp
            self.view_isPopUpPresented = view_isPopUpPresented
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
        /// api 콜 액션을 처리합니다
        case api(APIAction)
        /// 하위 피처 액션을 처리합니다
        case subFeature(SubFeatureAction)
        /// 선택된 이미지 데이터 저장
        case imagePicked(Data?)
        /// 네비게이션 여부 설정
        case setNavigating(RoutingScreen)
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
            /// 바인딩할 액션을 처리합니다
            case binding(BindingAction<State>)
            /// 프로필 사진 변경 버튼이 눌렸을 때 (사진 선택 모달 띄우기)
            case tapWriteButton
            /// "다음으로" 버튼이 눌렸을 때
            case tapNextButton
            /// 팝업 좌측 secondary 버튼 탭
            case tapPopUpSecondaryButton(popUp: PopUp?)
            /// 팝업 우측 primary 버튼 탭
            case tapPopUpPrimaryButton(popUp: PopUp?)
        }

        @CasePathable
        public enum APIAction: Sendable {
            /// FCM 토큰 get
            case getFCMToken
            /// 회원가입 POST
            case postSignUp(fcmToken: String)
        }

        @CasePathable
        public enum SubFeatureAction: Sendable {
            case photoLibrary(PhotoLibraryFeature.Action)
        }
    }

    public init() {}

    public var body: some ReducerOf<Self> {

        Scope(state: \.photoLibraryState, action: \.subFeature.photoLibrary) {
            PhotoLibraryFeature()
        }

        BindingReducer(action: \.view)

        Reduce { state, action in
            switch action {
            case .view(let action):
                switch action {
                case .binding(\.userName):
                    let maxLength = userUseCase.getMaxNameLength()
                    if state.userName.count > maxLength {
                        state.userName = String(state.userName.prefix(maxLength))
                    }
                    return self.validate(&state)

                case .binding(\.view_photoPickerItem):
                    let item: PhotosPickerItem? = state.view_photoPickerItem
                    return .run { [item] send in
                        if let item, let data = try? await item.loadTransferable(type: Data.self) {
                            await send(.imagePicked(data))
                        }
                    }

                case .binding:
                    return .none

                case .tapWriteButton:
                    state.view_isPhotoPickerPresented = true
                    return .none

                case .tapNextButton:
                    state.$signUpEntity.withLock { $0.name = state.userName }
                    state.$signUpEntity.withLock { $0.imageData = state.userImageData }
                    switch state.userType {
                    case .trainee:
                        return .send(.setNavigating(.traineeBasicInfoInput))
                    case .trainer:
                        guard state.sessionTransitionInFlight == false else { return .none }
                        state.sessionTransitionInFlight = true
                        if state.pendingSessionSaveRetry != nil {
                            return .send(.retrySessionSave)
                        }
                        return state.pendingImageCachePurgeRetry == nil
                            ? .send(.api(.getFCMToken))
                            : .send(.retryImageCachePurge)
                    }

                case .tapPopUpSecondaryButton(let popUp):
                    guard popUp != nil else { return .none }
                    return setPopUpStatus(&state, status: nil)

                case .tapPopUpPrimaryButton(let popUp):
                    guard popUp != nil else { return .none }

                    if popUp == .photoAuthorization,
                        let url = URL(string: UIApplication.openSettingsURLString),
                       UIApplication.shared.canOpenURL(url) {
                        UIApplication.shared.open(url)
                    }

                    return .none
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
                            SessionLifecycleLog.remoteMutationFailed(boundary: "trainer_sign_up", error: error)
                            await send(.sessionTransitionFailed)
                        }
                    }
                }

            case .subFeature(let internalAction):
                switch internalAction {
                case .photoLibrary(.showPermissionPopup):
                    return setPopUpStatus(&state, status: .photoAuthorization)

                default:
                    return .none
                }

            case .imagePicked(let imgData):
                state.userImageData = imgData
                return .none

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
                return .send(.setNavigating(.trainerSignUpComplete(result)))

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
                SessionLifecycleLog.purgeFailed(boundary: "trainer_sign_up", error: error)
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
                SessionLifecycleLog.sessionSaveFailed(boundary: "trainer_sign_up", error: error)
                await send(.sessionSaveFailed(result))
            }
        }
    }
}

// MARK: Internal Logic
private extension CreateProfileFeature {
    /// 사용자 입력값을 검증하고 상태를 업데이트합니다.
    func validate(_ state: inout State) -> Effect<Action> {
        let result: TextInputValidationResult = userUseCase.validateUserNameInput(state.userName)
        state.view_textFieldStatus = result.fieldState.toTextFieldStatus(validValue: .filled)
        state.view_isNextButtonEnabled = result.isActionEnabled
        return .none
    }

    /// 팝업 상태, 표시 상태를 업데이트
    /// status nil 입력인 경우 팝업 표시 해제
    func setPopUpStatus(_ state: inout State, status: PopUp?) -> Effect<Action> {
        state.view_popUp = status
        state.view_isPopUpPresented = status != nil
        return .none
    }
}

private extension InputFieldState {
    func toTextFieldStatus(validValue: TTextField.Status) -> TTextField.Status {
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

extension CreateProfileFeature {
    /// 본 화면에서 라우팅(파생)되는 화면
    public enum RoutingScreen: Sendable {
        /// 트레이니 회원가입
        case traineeBasicInfoInput
        /// 트레이너 프로필 생성 완료
        case trainerSignUpComplete(PostSignUpResEntity)
    }
}

// MARK: PopUp
public extension CreateProfileFeature {
    /// 본 화면에 팝업으로 표시되는 목록
    enum PopUp: Equatable, Sendable {
        /// 사진 접근 권한이 필요해요
        case photoAuthorization

        var title: String {
            switch self {
            case .photoAuthorization:
                return "프로필 사진 설정을 위해\n사진 접근 권한이 필요해요"
            }
        }

        var message: String {
            switch self {
            case .photoAuthorization:
                return "‘TnT'는 프로필 사진 설정, 운동 기록 및 식단 기록 저장 등 주요 기능 제공을 위해 사진 접근 권한이 필요합니다.\n설정에서 권한을 활성화해주세요."
            }
        }

        var secondaryAction: Action.View {
            return .tapPopUpSecondaryButton(popUp: self)
        }

        var primaryAction: Action.View {
            return .tapPopUpPrimaryButton(popUp: self)
        }
    }
}
