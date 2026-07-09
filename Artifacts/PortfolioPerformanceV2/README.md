# Portfolio Performance Evidence V2

동일한 Profile 실행 파일에서 다섯 실제 화면의 캐시 적용 전후를 비교한 최종 공개 집계입니다.
다섯 시나리오 모두 반복 API·이미지 요청이 사라졌고, terminal-state p50이 개선됐습니다.

| 시나리오 | 상태별 유효 표본 | 적용 전 p50 | 적용 후 p50 | 감소율 | 지연 판정 | 요청 계약 |
| --- | ---: | ---: | ---: | ---: | --- | --- |
| Trainer Home 도메인 | 15회 | 687.4ms | 172.5ms | 74.9% | `IMPROVEMENT` | `PASS` |
| Trainer Home 이미지 | 15회 | 1,937.9ms | 183.4ms | 90.5% | `IMPROVEMENT` | `PASS` |
| Trainee Home 이미지 | 15회 | 1,490.0ms | 171.2ms | 88.5% | `IMPROVEMENT` | `PASS` |
| Diet 재진입 | 10회 | 1,092.6ms | 212.6ms | 80.5% | `IMPROVEMENT` | `PASS` |
| MyPage 재진입 | 10회 | 1,133.3ms | 28.2ms | 97.5% | `IMPROVEMENT` | `PASS` |

시간 값은 사용자 동작부터 domain·image terminal 또는 view presented marker까지의 대리 지표입니다.
Not-tested: pixel-ready, 주관적 체감, 운영 트래픽 감소

## 미측정 범위

원본 trace와 서버 로그는 공개하지 않고 두 원본 evidence manifest의 SHA-256 digest만 `manifest.json`에 연결했습니다.
