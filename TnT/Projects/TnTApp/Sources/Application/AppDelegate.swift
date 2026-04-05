//
//  AppDelegate.swift
//  TnT
//
//  Created by 박서연 on 1/4/25.
//  Copyright © 2025 yapp25-app2team. All rights reserved.
//

import UIKit
import Firebase
import FirebaseMessaging
import UserNotifications

import Data
import Domain

class AppDelegate: UIResponder, UIApplicationDelegate {

    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        /// Firebase 설정
        FirebaseApp.configure()
        UNUserNotificationCenter.current().delegate = self
        /// FCM 메시징 델리게이트 설정
        Messaging.messaging().delegate = self
        
        // 실기기 성능 측정에서는 권한 prompt와 APNs 등록이 trace에 섞이지 않게 앱 시작 경로에서 제외합니다.
        if !NotificationManager.shouldSkipRegistrationForPerformanceMeasurement {
            NotificationManager.shared.checkNotificationPermission()
            UIApplication.shared.registerForRemoteNotifications()
        }

        return true
    }

    // MARK: - APNs 등록 성공
    func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
        let tokenString = deviceToken.map { String(format: "%02.2hhx", $0) }.joined()

        print("✅ APNs Device Token: \(tokenString)")
        Messaging.messaging().apnsToken = deviceToken
    }

    // MARK: - APNs 등록 실패
    func application(_ application: UIApplication, didFailToRegisterForRemoteNotificationsWithError error: Error) {
        print("❌ APNs 등록 실패: \(error.localizedDescription)")
    }
}

// MARK: - UNUserNotificationCenterDelegate
extension AppDelegate: UNUserNotificationCenterDelegate {
    /// 포그라운드에서 알림 처리
    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.sound, .badge, .list, .banner])
    }
    
    /// fore/background 알림 탭했을 때 처리
    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        let userInfo = response.notification.request.content.userInfo
        
        if let trainerIdString = userInfo["trainerId"] as? String,
           let trainerId = Int64(trainerIdString),
           let traineeIdString = userInfo["traineeId"] as? String,
           let traineeId = Int64(traineeIdString) {
            NotificationCenter.default.post(
                name: NSNotification.Name.fcmUserConnectedNotification,
                object: nil,
                userInfo: [
                    "trainerId": trainerId,
                    "traineeId": traineeId
                ]
            )
        }
        
        completionHandler()
    }
}

// MARK: - MessagingDelegate (FCM 토큰 가져오기)
extension AppDelegate: MessagingDelegate {
    func messaging(_ messaging: Messaging, didReceiveRegistrationToken fcmToken: String?) {
        guard let fcmToken = fcmToken else {
            print("❌ FCM 토큰을 가져오지 못했습니다.")
            return
        }

        PushTokenStorageClient.live.save(fcmToken)

        print("✅ FCM 등록 토큰: \(fcmToken)")
    }
}

extension AppDelegate {
    // SceneDelegate
    func application(_ application: UIApplication, configurationForConnecting connectingSceneSession: UISceneSession, options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        let sceneConfig = UISceneConfiguration(name: nil, sessionRole: connectingSceneSession.role)
        sceneConfig.delegateClass = SceneDelegate.self
        return sceneConfig
    }
}
