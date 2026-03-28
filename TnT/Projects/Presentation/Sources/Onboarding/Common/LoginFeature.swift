//
//  LoginFeature.swift
//  Presentation
//
//  Created by 박서연 on 1/24/25.
//  Copyright © 2025 yapp25thTeamTnT. All rights reserved.
//

import ComposableArchitecture
import SwiftUI

import Domain
import DIContainer
import Data

@Reducer
public struct LoginFeature {
    @ObservableState
    public struct State: Equatable {
        public var userType: UserType?
        public var nickname: String?
        public var socialType: LoginType?
        public var socialEmail: String?
        public var postUserEntity: PostSocialEntity?
        public var termState: Bool = false
        public var fcmToken: String?
        /// 로그인 API는 완료됐지만 이미지 캐시 삭제가 실패한 응답
        var pendingImageCachePurgeRetry: PostSocialLoginResEntity?
        /// 이미지 캐시는 정리됐지만 세션 저장이 실패한 응답
        var pendingSessionSaveRetry: PostSocialLoginResEntity?
        /// 로그인 세션 전환 진행 여부
        var sessionTransitionInFlight: Bool = false
        @Shared var signUpEntity: PostSignUpEntity
        @Presents var termFeature: TermFeature.State?

        public init(
            signUpEntity: Shared<PostSignUpEntity>,
            postUserEntity: PostSocialEntity? = nil
        ) {
            self._signUpEntity = signUpEntity
            self.postUserEntity = postUserEntity
        }
    }

    @Dependency(\.userUseCase) private var userUseCase: UserUseCase
    @Dependency(\.socialLogInUseCase) private var socialLoginUseCase: SocialLoginUseCase
    @Dependency(\.pushTokenStorageClient) var pushTokenStorageClient: PushTokenStorageClient
    @Dependency(\.sessionStorageClient) var sessionStorageClient: SessionStorageClient
    @Dependency(\.remoteImageCacheClient) private var remoteImageCacheClient

    public enum Action: ViewAction {
        /// 뷰에서 일어나는 액션을 처리합니다.(카카오,애플로그인 실행)
        case view(View)
        /// api 액션처리
        case api(APIAction)
        /// 하위 화면에서 일어나는 액션을 처리합니다
        case subFeature(SubFeatureAction)
        /// 네비게이션 여부 설정
        case setNavigating(RoutingScreen)
        /// signUpEntity를 소셜로그인 정보로 업데이트
        case updateSignUpEntityWithSocialInfo(res: PostSocialLoginResEntity)
        /// 약관 동의 화면 표시
        case showTermView
        case socialLoginCompleted(PostSocialLoginResEntity)
        case retryImageCachePurge
        case imageCachePurgeSucceeded(PostSocialLoginResEntity)
        case imageCachePurgeFailed(PostSocialLoginResEntity)
        case retrySessionSave
        case sessionSaveSucceeded(PostSocialLoginResEntity)
        case sessionSaveFailed(PostSocialLoginResEntity)
        case sessionTransitionFailed

        @CasePathable
        public enum View: Equatable {
            case tappedAppleLogin
            case tappedKakaoLogin
        }

        @CasePathable
        public enum APIAction: Sendable {
            /// FCM 토큰 받아 주입
            case insertFCMToken(entity: PostSocialEntity)
            /// 소셜 로그인 post 요청
            case postSocialLogin(entity: PostSocialEntity)
        }

        @CasePathable
        public enum SubFeatureAction: Equatable {
            /// 역관 동의 화면에서 발생하는 액션 처리
            case termAction(PresentationAction<TermFeature.Action>)
        }
    }

    public init() {}

