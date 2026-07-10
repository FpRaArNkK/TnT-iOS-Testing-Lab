# Diet Before / After

같은 사용자가 `Home → 내 정보 → Home 재진입 → 짧은 스크롤 → 식단 상세`를 직접 조작한 흐름입니다. 영상은 캐시 적용 전후의 화면 경험을 설명하고, 수치는 별도로 봉인한 실기기 actual-screen aggregate에서만 가져왔습니다.

![Diet 화면 재진입 Before After 비교](Media/diet-home-reentry-comparison.png)

## 전체 흐름

<table>
  <tr>
    <th>Before · cache bypass</th>
    <th>After · cache enabled</th>
  </tr>
  <tr>
    <td>
      <a href="Media/diet-before.mp4">
        <img src="Media/diet-before-home-reentry.png" alt="캐시 우회 상태에서 Diet Home 재진입 이미지가 로딩되는 화면" width="360" />
      </a>
    </td>
    <td>
      <a href="Media/diet-after.mp4">
        <img src="Media/diet-after-home-reentry.png" alt="캐시 적용 상태에서 Diet Home 재진입 즉시 이미지가 보이는 화면" width="360" />
      </a>
    </td>
  </tr>
  <tr>
    <td align="center"><a href="Media/diet-before.mp4">Before 영상 보기</a></td>
    <td align="center"><a href="Media/diet-after.mp4">After 영상 보기</a></td>
  </tr>
</table>

두 영상은 자동 탭이 아니라 같은 순서의 물리 조작으로 촬영했습니다. 조작 간격을 인위적으로 맞추지 않았으며 영상 길이와 프레임은 성능 수치로 사용하지 않습니다.

## 실기기 측정 결과

| 항목 | cache bypass | cache enabled |
| --- | ---: | ---: |
| API origin 요청 | 3회 | **0회** |
| 이미지 origin 요청 | 1회 | **0회** |
| 화면 상태 반영 p50 | 1,092.6ms | **212.6ms** |
| 유효 표본 | 10회 | 10회 |

Diet 재진입은 p50이 **80.5% 감소**했고 latency 판정은 `IMPROVEMENT`, 요청 제거 계약은 `PASS`였습니다.
최종 공개 수치와 주장 범위는 [`PortfolioPerformanceV2/diet-reentry.json`][diet-result-v2]에서 확인할 수 있습니다.

## 자료의 역할

- 영상과 정지 화면: 사용자 조작 흐름과 캐시 적용 전후 상태를 설명하는 시연 자료
- 성능 수치: iPhone 13 Pro의 동일한 Profile 실행 파일에서 수집한 variant별 10회 aggregate
- 주장하지 않는 범위: pixel-ready, 주관적 체감 시간, 운영 트래픽 감소

촬영용 화면에는 실제 사용자 데이터 대신 별도의 실사형 합성 식단·프로필 이미지를 사용했습니다. 공개 MP4 두 개에는 오디오 트랙이 없습니다.

공개 파일의 SHA-256과 성능 근거 연결은 [`manifest.json`](manifest.json)에 기록했습니다.

[diet-result-v2]: ../PortfolioPerformanceV2/diet-reentry.json