    public var body: some ReducerOf<Self> {
        Reduce { state, action in
            switch action {
            case let .view(view):
                guard state.sessionTransitionInFlight == false else { return .none }
                state.sessionTransitionInFlight = true
                if state.pendingSessionSaveRetry != nil {
                    return .send(.retrySessionSave)
                }
                if state.pendingImageCachePurgeRetry != nil {
                    return .send(.retryImageCachePurge)
                }

                switch view {
                case .tappedAppleLogin:
                    return .run { @Sendable send in
                        guard let result = await socialLoginUseCase.appleLogin() else {
                            await send(.sessionTransitionFailed)
                            return
                        }
                        let fcmToken: String?
                        do {
                            fcmToken = try pushTokenStorageClient.read()
                        } catch {
                            await send(.sessionTransitionFailed)
                            return
                        }

                        /// 서버 <-> 소셜 로그인을 위한 객체 생성
                        let entity: PostSocialEntity = PostSocialEntity(
                            socialType: .apple,
                            fcmToken: fcmToken ?? "",
                            socialAccessToken: "",
                            idToken: result.idToken
                        )

                        await send(.api(.insertFCMToken(entity: entity)))
                    }

                case .tappedKakaoLogin:
                    return .run { @Sendable send in
                        guard let result = await socialLoginUseCase.kakaoLogin() else {
                            await send(.sessionTransitionFailed)
                            return
                        }
                        let fcmToken: String?
                        do {
                            fcmToken = try pushTokenStorageClient.read()
                        } catch {
                            await send(.sessionTransitionFailed)
                            return
                        }

                        /// 서버 <-> 소셜 로그인을 위한 객체 생성
                        let entity: PostSocialEntity = PostSocialEntity(
                            socialType: .kakao,
                            fcmToken: fcmToken ?? "",
                            socialAccessToken: result.accessToken,
                            idToken: ""
                        )

                        await send(.api(.insertFCMToken(entity: entity)))
                    }
                }

            case .api(let action):
                switch action {
                case .insertFCMToken(let entity):
                    return .run { send in
                        var mutatedEntity = entity
                        if let fcmToken = try? await socialLoginUseCase.getFCMToken() {
                            mutatedEntity.fcmToken = fcmToken
                            await send(.api(.postSocialLogin(entity: mutatedEntity)))
                        } else {
                            let fcmToken: String? = try? pushTokenStorageClient.read()
                            mutatedEntity.fcmToken = fcmToken ?? ""
                            await send(.api(.postSocialLogin(entity: mutatedEntity)))
                        }
                    }

                case .postSocialLogin(let entity):
                    return .run { send in
                        do {
                            let result: PostSocialLoginResEntity = try await userUseCase.postSocialLogin(entity)
                            await send(.socialLoginCompleted(result))
                        } catch {
                            SessionLifecycleLog.remoteMutationFailed(boundary: "login", error: error)
                            await send(.sessionTransitionFailed)
                        }
                    }
                }

            case .subFeature(.termAction(.presented(.setNavigating))):
                state.termFeature = nil
                state.$signUpEntity.withLock { $0.collectionAgreement = true }
                state.$signUpEntity.withLock { $0.serviceAgreement = true }
                state.$signUpEntity.withLock { $0.advertisementAgreement = true }
                return .send(.setNavigating(.userTypeSelection))

            case .subFeature(.termAction(.dismiss)):
                state.termFeature = nil
                return .none

            case .subFeature:
                return .none

            case .updateSignUpEntityWithSocialInfo(let res):
                guard let socialType = SocialType(rawValue: res.socialType ?? "") else { return .none }
                state.$signUpEntity.withLock { $0.socialId = res.socialId }
                state.$signUpEntity.withLock { $0.socialEmail = res.socialEmail }
                state.$signUpEntity.withLock { $0.socialType = socialType }
                return .send(.showTermView)

            case .showTermView:
                state.termFeature = .init()
                return .none

            case let .socialLoginCompleted(result):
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

                switch result.memberType {
                case .trainer:
                    return .send(.setNavigating(.trainerHome))
                case .trainee:
                    return .send(.setNavigating(.traineeHome))
                case .unregistered:
                    return .send(.updateSignUpEntityWithSocialInfo(res: result))
                case .unknown:
                    print("unknown 타입이에요 토스트해줏요")
                    return .none
                }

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
        .ifLet(\.termFeature, action: \.subFeature.termAction.presented) {
            TermFeature()
        }
    }

    private func purgeImageCache(for result: PostSocialLoginResEntity) -> Effect<Action> {
        .run { send in
            do {
                try await remoteImageCacheClient.purgeUserData()
                await send(.imageCachePurgeSucceeded(result))
            } catch {
                SessionLifecycleLog.purgeFailed(boundary: "login", error: error)
                await send(.imageCachePurgeFailed(result))
            }
        }
    }

    private func saveSession(for result: PostSocialLoginResEntity) -> Effect<Action> {
        .run { send in
            switch result.memberType {
            case .unregistered:
                await send(.sessionSaveSucceeded(result))
                return
            case .unknown:
                await send(.sessionTransitionFailed)
                return
            case .trainer, .trainee:
                break
            }

            guard let sessionId = result.sessionId?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !sessionId.isEmpty else {
                await send(.sessionTransitionFailed)
                return
            }

            do {
                try sessionStorageClient.saveSessionId(sessionId)
                await send(.sessionSaveSucceeded(result))
            } catch {
                SessionLifecycleLog.sessionSaveFailed(boundary: "login", error: error)
                await send(.sessionSaveFailed(result))
            }
        }
    }
}

extension LoginFeature {
    /// 본 화면에서 라우팅(파생)되는 화면
    public enum RoutingScreen {
        case traineeHome
        case trainerHome
        case userTypeSelection
    }
}
