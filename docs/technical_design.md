# 기술 설계서 — 「그래비티 오브」 프로토타입

> 버전 1.0 · 2026-09-28
> 입력 문서: [`reference/gravity_orb_design.md`](reference/gravity_orb_design.md) (기획서 v0.1), [`reference/gravity_orb_roadmap.md`](reference/gravity_orb_roadmap.md) (구현 로드맵)
> 대상 독자: 구현 에이전트(Codex) 및 리뷰어

이 문서는 기획서와 로드맵을 **구현 가능한 수준의 구조·API·수치·알고리즘**으로 구체화한다.
기획서가 "무엇을", 로드맵이 "어떤 순서로"를 정한다면, 이 문서는 "어떻게"를 정한다.

- 문서 간 충돌 시 우선순위: **기획서 > 이 문서 > 로드맵**. 단, 11장 "설계 해석"은 기획서의 빈칸을 채운 결정이므로 기획서가 갱신되기 전까지 이 문서를 따른다.
- 모든 수치는 가안이며 `GameConfig`로 조정 가능해야 한다.
- **2026-10-25부터 JELLY 단일 앱** (§12-ONE). CLASSIC·BLITZ·SLIME 관련 절은 레거시 기록 — 네 모드 버전은 태그 `legacy-four-modes`

---

## 목차

1. 기술 스택과 프로젝트 설정
2. 좌표계·레이아웃
3. 아키텍처 개요 (씬 트리, 오토로드, 신호 흐름)
4. `GameConfig` 명세
5. 모듈 명세
6. 턴 처리 알고리즘
7. 충돌 반응(합체·소멸) 알고리즘
8. 점수·연쇄
9. 저장 데이터
10. 테스트 전략
11. 설계 해석 (기획서 빈칸을 채운 결정)
12. 마일스톤별 구현 명세
13. 알려진 함정 (Godot 4)

---

## 1. 기술 스택과 프로젝트 설정

| 항목 | 값 |
|---|---|
| 엔진 | **Godot 4.8 일반 빌드** (현재 `4.8.dev3.official`, 로컬 `C:\work\GodotStandard\Godot_v4.8-dev3_win64_console.exe`, 4.8 정식판 출시 시 교체). C#은 쓰지 않는다 — 2026-10-11 .NET 빌드(`4.8.dev3.mono`)에서 일반 빌드로 바꿨다 (Codex가 창을 띄우는 실행에서 .NET 폴더 확인 경고 창이 사용자 화면에 떴다). 네트워크 랭킹 등도 GDScript(`HTTPRequest`·`WebSocketPeer`)로 충분하고, C#이 필요해지면 그때 .NET 빌드로 바꿀 수 있다. 예전 mono 에디터가 남긴 `[dotnet]` 섹션은 그대로 둔다 (일반 빌드는 무시) |
| 언어 | GDScript, **모든 변수·인자·반환값 타입 명시** |
| 렌더러 | `gl_compatibility` (저사양 Android 대응) |
| 물리 | 기본 GodotPhysics2D, **240 tick/s** (13장 "벽 관통" 참조) |
| 외부 애드온 | 사용하지 않음 (테스트 프레임워크 포함) |

### 1.1 `project.godot` 필수 설정

| 키 | 값 |
|---|---|
| `application/run/main_scene` | `res://scenes/Main.tscn` |
| `display/window/size/viewport_width` | `1080` |
| `display/window/size/viewport_height` | `1920` |
| `display/window/size/window_width_override` | `540` |
| `display/window/size/window_height_override` | `960` |
| `display/window/stretch/mode` | `canvas_items` |
| `display/window/stretch/aspect` | `keep` |
| `display/window/handheld/orientation` | `1` (portrait) |
| `rendering/renderer/rendering_method` | `gl_compatibility` |
| `rendering/renderer/rendering_method.mobile` | `gl_compatibility` |
| `physics/common/physics_ticks_per_second` | `240` |
| `physics/2d/solver/contact_max_allowed_penetration` | `0.1` |

> 에디터는 기본값과 같은 항목을 `project.godot`에서 지운다 (`aspect=keep`, `emulate_touch_from_mouse=false`). 파일에 없어도 값이 같으면 준수한 것으로 본다.
| `input_devices/pointing/emulate_touch_from_mouse` | `false` (M2 검증 시 `true`로도 확인) |

### 1.2 입력 액션 (Input Map)

| 액션 | 키 | 도입 |
|---|---|---|
| `gravity_up` | ↑, W | M2 |
| `gravity_down` | ↓, S | M2 |
| `gravity_left` | ←, A | M2 |
| `gravity_right` | →, D | M2 |
| `restart` | R | M7 |
| `debug_toggle` | F1 | M9 |
| `debug_step` | N | M9 |

### 1.3 폴더 구조

로드맵의 권장 구조를 확장한다. 파일명은 PascalCase, `class_name`은 파일명과 동일.

```
res://
├─ project.godot
├─ config/
│   ├─ GameConfig.gd            # class_name GameConfig extends Resource
│   └─ default_config.tres
├─ scenes/
│   ├─ Main.tscn                # 조립 루트
│   ├─ Board.tscn
│   ├─ Orb.tscn
│   ├─ UI.tscn                  # HUD + 게임오버 화면
│   └─ DebugOverlay.tscn        # M9
├─ scripts/
│   ├─ autoload/
│   │   ├─ Config.gd            # 오토로드 "Config"
│   │   └─ InputRouter.gd       # 오토로드 "InputRouter" (로드맵의 scripts/input/ 대신 여기)
│   ├─ core/
│   │   ├─ Main.gd
│   │   ├─ Board.gd
│   │   ├─ Orb.gd
│   │   ├─ OrbVisual.gd
│   │   ├─ OrbTypes.gd          # 색 enum, 방향 유틸 (정적)
│   │   ├─ TurnManager.gd
│   │   ├─ CollisionResolver.gd
│   │   ├─ ReactionRules.gd     # 순수 로직 (정적 함수)
│   │   ├─ Spawner.gd
│   │   ├─ ScoreManager.gd
│   │   └─ SwipeDetector.gd     # 순수 로직 (RefCounted)
│   ├─ fx/
│   │   └─ Effects.gd           # M8
│   ├─ ui/
│   │   ├─ Hud.gd
│   │   └─ GameOverPanel.gd     # M7
│   ├─ platform/
│   │   └─ Haptics.gd           # M10
│   └─ debug/
│       ├─ DebugOverlay.gd      # M9
│       └─ PlayLogger.gd        # M9
├─ tests/
│   ├─ run_tests.gd             # extends SceneTree, 헤드리스 러너
│   ├─ TestCase.gd              # 최소 assert 헬퍼
│   ├─ test_*.gd                # 단위 테스트
│   └─ scenarios/               # 물리 시나리오 테스트 (M5~)
└─ assets/
```

---

## 2. 좌표계·레이아웃

- 모든 좌표·거리 단위는 **기준 해상도(1080×1920) 픽셀**이다. `canvas_items` 스트레치이므로 `InputEvent`의 위치도 이 좌표계로 들어온다.
- 방향은 `Vector2i`로 표현하며 Godot 화면 좌표(y 아래가 +)를 그대로 쓴다. `Vector2i.DOWN == (0, 1)`.
- **스와이프 방향 = 중력 방향**. 아래로 스와이프 → 중력 `(0,1)` → 생성 벽은 반대편인 위쪽 벽.

### 2.1 화면 배치 (월드 좌표 = 뷰포트 좌표, Camera2D 중심 (540, 960))

```
y=0     ┌──────────────────────┐
        │ HUD 상단 (0~480)      │  점수 / 최고점수 / 다음 구체
y=480   ├──┬────────────────┬──┤
        │  │  보드 960×960   │  │  Board.position = (540, 960)
        │  │  (x 60~1020)    │  │  보드 로컬 좌표: 중심 원점, -480~+480
y=1440  ├──┴────────────────┴──┤
        │ HUD 하단 (1440~1920)  │  중력 방향 화살표
y=1920  └──────────────────────┘
```

- `Board` 노드는 **보드 중심이 로컬 원점**이다. `half := board_size / 2`.
- 벽은 보드 경계 밖에 두께 `wall_thickness`로 배치한다 (안쪽 면이 정확히 `±half`).
- HUD는 `CanvasLayer`에 두어 카메라 기울기 연출(M8)의 영향을 받지 않게 한다.

---

## 3. 아키텍처 개요

### 3.1 오토로드

| 이름 | 스크립트 | 역할 |
|---|---|---|
| `Config` | `scripts/autoload/Config.gd` | 런타임 `GameConfig` 인스턴스 보관 (`Config.data`). 씬 재시작에도 유지 |
| `InputRouter` | `scripts/autoload/InputRouter.gd` | 모든 사용자 입력의 유일한 진입점 (M2) |

- `Config.data`는 `default_config.tres`를 `duplicate(true)`한 복사본이다. 디버그 패널에서 바꾼 값은 디스크에 쓰지 않는다.
- 그 외 전역 상태는 두지 않는다. RNG도 오토로드가 아니라 `Spawner`가 소유한다.

### 3.2 `Main.tscn` 노드 트리

```
Main (Node2D) ── Main.gd                       # 조립 루트: 신호 연결, 재시작
├─ Camera2D                                    # position (540,960), 기울기 연출용 (M8)
├─ Board (Board.tscn) ── Board.gd
│   ├─ Walls (Node2D)
│   │   └─ WallTop / WallBottom / WallLeft / WallRight (StaticBody2D + RectangleShape2D)
│   ├─ Frame (Node2D)                          # 보드 테두리·중력 강조·경고 점멸 그리기
│   └─ Orbs (Node2D)                           # 모든 Orb의 부모
├─ TurnManager (Node)          (M3)
├─ CollisionResolver (Node)    (M5)
├─ Spawner (Node)              (M4)
├─ ScoreManager (Node)         (M7)
├─ Effects (Node2D)            (M8)
├─ UI (UI.tscn, CanvasLayer)
└─ DebugOverlay (CanvasLayer)  (M9, 디버그 빌드에서만 인스턴스)
```

- 형제 노드 참조는 씬 고유 이름(`%TurnManager` 등)을 쓴다. `get_parent().get_node(...)` 체인 금지.
- 모듈 간 결합은 **신호 우선**. 직접 호출은 "지휘하는 쪽 → 지휘받는 쪽"(`TurnManager → Board/Spawner/CollisionResolver`, `CollisionResolver → Board`) 방향만 허용한다.

### 3.3 신호 흐름

```
InputRouter.swipe(dir) ───────────────▶ TurnManager.on_swipe(dir)
Board.orb_contact(a, b) ──────────────▶ CollisionResolver.report_contact(a, b)
CollisionResolver.reaction_applied(r) ─▶ ScoreManager / Effects / TurnManager(연쇄·안정 카운터)
TurnManager.state_changed(s) ─────────▶ UI / DebugOverlay   (입력 잠금은 TurnManager가 직접 호출)
TurnManager.gravity_changed(dir) ─────▶ UI / Effects        (Board.set_gravity는 직접 호출)
TurnManager.warning_changed(walls) ───▶ Board.Frame / Effects          (보류 — 11.4)
TurnManager.game_over() ──────────────▶ ScoreManager.commit / UI(게임오버 패널) / PlayLogger  (보류 — 11.2)
Spawner.next_changed(color, level) ───▶ UI(다음 구체 미리보기)
ScoreManager.score_changed(...) ──────▶ UI
InputRouter.restart_requested ────────▶ Main.restart()
```

### 3.4 공통 규칙 (로드맵 0장 구체화)

1. **입력 격리**: `Input` 싱글턴과 `InputEvent*` 타입은 `InputRouter.gd`에서만 참조한다. 예외: `Haptics.gd`의 `Input.vibrate_handheld()` (출력이므로 허용). M1의 임시 입력은 M2에서 제거한다.
2. **하드코딩 금지**: 밸런스 수치는 `Config.data.*`에서 읽는다. 레이아웃·연출용 고정값(폰트 크기 등)만 스크립트 상단 `const`로 허용.
3. **물리 콜백에서 트리 변경 금지**: `body_entered` 등에서는 기록만 하고, 생성·삭제는 `TurnManager._physics_process` 처리 단계(7장)에서 한다.
4. **단일 RNG**: `Spawner`가 가진 `RandomNumberGenerator` 하나만 쓴다. 전역 `randi()`, `randf()`, `Array.shuffle()`, `pick_random()` 금지.
5. **타입 명시**: `var x := ...` 또는 `var x: T`, 반환 타입(`-> void` 포함) 필수.

---

## 4. `GameConfig` 명세

`config/GameConfig.gd` — `class_name GameConfig extends Resource`. 모든 필드는 `@export`.
필드는 **해당 마일스톤에서 추가**한다. "M" 열이 추가 시점이다.

```gdscript
enum SpawnPositionMode { RANDOM, CENTER }                     # M4
enum AnnihilationRule { A_BOTH, B_SAME_LEVEL, C_REMAINDER }   # M6
```

| M | 필드 | 타입 | 기본값 | 설명 |
|---|---|---|---|---|
| M1 | `board_size` | float | 960.0 | 보드 한 변 (px) |
| M1 | `wall_thickness` | float | 256.0 | 터널링 방지용으로 두껍게 |
| ~~M1~~ | ~~`orb_base_radius`, `orb_radius_growth`~~ | | | **#14에서 제거** → `level_radii` |
| #14 | `level_radii` | PackedFloat32Array | [25, 40, 60, 85, 115, 150, 190] → [25, 40, 60, 85, 100, 120, 140] (기획서 0.6.2. #18은 보류, #22 추가 요구 1 측정으로 2026-10-05 확정, #27 적용) → **[25, 40, 52, 68, 80, 92, 102, 115, 128, 140]** (#128, 2026-11-01 사용자 "L10 까지 늘리는 대신 L10 의 크기를 현재 L7 사이즈로" — 같은 질량이면 예전과 같은 크기, §12-ONE.21) | 레벨별 반지름 (인덱스 0 = L1) |
| #45~#48 | `fx_score_popups_enabled` 등 연출 필드 | | §12-P | M8 연출 2차 (§12-P) |
| #38 | `orb_symbols_enabled` | bool | true → **false** (#66, 2026-10-11 사용자: 구슬 안 문양 삭제) | 색각 문양 표시 (§12-U.2). 기능은 남겨 두고 나중에 설정(접근성)에서 켤 수 있게 |
| #62 | `blast_min_level` / `blitz_blast_min_level` / `blitz_time_bonus_blast` | int / int / float | 6 → **4** / **삭제** (두 모드 `blast_min_level` 하나) / **삭제** (`blitz_time_bonus_blast_by_level`로) | **두 모드 모두 대폭발 L4, 기준은 항상 같다** (기획서 0.10.15, 2026-10-11 사용자 결정, §12-B.10) |
| #62 | `blast_push_radius_by_level` / `blitz_time_bonus_blast_by_level` | PackedFloat32Array | [0, 0, 0, 0.3, 0.55, 1.0, 1.0] → **[0, 0, 0, 0.3, 0.55, 1, 1, 1, 1, 1]** (#128, 10칸) / **[0, 0, 0, 0.5, 1.0, 2.0, 3.0]** | 클수록 큰 대폭발: 밀어내는 반경(`board_size` 비율, 1.0 이상 = 판 전체) / BLITZ 대폭발 시간 (§7.7, §12-B.10) |
| #36 | `blitz_min_spawn_per_swipe` / `blitz_max_spawn_per_swipe` | int | **1 / 8** | BLITZ 스와이프당 생성 = 없어진 만큼 (§12-B.5) |
| #35 | `fx_*`, `sfx_*` | | §12-F 표 | 대폭발 VFX·뽁뽁이 사운드 (§12-F) |
| #34 | `blitz_spawn_color_weights` | PackedFloat32Array | **[1, 1, 1, 1, 1, 1]** | BLITZ 생성 색 확률 (§12-B.4). 턴제 `spawn_color_weights`도 #74부터 같은 6색 (§12-W) |
| #33 | `blitz_spawn_on_swipe` | bool | **true** | BLITZ에서 스와이프마다 생성 (§12-B.3) |
| #31 | `game_mode`, `blitz_*` | | §12-B 표 | 타임어택 모드 스파이크 (§12-B) |
| #29 | `blast_enabled` 외 5개 | | §7.7 표 | 대폭발 BLAST (§7.7) |
| #25 | `color_effects_enabled` 외 5개 | | §7.6 표 | 색별 합체 효과 (§7.6) |
| #23 | `chain_reaction_delay` | float | 0.2 (가안, 플레이 체감으로 조정) | 합체 결과의 반응 잠금 시간 (초, §7.5) |
| #127 | `jelly_merge_duration` | float | (새 필드) **0.3** (#127, 2026-10-31 사용자 "합쳐지는 과정이 눈에 보였으면" — 사용자가 해 보고 조정, §12-ONE.20) | JELLY 합체 과정 길이 (초). 닿는 순간 규칙을 정하고, T 동안 먹히는 쪽 그림이 결과로 끌려가며 작아지고 결과가 커진 뒤 완성 (점수·연출·충격파). 0이면 닿는 순간 결과 (#126까지) |
| #128 | `jelly_level_masses` | PackedFloat32Array | (새 필드) **[1, 2, 3, 5, 7, 11, 17, 27, 42, 64]** (#128 B — L10 = 예전 L7 양, §12-ONE.21) | JELLY 레벨별 질량 (인덱스 0 = L1). 질량 → 레벨은 표 값 ≤ m인 가장 큰 레벨, 배 속 = (m − 질량[L]) ÷ (질량[L+1] − 질량[L]). 길이가 `orb_max_level`과 다르면 2^(L−1) |
| #128 | `jelly_merge_level_gap` | int | (새 필드) **2** (#155 병합 `d44a166`. 2026-11-15 사용자 "지금은 1 레벨 차이만 병합하잖아. 2레벨 차이 병합 시도해보자" → 2026-11-22 "L2 차이 병합은 유지" — 그 앞 "지금 그대로 유지"를 Claude가 GAP1로 읽어 잠시 1로 적었다, §12-ONE.45. #135~#154는 1 (사용자 "1레벨 차이만 합치게" — §12-ONE.26), #128 추가 요구 2 C8부터 #134까지 2) | JELLY 같은 색 흡수·합체 레벨 차 상한. 2 = 같은 레벨·한 단계·두 단계 차이까지. 예전 해시 묶음은 각자 값을 고정한다 (F2 = 2, #155 전 기본을 물려받던 묶음 = 1) |
| #128 | `jelly_tap_blast_radius_factor` / `jelly_tap_blast_score_factor` / `jelly_tap_blast_touch_margin` | float | (새 필드) **0.3 / 0.5 / 16** (#128, 2026-11-01 사용자 "L10 이 되면 해당 젤리를 터치해서 소폭발" — 값은 Claude, §12-ONE.21. 점수 배율 1.0 → **0.5**는 #130 — 측정을 본 뒤 사용자 "ST ×15 그대로", §12-ONE.23) | 터치 소폭발 (#129부터 `jelly_tap_blast_min_level` 이상): 밀어내는 반경 (`board_size` 비율) / 점수 = `score_for_level(터진 레벨)` × 값 / 터치 판정 여백 (판 좌표 px, 반지름 + 값) |
| #129 | `jelly_tap_blast_min_level` | int | (새 필드) 8 (#129, 2026-11-01 사용자 "L8~L10 싱글 폭발 가능. 소폭발." — 측정을 본 뒤 "그대로 병합", §12-ONE.22) → 9 (#155 추가 요구 9, 병합 `d44a166`. 2026-11-22 사용자 "A로 하고 터치도 L9로 바꿔줘" — §12-ONE.45) → **5** (#161, 병합 `b97b639`. 2026-11-25 사용자 "L9 와 L10 차이가 적어서 문제인것 같아 소폭발 조건을 대폭 낮춰야 할 것 같아" → "L5로 바로" — 측정 없음, §12-ONE.49) | 터치 소폭발 최저 레벨. 입력 대기 중 이 레벨 이상 젤리를 터치로 터뜨린다 (색 상관없음. 숫자가 남은 시한 젤리는 레벨 상관없이 안 됨 — #161, 판정은 `CollisionResolver.is_jelly_tap_blast_candidate()` 한 곳). 반응의 레벨·점수·연출 레벨은 터진 레벨. 0이면 끈다. 10 = #128 (L10만) |
| #129 | `jelly_blast_requires_same_level` | bool | (새 필드) **false** (#129, 사용자 "L8~L10 서로 다른 색깔과 충돌시 대폭발" — "레벨 상관없이", §12-ONE.22) | false: 다른 색 둘 다 `jelly_blast_min_level` 이상이면 레벨이 달라도 대폭발 (범위·연출은 큰 레벨, 점수 `(sA + sB) × blast_score_factor`). true: 같은 레벨만 (#128까지). 같은 색은 흡수가 먼저 |
| #129 | `orb_friction_by_level` | PackedFloat32Array | (새 필드) **[0.3, 0.3, 0.3, 0.4, 0.4, 0.4, 0.4, 0.5, 0.5, 0.5]** (#129, 사용자 "L1~L3 는 마찰 0.3 L4~L7은 0.4, L8~L10 은 0.5", §12-ONE.22) | JELLY 레벨별 젤리 마찰 (인덱스 0 = L1). 길이가 `orb_max_level`과 다르면 `orb_friction` 하나. 두 젤리 사이는 엔진 규칙대로 작은 값 (L8~L10끼리만 0.5), 벽과는 `wall_friction` 0.3 |
| #133 | `jelly_tap_clean_max_level` / `jelly_tap_clean_score_factor` / `jelly_tap_clean_visual_time` | int / float / float | (새 필드) 2 / **1.0 / 0.25** (#133, 2026-11-05 사용자 표를 본 뒤 "L2 + 초록 3개 이상" — 1차 3에서 2로. 나머지 값은 Claude, §12-ONE.25) → 청소 상한 **1** (#140, 2026-11-08 사용자 "l1만 청소하는게 좋을 것 같고" — §12-ONE.31) | 터치 소폭발 청소 (어느 젤리인지는 `jelly_tap_clean_zone_rule`): 청소 레벨 상한 (0이면 청소 없음) / 청소 점수 = `score_for_level(청소 레벨)` × 값 / 청소 그림 시간 (초) |
| #133 | `jelly_tap_grow_min_clean` | int | (새 필드) **3** (#133 추가 요구 1, 사용자 "L2 + 초록 3개 이상", §12-ONE.25) | 초록 L8·L9가 터치 후보가 되는 최소 청소 대상 수. 1 = 1차와 같음. L10은 늘 후보 |
| #133 | `jelly_tap_effect_modes` | PackedInt32Array | (새 필드) [2, 3, 4, 5, 6, 7] = BOMB·QUAKE·GROW·BONUS·MAGNET·REST (#133, 사용자 "1번을 하되 색깔마다 효과가 다르게" → "해보자", §12-ONE.25) → **[2, 3, 7, 6, 1, 1]** = BOMB·QUAKE·REST·MAGNET·NONE·NONE (#139, 2026-11-07 사용자 "4개의 색깔 터짐 효과 다시 정리" → "폭탄·지진·휴식·자석" — §12-ONE.30) | 색 번호 순서의 소폭발 효과 (`GameConfig.JellyTapEffect`). 비었거나 범위 밖이면 PUSH (#131 밀기). GROW·BONUS 코드는 남아 있다 (#139부터 기본 배정에 없음). HUD 안내 한 줄은 이 배정을 읽어 만든다 (#139) |
| #133 | `jelly_tap_quake_speed` / `jelly_tap_bonus_points_per_orb` / `jelly_tap_magnet_time` | float / int / float | (새 필드) **900 / 100 / 0.5** (#133 — 값은 Claude 가늠, 플레이로 확인, §12-ONE.25) | 파랑 지진 속도 변화 (px/s) / 노랑 청소 젤리당 보너스 / 보라 자석 시간 (초) |
| #130 | `blast_score_factor` | float | 5.0 → **15.0** (#130, 2026-11-01 사용자 "L8,9,10 대폭발 점수를 소폭발 보다 확실히 커질 수 있게 해줘" — 측정을 본 뒤 "ST ×15 그대로", §12-ONE.23) | 대폭발 기본 점수 = `(score_for_level(La) + score_for_level(Lb)) × 값` (§7.7). JELLY L8+L8 1,620 · L8+L10 2,730 · L10+L10 3,840. 공유 값이라 레거시 CLASSIC 대폭발·BLITZ 피날레도 같이 바뀐다 |
| #130 | `jelly_tap_blast_uses_turn` | bool | (새 필드) **true** (#130, 사용자 "잠깐 그럼 소폭발의 대가는 뭐가 있을까" → "턴 쓰기", 측정을 본 뒤 "ST ×15 그대로", §12-ONE.23) | true: 입력 대기 중 소폭발이 그 턴의 입력 — `on_swipe()`와 같은 `TurnManager._start_turn()`에서 `turn_index` +1, 콤보 0, 지금 중력 방향 입구로 NEXT 묶음, **중력은 그대로**, 정착 뒤 게임 오버·FINAL MOVE 판정. FINAL MOVE 대기 중이면 그 FINAL MOVE를 쓴다 (새 젤리 없음). false: 턴 안 씀 (#129) |
| #136 | `blast_speed` / `blast_far_factor` | float | 900 / 0.4 (#29) → **1350 / 0.5** (#136, 2026-11-07 사용자 "소폭발과 대폭발 모두 확실하게 주변 젤리들을 밀어냈으면" — 값은 Claude, §12-ONE.27) | 대폭발·소폭발 밀기: 터진 자리의 속도 변화 (px/s, 질량 무관) / 범위 끝에서의 비율 (§7.7). 공유 값이라 레거시 CLASSIC 대폭발도 같이 바뀐다 |
| #136 | `jelly_tap_common_push` / `blast_gravity_pause_time` | bool / float | (새 필드) **true / 0.2** (#136, 같은 사용자 요청 — §12-ONE.27) | true: 모든 색 소폭발이 반경 `jelly_tap_blast_radius_factor` 안을 민다 (터치한 젤리 제외, PUSH·BOMB는 한 번). false = #133 (분홍만) / 대폭발·소폭발 밀기로 속도 변화를 받은 젤리의 무중력 시간 (초). 끝나면 그때 중력, 보라 자석은 이 시간 뒤 시작. 0이면 끈다 |
| #137 | `jelly_tap_lift_speed` | float | (새 필드) 900 (#137, 2026-11-07 사용자 "소폭발도 위로 터지게" — 값은 Claude, §12-ONE.28) → **0** (#138, 2026-11-07 사용자 "위로 터지는게 아니라 사방으로 크게" — §12-ONE.29) | 0보다 크면 소폭발 밀기에서 바깥 방향의 중력 쪽 성분을 빼고, 중력 반대쪽으로 이 속도 × `lerp(1, blast_far_factor, 거리 ÷ R)`을 더한다 (px/s, 그 순간 판 중력 기준). 대폭발은 그대로. 0 = #136 |
| #137 | `jelly_merge_wide_gap_min_level` | int | (새 필드) **0** = 끔 (#137 — 측정 H6 = 6, 사용자는 S4-G1을 골랐다) | 0보다 크면 같은 색 레벨 차가 `jelly_merge_level_gap + 1`이고 큰 쪽이 이 레벨 이상일 때도 합쳐진다 (`ReactionRules.can_react()`·`_classify_jelly()`, 턴 대기 판정 범위도 따른다). 측정용 |
| #138 | `jelly_tap_push_radius_factor` / `jelly_tap_push_speed` | float / float | (새 필드) **0.5 / 1800** (#138, 2026-11-07 사용자 "위로 터지는게 아니라 사방으로 크게" — 값은 Claude, §12-ONE.29) | 소폭발 밀기만의 반경 (판 한 변 비율, 감쇠 R도 이 값) / 가운데 속도 (px/s, `× lerp(1, blast_far_factor, 거리 ÷ R)`). 0이면 각각 `jelly_tap_blast_radius_factor` / `blast_speed` (= 0.16.5). 분홍 폭탄 청소 반경·소폭발 그림 크기는 `jelly_tap_blast_radius_factor` 0.3, 대폭발은 `blast_speed` 1350 그대로 |
| #140 | `jelly_tap_clean_zone_rule` | bool | (새 필드) **true** (#140, 2026-11-08 사용자 "청소를 항상 하는 것이 아니라, 다른 조건을 만드는게 좋을 것 같아. 색깔별로 다르면 더 좋고" → "효과 따라 자리" — §12-ONE.31) | true: 효과마다 자리 조건에 맞는 젤리만 청소 (레벨 상한·제외 규칙은 그대로) — BOMB 터진 자리에서 `jelly_tap_blast_radius_factor` 안 **모든 색**, QUAKE 지금 중력 쪽 벽에 닿은 같은 색, REST 입구 벽에서 `jelly_tap_rest_clean_band_factor` 안 같은 색, MAGNET 터진 자리에서 `jelly_tap_magnet_clean_radius_factor` 안 같은 색, 나머지 효과는 같은 색 판 전체. 판정은 터치한 순간 자리. 맞는 젤리가 없어도 터치·효과·턴·사라짐은 그대로. 안내 한 줄에 조건이 붙는다. false = 0.16.7 (같은 색 판 전체 + BOMB 덤) |
| #140 | `jelly_tap_quake_floor_margin` / `jelly_tap_rest_clean_band_factor` / `jelly_tap_magnet_clean_radius_factor` | float | (새 필드) **8 / 0.4 / 0.5** (#140 — 값은 Claude, §12-ONE.31) | 자리 조건: 바닥 닿음 여유 (px, `중심 · 중력 + 반지름 ≥ board_size ÷ 2 − 값`) / 입구 벽에서 중심까지 (판 한 변 비율, 384px — #141부터 `jelly_tap_rest_clean_count` 0 이하일 때만) / 터진 자리에서 중심까지 (판 한 변 비율, 480px) |
| #141 | `jelly_tap_rest_clean_count` | int | (새 필드) **2** (#141, 2026-11-08 사용자 "병합 + 초록 조건 다시" → "위쪽 초록 L1 2개" — §12-ONE.32) | `jelly_tap_clean_zone_rule` true이고 값 > 0이면 REST 청소 = 청소 후보 중 같은 색을 입구 벽까지 거리 (`중심 · 중력 + board_size ÷ 2`) 오름차순 (같으면 `stable_spawn_id`)으로 세워 앞에서 값만큼 (판 어디든). 안내는 `<색> L8: 휴식 · 위쪽 <색> L1 <값>개 청소`. 0 이하 = `jelly_tap_rest_clean_band_factor` 띠 규칙 (0.16.8) |
| #143 | `jelly_timed_enabled` / `jelly_timed_first_turn` / `jelly_timed_interval_turns` / `jelly_timed_level` / `jelly_timed_turns` / `jelly_timed_burst_count` / `jelly_timed_bonus_levels` | bool / int × 6 | (새 필드) **true / 20 / 12 / 5 / 4 / 10 / 1** (#143, 2026-11-11 사용자 "전략성과 긴장감이 과제야" → "새로운 시도" → "시한 젤리" — 값은 Claude, §12-ONE.34. #144 (2026-11-12): `level` 3 → **5**, `burst_count` 6 → **10** — §12-ONE.35 미리 정한 규칙 (40~60%에 맞는 이름 없음 → 두 비율 평균이 50%에 가장 가까운 K5-8). #145 (2026-11-13): `turns` 8 → **4** — §12-ONE.36 미리 정한 규칙 (K5-5·K5-4가 맞음 → 두 비율 평균이 50%에 더 가까운 K5-4)) | 시한 젤리: 차례 `first_turn` + k × `interval`의 묶음 첫 젤리가 레벨 `level`·숫자 `turns`로 놓인다 (새 난수 없음, 미리보기에도 숫자). 턴이 끝날 때마다 숫자 −1 (입구 대기 중 제외). 0 전에 합치면 결과 레벨 + `bonus_levels`, 0이 되면 그 자리에 같은 색 L1 `burst_count`개 (원본 원 안에 뭉쳐 — #144, 유령으로 시작, 점수 없음 — **#147부터는 `jelly_timed_stone_enabled`가 true면 굳은 젤리**, 아래 #147 행). false = 0.16.10 그대로 |
| #147 | `jelly_timed_stone_enabled` / `jelly_timed_stone_turns` | bool / int | (새 필드) **true / 18** (#147, 2026-11-14 사용자 "병합 보류·벌 다시 설계" → "회색 돌로 굳기" — §12-ONE.38 미리 정한 규칙 (S6·S12·S18 모두 맞음 → 남은 턴이 가장 긴 S18)) | 시한 젤리가 0이 되면 그 자리에서 **굳은 젤리** (몸통 회색 sRGB (0.55, 0.57, 0.60), 판 위 숫자 = 남은 턴): 어떤 반응 (합체·대폭발·터치 청소·색 청소·터치 소폭발)에도 안 들어가고 물리·입구 점유는 보통 젤리. 굳은 턴 끝에는 그대로, 그 뒤 턴 끝마다 −1, 0이면 점수 없이 사라짐 (터치 청소 그림) → 정착 한 번 더. 처음 굳을 때 안내 한 줄 `굳은 젤리: <N>턴 동안 합칠 수 없음`. false = #145 (원본 색 L1 `burst_count`개) |
| #149 | `jelly_merge_extension_max` | float | (새 필드) **1.5** (#149, 2026-11-14 사용자 "턴 타임 아웃 때문에 공이 안합쳐지는 경우가 있는데, 타임 아웃 추가 시간 줘서 그 턴 안에 합쳐지게 해줘" — 값은 Claude, §12-ONE.40. 봇 측정 없이 병합) | JELLY만: `max_settle_time`에 닿아도 새 합체를 받는 합체 연장 (초). 진행 중 합체 0이고 닿은 합체 가능 쌍 0이면 바로 턴 끝 — 닿은 쌍이 없으면 지금처럼 1.5초. 연장이 이만큼 지나면 새 합체를 막고 진행 중 합체 완성 뒤 턴 끝 (턴 최대 3.0초). 연장 중 합체는 그 턴 콤보·점수. 진행 표시는 1 그대로. 0 = #148까지 그대로 |
| #150 | `jelly_timed_turns_min` / `jelly_timed_turns_max` / `jelly_timed_fail_mode` / `jelly_timed_scatter_count` | int × 4 | (새 필드) **5 / 10 / 2 / 5** (#150, 2026-11-14 사용자 "시한 젤리 들어올 때 숫자 5 ~ 10 사이"·1안·2안 → Claude 질문 답 "매번 5~10 무작위"·"둘 다 만들어 비교" (기본 2안)·"회색 L1 5개"·"폭발이 미는 범위 안", §12-ONE.41. 측정 없음 — 주말 가벼운 모드) | 시한 젤리 처음 숫자 = `Spawner._timed_rng` (판 시드 ^ `TIMED_SEED_SALT`)에서 min~max 고르게 (min ≤ 0이면 `jelly_timed_turns` 고정). 실패 방식: 0 = #147 (위 행), 1 = 시한 젤리 사라짐 + 회색 L1 `scatter_count`개를 5 × 5 격자 후보 중 가장 먼 자리부터 (유령 시작), **2 = 그 자리에서 영구 회색 돌**. 1·2의 회색 돌: 반응 없음, 시간으로 안 풀림, 폭발이 미는 범위 (대폭발 `apply_blast()`, 터치 소폭발 미는 범위·파랑 지진은 판 전체, 잭팟 `apply_shockwave()`) 안이면 폭발 한 번에 한 단계, L2 이하에서 맞으면 점수 없이 사라짐 |
| #153 | `sfx_pitch_jitter` | float | 0.03 (#35, §12-F) → **0.0** (#153, 2026-11-14 사용자 "합칠 때 나오는 사운드는 합치는 크기에 따라서 소리가 달라지게 해줘" → "C 커질수록 높은 음" → 흔들림 on·off를 들어 보고 "끄기" — §12-ONE.43) | 합체 소리 음 높이 흔들림 (± 비율, `stable_spawn_id` 해시로 정함). #153부터 합체 소리가 레벨마다 정해진 음이라 0.03이면 음이 최대 반음 절반 어긋난다. 0이면 연쇄 상승만. 코드는 남아 있어 값을 넣으면 되살아난다 |
| #154 | `jelly_timed_early_turn_limit` / `jelly_timed_early_turns_min` / `jelly_timed_early_turns_max` | int × 3 | (새 필드) **100 / 10 / 15** (#154, 2026-11-14 사용자 "시한젤리는 5는 좀 난이도가 높은 것 같아 처음 100 턴 미만 구간에서는 10~15 로 하고, 그 이상이 되면 5~10으로 하자" — §12-ONE.44) | 시한 젤리가 판에 들어오는 턴이 limit **미만**이면 처음 숫자를 early min~max에서 고르게 (`_timed_rng` 한 번), limit 이상이면 `jelly_timed_turns_min`~`max` (5~10). limit ≤ 0 또는 early min ≤ 0이면 끔 (#150 그대로). `jelly_timed_turns_min` ≤ 0이면 셋 다 무시하고 `jelly_timed_turns` 고정. 기본 차례로는 20~92턴 (7개)이 10~15, 104턴부터 5~10 |
| #155 | `jelly_timed_merge_level_gap` | int | (새 필드, #155 병합 `d44a166`) **−1** = 보통 젤리 상한을 따름 (#155 추가 요구 2, 2026-11-15 사용자 "일반 젤리와 시한 젤리 모두 합치는 것은 2 레벨 차이까지. 어렵게 하는 방법은 더 생각해보자" — §12-ONE.45. 처음 명세는 1 (사용자 "시한 젤리는 그대로 1레벨 차이만 병합")) | 0 이상이면 같은 색 쌍 중 하나가 숫자가 남은 시한 젤리 (`is_timed`, 돌 아님)일 때 레벨 차 상한을 `jelly_merge_level_gap` 대신 이 값으로 (H 규칙 넓히기 없음). 음수면 `jelly_merge_level_gap`을 따른다 (H 넓히기는 시한 쌍에 쓰지 않는 것은 같다). 다른 색 쌍·돌은 그대로 |
| #155 | `jelly_blast_pair_top_min_level` | int | (새 필드) 0 = 끔 (#155 추가 요구 8-2) → **10** (#155 추가 요구 9, 병합 `d44a166`. 2026-11-23 사용자 "아니 잠깐만 l9와 l9가 만나면 일반 폭발이지, 둘 중 하나는 l10 이어야지" → Claude 질문 → "닿아도 안 터짐" — §12-ONE.45) | JELLY 다른 색 대폭발 짝의 높은 쪽 최소 레벨. 둘 다 `jelly_blast_min_level` 이상이고 높은 쪽이 이 값 이상일 때만 대폭발 — 9·10이면 L9+L10·L10+L10만 터지고 L9+L9는 닿아도 아무 일 없다. 0이면 끈다 (`jelly_blast_min_level`만 본다). 판정은 `GameConfig.jelly_blast_enabled_for_pair()` 한 곳. 얼굴·판 위 깜빡임·NEXT 예고는 이 값을 보지 않는다 |
| #161 | `jelly_tap_split_level` / `jelly_tap_split_count` | int / int | (새 필드, #161 병합 `b97b639`) **3 / 2** (2026-11-25 사용자 "l5 그대로 하되 효과는 아예 사라지는게 아니라 작은 l3로 나뉘는 걸로 하는건 어때?" → "항상 2개"·"서로 다른 색" — §12-ONE.49) | 터치한 젤리가 사라질 때 그 자리에 놓는 조각의 레벨 / 수 (터치한 레벨과 상관없이 같다). 색 = 첫째는 터치한 색, 둘째부터 `spawn_color_weights` > 0인 색을 터치한 색 다음 번호부터 차례로 (난수 없음). 지금 중력에 수직으로 중심 대칭, 판 안으로 자름, 유령·속도 0으로 시작, 밀기·흔들기 뒤에 놓는다. 조각은 점수·생성 통계에 들지 않는다. 둘 중 하나라도 0이면 끈다 (= 0.16.37, 사라지기만) |
| #21 | `combo_multiplier_base` | float | 2.0 | 콤보 배수 밑 (§8.2) |
| #62 | `combo_multiplier_max` | float | **128.0** | 턴제 콤보 배수 상한 — `min(base^(combo − 1), max)`, 콤보 8부터 ×128 고정 (§8.2, 2026-10-11 사용자). BLITZ 체인 배수(최대 ×5)와 무관 |
| #21 | `danger_start` / `danger_doubling` | float | 0.30 / 0.20 | 위험 배수 시작 점유율 / 2배가 되는 점유율 간격 (§8.2) |
| #21 | `gravity_level_scale` | float | 0.1 (#21: L7 낙하 0.65초 vs L1 1.04초) → 0.25 (#60, 기획서 0.10.13: 레벨 하나마다 +25%, L7 = L1 × 2.5) → 0.05 (#115, 2026-10-29 사용자 "차이 줄이기": L7 = L1 × 1.3 — §12-ONE.8) → **0.0333** (#128: 레벨 10단계에서 L10 = L1 × 1.3 그대로 — §12-ONE.21) | 레벨별 중력 배율 = 1 + 값 × (레벨 − 1). 큰 구체가 더 빨리 떨어진다 (기획서 0.8) |
| #118 | `gravity_turn_diagonal_time` | float | **0.15** (#118, 2026-10-30 사용자 "8방향으로 늘려서 좌에서 하로 갈 때와 우에서 하로 갈 때가 다른 중력 변화 과정을" — §12-ONE.11) | 90° 꺾을 때 처음 이 시간 (초, 물리 프레임으로 셈) 동안 두 방향 사이 대각선으로 당긴다. 같은·반대 방향은 곧장. 0이면 끈다. JELLY (`Board3D`)만 |
| #120 | `jelly_blast_min_level` | int | 0 (#98) → 5 (#96, J5 — §12-JE.5) → 7 (#120 1차, 2026-10-31 사용자 "폭발이 L7 이었으면 L7과 L7이 만났을 때만 폭발" — 대폭발 0번이라 병합 안 함) → 6 (#120 추가 요구 1, 사용자 "L6부터로 다시 재기" → 5·6·7을 본 뒤 "L6부터로 병합" — §12-ONE.13) → 10 (#128 1차, 레벨 10단계, 사용자 "다른 색의 경우 L7(= 새 L10)의 경우만" — 대폭발 0번이라 병합 안 함) → 8 (#128 추가 요구 2, 사용자가 C10·C9·C8을 본 뒤 "C8" — §12-ONE.21) → **9** (#155 추가 요구 9, 병합 `d44a166` — 짝 조건 `jelly_blast_pair_top_min_level` 10과 함께. 2026-11-23 사용자 "둘 중 하나는 l10 이어야지" — §12-ONE.45) | JELLY 대폭발 기준 레벨: 다른 색 둘 다 이 레벨 이상이면 닿을 때 대폭발 (#129부터 레벨이 달라도 — `jelly_blast_requires_same_level` false. true면 같은 레벨만). 같은 레벨만일 때 10이면 다른 색 L10+L10만. 얼굴도 이 레벨부터 바뀐다 — #155부터 이 레벨 이상·꼭대기 아래는 반짝 얼굴, 꼭대기 L10은 `><` 얼굴 (#155 추가 요구 10에서 맞바꿈. 그 전에는 `><` 얼굴·꼭대기 MAX 얼굴). 0이면 끈다 |
| #14 | `mass_exponent` | float | **1.0** (#14 측정: 지수 2는 L1 관통 14.8px, 1은 8.2px) | 질량 = base × (r / r_L1)^지수. **#21에서 2로 확정** (L7이 L1에 밀리는 거리 47 → 12px) |
| M1 | `orb_max_level` | int | 7 → **10** (#128, 2026-11-01 — §12-ONE.21) | 꼭대기 레벨. 그림·연출의 꼭대기 (꼭대기 얼굴 — #155부터 `><`, 그 전에는 MAX 얼굴·맥동·미리보기 텍스처)·결과 화면 `L10 MAX`가 이 값을 따른다 |
| M1 | `orb_base_mass` | float | 1.0 | L1 질량 |
| M1 | `gravity_strength` | float | 2400.0 → 1800.0 (#17: 고밀도 40%+ 사전 복구 910 → 13, 발산 0, 2D 시절) → 3600.0 (#58, 두 모드 모두 2배) → 1800.0 (#60, 2026-10-10 사용자: 되돌리고 대신 레벨 차이를 크게 — §12-B.8) → **3600.0** (#115, 2026-10-29 사용자 "너무 느려요" — §12-ONE.8) | **L1** 중력 가속도 (px/s²). 레벨 L은 × (1 + `gravity_level_scale` × (L − 1)) |
| M1 | `orb_friction` | float | 0.3 → 0.6 (#115, "구르지 않고 착 붙기" — §12-ONE.8) → **0.3** (#116, 2026-10-30 사용자 "마찰 낮추기" — §12-ONE.9) | #115~#116은 젤리 몸 회전 잠금 (`axis_lock_angular_z`). #117에서 잠금을 풀고, 대신 `orb_angular_damp`로 구르는 것을 금방 멈춘다. JELLY는 #129부터 `orb_friction_by_level` (길이가 `orb_max_level`과 같을 때)이 이 값 대신 쓰인다 |
| M1 | `orb_bounce` | float | 0.15 → **0.06** (#115, "살짝만 통" — §12-ONE.8) | Godot은 두 물체의 튕김을 더한다. 젤리끼리 0.12 |
| M1 | `wall_friction` | float | 0.3 → 0.6 (#115) → **0.3** (#116) | 두 물체 사이 마찰은 작은 값 (Godot `rough` 끔)이라 젤리-벽은 #129 레벨별 마찰 (0.3~0.5)에서도 0.3 |
| M1 | `wall_bounce` | float | 0.1 → **0.06** (#115) | 젤리-벽 0.12 |
| M1 | `orb_linear_damp` | float | 0.1 | |
| M1 | `orb_angular_damp` | float | 1.0 → **15.0** (#117, 2026-10-30 사용자 "다시 구르게, 금방 멈추게" — §12-ONE.10) | 구르는 공의 속도는 1초에 약 (2/7) × (값 + Godot 기본 0.1)의 비율로 준다 |
| M1 | `color_display` | PackedColorArray | 빨 `#E5484D`, 파 `#3E7BFA`, 초 `#30A46C`, **노 `#F5C542`** (#15) → **행성색** (#75, §12-W: 화성·지구·천왕성·금성·해왕성·수성) | 인덱스 = `OrbTypes.OrbColor` |
| M1 | `debug_test_orb_count` | int | 5 | M1 전용. M4에서 삭제 |
| M2 | `swipe_min_distance` | float | 80.0 | 스와이프 최소 이동 거리 (기준 해상도 px) |
| M2 | `swipe_dominance_ratio` | float | 1.5 | 주 방향 성분 ≥ 보조 성분 × 이 값 |
| M3 | `stable_linear_speed` | float | 12.0 → #8에서 30.0 | 안정 판정 선속도 임계값 (px/s) |
| M3 | `stable_angular_speed` | float | 1.0 → #8에서 3.0 | 안정 판정 각속도 임계값 (rad/s) |
| M3 | `stable_duration` | float | 0.33 | 임계값 이하가 연속 유지되어야 하는 시간 (초, 스케일된 시간). 물리 틱 수와 무관하게 초 단위로 정한다 |
| M3 | `max_settle_time` | float | 3.0 → **1.5** (기획서 0.3) | 턴 최대 길이 (초, 스케일된 시간). 도달하면 움직임이 남아도 턴 종료 — 정상 동작 |
| M3 | `allow_same_direction_swipe` | bool | true → **false** (#124, 2026-10-31 사용자 "이전에 입력한 방향을 그대로 유지는 못하게" — §12-ONE.17) | 11.1 참조. false면 지금 중력 방향으로 밀면 무시 (첫 턴은 아래가 막힘) |
| M4 | `spawn_level_weights` | PackedFloat32Array | [0.9, 0.1] | 인덱스 0 = 레벨1 |
| #126 | `spawn_level_costs` | PackedInt32Array | (새 필드) **[1, 2]** (#126, 2026-10-31 사용자 "L1 공이면 1개로 취급, L2 공이면 2개나 3개로 취급" — [1, 3]과 함께 잰 뒤 사용자가 2개분을 골랐다, §12-ONE.19) | 레벨별로 턴 수량을 몇 개분 쓰는지 (인덱스 0 = 레벨1, 없거나 1 미만이면 1). 턴 수량 (`spawn_count_for_turn()`)을 L1 환산 예산으로 써서 남은 예산 안에 드는 레벨만 뽑는다. [1, 1]이면 수량 = 젤리 개수 (#125까지) |
| #91 | `turn_start_colors` / `turn_color_unlock_turns` | int / Array[int] | 6 / [] (#91) → 4 / [30, 60] (#92, §12-R.1 — 적용 `3ea4f0b`) → **4 / []** (#139, 2026-11-07 사용자 "색상 종류 지금 6가지 인거 4가지로 줄이자" — §12-ONE.30) | 턴제 시작 색 수와 색이 하나씩 열리는 턴. 색 순서는 색 번호 순 (화성·지구·천왕성·금성 → 해왕성 → 수성, JELLY는 분홍·파랑·초록·노랑 → 보라 → 주황). 해금 턴 묶음 첫 구슬은 새 색. 빈 배열이면 판 내내 시작 색 수 (#139부터 JELLY·CLASSIC 모두 4색) |
| M4 | `spawn_color_weights` | PackedFloat32Array | [1, 1, 1] → [1, 1, 1, 1] (#15) → **[1, 1, 1, 1, 1, 1]** (#74, 두 모드 같은 6색 §12-W.1) | 인덱스 = 색. 가중치 0인 색은 생성되지 않는다 |
| #15 | `spawn_count_per_turn` | int | 2 (기획서 0.6) → **1 (#26, 기획서 0.9.4: 상극 폐지 후 게임 길이 258 → 136턴)** | 턴당 생성 구체 수 |
| #26 | `preview_turns` | int | **2** | 미리보기로 보여 줄 앞으로의 턴 수 (§11.10) |
| #15 | `spawn_count_ramp_turns` / `spawn_count_max` | int | 0 → 100 (#55) → 50 (#56, 기획서 0.10.10) → 20 (#62, 판 길이 약 250턴 목표 — p50 240턴, §12-B.10) → 40 (#74, 6색에서 p50 266턴, §12-W.1) → 50 (#92, 단계별 난도 C2 §12-R.1 — 적용 `3ea4f0b`) → 5 (#119, 2026-10-30 사용자 "첫번째 1개씩 5턴 그 다음부터 매 5턴 마다 공 한개씩 추가" — §12-ONE.12) → **10** (#123, 2026-10-31 사용자 "5턴이 아니라 10턴 단위로" — §12-ONE.16) / 3 → 0 = 상한 없음 (#56) → 5 (#126, 2026-10-31 사용자 "공 수량 최대값은 5개를 맥스로" — §12-ONE.19) → 4 (#137, 2026-11-07 사용자 "한 턴에 들어오는 공 수 줄이기" → 3 × 3 표를 본 뒤 S4-G1 — §12-ONE.28) → **6** (#155 추가 요구 9, 병합 `d44a166`. 2026-11-24 사용자 "p6" — 추가 요구 8-3 표를 본 뒤, §12-ONE.45) | 턴제 점진 증가: **10턴마다 +1, 최대 6** (1~10턴 1, 11~20턴 2, …, 41~50턴 5, 51턴부터 6, #155. 수량은 L1 환산 예산 — `spawn_level_costs`. #92~#118은 50턴마다, #119~#122는 5턴마다, #123~#125는 10턴마다·상한 없음, #126~#136은 41턴부터 5, #137~#154는 31턴부터 4). `spawn_count_max ≤ 0`이면 상한 없음. BLITZ는 쓰지 않음 |
| M4 | `spawn_position_mode` | SpawnPositionMode | RANDOM | |
| M4 | `spawn_margin` | float | 4.0 | 생성 벽 안쪽 면과 구체 사이 여백 |
| M4 | `rng_seed` | int | 0 | 0이면 시작 시 무작위 시드를 뽑아 기록 |
| M4 | `initial_orb_count` | int | 2 | #119부터 시작 배치에 쓰지 않는다. 시작 색마다 L1 하나씩 바닥에 놓는다 (§12-ONE.12) |
| M5 | `contact_max_reported` | int | 6 | `Orb.max_contacts_reported` |
| M5+ | `rolling_resistance` | float | **0.0** (#8 결론: 비활성) | 바닥(중력 쪽 벽) 접촉 구체의 중력 수직 속도 감속 = 값 × `gravity_strength`. 힘으로 건다 |
| M5+ | `rest_speed` / `rest_damp` | float | 0 / 0 | 저속 제동 (0이면 비활성) |
| M5+ | `floor_contact_tolerance` | float | 2.0 | 바닥 접촉 기하 판정 여유 (px) |
| M5+ | `grow_duration` / `grow_start_ratio` | float | 0.06 / 0.3 | 새 구체 충돌·표시 반지름을 시작 비율에서 최종까지 선형 성장 (질량은 즉시 최종) |
| M5+ | `ghost_exit_overlap` | float | 4.0 | 유령 상태 해제 조건: 모든 구체와의 겹침 깊이가 이 값 이하 (px) |
| M5+ | `ghost_max_time` | float | 0.6 | 유령 상태 최대 시간 (초). 넘으면 겹쳐 있어도 해제하고 통계로 센다 |
| M5+ | `ghost_alpha` | float | 0.55 | 유령 상태 표시 불투명도 |
| M5+ | `wall_penetration_limit` | float | 16.0 | 사전 벽 복구: 관통이 이 값을 넘으면 25px 안전장치 전에 경계로 복구 (#11, 사용자 승인). 회귀 테스트는 발동 0 요구 (#12) |
| M5+ | `escape_guard_depth` | float | 25.0 | 벽 관통이 이 깊이를 넘으면 경계로 되돌리는 안전장치 (회귀 테스트는 발동 0 요구) |
| M6 | `opposite_pairs` | Array[Vector2i] | [(RED, BLUE)] → **[] (#25, 기획서 0.9.3: 상극 소멸 폐지)**. 0.5의 (GREEN, YELLOW)는 0.6에서 철회 | 상극 쌍 (순서 무관). 비어 있으면 소멸 없음. ANNIHILATE 코드·규칙 A/B/C·점수는 지우지 않고 남긴다 (되살릴 때 값만 넣는다) |
| M6 | `annihilation_rule` | AnnihilationRule | A_BOTH → **B_SAME_LEVEL** (2026-09-30 플레이테스트, 기획서 0.4.1) | |
| M7 | `level_scores` | PackedInt32Array | [2,4,8,16,32,64,128] → **[2, 4, 6, 10, 14, 22, 34, 54, 84, 128]** (#128 — JELLY 질량 × 2, §12-ONE.21) | 인덱스 0 = 레벨1 |
| M7 | `annihilation_score_factor` | float | 0.5 | |
| M7 | `max_merge_bonus_factor` | float | 5.0 → **40.0** (#131, 2026-11-01 — #130 대폭발 ×15 뒤 잭팟이 모든 대폭발보다 작아져 사용자 "다음 차례에 올리기", §12-ONE.24) | 잭팟 (`MAX_CLEAR`) 기본 점수 = `score_for_level(orb_max_level) × 값` — JELLY L10 128 × 40 = 5,120 (L10+L10 대폭발 3,840의 1.33배). 공유 값이라 레거시 CLASSIC·SLIME L7 잭팟도 같이 커진다 |
| ~~M7~~ | ~~`spawn_candidate_count`, `spawn_fallback_to_free_slot`~~ | | | **폐기** (기획서 0.2: 빈자리와 무관하게 생성) |
| 보류 | `warning_distance` | | | 게임오버 조건 재설계 후 결정 (11.4) |
| M8 | `hitstop_duration` | float | 0.06 | 실시간 초 |
| M8 | `hitstop_time_scale` | float | 0.05 | |
| M8 | `tilt_angle_deg` | float | 3.0 | |
| M8 | `tilt_duration` | float | 0.25 | |
| M8 | `merge_pop_scale` | float | 1.2 | |
| M8 | `chain_pitch_step` | float | 0.08 | 연쇄당 `pitch_scale` 증가량 |
| M10 | `vibration_enabled` | bool | true | |
| M10 | `vibration_ms` | int | 20 | |

`GameConfig` 도우미 함수 (해당 필드와 같은 마일스톤에 추가):

```gdscript
func radius_for_level(level: int) -> float:      # #14부터
    return level_radii[level - 1]

func mass_for_level(level: int) -> float:        # #14부터
    return orb_base_mass * pow(radius_for_level(level) / radius_for_level(1), mass_exponent)

func score_for_level(level: int) -> int:        # M7
    return level_scores[level - 1]

func is_opposite(c1: int, c2: int) -> bool:     # M6
    for p: Vector2i in opposite_pairs:
        if (p.x == c1 and p.y == c2) or (p.x == c2 and p.y == c1):
            return true
    return false
```

> GRAVITY SLIME 모드 (§12-G)의 수치는 `GameConfig`가 아니라 `SlimeConfig` (`config/slime_config.tres`)에 둔다 — 값 표는 §12-G.2

---

## 5. 모듈 명세

아래 시그니처는 계약이다. 내부 구현은 자유지만 공개 API·신호 이름을 바꾸려면 이 문서도 함께 수정한다.

### 5.1 `OrbTypes` (정적 유틸)

```gdscript
class_name OrbTypes
enum OrbColor { RED, BLUE, GREEN, YELLOW }   # YELLOW는 #15 (기획서 0.5)
const DIRECTIONS: Array[Vector2i] = [Vector2i.UP, Vector2i.DOWN, Vector2i.LEFT, Vector2i.RIGHT]
static func dir_name(d: Vector2i) -> String          # "UP" 등, 디버그 표시용
static func perpendicular(d: Vector2i) -> Vector2i   # 벽을 따라가는 축
```

색은 정수 인덱스로 다룬다. 색 추가(기획서 9장) 시 enum·`color_display`·`spawn_color_weights`만 늘리면 되도록, 코드에서 색 개수를 3으로 가정하지 않는다.

### 5.2 `Orb` (`Orb.tscn`, RigidBody2D)

```
Orb (RigidBody2D) ── Orb.gd
├─ CollisionShape2D (CircleShape2D — 인스턴스마다 새로 생성)
└─ Visual (Node2D) ── OrbVisual.gd    # 원 + 문양 그리기, 스케일 애니메이션 대상
```

```gdscript
class_name Orb extends RigidBody2D
var color: int
var level: int
var generation: int = 0     # 연쇄 세대 (8장, M5)
var consumed: bool = false  # 반응 처리 예정/완료. true면 이후 모든 반응에서 제외 (M5)

func setup(p_color: int, p_level: int, cfg: GameConfig) -> void
func get_radius() -> float
func set_gravity(dir: Vector2i, strength: float) -> void   # constant_force = Vector2(dir) * strength * mass
```

`setup()`에서 설정할 속성:

| 속성 | 값 |
|---|---|
| `gravity_scale` | 0.0 |
| `can_sleep` | false (안정 판정은 직접 한다) |
| `continuous_cd` | `CCD_MODE_CAST_SHAPE` |
| `contact_monitor` | true (M5부터) |
| `max_contacts_reported` | `cfg.contact_max_reported` (M5부터) |
| `mass` | `cfg.mass_for_level(level)` |
| `physics_material_override` | 새 PhysicsMaterial(friction, bounce) |
| `linear_damp` / `angular_damp` | config 값 |
| `collision_layer` / `collision_mask` | 레이어 2 / 마스크 1+2 |

- 중력은 로드맵의 "매 물리 프레임 힘"과 동등한 **`constant_force`** 로 구현한다. 방향이 바뀔 때와 생성 시에만 갱신한다.
- 크기 변화 연출은 **`Visual` 노드의 scale만** 바꾼다. RigidBody2D·CollisionShape2D는 절대 스케일하지 않는다.

**충돌 레이어**: 1 = 벽, 2 = 구체, 3 = 유령 구체 (기획서 0.4). 유령은 레이어 3 / 마스크 1 — 벽과만 충돌하고, 일반 구체의 마스크(1+2)에도 3이 없어 서로 통과한다.

### 5.3 `Board`

```gdscript
class_name Board extends Node2D
signal orb_contact(a: Orb, b: Orb)   # 구체-구체 접촉 시작 (M5)

func half_size() -> float
func set_gravity(dir: Vector2i) -> void                  # 모든 Orb에 전파, 이후 생성 Orb에도 적용
func spawn_orb(color: int, level: int, pos: Vector2, vel: Vector2 = Vector2.ZERO, generation: int = 0) -> Orb
func remove_orb(orb: Orb) -> void
func get_orbs() -> Array[Orb]                            # consumed가 아닌 Orb만
func clear() -> void
func spawn_line(gravity: Vector2i, radius: float) -> Dictionary  # {origin: Vector2, axis: Vector2, extent: float} (M4)
```

- `Board`는 `_orbs: Array[Orb]` 목록을 직접 관리한다(`get_children()`에 의존하지 않음).
- `spawn_orb`에서 `orb.body_entered`를 연결한다: 상대가 `Orb`이고 `orb.get_instance_id() < other.get_instance_id()`일 때만 `orb_contact(orb, other)` 발신 (양쪽 중복 신호 제거).
- `remove_orb`는 즉시 `consumed = true`, `_orbs`에서 제거, `collision_layer = 0`, `collision_mask = 0`, `freeze = true`로 만든 뒤 `queue_free()`. 같은 프레임에 다른 반응이 이 구체를 다시 잡지 않게 한다.
- `spawn_line`: 중력 `g`일 때 생성 벽은 `-g` 쪽 벽.
  - `origin = -Vector2(g) * (half - radius - spawn_margin)`
  - `axis = Vector2(OrbTypes.perpendicular(g))`
  - `extent = half - radius` (선분은 `origin + axis * s`, `s ∈ [-extent, extent]`)

### 5.4 `SwipeDetector` (순수 로직)

```gdscript
class_name SwipeDetector extends RefCounted
static func classify(delta: Vector2, min_distance: float, dominance_ratio: float) -> Vector2i
    # 조건 미달이면 Vector2i.ZERO
```

판정 규칙 (손을 뗄 때 1회):
1. `delta.length() < min_distance` → 무시
2. `major = max(|x|, |y|)`, `minor = min(|x|, |y|)`; `major < minor * dominance_ratio` → 무시 (대각선)
3. 우세 축의 부호로 방향 결정

### 5.5 `InputRouter` (오토로드)

```gdscript
extends Node
signal swipe(direction: Vector2i)
signal restart_requested                 # M7
signal debug_toggle_requested            # M9
signal debug_step_requested              # M9
signal debug_click(world_pos: Vector2)   # M9, 디버그 모드에서만

func set_locked(locked: bool) -> void    # swipe만 막는다. restart/debug는 막지 않음
func is_locked() -> bool
```

- `_unhandled_input`에서 처리한다 (UI 버튼 클릭이 스와이프로 새지 않게).
- 키보드: `event.is_action_pressed("gravity_*")` (에코 제외) → 즉시 `swipe` 발신.
- 포인터 제스처 상태: `{active, source: MOUSE|TOUCH, start: Vector2, started_locked: bool}`.
  - 누름: 활성 제스처가 없을 때만 시작. `InputEventScreenTouch`(index 0만) 또는 `InputEventMouseButton`(좌클릭).
  - 뗌: **시작한 source와 같은 source의 이벤트일 때만** 종료하고 `SwipeDetector.classify(end - start, ...)` 판정.
  - 이 source 고정 규칙이 "마우스로 터치 에뮬레이션"/"터치로 마우스 에뮬레이션"에서 생기는 이중 이벤트를 제거한다.
- 잠금 중에 시작된 제스처는 잠금이 풀린 뒤 떼어도 무시한다 (`started_locked`).
- 이벤트 좌표는 이미 기준 해상도 좌표다. 추가 변환하지 않는다.
- `_unhandled_input`은 GUI가 소비한 이벤트를 받지 못한다. 기획서 6.1 "보드 밖에서도 스와이프 인식"을 지키려면 **HUD·패널의 Control은 `mouse_filter = MOUSE_FILTER_IGNORE`** 로 두고, 클릭을 받아야 하는 버튼만 `STOP`으로 둔다. UI를 추가하는 마일스톤(M4 미리보기, M7 게임오버, M9 디버그)에서 HUD 영역 드래그가 `swipe`로 들어오는지 확인한다.
- 터치 취소(`InputEventScreenTouch.canceled`)·포커스 상실 시 활성 제스처가 남을 수 있다. M10에서 `canceled` 처리와 `NOTIFICATION_APPLICATION_FOCUS_OUT` 시 제스처 초기화를 추가한다.

### 5.6 `TurnManager`

```gdscript
class_name TurnManager extends Node
enum State { WAITING_INPUT, SIMULATING, SPAWNING, CHECK_GAMEOVER, GAME_OVER }
signal state_changed(state: State)
signal gravity_changed(dir: Vector2i)
signal turn_started(turn_index: int, dir: Vector2i)
signal turn_finished(turn_index: int, max_chain: int)
signal chain_changed(chain: int)                    # M5, 턴 내 최대 연쇄 갱신 시
signal warning_changed(walls: Array[Vector2i])      # 보류 (11.4)
signal game_over                                    # 보류 (11.2)

var state: State
var gravity: Vector2i = Vector2i.DOWN
var turn_index: int = 0
var turn_max_chain: int = 0

func start_game() -> void
func on_swipe(dir: Vector2i) -> void
func on_reaction(reaction: Dictionary) -> void      # M5, 안정 카운터 리셋 + 연쇄 갱신
```

알고리즘은 6장.

### 5.7 `CollisionResolver` (M5)

```gdscript
class_name CollisionResolver extends Node
signal reaction_applied(reaction: Dictionary)
    # {type: ReactionRules.Type, chain: int, levels: Array[int], colors: Array[int],
    #  position: Vector2, result_level: int (없으면 0), result_color: int, result_orb: Orb (없으면 null)}

func report_contact(a: Orb, b: Orb) -> void   # 기록만. 트리 변경 금지
func flush() -> int                            # 기록된 쌍 처리, 적용된 반응 수 반환
func sweep_resting_contacts() -> int           # 안정 직전 안전망 (7.3, M6)
```

### 5.8 `ReactionRules` (순수 로직, M5~M6)

```gdscript
class_name ReactionRules
enum Type { NONE, MERGE, MAX_CLEAR, ANNIHILATE }

static func classify(color_a: int, level_a: int, color_b: int, level_b: int, cfg: GameConfig) -> Dictionary
    # 반환: {type: Type, result_level: int, result_color: int, survivor: int (0=없음, 1=a, 2=b)}
```

| 조건 (위에서부터 먼저 맞는 것) | type | 결과 |
|---|---|---|
| 같은 색, 같은 레벨, 레벨 == max | MAX_CLEAR | 둘 다 제거 |
| 같은 색, 같은 레벨 | MERGE | 레벨+1, 같은 색, 중간 지점 |
| 상극 쌍, 규칙 A | ANNIHILATE | 둘 다 제거 |
| 상극 쌍, 규칙 B, 같은 레벨 | ANNIHILATE | 둘 다 제거 |
| 상극 쌍, 규칙 B, 다른 레벨 | NONE | |
| 상극 쌍, 규칙 C, 같은 레벨 | ANNIHILATE | 둘 다 제거 |
| 상극 쌍, 규칙 C, 다른 레벨 | ANNIHILATE | 큰 쪽 색으로 레벨 `|La − Lb|` 구체 1개가 큰 쪽 위치에 남음 (`survivor` 지정) |
| 그 외 | NONE | |

`classify`는 호출 시점의 `cfg`를 읽으므로 디버그에서 규칙을 바꾸면 다음 충돌부터 즉시 반영된다 (M6 완료 조건).

### 5.9 `Spawner` (M4)

```gdscript
class_name Spawner extends Node
signal next_changed(color: int, level: int)

var seed_used: int
func init_rng(seed: int) -> int          # 0이면 무작위 시드 생성, 실제 시드 반환·보관
func spawn_initial(board: Board, gravity: Vector2i) -> void
func try_spawn(board: Board, gravity: Vector2i) -> Orb   # 항상 생성 (겹침 무관, 기획서 0.2)
func peek_next() -> Dictionary           # {color, level}
```

**RNG 소비 순서 고정** (같은 시드 → 같은 생성 순서 보장):
구체 1개를 뽑을 때마다 항상 `level → color → position(randf)` 순으로 정확히 3회 소비한다. `CENTER` 모드나 대체 위치를 쓸 때도 position 값은 뽑고 버린다.

- 가중치 선택은 `rng.rand_weighted(weights)` 사용.
- "다음 구체"는 항상 1개 미리 뽑혀 있다. 생성 성공 시 다음 것을 새로 뽑고 `next_changed` 발신.
- 생성 실패(게임오버) 시 "다음 구체"는 소비하지 않는다.
- 물리 결과(구체 위치)는 시드로 재현되지 않는다. 보장 범위는 **(레벨, 색, 선호 위치) 시퀀스**까지다.
- 위치 결정은 11.3.

### 5.10 `ScoreManager` (M7)

```gdscript
class_name ScoreManager extends Node
signal score_changed(score: int, best: int)
signal max_chain_changed(max_chain: int)

var score: int
var best_score: int
var max_chain: int
var max_level_reached: int

func reset() -> void
func on_reaction(reaction: Dictionary) -> void
func commit() -> void   # 게임오버 시 최고 점수 저장
static func points_for(reaction: Dictionary, cfg: GameConfig) -> int  # 순수 계산, 테스트 대상
```

---

## 6. 턴 처리 알고리즘

모든 상태 처리는 `TurnManager._physics_process(delta)`에서 한다. 상태 전이는 반드시 `_set_state()` 한 곳을 거치며 여기서 `state_changed`를 발신한다.

```
WAITING_INPUT
  on_swipe(dir):
    if state != WAITING_INPUT: return
    if dir == gravity and not cfg.allow_same_direction_swipe: return   # 잠그지 않고 무시
    turn_index += 1; turn_max_chain = 0
    모든 Orb.generation = 0
    InputRouter.set_locked(true)
    gravity = dir; Board.set_gravity(dir); emit gravity_changed, turn_started
    → SPAWNING

SPAWNING (1 물리 프레임):                  # 기획서 0.2: 스와이프 순간 생성
    Spawner.try_spawn(board, gravity)       # 새 중력의 반대편 벽, 무작위 위치, 겹침 검사 없음
    _begin_settle(); → SIMULATING

모든 상태 공통 (매 물리 프레임, 기획서 0.3):
    CollisionResolver.flush()               # 입력 대기 중에도 반응을 즉시 처리 (남은 움직임이 턴을 넘어 이어짐)

SIMULATING settle 루프 (매 물리 프레임):
    if 이번 프레임 flush 적용 수 > 0: stable_time = 0.0
    settle_elapsed += delta                 # 스케일된 시간
    if _all_below_threshold(): stable_time += delta else: stable_time = 0.0
    if stable_time >= cfg.stable_duration:
        if CollisionResolver.sweep_resting_contacts() > 0: stable_time = 0.0; return
        _on_settled()
    elif settle_elapsed >= cfg.max_settle_time:
        _on_settled()                       # 시간 상한 도달 — 정상 동작, 경고 없음. 횟수는 통계로만 센다

_on_settled():
    → CHECK_GAMEOVER

CHECK_GAMEOVER (1프레임):
    (게임오버·경고 판정 보류 — 11.2·11.4. 조건이 정해지면 여기서 판정)
    emit turn_finished(turn_index, turn_max_chain)
    InputRouter.set_locked(false); → WAITING_INPUT
```

- `_all_below_threshold()`: 모든 Orb에 대해 `linear_velocity.length() <= stable_linear_speed` 그리고 `absf(angular_velocity) <= stable_angular_speed`. Orb가 0개면 true.
- `_begin_settle()`: `stable_time = 0.0`, `settle_elapsed = 0.0`.
- **연쇄의 턴 귀속** (기획서 0.3): 입력 재개 후 일어난 반응은 `generation`이 다음 스와이프까지 유지되므로 직전 턴의 연쇄로 이어서 센다. `turn_max_chain`은 다음 `on_swipe`에서 0으로 초기화되기 전까지 갱신될 수 있다 (`turn_finished`에 실린 값보다 커질 수 있음). 점수(M7)는 반응 시점에 즉시 더하므로 귀속 문제가 없다.
- `start_game()`: 중력 DOWN → 초기 구체 생성 → settle(`SIMULATING` 재사용, `_is_initial_settle = true`면 `_on_settled`에서 생성 단계를 건너뛰고 바로 `WAITING_INPUT`).
- **M3 시점**: `SPAWNING`, `CHECK_GAMEOVER`는 즉시 통과. `flush`/`sweep`/`try_spawn` 호출은 해당 마일스톤에서 추가.
- **변경 이력**: M4(PR #5)는 "안정 후 생성 → SPAWNING settle" 순서로 구현됐다. 기획서 0.2에서 스와이프 순간 생성으로 바뀌어 인박스 #6에서 위 흐름으로 교체한다. SPAWNING은 이제 1프레임 상태다.

---

## 7. 충돌 반응 알고리즘 (M5~M6)

### 7.1 접촉 수집

1. `Board`가 `body_entered`를 받아 id 순서로 정리된 쌍을 `orb_contact(a, b)`로 발신 (5.3).
2. `CollisionResolver.report_contact(a, b)`는 `_pending`에 `[a, b]`를 append만 한다.
3. 실제 처리는 `TurnManager`가 settle 루프에서 호출하는 `flush()`에서 한다. 물리 콜백 밖이므로 `add_child`/`queue_free`가 안전하다. 만약 엔진이 "flushing queries" 에러를 내면 `Board.spawn_orb`의 `add_child`를 `call_deferred`로 바꾸되, `_orbs` 목록에는 즉시 넣는다.

### 7.2 `flush()`

```
applied = 0
for [a, b] in _pending (삽입 순서):
    if not is_instance_valid(a) or not is_instance_valid(b): continue
    if a.consumed or b.consumed: continue
    r = ReactionRules.classify(a.color, a.level, b.color, b.level, Config.data)
    if r.type == NONE: continue
    chain = max(a.generation, b.generation) + 1
    pos_a, pos_b, vel_a, vel_b 저장
    board.remove_orb(a); board.remove_orb(b)
    match r.type:
      MERGE:      result = board.spawn_orb(a.color, r.result_level, clamp_inside((pos_a+pos_b)/2, r_new), (vel_a+vel_b)/2, chain)
      MAX_CLEAR:  (생성 없음)
      ANNIHILATE: if r.survivor != 0:   # 규칙 C 잔존
                      result = board.spawn_orb(r.result_color, r.result_level, 큰 쪽 pos, 큰 쪽 vel, chain)
    emit reaction_applied({...}); applied += 1
_pending.clear()
return applied
```

- `clamp_inside(p, r)`: 각 축을 `[-half + r, half - r]`로 제한한다. 벽 옆에서 합체하면 커진 구체가 벽과 겹쳐 생성되는 것을 막는다 (규칙 C 잔존 구체는 레벨이 줄어 필요 없음).
- "처리 예정" 표시 = `consumed`. `remove_orb`가 즉시 true로 만들어 같은 flush 안의 이후 쌍이 건너뛴다 → 3개 동시 접촉 시 중복 합체 없음.
- 새 구체가 기존 구체와 겹쳐 생성될 수 있다. 물리 엔진이 밀어내며, 겹친 상대와의 `body_entered`가 발생해 연쇄가 이어진다.
- `TurnManager`는 `reaction_applied`를 받아 `turn_max_chain = max(turn_max_chain, chain)`을 갱신하고 `chain_changed`를 발신한다.

### 7.3 안전망 `sweep_resting_contacts()` (M6)

`body_entered`는 "접촉 시작"에만 발생하므로, 규칙이 런타임에 바뀌었거나 접촉 보고가 누락된 경우 반응 대상 쌍이 붙은 채 남을 수 있다. 안정 판정 직전에 모든 Orb의 `get_colliding_bodies()`를 훑어 쌍을 `_pending`에 넣고 `flush()`한 결과를 반환한다.


### 7.4 합체 충격파 (기획서 0.9 — #21 추가 요구 1)
MERGE·MAX_CLEAR 반응 직후 반응 지점 `p`에서 충격파를 낸다.
- 대상: 일반 상태(유령·입구 대기 제외)이고 중심 거리 `d < R`인 구체. `R = shock_radius_factor × r_result` (MAX_CLEAR는 `r_L7` 기준)
- 충격량(속도 아님): `J = shock_impulse × (1 + shock_level_scale × (L_result − 1)) × (1 − d / R)`, 방향 `(q − p).normalized()` (평면). 속도 변화 = `J / mass` → **가벼운 구체가 더 크게 움직인다** (무게감)
- MAX_CLEAR(L7 잭팟)는 `J × shock_jackpot_scale`
- 결과 구체 자신은 제외. 물리 콜백 밖(`flush`)에서 적용
- 새 필드와 확정값 (#21): `shock_impulse` **600** (L1 기준 Δv 600px/s), `shock_radius_factor` 2.5, `shock_level_scale` 0.3 (→ **0.2** #128: 레벨 10단계에서 L10 = × 2.8 그대로 — §12-ONE.21), `shock_jackpot_scale` 3.0
- #21 측정: 충격파는 고밀도 재배열(켄달 불일치 약 6%)·L7 잼(81~87%)을 거의 바꾸지 못했다. 잼 해소가 아니라 **합체 손맛·무게 차이 표현**용으로 채택


### 7.5 순차 연쇄 (기획서 0.9.1 — #23)
- MERGE 결과·규칙 C 잔존 구체는 생성 후 `chain_reaction_delay`(가안 0.2초, 스케일된 시간) 동안 **반응 잠금**: `CollisionResolver.flush`는 잠긴 구체가 낀 쌍을 처리하지 않고 **보류 목록**에 남긴다
- 잠금이 풀리는 프레임에 그 구체의 현재 접촉(`get_colliding_bodies` 또는 반지름 합 + `ghost_exit_overlap` 이내 거리)을 다시 모아 반응 판정한다 — 잠금 중 생긴 접촉도 놓치지 않는다
- 보류 중인 반응이 있거나 잠긴 구체가 반응 가능한 상대와 닿아 있으면 **안정으로 보지 않는다** (턴이 연쇄 도중에 끝나지 않게). 1.5초 상한에 걸려 턴이 끝나도 연쇄는 입력 대기 중 계속된다 (기존 규칙)
- 충격파·콤보·점수는 반응마다 그대로 (두 번째 합체는 두 번째 충격파·×2)
- 새 필드 `chain_reaction_delay`


### 7.6 색별 반응 효과 (기획서 0.9.2·0.9.3 — #25)
> #74 (기획서 0.12): 색 = 행성으로 바뀌며 효과를 다시 배치했다 — 화성(빨강) 밀어내기 강, 지구(파랑) 흔들기, 천왕성(초록) 기본 밀어내기, 금성(노랑) 띄우기, 해왕성(보라) 끌어당기기, 수성(청록 자리) 기본 밀어내기. 아래 표의 식은 그대로, 색 배치만 §12-W.1
§7.4 충격파를 **결과 구체의 색에 따라 다른 효과**로 바꾼다. 0.9.3에서 상극 소멸을 폐지해(`opposite_pairs = []`) 소멸 효과(IMPLODE 붕괴)는 넣지 않는다. 공통 기호는 §7.4와 같다 (`p` 반응 지점, `q` 대상 중심, `d = |q − p|`, `Lf = 1 + shock_level_scale × (L − 1)`, `mass`는 대상 질량, 대상은 일반 상태 구체이며 결과 구체 자신은 제외).

| 반응 | 모드 | 대상 | 효과 |
|---|---|---|---|
| 빨강 합체 | **PUSH 폭발** | `d < R`, `R = shock_color_radius_factor[RED] × r_result` | 충격량 `J = shock_impulse × shock_color_impulse_scale[RED] × Lf × (1 − d/R)`, 방향 `(q − p)` (바깥) |
| 파랑 합체 | **PULL 흡인** | `d < R` (파랑 계수) | 같은 식, 방향 `(p − q)` (안쪽). 끌려온 구체가 결과 구체와 닿아 다음 반응(§7.5 잠금 해제 후)을 만든다 |
| 초록 합체 | **SHAKE 진동** | 판 위 **모든** 일반 구체 | **속도 변화(질량 무관)** `Δv = min(green_shake_speed × Lf, green_shake_max_speed)`, 방향은 무작위 단위벡터. 큰 구체도 같이 흔들려 굳은 더미를 푼다 |
| 노랑 합체 | **LIFT 역중력** | `d < R` (노랑 계수) | 충격량은 PUSH와 같은 식, 방향 = **현재 중력의 반대** (`-gravity`) |

- `p`: 결과 생성 위치 (MAX_CLEAR는 두 구체 중심의 중점). ANNIHILATE는 효과 없음 (소멸을 다시 켜도 그대로)
- **MAX_CLEAR(L7 잭팟)**: 그 색의 모드를 쓰고 세기(Δv 포함)에 `shock_jackpot_scale`을 곱한다. 기준 반지름은 `r_L7`. SHAKE 잭팟도 `green_shake_max_speed × shock_jackpot_scale`로 상한
- **무작위 방향(SHAKE)**: 전용 `RandomNumberGenerator`를 게임 시드에서 파생해 쓴다 (`Spawner` RNG와 분리 — 생성 순서가 바뀌지 않게). 같은 시드면 같은 결과 (결정론)
- 효과는 §7.5와 같이 **반응마다** 적용한다 (순차 연쇄의 두 번째 합체는 두 번째 효과)
- 모드 배정은 `shock_color_modes` 배열(색 순서 RED, BLUE, GREEN, YELLOW)로 한다. 측정·플레이 비교를 위해 모드를 바꿔 끼울 수 있게 한다
- `color_effects_enabled = false`면 §7.4 기존 동작(모든 색 PUSH, 계수 1.0·2.5)과 같다 — 회귀 비교용
- 시각 표시(임시): 반응 지점에 모드별 색 고리 1회 (PUSH 바깥으로 퍼짐, PULL 안으로 수축, SHAKE 보드 프레임 짧은 떨림, LIFT 중력 반대 방향 화살). 정식 연출은 M8
- 새 필드 (가안, #25 측정 후 확정):

| 필드 | 타입 | 가안 |
|---|---|---|
| `color_effects_enabled` | bool | true |
| `shock_color_modes` | PackedInt32Array | [PUSH, PULL, SHAKE, LIFT] |
| `shock_color_impulse_scale` | PackedFloat32Array | [1.5, 0.8, 0.0, 1.0] (SHAKE는 미사용) |
| `shock_color_radius_factor` | PackedFloat32Array | [3.0, 3.0, 0.0, 3.0] (SHAKE는 판 전체) |
| `green_shake_speed` / `green_shake_max_speed` | float | 150 / 600 (px/s) |

- 위험: PULL은 구체를 서로·벽 쪽으로 몰아 **겹침·벽 관통**을 늘릴 수 있다. §10 3D 임계값(22시드 벽 ≤14 / 쌍 ≤16px, 연속 턴 벽 ≤28 / 쌍 ≤60px, 이탈·발산 0)을 그대로 지켜야 하며, 넘으면 계수를 낮추는 쪽으로 보고한다


### 7.7 대폭발 BLAST (기획서 0.9.5 — #29)
레벨 `blast_min_level`(6, #30에서 5 → 6 → **#62에서 4**, 두 모드 통일 §12-B.10) 이상 구체는 **폭발 가능 상태**다. **같은 레벨·다른 색**의 폭발 가능 구체 둘이 닿으면 둘 다 사라지고 주변을 밀어낸다 — **레벨이 클수록 넓게** (#62: L4 주변, L5 판 절반, L6·L7 판 전체. 그 전에는 모두 판 전체). 두 모드의 기준은 같다. 레벨이 다르면(L5–L6 등) 반응하지 않는다 (2026-10-05 사용자 결정: L5–L6 폭발 제외).

- **판정 순서** (`ReactionRules.classify`): ① 같은 색·같은 레벨 → MERGE / MAX_CLEAR (기존, 성장 우선) ② 상극 → ANNIHILATE (현재 비활성) ③ `blast_enabled`이고 **두 레벨이 같고** `≥ blast_min_level` → **BLAST** ④ 그 외 NONE. 같은 색·같은 레벨은 ①에서 먼저 걸리므로 BLAST는 **같은 레벨·다른 색**만이다: L6–L6, L7–L7 (L7 같은 색은 MAX_CLEAR. #29 때는 L5–L5 포함). 레벨이 다른 쌍은 색과 무관하게 NONE
- **결과**: 두 구체 제거, 생성 없음. 지점 `p` = 두 중심의 중점
- **밀어내기**: 판 위 **모든** 일반 구체(유령·입구 대기 제외)에 **질량 무관 속도 변화** `Δv = blast_speed × lerp(1.0, blast_far_factor, clamp(d / board_size, 0, 1))`, 방향 `(q − p).normalized()` (`d ≈ 0`이면 `Vector2.RIGHT`). 큰 구체도 같이 날아가 굳은 더미가 풀린다. 색별 효과(§7.6)·충격파(§7.4)는 BLAST에 적용하지 않는다
  - **#62 레벨별 범위**: `f = blast_push_radius_by_level[L]`. `f ≥ 1.0`이면 위 식 그대로 판 전체. `f < 1.0`이면 반경 `R = f × board_size` 안의 구체만 `Δv = blast_speed × lerp(1.0, blast_far_factor, clamp(d / R, 0, 1))`, 밖은 0. 가안 L4 0.3 · L5 0.55 · L6·L7 1.0. 충격파 고리 연출의 최대 반경도 이 범위에 맞춘다
- **점수**: 기본 점수 = `(score_for_level(La) + score_for_level(Lb)) × blast_score_factor` (#130부터 배율 15 — JELLY L8+L8 = 1,620, L8+L10 = 2,730, L10+L10 = 3,840. 배율 5였던 #129까지 L8+L8 = 540, CLASSIC L6+L6 = 640, L7+L7 = 1,280. `blast_min_level = 5`였던 #29에서는 L5+L5 = 320). 콤보·위험 배수는 §8.2 그대로. 콤보 +1
- **잠금(§7.5)**: 합체로 막 생긴 L5·L6은 잠금 동안 BLAST도 보류된다 (기존 잠금 규칙 그대로). 결과 구체가 없으므로 BLAST 자체는 잠금을 만들지 않는다
- **폭발 가능 표시**: 레벨 `≥ blast_min_level` 구체는 발광을 주기 `blast_blink_period`로 깜빡인다 (3D: 머티리얼 emission, 2D: 밝기). 상태 변화는 레벨로만 결정 — 별도 타이머 없음
- **임시 연출**: 폭발 지점 흰 섬광 고리 1회 + 보드 프레임 짧은 떨림. 정식 연출(화면 흔들림·파편·사운드)은 M8
- 반응 딕셔너리 `type = BLAST`, `levels`, `colors`, `position`, 점수 필드(§8.2). HUD·점수·콤보는 기존 경로로 처리
- 새 필드 (가안, #29 측정 후 확정):

| 필드 | 타입 | 가안 |
|---|---|---|
| `blast_enabled` | bool | true |
| `blast_min_level` | int | 5 → 6 (#30. #29 측정: 5에서는 12판 모두 800턴, 종료 점유율 17% — L5 쌍 하나가 L1 32개 면적을 치워 들어오는 양과 균형) → **4** (#62, 2026-10-11 사용자: 두 모드 L4 통일. 그 사이 생성 램프가 들어와 판은 끝난다 — 길이는 §12-B.10 측정) |
| `blast_speed` | float | 900 → **1350** (px/s, #136 — §4·§12-ONE.27) |
| `blast_far_factor` | float | 0.4 → **0.5** (#136) (보드 한 변 거리에서 Δv 비율) |
| `blast_score_factor` | float | 5.0 → **15.0** (#130, §4·§12-ONE.23) |
| `blast_blink_period` | float | 0.8 (초) |

- 위험: 판 전체에 큰 속도를 주므로 **벽 관통·겹침**이 늘 수 있다. §10 임계값을 지켜야 하며, 넘으면 `blast_speed`를 낮춘 값으로 재측정해 함께 보고

---

## 8. 점수·연쇄

### 8.1 콤보 (기획서 0.8 — #21에서 교체)
- **턴 콤보**: `on_swipe`에서 `turn_combo = 0`. 이후 다음 스와이프 전까지 적용되는 반응(MERGE·MAX_CLEAR·ANNIHILATE, 입력 대기 중 반응 포함)마다 `turn_combo += 1`, 그 반응의 `combo = turn_combo`
- 반응 점수 = 기본 점수 × `combo` (§8.2)
- 표시: 턴 중 현재 콤보, 판 전체 최대 콤보(`max_combo`). 신호 `combo_changed(combo)`
- 0.7까지의 **연쇄 세대**(`generation`, chain = max(gen)+1)는 콤보 계산에서 제외한다. 필드는 디버그 표시용으로 남겨도 된다

### 8.2 점수 (기획서 0.8 — #21에서 교체)

**반응 점수 = floor(기본 점수 × 콤보 배수 × 위험 배수)**

| 반응 | 기본 점수 |
|---|---|
| MERGE | `score_for_level(result_level)` |
| ANNIHILATE | `floor((score_for_level(La) + score_for_level(Lb)) × annihilation_score_factor)` |
| MAX_CLEAR (L7 잭팟) | `score_for_level(orb_max_level) × max_merge_bonus_factor` (#131부터 128 × 40 = 5,120. 그 전 128 × 5 = 640) |

- **콤보 배수** = `combo_multiplier_base ^ (combo − 1)` (기본 2.0). `combo`는 §8.1 턴 콤보. **#62: 상한 `combo_multiplier_max` ×128** — `min(base^(combo − 1), 128)`, 콤보 8부터 고정 (대폭발 L4로 한 판 최대 콤보가 14~24가 되어 점수가 수백만~수억으로 폭주, 2026-10-11 사용자 결정)
- **위험 배수** = 점유율 p(반응 직전, 최종 반지름 기준 Σπr² ÷ 보드²)가 `danger_start`(0.30) 미만이면 1, 이상이면 `2 ^ ((p − danger_start) ÷ danger_doubling)` (`danger_doubling` 0.20)
- 점수·최고 점수는 **int64**. 배수는 float으로 계산 후 마지막에 버림
- 반응 딕셔너리에 `base_points`, `combo_multiplier`, `danger_multiplier`, `points`를 담아 HUD·연출(M8)이 그대로 보여줄 수 있게 한다

예: 같은 턴 1번째 L2 합체(4점, 점유율 20%) = 4 / 2번째 L3 합체(8점) = 16 / 3번째 L7 청소(640점, 점유율 70% → ×4) = 640 × 4 × 4 = 10,240

---

## 9. 저장 데이터

| 파일 | 형식 | 내용 |
|---|---|---|
| `user://save.cfg` | `ConfigFile` | `[records] best_score` (M7), `[settings] vibration` (M10) |
| `user://save.cfg` (GRAVITY SLIME, #81) | `ConfigFile` | 랭킹 `slime` TOP 10 (`score`·`date`·`turns`·`max_chain`·`max_colors`), 최고 점수·최고 턴·최고 연쇄, 마지막 모드 `"slime"` (§12-G.8) |
| `user://playlog.csv` | CSV (append) | M9. 헤더: `timestamp,seed,turns,score,max_chain,max_level,duration_sec,annihilation_rule,spawn_mode,same_dir_swipe` |

파일이 없거나 손상돼도 기본값으로 진행한다 (에러로 멈추지 않음).

---

## 10. 테스트 전략

외부 애드온 없이 헤드리스로 돌리는 최소 러너를 둔다. **순수 로직(`SwipeDetector`, `ReactionRules`, `ScoreManager.points_for`, `GameConfig` 도우미, Spawner의 뽑기)은 씬 없이 테스트 가능하게** 분리한다.

### 10.1 실행 명령

```bash
# 임포트·스크립트 파싱 검사
godot --headless --path . --import
# 단위·시나리오 테스트 — 일반 묶음과 장기 Jolt 묶음을 **각각 새 프로세스**로 (#42). --fixed-fps 120이면 물리를 실시간보다 빠르게 돌린다 (결과 동일)
godot --headless --fixed-fps 120 --path . -s res://tests/run_tests.gd -- --test-suite=general
godot --headless --fixed-fps 120 --path . -s res://tests/run_tests.gd -- --test-suite=long
# 메인 씬 스모크: 300프레임 실행 후 종료, 출력에 SCRIPT ERROR가 없어야 함 (시작 화면 / 턴제 / BLITZ)
godot --headless --path . --quit-after 300
godot --headless --path . --quit-after 300 -- --mode=turn
godot --headless --path . --quit-after 300 -- --mode=blitz
```

- **권장: 래퍼 한 번** `.\tests\run_tests.ps1` — 일반·장기·성능(`--test-suite=perf`, 200구체 근접 검사 예열 후 **5회 중 최선 p95 ≤ 1.5ms** — #65, 회귀 감지용) 세 묶음을 각각 새 프로세스로, 기본 `--fixed-fps 120` (약 40초). `-FixedFps 0`이면 실시간. 하나라도 실패하면 종료 코드 1
- PowerShell 5.1에서 래퍼 출력을 `*>`·`2>&1 | Tee-Object`로 받아도 끝까지 돈다 (#44, `8d24b68`). Godot 경고는 로그에 `NativeCommandError`로 남지만 판정은 각 프로세스 종료 코드로만 한다
- 인자 없는 `-s res://tests/run_tests.gd`는 호환용(한 프로세스, 장기 → 일반 순서)으로 남아 있다

`godot` 실행 파일 경로는 환경마다 다르다. `GODOT` 환경변수가 있으면 그것을 쓴다.

> #42 (PR #43, `563ccbe`): 장기 Jolt 테스트(2D 22시드 중력 순환, 3D 22시드·20턴·시드 101 120턴) 4개를 `--test-suite=long`으로 분리했다 — 앞선 테스트가 만든 물리 바디가 Jolt 생성 순서를 바꿔 결과를 흔들 수 있기 때문 (#38). 위 명령처럼 일반·장기를 각각 새 프로세스로 돌린다
>
> #65 (PR #67, `c7ef7d2`): 2D 120턴 턴 시간 검사(`test_all_turns_return_to_input_within_time_cap`)도 같은 이유로 장기 묶음으로 옮겼다 — 일반 묶음에서는 벽 복구가 0·1·4로 흔들려 한도 2를 가끔 넘었다. 장기 묶음에서는 3회 모두 1. 성능 묶음·창 모드 측정은 다른 Godot 프로세스와 동시에 돌리지 않는다

### 10.2 러너 규약

- `tests/run_tests.gd` (`extends SceneTree`): `res://tests/`와 `res://tests/scenarios/`의 `test_*.gd`를 찾아 인스턴스화하고 `test_`로 시작하는 메서드를 모두 호출 (코루틴이면 `await`). 테스트별 결과와 실패 수를 출력하고 `quit(1 if failed > 0 else 0)`.
- `tests/TestCase.gd` (`extends RefCounted`): `assert_eq(a, b, msg)`, `assert_true(c, msg)`, `assert_near(a, b, eps, msg)` — 실패를 기록하고 계속 진행. 시나리오 테스트용으로 러너의 `SceneTree` 참조(`tree`)를 주입받는다.

### 10.3 마일스톤별 필수 테스트

| M | 파일 | 검증 |
|---|---|---|
| M1 | `test_config.gd` | `radius_for_level` 표 값 (1.00 / 1.25 / 1.5625 …) |
| M2 | `test_swipe.gd` | 짧은 이동·대각선 무시, 4방향 판정, 경계값 |
| M4 | `test_spawner.gd` | 같은 시드 → 같은 (레벨, 색) 50개 시퀀스, 가중치 분포 대략 검증 |
| M5 | `test_rules.gd` | 합체·최대레벨·무반응 조합 |
| M5 | `scenarios/test_merge_scenario.gd` | 같은 구체 2개 맞닿게 배치 → N프레임 후 레벨+1 구체 1개. 같은 구체 3개 동시 접촉 → 에러 없음, 합체 1회 |
| M6 | `test_rules.gd` | A/B/C 규칙 전수, 초록은 무반응 |
| M7 | `test_score.gd` | 8.2 표와 예시 |

시나리오 테스트는 `Board.tscn`을 루트에 붙이고 `await tree.physics_frame`으로 프레임을 진행한다.

- 시나리오 길이는 **시뮬레이션 초**로 정하고 프레임 수는 `Engine.physics_ticks_per_second × 초`로 계산한다. 프레임 수를 상수로 박으면 물리 틱을 바꿀 때 시험 강도가 몰래 달라진다.
- 구체 배치는 고정 시드 RNG로 한다. `randomize()` 금지 (실패 재현 불가).
- 헤드리스 실시간 동기화 때문에 오래 걸리면 `--fixed-fps <physics_ticks_per_second>`로 실행해도 된다 (물리 delta 동일).

### 10.4 수동 검증

로드맵 완료 조건 중 자동화하지 못한 항목(체감, 화면 확인 등)은 `docs/jeongmo_codex_to_claude.md` 회신에 **수동 확인 절차**로 적는다.

---

### 10.5 Windows 빌드 (#68)
사용자 (2026-10-11): 테스트용 Windows 빌드 → 정식 빌드 (내보내기 템플릿 + 내보내기 설정)
- **내보내기 템플릿**: Godot 4.8-dev3 공식 파일 (`godotengine/godot-builds` 릴리스의 `Godot_v4.8-dev3_export_templates.tpz`, SHA512 확인) 중 Windows 템플릿만 `%APPDATA%\Godot\export_templates\4.8.dev3\`에 설치 (Claude, 2026-10-11). 다른 PC에서 빌드하려면 같은 파일을 받아 같은 곳에 둔다
- **`export_presets.cfg`** (저장소에 커밋): 프리셋 이름 `Windows Desktop`, x86_64, PCK를 exe 안에 넣는다 (파일 하나). 콘솔 래퍼는 디버그·릴리스 모두 (`GravityOrb.console.exe`, 테스트 로그용). 제외: `tests/*`, `artifacts/*`, `docs/*`, `build/*`, `*.md`. 제품 이름 `Gravity Orb`, 파일 버전 `0.11.0` (기획서 버전). 아이콘은 V5에서 (지금은 기본)
- **빌드 스크립트** `tools/build_windows.ps1`: `GODOT` 환경변수 또는 일반 빌드 기본 경로로 `--headless --export-release "Windows Desktop" build/windows/GravityOrb.exe`. 템플릿이 없으면 설치 경로를 알려 주는 메시지로 멈춘다. `-Debug`는 `--export-debug`로 `build/windows-debug/`. 빌드 뒤 `BUILD.txt`에 커밋 해시·날짜·엔진 버전. 출력 폴더 `build/`는 이미 `.gitignore`에 있다
- **저장 위치**: 내보낸 게임도 편집기 실행과 같은 `%APPDATA%\Godot\app_userdata\Gravity Orb\save.cfg`를 쓴다 (기록·설정 공유). 빌드 검증은 이 파일을 바꾸면 안 된다
- **검증**: 빌드 스크립트 종료 코드 0과 exe 크기. 내보낸 exe (콘솔 래퍼)로 스모크 3종 (`--headless --quit-after 300`, `-- --mode=turn`, `-- --mode=blitz`) 종료 코드 0·`SCRIPT ERROR` 0. 검증 전후 사용자 `save.cfg` 해시 동일 (없으면 없는 채로). 내보낸 묶음에 `res://tests/`·`res://artifacts/`·`res://docs/`가 들어가지 않았음을 확인 (방법 자유). 래퍼 테스트 통과. `AGENTS.md` 명령 목록에 빌드 한 줄
- **결과 — 병합** ([PR #70](https://github.com/jeongmo-dot/gravity_orb/pull/70) `ec02c6e`, 2026-10-11): `.\tools\build_windows.ps1` → `build/windows/GravityOrb.exe` (111,038,784바이트, PCK 내장) + `GravityOrb.console.exe` + `BUILD.txt`. Claude 재검수: main 기준 다시 빌드, 내보낸 exe 스모크 3종 에러 0, 창 실행 6초 정상 (창 제목 `Gravity Orb`), 사용자 `save.cfg` 해시 전후 동일, exe 안에 `run_tests`·`capture_screens`·문서 이름 0건 / `OrbitStage`·`CelestialOrbArt` 있음, 래퍼 285/285. `script_export_mode=2` (압축 바이트코드)

#### 10.5.1 빌드 버전과 파일 이름 (#70)
사용자 (2026-10-11): 빌드 파일 이름에 버전이 들어가게
- **버전 한 곳**: `project.godot`의 `application/config/version` (예: `0.11.1`). 내보내기 프리셋의 파일·제품 버전 칸은 이 값을 따른다 (비워 두어 프로젝트 버전을 쓰거나, 빌드 스크립트가 같은 값인지 검사). 버전 값은 Claude가 정하고 이 절의 버전 기록에 적는다 (수치와 같은 원칙)
- **번호 규칙** `MAJOR.MINOR.PATCH`: `MAJOR.MINOR`는 기획서 버전 (지금 0.11), `PATCH`는 병합된 변경이 있는 상태에서 테스트 빌드를 새로 낼 때마다 +1. 기획서 버전이 오르면 `PATCH`는 0부터
- **파일 이름**: `build/windows/GravityOrb_v{버전}.exe` (예: `GravityOrb_v0.11.1.exe`), 콘솔 래퍼 `GravityOrb_v{버전}.console.exe`, 빌드 정보 `GravityOrb_v{버전}_BUILD.txt` (커밋·날짜·엔진·모드). 디버그는 `build/windows-debug/`에 같은 이름
- **이전 버전은 남긴다**: 빌드 스크립트는 같은 버전의 파일만 지우고 다시 만든다 (다른 버전 파일은 그대로 — 비교 테스트용). **2026-10-26 확인: 0.11.1·0.13.0·0.13.1·0.14.0 파일 (0.13.1.zip 포함 13개)이 `build/windows/`에서 사라졌다** — #100 회신 (10-24)에는 "유지", #103 회신 (10-25)부터는 0.15.x만. 지운 경위 조사·막는 장치는 인박스 #108 9번. 각 버전의 빌드 커밋은 아래 표에 있어 다시 만들 수는 있다. **2026-11-06 확인: `build/windows/`에 0.16.1 파일뿐이다** — #132 회신 (11-03)의 다른 버전 12개가 없고, #133 추가 요구 1의 Release 결과 줄이 `preserved=1`이다 (zip 하나). 0.15.0·0.15.1·0.15.2·0.16.0의 12개는 **사용자가 지웠다** (2026-11-06 사용자 "빌드 지운건 나야") — 사고가 아니다. 되살리지 않았고, 필요하면 아래 빌드 커밋에서 다시 만든다. 버전 없는 예전 이름 (`GravityOrb.exe`·`GravityOrb.console.exe`·`BUILD.txt`)은 한 번 정리
- 빌드 결과 줄 (`WINDOWS_BUILD_RESULT`)에 버전과 실제 파일 경로를 적는다
- **항목 검증용 빌드는 `-Debug`로** (`build/windows-debug/`) — 릴리스 이름 파일 (`build/windows/GravityOrb_v*.exe`)은 빌드 항목에서만 만든다 (2026-10-17 추가). #81까지 항목마다 검증 빌드를 릴리스로 돌려 `GravityOrb_v0.11.1.exe`가 #81 브랜치 내용으로 덮였다 — 지금 그 파일은 예전 0.11.1 (V4-1까지)이 아니다. 2026-11-05 #133 추가 요구 1에서 같은 일이 또 생겼다 (0.16.1). #134부터 빌드 스크립트가 막는다 (Release는 작업 트리가 깨끗해야 하고, 같은 버전 exe가 있으면 멈춘다. 일부러 다시 만들 때만 `-ReplaceSameVersion`)
- **결과 — 병합** ([PR #72](https://github.com/jeongmo-dot/gravity_orb/pull/72) `87b75cc`, 2026-10-11): 프리셋 버전 칸을 비워 프로젝트 버전을 상속 (Windows 속성은 4자리 `0.11.1.0`, 파일 이름·`_BUILD.txt`는 `0.11.1`). Claude 재검수: main 기준 빌드 → `build/windows/GravityOrb_v0.11.1.exe` (111,053,536바이트) + `.console.exe` + `_BUILD.txt` (커밋 `87b75cc`), 다른 파일 (`GravityOrb.zip`) 보존, 버전 없는 예전 파일 정리됨, 내보낸 exe 스모크 3종 에러 0, 사용자 `save.cfg` 해시 전후 동일, 래퍼 291/291

버전 기록
| 버전 | 날짜 | 내용 |
|---|---|---|
| 0.11.0 | 2026-10-11 | 첫 Windows 테스트 빌드 (#68, V3-2까지) |
| 0.11.1 | 2026-10-11 | V4-1 반응 연출 A+C (#69) 포함 — 파일 이름 규칙 적용 첫 빌드 (#70) |
| 0.13.0 | 2026-10-17 ([PR #84](https://github.com/jeongmo-dot/gravity_orb/pull/84) `d04abba`, 빌드 커밋 `b69f2c0` — 같은 트리) | `GravityOrb_v0.13.0.exe` 111,165,560바이트. 기획서 0.13 — 0.12는 빌드 없이 지나감. V4-2 호령·팝업·피버 (#71), BLITZ 시계 단순화·겹 게이지 (#72), 결과 → 랭킹 버튼 잠금 수정 (#73), 행성 컬렉션 6종·두 모드 6색 (#74·#75·#78), 턴제 입력 표시 (#76·#77), GRAVITY SLIME 세 번째 모드 (#79~#81). 알려진 점: 화성 협곡 ✕·극관 곧은 경계 (#82), 슬라임 화면 화살표 겹침 (#83), 행성 늘어남 (§12-P.4, 나중에) |
| 0.13.1 | 2026-10-17 ([PR #90](https://github.com/jeongmo-dot/gravity_orb/pull/90) `1972fc0`, 빌드 커밋 `f274c15` — 같은 트리, 커밋 뒤 깨끗한 트리에서 빌드) | `GravityOrb_v0.13.1.exe` 111,169,640바이트. 기획서 0.13.1. 0.13.0 뒤 병합: 화성 협곡 Y·극관 둥근 조각 (#82·#86), 입력 표시 — 슬라임 화살표 없음·도는 빛 = 잠김 시간·슬라임 빛 버그 (#83), 슬라임 MAX 계속 성장 (#85), 슬라임 빛 경로·잔상 크기 (#87). 참고: `build/windows/GravityOrb_v0.13.0.exe`는 #83 검증 빌드로 덮여 원래 0.13.0이 아니다 |
| 0.14.0 | 2026-10-21 ([PR #96](https://github.com/jeongmo-dot/gravity_orb/pull/96) `1ec2b7a`, 빌드 커밋 `aedda73` — 같은 트리, 커밋 뒤 깨끗한 트리에서 빌드) | `GravityOrb_v0.14.0.exe` 111,177,032바이트. 기획서 0.14. 0.13.1 뒤 병합: 단계별 난도 (CLASSIC 4색 시작 → 30턴 해왕성·60턴 수성, 공 50턴마다 +1 / SLIME 20턴마다 새 색, 최소 등장 20·40·60턴 2·3·4 — #91·#92), 새 행성 안내 (들어오는 순간)·미리보기 테두리 (#92·#93), 행성 늘어남 끄기·BLITZ 보너스 글자 시점 (#93), 측정 도구 (#89~#91) |
| 0.15.0 | 2026-10-24 ([PR #102](https://github.com/jeongmo-dot/gravity_orb/pull/102) `ec99603`, 빌드 커밋 `b59cc20` — 같은 코드, 커밋 뒤 깨끗한 트리에서 빌드) | `GravityOrb_v0.15.0.exe` 111,213,584바이트. 기획서 0.15.1. 0.14.0 뒤 병합: **JELLY 네 번째 모드** — 흡수 규칙·FINAL MOVE (#95), L5부터 대폭발 J5 (#98), 3D 젤리 그림·말랑함·MAX 얼굴 시안 C (#96), 시작 화면 카드 4장·랭킹 JELLY 탭·결과 FINAL MOVE (#97), 결과 화면 레벨 이름·반쪽 카드 글자 (#99). 알려진 점 (사용자 플레이 2026-10-25): JELLY 움직임 지글거림·툭툭 튐 (#101), 대폭발 가능 표시 어두운 고리 (#102) |
| 0.15.1 | 2026-10-25 ([PR #105](https://github.com/jeongmo-dot/gravity_orb/pull/105) `91ebce9`, 빌드 커밋 `b76927e` — 같은 코드, 커밋 뒤 깨끗한 트리에서 빌드) | `GravityOrb_v0.15.1.exe` 111,219,904바이트. 기획서 0.15.1. 0.15.0 뒤 병합: JELLY 움직임 다듬기 — 중력 틀·`deform` 하나·속력 감소 찌그러짐·숨쉬기 가중치·흡수 0.10초 성장, 얼굴이 몸통에 가려지지 않음, 새 젤리 틀 바로 맞춤 (#101), 그림 위치 보간 (3D 모드 전체, #101), 대폭발 가능 표시 — 터질 듯한 얼굴·은은한 빛, 볼 색, 얼굴 늘 똑바로 (#102) |
| 0.15.2 | 2026-10-25 ([PR #107](https://github.com/jeongmo-dot/gravity_orb/pull/107) `4271f88`, 빌드 커밋 `a9f9a35` — 같은 코드, 커밋 뒤 깨끗한 트리에서 빌드, **태그 `legacy-four-modes`**) | `GravityOrb_v0.15.2.exe` 111,221,024바이트. **네 모드가 들어간 마지막 버전.** 기획서 0.15.2. 0.15.1 뒤 병합: JELLY 크기 레벨 고정·배 속에 먹은 젤리·대폭발 가능 뒤 빛 삭제 (#104) |
| 0.16.0 | 2026-10-26 ([PR #111](https://github.com/jeongmo-dot/gravity_orb/pull/111) `cad9727`, 빌드 커밋 `75ef9fc` — 같은 코드, 커밋 뒤 깨끗한 트리에서 빌드) | `GravityOrb_v0.16.0.exe` 111,069,840바이트. 기획서 0.16. **JELLY 단일 앱 첫 빌드** — BLITZ·SLIME 삭제, CLASSIC 숨김, 큰 JELLY 시작 버튼·JELLY 랭킹·"처음 화면" (#106), 젤리 둘레 색 효과 고리 끔 (#109), 고리 연출·그림 전부 삭제·몸통이 물리보다 작게 그려지던 빈틈 없앰·별가루 무작위 (#110). 프로젝트 버전은 #106에서 이미 0.16.0. **2026-11-02 확인: 지금 `build/windows/GravityOrb_v0.16.0.exe`는 원래 0.16.0이 아니다** — 111,110,848바이트, `_BUILD.txt` 커밋 `8aabebd` (#128 브랜치에 main을 합친 커밋), 빌드 2026-11-01 17:56. 이 Release 실행은 어느 회신에도 없다 (#128~#131 회신은 모두 "Release 미실행") #132 회신도 "모름" — 경위를 찾지 못했다. 파일은 그대로 둔다. 원래 0.16.0은 빌드 커밋 `75ef9fc`에서 다시 만들 수 있다 |
| 0.16.1 | 2026-11-03 ([PR #132](https://github.com/jeongmo-dot/gravity_orb/pull/132) `0df48e3`, 빌드 커밋 `0081c59` — 같은 코드, 커밋 뒤 깨끗한 트리에서 빌드) | `GravityOrb_v0.16.1.exe` 111,111,824바이트. 기획서 0.16.16. 0.16.0 뒤 병합: 젤리 가장자리 어두운 띠 제거 (#111), 호령·점수 팝업 얼굴 밖·배경 유성 삭제 (#112), JELLY 물리 — 마찰·회전 감쇠·90° 꺾을 때 대각선 (#115~#118), 생성 — 색마다 하나씩 시작·공 늘어나는 간격 10턴·들어오는 수량 L1 기준 최대 5 (#119·#123·#126), 공 많을 때 성능 (#121), 미리보기 판 크기 (#122), 같은 방향 스와이프 막음 (#124), 위 턴 수·랭킹 턴 (#125), 합쳐지는 과정 0.3초 (#127), 레벨 L10까지·L8부터 대폭발 (다른 색은 레벨 상관없이)·L8~L10 탭 소폭발 (턴 하나 씀)·레벨별 마찰 (#120·#128~#130), 점수 — 대폭발 ×15·소폭발 ×0.5·잭팟 5,120 (#130·#131). 2026-11-05 #133 추가 요구 1 검증 빌드로 덮였다가 (111,122,912바이트, `_BUILD.txt` 커밋 `6cc8c93` — 실제 내용과 달랐다) 2026-11-06 #134에서 같은 폴더 zip으로 복구: 111,111,824바이트, SHA-256 `878591bd…` (zip 안 exe와 같음), `_BUILD.txt`에 복구 Note |
| 0.16.2 | 2026-11-06 ([PR #134](https://github.com/jeongmo-dot/gravity_orb/pull/134) `eecfcec`, 빌드 커밋 `0e6a3f7` — 같은 코드, 커밋 뒤 깨끗한 트리에서 빌드) | `GravityOrb_v0.16.2.exe` 111,123,264바이트, SHA-256 `ebeffc4b…`. 기획서 0.16.17. 0.16.1 뒤 병합: 색 청소 소폭발 — L8 이상 터치로 같은 색 L2 이하 청소·색별 효과 6가지·초록은 작은 초록 3개 이상·입력 대기 때 안내 한 줄 (#133), 초록 안내 문구·빌드 스크립트 Release 보호 (#134) |
| 0.16.3 | 2026-11-07 ([PR #135](https://github.com/jeongmo-dot/gravity_orb/pull/135) `1001f14`, 빌드 커밋 `dce78a4` — 같은 코드, 커밋 뒤 깨끗한 트리에서 빌드) | `GravityOrb_v0.16.3.exe` 111,123,424바이트, SHA-256 `d2d0b6dd…`. 기획서 0.16.18. 0.16.2 뒤 병합: 같은 색 합체 레벨 차 2 → 1·턴 대기 판정이 합체 규칙 함수를 따름 (#135) |
| 0.16.4 | 2026-11-07 ([PR #136](https://github.com/jeongmo-dot/gravity_orb/pull/136) `22f1017`, 빌드 커밋 `9b20ab9` — 같은 코드, 커밋 뒤 깨끗한 트리에서 빌드) | `GravityOrb_v0.16.4.exe` 111,126,304바이트, SHA-256 `993ab162…`. 기획서 0.16.19. 0.16.3 뒤 병합: 모든 색 소폭발이 주변을 밂·밀린 젤리 0.2초 무중력·미는 속도 1350 / 0.5 (#136) |
| 0.16.5 | 2026-11-07 ([PR #137](https://github.com/jeongmo-dot/gravity_orb/pull/137) `2aab05c`, 빌드 커밋 `62db2c1` — 같은 코드, 커밋 뒤 깨끗한 트리에서 빌드) | `GravityOrb_v0.16.5.exe` 111,127,296바이트, SHA-256 `08d41488…`. 기획서 0.16.20. 0.16.4 뒤 병합: 소폭발이 위로 터짐 (900)·한 턴 공 상한 5 → 4 (#137) |
| 0.16.6 | 2026-11-07 ([PR #138](https://github.com/jeongmo-dot/gravity_orb/pull/138) `80c3c9c`, 빌드 커밋 `93e19f9` — 같은 코드, 커밋 뒤 깨끗한 트리에서 빌드) | `GravityOrb_v0.16.6.exe` 111,127,664바이트, SHA-256 `2b1f5275…`. 기획서 0.16.21. 0.16.5 뒤 병합: 소폭발이 다시 사방으로·반경 0.3 → 0.5·속도 1350 → 1800, 위로 띄우기 끔 (#138) |
| 0.16.7 | 2026-11-08 ([PR #139](https://github.com/jeongmo-dot/gravity_orb/pull/139) `bdbdce4`, 빌드 커밋 `7a9d2d0` — 같은 코드, 커밋 뒤 깨끗한 트리에서 빌드) | `GravityOrb_v0.16.7.exe` 111,128,240바이트, SHA-256 `b5252ac0…`. 기획서 0.16.22. 0.16.6 뒤 병합: 판 내내 4색, 소폭발 효과 분홍 폭탄·파랑 지진·초록 휴식·노랑 자석 (#139) |
| 0.16.8 | 2026-11-08 ([PR #140](https://github.com/jeongmo-dot/gravity_orb/pull/140) `264c85a`, 빌드 커밋 `0e40f0a` — 같은 트리, 커밋 뒤 깨끗한 트리에서 빌드) | `GravityOrb_v0.16.8.exe` 111,130,272바이트, SHA-256 `0b2254cf…`. 기획서 0.16.23. 0.16.7 뒤 병합: 청소는 L1만, 색마다 자리 조건 (분홍 주변 모든 색·파랑 바닥·초록 입구 쪽·노랑 480px), 안내 한 줄에 조건 (#140) |
| 0.16.9 | 2026-11-09 ([PR #141](https://github.com/jeongmo-dot/gravity_orb/pull/141) `d138c85`, 빌드 커밋 `25c1857` — 같은 트리, 커밋 뒤 깨끗한 트리에서 빌드) | `GravityOrb_v0.16.9.exe` 111,130,912바이트, SHA-256 `fb44f13c…`. 기획서 0.16.24. 0.16.8 뒤 병합: 초록 휴식 청소는 입구에 가장 가까운 초록 L1 2개 (판 어디든), 안내 `초록 L8: 휴식 · 위쪽 초록 L1 2개 청소` — 이 안내는 오른쪽 끝이 잘림 (#142에서 고침) (#141) |
| 0.16.10 | 2026-11-09 ([PR #142](https://github.com/jeongmo-dot/gravity_orb/pull/142) `f9324e2`, 빌드 커밋 `4218717` — 같은 트리, 커밋 뒤 깨끗한 트리에서 빌드) | `GravityOrb_v0.16.10.exe` 111,131,712바이트, SHA-256 `019521f9…`. 기획서 0.16.25. 0.16.9 뒤 병합: 안내 한 줄이 칸보다 넓을 때만 그 안내의 글자를 줄임 — 초록 휴식 안내 64 → 56, 잘림 없음 (#142) |
| 0.16.11 | 2026-11-14 ([PR #153](https://github.com/jeongmo-dot/gravity_orb/pull/153) `1a7662d` — 인박스 #152, 빌드 커밋 `94a80bb` — 같은 트리, 커밋 뒤 깨끗한 트리에서 빌드) | `GravityOrb_v0.16.11.exe` 111,158,768바이트, SHA-256 `eb4ac934…`. 기획서 0.16.34. 0.16.10 뒤 병합: 시한 젤리 — 숫자가 붙은 L5, 지금 숫자 5~10 무작위 (#143~#145·#150), 판 위 숫자 선명도 (#148), 0이 되면 영구 회색 돌 — 폭발이 밀 때마다 한 단계씩 깨짐 (#147·#150), 상한 뒤 닿은 같은 색이 있으면 최대 1.5초 더 기다려 그 턴에 합침 (#149), 굳을 때·깨질 때 효과음 (#151), 합체 소리가 크기마다 다른 음 (#153). #146은 병합 안 함. Claude 직접 확인: 크기·SHA-256 = 회신 값 (console `3ffb0b79…`), `_BUILD.txt` 커밋 `94a80bb` = 브랜치 끝·Mode Release, 병합 커밋 트리 = `94a80bb` 트리, 0.16.9·0.16.10 파일 7개 SHA-256 그대로. 같은 폴더 `GravityOrb_v0.16.11.zip` (exe 하나, 빌드 1분 뒤 생성)은 회신에 없다. 스모크 2종·묶음 검사·`save.cfg`는 Codex 관측. 가벼운 모드 (주말) — 창 실행·전체 회귀·Debug 빌드 없음 |

#### 10.5.2 출시 절차
한국 모바일 출시에 필요한 법·행정·스토어·기술 절차와 M10 인박스 후보는 [release_checklist_kr.md](release_checklist_kr.md)에 둔다 (2026-10-11). 결정·확인 결과는 그 문서에 체크한다

## 11. 설계 해석 (기획서 빈칸을 채운 결정)

기획서에 명시되지 않았거나 모호한 부분에 대한 이 문서의 결정이다. 플레이테스트 후 기획서에 반영하거나 뒤집는다.

### 11.1 같은 방향 스와이프
기획서 3.2 표는 "유효 입력", 7장은 미정. **기본 허용(true)**, 토글 제공. 비허용이면 입력을 잠그지 않고 무시만 한다.
→ **#124 (2026-10-31)부터 비허용 (false)** — 사용자 "이전에 입력한 방향을 그대로 유지는 못하게". 지금 중력 방향 화살표는 입력 대기 중에 그리지 않는다 (§12-ONE.17)

### 11.2 게임오버 조건 — 입구 막힘 (기획서 0.6.1)
- **빈자리 탐색** (`find_free_spawn_slot(g, r, placed)`, 생성·경고 공용): `spawn_line(g, r)` 위 후보점(간격 `spawn_probe_step`)에서 모든 일반 구체 및 같은 묶음에서 먼저 놓인 구체와의 겹침이 `ghost_exit_overlap` 이하인 점. 선호 위치에서 가장 가까운 점, 동률이면 `s`가 작은 쪽
- **생성**: 묶음의 각 구체(묶음 순서대로)는 선호 위치(RNG `t`)가 비어 있으면 그 자리, 막혔으면 가장 가까운 빈자리에 생성한다 (유령 상태로 시작, 겹침이 없으니 곧 해제)
- **입구 대기**: 빈자리가 없으면 선호 위치에 **대기 상태**로 생성한다 — 다른 구체와 충돌하지 않고(유령 레이어), **중력 0, 속도 0으로 입구에 고정**. 매 물리 프레임 빈자리를 다시 찾아, 생기면 그 자리로 옮기고(`PhysicsDirectBodyState2D`) 중력을 켜고 일반 유령 경로로 들어간다
- **판정**: `CHECK_GAMEOVER`에서 대기 상태 구체가 하나라도 남아 있으면 `GAME_OVER` (막힌 방향 = 이번 턴 중력)
- 합체·규칙 C 잔존 구체는 대기·판정과 무관 (기존 유령 + 0.6초 타임아웃)
- 0.6 판정(유령이 턴 끝까지 겹침)은 폐기: 유령이 공을 통과해 반대편 바닥 더미 속에 박혀, 빈 판에서도 평균 13턴에 게임오버가 났다
- `GAME_OVER` 진입: 입력 잠금 유지, `game_over` 신호, 게임오버 패널. R키·버튼으로 재시작

### 11.3 생성 위치 결정
- 스와이프 순간(SPAWNING 1프레임) 새 중력의 반대편 벽 `spawn_line` 위에 생성한다.
- 위치: RANDOM이면 `s = lerpf(-extent, extent, t)`(`t`는 미리 뽑아 둔 값), CENTER면 `s = 0`.
- **겹침 검사·빈자리 탐색을 하지 않는다.** 기존 구체와 겹치면 물리 엔진이 밀어낸다. 과도한 튕김 여부는 시나리오 테스트로 측정한다 (M4 교체 항목 #6).

### 11.4 방향 경고 (기획서 0.6, 판정과 같은 기준)
턴이 끝날 때(`WAITING_INPUT` 진입 직전) 네 방향 `g` 각각에 대해, 다음 묶음(`peek_next()`)의 구체들이 `spawn_line(g, r)` 위에 들어갈 **빈자리**가 있는지 계산한다.
- 빈자리 = §11.2 `find_free_spawn_slot`과 **같은 함수**
- 묶음의 구체마다 서로 다른 빈자리가 필요하다 (앞 구체를 놓은 자리도 막힌 것으로 계산, 큰 구체부터)
- 자리가 부족한 방향 목록을 `warning_changed(dirs: Array[Vector2i])`로 발신 (변했을 때만). 표기 방향 = 그 방향으로 스와이프하면 막힘
- 경고는 **예측**이다. 실제 게임오버는 11.2 판정으로만

### 11.5 연쇄 정의
8.1의 세대 방식. 기획서 4장 "합체·소멸 후 다시 4번으로"와 동치이며 독립적인 동시 반응을 연쇄로 세지 않는다.

### 11.6 생성 후 반응
생성된 구체가 떨어져 일으킨 합체·소멸도 **같은 턴의 반응**으로 점수·연쇄에 포함한다.

### 11.7 소멸 규칙 C의 잔존 구체
큰 쪽의 색·위치·속도를 이어받고 레벨은 차이값. 점수는 원래 두 레벨 기준 소멸 공식.

### 11.8 히트스톱과 안정 판정
히트스톱은 `Engine.time_scale`을 낮추는 방식이다. 안정 판정의 프레임 카운트와 `max_settle_time`은 스케일된 물리 시간 기준이라 히트스톱이 강제 안정 시간을 잡아먹지 않는다. 해제 타이머는 `get_tree().create_timer(dur, true, false, true)`(ignore_time_scale)로 실시간 기준.

### 11.9 보드 기울기 연출
물리 보드를 회전하면 벽이 움직여 시뮬레이션이 깨지므로 **`Camera2D.rotation`만 트윈**한다.

### 11.10 미리보기 2턴치 (기획서 0.9.4 — #26)
- `Spawner`는 다음 묶음 하나 대신 **앞으로 `preview_turns`턴의 묶음 큐**를 가진다. 큐[0] = 다음 턴, 큐[1] = 그다음 턴. 각 묶음 크기는 `spawn_count_for_turn(그 턴 번호)` (ramp 사용 시에도 턴 번호 기준)
- 생성(`try_spawn`)은 큐[0]을 쓰고 맨 앞을 빼낸 뒤 맨 뒤에 새 묶음을 하나 뽑아 붙인다. 묶음 내용(색·레벨)은 **뽑힌 순간 확정**되고 이후 바뀌지 않는다 — 2턴 전에 본 공이 그대로 들어온다
- 같은 시드면 같은 순서 (결정론). 묶음을 미리 뽑으므로 이전 버전과 시드별 생성 순서가 달라지는 것은 허용
- 신호: `next_batch_changed(batch)`는 큐[0]용으로 유지하고, `preview_changed(batches: Array)`(전체 큐)를 추가한다. `peek_next()`는 큐[0], `peek_preview()`는 전체 큐
- F3 생성 수 변경(`sync_next_batch_size`)은 큐의 모든 묶음 크기를 맞춘다 (늘릴 때만 뒤에 새로 뽑아 붙이고, 줄일 때는 뒤에서 자른다)
- HUD: NEXT 영역에 큐[0]을 기존 크기로, 큐[1]을 오른쪽(또는 아래)에 **작고 흐리게**(알파 0.5, 크기 0.6배) 표시 (→ #122부터 NEXT·THEN 모두 판 위와 같은 크기, THEN은 흐리게만 — §12-ONE.15). 라벨 `NEXT` / `THEN`. 스와이프 영역을 가리지 않게 `mouse_filter = IGNORE` 유지

---

## 12. 마일스톤별 구현 명세

각 마일스톤은 로드맵의 "목표·완료 조건"을 그대로 따르며, 아래는 구현 세부다. **다음 마일스톤의 필드·기능을 미리 넣지 않는다.**

### M0. 프로젝트 셋업
- 1.1 설정으로 `project.godot` 생성, 1.3 폴더 생성 (빈 폴더는 `.gitkeep`).
- `GameConfig.gd`(필드 없음), `default_config.tres`, `Config` 오토로드.
- `Main.tscn`: Main(Node2D) + Camera2D(540, 960). 배경색은 `RenderingServer.set_default_clear_color`.
- git 저장소와 `.gitignore`(`.godot/`, `*.tmp`, `/android/`, `/build/`)는 이미 준비되어 있다. 필요한 항목만 추가한다. (`*.import` 파일은 Godot 4에서 커밋 대상이므로 무시하지 않는다.)
- `tests/run_tests.gd`, `tests/TestCase.gd` 뼈대 (테스트 0개로 통과).
- 검증: 10.1 명령 3종이 에러 없이 끝난다.

### M1. 보드와 구체 물리
- `Board.tscn`: 5.3 트리. 벽 4개의 크기·위치는 `_ready`에서 config 값으로 설정.
- `Frame`: 보드 경계선만 그린다.
- `Orb.tscn` + `Orb.gd` + `OrbVisual.gd`(단색 원). `CircleShape2D`는 `setup()`에서 새로 생성.
- `Main.gd`에 **임시** 방향키 처리 → `Board.set_gravity`. 주석 `# TEMP(M1): M2에서 InputRouter로 교체`.
- 테스트 구체 `debug_test_orb_count`개를 겹치지 않게 배치 (레벨 1~4 혼합). 여기서 쓰는 임시 RNG는 M4에서 제거.
- 테스트: `test_config.gd`.

### M2. 입력 추상화
- `SwipeDetector.gd`, `InputRouter.gd`(오토로드 등록), Input Map 액션 등록.
- `Main.gd`의 M1 임시 입력 제거 → `InputRouter.swipe` 연결 (M3 전까지는 바로 `Board.set_gravity`).
- 검증: `grep -rn "Input\.\|InputEvent" scripts --include=*.gd`가 `InputRouter.gd`, `SwipeDetector.gd`(타입 참조 없음이 이상적) 외에는 비어 있어야 한다.
- 테스트: `test_swipe.gd`.

### M3. 턴 상태 머신
- `TurnManager.gd` (6장). `SPAWNING`·`CHECK_GAMEOVER`는 즉시 통과.
- UI에 임시 디버그 라벨: `state`, `gravity`, `turn_index`, settle 경과. M9에서 DebugOverlay로 흡수.
- 강제 안정 발생 시 `push_warning`.

### M4. 구체 생성
- `Spawner.gd` (5.9, 11.3). `init_rng(Config.data.rng_seed)`, 실제 시드를 디버그 라벨에 표시.
- `Hud`에 다음 구체 미리보기 (`OrbVisual` 재사용).
- M1 테스트 구체·임시 RNG·`debug_test_orb_count` 삭제. 초기 구체 `initial_orb_count`개는 Spawner RNG로 보드 하단 절반에 배치.
- 테스트: `test_spawner.gd`.

### M5. 합체 규칙
- `ReactionRules.gd`(MERGE, MAX_CLEAR만), `CollisionResolver.gd`(7.1~7.2), Orb의 `contact_monitor`·`generation`·`consumed`, Board의 `orb_contact`.
- `TurnManager` settle 루프에 `flush()` 연결, 연쇄 갱신. 디버그 라벨에 턴 연쇄 수.
- 테스트: `test_rules.gd`, `scenarios/test_merge_scenario.gd`.

### M5+. 턴 소요 시간 튜닝 (M5 병합 직후, 별도 인박스 항목)
M4 검수(2026-09-28)에서 발견. 합체가 없는 M4 상태에서 **이동·생성 settle 단계 대부분이 `max_settle_time`(3초) 강제 안정**으로 끝났다.
- 원인: GodotPhysics2D에는 구름 저항이 없다. 벽에 붙은 구체와 쌓인 더미가 벽을 따라 30~100px/s로 계속 굴러 퍼져 `stable_linear_speed`(12) 아래로 내려가지 않는다. 240Hz에서 틱당 중력 속도 증가(2400/240 = 10px/s)도 임계값 12에 가깝다.
- 스크래치 측정 (8시드 × 6턴 = 96단계, 레벨1 더미 누적 상태):

| 감쇠 lin/ang | 마찰 | 임계 v/ω | 강제 안정 | 단계 평균 |
|---|---:|---|---:|---:|
| 0.1 / 1 (현재) | 0.3 | 12 / 1 | 83/96 | 2.81초 |
| 1 / 10 | 0.6 | 30 / 3 | 17/96 | 2.26초 |
| 1 / 30 | 0.6 | 30 / 3 | 22/96 | 2.12초 |
| 2 / 30 | 0.9 | 30 / 3 | 22/96 | 2.12초 |

- 할 일: 합체가 들어간 상태에서 다시 측정한다. **턴 소요 시간**(스와이프 → 입력 재개)과 **강제 안정 비율**을 시나리오 테스트 지표로 추가하고, 감쇠·마찰·`gravity_strength`·`stable_*`를 함께 조정한다. 목표값은 측정 후 Claude가 정한다. 물리 회귀(관통 ≤ 10px)를 유지한다.
- 이 항목 전까지 시나리오 테스트의 강제 안정 경고는 **기지의 문제**로 취급한다. "명세 동작"이 아니다.
- 기획서 0.2로 생성이 턴 시작으로 옮겨져 settle 단계가 턴당 1회로 줄었다. 위 표는 변경 전(이동·생성 2단계) 측정값이다.
- **M5 병합 후 재측정 (2026-09-28, Claude 스크래치, 6시드 × 20턴 = 120턴, 합체 포함, 턴 시간 = 스와이프 → `WAITING_INPUT`)**:

| 설정 | 강제 안정 | 평균 | p50 |
|---|---:|---:|---:|
| 현재 기본값 | 115/120 | 2.97초 | 3.00초 |
| 감쇠 1/30, 마찰 0.6, 임계 30/3 | 46/120 | 2.54초 | 2.63초 |
| 위 + 임계 120/5 | 13/120 | 2.13초 | 2.08초 |

- 진단: 측정 속도와 실제 이동 거리가 일치한다 (떨림이 아니라 **진짜 구름**). 구체 2개뿐인 판에서도 바닥의 공이 순수 구름(ω = v/r)으로 2.5초 뒤 40~150px/s. 더미 위 공이 굴러 떨어져 벽을 따라 반대 모서리까지 가고 튕겨 돌아온다.
- 저속 제동(접촉 중 & 속도 < 120px/s일 때 감쇠 10)은 적용되면 효과가 크다 (2.5초 시점 대부분 0.4~5px/s). 남는 경우는 제동 기준보다 빠르게 벽을 따라 구르는 공이다.
- 결론: **구름 저항**이 필요하다. 접촉 중인 구체의 속도 중 **중력에 수직인 성분**에만 일정 감속을 건다 (낙하 속도는 유지). 필요하면 저속 제동을 함께 쓴다. 인박스 #8.
- **#8 결과 (2026-09-29)**: 구름 저항은 속도 대입이 아니라 **힘·토크**로 건다 (속도 대입은 솔버 보정을 지워 관통 12px·이탈 발생). 12조합 스윕 후 기본값 `rolling_resistance 1.0`, 저속 제동 없음, 임계 30/3 지정 → 120턴 강제 0, p50 1.73초, p90 2.05초. 관통 기준 10 → 12px.
- **알려진 위험 — 물리 여유 부족**: 저항이 클수록 관통이 늘고(10~16px), 12조합 중 4개에서 20턴 중 이탈 1건이 났다. 지정 조합은 0건이지만 여유가 작다. 후속 후보: 관통 안전 보정(중심이 보드 밖이면 안쪽으로 되돌림), 벽 CCD·충돌 여유, `gravity_strength` 하향과 턴 시간 재측정. M9 전 별도 항목으로 다룬다.
- **최종 결론 (2026-09-29, 사용자 결정)**: 구름 저항 방식은 폐기한다. 바닥 한정으로 바꾸자 시간 개선이 거의 사라졌고(p50 2.2~2.4초), 저항 0에서도 20턴 회귀에 25px 초과 관통(안전장치 발동)이 있음이 드러났다 — 관통은 구름 저항과 별개인 기존 물리 약점이다. 두 문제를 분리한다:
  - **턴 시간 → 규칙으로 해결**: 기획서 0.3, `max_settle_time` 1.5초 상한. 움직임이 남아도 턴을 끝낸다. `rolling_resistance` 0, 임계 30/3 유지
  - **물리 안정성 → 별도 항목**: 이탈 안전장치(`escape_guard_depth` 25px)는 실제 플레이 보호막으로 유지. 관통 원인 조사는 후속 항목
- **#9 결과 (2026-09-29)**: 관통 원인은 새 구체가 기존 구체와 겹친 채 최종 크기로 나타나는 것 (안전장치 발동 전부가 `spawn_orb` 1~2프레임 뒤). **점진 성장** 도입 — `grow_duration 0.06`, `grow_start_ratio 0.3`. 120턴 안전장치 7 → 0, 최대 관통 79 → 13.6px. 연속 턴 관통 기준 16px, 물리 22시드·겹침 12px.
- **유령 상태 채택 (2026-09-29, 사용자 결정, 기획서 0.4)**: 새 구체는 겹침이 풀릴 때까지 다른 구체와 충돌하지 않는다. 아래 "엔진 발산"의 근본 대책. 인박스 #11.
  - #11 구현 시 사용자 승인으로 추가: 유령 타임아웃 시 유령 구체를 겹침이 가장 적은 가까운 위치로 옮기고 같은 프레임 기존 구체를 벽 안쪽으로 복구, 그리고 전역 사전 벽 복구(`wall_penetration_limit`). 모두 `PhysicsDirectBodyState2D`로 적용한다. 결과: 120턴 안전장치 0, 관통 8~12px, 사전 복구 발동 0.
- **알려진 위험 — 엔진 발산**: 새 구체 중심이 큰 구체 **내부**에 생기고 그 구체가 또 다른 구체와 맞닿은 3체 상태에서 GodotPhysics2D가 좌표를 발산시킨 사례가 있다 (비채택 조합 `0.20/0.3`, 속도는 정상인데 위치만 10^10px). 채택값에서는 미관측. 발산해도 안전장치가 보드 안으로 되돌리며, 모든 시나리오에 위치·속도 상한 assert가 있다. 근본 대책 후보(사용자 결정 필요 — 기획서 0.2 "빈자리와 무관한 생성"과 관련): 생성 직후 구체끼리 충돌을 끈 "유령 상태"로 두었다가 겹침이 풀리면 켜기, 또는 중심이 다른 구체 내부면 생성선 위에서 가장 가까운 비내부 지점으로 옮기기.

### M6. 상극 소멸
- `opposite_pairs`, `annihilation_rule`, `is_opposite` 추가. `ReactionRules`에 ANNIHILATE (5.8 표 전체).
- `sweep_resting_contacts` (7.3).
- 규칙 즉시 전환 확인용 임시 키(디버그 빌드 한정, `InputRouter` 경유)를 둬도 된다. M9 패널로 대체.
- 테스트: `test_rules.gd` 확장.

### M7. 게임오버와 점수
- `ScoreManager.gd` (5.10, 8.2), `save.cfg`.
- 게임오버·경고는 **보류** (11.2·11.4). 조건이 정해지기 전까지 M7은 점수·최고 점수 저장·재시작(R키)까지만 한다.
- `GameOverPanel`: 조건 확정 후. 재시작은 R키(`InputRouter.restart_requested`)로 `Main.restart()` 호출.
- 재시작: `get_tree().reload_current_scene()`. 설정은 `Config` 오토로드에 남아 유지된다.
- 테스트: `test_score.gd`.

### M8. 피드백과 UI
- `Effects.gd`가 `reaction_applied`, `gravity_changed`, `warning_changed`, `chain_changed`를 구독.
  - 합체: 결과 Orb의 `Visual.scale` 트윈 0.8 → `merge_pop_scale` → 1.0
  - 소멸·최대 합체: `CPUParticles2D` one-shot 파편. 합체와 시각적으로 확실히 다를 것
  - 연쇄(chain ≥ 2): "n연쇄" 라벨 팝업, 히트스톱(11.8), 효과음 `pitch_scale = 1 + (chain − 1) × chain_pitch_step`
  - 중력 전환: 카메라 기울기(11.9), 중력 방향 벽 강조(Frame), 하단 화살표 회전
  - 경고: 해당 벽 붉게 점멸 (Frame)
- `OrbVisual` 문양: 빨강 ▲, 파랑 ●(안쪽 작은 원), 초록 ■, 노랑 ◆. 흰색 반투명, `draw_colored_polygon`/`draw_circle`로 그린다 (폰트 의존 없음).
- 임시 효과음: `assets/sfx/`의 짧은 `.wav` (합체음과 소멸음은 달라야 함). 직접 생성 가능하면 `AudioStreamWAV` 코드 생성도 허용.
- 연출은 **물리 상태를 바꾸지 않는다** (Visual·카메라·파티클·UI만).

### M9. 디버그·밸런스 도구
- `DebugOverlay.tscn`은 `Main._ready`에서 `OS.is_debug_build()`일 때만 인스턴스화. `process_mode = PROCESS_MODE_ALWAYS`. 기존 임시 디버그 라벨 흡수.
- 표시: 상태, 구체 수, 턴 연쇄, 시드, FPS, 턴 수.
- 조작: 색·레벨 선택 후 보드 클릭 → 구체 생성(`InputRouter.debug_click`), 보드 초기화, 시드 입력 후 재시작, 스텝 모드.
  - 스텝 모드: 켜면 `TurnManager`가 상태 전이마다 `get_tree().paused = true`로 멈추고, N(`debug_step_requested`)으로 다음 전이까지 진행.
- 토글: 같은 방향 스와이프, 소멸 A/B/C, 생성 위치 모드. 슬라이더: 마찰, 반발, 반지름 증가율, 보드 크기, 중력 세기.
  - 반지름 증가율·보드 크기는 "보드 초기화" 시 반영. 마찰·반발·중력은 즉시 모든 Orb에 재적용.
- `PlayLogger.gd`: 게임오버 시 `playlog.csv`에 한 줄 append.
- 완료 확인: 기획서 7장 미정 사항 6개 모두 패널에서 변경 가능.

### M10. 모바일 포팅
- `export_presets.cfg` (Android). 키스토어 등 민감정보는 커밋하지 않는다.
- 세이프 영역: `DisplayServer.get_display_safe_area()`로 HUD 여백 조정.
- `Haptics.gd`: 스와이프 확정 시 `Input.vibrate_handheld(vibration_ms)` (설정 on일 때).
- `NOTIFICATION_APPLICATION_PAUSED` / `NOTIFICATION_APPLICATION_FOCUS_OUT` → 일시정지 패널, 복귀 시 이어하기.
- 실기기 재조정은 Codex가 측정값·기기명을 회신(`docs/jeongmo_codex_to_claude.md`)에 제안값으로 올리고, `default_config.tres` 반영은 Claude가 한다.

---

## 12-S. 스파이크: Jolt 3D + 평면 고정 (2026-10-02, 사용자 결정)

**목적**: ① 고밀도 물리 안정성 (Godot 2D 물리는 보정 장치 6겹으로 버티는 중) ② 화면·조작감 (입체 구슬, 기울어지는 보드). 실험 브랜치 `spike-jolt-3d`에서 진행하고, 결과를 보고 채택 여부를 정한다. `main`에는 결정 전까지 병합하지 않는다.

**구성**
- 물리: Godot 4.4+ 내장 **Jolt** (`physics/3d/physics_engine = "Jolt Physics"`). 구체는 `RigidBody3D` + 구 충돌체. **게임 평면은 XY**, `axis_lock_linear_z = true`, `axis_lock_angular_x/y = true` (Z축 회전만 허용 — 굴러가는 모습 유지)
- 단위: **1m = 100px** (보드 9.6m, L1 반지름 0.25m, 중력 1800px/s² → 18m/s²). 설정값(`GameConfig`)은 px 단위 그대로 두고 3D 쪽에서 환산한다
- 벽: 보드 4변 `StaticBody3D` 박스 + 앞뒤 투명 판(Z 잠금 보조, 필요 시)
- 화면: 원근 카메라가 보드를 정면에서 보고, 스와이프 시 **보드(시각 노드)가 중력 방향으로 살짝 기울어지는** 연출 (물리 평면은 고정). 구슬은 색 재질 + 간단한 조명·그림자. HUD·입력은 기존 2D 그대로 (`CanvasLayer`)
- **규칙·로직 재사용**: `TurnManager`·`Spawner`·`CollisionResolver`·`ReactionRules`·`ScoreManager`·`InputRouter`는 그대로 쓴다. `Board`/`Orb`와 같은 공개 API를 가진 `Board3D`/`Orb3D`를 만들어 위치·속도는 **평면 Vector2로 노출**한다 (코어가 읽는 `linear_velocity`·`angular_velocity`·`position` 의미를 유지할 어댑터)
- **보정 장치는 기본 끔**: 유령·점진 성장·타임아웃 보정·사전 벽 복구·안전장치 없이 먼저 측정한다. 게임 규칙인 빈자리 생성·입구 대기는 유지 (규칙이므로)

**비교 지표** (#17·#18과 같은 측정 경로, 시드 101~112, 게임오버 또는 400턴): 점유율 구간별 관통·이탈·발산, 레벨별 반경 미만 이동(잼), 게임오버 턴·점유율, 프레임당 물리 시간(ms), **결정성**(같은 시드 2회 실행 시 턴별 구체 상태 일치 여부), 물리 틱 60/120/240 비교

## 12-J. Jolt 3D 채택 (2026-10-03, 사용자 결정)

스파이크 #19 결과로 **물리 엔진을 Jolt 3D(평면 고정)로, 표현을 3D로** 바꾼다. 게임 규칙·평면 좌표(px)·설정값은 그대로다.

**채택 근거 (#19 2차, 120Hz, 12시드 게임오버까지)**: 보정 장치 없이 이탈·발산 0, 같은 기기 독립 프로세스 2회 120턴 상태 해시 일치(worker 1 + 접촉 쌍 ID 정렬), 프레임당 물리 0.40ms(2D 0.20ms — 1차의 19ms는 `--fixed-fps` 장시간 실행의 타이머 측정 오류), 카메라 FOV 25°로 세로 화면에 보드 전체. 남은 과제: 벽 침투 최대 19.1px, 턴 끝 쌍 겹침 최대 57.6px(주로 합체 직후 1~3프레임).

**확정 설정** (스파이크 값)
| 키 | 값 |
|---|---|
| `physics/3d/physics_engine` | Jolt Physics |
| `physics/jolt_physics_3d/simulation/position_steps` | 4 (기본 2) |
| `physics/jolt_physics_3d/simulation/velocity_steps` | 10 |
| `physics/jolt_physics_3d/simulation/baumgarte_stabilization_factor` | 0.2 |
| `physics/jolt_physics_3d/simulation/penetration_slop` | 0.02 |
| `physics/3d/run_on_separate_thread` | false |
| `threading/worker_pool/max_threads` | 1 (결정성. **전역 설정**이라 리소스 로딩 등 다른 스레드 작업에도 영향 — M10에서 재평가) |
| 물리 틱 | 120 (60Hz는 #20에서 재측정) |
| 단위 | 1m = 100px. 평면 XY, `axis_lock_linear_z`, `axis_lock_angular_x/y` |
| 카메라 | 원근 FOV 25°, z = 42m |

**통합 구조 (#20)**
- 코어(`TurnManager`·`CollisionResolver`·`ScoreManager`·`Spawner`·`Hud`)가 특정 노드 타입(`Orb`/`Orb3D`)에 묶이지 않게 한다. 코어가 쓰는 구체 API: `color`, `level`, `generation`, `consumed`, 평면 `position: Vector2`(px), `linear_velocity: Vector2`(px/s), `angular_velocity: float`, `get_radius()`, 유령·입구 대기 상태. 보드 API: §5.3 + 빈자리·입구 대기. **하나의 코어 경로**로 2D·3D 보드를 모두 돌릴 수 있게 하고(덕 타이핑 또는 공통 베이스), 스파이크의 `TurnManager3D`·`Hud3D` 등 복사본은 제거
- 메인 씬은 3D. 2D 씬은 회귀 비교가 끝날 때까지 유지 (`scenes/Main2D.tscn`으로 이름 변경 가능)
- 보정 장치: 3D 기본은 **합체·규칙 C 잔존 결과에만 유령**(겹침 풀릴 때까지 통과) 적용을 시험. 점진 성장·타임아웃 보정·사전 벽 복구·안전장치는 3D에서 기본 끔, 측정 후 필요한 것만 켠다
- 2D 물리·보정 장치 코드 정리는 3D 회귀가 안정된 뒤 별도 항목
- **#21 이후 기준**: 질량 지수 2로 바닥 압력이 커져 연속 턴 벽 침투가 약 25px. 연속 턴 벽 한도 28px (22시드 14 / 16px 유지). position steps 6·8은 일관된 개선이 없어 4 유지
- **#58 이후 기준** (중력 3600): 22시드 벽/쌍 20/22px, 2D 호환 22시드 벽 14px, 연속·장시간 벽/쌍 34/68px, 이탈·발산 0 — §12-B.7
- **표시 위치 보정** (#39에서 구현, `Orb3D._render_clamp_enabled`): 물리 위치는 그대로 두고, 렌더링할 때만 구슬 중심을 보드 안쪽 `half − r`로 제한해 벽 박힘이 보이지 않게 한다 (게임 로직·측정은 물리 위치 기준)

## 12-B. 스파이크: 타임어택 모드 BLITZ (기획서 0.10 — #31, 2026-10-05 사용자 결정)

턴제와 **별도 모드**로 실시간 타임어택을 만들어 둘 다 플레이해 보고 메인을 고른다. 목표 경험: **빠르게 손을 움직일수록 고득점** (참고: 비주얼드 블리츠). 턴제 코드·기본 동작은 그대로 둔다.

**모드 전환**
- `game_mode: GameMode { TURN, BLITZ }` (기본 TURN). 실행 인자 `--mode=blitz`, 디버그 키 **F4**(모드 전환 후 재시작, M9 디버그 패널이 대체할 때까지 TEMP)
- BLITZ에서는 `TurnManager` 대신 `BlitzManager`가 흐름을 맡는다. `CollisionResolver.flush(delta)`를 매 물리 프레임 호출하는 것, 반응 흐름 `reaction_applied → (모드 매니저).on_reaction → reaction_ready → ScoreManager`, 콤보 단일 출처(#24)는 같다. HUD·DebugHud·결과 패널은 모드 매니저의 같은 이름 신호·필드에 붙는다 (덕 타이핑)

**흐름**
| 단계 | 내용 |
|---|---|
| 시작 | 초기 구체는 턴제와 같다 (`initial_orb_count`). 타이머 `blitz_duration` **90초** 시작 |
| 진행 | **입력 잠금 없음**. 스와이프 즉시 중력 전환(굴러가는 중에도). 같은 방향 스와이프는 무시. 연타 방지 `blitz_swipe_cooldown` 0.12초. 보드 기울기 연출은 턴제와 같다 |
| 생성 | 스와이프와 무관하게 `blitz_spawn_interval`(0.5초)마다 1개, 현재 중력의 반대 벽에서. 입구 대기 구체가 있으면 그 틱은 건너뛴다 (쌓이지 않음). NEXT/THEN은 다음 생성 2개. 레벨 확률 `blitz_spawn_level_weights` |
| 종료 | 남은 시간 0 → 입력 잠금·생성 정지 → **피날레** → 결과 패널. 입구 막힘 게임오버는 없다 (판이 차면 반응이 줄어드는 것이 벌) |

**스피드 콤보·피버**
- 콤보: 반응(MERGE·MAX_CLEAR·BLAST)이 직전 반응 후 `blitz_combo_window`(1.5초) 안에 일어나면 `combo += 1`, 아니면 1부터 다시. 반응 없이 창이 지나면 0. 최대 콤보는 판 전체
- 콤보 배수 = `min(1 + blitz_combo_step × (combo − 1), blitz_combo_max_multiplier)` (가안 0.2 / ×5). 턴제의 2^(n−1)은 실시간 콤보 수에서 폭주하므로 쓰지 않는다. 위험 배수(§8.2)는 그대로
- **피버**: 콤보가 `blitz_fever_combo`(8)에 닿으면 `blitz_fever_duration`(6초) 동안 모든 반응 점수 ×`blitz_fever_multiplier`(2). 보드 프레임 주황 발광(임시). 피버 중 콤보 8 재도달은 시간 갱신만
- 반응 딕셔너리에 `combo`, `combo_multiplier`, `fever` 를 싣고 `ScoreManager`는 그 값을 쓴다 (모드별 배수 계산은 모드 매니저 한 곳)

**시간 보너스** (남은 시간에 더함, 화면에 `+3s` 표시)
- BLAST `blitz_time_bonus_blast` +3초, MAX_CLEAR `blitz_time_bonus_jackpot` +5초, 콤보가 10의 배수에 닿을 때마다 `blitz_time_bonus_combo10` +2초

**대폭발 레벨**: 90초 동안 들어오는 구체는 약 180개(색당 약 45개)라 L6(L1 32개 분량)은 거의 못 만든다. BLITZ에서는 `blitz_blast_min_level`(가안 **4**)을 쓴다 (턴제는 `blast_min_level` 6, #30). 깜빡임도 같은 기준 → #62: L6 시험 후 **두 모드 모두 L4로 통일** (§12-B.10)

**피날레 (Last Hurrah)**: 시간 종료 후 폭발 가능 구체를 큰 레벨부터 `blitz_finale_interval`(0.3초) 간격으로 **하나씩** 터뜨린다 — 그 구체만 제거 + 전역 밀어내기(§7.7과 같은 Δv) + 점수 `score_for_level(L) × blast_score_factor`(배수 없음). 밀려서 생긴 반응은 콤보·피버 규칙대로 점수. 폭발 가능 구체가 없고 마지막 반응 후 1.5초(상한 5초)가 지나면 결과 패널 `TIME UP` — 점수, 최고 점수(**BLITZ 전용 저장 키**), 최대 콤보, 대폭발 수, 피버 횟수

**HUD**: 남은 시간(큰 숫자, 10초 이하 빨강), `COMBO n (x1.4)`, 피버 표시, 시간 보너스 팝업. 턴 수 표시는 숨김

**새 필드 (가안, 스파이크 측정·플레이로 조정)**
| 필드 | 가안 |
|---|---|
| `game_mode` | TURN |
| `blitz_duration` | 90.0 |
| `blitz_swipe_cooldown` | 0.12 |
| `blitz_spawn_interval` | 0.5 |
| `blitz_spawn_level_weights` | [0.7, 0.25, 0.05] |
| `blitz_combo_window` | 1.5 |
| `blitz_combo_step` / `blitz_combo_max_multiplier` | 0.2 / 5.0 |
| `blitz_fever_combo` / `blitz_fever_duration` / `blitz_fever_multiplier` | 8 / 6.0 / 2.0 |
| `blitz_time_bonus_blast` / `_jackpot` / `_combo10` | 3.0 / 5.0 / 2.0 |
| `blitz_blast_min_level` | 4 |
| `blitz_finale_interval` | 0.3 |

**측정 — 이 모드의 전제 검증**: 자동 입력 봇이 `blitz_bot_interval`마다 무작위(직전과 다른) 방향으로 스와이프. **0.3 / 0.6 / 1.2초** 3조건 × 시드 101~112. 보고: 점수 분포, 반응 수, 최대 콤보, 피버 횟수·누적 시간, BLAST 수, 시간 보너스 합·실제 플레이 시간, 점유율 시계열(10초 단위), 첫 반응까지 시간, 피날레 점수 비중, wall/pair·이탈·발산(빠른 중력 전환에서의 물리 안정성). **빠른 손일수록 점수가 뚜렷하게 높아야 한다** — 아니면 전제가 성립하지 않으므로 `상태: 질문`으로 보고

### 12-B.2 보완: 리필·스피드 체인·시간 보너스 축소 (기획서 0.10.1 — #32)
#31 측정에서 **느린 봇(1.2초)이 빠른 봇(0.3초)보다 점수가 9.6% 높았다**. 원인: ① 생성이 고정 간격이라 손이 빨라도 재료가 늘지 않음 ② 물리가 저절로 반응을 이어 1.5초 콤보가 거의 끊기지 않음(최대 콤보 p50 41~58, 피버가 플레이 시간의 약 45%) ③ 시간 보너스 과다(90초 판이 p50 273~297초). 비주얼드 블리츠처럼 **치운 만큼 채워지고, 빠르고 정확한 입력이 배수를 올리도록** 바꾼다.

**리필**
- 시작: 판을 `blitz_initial_occupancy`(0.35)까지 무작위 빈자리에 채운다 (레벨은 `blitz_spawn_level_weights`, 겹치지 않게). 그다음 `READY`(`blitz_ready_time` 1.5초, 입력 잠금·물리 진행) → `GO`에서 타이머 시작
- 생성 간격: 점유율이 `blitz_target_occupancy`(0.40) **미만이면** `blitz_refill_interval`(0.15초), 이상이면 `blitz_spawn_interval`(0.5 → **0.8초**). 많이 치울수록 빨리 채워진다. 입구 대기 시 건너뜀은 그대로

**스피드 체인** (#31의 1.5초 반응 콤보를 대체)
- 받아들여진 스와이프마다 `blitz_chain_window`(1.0초) 창을 연다. 창 안에 반응이 하나라도 나오면 그 스와이프는 **생산적** → `chain += 1` (스와이프당 1회). 창이 반응 없이 끝나면 `chain = 0`
- 마지막 스와이프 후 `blitz_chain_idle`(2.0초) 동안 스와이프가 없으면 `chain = 0` (손을 멈추면 끊김)
- 배수 = `min(1 + blitz_chain_step × chain, blitz_chain_max_multiplier)` (0.25 / ×5). **그 순간의 배수를 모든 반응 점수에 적용** (스와이프 없이 일어난 반응 포함). 위험 배수 그대로
- **피버**: `chain`이 `blitz_fever_chain`의 배수에 닿을 때마다 `blitz_fever_duration`로 시작·갱신, 점수 ×2. **#51 (2026-10-09 사용자 결정): 6 → 8** (8, 16, 24 …) — #36 측정에서 조준 플레이 시간의 49%가 피버(목표 15~30%)
- HUD `CHAIN 4 (x2.0)`, 결과 패널·디버그는 `MAX CHAIN`. #31의 반응 콤보 필드(`blitz_combo_*`, `blitz_fever_combo`)는 제거
- 반응 딕셔너리에 `chain`, `combo_multiplier`(체인 배수), `fever`를 싣는다 (`combo`는 `chain`과 같은 값으로 채워 HUD·점수 경로 호환)

**시간 보너스 축소**: BLAST +1초, MAX_CLEAR +3초, 콤보 10 보너스 **삭제**. 한 판 보너스 합계 상한 `blitz_time_bonus_cap` 20초

**필드 변경**
| 필드 | 값 |
|---|---|
| `blitz_spawn_interval` | 0.5 → **0.8** |
| 새 `blitz_initial_occupancy` / `blitz_target_occupancy` / `blitz_refill_interval` | 0.35 / 0.40 / 0.15 |
| 새 `blitz_ready_time` | 1.5 |
| 새 `blitz_chain_window` / `blitz_chain_idle` | 1.0 / 2.0 |
| 새 `blitz_chain_step` / `blitz_chain_max_multiplier` | 0.25 / 5.0 |
| 새 `blitz_fever_chain` | 6 → **8** (#51) |
| `blitz_fever_duration` | 6.0 → 5.0 → 1.2 (#32 측정 조정) → **3.0** (#33, 1.2초는 체감이 거의 없음) |
| `blitz_time_bonus_blast` / `_jackpot` | 3.0 / 5.0 → **1.0 / 3.0** |
| 새 `blitz_time_bonus_cap` | 20.0 |
| 제거 `blitz_combo_window`, `blitz_combo_step`, `blitz_combo_max_multiplier`, `blitz_fever_combo`, `blitz_time_bonus_combo10` | |

**측정 — 숙련 대리 봇 추가**: 무작위 봇은 "연타"만 재므로 **휴리스틱 봇**을 추가한다. 스와이프 시점마다 현재 중력이 아닌 3방향 각각에 대해, 반응 가능한 쌍(같은 색·같은 레벨, BLITZ BLAST 쌍) 중 중심을 잇는 방향이 그 방향과 `|cos| ≥ 0.8`이고 중심 거리 ≤ 두 반지름 합 × 3인 쌍의 수를 세어 최대 방향을 고른다 (동점은 봇 RNG). 조건: **휴리스틱 0.3 / 0.6 / 1.2초, 무작위 0.3 / 1.2초** × 시드 101~112. 보고: #31 표 항목 + 체인 분포·최대 체인·생산적 스와이프 비율, 피버 누적 비율(플레이 시간 대비), 시간 보너스 합·실제 플레이 시간, 리필 생성 수, 점유율 시계열

**#32 결과 (2026-10-05)**: 실제 플레이 p50 110초(④ 충족), 무작위 연타 이득 없음(③ 충족), 0.6·1.2초에서 휴리스틱 > 무작위. 그러나 휴리스틱 0.3초가 가장 낮음(50,501 vs 0.6초 77,157) — 반응 하나가 가장 최근 스와이프 하나만 생산적으로 인정해 1초 창 안에 겹친 스와이프가 헛스와이프가 됨. 물리가 초당 4~5회 저절로 반응을 만들어 반응만으로 숙련을 가리기 어렵다. **사용자 결정: 봇 기준 추적은 멈추고 직접 플레이로 판단** (체인 귀속 규칙 유지)

**판정 기준**: ① 휴리스틱 0.3 > 0.6 > 1.2 (빠르고 정확할수록 높음) ② 휴리스틱 > 같은 간격 무작위 ③ 무작위 0.3이 무작위 1.2보다 크게 높지 않음 (연타 무이득) ④ 실제 플레이 시간 p50 90~110초 ⑤ 피버 비율 15~30%. 수치 조정이 필요하면 가안을 바꾼 추가 조건으로 1회 재측정까지 허용, 그 뒤 `상태: 질문`

### 12-B.3 스와이프마다 생성 (기획서 0.10.2 — #33)
사용자 요청 (2026-10-05): "NEXT 구슬이 무조건 시간으로 나오는데, 방향을 입력할 때마다로 바꿔 달라". 생성이 손 속도에 묶이므로 **빠른 손 = 더 많은 재료 = 더 많은 점수 기회**, 대신 함부로 스와이프하면 판이 찬다.

- 새 필드 `blitz_spawn_on_swipe` (bool, 기본 **true**). true면 시간 생성(§12-B·12-B.2의 `blitz_spawn_interval`·`blitz_refill_interval`)을 끄고, **받아들여진 스와이프마다**(쿨다운·같은 방향으로 무시된 입력 제외) NEXT 묶음(1개)을 **새 중력의 반대 벽**에서 생성한다 — 턴제의 스와이프 순간 생성(§6)과 같은 `Spawner.try_spawn` 경로. NEXT/THEN 승격도 턴제와 같다
- 입구 대기 구체가 있으면 그 스와이프는 중력만 바꾸고 생성은 건너뛴다 (NEXT는 소비하지 않고 유지)
- READY 동안·시간 종료 후(피날레)에는 생성하지 않는다. 시작 35% 채움(`blitz_initial_occupancy`)은 그대로
- `blitz_spawn_on_swipe = false`면 #32의 시간·리필 생성과 같다 (비교용). 리필 필드는 지우지 않는다
- 스피드 체인·피버·시간 보너스 규칙은 그대로

### 12-B.4 BLITZ 6색 (기획서 0.10.3 — #34)
사용자 (2026-10-06): "블리츠 모드로 한다면 색이 4가지인 게 너무 쉬워진다". 4색은 아무 두 구체가 닿아도 같은 색일 확률이 25%라, 35~40% 찬 판에서 물리가 초당 4~5회 저절로 합체를 만든다 (#32·#33: 무작위 연타의 생산적 스와이프 75%, 연타 점수가 조준의 2.5배). 색을 늘려 우연한 합체를 줄이고 **조준해야 터지는** 판으로 만든다. **턴제는 4색 그대로**.

- `OrbTypes.OrbColor`에 **PURPLE**(4), **CYAN**(5)을 뒤에 추가한다 (기존 0~3 번호 불변)
- `color_display`에 보라 `#A35CF0`, 청록 `#22C7D9` 추가. 3D 머티리얼·HUD 미리보기·디버그가 같은 표를 쓴다
- 색별 합체 효과(§7.6): 새 두 색은 **기본 충격파** — `shock_color_modes` [PUSH, PULL, SHAKE, LIFT, **PUSH, PUSH**], `shock_color_impulse_scale` [1.5, 0.8, 0.0, 1.0, **1.0, 1.0**], `shock_color_radius_factor` [3.0, 3.0, 0.0, 3.0, **2.5, 2.5**] (§7.4 수치와 같음)
- 생성 색 확률: 턴제 `spawn_color_weights`는 **[1, 1, 1, 1, 0, 0]** — 턴제 생성 순서는 **시드별로 이전과 완전히 같아야 한다**. BLITZ는 새 필드 `blitz_spawn_color_weights` **[1, 1, 1, 1, 1, 1]**을 생성·시작 채움 모두에 쓴다
- 색 개수를 4로 가정한 코드(배열 길이·`range(4)`·색 순환 등)가 남지 않게 한다. 휴리스틱 봇도 6색에서 그대로 동작
- 색각 문양(M8)을 넣을 때 보라 ★, 청록 ✚로 한다 (기존 ▲ ● ■ ◆)

### 12-B.5 없어진 만큼 보충 (기획서 0.10.5 — #36)
사용자 (2026-10-06): "블리츠 모드일 때는 한 번에 한 개의 공만 들어가는 게 아니라, 없어지는 만큼 보충될 수 있도록 해야 할 것 같다". #33의 스와이프당 1개로는 합체·대폭발로 줄어든 만큼이 돌아오지 않아 판이 비어 간다 (#33 4색 조준 종료 점유율 7~10%, #34 6색 조준 23%).

- **보충 빚** `refill_debt`: RUNNING 중 반응마다 `(사라진 구체 수 − 새로 생긴 구체 수)`를 더한다 — MERGE +1 (2개 → 1개), BLAST +2, MAX_CLEAR +2. 피날레 폭발은 더하지 않는다 (생성이 멈춘 뒤라)
- **받아들여진 스와이프마다** `n = min(max(blitz_min_spawn_per_swipe, refill_debt), blitz_max_spawn_per_swipe)`개를 **한 묶음으로** 새 중력의 반대 벽에서 생성하고 `refill_debt = max(refill_debt − n, 0)`. 가안: 최소 **1**, 최대 **8** (넘는 빚은 다음 스와이프로 넘어감)
  - 줄어든 게 없는 헛스와이프는 지금처럼 1개 → 연타하면 판이 차는 벌칙 유지
  - 잘 터뜨린 뒤의 스와이프는 없어진 만큼 한꺼번에 쏟아져 들어온다 (기울이기 손맛)
- 묶음 배치는 턴제 다중 생성과 같은 경로 (`Spawner.try_spawn`의 빈자리 탐색, 자리가 없으면 입구 대기). 입구 대기 구체가 있으면 그 스와이프는 생성하지 않고 **빚은 그대로 유지**
- **후보 순서**: 후보는 한 줄로 뽑아 순서대로 소비한다 — 묶음 크기가 달라도 같은 시드면 같은 순서
- **미리보기**: NEXT = 다음 스와이프에 들어올 구체들(최대 5개 표시, 더 많으면 `×n` 개수 표시), THEN = 그다음 1개. 빚이 바뀔 때마다 갱신
- 시간 생성 경로(`blitz_spawn_on_swipe = false`)와 턴제는 그대로
- 새 필드: `blitz_min_spawn_per_swipe` 1, `blitz_max_spawn_per_swipe` 8. 시작 채움 35%는 유지 (측정 후 조정)

**#36 측정 → 목표 밀도 보충으로 교체 (2026-10-07 사용자 결정)**: 위 개수 기준 빚은 판을 꽉 채웠다 — 6색 조준 0.6초에서 점유율 40초 74% → 끝 81%, 반응 220 → 126, BLAST 22 → 10, 입구 막힘 70회. 합체하면 구체가 커지는데 개수만 되돌려 놓으니 면적이 늘어난다 (L1+L1 → L2 + 보충 L1 = 면적 약 1.8배). 그래서 **개수가 아니라 판 밀도를 기준**으로 채운다:
- 받아들여진 스와이프마다 현재 점유율 `p`(위험 배수와 같은 최종 반지름 기준)에서 시작해, 후보를 큐 순서대로 하나씩 묶음에 넣는다 — **첫 후보는 항상** 넣고(최소 `blitz_min_spawn_per_swipe` 1), 그다음은 `p + Σ 후보 면적 ÷ 보드 면적 < blitz_target_occupancy`(0.40, #32 필드 재사용)인 동안 계속, 최대 `blitz_max_spawn_per_swipe` 8개
  - 많이 터뜨려 판이 비면 다음 스와이프에 40%까지 한꺼번에 쏟아지고, 40% 이상이면 1개 (#34와 같아 연타 벌칙 유지)
- `refill_debt`(개수 빚)는 규칙에서 뺀다 (측정용 관측값으로 남겨도 됨). 입구 대기 중인 스와이프는 생성 없음 — 다음 스와이프에서 그때 밀도로 다시 계산하므로 이월할 것이 없다
- 미리보기: NEXT = 지금 스와이프하면 들어올 묶음 (반응·생성으로 점유율이 바뀔 때 다시 계산, 최대 5개 + `×n`), THEN = 그 묶음 다음 후보 1개
- 후보 한 줄 순서 소비(시드별 같은 순서)는 그대로

### 12-B.6 BLITZ 끊김·입력 지연 개선 (기획서 0.10.11 — #57)
사용자 수동 QA (2026-10-10, Codex 경유): **BLITZ에서 끊김·입력 지연이 느껴져 조작감이 나쁘다**. Codex 코드 분석(#56 후속 회신):
- 쿨다운(0.12초) 중 스와이프는 **버려지고**(버퍼 없음), 쿨다운이 물리 `delta`로 줄어 **히트스톱(시간 0.12배, 0.07초) 중엔 거의 줄지 않아** 최대 약 0.18초까지 늘어난다
- 스와이프 한 번에 구슬 1~8개를 동기 생성하며 구슬마다 `PhysicsMaterial`·`SphereShape3D`·`SphereMesh`·`StandardMaterial3D`를 새로 만든다
- 미리보기가 스와이프 한 번에 최대 3번 다시 그려지고 매번 `OrbVisual`을 지우고 새로 만든다 (최대 18개)
- 대폭발 연출이 매번 고리·파티클·조명·섬광 노드를 새로 만든다

**결정 (Claude, 2026-10-10)**
1. **BLITZ는 히트스톱 없음** — 빠른 연속 입력이 핵심인 모드에서 전체 시간을 멈추면 흐름과 입력이 끊긴다. 대폭발의 흔들림·섬광·고리·파편·소리는 그대로. 턴제는 히트스톱 유지. 새 필드 `blitz_hitstop_enabled` = **false**
2. **입력 쿨다운은 실제 시간 기준** — 시간 배율과 무관하게 줄어든다 (어떤 연출도 입력을 늦추지 못하게). `blitz_swipe_cooldown` 0.12 → **0.08초**
3. **입력 버퍼 1칸** — 쿨다운 중 들어온 스와이프는 버리지 않고 마지막 것 하나를 저장했다가 쿨다운이 끝나는 프레임에 실행한다. 그 순간 현재 중력과 같은 방향이면 버린다. READY·피날레 중 입력은 저장하지 않는다. 새 필드 `blitz_swipe_buffer_enabled` = **true**
4. **생성 렉 제거** — 구슬 리소스 공유: 레벨별 `SphereMesh`·`SphereShape3D`, 색별 기본 머티리얼, `PhysicsMaterial` 1개. 깜빡임처럼 구슬마다 달라야 하는 값은 인스턴스 셰이더 파라미터 또는 **그 구슬만 복제(copy-on-write)**, 반지름이 바뀌는 구슬의 모양도 복제 후 변경. 턴제·BLITZ 공통
5. **셰이더·자원 예열** — 판 시작 전(READY 동안, 턴제는 첫 생성 전)에 6색 × 7레벨 구슬 머티리얼, 대폭발·색 효과·합체 파티클 머티리얼을 화면 밖에서 한 번씩 그려 **첫 사용 때 셰이더 컴파일 멈춤**이 없게
6. **미리보기**: 스와이프 한 번에 갱신 **1회**로 합치고(프레임당 1회, 더티 플래그), `OrbVisual`은 지우지 않고 재사용 (색·반지름·문양만 바꿈)
7. **대폭발 연출 풀링**: 고리·파티클·조명·섬광 노드를 미리 만들어 재사용 (#46 색 효과처럼)
8. (덧붙임, #56 검수) THEN의 `×n` 글자가 너무 작고 보드 윗선에 붙는다 → NEXT `×n`과 같은 크기 규칙의 0.8배 이상, 보드 윗선과 8px 이상 간격

**측정 (창 모드 — 실제 렌더링)**: 캡처 도구처럼 창을 띄워 BLITZ를 스크립트로 진행 — 휴리스틱 봇 0.3초 + 강제 대폭발·큰 묶음 생성 구간 포함, 시드 101~104. 보고: **고치기 전(main)과 후** 각각 프레임 시간 p50/p95/p99/최대, 16.7ms·33.3ms 넘은 프레임 수, **입력 이벤트 → 수락** 지연 p50/p95/최대, 수락 → 생성 완료, 버려진 입력 수, 첫 대폭발·첫 큰 묶음 생성 프레임 시간
- 목표: 예열 이후 **33.3ms 넘는 프레임 0**, p99 < 16.7ms (이 PC), 버려진 입력 0, 수락 지연 ≤ 쿨다운 + 1프레임
- 측정 조건 (#65부터): **수직 동기 끔** (`--disable-vsync`) — 켜면 화면 주사율(120·165Hz)에 묶여 환경마다 비교가 안 된다. 보고에 수직 동기 상태·화면 주사율을 적는다

### 12-B.7 중력 2배 (기획서 0.10.12 — #58)
사용자 (2026-10-10, #57 이후 플레이): "딜레이는 해소된 것 같다, 중력 값이 더 셌으면 좋겠다" → 선택: **두 모드 모두, 2배 (1800 → 3600)**
- `gravity_strength` 1800 → **3600**. 레벨별 배율(`gravity_level_scale` 0.1)은 그대로 — L7은 3600 × 1.6 = 5760
- **물리 안전 한도 재측정이 핵심**: 2D 시절 2400 → 1800으로 내린 이력이 있다(#17, 고밀도 벽 복구 급증). Jolt 3D·120Hz·position steps 4에서 2배 중력이 버티는지 본다 — 22시드(벽 ≤ 14 / 쌍 ≤ 16px), 연속 턴(벽 ≤ 28 / 쌍 ≤ 60px), 이탈·발산 0
- 한도를 넘으면 기본값을 억지로 맞추지 말고 넘은 지표와 **대책 후보**(Jolt position/velocity steps 상향과 프레임 비용, 최대 속도 상한, 2700으로 낮추기 등)를 적어 `상태: 질문`
- 중력에 비해 상대적으로 약해지는 값(충격파 600, 대폭발 900px/s, 초록 진동 150px/s, 노랑 역중력)은 **바꾸지 않고** 체감 변화를 지표로만 본다 (플레이 후 조정)
- **#58 결과 (Draft PR #59)**: 3600에서 이탈·발산 0, 프레임 이상 없음. 한도 초과 — 3D 22시드 벽 17.3 > 14 / 쌍 18.8 > 16px, 2D 호환 벽 12.14 > 12px, BLITZ 장시간 벽 28.7 > 28 / 쌍 60.05 > 60px. 2700도 22시드 벽 15.7px로 실패, position steps 6은 효과 미미(+10% 시간)
- **결정 (Claude, 2026-10-10): 3600 유지 + 관통 한도 재설정.** 한도는 #39 렌더링 보정(구슬 그림을 보드 안 `half − r`로 제한) **이전**에 정한 값이라, 지금 벽 관통은 화면에 보이지 않는다. 판 밖으로 나가는 **이탈 0·발산 0을 절대 기준**으로 두고 관통 한도는 측정값 위 약 15% 여유로:
  | 한도 | 이전 | 새 값 (#58~) |
  |---|---:|---:|
  | 3D 22시드 벽 / 쌍 | 14 / 16px | **20 / 22px** |
  | 2D 호환 22시드 벽 | 12px | **14px** |
  | 연속·장시간(턴제·BLITZ 러너) 벽 / 쌍 | 28 / 60px | **34 / 68px** |
  | 이탈 / 발산 | 0 / 0 | **0 / 0 (그대로)** |
- 게임 영향 관측: BLITZ **무작위 연타 점수가 조준과 거의 같아졌다** (3600: 연타 0.3초 66,371 vs 조준 0.6초 64,491 — 무작위 ÷ 조준 점수비 0.52 → **1.03**, 연타 피버 14% → 42%). 중력이 세지면 물리가 저절로 만드는 반응이 늘어 "빠르고 정확한 손" 우위가 약해진다 → 사용자 플레이 후 판단 (필요하면 체인 판정·생산적 스와이프 기준 조정)
- **#58 병합** ([PR #59](https://github.com/jeongmo-dot/gravity_orb/pull/59), `17d3f8d`): 위 한도로 래퍼 259/259. 2D 연속 턴 테스트(시드 4242 20턴, 120턴)는 3D 러너 한도와 **별개** — 3600 실측 10.07 / 16.0px라 **14 / 18px**로 되돌렸다 (#59, [PR #60](https://github.com/jeongmo-dot/gravity_orb/pull/60) `ffbf541`)

### 12-B.8 중력 레벨 차등 (기획서 0.10.13 — #60)
사용자 (2026-10-10, #58 병합 후): "중력은 되돌리거나 1.25배 정도로 하고, 각 공마다의 차이 또는 레벨마다의 차이를 두는 게 좋겠다" → 선택: **레벨(크기)별 차이** (색깔별·둘 다는 고르지 않음)
- `gravity_strength` 3600 → **1800** (L1은 #58 이전과 같음), `gravity_level_scale` 0.1 → **0.25** (레벨 하나마다 +25%)

  | 중력 (px/s²) | L1 | L2 | L3 | L4 | L5 | L6 | L7 |
  |---|---:|---:|---:|---:|---:|---:|---:|
  | #58 이전 (1800, +10%) | 1800 | 1980 | 2160 | 2340 | 2520 | 2700 | 2880 |
  | #58 (3600, +10%) | 3600 | 3960 | 4320 | 4680 | 5040 | 5400 | 5760 |
  | **#60 (1800, +25%)** | **1800** | **2250** | **2700** | **3150** | **3600** | **4050** | **4500** |

- 의도: 크기만 봐도 무게를 안다. 기울이면 큰 공이 먼저 벽에 닿고 작은 공이 그 위에 쌓여, 큰 공끼리의 합체·대폭발은 벽 쪽에서, 작은 공 합체는 위쪽에서 일어나기 쉽다. 질량(`mass_exponent` 2)과 같은 방향이라 "큰 공 = 묵직함"이 일관된다. 작은 공이 큰 공 사이 틈으로 빠져 내려갈 수도 있으므로 층이 실제로 생기는지는 측정으로 본다
- 코드 변경 없음 — 레벨 배율은 이미 `Orb3D.set_gravity()`·`Orb.set_gravity()`가 적용하고, 합체 결과는 `Board3D.spawn_orb()`로 새로 생겨 새 레벨 중력을 받는다
- 물리 한도는 #58 기준 그대로 (3D 22시드 20/22px, 2D 호환 14px, 연속·장시간 34/68px, 2D 연속 턴 14/18px, 이탈·발산 0). 가장 센 중력(L7 4500)이 #58에서 통과한 L7 5760보다 작다. 넘으면 `상태: 질문`
- 충격파·대폭발·색 효과·생성 등 다른 값은 그대로
- 측정 — A #58 이전 (1800 / 0.1), B 현재 (3600 / 0.1), C 새 값 (1800 / 0.25):
  - 낙하 시간: 빈 판에서 L1·L4·L7 하나씩, 생성 벽에서 반대쪽 벽에 처음 닿을 때까지 (#21 방식)
  - 층: 턴 끝(BLITZ는 스와이프 1초 뒤) 구슬 중심에서 중력 쪽 벽까지 거리의 레벨별 평균 — C에서 큰 레벨이 더 벽 쪽에 있는지
  - 턴제 시드 101~112 게임오버까지: 길이 p50·점수·대폭발 p50·벽/쌍 최대·이탈·발산
  - BLITZ 휴리스틱 0.6초·무작위 0.3초 × 시드 101~112: 점수·반응·대폭발·피버 비율, **무작위 ÷ 휴리스틱 점수비** (#58: A 0.52 → B 1.03), 벽/쌍·이탈·발산
- **#60 결과** ([PR #61](https://github.com/jeongmo-dot/gravity_orb/pull/61), `340d029`):

  | 지표 | A 1800 / 0.1 | B 3600 / 0.1 | **C 1800 / 0.25** |
  |---|---:|---:|---:|
  | 빈 판 낙하 L1 / L4 / L7 | 1.042 / 0.850 / 0.708초 | 0.733 / 0.600 / 0.500초 | **1.042 / 0.733 / 0.567초** |
  | 턴제 길이 p50 / 점수 p50 / 대폭발 p50 | 153 / 15,896 / 0 | 167 / 23,733 / 1 | 162 / 18,655 / 1 |
  | BLITZ 조준(0.6초) / 연타(0.3초) 점수 p50 | 46,736 / 24,263 | 64,491 / 66,371 | 63,343 / 41,445 |
  | 연타 ÷ 조준 | 0.52 | 1.03 | **0.65** |
  | BLITZ 조준 피버 시간 p50 | 30.0% | 32.7% | 40.9% |
  | 벽 / 쌍 최대 (턴제 · BLITZ) | 21.6 / 35.1 · 21.6 / 58.3px | 27.4 / 36.4 · 28.7 / 60.1px | 20.1 / 25.5 · 21.5 / 59.3px |
  | 이탈 / 발산 | 0 / 0 | 0 / 0 | 0 / 0 |

- 큰 공이 **먼저 닿는 것**은 낙하 시간으로 확인 (L7이 L1의 54% 시간, A는 68%). **쌓인 더미의 크기별 층은 거의 생기지 않는다** — 턴 끝 구슬 중심에서 중력 벽까지 평균 거리 L1 286 / L4 286 / L6 327px (A 290 / 284 / 343과 비슷), BLITZ 조준은 L4가 L1보다 23px 벽 쪽. 꽉 찬 더미에서는 큰 공이 작은 공을 뚫고 내려가지 못하고, 합체로 생긴 큰 공은 더미 위쪽에서 태어나기 때문으로 본다 → 기획서 0.10.13의 "작은 공이 그 위에 쌓인다"는 뺐다
- 관찰 (사용자 플레이로 판단): BLITZ 조준 봇 피버 시간 30 → 41% (#51에서 "피버 잦음"으로 체인 6 → 8 올린 이력). 피버 시작 때 속도 체인 호령(`NICE!` 등)과 `FEVER ×2` 띠가 같은 높이에 겹쳐 호령이 띠 뒤에 가려지는 장면 (캡처 `06`)

### 12-B.9 BLITZ 줄어드는 시간 (기획서 0.10.14 — #61)
사용자 (2026-10-10, 두 모드 플레이 후): "턴 모드가 좀 더 게임성이 있고, 블리츠 모드는 그냥 막 눌러도 진행이 돼서 루즈하다. 긴장감이 없다" → 선택: **줄어드는 시간** (넘치면 끝·헛스와이프 벌칙·주문은 고르지 않음), 덧붙임: "기본 시간을 짧게 하고 합치거나 터질 때 시간 추가가 발생하게". 메인 모드 결정은 이 보완 뒤 다시 비교

**원인 (Claude)**: BLITZ에는 실패가 없다. 90초는 무조건 흐르고, 판은 40%까지 다시 채워져 늘 빽빽하다. 빽빽한 6색 판에서는 아무 방향으로 기울여도 반응이 나온다 (#60: 연타 0.3초 점수 = 조준 0.6초의 0.65배). 시간 보너스(대폭발 +1초, 잭팟 +3초, 합계 상한 20초)는 판을 조금 늘릴 뿐 생존과 상관이 없다. 줄어드는 시계는 시간 버는 속도의 작은 차이를 버틴 시간의 큰 차이로 키운다 (버는 속도 g초/초면 버티는 시간 ≈ 시작 시간 ÷ (1 − g))

**규칙** (`blitz_survival_enabled` = true)
- 시계: GO에서 `blitz_start_time` **30초**로 시작해 실제 시간으로 줄어든다. 0이 되면 지금처럼 입력 잠금 → 피날레 → 결과. `blitz_duration`(90초)과 보너스 합계 상한 `blitz_time_bonus_cap`(20초)은 쓰지 않는다
- 시간 보너스 — **합치거나 터질 때마다** 번다. 큰 합체일수록 크게 (RUNNING 중 반응만, 피날레 제외):

  | 반응 | 보너스 (가안 k = 1) | 이유 |
  |---|---:|---|
  | 합체 결과 L2 / L3 / L4 / L5 / L6 / L7 | +0.05 / +0.1 / +0.2 / +0.4 / +0.8 / +1.6초 | **레벨마다 2배** — 같은 재료를 한 단계 더 키울 때마다 같은 시간을 번다. 작은 합체는 빽빽한 판에서 저절로 많이 나므로 작게, 노려서 키운 큰 합체는 크게 |
  | 대폭발 (L4+, 같은 레벨·다른 색) | 1.0 → **+0.5초** | 같은 레벨끼리 닿으면 6색 중 5/6이 다른 색이라 우연히도 잘 난다 (#60: 연타 29회 vs 조준 37회) |
  | 잭팟 (MAX_CLEAR) | +3.0초 (그대로) | |
  | 피버 중 | 위 보너스 **×2** | 점수처럼 시간도 — 체인을 이어 가는 손이 오래 버틴다 |

  - 어림 (#60 반응·대폭발 수 기준, 레벨 분포는 추정): k = 1에서 조준 0.6초가 버는 속도 약 0.85초/초, 연타 0.3초 약 0.5초/초 → 버티는 시간 약 3분 vs 1분. 추정이 거칠어 측정에서 k를 0.5~2로 넓게 본다
- 보너스 표시: 타이머 옆 `+0.3s` — 0.5초 동안 들어온 보너스를 **합쳐 한 번에** (소수 한 자리, 합이 0.1초 미만이면 표시만 생략). 합체가 초당 여러 번 나므로 반응마다 띄우지 않는다
- 시계 상한 `blitz_time_max` **45초** — 시간을 쌓아 두고 쉬지 못하게. 넘는 보너스는 버린다 (표시는 실제로 더해진 값) → **#72에서 삭제 (0 = 상한 없음, §12-B.11)**
- 갈수록 빨라지는 시계 `blitz_drain_ramp_per_minute`: 시계가 1초에 `1 + 값 × (GO 이후 경과 분)`초씩 준다. 가안 **0.1** (2분 1.2배, 5분 1.5배) — 아주 잘해도 언젠가 끝나게. 0이면 일정 속도. 1.1배 이상이면 타이머 옆에 작게 `×1.2` (한 자리) → **#72에서 0 (일정 속도, §12-B.11)**
- 결과 패널에 **버틴 시간** `m:ss` (GO부터 시계 0까지, 피날레 제외)
- 시작 화면 BLITZ 버튼 글자 `90초 타임어택` → **`버티기 타임어택`**
- 저장: 점수 기준이 바뀌므로 BLITZ 최고 점수·랭킹은 새 키(`blitz_survival_best_score`, 랭킹 `blitz_survival`)로 새로 시작한다. 예전 90초 기록은 파일에 남기고 표시하지 않는다
- `blitz_survival_enabled = false`는 지금 90초 규칙 그대로 (비교용, 예전 저장 키)
- 바꾸지 않는 것: 생성·리필(40%), 스피드 체인·피버 조건(8체인·3초·×2), 대폭발 L4, 마지막 10초 똑딱(시계가 10초 이하일 때), 물리·중력, 턴제

**새·바뀐 필드**
| 필드 | 가안 |
|---|---|
| `blitz_survival_enabled` | true |
| `blitz_start_time` | 30.0 |
| `blitz_time_max` | 45.0 → **0 = 상한 없음** (#72) |
| `blitz_time_bonus_merge_by_level` | [0, 0.05, 0.1, 0.2, 0.4, 0.8, 1.6] (결과 레벨 L1~L7, L1은 쓰지 않음) |
| `blitz_time_bonus_display_window` | 0.5 |
| `blitz_time_bonus_blast` | 1.0 → **0.5** |
| `blitz_time_bonus_jackpot` | 3.0 (그대로) |
| `blitz_fever_time_multiplier` | 2.0 |
| `blitz_drain_ramp_per_minute` | 0.1 → **0** (#72) |

**측정 — 가안 확인과 크기 조정**
- 조건: 보너스 배율 k ∈ {0.5, 1.0, 2.0} (위 표의 시간 보너스 전체에 곱함) × 램프 ∈ {0, 0.1} = 6조건. 봇: 휴리스틱 0.3·0.6초, 무작위 0.3·0.6초 × 시드 101~112. 측정용 판 길이 상한 10분
- 보고: 버틴 시간 p50/p90/최대, 점수 p50, 무작위 ÷ 휴리스틱 점수비(같은 간격, 그리고 연타 0.3초 ÷ 조준 0.6초), 출처별 시간 보너스(분당), 결과 레벨별 합체 수, 대폭발, 피버 비율, 첫 L4 이상 합체까지 걸린 시간 p50 (초반 30초 안에 큰 합체가 나오는지), 끝 점유율, 벽/쌍·이탈·발산
- 기준: ① 조준 0.6초 버틴 시간 p50 **90~180초** ② 연타 0.3초 버틴 시간 p50 ≤ 조준 0.6초의 **0.6배** ③ 연타 0.3초 ÷ 조준 0.6초 점수 p50 ≤ **0.5** (#60: 0.65) ④ 10분 상한에 닿는 판 없음
- 기본값: 가안(k 1.0, 램프 0.1)이 ①~④를 지키면 그대로. 아니면 ①~④를 지키는 조건 중 ③이 가장 낮은 것 (같으면 램프 0). 지키는 조건이 없으면 가장 가까운 조건을 적고 `상태: 질문`

**#61 결과** ([PR #62](https://github.com/jeongmo-dot/gravity_orb/pull/62), `ae0e685`, 6조건 × 봇 4 × 시드 12 = 288판, 이탈·발산 0)

| k / 램프 | 조준 0.6초 버틴 시간 p50 | 연타 0.3초 p50 | 시간비 | 점수비 (연타 ÷ 조준) | 10분 상한 |
|---|---:|---:|---:|---:|---:|
| 0.5 / 0 | 44.6초 | 43.0초 | 0.96 | 0.88 | 0 |
| 0.5 / 0.1 | 43.9초 | 37.2초 | 0.85 | 0.61 | 0 |
| 1.0 / 0 | 69.7초 | 70.9초 | 1.02 | 1.05 | 0 |
| **1.0 / 0.1 (가안)** | **82.8초** | **66.0초** | **0.80** | **0.78** | **0** |
| 2.0 / 0 | 598.5초 | 126.6초 | 0.21 | 0.15 | 17 |
| 2.0 / 0.1 | 316.5초 | 114.0초 | 0.36 | 0.27 | 0 |

- 기준 ①~④를 모두 지키는 조건 없음. k를 키우면 구별은 좋아지지만 조준 쪽이 5~10분으로 길어진다
- **봇이 조준을 거의 못 한다**: 같은 0.6초에서 무작위 ÷ 휴리스틱 점수 0.93, 휴리스틱 0.3초가 네 봇 중 가장 짧다 (47.9초, 끝 점유율 58% — 빠른 스와이프마다 1개씩 들어와 판이 찬다). 봇 기준으로 수치를 더 쫓는 것은 #32처럼 멈춘다
- **BLITZ의 성장은 L4에서 멈춘다**: 조준 0.6초 12판 합체 L2 1,266 · L3 1,100 · L4 579 · **L5 23 · L6 2 · L7 0**. L4끼리 닿으면 5/6이 다른 색이라 대폭발로 사라진다. 분당 시간 보너스 출처: 대폭발 12.2 · L4 10.7 · L3 10.1 · L2 5.9 · L5 0.9 · L6 0.1초 — "큰 합체일수록 많이"가 실제로는 L4까지만 작동
- **결정 (Claude, 2026-10-10): 가안(k 1.0, 램프 0.1) 그대로 사용자 플레이로 판단.** 줄어드는 시계 자체의 긴장감(30초 시작, 1분 남짓 판)은 들어갔다. 플레이 후에도 "막 눌러도 된다"면 다음 레버 후보:
  1. **기울이기 비용** — 받아들여진 스와이프마다 시계 −0.2초 (연타 0.3초는 초당 0.67초를 더 잃고, 0.6초 조준은 0.33초). 한 번 기울일 때마다 값어치가 있어야 한다. 보너스 k를 올려 조준 쪽 길이를 맞춘다
  2. **BLITZ 대폭발 L4 → L5** — L4끼리 만나도 터지지 않아 L4를 같은 색끼리 맞춰 L5·L6로 키우는 길이 열린다 (대신 큰 공이 쌓여 판이 빨리 찬다)

### 12-B.10 대폭발 레벨 통일: L6 시험 → 두 모드 L4 (기획서 0.10.15 — #62)
사용자 (2026-10-10, #61 병합 후): "다른 색끼리 만나는데 왜 대폭발로 사라져?" → Claude가 대폭발 규칙(0.9.5)과 BLITZ L4 기준의 부작용(L4끼리 만나면 6색 중 5/6이 다른 색이라 거의 다 터져 L5 위로 크지 못함)을 설명 → **"L6으로 통일"**
- `blitz_blast_min_level` 4 → **6** (턴제 `blast_min_level` 6과 같음). 깜빡임·피날레 대상·휴리스틱 봇도 `active_blast_min_level()`을 따른다. 필드는 남긴다 (모드별로 다시 나눌 여지)
- 기대: BLITZ에서 L4·L5끼리는 다른 색이어도 터지지 않아, 같은 색끼리 맞춰 L5·L6·L7로 키우는 길이 열린다 (#61 L4 기준: 조준 봇 12판 L5 23 · L6 2 · L7 0). 대신 다른 색 L4·L5가 반응 없이 쌓여 판이 빨리 찬다 — 줄어드는 시계와 함께 "판이 막히지 않게"가 새 압박이 된다
- 대폭발 시간 보너스 `blitz_time_bonus_blast` 0.5 → **2.0초**: L6끼리의 대폭발은 우연히 나는 반응이 아니라 키워서 노린 결과다 (#61에서 0.5로 낮춘 이유가 사라짐. 사용자에게 보여 준 미리보기 값 +2초와 같음). 피버 중 ×2는 그대로
- 바꾸지 않는 것: 턴제, 대폭발 동작(두 구체만 사라지고 나머지는 밀려남)·점수(두 구체 기본 점수 합 × 5), 시계(30초·상한 45초·램프 0.1), 합체 시간 보너스 표, 생성·리필·체인·피버, 물리

**측정** (#61 측정기 재사용, 시드 101~112)
- A 지금 (대폭발 L4, 대폭발 +0.5초) vs **B 새 값** (L6, +2.0초), 둘 다 k 1.0·램프 0.1, 봇 4종 (휴리스틱 0.3·0.6초, 무작위 0.3·0.6초)
- B에서 시간 보너스 배율 k ∈ {0.75, 1.5, 2.0} × 봇 2종 (휴리스틱 0.6초, 무작위 0.3초) — 판 길이 조정용
- 보고: 버틴 시간 p50/p90, 점수 p50, 결과 레벨별 합체 수 (특히 L5~L7), 대폭발 수, 잭팟 수, 출처별 시간 보너스(분당), 피버 비율, 끝·최대 점유율, 피날레 대폭발 수, 벽/쌍·이탈·발산
- 기본 k: B에서 휴리스틱 0.6초 버틴 시간 p50이 **60~150초**면 k 1.0 유지. 벗어나면 {0.75, 1.5, 2.0} 중 그 값이 90초에 가장 가까운 k로 시간 보너스 값 전체(합체 표·대폭발·잭팟)에 곱해 기본값으로. 모두 벗어나면 `상태: 질문`. 봇 사이 구별 기준은 쓰지 않는다 (#61 결정)

**#62 1차 결과 — L6 시험** ([PR #63](https://github.com/jeongmo-dot/gravity_orb/pull/63), 168판, 이탈·발산 0)

| 조준 봇 0.6초 (12판) | A: L4 · 대폭발 +0.5초 | B: L6 · 대폭발 +2.0초 |
|---|---:|---:|
| 버틴 시간 p50 | 78.7초 | **37.4초** |
| 점수 p50 | 43,477 | **3,337** |
| 대폭발 p50 / 피날레 대폭발 p50 | 27 / 5 | **0 / 0** |
| 합체 L5 / L6 (12판 합) | 21 / 0 | 13 / 0 |
| 끝 점유율 p50 | 29.8% | **67.1%** (연타 0.3초 81.2%) |

- B는 168판 전부 L6 합체·대폭발·잭팟·피날레 대폭발이 0. 다른 색 L4·L5가 반응 없이 쌓여 판이 막히고, 시간 보너스가 작은 합체(분당 약 14초)뿐이라 30초 남짓에 끝난다. k 2.0도 46초
- 결론: BLITZ(6색·스와이프마다 생성·짧은 시계)에서는 L4 대폭발이 막힌 판을 뚫는 유일한 통로다

**결정 변경 (2026-10-11 사용자): "두 모드 다 L4로 통일"** (Claude 제시안은 BLITZ만 L4로 되돌리기 / L6 유지 + BLITZ 4색 / L6 유지)
- `blast_min_level`(턴제) 6 → **4**, `blitz_blast_min_level` **4** (그대로), `blitz_time_bonus_blast` **0.5** (L4 대폭발은 우연히도 잘 나므로 #61 값 그대로). 1차 PR의 `active_blast_min_level()` 통일(깜빡임·피날레·휴리스틱 봇)은 살린다
- **턴제 위험**: #29 측정에서 **L5** 대폭발만으로도 판이 17%에 머물러 12판 모두 800턴까지 갔다 (#30에서 L6으로 올린 이유). 그 뒤 생성 램프(50턴마다 +1개, 상한 없음, #56)가 들어와 판은 결국 끝나지만 길이가 크게 늘 수 있다. 턴제 4색에서는 같은 레벨 L4끼리 닿으면 3/4가 다른 색이라 대폭발이 잦다
- 턴제 측정 (시드 101~112, 게임오버까지): 길이 min/p50/max, 점수 p50, 대폭발 p50, 후반 반응 0 턴 비율, 종료 턴 턴당 생성 수, 끝 점유율, 벽/쌍·이탈·발산 — #60 기준(L6, 162턴)과 나란히. **800턴에 닿는 판이 있거나 p50 > 250턴이면** 생성 램프 `spawn_count_ramp_turns` 40·30 조건도 같이 재서 보고 (기본값은 바꾸지 않고 `상태: 질문` — 램프는 사용자가 정한 값)
- 수동 QA: 턴제에서 대폭발이 잦아질 때 히트스톱(0.07초)이 자주 걸리는 체감

**추가 결정 (2026-10-11 사용자)**
1. "모드 간의 폭발 기준은 같아야 해" → `blitz_blast_min_level` 필드를 **없애고** 두 모드 모두 `blast_min_level` 하나를 쓴다 (`active_blast_min_level()`은 모드 분기 없이 이 값). 레벨 조건·색 조건·밀어내기·점수·깜빡임은 모드와 무관하게 같다. 모드 고유로 남는 것: BLITZ의 시간 보너스·피날레, 턴제의 대폭발 히트스톱(연출)
2. "L5와 L6를 어떻게 할까" → **클수록 더 큰 대폭발** (Claude 제시안 중 선택. 다른 안: 최대 레벨 L5로 축소 / 그대로)
   - 밀어내는 범위를 레벨별로: 새 필드 `blast_push_radius_by_level` (L1~L7, `board_size` 비율) 가안 [0, 0, 0, **0.3, 0.55, 1.0, 1.0**] — L4 주변만, L5 판 절반, L6·L7 판 전체 (식은 §7.7). 충격파 고리 연출의 최대 반경도 범위에 맞춘다
   - BLITZ 대폭발 시간도 레벨별: `blitz_time_bonus_blast`(한 값) 대신 `blitz_time_bonus_blast_by_level` L4 **+0.5** · L5 **+1.0** · L6 **+2.0** · L7 **+3.0초** (피버 ×2 그대로)
   - 점수는 그대로 (두 구체 기본 점수 합 × 5 — 이미 레벨이 클수록 크다)
   - 의도: 같은 색끼리 맞춰 L5·L6로 키울 이유("지금 터뜨릴까, 더 키워서 크게 터뜨릴까")가 생기고, 잦은 L4 대폭발이 판 전체를 매번 흩뜨리지 않는다 (턴제 퍼즐성 유지)
3. 측정 (위 턴제 측정에 더해): 대폭발 레벨별 횟수, 대폭발 한 번에 밀려난 구슬 비율 평균 (L4 · L5 · L6+), BLITZ 봇 4종 — A(L4·판 전체 밀기, #62 1차) vs 새 값(L4·레벨별 범위): 버틴 시간·점수·L5~L7 합체·끝 점유율, 벽/쌍·이탈·발산. 범위 가안은 플레이로 판단 (봇 기준 선택 없음)

**#62 2차 결과 — L4 통일 + 레벨별 범위** ([PR #63](https://github.com/jeongmo-dot/gravity_orb/pull/63), 턴제 36판 · BLITZ 96판, 이탈·발산 0, 벽/쌍 한도 안)
- 규칙·연출은 명세대로: 두 모드 `blast_min_level` 4 하나, 범위 L4 0.3 · L5 0.55 · L6·L7 판 전체, 고리 반경 = 범위, BLITZ 대폭발 시간 0.5/1/2/3초. 대폭발 한 번에 밀려난 구슬 비율 L4 약 43% · L5 약 87% · L6+ 100% (턴제)
- BLITZ: 새 범위(B)는 판 전체 밀기(A)와 거의 같다 — 조준 0.6초 버틴 시간 77.2 vs 78.7초, 점수 39,232 vs 43,477. L5 이상 합체는 여전히 드물다 (12판 L5 22 · L6 0)
- **턴제 (L4)**:

  | 생성 램프 | 판 길이 min / p50 / max | 점수 p50 (최대) | 대폭발 p50 | 한 판 최대 콤보 | 후반 반응 0 |
  |---:|---:|---:|---:|---:|---:|
  | #60 기준 (L6, 50) | — / 162 / — | 18,655 | 1 | — | — |
  | 50 (기본) | 362 / **453** / 586 | **8,158,763** (7억 4,904만) | 133 | 14~23 | 37% |
  | 40 | 284 / 411 / 470 | 19,864,098 | 134 | — | 17% |
  | 30 | 263 / 310 / 435 | 18,844,226 (4억 8,942만) | 97 | 14~24 | 21% |

  - 대폭발 L4가 판을 계속 비워 길이가 약 3배. 콤보 배수 2^(n − 1)이 대폭발 연쇄로 콤보 14~24까지 올라가 점수가 폭주 (콤보 20 = 약 52만 배)

**결정 (2026-10-11 사용자)**
1. 턴제 한 판 **약 250턴** (Claude 제시안: 약 250턴 / 예전처럼 160턴 / 30턴 램프 310턴 / 그대로 450턴)
   - 수단: 생성 램프 간격만 줄인다 (턴당 1개로 시작하는 #27 결정은 유지). 후보 `spawn_count_ramp_turns` **25 · 20 · 15** (상한 없음 그대로) × 시드 101~112, 게임오버까지
   - 선택: p50이 **220~280턴** 안이면서 250에 가장 가까운 후보 (같으면 더 긴 간격). 없으면 `상태: 질문`
2. 턴제 콤보 배수 상한 **×128** (Claude 제시안: ×128 / ×1024 / 그대로) — 새 필드 `combo_multiplier_max` 128.0, `min(base^(combo − 1), max)`. BLITZ 체인 배수와 무관. 점수 팝업 계산식도 실제 쓴 배수(최대 ×128)를 보인다
- 보고: 후보별 길이 min/p50/max, 상한 적용 점수 p50/최대, 최대 콤보 분포, 대폭발 p50, 후반 반응 0 비율, 종료 턴 생성 수, 벽/쌍·이탈·발산

**#62 3차 결과** ([PR #64](https://github.com/jeongmo-dot/gravity_orb/pull/64), 콤보 상한 ×128 적용, 시드 101~112 게임오버까지)

| 생성 램프 | 판 길이 min / p50 / max | 점수 p50 (최대) | 최대 콤보 p50 | 대폭발 p50 | 후반 반응 0 |
|---:|---:|---:|---:|---:|---:|
| 25 | 208 / 239 / 326 | 1,004,767 (2,151,215) | 16 | 65 | 0.18% |
| **20 (채택)** | 167 / **240** / 292 | **1,170,088** (3,039,222) | 17 | 83 | 0.24% |
| 15 | 163 / 203 / 222 | 1,862,006 (2,491,695) | 18 | 77 | 0% |

- 선택 규칙(220~280턴 안, 250에 가장 가까움)대로 **20** (240턴). 25(239턴)와 거의 같다
- 콤보 상한으로 점수는 수억 → 백만 단위 (상한 전 램프 50 p50 816만·최대 7억). #60(L6) 시절 1.9만보다는 여전히 크다 — 대폭발이 잦아진 만큼
- 물리 한도 안, 이탈·발산 0. 후반 반응 0 턴이 거의 없다 (L6 시절 18~37%)

### 12-B.11 BLITZ 시계 단순화: 빨라지기·45초 상한 삭제 (기획서 0.11.1 — #72)
사용자 (2026-10-11): "시간이 빨리 감소하는 규칙 삭제. 시간이 흐르는 속도는 일정하게 유지. 시간이 증가하는 요인 중 추가 시간 45초 상한도 삭제. 계속 연장 가능하게"
- 빨라지는 시계와 상한은 #61에서 "아주 잘해도 언젠가 끝나게, 연타보다 조준이 유리하게, 후반 긴장"을 위해 넣었다 (§12-B.9). Claude가 그 이유와 #61 측정 (보너스 ×2·램프 0에서 조준 봇 p50 598초, 10분 상한 17판)을 설명한 뒤 사용자가 삭제를 결정했다. 결과: **잘하는 사람은 끝없이 이어 갈 수 있다** — 버틴 시간·점수에 위 한계가 없다
- `blitz_drain_ramp_per_minute` 0.1 → **0** — 시계는 항상 1초에 1초씩 준다. 타이머 옆 `×1.2` 표시는 나오지 않는다 (1.1배 이상일 때만 표시하는 기존 규칙 그대로). 필드와 계산은 남긴다 (0 = 일정)
- `blitz_time_max` 45 → **0 = 상한 없음** — 시간 보너스는 항상 전부 더한다. 0보다 크면 지금처럼 상한으로 쓴다 (필드는 남긴다)
- **시간 막대 — 겹 게이지**: 새 필드 `blitz_time_bar_reference` = **45.0** = 한 겹의 길이. 상한이 없으므로 45초가 넘으면 막대를 가득 채운 채 두지 않고 **겹을 쌓는다**
  - 0~45초: 어두운 바탕 위 1겹 (시간 초록 `#30D158`). 45~90초: 1겹이 가득 찬 위로 2겹 (청록 `#22C7D9`)이 왼쪽부터 찬다. 90~135초: 3겹 (보라 `#A35CF0`). 그다음은 초록 → 청록 → 보라를 되풀이
  - 막대 오른쪽 끝 옆에 겹 수 `×2`·`×3` (2겹 이상일 때만, Orbitron 작게, 그 겹 색). 빨라지는 시계 `×1.2` 표시는 없어지므로 그 자리를 쓴다
  - 시간이 줄어 겹 경계 아래로 내려가면 위 겹이 사라지고 아래 겹이 가득 찬 모습으로 돌아간다
  - 10초 이하 빨강은 그대로 (1겹만 남았을 때)
- **늘어난 시간을 막대에 보이기** (사용자 덧붙임 2026-10-11: "시간이 연장될 때 기존 게이지에 더해서 증가한 시간 게이지가 보이게")
  - 시간 보너스가 들어오면 **지금 채움 끝에 이어 붙는 밝은 조각**으로 늘어난 만큼을 보여 준다: 그 겹 색을 흰색 쪽으로 밝게 + 은은한 빛. 0.35초 그대로 있다가 0.3초에 걸쳐 평소 색으로 섞인다
  - `+0.3s` 글자와 같은 0.5초 묶음 창 안의 보너스는 **한 조각으로 합쳐 자란다**. 조각이 섞이는 동안 또 들어오면 이어서 붙는다
  - 조각이 겹 경계를 넘으면 나눠 그린다: 아래 겹의 남은 부분 + 새 겹의 왼쪽 시작 부분
  - 아주 작은 보너스 (+0.05초 ≈ 1px)도 보이게 조각 최소 폭 6 논리 px (표시만, 실제 시간과 무관)
  - 피버 중 (×2) 조각은 호박색 `#FFB020` 빛을 섞어 "두 배로 받았다"가 보이게
- **타이머 숫자**는 큰 값에서도 잘리지 않게 실제 글자 폭으로 맞춘다 (예: `128.4`, `999.9`, `1234.5`)
- **결과 패널 버틴 시간**: 1시간 미만 `m:ss`, 1시간 이상 `h:mm:ss`
- 바꾸지 않는 것: 시작 30초, 시간 보너스 표 (합체 L2~L7 +0.05~+1.6초, 대폭발 L4~L7 +0.5~+3초, 잭팟 +3초, 피버 ×2), 보너스 표시 0.5초 합산, 마지막 10초 똑딱, 피날레, 점수·생성·리필·피버 조건, 물리, 턴제, 저장 키 (`blitz_survival`) — 규칙이 바뀌어도 기록은 이어서 쌓는다
- **측정 (보고만, 합격 기준 없음)**: 바뀐 기본값으로 #61과 같은 봇 (휴리스틱 0.3·0.6초, 무작위 0.3·0.6초 × 시드 101~112, 측정용 판 길이 상한 10분) — 버틴 시간 p50/p90/최대, 10분 상한에 닿은 판 수, 점수 p50, 분당 시간 보너스 (출처별). 사용자에게 "한 판이 얼마나 길어질 수 있는지" 알려 주는 용도

**#72 결과 — 병합** ([PR #74](https://github.com/jeongmo-dot/gravity_orb/pull/74) `fe23984`, 2026-10-11, 1차 통과): 새 `BlitzTimeBar`가 겹·조각을 그린다. 경계 표현: 정확히 45.0초는 1겹 100%, 45초를 넘는 순간부터 2겹과 `×2` (빈 새 겹 깜빡임 방지). 측정 (Codex, 4봇 × 시드 101~112, 10분 상한) — 10분에 닿은 판 **0/48**

| 봇 | 버틴 시간 p50 / p90 / 최대 | 점수 p50 |
|---|---|---:|
| 휴리스틱 0.3초 | 46.1 / 57.7 / 58.3초 | 12,653 |
| 휴리스틱 0.6초 | 92.4 / 140.1 / 159.0초 | 43,984 |
| 무작위 0.3초 | 60.9 / 75.8 / 91.6초 | 25,584 |
| 무작위 0.6초 | 80.3 / 111.6 / 121.8초 | 40,465 |

- 봇은 상한·가속이 없어도 1~3분이면 끝난다 (분당 버는 시간 합계 약 21~42초로 줄어드는 60초보다 적다 — L4 대폭발·L3·L4 합체가 주 수입). 끝없이 이어지는지는 사람 플레이로 본다
- Claude 검수: Codex 캡처 `40`~`43` 직접 확인 (3겹 `×3`·`128.4`, +1.6초 밝은 조각 → 섞임, 44 → 46초 조각이 1겹 끝·2겹 시작에 나뉨, 피버 조각 호박색) — 재실행 없음
- 작게 남은 것: 조각은 보너스가 들어오는 즉시, `+1.6s` 글자는 0.5초 묶음이 끝난 뒤에 떠서 글자가 뜰 때 조각은 거의 섞여 있다 (`41_a`·`_b`). 플레이 소감을 보고 필요하면 조각 유지를 글자에 맞춘다
  - **#93 결과 — 병합** (`c18e0e2`): 글자는 첫 보너스 프레임에 뜨고 0.5초 동안 누적, 조각 섞임은 글자 페이드 시작에 맞춰 호출 (누적 0.5초 → 유지 0.45초 → 글자 0.2초 페이드, 조각 섞임 0.3초). Claude 검수: `41_a` 첫 `+1.6s`와 밝은 조각이 함께 보인다
  - **고침 (2026-10-19 사용자 선택) → #93**: 글자와 조각이 같은 순간에 보이게. ① `+n.ns` 글자는 **첫 보너스가 들어오는 순간** 바로 뜨고, 0.5초 묶음 동안 들어오는 보너스를 더해 숫자가 올라간다 (예: `+0.4s` → `+1.2s`) — 묶음이 끝난 뒤의 표시 시간·사라짐은 지금 그대로 ② 조각은 **글자가 보이는 동안 밝게** 유지하고, 글자가 사라지기 시작할 때 0.3초 동안 섞인다 (지금은 들어오고 0.35초 뒤 섞임 시작). 피버 호박색·최소 폭 6px·겹 나눔 그대로. 시간 계산·보너스 표는 그대로

## 12-F. 피드백 연출 1차: 대폭발 VFX·뽁뽁이 사운드 (기획서 0.10.4 — #35, M8 일부)

사용자 (2026-10-06): "폭발할 때 VFX가 더 강하게 들어갔으면 하고, 사운드도 그 뽁뽁이 있잖아, 그 사운드가 들어갔으면 해". 현재 3D 대폭발은 반지름 1.5m 흰 고리 0.18초 + 프레임 떨림 6cm뿐이고 소리가 없다.

**구조**
- 연출 전용 노드 `FeedbackDirector`를 메인 씬에 둔다. 모드 매니저의 `reaction_ready`(점수·콤보·체인이 채워진 반응)와 BLITZ 피날레 폭발을 받아 **VFX·SFX만** 만든다. 게임 상태·물리·점수는 바꾸지 않는다 (히트스톱만 예외 — 아래)
- VFX는 3D 메인 씬 기준. 2D 회귀 씬은 지금 연출 그대로 두고 SFX만 붙여도 된다
- 기존 `Board3D._play_blast_effect`(흰 고리·프레임 떨림)는 이 연출로 대체한다
- 레벨 계수 `k = 1 + 0.25 × (L − 4)` (최소 1). BLITZ L4 = 1.0, 턴제 L6 = 1.5, L7 = 1.75

**대폭발 VFX** (BLAST·MAX_CLEAR)
| 요소 | 내용 | 가안 |
|---|---|---|
| 히트스톱 | `Engine.time_scale`을 잠깐 낮춘다. 해제는 실시간 타이머(`ignore_time_scale`) | `fx_hitstop_scale` 0.12, `fx_hitstop_time` 0.07초 (MAX_CLEAR 0.1초) |
| 카메라 흔들림 | `Camera3D.h_offset/v_offset`를 감쇠 사인 합으로 흔든다 (난수 없음, 결정적). 물리 노드는 움직이지 않는다 | 진폭 `fx_shake_px` 16px × k (px → m는 ÷100), `fx_shake_time` 0.4초 |
| 화면 섬광 | HUD 아래 전체 화면 흰색 `ColorRect`, 알파 → 0 | `fx_flash_alpha` 0.35, `fx_flash_time` 0.15초 |
| 충격파 고리 | 평면 고리 메시 2개(첫째 흰색, 둘째 두 구체 색 섞음), 0.08초 간격. 반지름 0 → `fx_ring_radius_factor` 4.0 × r_L, 0.35초, 두께 감소·알파 페이드, unshaded·additive | |
| 파편 | `CPUParticles3D` 원샷 (Compatibility 렌더러·모바일 대응). 터진 구체마다 그 색 `fx_debris_per_orb` 24개 + 흰 불꽃 16개. XY 평면 방사 6~14 m/s × k, 현재 중력 방향 가속, 수명 0.5~0.8초, 크기 줄어듦 | |
| 섬광 조명 | 폭발 지점 `OmniLight3D`, 에너지 6 × k → 0, 0.2초, 범위 6m | |

- BLITZ 피날레의 단일 구체 폭발: 같은 연출 × 0.6, 히트스톱 없음 (연속으로 터지므로)
- **합체 연출(가볍게)**: 결과 구체 **메시만** 스케일 1.0 → 1.18 → 1.0 (0.14초, 충돌 크기 불변) + 결과 색 파티클 10개. 히트스톱·흔들림 없음

**뽁뽁이 사운드**
- `SfxBank`가 시작할 때 소리를 **코드로 합성**해 `AudioStreamWAV`(16bit 모노 44.1kHz)로 만든다 — 외부 음원·저작권 문제 없음. `res://assets/sfx/pop.wav`·`blast.wav`(또는 `.ogg`)가 있으면 그 파일을 대신 쓴다 (실제 뽁뽁이 녹음으로 교체 가능)
- 합성 **"뽁"(pop)**: 1.5ms 백색 잡음 클릭 + 감쇠 사인 (8ms 동안 1,800 → 900Hz로 피치 하강, 감쇠 시상수 18ms), 총 60ms
- 합성 **"대폭발"**: pop 7개를 25~45ms 간격으로 겹침 (피치 ±15%, 결정적 패턴 — 뽁뽁이를 한꺼번에 비트는 소리) + 저음 쿵 (사인 70 → 45Hz, 감쇠 180ms) + 잡음 휙 (감쇠 250ms)
- 재생 규칙
  - MERGE: pop. 피치 = 레벨 계수(결과 L2 1.35 … L7 0.75, 선형) × **연쇄 상승** `2^(min(n − 1, sfx_chain_semitones_max) / 12)` (n = 현재 콤보·체인, 반음씩 올라가 최대 한 옥타브) × 지터 ±`sfx_pitch_jitter`(3%). 지터는 `stable_spawn_id` 해시로 정한다 (난수 호출은 `Spawner.gd`만 규칙 유지) → **#153부터 §12-ONE.43**: 결과 레벨마다 다른 음의 0.30초 소리 (L2 도 … L10 높은 솔), 레벨 계수 없음, 크기 레벨마다 +0~+3 dB, 지터 0
  - BLAST·MAX_CLEAR: 대폭발 소리, +4dB
  - BLITZ 피날레 폭발: 대폭발 소리 −2dB, 터질 때마다 반음 상승
- 보이스: `AudioStreamPlayer` 12개 풀, 라운드로빈, 모자라면 가장 오래된 것을 끊는다. 버스 `SFX` 신설 (Master 아래)
- `sfx_volume_db` 0, 디버그 키 **M** 음소거 토글 (TEMP — M9 설정 화면에서 대체)

**새 필드 (가안)**
| 필드 | 가안 |
|---|---|
| `fx_enabled` / `fx_hitstop_enabled` | true / true |
| `fx_hitstop_scale` / `fx_hitstop_time` | 0.12 / 0.07 |
| `fx_shake_px` / `fx_shake_time` | 16.0 / 0.4 |
| `fx_flash_alpha` / `fx_flash_time` | 0.35 / 0.15 |
| `fx_ring_radius_factor` | 4.0 |
| `fx_debris_per_orb` | 24 |
| `sfx_enabled` / `sfx_volume_db` | true / 0.0 |
| `sfx_chain_semitones_max` / `sfx_pitch_jitter` | 12 / 0.03 → **0.0** (#153, §4) |

**주의**
- 히트스톱은 물리 시간도 늦춘다. 실시간 타이머로 풀기 때문에 프레임 타이밍에 따라 결과가 달라진다 → **헤드리스 테스트·측정 러너는 `fx_hitstop_enabled = false`로 실행**한다. 히트스톱을 끄면 연출은 게임 결과에 영향이 없어야 한다
- 섬광은 광과민 우려가 있어 알파 0.35 이하로 둔다. 끄는 설정은 M8 접근성에서
- 동시 대폭발 3개 + 합체 다수일 때 3D 프레임 시간을 확인한다 (모바일 대비)

### 12-F.2 효과음 반응성 + 합체 판정 지연 (#41)
사용자 수동 플레이 (2026-10-08, 유선 PC 스피커): "효과음 타이밍이 조금 느리다" — **두 구슬이 처음 부딪혀 합칠 때**와 **대폭발**. 연쇄 잠금(0.2초)은 해당 없음.

**Claude 분석**
- 오디오 장치 지연은 작다: 이 PC의 Godot WASAPI 출력 지연 10ms, 믹스 주기 약 9ms (2026-10-08 측정)
- **유력 원인 — 접촉 보고 누락**: `contact_max_reported = 6`. Godot 문서상 `body_entered`는 `max_contacts_reported`가 모든 충돌을 담을 만큼 커야 한다. 빽빽한 판에서 벽·이웃 6곳 이상과 닿은 구체는 새 접촉을 보고받지 못해, 같은 색·같은 레벨이 닿아도 **바로 합체하지 않고** 접촉이 바뀌거나 턴제의 안정 점검(`sweep_resting_contacts`, 최대 1.5초 뒤) 때 합체한다 → 소리가 늦게 들린다. **BLITZ는 안정 점검이 없어** 더 오래 놓칠 수 있다
- 소리 설계: "뽁"은 잡음 클릭 1.5ms가 약하고 피치 하강 음이 주도해 시작이 무르다. 대폭발 "쿵"(70 → 45Hz)은 작은 스피커에서 거의 안 들리고, 들리는 "뽀뽀뽁"이 0~0.28초에 흩어져 타격의 중심이 뒤로 밀린다
- 효과음은 `FeedbackDirector._on_reaction_ready`에서 `call_deferred`로 한 번 미뤄 재생한다

**① 측정 먼저 (계측만, 동작 변경 전)**
- 합체·BLAST 가능한 쌍마다 **기하 접촉 시작**(중심 거리 ≤ 두 반지름 합 + 2px가 처음 된 물리 틱) → **반응 적용 틱** 지연을 잰다. 시드 101~112, TURN 120턴·BLITZ 110초(휴리스틱 0.6초). 보고: 지연 p50/p95/최대(ms), 1틱(8.3ms) 넘은 비율, **판정 경로별 개수**(`body_entered` / 안정 점검 sweep / 잠금 해제 재판정 / 놓친 채 끝남), 지연된 경우 그 구체의 당시 접촉 수, 잠금 중이었는지
- 반응 적용 → `AudioStreamPlayer.play()` 호출까지 지연도 함께 (ms)

**② 고침**
- **접촉 판정이 1틱 안에 일어나게**: 잠기지 않은 반응 가능 쌍은 기하 접촉 시작 후 **1 물리 틱 안에** 반응해야 한다. 방법은 Codex 선택 — 예: `contact_max_reported` 상향(6 → 16 이상), 그리고/또는 매 물리 틱 **(색, 레벨)별로 묶은 근접 검사**(같은 묶음 안의 쌍과 BLITZ BLAST 쌍만 거리 비교 — O(n²) 전체 비교 금지). 근접 판정 거리는 두 반지름 합 + 2px. 결정론 유지 (같은 시드 같은 결과). 비용: 구체 200개에서 판정 p95 < 1ms/틱
- **효과음 즉시 재생**: SFX는 `reaction_ready` 처리 안에서 바로 `play()` (VFX는 지연 그대로 둬도 됨)
- **"뽁" 다시 합성** (시작을 또렷하게): 잡음 클릭 1.5 → **3ms**, 크기 ×1.6, 고역 위주(1차 미분 등 간단한 고역 통과). 음 부분 2,400 → 1,200Hz를 5ms에 하강, 감쇠 시상수 18 → **10ms**, 길이 60 → 45ms. 첫 5ms 안에 최대 진폭
- **대폭발 다시 합성** (앞에 몰기 + 작은 스피커에서 들리게): t = 0에 큰 잡음 "탁" (0~15ms), **중저음 쿵 150Hz → 90Hz** (작은 스피커에서 들림, 어택 < 2ms, 감쇠 120ms) + 기존 초저음 70 → 45Hz에 2·3배음 섞기, 뽀뽀뽁 7개를 **0~100ms**로 압축하고 첫 pop이 가장 크게. 전체 최대 진폭이 **첫 10ms 안**에
- 외부 파일(`assets/sfx/*`)이 있으면 그대로 우선

**③ 재측정·보고**: ①과 같은 표를 고친 뒤 다시 — 지연 p95 ≤ 1틱, 놓친 채 끝남 0이 목표. 합성 파형의 최대 진폭 시점(ms)과 첫 10ms 에너지 비율도 적는다. 물리 결과(벽·쌍 침투, 이탈·발산)·게임 결과가 바뀌면 그 차이를 보고 (근접 판정은 반응 시점을 앞당기므로 점수·길이가 약간 달라질 수 있음)

## 12-U. 화면·접근성 정리 (2026-10-07 — #37~#39, M8·M9 일부)

사용자가 외부에 있는 동안 플레이 판단 없이 진행할 수 있는 항목 (2026-10-07 사용자 선택). 모바일 테스트(M10) 전에 키보드 없이 모든 기능을 쓸 수 있어야 한다.

### 12-U.1 시작 화면·모드 선택·소리 설정 (#37)
- 실행하면 **시작 화면**: 제목 `GRAVITY ORB`(임시 글자), 큰 버튼 2개 **`BLITZ`**(부제 "90초 타임어택")·**`CLASSIC`**(부제 "턴제"), 각 버튼 아래 그 모드의 최고 점수, 소리 켜기/끄기 버튼(🔊/🔇)
- 마지막에 고른 모드를 기억해 강조 (`last_mode` 저장). 소리 상태 `sfx_muted`도 저장하고 M키(TEMP)와 같은 상태를 공유한다 (`SFX` 버스 음소거)
- 버튼을 누르면 그 모드로 게임 시작. 실행 인자 `--mode=turn|blitz`가 있으면 시작 화면을 건너뛴다 (테스트·측정·스모크용). F4 디버그 전환도 유지
- 결과 패널(`GAME OVER`·`TIME UP`)에 **`다시 하기`**(같은 모드 재시작)·**`모드 선택`**(시작 화면으로) 버튼. 게임 중 HUD 한쪽에 작은 소리 버튼
- 모바일 기준: 버튼 높이 ≥ 120px(1080×1920 기준), 터치 동작. 버튼만 `MOUSE_FILTER_STOP`, 나머지 HUD는 스와이프를 막지 않는다 (§13)
- 저장 파일 `user://save.cfg`에 키 추가 — 기존 `best_score`·`blitz_best_score`는 그대로

### 12-U.2 색각 문양 6종 (#38, 기획서 6.3)
- 구체마다 색의 문양을 흰색 반투명(알파 0.55)으로 표시: 빨강 **▲**, 파랑 **●**(안쪽 작은 원), 초록 **■**, 노랑 **◆**, 보라 **★**, 청록 **✚**
- 3D: 구체 앞면(카메라 쪽, z + r)에 문양 사각 메시. 크기 약 0.45 × r. **구체가 굴러도 문양은 똑바로 선 채** 따라간다 (회전 상속 안 함). 문양 텍스처·머티리얼은 6종을 공유 (구체마다 만들지 않음). 대폭발 깜빡임(emission)이 계속 보여야 한다
- 2D: `OrbVisual`이 같은 문양을 다각형으로 그린다 (폰트 의존 없음)
- HUD NEXT/THEN 미리보기에도 문양
- 새 필드 `orb_symbols_enabled` (기본 true) — M8 접근성 설정에서 끄기

### 12-U.3 작은 UI 버그 묶음 (#39)
1. **결과 패널이 비쳐 보임** (2026-10-03 플레이 소감: 뒤 구슬이 비쳐 산만): 패널 배경을 불투명에 가깝게(알파 ≥ 0.92) + 화면 전체 어둡게(검정 알파 0.6). `GAME OVER`·`TIME UP` 공통
2. **시드가 음수로 표시**: `Seed:`가 음수로 나온다 (무작위 시드가 64비트라 부호 있는 정수로 출력됨). 표시는 항상 0 이상이고, **그 값을 `--jolt-seed=`로 넣으면 같은 판이 재현**되어야 한다 (예: 무작위 시드를 1 ~ 2^31−1 범위에서 뽑아 다시 시드로 쓰기). 고정 시드 테스트·측정의 생성 순서는 바뀌면 안 된다
3. **구슬이 벽 밖에 그려짐** (§12-J M8 후보): **렌더링만** 구슬 중심을 보드 안쪽 `half − r`로 제한한다. 물리 위치·게임 로직·측정은 물리 위치 그대로. 3D는 메시(와 문양) 위치만 보정
4. **3D 문양이 한 물리 틱 늦게 따라감** (#38 리뷰): `Orb3D._update_symbol_transform()`이 `_physics_process`에서 바디가 움직이기 **전** 위치로 문양을 옮겨, 화면에서는 문양이 1틱(1/120초) 뒤처진다 — 빠른 L1(대폭발로 900px/s 이상)에서 문양 크기(약 11px)와 비슷한 7~17px 어긋남. 렌더 직전 위치를 따르게 한다 (예: 바디 자식 `RemoteTransform3D`로 위치만 전달·회전/크기 상속 끔, 또는 `_process`에서 갱신). 3번 렌더링 보정과 함께 같은 위치 계산을 쓴다

### 12-U.4 3D 중심 이탈 견고성 (#40)
#38 회신: 같은 프로세스에서 먼저 구체 100개를 만든 테스트가 있으면 Jolt 바디 생성 순서(RID)가 달라져 **시드 101 장기 테스트에서 구체 중심이 보드 밖으로 5프레임 나갔다**. Codex는 테스트 순서를 격리해 통과시켰지만, 실제 게임은 시작 화면·재시작·대폭발 등으로 생성 순서가 판마다 달라진다. 지금까지의 "이탈 0"은 **한 가지 생성 순서**에서만 확인된 셈이다.
- 측정: 실행 전에 더미 물리 바디를 `P`개 만들었다 지워 RID 순서를 흔든다 (`P` = 0, 1, 7, 50, 100). 시드 101~112 × 각 `P`, **독립 프로세스**:
  - TURN 120턴 (현재 기본값)
  - BLITZ 110초, 휴리스틱 0.6초 봇 (6색·목표 밀도·BLAST 900px/s)
- 보고: 조건별 이탈 판 수·이탈 프레임 수·이탈 구체 레벨·바깥 최대 거리·**되돌아왔는지 / 영영 나갔는지**, 이탈 직전 사건(대폭발 밀어내기·합체 결과 생성·스와이프 생성·중력 전환 중 무엇 직후인지), 벽 침투 최대
- 이탈이 있으면 원인 분석과 **대책 후보**(예: 물리 위치가 보드 밖 `r` 이상이면 가장 가까운 안쪽으로 되돌리고 속도 0 — 2D의 escape guard와 같은 안전망, 또는 대폭발 Δv 상한)를 회신하고 `상태: 질문`으로 멈춘다. 대책 구현은 Claude 승인 후
- 이탈이 0이면 결과만 보고하고 완료. 어느 쪽이든 **장기 Jolt 테스트가 다른 테스트의 생성 순서에 영향받지 않게** 격리하는 방법(별도 프로세스 실행 등)을 제안한다
- **#40 결과 (2026-10-08, #41 반영 후 코드)**: `P` 5종 × TURN 120턴·BLITZ 110초 × 12시드 = **120판 모두 중심 이탈 0** (바깥 최대 0px), 벽 최대 23.7px, 쌍 최대 49.9px(10Hz). #38의 이탈은 같은 프로세스에서 **활성 구체 100개**를 먼저 만든 경우였고, 이번 흔들기는 충돌 끈 동결 바디라 조건이 완전히 같지는 않다 → 장기 Jolt 테스트를 별도 프로세스로 격리한다 (#42)

### 12-U.5 화면 배치 정리 + 스크린샷 검수 도구 (#50)
2026-10-08 Claude가 창 모드로 BLITZ(시드 101, 0.55초 자동 스와이프)를 찍어 보니, 헤드리스 테스트로는 안 잡히던 문제가 바로 보였다. M8(#45~#48)을 화면 확인 없이 병합한 결과다.
1. **`DANGER ×n` 배지가 NEXT 미리보기 구슬과 겹친다** (오른쪽 위, 7.5초·13.5초 두 장면 모두) → 배지를 배수 배지 바로 아래 가운데로 옮기는 등 **어떤 HUD 요소와도 겹치지 않게**
2. **예전 `FEVER ×2  n.ns` 라벨이 보드 한가운데에 남아 구슬에 묻혀 안 읽힌다** (#47 띠와 중복) → 예전 라벨 제거, 피버 남은 시간은 #47 띠나 배수 배지 쪽에 작게. 피버 띠·호령·`TIME UP!` 등 **모든 HUD 글자는 3D 보드 위에 또렷하게**
3. **피버 비네트가 보드 바깥 전체를 진한 주황으로 덮는다** → 가장자리 최대 알파 0.255 → **0.12**, 화면 테두리 쪽에만
4. **디버그 글자(Mode·State·Gravity…)가 왼쪽 위를 크게 차지한다** → 디버그 빌드에서도 **기본 숨김**, F1로 켜기 (TEMP — M9 디버그 패널이 대체)
5. **스크린샷 검수 도구**: `tests/spike/capture_screens.gd` + `tests/capture_screens.ps1` — 창 모드·Dummy 오디오·**임시 저장 파일**(사용자 `user://save.cfg`를 건드리지 않음)로 정해진 장면을 PNG로 저장 (`artifacts/screens/`, gitignore). 장면: 시작 화면, TURN 초반·콤보 중·게임오버 패널, BLITZ READY·체인/피버 중·DANGER 표시·`TIME UP!`/결과 패널. 고정 시드·스크립트 스와이프로 매번 같은 장면
- **이후 규칙**: 화면에 보이는 것을 바꾸는 항목은 회신에 이 도구로 찍은 장면 목록을 적고, Claude는 병합 전에 같은 도구로 직접 찍어 확인한다 (AGENTS.md에 반영)

### 12-U.6 피버 띠·막힘 표시·캡처 장면 일관성 (#52)
#50 병합 전 Claude가 `tests/capture_screens.ps1` 9장을 직접 보고 찾은 것 (2026-10-09):
1. **피버 시작 띠가 글자 없는 진한 주황 막대로 보드 한가운데를 가린다** (`06_blitz_fever_chain.png`, 피버 남은 3.0초). #47 띠는 원래 예전 `FEVER` 라벨 뒤에 깔려 있었고, #50에서 라벨을 지우자 빈 띠만 남았다 → 띠 위에 **`FEVER ×2` 글자**(외곽선), 띠 알파 ≤ **0.55**, 높이를 지금의 절반 정도로. 오른쪽에서 0.3초에 들어와 0.5초 머문 뒤 0.3초에 사라짐 — **피버 동안 계속 남지 않는다** (남은 시간은 #50의 `CHAIN · FEVER` 배지가 보여 줌)
2. **턴제 화면 아래 `BLOCKED: NONE`이 빨간 글자로 항상 떠 있다** → 막힌 방향이 없으면 숨김. 막힌 방향이 있을 때만 경고색으로 `BLOCKED: LEFT` (보드 테두리 붉은 표시와 함께)
3. **캡처 장면이 서로 맞지 않는다** — `08_blitz_time_up`의 타이머가 `87.2`, HUD 점수 14,720과 결과 패널 18,760이 다르고, `04_turn_game_over`는 아래 `BLOCKED: NONE`인데 패널은 `BLOCKED: LEFT`. 신호 주입으로 만든 장면도 **한 장면 안의 값이 서로 일치**하게 (TIME UP이면 타이머 0.0, 점수 같음, 막힌 방향 같음). 검수용 장면이 실제와 달라 보이면 리뷰를 그르친다

### 12-U.7 로컬 랭킹 (기획서 0.10.8 — #53)
사용자 요청 (2026-10-09): "랭킹 페이지 만들어줘" → 사용자 선택: **게임 안 로컬 랭킹** (서버 없음, 이 기기 기록만). 온라인 랭킹은 M10 이후 검토.

**저장** (`SaveStore`, `user://save.cfg`)
- 새 섹션 `rankings`, 모드별 키 `blitz` / `turn`에 **최대 10개** 기록 배열. 기록 한 줄:
  - 공통: `score`(int64), `date`(기기 현지 시각 `YYYY-MM-DD HH:MM`)
  - BLITZ: `max_chain`, `blasts`, `fevers` / 턴제: `max_combo`, `turns`, `max_level`
- 정렬: 점수 내림차순, **같은 점수면 먼저 세운 기록이 위** (새 기록은 같은 점수 아래). 11번째부터 버림
- 기존 `records.best_score` / `blitz_best_score`는 그대로 두고 함께 갱신 (BEST = 1위와 같음). **이전 저장 이전(migration)**: `rankings`가 없고 BEST만 있으면 그 점수를 날짜 `-`인 1위 기록으로 넣는다
- 손상된 값·형식이 틀린 항목은 건너뛰고 나머지를 살린다 (기존 손상 저장 규칙과 같게, 오류 없이)

**기록 시점**: 판이 **끝났을 때만** — 턴제 GAME OVER, BLITZ는 피날레가 끝나 결과 패널이 뜰 때. 중간에 R·다시 하기·모드 선택으로 그만둔 판은 넣지 않는다

**화면**
- **랭킹 화면**: 전체 화면 패널. 위에 탭 `BLITZ` / `CLASSIC`(처음엔 마지막에 고른 모드 탭), 표 10줄: `순위 · 점수 · 최대 체인(턴제: 최대 콤보) · 날짜(MM-DD HH:MM)`. 빈 줄은 `—`. 1~3위는 금·은·동 색. **방금 끝난 판의 기록이 들어갔으면 그 줄을 강조**(밝은 테두리 + 살짝 맥동). 아래 `닫기` 버튼 (이전 화면으로)
- **시작 화면**: 모드 버튼 아래에 `랭킹` 버튼 (높이 ≥ 120px)
- **결과 패널**(GAME OVER·TIME UP): 10위 안에 들면 `새 기록! n위` 한 줄(1위면 `최고 기록!`), 버튼 3개 `다시 하기` / `랭킹` / `모드 선택`. `랭킹`은 그 모드 탭을 열고 방금 기록을 강조
- 버튼 외에는 스와이프를 막지 않는다 (§13), 모바일 기준 터치 크기, 한글은 지금처럼 시스템 글꼴 대체 (M10에서 폰트 번들)

**캡처 도구**: `10_ranking_blitz.png`(기록 여러 개 + 방금 기록 강조), `11_result_new_record.png`(결과 패널 `새 기록! n위` + 버튼 3개) 장면 추가 — 임시 저장 파일에 정해진 기록을 넣어 찍고 사용자 저장은 건드리지 않는다
- **#53 추가 요구 1 (2026-10-09 Claude 캡처 검수)**: ① **표 열 정렬** — 머리줄(`순위 점수 최대 체인 날짜`)이 값 줄보다 오른쪽으로 밀려 있고, 빈 줄의 `6 —`은 순위 칸이 아니라 가운데에 놓여 열이 안 맞는다. 순위·점수·체인·날짜를 **고정 너비 열**로 두고 머리줄·기록 줄·빈 줄이 같은 열에 맞게 (빈 줄은 순위 칸에 숫자, 점수 칸에 `—`). 점수는 오른쪽 정렬 ② **선택 표시 통일** — 랭킹 탭은 선택된 탭이 더 어두운 검정이고, 시작 화면은 마지막 모드가 노란 글자로 강조돼 서로 반대로 읽힌다. **선택 = 노란 글자 + 밝은 바탕(또는 아래 밑줄), 선택 안 됨 = 흐린 글자**로 시작 화면 모드 버튼과 랭킹 탭을 같게

## 12-T. 턴제에 끝 만들기 — 생성 증가(ramp) 측정 (#54)
사용자 결정 (2026-10-09): "턴제도 계속 해 보기 위해" #28(보류)을 닫고 생성 증가로 턴제에 끝을 만드는 측정을 새로 한다.
- 배경: 대폭발(L6, #30) 이후 후반 반응 0 턴은 57% → 40%로 줄었지만 **12판 모두 800턴 상한**에 닿아 게임이 끝나지 않는다 (종료 점유율 p50 26%). 대폭발·고레벨 합체가 턴당 1개 유입을 그대로 치운다
- 수단: 기존 필드 `spawn_count_ramp_turns`·`spawn_count_max` (§4, #15) — 턴당 생성 = `min(1 + floor((턴 − 1) ÷ ramp), max)`. NEXT/THEN 미리보기는 턴 번호별 묶음 크기를 이미 지원 (#26)
- 측정 조건 (턴제 현재 기본값 위에서 — 4색, 대폭발 L6, 턴당 1개 시작, 미리보기 2턴):
  | 조건 | ramp | max | 턴당 생성 |
  |---|---|---|---|
  | A | 0 | — | 1개 (현재, 비교 기준) |
  | B | 100 | 2 | 1~100턴 1개, 101턴~ 2개 |
  | C | 100 | 3 | 1~100턴 1개, 101~200턴 2개, 201턴~ 3개 |
  | D | 60 | 3 | 1~60턴 1개, 61~120턴 2개, 121턴~ 3개 |
- 시드 101~112, Jolt 3D 120Hz, 게임오버 또는 **800턴**, 조건별 독립 프로세스 (`--fixed-fps 120`)
- 보고: 게임오버/800턴 도달 수, **게임 길이 p50·범위**, 종료 점유율, 점수, 최대 콤보, 대폭발 수·첫 대폭발 턴, **턴 구간별(1~100 / 101~200 / 201~300 / 301~끝) 턴당 반응·반응 0 턴 비율**, 마지막 50턴, 입구 대기로 막힌 턴 수, wall/pair·이탈·발산
- 판단 기준 (Claude): **모든 판이 게임오버로 끝나고** 길이 p50 **250~400턴**, 후반(201턴~) 반응 0 턴 비율 ≤ 45%, 물리 한도 안. 기본값은 바꾸지 않고 `상태: 질문` — 채택은 사용자 결정
- **#54 결과 (PR #55)**: A 1/12만 끝남(p50 800턴) / **B(100/2)** 12/12, 261턴(201~445), 후반 반응 0 31% / **C(100/3)** 12/12, **241턴(223~296)**, 후반 반응 0 **19%** / D(60/3) 180턴. 물리 모두 한도 안. B만 기준 4개 통과, C는 길이가 목표에 9턴 모자라지만 후반이 가장 활발하고 길이가 일정
- **결정 (2026-10-09 사용자): C 채택** — `spawn_count_ramp_turns` 0 → 100, `spawn_count_max` 3 유지 (#55)
- **변경 (2026-10-10 사용자): 50턴마다 +1개, 상한 없음** (#56) — 측정 D(60/최대 3)가 약 180턴이었으므로 더 짧아질 것으로 예상(150턴 안팎). #56에서 길이를 다시 잰다
- **#62 (2026-10-11)**: 대폭발 L4 통일로 50턴 램프의 판 길이 p50 162 → **453턴** (40턴 411, 30턴 310) → 사용자: **약 250턴** 목표 — 후보 25·20·15턴 측정 → **20턴** (p50 240턴, 167~292, PR #64)

### 12-T.2 턴제 입력 가능·잠김 구분 (#76)
사용자 (2026-10-12): "턴 방식일 때 입력을 받지 못하는 때랑 입력을 받을 수 있을 때를 잘 구분해줘야 할 것 같아"
지금 (main): 스와이프하면 `TurnManager.on_swipe` → `InputRouter.set_locked(true)`, 구슬이 멈출 때까지 (`stable_duration` 0.33초 연속 정지 또는 상한 `max_settle_time` 1.5초) 잠긴다. **화면에는 아무 표시가 없고** (상태 글자는 디버그 HUD에만), 잠긴 동안의 스와이프는 소리 없이 버려진다. 또 잠긴 중에 손을 대기 시작한 동작은 풀린 뒤에 손을 떼도 버려진다 (`InputRouter._started_locked`). 첫 생성 뒤 정지 (`_is_initial_settle`)도 같은 잠금
1. **입력 가능** (`WAITING_INPUT`)
   - 보드 테두리 밝게 (하늘색 `#BFE9FF` 쪽, V2 중력 벽 빛은 그대로)
   - 보드 네 변 바깥에 **방향 화살표 4개**가 0.2초에 부드럽게 나타난다. 막힌 방향 (`blocked_directions`)은 위험 빨강 `#FF3B30`, 같은 방향 스와이프가 허용되면 지금 중력 방향도 보인다
   - 잠금이 풀리는 순간 작은 **틱 소리** (아주 작게, 효과음 끔이면 없음) + 폰에서는 가벼운 진동 (`Haptics`, 짧게)
2. **계산 중 (잠김)** (`SPAWNING`·`SIMULATING`·첫 정지)
   - 화살표는 스와이프 순간 바로 사라진다 (0.1초)
   - 보드 테두리 어둡게 (약 40%) + 테두리를 따라 도는 **작은 빛 하나** (한 바퀴 약 1초 → **#83부터 한 바퀴 = 턴 잠김 상한**, §12-T.2.2) — "기다리는 중"
3. **잠긴 중 스와이프**: 받지 않는 규칙은 그대로 (턴제는 미리 넣어 두기 없음 — 생각하고 두는 모드). 대신 **그 방향 화살표가 회색 `#8EA3C8`으로 0.3초 깜박**여서 "지금은 안 받았다"를 알려 준다 (소리 없음)
4. **손 떼는 순간 기준**: 턴제에서는 잠긴 중에 손을 대기 시작했어도 **손을 뗄 때 입력 가능 상태면 받는다** (지금은 버림). BLITZ는 지금 그대로
5. 게임오버 (`GAME_OVER`)·결과 패널·랭킹 위에서는 화살표·도는 빛 없음
- 바꾸지 않는 것: 턴 규칙 (정지 판정 0.33초·상한 1.5초), BLITZ, 물리, 점수
- **검수**: 테스트 — 상태별 화살표·도는 빛 표시, 막힌 방향 빨강, 잠긴 중 스와이프 → 턴 없음 + 회색 깜박 1회, 잠긴 중 시작·풀린 뒤 뗀 스와이프 → 턴 1회 (턴제만), 틱 소리 1회/턴. 두 비율 캡처 `44_turn_ready` (막힌 방향 하나 포함), `45_turn_busy` (두 시점: 도는 빛 위치가 다름), `46_turn_rejected`. 물리 해시 동일

**#76 결과 — 병합** ([PR #77](https://github.com/jeongmo-dot/gravity_orb/pull/77) `9c666af`, 2026-10-12): `TurnInputIndicator` (HUD), `InputRouter.swipe_rejected` 신호, 턴제만 `set_accept_release_after_unlock(true)`, 틱은 외부 파일이 없을 때 50ms 합성음 (기본 효과음보다 12dB 작게), 진동 5ms. Codex 보고 래퍼 299/299, 해시 동일. Claude 검수 (Codex 캡처 `44`~`46`): 동작·색은 명세대로지만 **화살표 (540 폭 캡처에서 약 10px)와 도는 빛이 너무 작아** 폰에서 눈에 잘 안 띈다 → #77에서 키운다
- 함께 발견: 전체 캡처가 `same_size_stars` 화소 검사에서 멈춘다 (L7 0.88228 < L6 0.80869 × 1.1). #76 탓이 아니라 **검사가 시간에 따라 흔들린다** — L6 별 반짝임 (`sin(TIME…)`, 0.88~1.0)·L7 끓는 표면이 `TIME`을 써서, 찍는 순간이 조금만 달라져도 밝기 비가 1.09~1.14로 움직인다 (#69 때 L6 0.77879). #75에서 행성으로 바뀌며 이 검사도 바뀌므로 거기서 **측정용 캡처의 셰이더 시간을 고정**하게 한다

#### 12-T.2.1 화살표·도는 빛 키우기 (#77)
- 방향 화살표: **약 56 논리 px** (화면 폭의 약 5%) 갈매기 모양, 보드 각 변 바깥 가운데. 0.2초 나타날 때 0.8 → 1.0배로 살짝 커지며. 입력 가능 동안 아주 느린 숨쉬기 (알파 0.85~1.0, 1.6초 주기 — 눈에 띄되 거슬리지 않게). 막힌 방향 빨강, 거절 깜박 회색은 같은 크기
- 도는 빛: 지름 약 20 논리 px + 짧은 꼬리 (변 길이의 약 15%, 뒤로 갈수록 흐려짐) — "불러오는 중"처럼 보이게
- 화살표가 위 HUD (배수·콤보)·아래 받침과 겹치지 않음 (두 비율), 보드 안으로 들어가지 않음
- **막힌 방향 경고를 화살표 하나로** (사용자 2026-10-12: 경계선 빨간 라인이 왜 그려지는지 이해가 안 됨 → "빨간색은 없애줘")
  - 지금: 막힌 방향 (그 방향으로 기울이면 NEXT가 들어올 자리가 없어 게임오버)마다 **입구 벽** (기울인 방향의 반대쪽)이 빨갛게 맥동한다 (V2 `Board3D` `_warning_directions` → `WARNING_FRAME_COLOR`). 위험한 방향과 빨간 벽이 서로 반대쪽이라 헷갈리고, #76 빨간 화살표와 경고가 양쪽에 동시에 뜬다
  - 바꿈: **보드 테두리의 막힘 빨강을 없앤다** (벽은 평소 금속색, 피버 주황·중력 벽 빛은 그대로). 막힌 방향은 **화살표에만** — 빨강 화살표 위에 작은 ✕ (같은 크기 규칙), 입력 가능할 때만 보임. 받침의 `BLOCKED: LEFT` 글자는 `← 막힘`처럼 방향 화살표 + 한글로 (여러 방향이면 `← ↑ 막힘`)
  - 위험 배수 ×4의 빨강 바깥 띠 (V2 DANGER)는 뜻이 달라 그대로 둔다
  - 캡처 `18_board_blocked`와 그 화소 검사 (막힌 벽만 빨강)는 새 표시로 바꾼다: 테두리에 막힘 빨강 없음 + 빨강 ✕ 화살표 + `← 막힘`
- 검수: 두 비율 `44`~`46`·`18` 다시 (화살표·빛 크기 수치 보고)
- **#77 결과 — 병합** ([PR #78](https://github.com/jeongmo-dot/gravity_orb/pull/78) `07325c7`, 2026-10-12, 1차 통과): 갈매기 화살표 56 논리 px (팔 포함 외곽 — 9:16에서 보드 좌우 여백이 26.55px뿐이라 좌우 화살표는 보드에서 13px, 위아래는 34px), 막힘은 빨강 갈매기 + 작은 빨간 ✕, 도는 빛 지름 20px + 꼬리 148.5px (반투명 원 18개). `Board3D`의 막힘 빨강 (`_warning_directions` → 벽 색·안쪽 빛)을 지움 — 피버 주황·위험 ×4 빨강 띠·중력 벽 빛은 그대로. 받침 `← 막힘`·`← ↑ 막힘`. Codex 보고 래퍼 299/299, 해시 동일. Claude 검수: Codex 캡처 `44`·`45_a`·`46`·`18` 직접 확인 — 재실행 없음. 전체 캡처는 아직 `-HudScenesOnly`로만 (흔들리는 L6·L7 검사는 #75에서)

#### 12-T.2.2 도는 빛 한 바퀴 = 턴 잠김 시간 (#83)
사용자 (2026-10-17, 0.13.0 플레이): "일반 모드에서도 한 바퀴를 도는 시간을 턴이 고정되는 시간과 일치하게 맞춰줘"
- 지금: 도는 빛은 잠김과 상관없이 **1초에 한 바퀴** (`ORBIT_DURATION`). 턴제 잠김 상한은 1.5초, 슬라임은 입장 + 1.85초라 빛이 몇 바퀴 돌다 아무 데서나 끝난다
- 바꿈: 도는 빛은 **시계처럼** — 잠김이 시작되는 순간 출발점 (왼쪽 위 모서리)에서 떠나, **잠김 상한에 닿는 순간 정확히 한 바퀴**를 돈다. 진행은 시간을 따로 세지 않고 **게임이 잠김을 재는 그 시계**에서 바로 계산한다 (히트스톱·느려짐이 있어도 빛과 잠김이 어긋나지 않게)
  - **턴제 (CLASSIC)**: `진행 = TurnManager.settle_elapsed / Config.data.max_settle_time` (0~1로 자름). `SPAWNING` 한 프레임은 0. 안정 판정으로 일찍 끝나면 그 자리에서 대기 표시로 바뀐다 (한 바퀴를 채우지 않음). 처음 판 깔기 (`_is_initial_settle`)도 같은 식
  - **슬라임**: 잠김 상한 = 입장 끝 시각 + `max_simulation_time` (1.85초). 입장 중에는 `진행 = intro_elapsed / (예정된 마지막 입장 시각 + 1.85)`, 대기열이 빈 뒤에는 `진행 = (대기열이 실제로 빈 시각 + simulation_elapsed) / (대기열이 실제로 빈 시각 + 1.85)`. 입구가 막혀 입장이 늦어지면 분모가 커져 값이 잠깐 줄 수 있으니 **진행은 뒤로 가지 않는다** (앞선 값과 큰 쪽). FINAL MOVE 턴 (생성 없음)은 `simulation_elapsed / 1.85`. 정지 판정으로 일찍 끝나면 그 자리에서 대기 표시로
  - BLITZ는 도는 빛이 없다 (그대로)
- 꼬리 길이 (변의 15%)·빛 크기·색은 그대로. 빛 속도만 잠김 시간에 맞춰 느려진다 (턴제 한 바퀴 1.5초, 슬라임 보통 2.5~2.8초)
- 검수: 테스트 — 턴제 `settle_elapsed` 0·0.75·1.5초에서 진행 0·0.5·1.0, 슬라임 입장 3개 턴에서 대기열이 빈 순간과 상한 순간의 진행 (상한에서 1.0), 입장 지연 시 진행이 줄지 않음, 같은 잠김 상태를 매 걸음 다시 알려도 진행이 되돌아가지 않음 (§12-G.11 도는 빛 버그). 캡처 `45_turn_busy` 두 시점 (예: 0.5초·1.0초 → 진행 1/3·2/3)과 `50_slime_shell_play` ③

## 12-P. M8 연출 2차 — 점수 읽기·색 효과·호령·중력 손맛 (기획서 0.10.6 — #45~#48)

사용자 선택 (2026-10-08): 네 묶음 모두. **공통 원칙**
- 화면·소리·진동만 바꾼다. 게임 상태·점수·물리는 그대로 — 각 항목에서 **연출 켬/끔 상태 해시 동일**(턴제 20턴·BLITZ 20초, 히트스톱 끔)을 테스트로 확인
- 연출용 노드는 풀(pool)로 재사용하고 끝나면 정리한다 (1.5초 안). 모바일(M10) 대비 프레임 부담을 회신에 적는다 (헤드리스 + 가능하면 창 모드)
- 난수가 필요하면 `stable_spawn_id` 해시 등 결정적 값 (난수 호출은 `Spawner.gd`만 규칙 유지)
- 각 묶음 켜고 끄는 `fx_*` 설정 필드 (M8 접근성 설정 화면에서 쓸 것)

### 12-P.1 점수 팝업 + 배수 크게 (#45)
- **점수 팝업**: 점수가 붙은 반응마다 반응 지점(3D → 화면 좌표 `Camera3D.unproject_position`)에 `+640`. 글자 34px × `clamp(1 + 0.25 × log10(점수 ÷ 10), 1, 2.4)`. 색: 합체 = 결과 구슬 색(밝게), 대폭발·잭팟 = 흰색 + 금색 테두리, 피날레 = 금색. 0.12초 동안 0.6 → 1.1 → 1.0으로 튀어나와 0.7초 동안 60px 떠오르고 마지막 0.25초에 사라짐. 1,000점 이상은 0.2초 더 머물고 살짝 흔들림
  - 콤보 배수 ×4 이상이거나 위험 배수 ×2 이상이면 팝업 아래 작은 줄로 **계산식** `640 ×8 ×4` — 점수가 왜 큰지 읽히게 (기획서 5.2)
  - 동시 표시 최대 16개 (넘으면 가장 오래된 것 제거). 같은 프레임에 40px 안의 반응은 합쳐서 하나로
- **배수 배지**: 지금의 `COMBO n (xM)` 줄을 화면 위 가운데 큰 배지로 — 큰 글자 `×8` + 아래 작은 글자 `COMBO 4`(턴제) / `CHAIN 6`(BLITZ). 오를 때마다 0.15초 1.0 → 1.35 → 1.0 펀치. 색 단계: ×1 흰색, ×2~3 노랑, ×4~7 주황, ×8 이상 빨강 + 은은한 맥동
- **DANGER 배지**: 배수 배지 옆 `DANGER ×4` (빨강). 반응이 있을 때만이 아니라 **점유율이 `danger_start` 이상인 동안 계속** 보인다 (판 점유율을 0.25초마다 다시 계산 — 표시용). 위험 배수가 클수록 빨리 맥동
- **점수 숫자**: SCORE가 0.25초 동안 굴러 올라가고, 큰 득점(≥ 1,000) 때 펀치
- 필드: `fx_score_popups_enabled`, `fx_popup_max` 16

### 12-P.2 색별 합체 효과 시각화 (#46, 기획서 6.2 "정식 연출은 M8")
색 효과(§7.6)가 **눈으로도 다르게** 보이게. MERGE·MAX_CLEAR에서 `color_effects_enabled`이고 효과 모드에 따라 (반경 `R`·세기 계수는 §7.6과 같은 값, 레벨이 클수록 크게):
| 모드 | 색 | 연출 |
|---|---|---|
| PUSH | 빨강 (×1.5), 보라·청록 (기본) | 결과 색 고리가 `r_result` → `R`로 0.3초 퍼짐 + 바깥으로 뻗는 짧은 선 6개. 빨강은 두껍고 밝게, 보라·청록은 얇게 |
| PULL | 파랑 | 고리가 `R` → `r_result`로 0.3초 **수축** + 안쪽으로 빨려 드는 점 입자, 결과 구슬이 순간 작아졌다가 펀치 |
| SHAKE | 초록 | **보드 프레임**이 0.25초 떨림(6px, 카메라 아님) + 판 끝까지 퍼지는 옅은 초록 물결 1겹 (0.4초) |
| LIFT | 노랑 | `R` 안 구슬 위치에서 **중력 반대 방향**으로 솟는 노란 빛줄기·입자 (0.35초) |
- 대폭발(BLAST) 연출(§12-F)과 겹치지 않게 BLAST에는 쓰지 않는다. 잭팟(MAX_CLEAR)은 대폭발 연출 + 그 색 모드 연출을 ×1.5
- 필드: `fx_color_effect_visuals_enabled`

### 12-P.3 콤보 호령 + 피버·타이머 강화 (#47)
- **호령**: 턴제 콤보 3·5·8·12 / BLITZ 체인 5·10·15·20·30에서 화면 가운데 큰 글자 `NICE!` `GREAT!` `AMAZING!` `INCREDIBLE!` (`UNSTOPPABLE!` = BLITZ 30). 0.12초 튀어나와 0.8초 뒤 사라짐. 한 턴(턴제) / 한 체인(BLITZ) 안에서 같은 단계는 한 번만. 합성 **차임**(장3화음 아르페지오, 단계마다 높게)
- **피버**: 시작 시 `FEVER ×2` 띠가 오른쪽에서 가운데로 0.3초에 날아들고, 화면 가장자리 주황 비네트가 2Hz로 맥동, 배경이 살짝 따뜻하게. 합성 **상승 스윕**(0.4초). 끝날 때 비네트 0.3초 페이드 + 하강 스윕
- **BLITZ 타이머**: 남은 10초부터 1초마다 타이머 펀치 + 합성 **똑딱**(짧은 우드블록), 3초부터 더 크고 높게. 시간 종료 시 버저 + 큰 `TIME UP!` 뒤 피날레
- **시간 보너스**: `+1s`가 대폭발 지점에서 타이머로 0.5초에 날아가 닿을 때 타이머가 초록으로 번쩍
- 새 소리는 §12-F처럼 코드 합성 (`SfxBank`, 외부 파일 우선 규칙 같음), `SFX` 버스·음소거 공유
- 필드: `fx_callouts_enabled`, 호령 단계 표는 상수

### 12-P.4 중력 전환 손맛 강화 (#48)
- **보드 기울기**: 4° → **6°**, 0.25 → **0.3초**, 되돌아올 때 살짝 넘어갔다 오는 탄성(back-out). 연속 스와이프 때는 이전 트윈을 이어받아 끊김 없이
- **스와이프 잔상**: 받아들여진 스와이프마다 판을 가로지르는 반투명 화살 줄기 (스와이프 방향, 0.2초)
- **"휙" 소리**: 합성 필터 잡음 스윕 120ms (SfxBank)
- **늘어남(squash & stretch)**: 속도 900px/s 이상인 구슬은 **메시만** 속도 방향으로 최대 1.15배 늘이고 수직으로 0.92배 (충돌·물리 불변, 문양은 그대로)
  - #49 보정: 문턱에서 켜졌다 꺼지면 900px/s 근처를 오가는 구슬이 깜빡이듯 모양이 바뀐다 → 속도 **700 → 1,100px/s 구간에서 smoothstep으로 0 → 1** 보간한 비율 `t`로 `1 + 0.15t` / `1 − 0.08t`. 메시 방향도 `t > 0`일 때만 속도 방향으로 정렬하고, 그 외에는 기존 바디 회전
  - 알려진 문제 (2026-10-16, 사용자 "공 모양이 변하는 경우가 있던데"): 행성 그림 (§12-W) 뒤로 ① 행성이 달걀 모양이 되고 ② `t > 0`이 되는 순간 메시 회전이 바디 회전에서 속도 방향으로 바뀌어 무늬 (대륙·협곡·고리)가 획 돌아가며 ③ 겉 빛·문양은 둥근 채라 몸통과 어긋난다. 안: A 끄기 (`fx_orb_stretch_enabled = false`, 기존 값이라 Claude가 바꿀 수 있음) / B 약하게 (1.05·0.97) + 무늬 회전 연속 (Codex). **사용자: 나중에 처리** — 그때까지 그대로
  - **결정 (2026-10-19 사용자 "행성 늘어남 끄기")** → #93: `fx_orb_stretch_enabled` 기본값 **false** (안 A). 메시·겉 빛·문양은 늘 둥글고 무늬는 바디 회전 그대로. 빠른 느낌은 보드 기울기·스와이프 잔상·"휙"이 맡는다. 필드와 늘어남 코드는 남긴다 (켜면 예전 그대로). 연출만이라 물리 해시 그대로
  - **#93 결과 — 병합** ([PR #95](https://github.com/jeongmo-dot/gravity_orb/pull/95) `c18e0e2`): 기본값 false, 꺼짐에서 빠른 행성 메시 배율 (1, 1, 1)·회전 = 바디 회전 테스트. 해시 그대로 (Codex)
- **진동(모바일 대비)**: `Haptics.gd`(Input 사용 허용 파일)에서 스와이프 8ms, 대폭발 25ms. PC에서는 아무것도 안 함. 필드 `haptics_enabled`
- 필드: `fx_tilt_degrees` 6, `fx_tilt_duration` 0.3, `fx_swipe_trail_enabled`, `fx_orb_stretch_enabled` (true → **false** #93 `c18e0e2`, 2026-10-19)

## 12-V. 비주얼 업그레이드 — 천체 컬렉션 (기획서 0.11 — #63~)

사용자 (2026-10-11): "수동 플레이 감각을 확인하기 전에 전체적인 게임 비주얼 퀄리티를 올리고 싶다, 판매가 가능한 수준으로" → Claude가 시안 4개(코스믹 네온 · 천체 컬렉션 · 캔디 젤리 · 보석 공방) 제시 → **천체 컬렉션** 선택

**진단** (Claude, 2026-10-11 캡처 기준)
- 정체성이 없다: 배경은 단색 남색, 보드는 단순 그라데이션 — 테마가 보이지 않는다
- UI가 시제품 수준: 기본 글꼴 흰 글자뿐, 패널·아이콘·버튼 디자인 없음, 화면 아래 약 1/4이 빈 공간
- 구슬 개성 부족: 레벨이 올라도 크기만 커지고 모양·질감은 같다 → 키우는 보상감이 약하다
- 시작·결과·랭킹 화면이 텍스트와 사각 버튼뿐
- 이펙트가 기능 위주 (네모 파편, 반투명 타원 고리)
- 판매 필수 요소 없음: 로고, 앱 아이콘, 화면 전환, 상업용 글꼴

**아트 원칙** (모든 단계 공통)
1. 정보 우선순위: ① **색** (매칭 열쇠) ② **레벨** = 천체 종류·크기 ③ 색각 문양 ④ 장식. 장식이 색 구분을 흐리면 장식을 줄인다
2. 배경은 어둡고 채도 낮게, 구슬은 밝고 채도 높게 — 주인공은 구슬
3. 색 기준값은 `color_display` 6색 그대로: 빨강 `#E5484D`, 파랑 `#3E7BFA`, 초록 `#30A46C`, 노랑 `#F5C542`, 보라 `#A35CF0`, 청록 `#22C7D9`
4. 질감은 절차적(노이즈·셰이더)이거나 저장소 안에서 코드로 만든 작은 이미지 — 외부 아트 에셋을 쓰지 않는다 (라이선스). 글꼴은 OFL 등 상업 사용이 가능한 것만, 저장소에 동봉
5. 렌더러는 지금처럼 `gl_compatibility` (모바일 대상). 화면 후처리(글로우 등)에 기대지 않고 빛남은 머티리얼 발광·빌보드로 낸다
6. 보이는 것만 바꾼다 — 물리·규칙·수치는 그대로 (연출 켬/끔 물리 상태 해시 동일, §12-P 원칙)

**단계** (단계마다 전후 캡처 → Claude 검수 → 사용자 확인 후 다음 단계)

| 단계 | 내용 | 인박스 |
|---|---|---|
| V1 | 천체 구슬 — 레벨별 천체 모양·질감, 색 유지, 색각 문양, 폭발 가능 표시, NEXT/THEN 미리보기 | #63 완료 (PR #65) |
| V2 | 우주 배경·보드 — 성운·별(느린 반짝임·시차), 보드 테두리, 중력 방향 표시, 위험(DANGER) 연출 | #64 완료 (PR #66) |
| **V3-1** | **글꼴·테마·HUD** — 오비트론 + 노토 산스 KR, 색 토큰·Theme, HUD 재배치(아래 빈 공간·안전 영역·세로로 긴 화면), 점수 카운터, NEXT/THEN 받침, 타이머 막대, 아이콘 | #66 완료 (PR #68) |
| **V3-2** | **화면** — 시작 화면 (궤도 무대: 로고·고리 행성·모드 카드), 결과·랭킹, 설정 (소리·색각 문양), 버튼 눌림 상태, 화면 전환 | #67 완료 (PR #69) |
| **V4-1** | **반응 연출 (A+C)** — 작은 합체 별가루, L6·L7 탄생 강착·신성, L4 대폭발 중력파, L5+ 초신성 성운, 번쩍임 안전. **그림 남은 것**: L7 태양 (쌀알 무늬·고리 홍염), L5 바깥 테 틈, NEXT/THEN L1 미리보기 | #69 완료 (PR #71) |
| **V4-2** | **호령·점수 팝업·색 효과·피버 (A+C)** — 단계별 호령, 쉼표·금색 큰 점수, 색 효과를 별가루 체계로 (고리 한 겹), 피버 빛줄기·성운 빛 | #71 완료 (PR #73) |
| **V6** | **행성 컬렉션** — 색 = 행성 6종 (화성·지구·천왕성·금성·해왕성·수성), 레벨 = 크기 + 디테일, 두 모드 같은 6색 (§12-W) | **#74·#75** |
| V5 | 판매 준비 — 로고, 앱 아이콘, 스플래시, 스토어 스크린샷 장면. **V3-2에서 넘어온 것**: 시작 화면 행성 `SubViewport`가 320px인데 354 논리 px로 그려짐 → 실제 폰 해상도(1080·1440 폭)에서 선명한지 확인, 필요하면 표시 크기에 맞춤 | 다음 |

### V1 천체 구슬 (#63)
레벨 사다리 — 충돌 반지름 R은 그대로, 그림이 충돌 원 안을 채운다:

| 레벨 (R) | 천체 | 모양 | 색 표현 |
|---|---|---|---|
| L1 (25px) | 운석 | 울퉁불퉁한 바위 (실루엣 0.9~1.0R), 표면의 금 | 금 사이로 그 색이 빛난다 (광맥) + 가장자리 빛 |
| L2 (40px) | 달 | 크레이터가 있는 둥근 위성 | 표면이 그 색의 밝은 톤 |
| L3 (60px) | 바위 행성 | 대륙·바다 무늬 + 얇은 대기 | 바다·대기가 그 색 |
| L4 (85px) | 고리 행성 | 줄무늬 몸통(약 0.68R) + 기울어진 고리(바깥 1.0R) | 몸통 줄무늬·고리가 그 색 |
| L5 (100px) | 가스 거인 | 굵은 띠 + 소용돌이 폭풍 | 띠가 그 색 계열 |
| L6 (120px) | 별 | 스스로 빛나는 구 + 둘레 광채 | 빛 자체가 그 색 |
| L7 (140px) | 태양 | 표면이 끓는 듯한 큰 항성 + 느린 플레어 | 빛·플레어가 그 색 |

- 회전: 몸통 무늬는 물리 회전대로 구른다. 고리(L4)와 별·태양의 광채(L6·L7)는 **카메라 기준 고정** (고리 기울기 약 20°) — 구를 때 뒤집히지 않게
- 그림(고리·광채 포함)은 충돌 원 **1.0R 안**에 들어간다 — 이웃 구슬과 겹쳐 보이지 않게
- 가장자리 빛(프레넬 림)은 그 색으로 — 어두운 운석도, 스스로 빛나는 별도 색이 먼저 읽히게
- 색각 문양(▲ ● ■ ◆ ★ ✚): **어두운 외곽선이 있는 흰 무늬**로 다시 그리고, 카메라를 향하고, 레벨에 맞는 크기로. `orb_symbols_enabled` 켬/끔 그대로
- 폭발 가능(L4 이상) 표시: 몸통 전체 깜빡임 대신 **그 색의 바깥 테두리 맥동** (주기 `blast_blink_period`). 이미 빛나는 L6·L7에서도 구별되게
- 합체·성장 중(그림 반지름 보간)도 자연스럽게. 합체 순간 연출(펀치)은 지금 그대로 (V4에서 다듬음)
- NEXT/THEN 미리보기도 같은 천체 그림 (작게)
- 리소스: (색 × 레벨) 머티리얼·메시 공유 (#57 copy-on-write 규칙 유지), 새 머티리얼도 예열(#57)에 포함

**V1 검수**
- 캡처 13장 + 새 장면 `14_orb_codex`: 6색 × 7레벨 도감 (문양 켬, 같은 배경)
- 색 구분 수치: 도감에서 구슬마다 **밝은 쪽 40% 화소의 평균색**을 Lab으로 바꿔 — 같은 레벨의 서로 다른 색 쌍 ΔE(CIE76) **최소 25 이상**, 평균색의 색상각이 기준색과 **±25° 안**. 기준 6색끼리의 최소 ΔE도 같이 적는다 (비교용). 표로 보고
- 성능: #57 창 모드 측정 그대로 (BLITZ 시드 101~104, 봇 0.3초) — 프레임 p99 < 16.7ms, 33.3ms 초과 0, 첫 생성 프레임. 전후 그리기 호출 수·머티리얼 수 보고
- 테스트: 물리 상태 해시 전후 동일 (턴제 20턴·BLITZ 20초), 머티리얼·메시 공유 수 ≤ 색 × 레벨 (+ 깜빡임·성장 복제 예외), 문양 켬/끔, 테두리 맥동은 L4 이상만, 미리보기가 같은 그림을 쓴다

**V1 1차 결과** ([PR #65](https://github.com/jeongmo-dot/gravity_orb/pull/65)) — 래퍼 274/274, 캡처 14장, 색 구분 같은 레벨 최소 ΔE 27.3~32.4 · 색상각 오차 2° 이하, BLITZ 창 모드 프레임 p99 3.8ms · 33.3ms 초과 0, 물리 해시 동일. **기능 명세는 충족했지만 그림 품질은 판매 수준에 못 미친다** (Claude 캡처 검수, 2026-10-11):
1. **평면적이다** — 구에 빛과 그림자가 없어(셰이더 `unshaded`, 조명 계산 없음) 스티커처럼 보인다. 예전 광택 구슬보다 입체감이 떨어진다
2. **세로 이음매** — L2~L7 몸통 가운데에 세로 경계선이 있고, 노이즈가 좌우 반쪽에서 끊긴다 (UV 이음매)
3. **천체로 읽히지 않는다** — L1 운석·L2 달은 그냥 작은 원판이다 (불규칙한 실루엣·크레이터 없음). L6 별·L7 태양은 얼룩진 행성에 테두리를 두른 모습이라 스스로 빛나는 느낌이 없다
4. **고리와 폭발 표시가 헷갈린다** — L4 이상에 그려지는 원형 폭발 외곽선이 고리처럼 보이고, 기울어진 고리는 잘 읽히지 않는다
5. L5 가스 거인의 띠가 평평한 가로 물결이라 구의 곡면을 따라 휘지 않는다

**V1 추가 요구 1 — 그림 품질** (같은 PR)
- **구 셰이딩** (L1~L5): 화면 왼쪽 위에서 오는 빛 하나로 밝은 면 → 그림자 면(오른쪽 아래, 약 40% 어둡게) 명암을 주고, 가장자리는 어둡게(림 감쇠) + 그 색의 대기 가장자리 빛. L2~L5에는 은은한 왼쪽 위 하이라이트. 모든 무늬는 구의 곡면을 따라 휜다 (띠·대륙이 위도선처럼)
- **이음매 제거**: 무늬는 구의 3D 위치(노멀)로 만든 끊김 없는 노이즈 — 어느 각도에서도 경계선이 없어야 한다. 검사: 도감에서 몸통 세로 중심선 좌우 1px 열의 평균 차이가 주변 열끼리 평균 차이의 2배 이하
- **레벨별 정체성 강화**:

  | 레벨 | 고칠 점 |
  |---|---|
  | L1 운석 | 실루엣을 울퉁불퉁하게 (원이 아니게, 0.85~1.0R). 몸통은 어둡고 채도 낮은 바위, 그 색으로 빛나는 금(광맥)이 또렷하게. 작은 크기에서도 "돌"로 읽히게 |
  | L2 달 | 그 색의 밝은 톤 표면 + 크레이터 3~5개 (테두리는 밝고 안쪽은 어두운 명암) |
  | L3 바위 행성 | 대륙(어둡고 채도 낮게)과 바다(그 색, 채도 높게)의 대비 + 얇고 밝은 대기 테 |
  | L4 고리 행성 | 고리는 **얇은 타원** (기울기 약 20°, 납작한 비율) — 아래쪽은 몸통 앞, 위쪽은 몸통 뒤로 지나간다. 원형 테두리처럼 보이면 안 된다 |
  | L5 가스 거인 | 폭이 다른 여러 띠 + 난류 + 타원형 폭풍 1개, 띠가 구면을 따라 휜다 |
  | L6 별 | **스스로 빛난다**: 중심은 거의 흰색 → 가장자리로 갈수록 그 색. 몸통 둘레 부드러운 광채(1.0R 안), 은은한 네 방향 빛살, 느린 반짝임 |
  | L7 태양 | 별보다 큰 발광체 + 천천히 끓는 표면 무늬(쌀알 무늬) + 가장자리 어둡게 + 광채 + 천천히 솟는 홍염 2~3개 (1.0R 안) |

- **폭발 가능 표시 변경**: 몸통 둘레에 따로 그리는 원은 없앤다 (고리와 헷갈림). L4·L5는 **그 색의 가장자리 빛(림)이 밝아졌다 어두워지는 맥동**, 별·태양(L6·L7)은 광채의 크기·밝기가 맥동. 주기 `blast_blink_period` 그대로
- 그대로 지킬 것: 색 구분 (같은 레벨 ΔE ≥ 25, 색상각 ±25°), 장식 1.0R 안, 물리 해시 동일, 프레임 예산 (#57 측정 p99 < 16.7ms, 33.3ms 초과 0), 머티리얼 공유
- 캡처: `14_orb_codex` + 새 `15_orb_closeup` (한 색의 L1~L7을 3배 크기로, 그림 검수용). 몸통 이음매 검사 수치 보고

**V1 결과 — 병합** ([PR #65](https://github.com/jeongmo-dot/gravity_orb/pull/65) `87bbb83`, 2026-10-11 사용자 확인): 추가 요구 1로 구 셰이딩·이음매 제거(도감 전체 비율 1.18)·레벨별 정체성·림/광채 맥동 반영. 같은 레벨 최소 ΔE 26.8~33.7, 색상각 오차 8° 이하, 프레임 p99 3.8ms, 래퍼 275/275, 물리 해시 동일. 남은 것(L7 태양 밝기·홍염 모양, L5 바깥 테 틈)은 V4로

### V2 우주 배경·보드 (#64)
지금: 배경은 `WorldEnvironment` 단색(#060B18), 보드는 불투명 남색 판(`Backing` #10192E) + 얇은 하늘색 막대 테두리(#8EC5FF), 막힌 방향은 빨강·피버는 주황 테두리
1. **배경** (화면 전체, 보드 뒤)
   - 깊은 우주: 아주 어두운 남색 → 보라 그라데이션, 가운데가 조금 밝은 비네트
   - 성운: 절차적 구름 2~3겹 (남보라 · 짙은 청록 · 자주 계열, 채도 낮게), 아주 느리게 흐른다 (한 바퀴 90초 이상)
   - 별: 3겹 (멀고 작은 별 다수 · 중간 · 가깝고 큰 별 소수), 느린 반짝임. **시차**: 중력 전환 때 별층이 새 중력 방향으로 살짝 밀렸다 돌아온다 (가까운 층 8px · 먼 층 2px, 보드 기울기 연출 0.3초와 함께)
   - 가끔 지나가는 유성 하나 (20~40초에 한 번, 0.6초, 주로 보드 바깥)
2. **보드** (중력 우물의 창)
   - 안쪽 판: 불투명 남색 대신 **어둡고 살짝 비치는 유리** — 뒤의 성운·별이 30~40% 밝기로 비치고, 가장자리로 갈수록 조금 어두워진다
   - **중력장 선**: 안쪽에 아주 옅은 격자선이 현재 중력 벽 쪽으로 휘어 흐른다 (불투명도 0.12 이하). 전환 때 0.3초에 새 방향으로 휜다
   - 테두리: 얇은 막대 대신 **금속·유리 느낌** (안쪽 빛 + 바깥 은은한 그림자, 모서리 사선 처리). 물리 벽 위치·두께는 그대로
   - **중력 벽 빛**: 지금 중력이 향하는 벽이 은은히 밝다 (흰빛 도는 하늘색). 전환 때 0.25초에 새 벽으로 옮겨 간다
   - 막힌 방향(턴제 BLOCKED)은 그 벽이 빨갛게 맥동, 피버(BLITZ)는 테두리 전체가 주황빛으로 달아오른다 (의미는 지금과 같음)
   - **위험(DANGER)**: 점유율이 `danger_start` 이상이면 위험 배수에 따라 테두리 바깥 빛이 하늘색 → 호박색 → 빨강, ×4 이상이면 천천히 맥동하고 배경 성운에 붉은 기운이 조금 섞인다. HUD `DANGER ×n` 글자는 V3까지 그대로
3. **지킬 것**: 물리 벽·보드 크기, 보드 기울기 연출(6°), 구슬 그림(V1), 외부 에셋·후처리 없음, 물리 해시 동일
4. **검수**
   - 캡처 15장 다시 + 새 장면 `16_gravity_switch` (중력 전환 0.12초 뒤 — 벽 빛 이동·중력장 선·별 시차가 보이는 순간), `17_board_danger` (턴제 위험 ×4)
   - 대비 수치: 구슬이 없는 보드 안쪽 평균 휘도 **≤ 0.10**, 배경 별·성운 최대 휘도 **≤ 0.6**. 붐비는 BLITZ 캡처(`07`)에서 구슬 평균 휘도와 보드 안쪽 휘도의 비 보고
   - 성능: #57 창 모드 측정 (BLITZ 시드 101~104, 봇 0.3초) — p99 < 16.7ms, 33.3ms 초과 0, 전후 그리기 호출 수

**V2 1차 결과** ([PR #66](https://github.com/jeongmo-dot/gravity_orb/pull/66)) — 래퍼 280/280, 캡처 17장, 대비: 빈 보드 안쪽 평균 휘도 0.022 (≤ 0.10), 배경 최대 0.548 (≤ 0.6), 붐비는 판(`07`) 구슬/보드 휘도 비 19.1, BLITZ 창 모드 프레임 p99 3.86ms · 33.3ms 초과 0, 물리 해시 동일. 우주 배경·비치는 유리 보드·휘는 중력장 격자는 좋다. 고칠 것 (Claude 캡처 화소 측정, 2026-10-11):
1. **중력 벽 빛이 엉뚱한 곳에 몰린다** — 중력이 아래일 때(`02`) 빛이 아래 벽 가운데가 아니라 **왼쪽 아래 모서리**에 몰린다: 아래 벽 밝기가 왼쪽 x≈60에서 (127, 215, 255), 가운데부터 오른쪽은 (69, 91, 126) 안팎이고 왼쪽 벽 아래쪽도 밝다. 오른쪽으로 바꾸는 중간(`16`)에도 빛이 왼쪽 아래에 남아 있다 → 지금 중력 방향을 잘못 알려 줄 수 있다
2. **위험 ×4 테두리가 거의 안 보인다** — `17`에서 테두리 바깥 평균색 (13, 6, 25) vs 보통 `02` (3, 5, 24): 빨강이 +10 남짓. 성운의 붉은 기운도 눈에 띄지 않는다

**V2 추가 요구 1** (같은 PR)
1. **중력 벽 빛**: 지금 중력이 향하는 **벽 전체가 고르게** 밝다 — 벽 가운데가 가장 밝고 양 끝으로 조금 약해지며, 모서리에 몰리지 않는다. 전환 때는 **가까운 모서리를 돌아** 새 벽으로 0.25초에 옮겨 간다 (아래 → 오른쪽이면 오른쪽 아래 모서리를 지나서). 정반대 전환은 한쪽으로 일관되게 돈다
   - 검사: 네 방향 각각 정지 상태에서 그 벽 가운데 밝기 ≥ 그 벽 양 끝 밝기, 그리고 다른 세 벽 가운데보다 1.5배 이상 밝다 (캡처 화소 또는 렌더 테스트)
2. **위험 표시 강화**: 테두리 바깥 빛(4~10px 띠)을 위험 배수에 따라 또렷한 색으로 — ×1.5 이상 호박색 `#FFB020`, ×4 이상 빨강 `#FF3B30`이 맥동 (밝기 60% ~ 100%). ×4에서 성운의 붉은 기운도 눈에 띄게 (보드 바깥 배경 평균 R 채널 +20 이상). 보드 안쪽 휘도 한도(≤ 0.10)는 지킨다
   - 검사: `17`에서 테두리 바깥 띠의 평균색이 맥동 최저점에서도 R ≥ 90, R ≥ 2 × G, R ≥ 2 × B
3. **막힌 방향 캡처** `18_board_blocked`: 게임오버 패널 없이, 턴제 경고(BLOCKED) 상태에서 그 벽만 빨갛게 맥동하는 장면
4. 나머지 그대로: 대비 한도, 프레임 예산, 물리 해시, 외부 에셋·후처리 없음

**V2 결과 — 병합** ([PR #66](https://github.com/jeongmo-dot/gravity_orb/pull/66) `ae0a713`, 2026-10-11): 추가 요구 1로 중력 벽 빛이 그 벽 전체를 고르게 밝힘 (네 방향 가운데 0.50~0.67 vs 다른 벽 최대 0.13), 아래 → 오른쪽 전환은 가까운 모서리로, 위험 ×4 바깥 띠 최저점 (95, 24, 36) + 성운 빨강 +25, `18_board_blocked` 막힌 벽만 빨강 (R 135 vs 다른 벽 8). 대비: 빈 보드 0.022, 배경 최대 0.577, 붐비는 판 구슬/보드 16.2. 같은 PR에서 엔진을 **일반 Godot 빌드**(`C:\work\GodotStandard`)로 전환 — 스크립트 기본 경로·`project.godot`의 빈 `[dotnet]` 섹션 삭제
- 성능 판정 (Claude): Codex 환경의 창 모드 p99 18.5 → 18.9ms(+1.8%)는 변경 전후 모두 같은 환경이라 회귀가 아니다. 그 환경의 p50 8.25ms는 120Hz 수직 동기 한 칸이라 측정이 화면 주사율에 묶여 있었다. Claude 환경(같은 PC, 165Hz)에서는 p50 6.07 · p99 9.06 · 최대 12.4ms, 16.7ms 초과 0, 입력 120/120 — **통과**. 앞으로 창 모드 측정은 수직 동기를 끄고 잰다 (#65)
- 성능 묶음의 근접 탐색 검사(200개 p95 < 1ms, 3회 중 최소)는 이 PC에서 762~1,046µs로 경계에 붙어 있어 Codex 환경에서 흔들린다 → #65에서 완화
- **#65 결과** ([PR #67](https://github.com/jeongmo-dot/gravity_orb/pull/67) `c7ef7d2`): 근접 탐색 5회 중 최소 p95 ≤ 1.5ms (Claude 3회 665/620/613µs), 2D 턴 시간 검사는 장기 묶음으로 (벽 복구 3회 모두 1), 래퍼 280/280 3회 연속. 창 모드 측정 수직 동기 끔 (Claude 165Hz: p50 1.63 · p95 2.86 · p99 4.20 · 최대 10.8ms, 16.7ms 초과 0, 입력 120/120)

### V3-1 글꼴·테마·HUD (#66)
사용자 (2026-10-11): 글꼴 조합 시안 4개(오비트론 + 노토 산스 KR · 엑소 2 + 고딕 A1 · 프레도카 + 주아 · 오디오와이드 + 도현) 중 **A. 오비트론 + 노토 산스 KR**
지금: 엔진 기본 글꼴, 흰 글자만, 패널 없음. 위쪽에 SCORE·BEST·NEXT/THEN·배수·DANGER·타이머가 몰려 있고 화면 아래 약 1/4이 비어 있다 (소리 버튼과 BLOCKED 글자만). 기준 해상도 1080×1920, `canvas_items` 늘리기, 비율 유지(기본 `keep`) → 세로로 긴 폰(9:19.5~9:21)에서는 위아래에 검은 띠가 생긴다
1. **글꼴** (둘 다 SIL OFL 1.1, Google Fonts 공식 저장소)
   - 제목·숫자·영문 라벨: **Orbitron** (500·700). 숫자는 고정 폭처럼 보이게 (자릿수가 바뀌어도 흔들리지 않게)
   - 한글·본문: **Noto Sans KR** (400·500). 용량을 줄이려고 KS X 1001 한글 2,350자 + 영문·숫자·기호로 **서브셋** (글꼴 파일 합계 3MB 이하)
   - `assets/fonts/`에 글꼴과 `OFL.txt`를 함께 두고, 출처·버전을 적는다
   - 오비트론은 폭이 넓다 → 큰 숫자(턴제 점수는 이제 수백만)는 칸 너비에 맞춰 **자동으로 줄인다** (최소 크기 정함), 9,999,999까지 잘리지 않게
2. **색 토큰·Theme**: Godot `Theme` 리소스 하나로 — 글자 주색 `#E8EEFF`, 보조색 `#8EA3C8`, 강조 하늘색 `#BFE9FF`, 패널 바탕(남색 반투명 약 60%) + 얇은 하늘색 테두리 + 둥근 모서리 12px, 호박색 `#FFB020`, 위험 빨강 `#FF3B30`, 시간 초록 `#30D158`, 피버 주황 `#FF9F0A`. 흰 글자 기본값 대신 토큰을 쓴다
3. **HUD 재배치** (1080×1920 기준, 안전 영역 안)
   - 위: 가운데 **점수 패널** (작은 `SCORE` 라벨 + 큰 숫자), 오른쪽에 `BEST`, 왼쪽에 소리 아이콘 버튼. 배수(×n)·콤보/체인 줄은 점수 패널 바로 아래. DANGER 배지는 점수 패널 왼쪽 아래 (보드 테두리 색과 같은 색)
   - BLITZ 타이머: 큰 숫자 + 보드 바로 위 **시간 막대** (상한 45초 기준으로 차는 막대, 10초 이하 빨강). `+0.3s`와 시계 속도 `×1.2`는 타이머 양옆
   - **아래 받침 (빈 공간 활용)**: 보드 아래에 NEXT(크게)·THEN(작게)과 `×n`을 담은 패널. BLOCKED 경고도 이 받침 위쪽에. 손가락이 닿는 곳이지만 표시만 하고 입력을 막지 않는다 (스와이프는 화면 전체)
   - 소리 버튼은 이모지 대신 **벡터 아이콘** (스피커 켬/끔, 저장소 안에서 그린 SVG 또는 코드 드로잉)
4. **세로로 긴 화면**: 비율 유지 대신 **세로 확장**(`expand`)으로 — 배경은 화면 끝까지 채우고, HUD는 위·아래 가장자리(안전 영역)에 붙고, 보드는 가운데에서 지금 크기를 유지한다. 3D 카메라는 가로 폭 기준으로 보드 전체가 보이게
5. **점수 카운터**: 점수가 한 번에 바뀌지 않고 0.3초 동안 올라간다 (빠르게 시작해 천천히 멈춤). 큰 득점(배수 ×8 이상 등)은 숫자가 살짝 튄다. BEST 경신 순간 BEST가 반짝
6. **구슬 안 문양 끄기** (사용자 2026-10-11: "구슬 안에 심볼은 이제 삭제"): `orb_symbols_enabled` 기본값 true → **false**. 게임판·NEXT/THEN 모두 문양 없이 천체 그림만. 문양 기능과 켬/끔 경로는 지우지 않는다 — V3-2 이후 설정 화면에 접근성 항목(색각 문양)으로 다시 켤 수 있게 (Claude: 색만으로 구분하면 색각 이상이 있는 사람은 파랑·보라, 초록·청록을 헷갈릴 수 있음). 도감 캡처 `14`는 기본값(문양 없음)으로, 문양을 켠 상태는 테스트로 확인
- 바꾸지 않는 것: 게임 규칙·수치·물리, 구슬(V1)·배경·보드(V2), 시작·결과·랭킹 화면(V3-2), 이펙트(V4) — 단 점수 팝업·호령 글자는 새 글꼴만 적용
- **검수**: 캡처를 두 비율로 — 540×960(9:16)과 540×1170(9:19.5) — 주요 장면 `02`·`03`·`06`·`07`·`12`·`13`·`17`·`18`. 화면 배치 테스트에 세로로 긴 비율 추가 (HUD끼리·보드와 안 겹침, 안전 영역 안), 점수 9,999,999·BLITZ 타이머 45.0·NEXT `×8`이 잘리지 않음, 글꼴 용량, 프레임 예산

**V3-1 1차 결과** ([PR #68](https://github.com/jeongmo-dot/gravity_orb/pull/68)) — 래퍼 283/283, 스모크 3종 0, 캡처 26장 (9:16 18장 + 9:19.5 8장), 글꼴 합계 1.03MB, 물리 해시 동일, 창 모드 p99 3.75ms (Codex). 글꼴·패널·색 토큰·아래 받침·시간 막대·벡터 소리 아이콘·문양 끔은 명세대로 나왔다. Claude 캡처 검수 (2026-10-11)에서 찾은 것:
- **세로로 긴 화면에서 보드 양옆이 잘린다** (9:19.5 캡처 8장 모두). `Main3D.tscn` 카메라가 기본 `keep_aspect`(세로 기준, FOV 25°)라 화면이 길어지면 보드가 약 1.22배로 커져 좌우 벽·테두리가 화면 밖으로 나가고 가장자리 구슬이 잘린다 (`17`의 왼쪽 L2 빨강). 배치 테스트는 보드를 "화면 가운데 ±480"으로 가정하고 실제 카메라 투영을 보지 않아 통과했다 (9:16 실제 보드 테두리는 논리 y 약 450~1470)
- 소리 버튼·DANGER 배지는 화면 왼쪽 끝(x 0), BEST 패널은 오른쪽 끝(x 1080)에 붙어 좌우 여백이 없다. 스피커 아이콘은 버튼 왼쪽에 작게 치우쳐 있다
- 점수 패널의 `SCORE` 글자가 숫자와 같은 크기다 (한 라벨에 `SCORE` + 숫자를 넣고 자릿수에 따라 함께 줄임). 명세는 작은 라벨 + 큰 숫자. BEST도 같다
- `THEN` 글자가 너무 흐리다 (가장 밝은 화소 RGB 74·88·118, 보조색 `#8EA3C8`보다 훨씬 어둡다). NEXT `×8`이 마지막 구슬 테두리에 겹친다 (`07`)
- 글꼴 라이선스: `OFL.txt`에 Noto Sans KR 저작권 문구가 없다 (Orbitron 것만 있음). Orbitron은 변수 글꼴에서 정적 굵기로 뽑아 바꾼 파일인데 예약 이름 "Orbitron"을 그대로 쓴다. OFL은 수정본에 예약 이름을 쓰지 못하게 하므로, 수정하지 않은 원본을 넣는 쪽이 깔끔하다. 파일 안 이름표도 실제 굵기와 다르다 (Orbitron 두 파일 모두 "Regular", Noto 두 파일 모두 "Thin". 굵기 값 500·700·400·500 자체는 맞음)
- 범위 밖 (→ V4): NEXT/THEN의 L1 미리보기(2D)가 흰 금 간 별 모양이라 문양을 끈 지금은 문양처럼 읽히고, 게임판 L1 운석(점박이)과 다르게 보인다

**V3-1 추가 요구 1**
1. **보드가 어느 세로 비율에서도 다 보이게**: 화면이 9:16보다 세로로 길면 카메라를 가로 기준(`KEEP_WIDTH`)으로 바꾸고, FOV는 9:16에서 지금과 같은 가로 화각으로 둔다 (세로 25°를 9:16으로 환산하면 약 14.22°. 값은 코드에서 계산). 9:16이거나 더 넓은 화면은 지금 그대로 (세로 기준 25°). 화면 크기가 바뀔 때마다 다시 정한다. **9:16에서 3D 장면(보드·구슬·배경)은 지금과 화소 단위로 같아야 한다**
   - 배치 테스트: 보드 위치를 가정하지 말고 **실제 카메라로 보드 테두리 바깥 네 모서리를 화면에 투영**해서 잰다. 두 비율 모두 보드가 화면 안 (좌우 여백 16 논리 px 이상), 두 비율의 보드 가로 크기 차이 1% 이하, 시간 막대·위 HUD는 보드 위쪽에, 아래 받침은 보드 아래쪽에 겹치지 않게
   - 캡처 검사: 9:19.5 캡처에서 보드 좌우 테두리가 9:16 캡처와 같은 x 위치 (±2px)
2. **좌우 여백**: 소리 버튼·DANGER 배지·BEST 패널(아래 MAX COMBO/CHAIN 포함)도 안전 영역 안쪽으로 24 논리 px 띄운다 (위쪽과 같은 `HUD_MARGIN`). 스피커 아이콘은 버튼 가운데에, 버튼 높이의 약 45% 크기로
3. **점수·BEST 위계**: 라벨과 숫자를 나눈다. 작은 라벨 (`SCORE`·`BEST`, Orbitron 500, 보조색 `#8EA3C8`, 숫자 최대 크기의 약 40%, 자릿수와 무관하게 고정) + 큰 숫자 (Orbitron 700, 주색, 지금처럼 칸에 맞춰 자동 축소). 점수 튐·BEST 반짝은 숫자에 적용
4. **NEXT/THEN 받침 다듬기**: `THEN` 글자는 보조색 `#8EA3C8` 불투명 (THEN 구슬은 지금처럼 흐리게 둬도 된다). `×n`은 구슬 테두리에서 4 논리 px 이상 떨어지게
5. **글꼴 라이선스·이름표**
   - `OFL.txt` 맨 위에 두 글꼴의 저작권 문구를 모두 적는다. Noto Sans KR은 글꼴 파일에 든 문구 그대로: `(c) 2014-2021 Adobe (http://www.adobe.com/), with Reserved Font Name 'Source'.`
   - Orbitron은 google/fonts의 **수정하지 않은 원본 변수 글꼴** (`ofl/orbitron/Orbitron[wght].ttf`)을 그대로 넣고, Godot `FontVariation`의 `wght` 축으로 500·700을 고른다 (서브셋·정적 변환 없음). `SOURCE.md`에 경로·커밋·SHA-256을 적는다
   - Noto Sans KR 서브셋 두 파일의 이름표를 실제 굵기에 맞춘다 (Regular·Medium). 예약 이름 'Source'는 쓰지 않으므로 글꼴 이름 "Noto Sans KR"은 그대로 둔다
- 바꾸지 않는 것: 1차와 같다 (규칙·수치·물리, 구슬·배경·보드 그림, V3-2 화면, 이펙트)
- 검수: 두 비율 캡처 26장 다시, 배치 테스트 (실제 투영), 9:16 3D 영역 화소 동일, 글꼴 합계 3MB 이하, 창 모드 성능 (수직 동기 끔), 물리 해시 동일

**V3-1 추가 요구 1 결과** (PR #68 `f94e4e3`) — Claude 재검수 (2026-10-11): 래퍼 283/283, 스모크 3종 0, 캡처 26장. **긴 화면 보드 잘림 해결**: 9:19.5에서 카메라 `KEEP_WIDTH`·FOV 14.217°, 보드 테두리 투영이 두 비율 모두 x 13.28~526.72px (차이 0). 9:16 3D 영역은 1차 캡처와 화소 동일 (`02`·`17`·`18` 보드 영역 차이 0, `07`은 생성선 입자 띠 y 432~446만 다름 — 시간 연출). 좌우 24px 여백·SCORE 라벨 분리·THEN 글자·`×n` 위치·OFL 문구·Noto 이름표 좋음, Orbitron 원본 SHA-256 일치. 남은 것:
- **Orbitron 굵기가 적용되지 않는다**: 숫자·배수가 1차(정적 Bold)보다 눈에 띄게 가늘다 (`×8`의 8이 속 빈 네모처럼 보임). 헤드리스 진단에서 `FontVariation`에 `wght` 400·500·700·900 (문자열 키·정수 태그 키 모두)을 줘도 `9` 글리프 윤곽이 모두 같다 → 기본 인스턴스(400)로 그려지는 것으로 보인다
- **BEST 숫자가 패널 밖으로 나간다** (`03`·`13`·`17`·`18`의 9,999,999, 오른쪽 테두리를 약 3px 넘음). 자동 축소가 숫자 폭을 글자 크기의 0.72배로 가정하는데 Orbitron 숫자는 약 0.83배 (54px에서 7자리 313px)
- `BEST` 제목이 너무 작다 (`SCORE` 제목보다 훨씬 작아 거의 안 읽힘)

**V3-1 추가 요구 2**
1. **Orbitron 굵기 실제 적용**: 500·700이 화면에서 실제로 달라야 한다. 변수 글꼴 축을 제대로 적용하는 방법을 찾고, 이 엔진 버전에서 안 되면 **원저작자가 배포한 수정하지 않은 정적 파일** (Medium·Bold, 출처 저장소의 릴리스·빌드 산출물)을 쓴다. 직접 만든 인스턴스·서브셋은 쓰지 않는다 (예약 이름). `SOURCE.md`에 경로·커밋·SHA-256
   - 검사: 굵기가 적용됐음을 수치로 — 헤드리스에서 500과 700의 글리프 윤곽(또는 획 폭)이 다르거나, 캡처에서 점수 숫자 잉크 비율이 700일 때 500보다 15% 이상 크다
2. **숫자 맞춤을 실제 글자 폭으로**: 자릿수 × 계수 대신 그 라벨의 실제 글꼴(굵기 포함)로 `get_string_size`를 재서, 패널 안쪽 여백 좌우 8 논리 px 이상을 남기는 가장 큰 크기를 고른다 (최소 크기 아래로는 안 내려감). 점수·BEST 모두. 배치 테스트에 9,999,999에서 숫자 폭 ≤ 칸 폭 − 16 확인
3. **제목 크기 통일**: `SCORE`·`BEST` 제목을 같은 크기로 (약 22 논리 px, 보조색, 고정)
- 검수: 두 비율 캡처 (`03`·`06`·`13`·`17` 위 HUD 확대), 굵기 검사, 래퍼, 물리 해시 동일

**V3-1 결과 — 병합** ([PR #68](https://github.com/jeongmo-dot/gravity_orb/pull/68) `d3054e0`, 2026-10-11): 추가 요구 2로 Orbitron 축 키를 문자열 `"wght"`에서 TextServer 숫자 태그(`name_to_tag("wght")` = 2003265652)로 바꿔 500·700이 실제로 갈리고 (헤드리스 `9` 윤곽이 기본 굵기와 다름, 캡처에서 숫자·`×8`이 1차 정적 Bold처럼 굵음), 숫자 맞춤은 그 라벨의 실제 글꼴로 `get_string_size`를 재서 좌우 8px 여백을 남긴다 (BEST 9,999,999가 9:16에서 x 417~519, 패널 테두리 410·527 안). `SCORE`·`BEST` 제목은 같은 22px. Claude 재검수: 래퍼 283/283, 스모크 3종 0, 캡처 26장, 물리 해시 동일, 창 모드 (수직 동기 끔, 165Hz) p50 2.05 · p95 3.65 · p99 5.14 · 최대 12.8ms, 16.7ms 초과 0, 입력 120/120 (#65 때 p99 4.20ms 대비 +0.9ms — 글꼴·패널 HUD 몫, 예산 안). 남은 것 → V4: NEXT/THEN의 L1 미리보기 그림

### V3-2 시작·결과·랭킹·설정 화면 (#67)
사용자 (2026-10-11): 화면 시안 3개 (A 궤도 무대 · B 천체 도감 · C 보드 위 패널) 중 **A. 궤도 무대**
지금 (캡처 `01`·`04`·`09`·`10`·`11`): 엔진 기본 버튼과 회색 패널. 시작 화면은 제목 글자만 있고, 기록이 없는 모드는 `BEST 0`, 소리 버튼은 이모지. 결과는 글자 줄 나열, 랭킹은 표. V3-1 글꼴·Theme은 게임 중 HUD에만 적용돼 있다
1. **시작 화면**
   - 배경: V2 우주 배경(성운·별)이 그대로 보인다 (불투명 패널로 가리지 않음)
   - 로고: 가운데 위에 `GRAVITY` / `ORB` 두 줄 (Orbitron 700, 주색). 아래 작은 부제 `중력을 바꿔 합쳐라` (Noto 400, 보조색)
   - 로고 위 **고리 행성**: V1 천체 그림 그대로 (L4 고리 행성, 청록). 게임판 구슬과 같은 셰이더로 크게 (화면 폭의 약 22%) 그리고 천천히 자전 (한 바퀴 약 20초). 로고를 감싸는 얇은 궤도 타원 1~2개 (하늘색, 불투명도 30~50%)와 그 위를 천천히 도는 작은 천체 1~2개 (L1·L2, 한 바퀴 약 12초)
   - **모드 카드 두 장** 나란히: 왼쪽 BLITZ (번개 아이콘, 호박색 `#FFB020`), 오른쪽 CLASSIC (모래시계 아이콘, 하늘색 `#BFE9FF`). 카드 안에 아이콘, 모드 이름 (Orbitron 700), 한 줄 설명 (`시간 버티기` / `턴제 퍼즐`, Noto), BEST 숫자 (Orbitron, 천 단위 쉼표, V3-1처럼 실제 글자 폭으로 칸에 맞춰 축소). 기록이 없으면 `BEST —`. 마지막으로 한 모드의 카드는 그 모드 색 테두리
   - 아래 아이콘 줄: 랭킹 (트로피) · 소리 (V3-1 스피커 켬/끔 아이콘) · 설정 (톱니). 모두 저장소 안 벡터 아이콘, 누르는 칸은 88 논리 px 이상
2. **결과 패널** (게임판은 뒤에 어둡게 남김)
   - 제목 `TIME UP` / `GAME OVER` (Orbitron 700, 위험 빨강 `#FF3B30`)
   - 점수 패널: 작은 `SCORE` 라벨 + 큰 숫자 (쉼표). 0에서 최종 점수까지 0.6초 동안 올라간다
   - 기록 배지: 1위면 `최고 기록!`, 2~10위면 `새 기록 · n위`. 호박색 배지로, 점수가 다 오른 뒤 톡 튀며 나타난다. 기록이 아니면 그 자리에 BEST 숫자를 작게
   - 기록 칸 2×2: BLITZ는 버틴 시간 (초록) · 최대 체인 · 대폭발 · 피버, 턴제는 턴 수 · 최대 콤보 · 최고 천체 (`ScoreManager.max_level_reached`를 `L5 가스 거인`처럼) · 막힌 방향
   - 버튼: 하늘색으로 채운 큰 `다시 하기` (남색 글자) 한 줄, 그 아래에 테두리 버튼 `랭킹` · `모드 선택` 나란히
3. **랭킹 화면**: 제목 `랭킹`, BLITZ/CLASSIC 탭 (선택된 탭은 하늘색으로 채움), 10줄. 각 줄은 순위 (1·2·3위는 금·은·동 색), 점수 (Orbitron, 쉼표, 오른쪽 정렬), 체인/콤보 (`체인 14`), 날짜 (작게, 보조색). 빈 줄은 `—`를 흐리게. 방금 기록한 줄은 하늘색 테두리 + 지금의 맥동. 아래 `닫기`
4. **설정 패널** (톱니): `소리` 켬/끔, `색각 문양` 켬/끔 (구슬 안 문양, 기본 끔 — §12-U.2, #66). 둘 다 저장 파일의 설정 구역에 저장 (`sfx_muted`는 기존 키, 문양은 새 키 하나). 문양을 바꾸면 다음 판부터가 아니라 바로 게임판·NEXT/THEN에 반영. 아래 `닫기`
5. **버튼 상태·전환**
   - 모든 버튼·카드: 누름 (0.96배 + 테두리 밝게, 0.08초), 마우스 올림 (테두리 밝게), 키보드·패드 초점 테두리. 패널은 V3-1 Theme 스타일 (남색 반투명 + 하늘색 테두리 + 둥근 12px)
   - 시작 → 게임: 시작 화면이 0.25초에 사라지며 HUD가 나타난다. 결과 패널: 뒤 어둡게 0.2초 + 패널 0.92 → 1.0배 (살짝 튐) 0.25초. 랭킹·설정: 아래에서 0.25초에 올라오고, 닫을 때는 반대로
   - 전환 중 두 번 눌러도 한 번만 처리한다 (게임 두 번 시작 금지). 전환 때문에 입력이 0.3초 넘게 막히지 않는다
6. **세로로 긴 화면**: 네 화면 모두 V3-1처럼 `expand` + 안전 영역. 늘어난 높이는 로고와 카드 사이, 패널 위아래 여백으로 나눈다
- 바꾸지 않는 것: 게임 규칙·수치·물리, 구슬·배경·보드 그림 (V1·V2 — 시작 화면의 고리 행성은 V1 그림을 그대로 쓴다), 게임 중 HUD (V3-1), 이펙트 (V4), 저장 형식 (설정 키 하나 추가만)
- **검수**: 두 비율 (540×960·540×1170) 캡처 — `01` 시작, `04` 턴제 결과, `09` BLITZ 결과, `10` 랭킹, `11` 새 기록 결과, 새 `19_settings`, 새 `20_start_no_record` (기록 없는 첫 실행). 배치 테스트 (두 비율, 겹침 없음·안전 영역 안·누르는 칸 88px 이상), 점수 9,999,999와 랭킹 10줄이 잘리지 않음, 전환 중 두 번 누름 테스트, 문양 설정 저장·즉시 반영 테스트 (사용자 저장 파일 대신 임시 경로), 시작 화면 정지 상태 창 모드 5초 (수직 동기 끔) 프레임 p99 < 16.7ms, BLITZ 창 모드 측정, 물리 해시 동일

**V3-2 1차 결과** ([PR #69](https://github.com/jeongmo-dot/gravity_orb/pull/69)) — 래퍼 285/285, 스모크 3종 0, 캡처 40장 (두 비율 20장씩), 물리 해시 동일, 시작 화면 정지 p99 1.72ms, BLITZ 창 모드 p99 5.93ms (Codex). 결과 패널 (점수 쉼표·기록 2×2·버튼 세 개)과 설정 패널, `BEST —`, 문양 설정 저장·즉시 반영은 명세대로 나왔다. Claude 캡처 검수 (2026-10-11)에서 찾은 것:
- **시작 화면 로고와 행성이 겹친다**: 고리 행성 아래쪽이 `GRAVITY` 글자에 덮이고, 도는 작은 보라 천체(L2)가 `GRAVITY`·`ORB` 글자 위를 지나간다 (`01`·`20` 두 비율 모두)
- 시작 화면 행성이 **2D 미리보기 그림**(`OrbVisual`)이다 — 명세는 게임판 구슬과 같은 셰이더 (빛·그림자·림). 회신에 이 결정이 적혀 있지 않다
- **고르지 않은 모드 카드가 꺼진 것처럼 보인다**: 마지막 모드가 아닌 카드는 이름·설명이 회색이라 눌러도 안 될 것 같다 (`20`에서 BLITZ, `01`에서 CLASSIC). 카드 글자가 모두 Noto이고 이름·설명이 같은 크기다 (명세: 이름 Orbitron 700, 설명 작게, BEST 숫자 Orbitron)
- 시작 화면 아래쪽 약 1/3이 비어 있다 (9:16 캡처에서 카드 끝 y 565 → 아이콘 y 875). 아래 아이콘 세 개는 테마 없는 검은 네모
- **랭킹 패널** 위아래가 크게 비어 있고 (9:16 캡처에서 테두리 안 위아래 각 약 120px = 논리 240px, 9:19.5는 더 큼) 내용 덩어리가 가운데 떠 있다. `닫기`는 테마 없는 회색 막대. 선택된 탭은 명세(하늘색 채움 + 남색 글자)와 다르게 어두운 채움. 점수가 Noto
- 결과 기록 2×2의 값이 라벨과 같은 작은 Noto 글자다. 턴제 `턴 수`가 초록 (초록은 BLITZ 시간 전용). `블라스트` → 게임 용어는 `대폭발`. 새 기록은 배지가 아니라 호박색 글자

**V3-2 추가 요구 1**
1. **로고와 행성 분리**: 고리 행성(고리 포함)은 로고 글자 위쪽에 16 논리 px 이상 떨어져 온전히 보이게. 도는 천체는 로고 글자 뒤로 지나가거나 (그리는 순서) 궤도가 글자 영역을 피하게. 배치 테스트: 행성 사각형과 로고 글자 사각형이 겹치지 않음, 도는 천체가 한 바퀴 동안 글자 위에 그려지지 않음
2. **시작 화면 행성은 V1 셰이더로**: 게임판 구슬과 같은 `CelestialOrbArt` 머티리얼 (L4 청록, 빛·그림자·림·고리). 방법은 자유 (SubViewport 또는 3D 장면 노드). 작은 도는 천체도 같은 셰이더면 좋고, 어려우면 2D 그대로. 시작 화면 정지 p99 < 16.7ms 유지
3. **모드 카드**
   - 두 카드 모두 켜진 모양: 이름은 주색, 아이콘은 그 모드 색 (BLITZ 호박색, CLASSIC 하늘색). 마지막 모드는 그 모드 색 테두리 + 아주 옅은 같은 색 바탕으로만 구분
   - 글자 위계: 모드 이름 Orbitron 700 크게, 설명 (`시간 버티기` / `턴제 퍼즐`) Noto 작게·보조색, BEST 숫자 Orbitron
4. **시작 화면 세로 배치**: 로고 묶음 · 카드 · 아이콘 줄 사이 빈 공간이 비슷하게 (가장 큰 빈 공간이 가장 작은 것의 1.5배 이하, 두 비율 모두). 카드는 높이를 키워도 된다. 아래 아이콘 세 개는 V3-1 패널 스타일 (남색 반투명 + 하늘색 테두리 + 둥근 12px, HUD 소리 버튼과 같은 모양)
5. **랭킹 패널**: 패널 높이를 내용에 맞추거나 (위아래 안쪽 여백 각 40 논리 px 이하) 줄 높이를 늘려 채운다. 제목은 패널 위쪽에. `닫기`는 결과 패널의 테두리 버튼과 같은 스타일. 선택된 탭은 하늘색 `#BFE9FF` 채움 + 남색 글자. 점수 숫자는 Orbitron (쉼표)
6. **결과 기록 2×2**: 값은 Orbitron (라벨의 약 1.6배), 라벨은 Noto 작게·보조색. 초록은 BLITZ `버틴 시간`에만. `블라스트` → `대폭발`. 새 기록은 호박색 배지 (호박색 테두리·옅은 바탕, 점수가 다 오른 뒤 톡)
- 검수: 두 비율 캡처 `01`·`04`·`09`·`10`·`11`·`19`·`20` 다시, 배치 테스트 (행성·로고 비겹침, 빈 공간 비율), 시작 화면 정지 p99, 물리 해시 동일

**V3-2 추가 요구 1 결과** (PR #69 `409b613`) — Claude 재검수 (2026-10-11): 래퍼 285/285, 스모크 3종 0, 캡처 40장, 물리 해시 동일. 결과 패널 (Orbitron 값·`대폭발`·호박색 배지·초록은 BLITZ 시간만), 랭킹 (내용에 맞춘 패널·하늘색 탭·테두리 `닫기`·Orbitron 점수), 모드 카드 (두 장 모두 켜진 모양·Orbitron 이름), 테마 아이콘 줄, 셰이더 행성 (`SubViewport`, 숨으면 렌더 끔) 좋음. 실제 창에서 시작 화면을 2.5초 간격으로 세 번 찍어 보니 (캡처는 정지 한 장이라 안 보임) 남은 것:
- **행성이 바람개비처럼 돈다**: 자전을 화면 축(`rotation.z`)으로 돌려서 몸통 줄무늬가 화면 안에서 빙글 돌고, 고정된 고리와 각도가 계속 어긋난다
- **작은 천체가 그려진 궤도를 따라가지 않는다**: 궤도선은 납작한 타원인데 천체는 반지름 245·142의 원으로 돈다. 그래서 파란 L1이 `GRAVITY`의 `GR` 위를 지나간다 (2.5초 프레임). 배치 테스트는 궤도선 사각형만 봐서 통과했다
- 행성이 작다: 몸통 지름이 화면 폭의 약 14% (540 폭 캡처에서 약 76px, 명세 약 22%)
- 전체 묶음이 위로 쏠려 있다: 위 여백 (궤도 위 끝까지) 약 92px, 아래 여백 (아이콘 아래) 약 195px (9:16 캡처, 9:19.5는 113 / 245px)

**V3-2 추가 요구 2** (시작 화면만)
1. **자전 축**: 행성의 극축 (고리 면에 수직인 축, 고리 기울기와 맞춤)으로 돌려서 줄무늬가 고리 방향으로 흘러가게. 화면 축 회전 금지. 빛은 지금처럼 화면 기준 고정
2. **도는 천체는 그려진 궤도 타원 위로**: 같은 중심·반지름·기울기의 타원 위를 움직인다. 궤도 타원과 도는 천체 전체 (천체 반지름 포함)는 로고 글자 위 16 논리 px 이상. 배치 테스트는 한 바퀴를 64번 나눠 천체 위치를 재서 로고 글자 사각형과 안 겹치는지 본다
3. **행성 크기**: 몸통 지름을 화면 폭의 약 20~22%로 (고리는 그 비율대로). 궤도 타원도 같이 키우되 2번 조건 유지
4. **세로 균형**: 위 여백 (안전 영역 위 → 궤도 위 끝)과 아래 여백 (아이콘 줄 아래 → 안전 영역 아래)의 차이가 1.5배 이하. 두 비율 모두. 지금의 로고 · 카드 · 아이콘 사이 간격 조건도 유지
- 검수: 실제 창 시작 화면을 일정 간격으로 여러 장 찍어 (예: 0·2.5·5초) 자전 방향과 천체 위치 확인, 두 비율 `01`·`20` 캡처, 배치 테스트, 시작 화면 정지 p99, 물리 해시 동일

**V3-2 결과 — 병합** ([PR #69](https://github.com/jeongmo-dot/gravity_orb/pull/69) `9921ef6`, 2026-10-11): 추가 요구 2로 행성은 고리 면 법선(극축)으로 자전 (줄무늬 기울기가 고리와 맞은 채 흐름), 작은 천체는 그려진 타원식 위로 (한 바퀴 64점 검사, 로고와 최소 19.8px / 9:19.5 32.4px), 몸통 지름 화면 폭의 21.05%, 위/아래 여백 비 1.23 (9:16) · 1.41 (9:19.5). 캡처 도구에 시간차 시작 화면 `21_start_screen_t2_5`·`22_start_screen_t5_0` 추가. Claude 재검수: 래퍼 285/285, 스모크 3종 0, 캡처 44장 (두 비율 22장씩, `01`·`21`·`22`로 움직임 확인), 시작 화면 정지 p99 1.51ms, 물리 해시 동일. 남은 것 → V5: 행성 `SubViewport` 해상도
- **알려진 버그 (2026-10-11 사용자 제보 → #73)**: 결과 패널에서 랭킹을 열었다 닫으면 결과 패널 세 버튼이 모두 꺼진 채 남는다. 원인: `GameOverPanel._take_action()` 1회 잠금이 갔다가 돌아오는 랭킹 버튼에도 걸리고, 돌아올 때 풀지 않음 → **고침** ([PR #75](https://github.com/jeongmo-dot/gravity_orb/pull/75) `66adcc4`): `DebugHud._on_ranking_closed`가 결과로 돌아갈 때 `GameOverPanel.restore_actions_after_ranking()` 호출 — 결과 패널이 보일 때만 잠금을 풀고 세 버튼을 켠다. 회귀 테스트 `test_result_actions_restore_after_two_ranking_round_trips` (탭 전환 포함 왕복 2회, 다시 하기·모드 선택 신호 1회)

### V4 이펙트 — A+C 섞기 (#69)
사용자 (2026-10-11): 연출 시안 3개 (A 우주 물리 · B 네온 아케이드 · C 천체 현상) 중 **A+C 섞기** — 자주 일어나는 것은 A처럼 가볍게, 가끔 오는 큰 순간은 C처럼 크게
지금: 합체 = 그 색 입자 10개 + 색 효과 선·점 + 구슬 튐. 대폭발 = 흰·혼합색 토러스 고리 2개 (0.35초) + 색 파편 + 흰 불꽃 16개 + 점광원 + **화면 전체 흰 번쩍임** + 카메라 흔들림. L6·L7이 생겨도 따로 연출이 없다. 호령·점수 팝업은 V3-1 글꼴만 바뀜
단계: **V4-1** 반응 연출 + 그림 남은 것 (#69) → V4-2 호령·점수 팝업·색 효과 선·피버 (다음)

**V4-1 요구**
1. **작은 합체** (결과 L2~L5, A): 그 색 별가루 약 12개 (작은 점이 바깥으로 0.6~0.8초에 흩어지며 사라짐) + 얇은 하늘색 고리 하나 (결과 구슬 반지름에서 약 2배까지, 0.5초). 지금의 색 입자 10개를 대체. 구슬 튐·색 효과 표시는 그대로
2. **L6·L7 탄생** (결과 L6 이상 합체, C): 0.25초 동안 그 색·흰 입자 약 14개가 결과 구슬로 나선을 그리며 빨려 들어간 뒤 → 신성: 흰 중심 빛이 줄어들며 그 색 빛무리가 반지름 약 2.5배까지 퍼진다 (0.8초) + 얇은 고리. L7은 테두리에서 솟는 고리 모양 홍염 호 2~3개를 1초 더. 흔들림은 L4 대폭발 수준
3. **L4 대폭발** (A + 작은 C): 얇은 중력파 고리 2겹 (흰·하늘색, 그 레벨의 밀어내기 반경까지, 0.6초) + 두 색의 작은 성운 빛무리 (0.4초) + 두 색 파편. **화면 전체 번쩍임 없음**. 흔들림은 지금의 절반
4. **L5 이상 대폭발** (C): 폭발 지점 둘레만 흰 번쩍임 → 두 색이 섞인 **초신성 성운**이 밀어내기 반경까지 퍼지고 1.2초에 걸쳐 사라짐 + 얇은 중력파 고리 + 반짝이는 별 10여 개. 화면 전체 번쩍임은 L6 이상만, 알파 0.15 이하. 흔들림은 지금 수준
5. **번쩍임 안전**: 화면 전체 번쩍임은 1초에 3번을 넘지 않는다 (연쇄로 대폭발이 몰려도, BLITZ 피날레 포함). 넘치는 것은 건너뛴다
6. **성능**: 새 연출 노드는 모두 #57처럼 미리 만들어 재사용 (풀)하고 판 시작 전에 예열 (첫 사용 멈춤 없음). BLITZ 창 모드 (수직 동기 끔) p99 < 16.7ms·33.3ms 초과 0. 대폭발 3개 + 합체 10개가 한꺼번에 나는 장면도 따로 잰다
7. **그림 남은 것** (V1·V3-1에서 넘어온 것)
   - **L7 태양을 L6 별보다 밝고 화려하게**: 밝은 쌀알 무늬 (작고 밝은 세포 무늬가 천천히 끓음), 테두리 홍염은 덩어리 대신 고리 모양 호 2~4개. 같은 크기 캡처에서 L7 몸통 평균 휘도 > L6
   - **L5 바깥 얇은 테**가 몸통과 떨어져 보이는 틈을 없앤다
   - **NEXT/THEN L1 미리보기** (2D): 흰 금 간 별 모양 대신 게임판 L1 운석처럼 울퉁불퉁한 가장자리 + 점박이 무늬. 문양으로 읽히지 않게
- 바꾸지 않는 것: 규칙·수치·물리 (밀어내기 반경·힘 그대로 — 그림만), HUD·화면 (V3), 호령·점수 팝업·색 효과 선·피버 (V4-2), 소리
- **검수**: 새 캡처 `23_merge_stardust` (L3 합체), `24_birth_l6`, `25_birth_l7`, `26_blast_l4`, `27_blast_l6` — 각각 연출 중간 두 시점 (진행이 보이게) + `14_orb_codex`·`15_orb_closeup` 다시 (L7·L5) + NEXT L1이 보이는 장면. 화소 검사: L7 몸통 휘도 > L6, L4 대폭발 중 폭발 반경 밖 화면 평균 휘도 상승 0.03 이하, 화면 전체 번쩍임 1초 3회 이하 (자동). 창 모드 성능, 물리 해시 동일

**V4-1 1차 결과** ([PR #71](https://github.com/jeongmo-dot/gravity_orb/pull/71)) — 래퍼 288/288, 스모크 3종 0, 캡처 64장, 물리 해시 동일, 동시 부하 (대폭발 3 + 합체 10) p99 0.99ms, 번쩍임 1초 3회 제한·L4 반경 밖 휘도 상승 0.00006, 노드 사전 풀링 (Codex). 별가루·탄생 흡입·신성·번쩍임 정책·L5 테·NEXT L1 (흰 별 모양 없어짐)은 좋다. Claude 캡처 검수 (2026-10-11)에서 찾은 것:
- **고리가 모두 납작한 타원**이다 (합체 고리·신성 고리·대폭발 중력파, 가로:세로 약 1.4~2:1). 위에서 내려다보는 판에서 기울어진 행성 고리처럼 읽혀 L4 고리 행성과 헷갈린다 (V1에서 원형 폭발 외곽선을 지운 이유와 같음). 밀어내기는 판 위 원이므로 그림도 원이어야 한다
- **성운이 바람개비 소용돌이**다: 팔 8개가 한 점으로 모이는 회전 대칭 무늬라 은하·최면 무늬처럼 보이고, 명세의 초신성 (퍼지는 껍질)과 다르다. L6 대폭발 (`27_b`)에서는 이 소용돌이가 판 전체를 덮는다
- 연출 캡처가 빈 무대에서 찍혀 있어 **구슬이 가득한 판에서 성운이 구슬을 가리는지** 알 수 없다
- **L7 홍염이 머그잔 손잡이처럼** 보인다: 몸통과 같은 색의 굵고 불투명한 고리 3개가 같은 크기로 붙어 있다. L7 몸통 휘도가 L6보다 겨우 0.5% 높다 (0.79557 vs 0.79135) — "L6보다 밝고 화려하게"가 눈으로는 안 느껴진다
- 성능은 고정 120fps 동시 부하만 쟀다 — 명세의 BLITZ 창 모드 측정이 빠졌다

**V4-1 추가 요구 1**
1. **고리는 판 위의 원**: 합체·신성·대폭발 고리 모두 화면에서 가로:세로 1 ± 0.05. 테스트로 투영된 고리 비율 확인
2. **성운을 초신성 껍질로**: 부드러운 둥근 빛무리 + 바깥으로 퍼지는 조금 더 밝은 테두리 (껍질), 얼룩진 잡음 무늬로 두 색이 섞인다. 한 점으로 모이는 팔·회전 대칭 무늬·날카로운 중심 없음. L4의 작은 성운도 같은 모양으로 작게
3. **구슬이 가려지지 않게**: 성운·빛무리는 구슬 **뒤** (판 유리와 구슬 사이)에 그리고, 성운 안에서도 구슬이 또렷하게. 새 캡처 `28_blast_l5_crowded`·`29_blast_l6_crowded` (07처럼 구슬이 가득한 판에서 대폭발 중간, 두 시점) — 성운 영역의 구슬/배경 휘도 비 4 이상 (평소 07은 약 16)
4. **L7 홍염**: 가늘고 끝이 가늘어지는 밝은 호 2~4개, 반투명 발광 (몸통보다 밝은 노랑·흰색 쪽), 크기 제각각 (몸통 지름의 15~30% 높이), 천천히 모양·위치가 변함. 굵은 고리·같은 크기 금지. **L7 몸통 평균 휘도 ≥ L6 × 1.1** (`15` 같은 크기 비교)
5. **BLITZ 창 모드 측정** (`run_blitz_responsiveness_measurement`, 수직 동기 끔) p99·33.3ms 초과·입력 보고 (#64·#65와 같은 방식)
- 검수: 두 비율 캡처 `23`~`29` (각 두 시점) + `15`, 고리 비율·휘도·구슬/배경 비 화소 검사, 창 모드 성능, 물리 해시 동일

**V4-1 결과 — 병합** ([PR #71](https://github.com/jeongmo-dot/gravity_orb/pull/71) `bf14f32`, 2026-10-11): 추가 요구 1로 고리는 모두 판 위 원 (가로:세로 0.95~1.05), 성운은 회전 팔 없는 얼룩진 두 색 초신성 껍질로 구슬 뒤 (`z=-0.24`, 유리 `-0.31` 앞)에 그림, 혼잡 판 (`28`·`29`) 성운 영역 구슬/배경 휘도 비 L5 4.65 · L6 7.55, L7 홍염은 크기 다른 가는 반투명 호 3개, L7 몸통 휘도 L6의 1.137배. Codex 보고: 래퍼 291/291, BLITZ 창 모드 (수직 동기 끔) p99 4.31ms · 33.3ms 초과 0 · 입력 120/120, 동시 부하 p99 0.84ms, 물리 해시 동일. Claude 검수: Codex가 만든 캡처 (`15`·`23`~`29`)를 직접 확인하고 PR 상태 확인 후 병합 — 사용자 요청으로 이번엔 Claude 재실행 (래퍼·캡처·측정) 생략

### V4-2 호령·점수 팝업·색 효과·피버 — A+C 같은 원칙 (#71)
사용자 (2026-10-11): V4-2도 **A+C 원칙**으로 명세 작성 — 자주 나오는 것은 A처럼 깔끔하게, 드문 큰 순간만 C처럼 반짝이게
지금
- 호령 (`Hud._show_callout`): 콤보 단계 (턴제 3·5·8·12, BLITZ 5·10·15·20·30)마다 `NICE!`·`GREAT!`·`AMAZING!`·`INCREDIBLE!`·`UNSTOPPABLE!`이 화면 가운데에 0.6 → 1.15배로 튀고 0.8초에 사라진다. 단계와 상관없이 모양이 같다
- 점수 팝업 (`ScorePopup`): `+1240`처럼 **쉼표 없음**. 합체는 결과 색, 대폭발·잭팟은 흰 글자 + 금색 6px 테두리, 피날레는 금색. 1,000점 이상이면 좌우로 떨린다 (±3px)
- 색 효과 표시 (§12-P.2): PUSH 결과 색 고리 + 바깥 선 6개, PULL 수축 고리 + 점, SHAKE 판 테두리 떨림 + 초록 물결, LIFT 노란 빛줄기. V4-1의 합체 별가루·고리와 **고리가 두 겹**으로 겹친다
- 피버: `FEVER ×2` 주황 띠가 화면을 가로질러 들어왔다 사라지고, 화면 가장자리 주황 비네트 (알파 0.12), 판 테두리 주황 (V2). 끝날 때 띠 없이 사라짐. BLITZ 끝의 `TIME UP`은 호령과 같은 튐

요구
1. **호령 — 단계별로 커지게**
   - 1~3단계 (`NICE!`·`GREAT!`·`AMAZING!`, A): Orbitron 700, 얇은 어두운 테두리, 0.9 → 1.0배로 살짝 커지며 8 논리 px 떠오른 뒤 사라짐 (전체 0.8초). 색은 단계마다 하늘색 `#BFE9FF` → 주색 `#E8EEFF` → 호박색 `#FFB020`
   - 4~5단계 (`INCREDIBLE!`·`UNSTOPPABLE!`, C): 금색 `#FFD54A`, 글자 뒤 부드러운 금빛 (알파 0.3 이하), 네 갈래 별 반짝임 3~5개가 글자 둘레에서 깜박임, 1.0초. 5단계는 별이 한 바퀴 돌며 흩어짐
   - `TIME UP` (BLITZ 끝)도 같은 글꼴 체계로: 위험 빨강 `#FF3B30`, C처럼 별 대신 짧게 퍼지는 빨간 얇은 고리 하나
2. **점수 팝업**
   - 모든 숫자에 천 단위 쉼표 (`+48,600`). 계산식 줄 (`120 ×8 ×2`)도 Orbitron 500, 보조색
   - 보통 (A): 합체는 결과 색 (밝게), 어두운 얇은 테두리. 0.6 → 1.1 → 1.0배 튐 + 위로 떠오름은 그대로, **1,000점 이상 좌우 떨림은 없앰** (대신 크기 규칙으로 큰 점수가 커 보임)
   - 큰 점수 (C): 대폭발·잭팟·배수 ×8 이상·피날레는 금색 `#FFD54A` + 금빛 (알파 0.3 이하) + 작은 네 갈래 별 1~2개. 지금의 흰 글자 + 금색 6px 테두리는 없앰
3. **색 효과 표시를 별가루 체계로** (기능·반경·세기는 그대로, 그림만)
   - 합체 한 번에 **고리는 한 겹만**: 색 효과가 켜져 있으면 V4-1 합체 고리 대신 그 색 효과의 모양을 쓴다 (별가루는 그대로)
   - PUSH (빨강·보라·청록): 얇은 고리가 `r_result` → `R`로 퍼지고 별가루가 바깥으로. 빨강만 고리가 조금 더 굵고 밝게
   - PULL (파랑): 고리가 `R` → `r_result`로 줄어들고, 별가루가 안쪽으로 나선을 그리며 빨려 듦 (V4-1 강착과 같은 모양, 작게)
   - SHAKE (초록): 판 테두리 떨림은 그대로, 초록 물결은 판 끝까지 퍼지는 얇은 원 하나 (V4-1 고리와 같은 두께)
   - LIFT (노랑): `R` 안 구슬에서 중력 반대 방향으로 솟는 짧은 별가루 줄기 (빛줄기 대신)
4. **피버**
   - 들어올 때 (C): `FEVER ×2` 글자가 Orbitron 700 호박색으로 가운데에 나타나며, 얇은 빛줄기 하나가 화면을 가로질러 지나간다 (혜성 꼬리처럼, 0.4초). 띠 배경은 없애고 글자 둘레 별 반짝임 3개
   - 피버 동안 (A): 주황 비네트 대신 화면 가장자리의 **옅은 호박색 성운 빛** (알파 0.12 이하, 천천히 흐름). 판 테두리 주황은 그대로
   - 끝날 때: 성운 빛이 0.3초에 사라지고 `FEVER` 글자 없음 (지금처럼)
5. **읽기·안전**: 호령·팝업 글자는 V3-1 위 HUD·아래 받침과 겹치지 않는다. 화면 전체 번쩍임 없음 (V4-1 정책 그대로). 반짝임 별은 화면에 동시에 20개 이하
6. **성능**: 별 반짝임·빛줄기·성운 빛 노드는 미리 만들어 재사용 (풀)·예열. BLITZ 창 모드 (수직 동기 끔) p99 < 16.7ms·33.3ms 초과 0, 피버 중 측정 포함
- 바꾸지 않는 것: 규칙·수치·물리·점수 계산, 호령 단계 기준, HUD·화면 배치 (V3), V4-1 반응 연출 (합체 고리를 색 효과로 대신하는 것 제외), 소리
- **검수**: 두 비율 캡처 — `30_callout_great`, `31_callout_unstoppable` (두 시점), `32_popup_merge`, `33_popup_blast_big` (쉼표·금색), `34_color_push`·`35_color_pull`·`36_color_shake`·`37_color_lift` (각 두 시점), `38_fever_start` (두 시점)·`39_fever_running`, `08_blitz_time_up` 다시. 화소 검사: 합체 한 번에 고리 한 겹, 팝업 쉼표 (텍스트 검사), 반짝임 별 동시 20개 이하. 창 모드 성능, 물리 해시 동일

**V4-2 결과 — 병합** ([PR #73](https://github.com/jeongmo-dot/gravity_orb/pull/73) `3183bf2`, 2026-10-11, 1차 통과): 새 `CosmicSparkle`·`CosmicRing2D` (풀), 점수 팝업 세로 공간 180px (큰 숫자와 계산식 분리, 표시 위치는 위·아래 HUD 안전 구역 안으로 제한). Codex 보고: 래퍼 293/293, 캡처 106장, BLITZ 창 모드 (수직 동기 끔) p99 4.99ms · 피버 구간 p99 5.29ms · 33.3ms 초과 0 · 입력 120/120, 물리 해시 동일. Claude 검수: Codex 캡처 `30`~`39`·`08` 직접 확인 (호령 단계 색·금색 별, `+1,280`·금색 `+48,600`, 색 효과 고리 한 겹·PULL 수축·LIFT 고리 없음, 띠 없는 피버 빛줄기, 빨간 `TIME UP` 고리) — 재실행 없음. **V4 단계 끝**

## 12-W. 행성 컬렉션 — 색 = 행성 6종, 두 모드 같은 색 (기획서 0.12 — #74·#75)
사용자 (2026-10-12): "턴제와 블리츠 모두 같은 색깔 구성이 되어야 할 것 같고, 청록이랑 파랑이 잘 구분이 안돼" → "모든 구슬을 다 행성화해서 수성, 금성, 지구, 화성, 목성 등으로 표현하는 건 어떨까?" → Claude가 시안 두 개 (A 실제 행성 5 · B 게임 색 우선 5)를 작은 크기·흑백으로 비교 → **"B로 하면서 행성 크기는 모두 레벨 별로 같게 하면서 6종"**
- 원칙: **색 = 행성** (같은 행성끼리 합체, 다른 행성 같은 레벨은 대폭발 — 규칙 그대로), **레벨 = 크기 + 디테일** (크기 표 `level_radii`는 그대로, 모든 행성이 같음). 실제 행성 색은 빨강·주황·노랑에 몰려 작은 크기에서 헷갈리므로 **색이 먼저 읽히게 게임 색을 우선**하고 행성다움은 무늬로 살린다 (B)
- 6종 (인덱스 = `OrbTypes.OrbColor`, 코드 이름은 그대로 두고 그림·표시만 바꾼다)

| 인덱스 | 행성 | 표시 색 (가안) | 무늬 | 색 효과 (#74) | 색각 문양 |
|---|---|---|---|---|---|
| RED | **화성** | `#D0503A` | 붉은 사막·어두운 협곡 무늬, 흰 극관 | 밀어내기 (강, ×1.5) — 그대로 | ▲ |
| BLUE | **지구** | `#2F6FD6` | 파란 바다·어두운 초록 대륙·흰 구름 | **흔들기 (지진)** — 초록에서 옮김 | ● |
| GREEN | **천왕성** | `#35B97C` (민트 초록) | 세로로 흐르는 옅은 띠, 얇은 세로 고리선 (몸통 안) | **기본 밀어내기** | ■ |
| YELLOW | **금성** | `#E9C46A` | 두꺼운 구름 소용돌이 띠 | 띄우기 — 그대로 | ◆ |
| PURPLE | **해왕성** | `#6C5CE7` (보라빛, 실제보다 과장) | 가로 바람 띠, 어두운 폭풍 점 | **끌어당기기** — 파랑에서 옮김 | ★ |
| CYAN | **수성** | `#DCE3EC` (은백) | 크레이터 | 기본 밀어내기 (청록 그대로) | ✚ |

- 6번째로 천왕성 (민트 초록)을 고른 이유 (Claude): 다섯 색과 색상·밝기가 가장 멀다. 결과적으로 빨강·파랑·초록·노랑·보라는 지금 팔레트의 색상각 그대로 (#63 ΔE 검사를 통과한 축), 헷갈리던 청록만 은백 수성으로 바뀐다. 목성은 화성·금성과 같은 따뜻한 색이라 뺐다
- 색 효과 재배치는 행성 이미지에 맞춘 것이다 (지구 = 지진 흔들기, 해왕성 = 거대 행성의 끌어당김). 사용자가 바꾸자고 하면 표만 고친다

### 12-W.1 두 모드 같은 6색 + 색 효과 재배치 + 턴제 밸런스 (#74)
- 턴제 `spawn_color_weights` [1, 1, 1, 1, 0, 0] → **[1, 1, 1, 1, 1, 1]** (BLITZ와 같은 6색). BLITZ `blitz_spawn_color_weights`는 이미 6색
- 색 효과 (인덱스 순서 RED·BLUE·GREEN·YELLOW·PURPLE·CYAN)
  - `shock_color_modes` [PUSH, PULL, SHAKE, LIFT, PUSH, PUSH] → **[PUSH, SHAKE, PUSH, LIFT, PULL, PUSH]**
  - `shock_color_impulse_scale` [1.5, 0.8, 0.0, 1.0, 1.0, 1.0] → **[1.5, 0.0, 1.0, 1.0, 0.8, 1.0]**
  - `shock_color_radius_factor` [3.0, 3.0, 0.0, 3.0, 2.5, 2.5] → **[3.0, 0.0, 2.5, 3.0, 3.0, 2.5]**
  - 색 효과 그림 (V4-2)은 모드를 따라가므로 그대로 맞는다 (지구 합체 = 판 떨림 + 초록 대신 지구색 물결)
- **턴제가 어려워진다**: 4색 → 6색이면 같은 색끼리 만날 확률이 25% → 약 17%로 줄어 합체가 줄고 판이 빨리 찬다 (대신 다른 색 같은 레벨 대폭발은 늘어난다). 사용자 목표 **약 250턴** (#62)
  - 측정: 6색 + 재배치로 턴제 휴리스틱 봇 × 시드 101~112, 게임오버까지 — 생성 램프 `spawn_count_ramp_turns` **20 (지금) · 30 · 40 · 60** 네 조건. 보고: 판 길이 min/p50/max, 점수 p50, 대폭발·합체 수 p50, 끝 점유율, 벽/쌍·이탈·발산
  - 기본값 규칙: **p50이 250턴에 가장 가까운 조건**을 `spawn_count_ramp_turns` 기본값으로 (같으면 작은 값). 어느 조건도 150~400턴 밖이면 그대로 두고 `상태: 질문`
  - BLITZ도 같은 봇 측정 (#72와 같은 4봇 × 시드 101~112, 10분 상한) — 버틴 시간·점수 p50, 색 효과 재배치 전후 비교 (보고만)
- 물리 상태 해시: 생성 색이 바뀌므로 **턴제·BLITZ 해시가 달라지는 것이 정상**. 대신 물리 한도 (22시드 벽·쌍, 이탈·발산 0, 장기)를 그대로 통과하고 새 해시를 기록한다
- 저장: 규칙이 바뀌어 기록 비교가 어렵지만 랭킹 키는 그대로 이어서 쓴다 (사용자 결정 전까지. 필요하면 새 키)

**#74 결과 — 병합** ([PR #76](https://github.com/jeongmo-dot/gravity_orb/pull/76) `8c7d3af`, 2026-10-12, 1차 통과): 턴제 6색 (10,000회 생성에서 색마다 1,626~1,714), 색 효과 재배치. 턴제 측정 (휴리스틱 봇 × 시드 101~112, 게임오버까지, 48/48 끝남)

| `spawn_count_ramp_turns` | 판 길이 min / p50 / max | 점수 p50 | 합체 / 대폭발 p50 | 최대 벽 / 쌍 |
|---|---|---:|---|---|
| 20 (4색 때 기본) | 132 / 156 / 186턴 | 183,993 | 481 / 28 | 23.8 / 35.4px |
| 30 | 157 / 215 / 251턴 | 251,087 | 648 / 41 | 20.8 / 32.8px |
| **40 (선택)** | **237 / 266 / 328턴** | **318,392** | 781 / 51 | 21.4 / 33.6px |
| 60 | 287 / 331 / 443턴 | 221,178 | 838 / 56 | 23.0 / 39.6px |

- 6색이 되자 같은 생성 속도 (20)에서 판이 240 → 156턴으로 짧아졌다 → 규칙대로 250턴에 가장 가까운 **40**. 이탈·발산 0, 22시드 장기 벽/쌍 13.3/14.4px
- BLITZ (보고만, #72 대비 p50): 휴리스틱 0.3초 51.3초 (+5.2) · 0.6초 92.0초 (−0.4) · 무작위 0.3초 68.8초 (+7.9) · 0.6초 98.5초 (+18.3), 10분 도달 0/48. 지구 흔들기·해왕성 끌어당기기 재배치로 무작위 봇이 조금 오래 버틴다
- 상태 해시: 해시 검사는 생성기를 거치지 않고 여섯 색을 직접 놓아 #72와 같은 값. 6색 생성 결정론은 시드 101·777·4242의 `Spawner` 후보 순서 기준값을 새로 기록
- Claude 검수: 코드·설정·측정 보고 확인 — 재실행 없음

### 12-W.2 행성 그림 (#75)
- `CelestialOrbArt`의 "레벨마다 다른 천체" (운석·달·바위 행성·고리 행성·가스 거인·별·태양)를 **색마다 다른 행성**으로 바꾼다. 셰이더 방식 (구 셰이딩·화면 기준 빛·이음매 없는 3D 잡음·공유 머티리얼·1.0R 안)은 그대로
- **레벨 = 크기 + 디테일**: 몸통 비율 L1~L5 0.94R, L6 0.86R, L7 0.82R (남는 테두리에 빛)
  - L1~L2: 바탕색 + 대표 무늬 하나 (화성 극관, 지구 대륙 하나와 구름, 금성 구름 띠 두 줄, 해왕성 바람 띠 하나, 천왕성 세로 띠, 수성 크레이터 2~3개) — 작아도 행성이 읽히게
  - L3~L5: 위 표의 무늬 전부
  - L6: 그 행성 색의 은은한 테두리 빛 + 천천히 움직이는 무늬 (지구 구름 흐름, 금성 구름 소용돌이, 화성 먼지 폭풍, 해왕성 폭풍 점, 천왕성 띠 반짝임, 수성 표면 반사)
  - L7: 가장 밝은 테두리 빛과 반짝임 — "전설" 단계. 같은 행성 L7끼리면 지금처럼 잭팟
- 폭발 가능 표시 (L4+ 테두리 맥동), 색각 문양 (기본 끔, 켜면 위 표의 문양), NEXT/THEN 2D 미리보기 (같은 행성 그림의 2D판 — 금 간 별 모양 없음), 시작 화면 행성 (지구 L5 모습, 도는 작은 천체는 화성 L1·수성 L2)
- V4-1 연출: L7 탄생의 태양 홍염 호 → 그 행성 색의 빛 고리 한 번 (태양이 없어지므로). 별가루·성운 색은 새 표시 색을 따른다
- 기획서 표시 색은 가안 — **같은 레벨 최소 ΔE ≥ 25**, 색상각 오차·이음매 검사 (#63 기준) 를 지키도록 조정하고 실제 값을 보고. 흑백으로도 밝기가 갈리는지 (가장 가까운 두 행성의 밝기 차) 보고
- 바꾸지 않는 것: 규칙·수치 (#74 제외)·물리·크기 표, 배경·보드·HUD·화면·이펙트 구조
- **캡처 검사를 결정적으로** (#76에서 발견): 측정용 캡처는 셰이더 애니메이션 시간을 고정한다 (`TIME` 대신 스크립트가 넣는 시간 유니폼 등 — 방법 자유). 같은 장면을 두 번 찍으면 화소 측정이 같아야 한다. 별·태양용 `same_size_stars` 검사는 행성 L6·L7 검사 ("L7 테두리 빛 평균 > L6")로 바꾼다. **전체 캡처 (`-HudScenesOnly` 없이)가 끝까지 통과**해야 한다

**#75 1차 결과** ([PR #79](https://github.com/jeongmo-dot/gravity_orb/pull/79)) — 래퍼 299/299, **전체 캡처 124장 끝까지 통과** (측정 셰이더 시간 4.25초 고정, 같은 장면 두 번 바이트 동일), 표시 색 가안 그대로 (같은 레벨 최소 ΔE 41.2~47.0, 색상각 오차 9.7~15.4° — 검사 한도 25°, 이음매 비 0.85), L7/L6 테두리 빛 0.246/0.162, BLITZ 창 p99 3.81ms, 해시 동일 (Codex). 여섯 행성이 색과 무늬로 갈리고 붐비는 판 (`07`)에서도 읽힌다. 금성·해왕성·수성, 2D 미리보기, 시작 화면 지구, L6·L7 빛, L7 탄생 고리는 좋다. Claude 캡처 검수 (2026-10-12)에서 찾은 것 (`15` 확대):
- **천왕성이 수박처럼 보인다**: 초록 바탕에 진한 초록 세로 줄무늬 — 이 장르 (수박게임)에서 수박으로 읽히면 곤란하다
- **지구 무늬가 네모 블록**으로 깨진다: 대륙·구름이 정사각형 칸 모양 (잡음이 계단처럼 끊김) — 위성 사진이 아니라 위장 무늬처럼 보인다
- **화성에 미로 같은 검은 선**이 그물처럼 깔린다: 등고선·회로 무늬처럼 보여 붉은 사막 행성으로 안 읽힌다
- 흑백에서 화성(빨강)·해왕성(보라)의 밝기가 거의 같다 (상대 휘도 차 0.0005~0.014) — 색상·무늬가 크게 달라 색각 정상이면 문제없고, 문양을 켜면 구분된다. 지금은 그대로 둔다

**#75 추가 요구 1** (그림만, 색·규칙·크기 그대로)
1. **천왕성**: 진한 세로 줄무늬를 없애고 **부드러운 민트빛 대기** — 아주 옅은 띠 (밝기 차 5% 이내, 넓고 흐릿하게), 가장자리로 갈수록 살짝 밝은 대기 빛. 얇은 고리선은 유지하되 몸통을 가로지르는 기울어진 타원 고리로 (지금의 직선 대신). 수박·공 무늬로 읽히지 않게
2. **지구**: 대륙·구름을 **부드러운 경계**로 — 대륙은 큰 덩어리 2~3개 (해안선은 작은 굴곡), 구름은 흰 소용돌이·줄기 (반투명, 대륙 위로 흐름). 계단·사각 칸이 보이면 안 된다 (잡음 보간을 매끄럽게, 여러 크기 잡음 섞기)
3. **화성**: 검은 그물선을 없애고 **녹슨 붉은 바탕 + 부드러운 짙은 먼지 지대** 몇 곳 + 가로로 긴 협곡 한 줄 (마리너 협곡 느낌) + 흰 극관. 크레이터는 작은 것 몇 개만
4. 세 행성 모두 L1~L2 대표 무늬 (작아도 읽히게)와 L6·L7 움직임은 1차 규칙 그대로
- 검수: `14`·`15` 두 비율 다시 (세 행성 확대 비교), `07`·`13`·`01`, ΔE·이음매·결정적 캡처 그대로 통과, 물리 해시 동일

**#75 결과 — 병합** ([PR #79](https://github.com/jeongmo-dot/gravity_orb/pull/79) `29bf46d`, 2026-10-12): 추가 요구 1 반영 — 천왕성은 수박 줄무늬 없이 민트 대기 + 몸통 안 기울어진 타원 고리, 지구는 매끄러운 4옥타브 잡음의 비정형 대륙 2개·섬 + 반투명 구름 줄기, 화성은 녹슨 표면·먼지 지대·협곡·극관. 같은 레벨 최소 ΔE 38.8~47.5, 색상각 오차 ≤ 19.8° (한도 25°), 이음매 비 0.66, 전체 캡처 124장, 래퍼 300/300, BLITZ 창 p99 4.35ms, 해시 동일 (Codex). Claude 검수: Codex 캡처 `14`·`15`·`07`·`13`·`01` 직접 확인 — 재실행 없음
- 남은 것 → #78: **화성이 얼굴처럼 보인다** — 가운데를 가로지르는 곧은 협곡 한 줄 위에 비슷한 크기 크레이터 두 개가 좌우로 놓여 "눈 두 개 + 입"으로 읽힌다 (`15` L5, `14` L3~L7)

#### 12-W.3 화성 무늬 — 얼굴처럼 보이지 않게 (#78)
- 협곡: 가운데를 가로지르는 곧은 선 대신 **적도 아래로 비켜 10~20° 기울어진** 길이 몸통 지름의 약 50%, 폭이 고르지 않고 가지 1~2개, 양 끝은 흐려진다. 대비는 지금보다 약하게
- 크레이터: 3~5개를 크기·간격 제각각으로 흩는다. 협곡 위에 좌우로 짝을 이루는 비슷한 크기 점 두 개 금지 (세로축 대칭 배치 금지)
- 극관·먼지 지대·색은 그대로. 2D 미리보기도 같은 원칙
- 구슬은 굴러서 돌기 때문에 캡처의 한 방향만이 아니라 **여러 회전 (0·90·180·270°)**에서 얼굴로 읽히지 않는지 본다 — 새 캡처 `47_mars_rotations` (L5 화성 네 방향, 두 비율)
- 검수: `14`·`15`·`47`, ΔE·이음매·결정적 캡처 그대로 통과, 물리 해시 동일

**#78 결과 — 병합** ([PR #80](https://github.com/jeongmo-dot/gravity_orb/pull/80) `970c47b`, 2026-10-16): 3D 협곡은 적도 아래 (`y = −0.18`) 15° 기울기, 길이 지름 약 50%, 잡음 가변 폭·양 끝 감쇠·가지 1개, 대비 0.82 → 0.58. 크레이터 4개 비대칭. 2D 미리보기도 같은 방향·가지·크레이터 4개. ΔE·색상각·이음매 #75와 같음, 래퍼 300/300, 해시 동일, 캡처 126장 (Codex). Claude 검수 (Codex 캡처 `47` 두 비율 확대·`15`·`14`, 재실행 없음): **네 방향 모두 얼굴로 읽히지 않는다** — 목표 달성. 남은 다듬기 → #82:
- 3D 가지가 본줄기를 **가로질러** 얇은 ✕ 모양이 된다 (가지 식이 본줄기와 기울기만 다른 직선이라 교차) — 골짜기보다 긁힌 자국·표시처럼 보인다. 폭 변화도 거의 보이지 않는다 (2D 미리보기는 한쪽으로 갈라지는 Y라 괜찮다)
- 극관 경계가 곧은 선이라 굴러서 옆으로 오면 (`47` 90°·270°) 가장자리에 곧은 흰 띠가 붙은 것처럼 보인다 — 잘린 면·그림 오류처럼 읽힌다 (#78 범위 밖, #75부터)

#### 12-W.4 화성 협곡·극관 다듬기 (#82, 작은 마무리)
- 협곡 가지: 본줄기에서 **한쪽으로만 갈라지는 Y** (가로지르는 ✕ 금지) — 2D 미리보기와 같은 모양. 가지는 본줄기보다 가늘고 끝으로 갈수록 흐려진다
- 협곡 폭: 가장 넓은 곳이 가장 좁은 곳의 **2배 이상**으로 눈에 보이게, 전체 평균 폭은 지금의 약 1.5배 — 긁힌 선이 아니라 골짜기로 읽히게. 가장자리는 부드럽게, 대비는 지금 (0.58) 그대로
- 극관: 경계를 잡음으로 **울퉁불퉁하게** (위도 ±0.04 정도 흔들림), 둥근 모자처럼 — 옆·아래로 돌아가도 곧은 띠나 잘린 면으로 보이지 않게. 2D 미리보기 극관도 같은 원칙
- 바꾸지 않는 것: 협곡 위치·기울기·길이, 크레이터, 먼지 지대, 색, 다른 행성, 규칙·물리
- 검수: `47`·`15`·`14` 두 비율, ΔE·이음매·결정적 캡처 그대로, 물리 해시 동일

**#82 결과 — 병합** ([PR #85](https://github.com/jeongmo-dot/gravity_orb/pull/85) `4c033d6`, 2026-10-17): 3D 가지가 `x < −0.10`에서 한쪽으로만 벌어지는 Y (폭 0.026 → 0.010), 본줄기 반폭 `0.028 + 잡음 × 0.044` (최소/최대 비 2.57, 평균 1.47배), 극관 경계에 3D 잡음 ±0.04 (2D는 사인 합 ±0.04). ΔE·이음매·결정적 캡처·해시 그대로, 래퍼 332/332 (Codex). Claude 검수 (`47` 두 비율 확대·`15`, 재실행 없음): 가지 교차 (✕) 없어지고 협곡이 넓어져 긁힌 선보다 골짜기로 읽힌다
- 남은 것 (다음 단계 V5 후보, 지금은 두지 않음): 극관은 경계가 조금 울퉁불퉁해졌지만 **옆으로 돌아가면 여전히 가장자리 흰 띠**처럼 보인다 (`47` 90°·270°). 자전축이 화면 평면 안에 있어 극관을 늘 적도에서 옆으로 보기 때문 — 위도 원은 정사영에서 곧은 선이 된다. ±0.04 (Claude 명세 수치)로는 부족했다. 고치려면 자전축을 화면 쪽으로 20~30° 기울여 극관이 원판 안쪽의 둥근 조각으로 보이게 하는 편이 맞다 → 사용자 "눈에 잘 띄여" → §12-W.5 (#86)

#### 12-W.5 화성 극관 — 기울어진 극에서 둥근 조각으로 (#86)
사용자 (2026-10-17): 극관이 옆에서 흰 띠처럼 보이는 것이 "눈에 잘 띄여" → 지금 고친다 (V5 후보에서 올림)
- 원인: 구슬은 화면 수직축 (z)으로만 구른다 (`Orb3D` 각속도 z만). 극관은 물체 좌표 `y` 기준 위도 원이라 극이 늘 화면 평면 안 (원판 가장자리)에 있고, 위도 경계가 정사영에서 곧은 선이 된다 → 어느 각도에서도 가장자리 띠
- 바꿈: 극관만 **화면 쪽으로 35° 기울어진 극축** 기준으로 그린다 — `pole = normalize(vec3(0, cos 35°, sin 35°))` (물체 좌표. 구슬이 z축으로 돌아도 극의 z 성분이 그대로라 늘 보는 쪽으로 기울어 있다)
  - `polar = dot(body_position, pole) + (잡음 − 0.5) × 0.06`, `polar_cap = smoothstep(0.866, 0.914, polar)` — 각반지름 약 24~30°. 기울기 35°가 각반지름보다 커서 **극관 전체가 원판 안쪽**에 들어와, 가장자리 가까이 둥글고 납작한 흰 조각으로 보인다 (가장자리를 잘라 먹지 않음)
  - 경계 잡음은 지금 극관 잡음 그대로 (3D 이음매 없는 잡음), 색·세기 (0.82) 그대로
  - 협곡·크레이터·먼지 지대·기본 방향은 그대로 (물체 `y` 기준). 극관만 바뀐다
- 2D 미리보기 (`OrbVisual._draw_mars_polar_cap`): 위쪽 띠 대신 원판 안쪽 위 (중심에서 `0.60r` 위) **납작한 둥근 조각** (가로 반지름 `0.36r`, 세로 `0.20r`, 경계 사인 흔들림 그대로)
- L1~L2 대표 무늬 규칙은 그대로 (극관이 보이는 레벨도 그대로)
- 검수: 캡처 `47` 두 비율 네 방향 모두 극관이 원판 안쪽 둥근 조각 (가장자리 흰 띠·곧은 경계 없음), `15`·`14`·`13` (2D NEXT), ΔE·이음매·결정적 캡처 그대로, 물리 해시 동일
- **#86 결과 — 병합** ([PR #88](https://github.com/jeongmo-dot/gravity_orb/pull/88) `eed646c`, 2026-10-17): 명세 식 그대로 (35° 극축·잡음 0.06·`smoothstep(0.866, 0.914)`), 2D는 `0.60r` 위 `0.36r × 0.20r` 닫힌 조각. ΔE 38.82·이음매 0.66·결정적 캡처·해시 그대로, 래퍼 339/339, 검증 빌드 `-Debug`만, 마지막 실행 전체 캡처 (Codex). Claude 검수 (`47` 두 비율 확대, 재실행 없음): **네 방향 모두 극관 전체가 원판 안쪽의 둥근 흰 조각** — 가장자리 띠 없어짐

## 12-G. 세 번째 모드 GRAVITY SLIME (기획서 0.13 — #79~#81)

사용자 (2026-10-16): 별도 프로토타입 「Gravity Slime」 README 분석 후 "그래비티 슬라임 모드를 하나 더 추가해서 만들어서 그대로 적용하는 설계 문서 만들어줘"

### 12-G.0 원칙
- **원본**: `Restfulnap/GravityOrb` 커밋 `8062ddc` — `prototype/main.gd` (1,061줄, Godot 4 2D) + `prototype/README.md`. 로컬 사본 `C:\work\GravityOrb-main\GravityOrb\prototype`. **README와 코드가 다르면 `main.gd`가 기준**이다 (예: `BALANCE_REPORT.md`의 보드 520×690·"같은 색 MAX 소멸"은 옛 값, 코드는 550×700·색 무관)
- **그대로 옮기는 것**: 규칙, 물리 감각 (원본 자체 위치 보정 솔버), 수치, 그림, 연출, 소리, 문구. **이 모드는 밸런스를 다시 맞추지 않는다** — 측정은 관측만 하고, 수치 변경은 플레이 후 사용자 결정으로 따로 한다
- **우리 것을 쓰는 것 (앱 껍데기)**: 시작 화면 진입, 결과·랭킹·저장, 소리 끄기, 입력 (스와이프 + 방향키/WASD, `InputRouter`), 턴 입력 표시 (§12-T.2 — 사용자 2026-10-12 "입력을 받을 때와 못 받을 때를 잘 구분"), 진동, 글꼴 (Orbitron + Noto Sans KR), 해상도·비율 대응
- **이 모드에 넣지 않는 것**: Jolt 물리·`Board3D`·`Orb3D`·`ReactionRules`·`Spawner`·`TurnManager`, 행성 그림, 색 효과, 대폭발, 콤보 ×128·위험 배수, BLITZ 시계, 색각 문양, V4 연출, 보드 기울기·스와이프 잔상·우주 배경. 이 모드의 코드는 **기존 두 모드의 결과(물리 해시)를 바꾸지 않는다**
- 원본 저장소에는 라이선스 파일이 없다 → **원본 코드를 이 저장소에 복사하지 않는다.** 이 명세의 규칙·수치로 우리 구조에 다시 구현한다. 패리티 검사 (§12-G.9)는 로컬 원본을 읽기만 한다

### 12-G.1 구조
- 새 장면 `scenes/SlimeMain.tscn` — 2D 전용 (3D 카메라·Jolt 없음). 바탕색은 원본 `Color(0.025, 0.035, 0.075)`
  - `scripts/slime/SlimeSim.gd` — **순수 규칙·물리** (`RefCounted`: 노드·입력·소리·그리기 없음). 상태, `step(dt)`, `start_turn(dir)`, 사건 목록 (생성·흡수·MAX 완성·MAX CLEAR·충돌음·해금·입장 취소·FINAL MOVE·게임오버·메시지). 테스트·봇·패리티는 이것만 쓴다
  - `scripts/slime/SlimeGame.gd` — 장면 진행: 고정 간격 `step`, 입력 연결, 사건을 그림·소리·HUD로 넘김
  - `scripts/slime/SlimeView.gd` — 보드·슬라임·연출 그리기 (`Node2D._draw`, §12-G.6)
  - `scripts/slime/SlimeHud.gd` — 원본 HUD 문구·배치 (§12-G.5)
  - `config/SlimeConfig.gd` + `config/slime_config.tres` — 수치 (§12-G.2). 필드가 많고 다른 모드와 섞이지 않게 `GameConfig`에 넣지 않는다. 값 변경은 다른 수치와 같이 §12-G.2 표 갱신과 같은 커밋
- **좌표 단위 = 원본 좌표**: 시뮬레이션은 원본 640×920 화면의 px로 계산한다 (보드 `Rect2(45, 180, 550, 700)`). 화면에 그릴 때만 §12-G.5의 배율 `k`를 곱한다 → 수치와 결과가 원본과 숫자 그대로 같다
- **고정 간격 1/60초**: 원본은 60Hz `_physics_process`다. 우리 엔진은 120Hz이므로 `SlimeGame`이 누적기로 정확히 1/60초마다 `step(1.0 / 60.0)`을 부른다 (한 프레임 최대 4회). 엔진 틱이 60이든 120이든 같은 해시
- **난수 둘**:
  - 게임 난수 (`--jolt-seed=` 인자 공유, 없으면 무작위 시드): 묶음 개수·레벨·색 주머니 섞기·첫 입장 lane 섞기와 흔들림·MAX CLEAR의 거리 0 방향. 섞기는 `Array.shuffle()` (전역 난수) 대신 이 난수로 Fisher–Yates
  - 그림 난수: 호흡 위상·속도, 입자 각도·속도·크기·밝기. 그림을 켜고 꺼도 게임 진행이 같아야 한다
  - 원본은 둘이 같은 난수라 뽑는 순서는 다르지만, 분포와 규칙은 같다
- **모드**: `GameConfig.GameMode`에 `SLIME` (값 2, 기존 값 유지) 추가. `--mode=slime`이면 바로 시작. 시작 화면에서 고르면 `SlimeMain`으로 장면을 바꾼다. 다시 하기는 `SlimeMain`을 다시 불러오고, 모드 선택은 시작 화면 (`Main3D` + 시작 화면 강제)으로 간다

### 12-G.2 수치 (`SlimeConfig` — 원본 값 그대로)
단위: 길이 = 원본 px, 시간 = 초, 감쇠 = 1/60초당 비율

| 묶음 | 필드 | 값 | 원본 |
|---|---|---|---|
| 보드 | `board_rect` | `Rect2(45, 180, 550, 700)` | `BOARD` |
| 물리 | `gravity` | 2,220 px/s² | `GRAVITY` |
| | `damping` | 0.981 | `DAMPING` |
| | `lateral_damping` | 0.935 | 옆 성분 감쇠 |
| | `rest_speed` | 34 px/s | `REST_SPEED` |
| | `settle_hold` | 0.18 | 정지 유지 시간 |
| | `soft_stop_start` / `soft_stop_factor` | 1.34 / 0.82 | `SOFT_STOP_START` |
| | `max_simulation_time` | 1.85 | `MAX_SIMULATION_TIME` |
| | `wall_restitution` | 0.23 | 벽 반발 |
| | `pair_impulse_factor` | 0.61 | 쌍 반발 |
| | `solver_iterations` | 4 | 쌍 보정 반복 |
| | `touch_margin` | 0.75 px | 닿음 판정 여유 |
| | `turn_kick_speed` | 80 px/s | 턴 시작 밀기 |
| 쌓임 미끄러짐 | `stack_slip_speed` | 105 px/s | `STACK_SLIP_SPEED` |
| | `stack_slip_alignment` | 0.18 | `STACK_SLIP_ALIGNMENT` |
| | `stack_slip_min_axis` | 0.72 | 중력축 거리 하한 비 |
| | `stack_slip_max_impulse` | 24 px/s | |
| | `stack_slip_lower_share` | 0.12 | 아래쪽 반작용 비 |
| | `stack_slip_nudge` | 0.22 px | 위치 편향 |
| 크기 | `level_radii` | 31.5, 42, 54, 68, 84, 101, 112 | `LEVEL_RADII` (L0~L6) |
| | `pre_max_radius` | 108 | `PRE_MAX_RADIUS` |
| | `max_mass` | 64 | `MAX_MASS` (#85부터 MAX 기준. 상한은 아님 — §12-G.12) |
| | `max_growth_enabled` / `max_growth_exponent` / `max_growth_radius_cap` | true / 0.2 / 165 | #85 새 필드 (원본에 없음) |
| 생성 | `max_slimes` | 40 | 안전 한도 |
| | `spawn_level_weights` | 0.70, 0.25, 0.05 | L0·L1·L2 |
| | `crowd_thresholds` | 10, 16 | 수 < 10 / < 16 |
| | `crowd_counts` | 3 (30% → 4), 2, 1 | |
| | `turn_floors` | 30턴 → 최소 2, 60턴 → 최소 3 | |
| | `color_bag_copies` | 2 | 색마다 2개씩 |
| | `spawn_speed` | 90 px/s | 입장 속도 |
| | `intro_first_delay` / `intro_interval` | 0.03 / 0.30 | 순차 입장 |
| | `intro_abandon_after` | 0.9 | 입구 막힘 대기 한도 |
| | `entry_margin` | 5 px | 입구 비어 있음 여유 |
| 해금 | `start_colors` | 3 | |
| | `unlock_scores` | 50,000 / 150,000 / 300,000 / 500,000 | `COLOR_UNLOCK_SCORES` |
| | `unlock_grace_waves` / `unlock_grace_count` | 2 / 2 | 해금 뒤 묶음 2번 최대 2개 |
| | `unlock_forced_slots` | 2 | 새 색을 묶음 앞 2개에 |
| 점수 | `score_per_mass` | 25 | 흡수 기본 = 합친 질량 × 25 |
| | `max_reach_bonus` | 2,500 | 처음 MAX가 될 때 |
| | `max_clear_score` | 7,500 | |
| | `chain_step` / `chain_max_steps` | 0.25 / 7 | 최대 ×2.75 |
| 합체 | `merge_velocity_keep` | 0.35 | 합친 속도 비 |
| MAX CLEAR | `clear_push_radius` / `clear_push_speed` | 165 px / 180 px/s | |
| 입구 경고 | `entry_danger_clearance` / `entry_caution_clearance` | 15 / 70 px | 빨강 / 노랑 |
| 첫 입장 | `initial_count` | 4 | `INITIAL_SLIMES` |
| | `initial_levels` / 색 | L0, L0, L0, L1 / `i % 3` | |
| | `initial_lanes` | 0.08, 0.22, 0.36, 0.50, 0.64, 0.78, 0.92 (섞어 앞 4개) | |
| | `initial_lane_jitter` / 자름 | ±0.035 / [0.07, 0.93] | |
| | `initial_delay` | `0.10 + i × 0.105 + U(0, 0.055)` | |
| 충돌 세기 | 벽 / 쌍 / 소리 문턱 / 쿨다운 | `abs(v) / 900` / `−rel / 850` / 0.22 / 0.09초 | 그림·소리용 |

색 (원본 순서 = 해금 순서): 0 초록 `#59E2AB`, 1 파랑 `#72A7FF`, 2 분홍 `#FF7595` (시작 3색), 3 주황 `#FFAD63` (5만), 4 보라 `#BC86FF` (15만), 5 노랑 `#FFE77A` (30만), 6 청록 `#53DCDE` (50만). 레벨마다 `lightened(level × 0.018)`

### 12-G.3 규칙·물리 (원본 처리 순서 그대로)
**한 틱 `step(dt)`** — 순서가 결과를 바꾸므로 그대로 지킨다
1. 충돌음 쿨다운·중력 섬광 시간 감소
2. 그림 상태 갱신 (§12-G.6 — 물리에 쓰이지 않는다)
3. 입장 대기열 처리 ("입장")
4. 움직이는 중이 아니면 여기서 끝
5. 대기열이 비었으면 `simulation_time += dt`
6. 슬라임마다 배열 순서대로:
   - `v += g × gravity × dt`, `v *= damping^(dt×60)`
   - 중력 성분 `(v·g)g`와 옆 성분으로 나눠 옆 성분만 `× lateral_damping^(dt×60)`
   - 대기열이 비었고 `simulation_time > soft_stop_start`면 `v *= soft_stop_factor^(dt×60)`
   - `p += v × dt`
   - 굴림·변형 목표 갱신 (그림), 벽 처리
7. 쌍 처리를 `solver_iterations`번
8. 모든 슬라임 벽 처리 한 번 더
9. 모두 `|v| ≤ rest_speed`면 `settle_time += dt`, 아니면 0
10. 대기열이 비었고 `settle_time > settle_hold` 또는 `simulation_time ≥ max_simulation_time`이면 턴 끝

**벽**: 축마다 `[보드 시작 + r, 보드 끝 − r]` 밖이면 그 축 위치를 경계로 돌리고, 그 축 속도를 안쪽으로 `|v_축| × wall_restitution`. 충격 (그림) `impact = max(impact, clamp(|v_축| / 900, 0, 1))`

**쌍 처리** (`i < j` 이중 반복, 배열 순서대로)
- `Δ = p_b − p_a`, `d = |Δ|`, `target = r_a + r_b`
- `d ≤ target + touch_margin`이면:
  1. 둘 다 `mass == max_mass` → **MAX CLEAR** (색 무관). 처리 후 `j = i + 1`로 다시
  2. 같은 색이고 둘 다 `mass < max_mass` → **흡수**. 처리 후 `j = i + 1`로 다시
- 반응이 없었고 `d < target`이면:
  - 법선 `n = Δ/d` (`d ≤ 0.01`이면 `(1, 0)`), 겹침 `target − max(d, 0.01)`의 절반씩 서로 밀어냄
  - 쌓임 미끄러짐 (아래)
  - `rel = (v_b − v_a)·n < 0`이면: 세기 `s = clamp(−rel/850, 0, 1)`. `s > 0.22`이고 쿨다운 0이면 충돌음 사건 (쿨다운 0.09초). 두 슬라임 `impact = max(impact, s)`. `J = n × rel × pair_impulse_factor`, `v_a += J`, `v_b −= J` — **질량을 보지 않는다**
- 배열 조작: 흡수는 두 슬라임을 지우고 (큰 인덱스 먼저) 새 슬라임을 **맨 뒤에 추가**, MAX CLEAR는 둘만 지운다. 반복 순서가 원본과 같아야 패리티가 맞는다

**쌓임 미끄러짐** (중력축으로 거의 일직선인 접촉만 — 수직 탑 방지)
- `t = (−g.y, g.x)`. `|Δ·t| > target × stack_slip_alignment` 또는 `|Δ·g| < target × stack_slip_min_axis`면 하지 않는다
- 위쪽 = `p·g`가 작은 쪽. `offset = (p_위 − p_아래)·t`, `σ = sign(offset)`. `|offset| < 0.5`면 `σ = −1 if (i + j + 위.color + 위.mass) % 2 == 0 else +1`
- `cur = (v_위·t) × σ < stack_slip_speed`면 `imp = min(stack_slip_max_impulse, stack_slip_speed − cur)`, `v_위 += tσ × imp`, `v_아래 −= tσ × imp × stack_slip_lower_share`
- 위쪽 위치는 항상 `tσ × stack_slip_nudge`만큼 옮긴다

**흡수** (같은 색, 둘 다 MAX 아님 — 크기 무관)
- `raw = m_a + m_b`, `m = min(raw, max_mass)` — 64를 넘는 몫은 버린다
- 위치 = 중점, 속도 = `(v_a + v_b) × merge_velocity_keep`, 색 그대로
- 레벨 = 질량으로: 1 → L0, 2~3 → L1, 4~7 → L2, 8~15 → L3, 16~31 → L4, 32~63 → L5, 64 → L6 (MAX)
- 반지름 = 질량 보간: `L = level(m)`. L6이면 112. 아니면 `lerp(R[L], 다음, (m − 2^L) / 2^L)` — 다음 = `R[L+1]`, L5면 `pre_max_radius` 108 (64가 되는 순간 112로 한 번 더 커진다)
- 기본 점수 `raw × score_per_mass`. 두 재료 모두 64 미만이고 결과가 64면 `+ max_reach_bonus`, 그 색을 **MAX 완성 색**에 추가 (한 번 완성하면 지워져도 유지), 화면 흔들림 4px·0.16초
- → 연쇄 점수 → 점수에 더하고 해금 확인
- 그림: 새 슬라임 `visual_scale = clamp(max(r_a, r_b) / r_새 × 0.88, 0.68, 0.88)`, `merge_glow = 1`

**MAX CLEAR** (MAX 둘이 닿음, 색 무관)
- 둘 다 지우고 새 슬라임 없음. 기본 점수 `max_clear_score` → 연쇄 점수
- 중점 `c`에서 `clear_push_radius` 안의 슬라임: `v += 방향(c → p) × (1 − d / 165) × clear_push_speed` (`d ≤ 0.01`이면 게임 난수로 무작위 방향), `impact = max(impact, 0.28)`
- 화면 흔들림 9px·0.34초

**연쇄 점수**
- `turn ≤ 0` (첫 입장)이면 기본 점수 그대로, 연쇄를 세지 않는다
- 아니면 `chain += 1`, 배수 `1 + min(chain − 1, chain_max_steps) × chain_step` (1.00, 1.25 … 최대 2.75), 점수 `round(기본 × 배수)` (반올림은 0에서 먼 쪽)
- 연쇄는 턴 시작에 0. 판 최고 연쇄와 전체 최고 연쇄를 기록

**턴 시작** `start_turn(dir)` — 움직이는 중·게임오버가 아닐 때만. 같은 방향도 받는다
- 중력 = dir, `turn += 1`, `chain = 0`, 중력 섬광 0.28초, 중력음
- FINAL MOVE 대기 중이었으면 FINAL MOVE 진행으로 바꾸고 **생성 없음** (NEXT 묶음은 그대로 남는다)
- 아니면 NEXT 묶음을 입장 대기열로: 개수 `min(묶음 수, max_slimes − 현재 수)`, 반대편 벽 **가운데** (lane 0.5), 예정 시각 `intro_first_delay + i × intro_interval`. NEXT를 비운다
- 움직임 시작, `settle_time`·`simulation_time` 0
- 판에 있는 **모든 슬라임에 `v += dir × turn_kick_speed`** (대기열 슬라임은 아직 없다)

**입장** (매 틱, 대기열 맨 앞부터 차례로)
- 경과 시간이 맨 앞의 예정 시각에 닿으면: 입구가 비어 있으면 생성하고 다음 것으로, 아니면 기다린다. 예정 시각보다 `intro_abandon_after` 넘게 기다리면 **대기열 전체를 버린다** (메시지 "투입 중단 · 현재 슬라임 이동 후 공간을 확인합니다", 1.2초) — 버려진 슬라임은 들어오지 않는다
- 입구 위치 (중력 g, 반지름 r, lane λ): DOWN `(lerp(left + r, right − r, λ), top + r)`, UP `(…, bottom − r)`, RIGHT `(left + r, lerp(top + r, bottom − r, λ))`, LEFT `(right − r, …)`
- 비어 있음 = 모든 슬라임이 `|p − 입구| ≥ r_s + r + entry_margin`
- 생성: 그 입구에 질량 `2^레벨`, 속도 `g × spawn_speed`, 그림 `visual_scale 0.35`

**턴 끝**
- 움직임 멈춤, **모든 속도 0**
- FINAL MOVE 진행 중이었으면: 네 입구가 모두 막혀 있으면 NEXT를 비우고 **게임오버** ("보드가 가득 찼습니다"). 아니면 계속 ("공간 확보 성공 · 다음 중력을 선택하세요")
- 아니면: 네 입구가 모두 막혔으면 **FINAL MOVE 대기** ("FINAL MOVE · 한 번의 중력 이동으로 공간을 만드세요"), 아니면 보통 ("다음 중력을 선택하세요")
- 게임오버가 아니면 NEXT가 비어 있을 때만 새로 뽑는다
- 네 입구가 모두 막힘 = 네 방향 모두 L0 반지름 (31.5)·lane 0.5 입구가 비어 있지 않음
- 이 모드에는 "막힌 방향으로 밀면 게임오버"가 없다. 막힌 방향으로도 중력은 바뀌고, 들어올 슬라임은 기다리거나 버려진다

**NEXT 묶음 뽑기** (턴 끝 시점의 `turn`·슬라임 수 기준. 처음 묶음은 시작할 때 수 0·turn 0)
- 남은 자리 `max_slimes − 수` ≤ 0이면 빈 묶음
- 개수: 수 < 10 → 3 (30% → 4), < 16 → 2, 그 외 1 → `turn ≥ 60`이면 최소 3, `turn ≥ 30`이면 최소 2 → 해금 완화가 남아 있으면 최대 2 (완화 −1) → 남은 자리로 자름
- 슬라임마다 **색을 먼저** (주머니), **그다음 레벨** (L0 70% · L1 25% · L2 5%). 새 색이 있으면 묶음 앞 `min(unlock_forced_slots, 개수)`개의 색을 새 색으로 바꾼다 (주머니에서 꺼낸 색은 버림). 다 뽑고 새 색 표시를 지운다
- 색 주머니: 비면 해금된 색을 `color_bag_copies`개씩 넣어 섞고, 뒤에서 하나씩 꺼낸다

**색 해금**: 흡수·MAX CLEAR로 점수가 오를 때마다 확인. 해금 수 < 7인 동안 `점수 ≥ unlock_scores[해금 수 − 3]`이면 해금 수 +1, 그 색을 새 색으로, 주머니를 비우고, 완화 2회. 한 번에 여러 개 열릴 수 있다 (새 색은 마지막 것). 메시지 "새로운 색상 해금!  n / 7"

**첫 입장 (turn 0)**: 시작하자마자 4개가 위에서 떨어진다 (§12-G.2 첫 입장). 대기열을 만든 뒤 첫 NEXT를 뽑고, 중력 DOWN으로 움직임 시작 ("슬라임들이 입장합니다..."). 이 턴의 합체는 연쇄에 들지 않는다

**입구 경고 3단계** (입력 대기 중에만): 방향마다 L0·가운데 입구의 여유 `min(|p − 입구| − r_s − 31.5 − 5)` (슬라임이 없으면 999). `< 15` 위험 빨강 `#FF5878`, `< 70` 주의 노랑 `#FFD166`, 그 외 안전 청록 `#55E0BC`

**메시지** (원본 문구 그대로): 턴 시작 "FINAL MOVE · 공간을 다시 여세요" / "중력 전환 · 슬라임 n마리 등장" / "중력 이동 중...", 흡수 "n CHAIN!  +점수" (연쇄 2 이상) / "MAX 슬라임 완성!  +점수" / "흡수!  +점수", MAX CLEAR "MAX CLEAR · n CHAIN!  +점수" / "MAX CLEAR!  +점수", 해금·입장 취소·턴 끝·게임오버는 위. 해금이 일어난 반응은 해금 메시지가 우선

### 12-G.4 원본 그대로 두는 동작 — 고치지 않는다
> 2026-10-17 사용자 결정으로 첫 두 줄 (64 넘는 몫 버림, MAX는 흡수 안 함)은 #85부터 바뀐다 — §12-G.12 (`max_growth_enabled`)
- 64를 넘는 흡수 몫은 버린다 (40 + 30 → 64)
- MAX는 같은 색도 더 흡수하지 않고 물리적으로 부딪히기만 한다. MAX 둘은 색이 달라도 사라진다
- 입구가 0.9초 넘게 막히면 그 턴의 남은 입장이 모두 사라진다
- 슬라임은 최대 40개
- 쌍 반발은 질량을 보지 않는다 (작은 것과 큰 것이 같은 세기로 튄다)
- 턴은 대기열이 빈 뒤 최대 1.85초. 끝나면 모든 속도가 0
- 첫 입장의 우연한 합체는 연쇄가 없다
- FINAL MOVE 턴은 NEXT를 쓰지 않고 다음 턴으로 넘긴다
- 메시지 줄은 시간이 지나도 지워지지 않고 다음 메시지가 올 때까지 남는다

### 12-G.5 화면 배치
- 원본 화면 640×920 **전체를 배율 `k = 1.6875`** (1080 ÷ 640)로 옮겨 보이는 영역 가운데에 둔다 (1080 × 1552.5)
  - 9:16 (1080×1920): 위아래 여백 183.75px, 보드 화면 좌표 `(76, 487.5)`~`(1004, 1668.75)` (928 × 1181)
  - 긴 화면 (540×1170 → 1080×2340)도 세로 가운데, 넓은 화면은 가로 가운데 (`k` 그대로)
- 시뮬레이션 좌표 `p` → 화면 `origin + p × k`. 모든 길이·선 두께·글자 크기·흔들림 세기 = 원본 값 × `k`
- HUD (원본 좌표, 왼쪽 기준선. 크기 × `k`):

| 내용 | 위치 | 크기 | 색 | 글꼴 |
|---|---|---|---|---|
| `GRAVITY SLIME` | (30, 34) | 25 | `#DFE8FF` | Orbitron |
| `BEST %06d` | (390, 33) | 15 | `#FFE77A` | Orbitron |
| `SCORE %06d` | (30, 72) | 20 | `#75E6A4` | Orbitron |
| `TURN %02d` | (230, 72) | 19 | `#B8C6ED` | Orbitron |
| `GRAVITY ↑↓←→` | (365, 72) | 19 | `#FFC75F` | Orbitron (화살표는 Noto) |
| `NEXT` + 미리보기 | 글자 (30, 116), 슬라임 중심 (115 + 62i, 123) | 17 | `#B8C6ED` | Orbitron |
| `SLIME n · C n/7 · MAX n/7` | (350, 122) | 14 | `#B8C6ED` | Orbitron |
| 메시지 | (30, 166) | 17 | `#DFE8FF` | Noto Sans KR |

- NEXT 미리보기: 반지름 = 그 레벨 반지름 × 0.5, 중력 방향을 본 얼굴, 숨쉬기 없음
- `BEST`는 저장된 최고 점수와 지금 점수 중 큰 값 (원본처럼 판 중에 바로 오른다)
- 글꼴 폭이 원본 기본 글꼴과 달라 같은 줄에서 겹치면 그 줄 안에서 x만 옮기고 보고한다
- 원본에 없는 추가: 소리 버튼 (기존 HUD와 같은 아이콘·동작) — 보드 아래 여백 가운데

### 12-G.6 그림·연출 (원본 그대로, 길이 × k)
**그리는 순서**: 보드 → 중력 전환 → 합체 잔상 (빨려듦) → (움직이는 중) 속도 잔상 → **모든 그림자** → 모든 슬라임 → 합체 효과 (섬광·파동·입자·팝업) → 입구 막대 → HUD·FINAL MOVE 띠·CHAIN 표시
- **보드**: 바탕 `#111A38`, 테두리 `#5B72B8` 4px, 격자 40px 간격 (보드 시작 + 40부터) `Color(0.2, 0.3, 0.55, 0.10)` 1px
- **슬라임 재질**: 레벨·색마다 한 번 만든 정사각 텍스처 (원본 192px — 우리는 화면이 1.69배라 **384px**, 같은 식). 단위원 안 픽셀마다 `z = √(1 − x² − y²)`, `n = (x, y, z)`, 빛 `L = normalize(−0.20, −0.86, 0.48)`, `H = normalize(L + (0, 0, 1))`
  - `diffuse = max(0, n·L)`, `spec = max(0, n·H)^72`, `broad = max(0, n·H)^11`, `rim = (1 − z)^2.2`, `scatter = max(0, y)(1 − z) × 0.15`
  - `illum = 0.60 + diffuse × 0.34 + broad × 0.055`
  - R = `c.r × illum + spec × 0.62 + rim × c.r × 0.10 + scatter × c.r`, G = `… spec × 0.66 … rim × 0.11 …`, B = `… spec × 0.72 … rim × 0.13 …` (0~1로 자름)
  - 알파 = `clamp((1 − √(x² + y²)) × 크기 × 0.52, 0, 1)` (가장자리 약 2px만 흐림)
- **몸 그리기**: 변환 = 위치, 회전 `rotation + roll`, 늘임 `deform` (대기 중이면 × 숨 `(1 + b, 1 − b)`, `b = sin(idle_phase) × 0.018`). 텍스처를 `[−r, r]²`에, `r = radius × visual_scale`. 합체 빛: 흰 원 `α = glow × 0.55`, 반지름 `r × (0.72 + glow × 0.2)`
- **얼굴** (같은 변환 안, 눈 크기는 절대 px × k): `eye = clamp(3.8 + L × 0.75, 3.8, 7.6)`, 눈 높이 `−0.12r`, 간격 `±0.30r`, 색 `#17203C`
  - 보통: 세로 캡슐 눈 — 반폭 `eye × 0.72`, 반높이 `eye × lerp(1.08, 1.42, L/6)`, 흰 반사점 (α 0.88) 중심 `(−0.28 반폭, −0.40 반높이)`, 반지름 `max(1, 0.27 반폭)`
  - 깜빡임: 대기 중이고 `sin(idle_phase × 0.73 + color) > 0.985`면 눈 대신 가로선 (`±eye`, 두께 3)
  - MAX: 반달눈 호 (중심 `(±간격, 눈 높이 + 2)`, 반지름 `eye + 2.5`, 각 `π + 0.22 ~ 2π − 0.22`, 두께 4), 볼 `#FF5F87` α 0.52 원 2개 (`(±0.48r, 0.11r)`, 반지름 7.5), 미소 호 (중심 `(0, 0.12r)`, 반지름 `0.105r`, 각 `0.16 ~ π − 0.16`, 두께 4)
- **그림자** (모든 몸보다 먼저): 몸과 같은 늘임·숨, 오프셋 `(0.06r, 0.58r)`을 `rotation + roll`로 돌림, 세로 납작 × 0.27, 반지름 `0.70r` 원 `Color(0.015, 0.02, 0.06, 0.27)`
- **그림 상태 갱신** (매 틱):
  - `visual_scale → 1` (`min(dt×13, 1)`로 보간), `merge_glow −= dt × 3.2`, `idle_phase += dt × idle_speed` (생성 때 위상 `U(0, 2π)`, 속도 `U(1.5, 2.1)`, 그림 난수)
  - `rotation → 중력 각도` (`g.angle() − π/2`, `lerp_angle`, `min(dt×8, 1)`) — 얼굴이 중력 쪽으로 천천히 돈다
  - `impact −= dt × 4.8`
  - 대기 중: 변형 목표 `(1, 1)`, `roll → 0` (`lerp_angle`, `min(dt×4.5, 1)`)
  - `deform → 목표` (`min(dt×11, 1)`)
- **움직이는 중 (물리 단계 안)**: `roll += (v·t / max(r, 1)) × dt × 0.86`. 낙하 속도 `f = max(0, v·g)`, `s = clamp(f / 5100, 0, 0.19)`, 목표 `(1 − 0.55s, 1 + s)` — 떨어질 때 늘어남. `impact > 0`이면 목표 `(1 + 0.18i, 1 − 0.20i)` — 부딪힐 때 찌그러짐
- **들썩임**: 대기 중 그리는 위치 = `p − g × sin(idle_phase) × 1.8`
- **속도 잔상** (움직이는 중, 속도 > 190): 길이 `clamp(속도 × 0.045, 12, 52)`, 슬라임 색 `α = clamp((속도 − 190) / 950, 0, 0.16)`, 선 3개 (옆으로 `−0.28r, 0, +0.28r`), 시작 `p − 방향 × 0.58r + 옆`, 끝 = 시작 − 방향 × 길이, 두께 2.5 (가운데) / 1.5
- 효과 색: 흡수 = 새 슬라임 색 (새 레벨 밝기), MAX CLEAR = 두 슬라임 색 A·B와 그 중간색
- **합체 잔상** 0.36초: 두 원이 각자 자리에서 중점으로 `smoothstep` 이동, 반지름 (둘 다) `max(r_a, r_b) × lerp(1, 0.04, 진행)` → **#87부터 각자 자기 반지름** `r_a × lerp(…)`·`r_b × lerp(…)` (2026-10-17 사용자 결정, §12-G.13), `α (1 − 진행) × 0.78` (흡수는 효과 색, MAX CLEAR는 A·B 각각)
- **합체 파동** 0.68초 (`power` = 흡수 1, MAX CLEAR 1.65, 고리 색 = 효과 색 / 중간색): 흰 섬광 원 `α min(1, (1−p)³ × 0.72 × power)`, 반지름 `lerp(20, 7, p) × power`. 고리 `lerp(10, 94, p) × power`, 색 `lightened(0.35)` `α 1 − p`, 두께 `lerp(8, 1.2, p) × power`. 두 번째 고리 `q = clamp((p − 0.14) / 0.86)`: `lightened(0.55)` `α (1 − q) × 0.48`, 반지름 `lerp(8, 70, q) × power`, 두께 `lerp(4.5, 1, q) × power`. MAX CLEAR는 반원 두 개 추가 (**오른쪽 반 `−π/2 ~ π/2` = 색 A, 왼쪽 반 `π/2 ~ 3π/2` = 색 B** — 2026-10-17 정정, 처음에 "위 반·아래 반"으로 잘못 적었다. `lightened(0.30)`, 반지름 `lerp(16, 112, p) × power`, 두께 `lerp(6, 1, p)`)
- **입자** 0.75초: 흡수 14개 (각 `2πi/14 ± 0.16`, 속도 `U(90, 230)`, 색 `lightened(U(0, 0.35))`, 크기 `U(2.5, 6)`), MAX CLEAR 26개 (`± 0.12`, `U(150, 360)`, 색 A·B 번갈아 `lightened(U(0.08, 0.45))`, 크기 `U(4, 9)`). 매 틱 `p += v dt`, `v *= 0.90^(dt×60)`, 그리기 반지름 `크기 × (1 − 0.45 진행)`, `α 1 − 진행`
- **점수 팝업** 0.86초: "+점수" / "MAX CLEAR  +점수", `#FFF4B5`, 크기 20, 초당 42px 위로, `α 1 − 진행`. 위치는 원본 오프셋 대신 **가운데 정렬** (글꼴이 달라서)
- **중력 전환** 0.28초: `#8EC8FF` `α sin(진행 × π) × 0.22`. 보드 중심에서 `±g × 88` 화살 선 (두께 5) + 끝 삼각형 (끝 `+g × 21`, 밑 `−g × 6 ± 옆 × 16`), 도착 벽 (중력 쪽 벽) 전체 선 두께 5
- **입구 막대** (대기 중, 게임오버 아님): 방향마다 그 방향 입구 벽의 가운데 (DOWN → 위 벽, UP → 아래 벽, RIGHT → 왼쪽 벽, LEFT → 오른쪽 벽). 반길이 35 (지금 중력 방향) / 27, 바닥 선 `Color(0.02, 0.03, 0.08, 0.9)` 두께 10 위에 3단계 색 두께 6. **빨간 막대도 그대로 둔다** (2026-10-16 사용자: "슬라임 모드는 입구 경고의 빨간 막대 유지" — 턴제에서 막힘 빨간 벽을 없앤 #77과는 별개)
- **FINAL MOVE 띠** (FINAL MOVE 대기 중): 상자 `(145, 보드 위 + 22, 350, 62)`, 바탕 `Color(0.08, 0.05, 0.10, 0.78)`, 테두리 `#FFCF66` 3px `α 0.82 + sin(ms × 0.008) × 0.18`, 글자 "FINAL MOVE" 28 (상자 가운데)
- **CHAIN 표시** (`chain ≥ 2`, 반응 뒤 1.15초): "n CHAIN  x1.25" `#FFF0A0` `α clamp(남은 시간 / 0.30)`, 크기 25, 보드 위 + 52, 가로 가운데
- **화면 흔들림**: 남은 시간 동안 매 프레임 `(U(−s, s), U(−s, s))`, `s → 0` (`min(dt×9, 1)`). 끝나면 위치를 0으로 (`min(dt×18, 1)`). MAX 완성 4·0.16초, MAX CLEAR 9·0.34초, 게임오버 5·0.24초. 흔드는 것 = 보드·슬라임·연출·HUD (원본과 같다). 결과·랭킹 창은 흔들지 않는다

### 12-G.7 소리 (원본 합성 그대로 — `SfxBank`, `SFX` 버스·음소거 공유)
- 합성: 22,050Hz 모노 16비트. 주파수를 시작 → 끝으로 직선 변화, `φ += 2π f / 22050`, 파형 `sin φ × 0.78 + sin 2.03φ × 0.22`, 엔벨로프 `min(p / 0.08, 1) × (1 − p)^1.65`, × 음량

| 이름 | 시작 → 끝 Hz | 길이 | 음량 | 재생 |
|---|---|---|---|---|
| `slime_impact` | 135 → 92 | 0.10 | 0.20 | −8dB, 음높이 `lerp(1.15, 0.78, 세기)`, 세기 > 0.22·쿨다운 0.09초 |
| `slime_gravity` | 230 → 360 | 0.14 | 0.18 | 턴 시작, −4dB |
| `slime_merge` | 390 → 610 | 0.20 | 0.22 | 흡수, 음높이 `1 + min(chain × 0.055, 0.42)`, −4dB |
| `slime_max` | 330 → 760 | 0.34 | 0.25 | MAX 완성 (흡수음 대신), 음높이 같은 식 |
| `slime_clear` | 210 → 880 | 0.48 | 0.28 | MAX CLEAR, −4dB |
| `slime_game_over` | 260 → 105 | 0.52 | 0.23 | 게임오버, −4dB |

- 외부 음원 파일 우선 규칙 (§12-F)은 이 모드에 적용하지 않는다 — 원본 합성음 그대로

### 12-G.8 앱 연결 (우리 껍데기)
- **시작 화면**: 카드 3장. BLITZ·CLASSIC 카드 높이 480 → **400**, 그 아래 가로로 긴 **SLIME 카드** `Rect2(side, card_y + 400 + gap, width − 2 side, 132)` (기준 1080 폭: x 72, y 1403, 936 × 132). 아래 아이콘 줄 `bottom_y` 1550 → **1600** (긴 화면 보정식 그대로)
  - SLIME 카드 안: 왼쪽 아이콘 100px (L3 초록 슬라임 얼굴 — `SlimeView` 그리기로 만든 텍스처), 이름 `SLIME`, 설명 "같은 색이면 크기 상관없이 흡수", 오른쪽 `BEST n`. 선택 강조색 `#59E2AB`
- **장면 전환**: SLIME 카드 → 마지막 모드 저장 → `SlimeMain`. 결과 화면 "모드 선택" → 시작 화면, "다시 하기"·R → `SlimeMain` 다시 불러오기
- **입력**: `InputRouter` 스와이프·방향키/WASD. 움직이는 중에는 입력을 받지 않는다 (원본). 턴제와 같이 잠금이 풀린 뒤 손을 뗄 때 받는다 (`set_accept_release_after_unlock(true)`)
- **턴 입력 표시** (`TurnInputIndicator`, 원본에 없는 추가): 대기 = 밝은 테두리 + 네 방향 화살표 + 똑딱·5ms 진동, 움직이는 중 = 흐린 테두리 + 도는 빛, 움직이는 중 스와이프 = 회색 화살표 0.3초. **막힘 표시 (빨간 화살표·✕·"막힘")는 쓰지 않는다** — 이 모드는 막힌 방향으로도 밀 수 있다. 테두리는 슬라임 보드 사각형 기준 (원본 4px 테두리 바깥)
- **진동**: 스와이프 8ms (기존 `Haptics`, PC 무동작)
- **결과 화면**: 원본 결과 상자 대신 `GameOverPanel` — 점수 (올라가는 숫자), 턴, 최고 연쇄, MAX 완성 n/7, 새 기록 배지 (`새 기록! n위`), "ALL TIME 최고 점수 · T 최고 턴 · C 최고 연쇄" 한 줄. 버튼은 다른 모드와 같다. 게임오버 소리·흔들림이 끝난 뒤 연다
- **랭킹**: `RankingPanel`에 `SLIME` 탭 (BLITZ·CLASSIC 오른쪽). 열: 순위 · 점수 · 턴 · 연쇄 · MAX · 날짜
- **저장** (`SaveStore`, `user://save.cfg` — 원본의 `gravity_slime_save.cfg`는 쓰지 않는다): 랭킹 `slime` TOP 10 (`score`, `date`, `turns`, `max_chain`, `max_colors`), 기록 최고 점수·최고 턴·최고 연쇄, 마지막 모드 `"slime"`. 게임오버 때 한 번 저장 (원본은 바뀔 때마다 저장 — 다른 모드와 맞춘다). 손상·없음이면 0
- **디버그**: 모드 순환 단축키가 TURN → BLITZ → SLIME → TURN

### 12-G.9 검증
**테스트** (`tests/`, 래퍼 일반 묶음에 추가)
- 원본 회귀 4개 대응:
  - 입구: 네 방향 각각 입구를 막고 그 방향으로 밀어도 턴이 시작되고, 막힌 동안 겹쳐 생성되지 않고, 기존 슬라임이 움직이면 대기 슬라임이 들어오고, 턴이 끝나 입력을 받는다. FINAL MOVE 턴은 생성 없이 진행된다
  - MAX CLEAR: 색이 같든 다르든 정확히 맞닿은 MAX 둘이 사라지고 7,500점
  - 크기·해금: 레벨 반지름 표, 질량 1~64 반지름 단조 증가, 문턱 질량 = 표 반지름, 8 + 16 → 24 (반지름 = 질량 식), 32 + 32 → 64·112. 해금 점수 4개 경계 (−1점 미해금, 정확히 해금, 색 수 4~7)
  - 쌓임 미끄러짐: 네 방향에서 일직선 두 슬라임의 위쪽이 옆으로 미끄러지고 중력축 속도는 생기지 않는다
- 추가:
  - 묶음 개수표: 수 9/10/15/16 × 턴 29/30/59/60 × 완화 유무
  - 색 주머니: 해금 색이 정확히 2개씩, 새 색이 앞 2개에 강제
  - 레벨 분포: 시드 고정 10,000번 70/25/5 ± 1.5%p
  - 연쇄 배수: 1.00 → 2.75 (8연쇄부터 고정), `round`, turn 0은 연쇄 없음
  - 넘침: 40 + 30 → 64, 점수 `70 × 25 + 2,500`
  - MAX와 같은 색 작은 슬라임은 흡수하지 않음
  - 입장 취소: 0.9초 초과 대기 시 대기열 전체 버림
  - 40개 한도, FINAL MOVE 두 갈래 (성공 → 계속, NEXT 유지 / 실패 → 게임오버)
  - 입구 막대 경계 (여유 14.9 빨강, 69.9 노랑, 70 청록)
  - 결정론: 같은 시드 + 같은 스와이프 30턴 → 같은 해시. 엔진 60Hz / 120Hz 같은 해시
  - 그림을 끈 실행과 켠 실행이 같은 해시
  - 기존 두 모드 물리 해시 동일
- **패리티 (로컬 전용, 래퍼 밖)**: `tests/tools/run_slime_parity.ps1 -PrototypePath <원본 prototype 폴더>`
  - 원본 `main.gd`를 그 경로에서 읽어 (저장소에 복사하지 않음, 원본 폴더에 새 파일을 만들지 않음 — 필요하면 임시 폴더에 복사해 실행) 같은 장면을 원본과 `SlimeSim`에서 틱마다 기록해 비교한다. 원본 기록 저장·소리는 테스트 하위 클래스로 막는다 (원본 테스트와 같은 방식)
  - 장면 6개 (난수를 쓰지 않게 상태를 직접 놓는다): ① 섞인 색·질량 12개 고정 배치, 중력 DOWN, 생성 없이 턴 끝까지 ② 같은 배치 LEFT ③ 같은 색 셋 연쇄 흡수 ④ MAX 둘 + 주변 6개 MAX CLEAR 밀기 ⑤ 서로 다른 색 4개 수직 탑 + 빠른 벽 충돌 ⑥ NEXT 3개를 직접 정해 막힌 입구에서 대기 후 입장
  - 합격: 틱마다 위치·속도 차 ≤ 1e-6px, 수·질량·점수·연쇄·턴 끝 틱이 같다. 다르면 첫 차이 틱과 원인을 보고
- **봇 측정 (관측만)**: `SlimeSim` 헤드리스, 시드 1~100, 250턴 상한, 전략 3개 (원본 `balance_simulator.py`와 같은 뜻)
  - 무작위: 봇 난수로 4방향 균등
  - 공간 우선: 방향마다 상태를 복제해 생성 없이 그 턴 끝까지 돌린 뒤, 그 방향 입구의 여유가 가장 큰 방향
  - 합체 우선: 같은 복제에서 `점수 증가 × 3 + 여유`가 가장 큰 방향
  - 동률은 봇 난수 × 0.01
  - 보고: 평균·중앙 턴, 250턴 도달 판 수, 평균·중앙 점수, 판 끝 해금 색 수 분포, MAX 완성·MAX CLEAR 횟수, FINAL MOVE 발생·성공률, 입장 취소 횟수, 턴 시간 p50/p95 (시뮬레이션 초), 최대 슬라임 수
- **캡처** (두 비율 540×960·540×1170, 고정 시드·고정 그림 시간): #79 `48_slime_core`, #80 `49_slime_states` (첫 입장 중, 대기 + 3단계 막대 셋 다, 움직이는 중 늘어남·잔상, 흡수 중 파동, MAX 얼굴, MAX CLEAR 반원 파동, FINAL MOVE 띠, 깜빡임), #81 `50_slime_shell` (시작 화면 카드 3장, 랭킹 SLIME 탭, 결과 화면)
- **성능**: 창 측정 (`--disable-vsync`)으로 슬라임 40개가 움직이는 장면 프레임 p99 보고 (기준 16.7ms 이하)
- **스모크**: 기본·`--mode=turn`·`--mode=blitz`·`--mode=slime` 4종 에러 0

### 12-G.10 단계 — 인박스 #79 → #80 → #81
| 항목 | 범위 | 확인 |
|---|---|---|
| **#79** 규칙·물리 코어 | `SlimeConfig`, `SlimeSim` (§12-G.2~12-G.4), 최소 화면 (보드·색 원·입구 막대·FINAL MOVE 띠·HUD 문구·원본 결과 상자 임시), 방향키·스와이프·R, `GameMode.SLIME`·`--mode=slime`, 테스트·패리티·봇 측정 | 패리티 6장면, 해시, 봇 표, `48` |
| **#80** 그림·연출·소리 | §12-G.6 전부, §12-G.7 소리 6종 | `49`, 그림 켜고 끈 해시 동일, 성능 |
| **#81** 앱 연결 | §12-G.8 전부 (시작 카드·랭킹 탭·저장·결과·소리 버튼·턴 입력 표시·진동·장면 왕복) | `50`, 시작 → SLIME → 결과 → 랭킹 → 돌아오기 → 다시 하기 왕복에서 모든 버튼 동작 (#73 교훈), 사용자 저장 파일 해시 불변 |

**#79 결과 — 병합** ([PR #81](https://github.com/jeongmo-dot/gravity_orb/pull/81) `46aef16`, 2026-10-16): `SlimeConfig`·`SlimeSim` (`RefCounted`, 고정 1/60초, 게임·그림 난수 분리, 사건 목록, 복제·상태 해시), `SlimeMain` 최소 화면, `GameMode.SLIME`·`--mode=slime`. **원본 패리티 6장면 틱마다 ≤ 1e-6px 통과** (원본은 임시 폴더 복사본에서 하위 클래스로 실행 — 저장소에 원본 코드 없음), 같은 시드·그림 켜고 끄기·60/120Hz 해시 일치, TURN·BLITZ 해시 동일, 래퍼 321/321, 스모크 4종 (Codex). Claude 검수 (diff·`48` 두 비율, 재실행 없음): 규칙·물리 코어는 원본 처리 순서·배열 반복 순서 그대로

봇 관측 (300판, 250턴 상한, 수치 변경 없음):

| 전략 | 턴 평균 / 중앙 | 250턴 | 점수 평균 | 끝 해금 색 | MAX 완성 / CLEAR | FINAL MOVE 발생 / 성공 | 입장 취소 |
|---|---|---|---|---|---|---|---|
| 무작위 | 66.6 / 70 | 0 | 149,234 | 4색 32 · 5색 66 | 2.33 / 0.73 | 10 / 80% | 0.81 |
| 공간 우선 | 82.1 / 84 | 0 | 142,003 | 4색 50 · 5색 49 | 2.26 / 0.69 | 44 / 86% | 0.64 |
| 합체 우선 | 64.0 / 70.5 | 0 | 161,904 | 5색 69 · 6색 2 | 2.21 / 0.73 | 3 / 100% | 0.55 |

- 원본 `BALANCE_REPORT.md` (근사 모델)는 공간 우선이 100턴 이상 버텼다고 했지만, 원본 물리 그대로 돌리면 **어느 전략도 250턴에 못 가고 평균 64~82턴**이다. 턴 시간 중앙값이 정확히 입장 3개 0.63초 + 상한 1.85초 = 2.48초 (p95 2.78초 = 입장 4개 + 1.85초) — 대부분의 턴이 정지 판정 전에 1.85초 상한으로 끝난다. 한 판 약 3분
- 50만 점 (7색)은 300판 중 0번, 30만 점 (6색)은 2번 — 뒤 두 색은 사실상 나오지 않는다 (관측. 원본 그대로 두는 것이 사용자 결정)

**#79에서 명세와 달라 #80으로 넘기는 것** (코어가 아니라 표시 쪽이라 병합 후 #80에서 함께 고친다)
- 메시지가 원본 한국어가 아니라 영어 (`"Gravity changed"`, `"Choose gravity"` 등 — §12-G.3 메시지 표). `48` 캡처는 캡처 스크립트가 메시지를 한국어로 덮어써서 드러나지 않았다 → 캡처는 시뮬레이션이 실제로 낸 메시지를 그대로 찍는다
- HUD가 §12-G.5 표와 다르다: 색 (BEST `#FFE77A`·SCORE `#75E6A4`·TURN `#B8C6ED`·GRAVITY `#FFC75F`·메시지 `#DFE8FF` 대신 세 가지 색), 숫자 글꼴 (Orbitron 대신 Noto), `%06d`·`%02d` 자리 채움 없음, 정보 줄이 `COLORS n  SLIMES n` (원본 `SLIME n · C n/7 · MAX n/7`), NEXT 16 → 17
- FINAL MOVE 띠가 진행 턴에도 남는다 (원본은 대기 중에만), 테두리 깜빡임 (`α 0.82 + sin(ms × 0.008) × 0.18`) 없음
- 보드 격자가 원본보다 밝다 (`Color(0.35, 0.47, 0.72, 0.18)` → 원본 `Color(0.2, 0.3, 0.55, 0.10)`)
- **입구 막대가 원본과 다르다**: 위험 색이 분홍 슬라임 색 `#FF7595` (원본 빨강 `#FF5878` — 사용자가 유지하기로 한 그 빨간 막대), 주의·안전도 슬라임 색 (원본 `#FFD166`·`#55E0BC`), 반길이 55 고정 (원본 지금 중력 35 / 나머지 27), 같은 색 반투명 14 + 5 (원본 짙은 남색 `Color(0.02, 0.03, 0.08, 0.9)` 10 + 색 6), 슬라임보다 먼저 그림 (원본은 슬라임 뒤)
- 충돌음 사건이 **벽 충돌에서도** 나고 쿨다운을 쓴다 — 원본은 슬라임끼리 부딪힐 때만. 문턱도 `≥ 0.22` → 원본 `> 0.22`
- 흡수된 새 슬라임에 `impact = 0.75`를 준다 — 원본은 `impact` 대신 `visual_scale` (§12-G.3 식)·`merge_glow = 1`
- `48`의 FINAL MOVE 칸은 위·아래 입구가 안전 (청록)인데 띠가 떠 있다 — 실제로 네 입구가 모두 막힌 상태로 찍는다

**#80 1차 결과** (PR #82, 2026-10-17): #79에서 넘어온 표시 차이 (한국어 메시지·HUD 색·자리 채움·정보 줄·입구 막대 색과 길이·벽 충돌음·흡수 `visual_scale`)를 원본대로 고침. 384px 원본 식 재질, 캡슐 눈·MAX 표정·깜빡임·숨·들썩임·얼굴 방향·굴림·늘어남/찌그러짐·그림자·잔상, 흡수·MAX CLEAR·중력 전환·CHAIN·흔들림, 합성음 6종. 그림 켜고 끈 해시·60/120Hz·패리티 6장면 통과, TURN·BLITZ 해시 동일, 래퍼 326/326, 창 40개 p99 5.33ms (Codex). 슬라임 모양·얼굴·명암은 원본과 나란히 놓아 봐도 같다. Claude 검수 (diff·`49` 두 비율·원본 비교 사진 확대, 재실행 없음)에서 찾은 것:
- **입구 막대와 반응 효과 (파동·입자·점수 팝업)가 엉뚱한 곳에 그려진다**: `SlimeView._draw()`가 슬라임마다 `draw_set_transform(위치, 회전, 늘임)`을 걸고, 슬라임 반복이 끝난 뒤 되돌리지 않은 채 `_draw_reaction_effects()`·`_draw_entry_bars()`를 그린다 → 둘 다 **마지막 슬라임의 위치·회전·늘임 기준**으로 옮겨진다. `49`에서: 막대 칸 (2번)에 막대가 하나도 안 보이고, 흡수 칸 (3번)은 파동·팝업 없이 청록 막대 하나가 보드 오른쪽 밖에 떠 있고, FINAL MOVE 칸 (4번)은 네 벽의 빨간 막대 대신 빨간 막대 하나가 보드 안 아래쪽에 떠 있다. 패널 아래 바깥에도 잘린 고리 모양이 찍혔다. Codex 보고 ("안전·주의·위험 막대", "실제 FINAL MOVE")와 캡처가 다르다
- 막대 길이 테스트는 있지만 **위치** 테스트가 없어서 통과했다
- 입구 막대가 벽선에서 2px 안쪽에 그려진다 — 원본은 벽선 위 (`center.y = BOARD.position.y` 등)
- MAX CLEAR 반원 방향: 원본은 **오른쪽 반 (`−π/2 ~ π/2`) = 색 A, 왼쪽 반 = 색 B**다. §12-G.6에 "위 반 = A, 아래 반 = B"로 잘못 적은 것은 Claude 명세 오류 (이번에 §12-G.6을 고쳤다)

**#80 추가 요구 1** (같은 브랜치에서 이어서)
1. 슬라임을 다 그린 뒤 (그리고 그림자 반복 뒤에도) `draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)`으로 되돌리고 반응 효과·입구 막대를 그린다 — 효과와 막대는 보드 좌표 그대로
2. 입구 막대 중심을 벽선 위로 (2px 안쪽 오프셋 삭제)
3. MAX CLEAR 반원: 오른쪽 반 = 색 A (`−π/2 ~ π/2`), 왼쪽 반 = 색 B (`π/2 ~ 3π/2`)
4. **위치 회귀 테스트**: 화면 밖 `SubViewport`에 슬라임 몇 개 (마지막 슬라임은 보드 가운데가 아닌 곳, 회전·늘임 있는 상태) + 대기 상태로 그려 ① 네 벽 막대 중심 화소가 단계 색이고 ② 흡수 사건 직후 파동 고리가 반응 지점 둘레에 있는지 (지점에서 고리 반지름만큼 떨어진 화소가 바탕과 다름) 확인한다. 고치기 전 코드로 실패해야 한다
5. `49` 다시: 2번 칸 네 막대 (안전·주의·위험 섞임)가 네 벽 가운데, 3번 칸 흡수 파동·입자·팝업이 흡수 지점에, 4번 칸 네 막대 모두 빨강, 패널 밖에 그려진 것 없음. 원본 비교 사진도 다시
- 검수: `49` 두 비율·원본 비교, 그림 켜고 끈 해시·패리티 그대로, 물리 해시 동일

**#80 결과 — 병합** ([PR #82](https://github.com/jeongmo-dot/gravity_orb/pull/82) `8022fac`, 2026-10-17): 추가 요구 1 반영 — 그림자·슬라임 반복 뒤 변환 복원, 막대를 벽선 위로, MAX CLEAR 반원 오른쪽 = A·왼쪽 = B. 화면 밖 렌더 화소 테스트 (네 벽 막대 중심 색·MAX CLEAR 좌우 색)가 고치기 전 실패 (5/6) → 고친 뒤 6/6. 래퍼 327/327, 패리티·해시 그대로, 창 40개 p99 5.54ms (Codex). Claude 검수 (`49` 두 비율 확대·원본 비교, 재실행 없음): 막대 칸 네 벽에 단계 색, 흡수 칸 효과가 흡수 지점에, FINAL MOVE 칸 네 벽 모두 빨강 + MAX CLEAR 파동이 반응 지점에, 패널 밖 잔상 없음
- (#84에서 발견) #81의 시작 화면 → SLIME 전환이 **릴리스 창에서 멈췄다**: `Main`이 장면 전환으로 빠진 뒤에도 `FeedbackDirector._prewarm_visual_resources_offscreen()`의 대기 코루틴이 `get_tree()` (null)를 불러 오류 후 종료. #84에서 트리 소속·`SceneTree`·임시 viewport를 대기 전후로 확인하게 고치고 회귀 테스트 추가 (사용자 승인, Codex 보고). 헤드리스 테스트·스모크는 이 경로 (헤드리스는 프리워밍을 건너뜀)를 지나지 않아 놓쳤다
- 알아 둘 것: 화소 테스트는 헤드리스 (dummy renderer)에서 화소 부분을 건너뛰고, 실제 화소는 창 실행 `tests/run_slime_visual_render_test.ps1`에서만 본다 → #81에서 `tests/capture_screens.ps1` 실행에 포함시켜 캡처할 때마다 같이 돌게 한다

**#81 결과 — 병합** ([PR #83](https://github.com/jeongmo-dot/gravity_orb/pull/83) `e23e776`, 2026-10-17): 시작 화면 카드 3장 (BLITZ·CLASSIC 400 + 가로 SLIME 카드, 아이콘 줄 1600), `SlimeMain`에서 `UI.tscn`의 실제 `GameOverPanel`·`RankingPanel`·`HudSoundButton`을 재사용, SLIME 결과 (점수·턴·최고 연쇄·MAX n/7·새 기록 순위·ALL TIME), 랭킹 SLIME 탭 6열, `SaveStore` 랭킹 `slime`·최고 점수/턴/연쇄 (순위 밖 판도 갱신)·마지막 모드, 결과 → 랭킹 → 돌아오기 후 버튼 복구 (#73), 턴 입력 표시를 슬라임 보드에 연결, 스와이프 8ms·대기 5ms 진동, 디버그 모드 순환, 캡처 때 화소 회귀 같이 실행. 래퍼 331/331, 스모크 4종, 사용자 저장 파일 변경 0 (Codex). Claude 검수 (diff·`50` 시작·랭킹·결과·`01` 두 비율, 재실행 없음): 세 화면 모두 겹침·잘림 없음

남은 것 → #83:
- **게임 화면의 입력 표시를 캡처로 보지 못했다** — `50`은 시작·랭킹·결과만, `48`·`49`는 셸을 끄고 찍는다 (Claude 명세 누락). 코드로 계산하면 (9:16, 캔버스 1080×1920) 슬라임 화면에서도 턴제처럼 네 방향 화살표를 그려서:
  - 아래 화살표 (보드 아래 + 34, y 약 1697~1722, x 512~568)가 소리 버튼 (y 1699~1803, x 488~592)과 겹친다
  - 위 화살표 (y 약 434~460, x 512~568)가 원본 메시지 줄 (기준선 y 약 464, 글자 높이 약 29)의 긴 문구와 겹친다 — 입력 대기 중에 뜨는 "FINAL MOVE · 한 번의 중력 이동으로 공간을 만드세요", "공간 확보 성공 · 다음 중력을 선택하세요"
  - 네 화살표가 벽 가운데 입구 막대 바로 바깥에 붙어, 빨간 위험 막대 옆 화살표가 턴제의 "막힌 방향"처럼 읽힐 수 있다
- 시작 화면 SLIME 카드 아이콘이 입이 있는 따로 그린 얼굴이다 — 게임 안 L3 슬라임 (캡슐 눈·반사점, 입 없음)과 다르다

#### 12-G.11 슬라임 모드 입력 표시 정리 (#83)
- 결정 (Claude, 2026-10-17): **슬라임 모드는 방향 화살표를 그리지 않는다** — 이 모드는 네 방향이 언제나 가능해 화살표가 주는 정보가 없고, 원본 HUD 메시지·입구 막대·소리 버튼과 부딪힌다. 입력 가능·잠김 구분 (§12-T.2, 사용자 2026-10-12)은 테두리·빛·소리로 한다
  - 대기: 밝은 테두리 + 숨쉬기 + 똑딱 + 5ms 진동 (그대로)
  - 움직이는 중: 흐린 테두리 + 도는 빛 (그대로)
  - **도는 빛 버그** (2026-10-17 사용자 플레이: "게임 판 외곽선을 도는 애니메이션이 이상하게 출력"): `SlimeGame.advance_elapsed()`가 시뮬레이션 한 걸음 (1/60초)마다 `_sync_input_lock()` → `TurnInputIndicator.set_slime_state(false, …)`를 부르고, `set_slime_state()`는 잠김 상태면 **부를 때마다** `_orbit_elapsed = 0`으로 되돌린다 → 빛이 돌지 못하고 왼쪽 위 모서리 근처에서 떨리며, 꼬리는 음수 진행값이 둘레 끝으로 감겨 왼쪽 변에 붙는다. 턴제는 `_on_state_changed()`가 상태가 바뀔 때만 불려 문제없다. 고침: 도는 빛 진행을 따로 세지 않고 **잠김 시계에서 바로 계산**한다 (§12-T.2.2 — 사용자 요청으로 한 바퀴 = 잠김 시간). 같은 상태를 매 걸음 다시 알려도 진행이 되돌아가지 않는 회귀 테스트 (지금 코드로 실패해야 함)
  - 거절 (움직이는 중 스와이프): 회색 화살표 대신 **테두리가 회색 (`REJECTED_COLOR`)으로 0.3초** 번쩍인 뒤 흐린 테두리로
  - 턴제는 그대로 (화살표·막힘 표시 유지)
- 소리 버튼은 지금 자리 (보드 아래 + 30) 그대로 — 화살표가 없으면 겹치지 않는다. 도는 빛 경로 (보드 + 14px)와도 떨어져 있는지 캡처로 본다
- SLIME 카드 아이콘을 게임 안 L3 초록 슬라임과 같은 그림으로 (`SlimeView` 재질 텍스처·캡슐 눈·반사점, 입 없음)
- 새 캡처 `50_slime_shell_play` 두 비율: ① 대기 (막대 단계 섞임) ② 대기 + FINAL MOVE (네 막대 빨강 + 긴 메시지) ③ 움직이는 중 (도는 빛) ④ 거절 (회색 테두리). 셸을 켠 실제 게임 화면으로 찍는다
- 검수: `50` 두 비율 — 메시지·막대·테두리·도는 빛·소리 버튼이 서로 겹치지 않음, 턴제 입력 표시 캡처 (`44`·`45`·`46`) 그대로, 물리 해시·패리티 그대로

**#83 결과 — 병합** ([PR #86](https://github.com/jeongmo-dot/gravity_orb/pull/86) `41f6bcc`, 2026-10-17): 슬라임 모드 화살표 없음 (`_slime_mode`에서 화살표 그리기 건너뜀), 거절은 테두리 회색 0.3초, 대기 테두리 숨쉬기. 도는 빛 진행은 잠김 시계에서 — 턴제 `settle_elapsed / max_settle_time` (`SPAWNING` 0), 슬라임 `SlimeGame`이 예정·실제 입장 끝 + 1.85초로 계산하고 뒤로 가지 않음 (같은 잠김을 매 걸음 다시 알려도 그대로 — 슬라임 빛 버그 해결). SLIME 카드 아이콘은 게임 L3 재질·캡슐 눈·입 없음. 래퍼 334/334, 패리티·해시 그대로 (Codex). Claude 검수 (diff·`45_a`·`45_b`, 재실행 없음): 턴제 빛이 진행 1/3 (오른쪽 변 1/3 지점)·2/3 (아래 변)에 정확히 있다
- **캡처가 남아 있지 않았다**: Codex가 마지막에 `-HudScenesOnly`로 다시 돌려 출력 폴더에 HUD 장면 17장만 남았다 — `50_slime_shell_play_*` 네 장과 `01_start_screen`은 보고에만 있고 파일이 없어 Claude가 보지 못했다. 코드로는 화살표가 그려지지 않는 것이 분명하고 빛 경로 (보드 + 14px)와 소리 버튼 (보드 아래 + 30)도 떨어져 있어 병합하고, 화면은 #85의 전체 캡처에서 함께 본다
- **릴리스 빌드를 덮었다**: 검증 빌드를 `-Debug`가 아니라 릴리스로 돌려 `build/windows/GravityOrb_v0.13.0.exe`가 #83 브랜치 작업 트리 내용 (111,168,488바이트)으로 바뀌었고, `_BUILD.txt` 커밋은 그 전 main `17d3c8a`로 적혀 실제 내용과 다르다. 원래 0.13.0 (`d04abba`)은 남아 있지 않다. 내용은 지금 main (`41f6bcc`)과 같다

#### 12-G.12 슬라임 MAX도 계속 자란다 (기획서 0.13.1 — #85)
사용자 (2026-10-17, 0.13.0 플레이): "녹색 슬라임은 레벨이 최대가 된 이후로 변화가 없네" → Claude 설명 (원본은 MAX가 더 흡수하지 않음) → **"슬라임 모드는 계속 더 커지게 하자"**

**규칙** (원본에서 바꾸는 것은 아래뿐 — 나머지는 §12-G.3 그대로)
- **같은 색이면 MAX도 흡수한다.** 질량 상한 64를 없앤다 — `m = a + b` (버리는 몫 없음). MAX (64 이상)끼리도 같은 색이면 합쳐진다
- 판정 순서가 바뀐다: ① 같은 색 → 흡수 (질량 무관) ② 다른 색이고 둘 다 64 이상 → MAX CLEAR (원본처럼 7,500점, 165px 밀기) ③ 그 외 충돌만. 원본은 ②를 ①보다 먼저 봐서 같은 색 MAX 둘도 사라졌다
- **크기**: 64까지는 원본 그대로 (32~63은 101 → 108 보간, 64에서 112). 64 넘으면 `r = min(112 × (m / 64)^0.2, 165)` — 질량이 두 배가 될 때마다 약 15% 커진다 (원본 위쪽 단계의 커지는 비율 1.20·1.11에 이어지게). 질량 128 → 128.6, 192 → 140, 256 → 147.8, 약 444부터 165 (지름 330 = 보드 폭 550의 60%)에서 멈춘다. 상한은 보드 안에서 물리가 깨지지 않게 하는 안전 한도
- 레벨·얼굴: 64 이상은 계속 MAX (L6) — 반달눈·볼·미소 그대로. "MAX 완성 색"·`+2,500`은 처음 64를 넘는 흡수 한 번만 (원본 그대로)
- **점수**: 원본 식 그대로 `합친 질량 × 25` (상한 없음) — 큰 MAX에 작은 슬라임을 먹일수록 한 번에 큰 점수 (MAX 200 + 1 → 5,025). 점수가 빨리 올라 색 해금 (5만·15만·30만·50만)도 빨라질 수 있다 → 봇 측정으로 보고 필요하면 따로 정한다
- 흡수 연출·소리는 원본 그대로 (새 슬라임이 `visual_scale`로 부풀며 커지는 것이 보인다)
- 재질 텍스처: L6은 반지름 165 × k = 278px까지 커지므로 **L6만 512px** (같은 식)
- 새 필드 (`SlimeConfig`): `max_growth_enabled` (bool, 기본 **true** — false면 원본 규칙: 패리티 검사는 false로), `max_growth_exponent` **0.2**, `max_growth_radius_cap` **165**

**검수**
- 테스트: 같은 색 MAX + L0 → 질량 65·반지름 식, 같은 색 MAX 64 + 64 → 128·128.6, 다른 색 MAX 둘 → MAX CLEAR 7,500, 처음 64를 넘을 때만 +2,500, 반지름 단조 증가·165에서 멈춤, 반지름 165 슬라임이 벽 처리에서 보드 안에 머묾, `max_growth_enabled = false`면 원본과 같음 (넘는 몫 버림·MAX 흡수 없음)
- 패리티: `max_growth_enabled = false`로 6장면 그대로 통과
- 봇 측정: #79와 같은 조건 (시드 1~100, 250턴, 전략 3개)으로 다시 — 턴·점수·해금 색 분포·MAX 완성/CLEAR·최대 반지름·FINAL MOVE를 #79 표와 나란히
- 캡처: `51_slime_max_growth` 두 비율 — 질량 64·128·256·450 이상 MAX를 나란히 (보드 안), 큰 MAX가 작은 같은 색을 흡수하는 순간

**#85 결과 — 병합** ([PR #87](https://github.com/jeongmo-dot/gravity_orb/pull/87) `49477c7`, 2026-10-17): 판정 순서 ① 같은 색 흡수 (성장 켜짐이면 질량 무관) ② 둘 다 64 이상 → MAX CLEAR, 64 넘는 반지름 식·165 상한, `+2,500`은 두 재료 모두 64 미만일 때만, L6 재질 512px, `maximum_slime_radius` 관측값 (해시에는 안 넣음). 성장을 끄면 원본 순서와 같아 패리티 6장면 통과. 래퍼 338/338, 해시 그대로, 검증 빌드는 `-Debug`만, 마지막 실행이 전체 캡처 146장 (Codex). Claude 검수 (diff·`51`·`50_slime_shell_play_*` 네 장·`01` 두 비율, 재실행 없음): 64·128·256·451 크기 단계가 보이고 451은 165에서 보드 안. #83에서 못 본 슬라임 대기·FINAL MOVE·움직임·거절 화면은 화살표 없음, 네 막대 빨강, 소리 버튼 겹침 없음

봇 관측 (#79 → #85, 100판씩, 250턴 상한 — 도달 0):

| 전략 | 턴 평균 | 점수 평균 | 6색까지 연 판 | MAX 완성 / CLEAR | 최대 반지름 평균 | FINAL MOVE 발생 / 성공 |
|---|---|---|---|---|---|---|
| 무작위 | 66.6 → **71.3** | 149,234 → **184,406** | 0 → 1 | 2.33 / 0.73 → 2.34 / 0.75 | 124.8 | 10 / 80% → 7 / 71% |
| 공간 우선 | 82.1 → **90.0** | 142,003 → **178,687** | 0 → 2 | 2.26 / 0.69 → 2.52 / 0.81 | 127.2 | 44 / 86% → 64 / 88% |
| 합체 우선 | 64.0 → **68.4** | 161,904 → **202,505** | 2 → 12 | 2.21 / 0.73 → 2.34 / 0.82 | 123.4 | 3 / 100% → 1 / 100% |

- 한 판이 5~10% 길어지고 점수는 23~26% 오른다. 최대 반지름 평균 약 125 (질량 약 110) — 한 판 동안 MAX가 질량 두 배까지 크는 일은 드물어 걱정했던 점수 폭주는 크지 않다. 6색 해금이 조금 늘었고 7색은 여전히 0
- 남은 것 (Claude 검수에서) → #87:
  - **도는 빛이 메시지 줄 위를 지나간다** (`50_slime_shell_play_busy`): 빛 경로가 보드 + 14px라 위 변의 빛 (지름 20 + 빛무리 44 논리 px)이 원본 메시지 줄 (보드 위 약 23px) 글자 아래쪽에 겹친다. 잠김 동안 메시지 ("중력 전환 · 슬라임 n마리 등장", "n CHAIN!" 등)가 바뀌는 바로 그때 빛이 한 바퀴의 처음 1/4 동안 그 위를 지나간다
  - **큰 MAX가 작은 슬라임을 먹을 때 커다란 잔상 원 두 개** (`51` 넷째 칸): 원본 합체 잔상은 두 원 모두 반지름 `max(r_a, r_b)`라, 질량 1짜리 쪽에도 반지름 165 원이 그려져 양옆에 갈색 "귀"처럼 튀어나온다. 원본에도 있던 규칙이지만 (L5 + L0도 같은 모양) MAX가 커지면서 눈에 띈다 — 바꿀지 사용자 결정

#### 12-G.13 슬라임 도는 빛 경로·합체 잔상 크기 (#87)
- 슬라임 모드의 도는 빛 경로를 **보드 테두리 선 위** (`board_rect`, 바깥으로 키우지 않음)로 — 빛 중심이 원본 4px 테두리 위를 돈다. 위 변에서 빛 바깥 끝이 보드 위 약 10 논리 px로, 메시지 줄 글자와 떨어진다. 턴제 경로는 그대로 (보드 + 14px)
- 빛 크기·꼬리·색·진행 (잠김 시계)은 그대로
- **합체 잔상은 각자 자기 크기로** (2026-10-17 사용자: "잔상을 각자 자기 크기로 해줘"): 원본은 두 잔상 원을 모두 `max(r_a, r_b)`로 그려, 큰 MAX가 질량 1짜리를 먹으면 작은 쪽 자리에도 반지름 165 원이 생겨 양옆에 "귀"처럼 튀어나왔다. 이제 잔상 A는 `r_a`, 잔상 B는 `r_b`에서 시작해 `× lerp(1, 0.04, 진행)`으로 줄며 중점으로 빨려 든다. 흡수·MAX CLEAR 둘 다. 시간 (0.36초)·색·알파·이동은 그대로. 그림만 바뀌고 해시·패리티는 그대로
- 검수: `51` 넷째 칸 (질량 450 + 1 흡수)에서 작은 쪽 잔상이 작게 보이고 양옆 큰 원이 없음, `50_slime_shell_play_busy` 두 비율에 위 변을 지나는 순간 (진행 0.1) 한 장 추가 — 빛과 메시지 글자가 겹치지 않음, 입구 막대와는 겹쳐 보여도 된다 (막대는 대기 중에만 보이고 빛은 잠김 중에만 보인다)
- **#87 결과 — 병합** ([PR #89](https://github.com/jeongmo-dot/gravity_orb/pull/89) `52cd77a`, 2026-10-17): 입력 표시에 테두리 사각형과 빛 경로 사각형을 따로 넘겨 슬라임만 빛 경로 = `board_rect` (턴제는 보드 + 14px 그대로), 합체 잔상 A·B가 각자 `r_a`·`r_b`에서 줄어듦. 래퍼 340/340, 패리티·해시 그대로, `-Debug`만, 전체 캡처 (Codex). Claude 검수 (`50_slime_shell_play_busy` 위 변 확대·`51` 넷째 칸 두 비율, 재실행 없음): 빛이 보드 위 테두리 위에 있어 메시지 글자와 떨어지고, 흡수 잔상은 큰 쪽 하나만 커서 양옆 "귀"가 없다

## 12-M. 모드별 실력 차이 측정 — 세 모드를 같은 잣대로 (#89)

사용자 (2026-10-18): "세 가지 모드 중에 어느게 제일 나은 것 같아? 퍼즐 게임으로서" → Claude 의견 (CLASSIC — 다만 실력 차이를 숫자로 잰 것은 SLIME뿐) → **"세 가지를 측정항목으로 진행해줘"**

**목적**: 퍼즐다움 = "잘 고를수록 결과가 좋아지는가"를 세 모드에서 같은 방법으로 잰다. 관측만 — 수치·규칙은 바꾸지 않는다
- 지금까지: CLASSIC 측정은 고정 방향 순서 (`DIRECTION_PATTERN`)로만 돌렸고 전략이 없다. BLITZ는 무작위·휴리스틱 봇이 있다. SLIME은 복제 미리보기 봇 (무작위·공간 우선·합체 우선)이 있다

**공통 전략 3개** (세 모드 모두 같은 뜻 — 미리보기 없이 지금 판만 본다)
- **R 무작위**: 봇 난수로 4방향 균등 (게임 난수와 분리)
- **S 안전**: 지금 막히지 않은 방향 중에서 무작위. 막힘 = CLASSIC은 `TurnManager.blocked_directions` (게임이 보여 주는 막힘 경고와 같은 판정), SLIME은 그 방향 입구 여유 `< 0` (빨간 막대 중에서도 실제로 막힌 것), BLITZ는 그 방향 생성 벽에 빈자리가 없음. 다 막혔으면 R처럼
- **G 욕심**: S가 고를 수 있는 방향 중에서 **그 방향으로 정렬된 반응 쌍**이 가장 많은 방향 (동률은 봇 난수). 반응 쌍 = 그 모드 규칙으로 닿으면 반응하는 두 구슬, 중심 사이가 두 반지름 합의 3배 이내, 방향과 `|cos| ≥ 0.8` (지금 `run_blitz_measurement.gd`의 `_count_reaction_pairs`와 같은 식). CLASSIC은 합체·L7 잭팟·대폭발, SLIME은 같은 색 흡수·다른 색 MAX 둘, BLITZ는 지금 휴리스틱 그대로
- (참고) **SLIME 미리보기 봇** (#79의 공간 우선·합체 우선, 복제 시뮬레이션): 미리보기가 되는 SLIME에서만 "더 잘 고르면 어디까지 가나"의 위쪽 기준으로 함께 낸다. Jolt 모드는 상태 복제가 안 돼 하지 않는다

**조건**
| 모드 | 시드 | 전략 | 상한 | 끝 |
|---|---|---|---|---|
| CLASSIC | 1~30 | R·S·G | 600턴 | 게임오버 |
| SLIME | 1~100 | R·S·G + 미리보기 2개 | 250턴 | 게임오버 |
| BLITZ | 1~30 | R·S·G, 스와이프 간격 0.35초 고정 | 10분 | 시간 0 |

- 같은 시드는 세 전략이 **같은 생성 순서**로 시작한다 (게임 난수 같음, 봇 난수만 다름) → 같은 시드끼리 비교한다
- 지금 main 기본값 그대로 (설정·규칙 바꾸지 않음). 물리 해시·사용자 저장 파일 불변

**보고** (모드마다 표 하나 + 세 모드 요약 표)
- 전략별 중앙값·평균: CLASSIC·SLIME은 버틴 턴과 점수, BLITZ는 버틴 시간과 점수. 최대 레벨 (CLASSIC L7 도달 판 수, SLIME MAX 완성 수), 대폭발·잭팟·MAX CLEAR 수
- **실력 비** = G 중앙값 ÷ R 중앙값, S ÷ R (버틴 길이·점수 각각)
- **같은 시드 승률** = G가 R보다 오래 버틴 시드의 비율 (같으면 반)
- **운 비중** = R의 변동 계수 (표준편차 ÷ 평균) — 실력 비가 작고 변동이 크면 운이 결과를 정한다
- CLASSIC: 막힌 방향으로 밀어 끝난 판 비율 (S·G는 0에 가까워야 정상 — 아니면 경고와 실제 판정이 다르다는 뜻)
- 측정 시간 (모드별)

**판정 기준 (Claude, 해석용 — 넘지 못해도 실패가 아니라 정보)**
- 퍼즐다운 모드: 실력 비 (버틴 길이) ≥ 1.5, 같은 시드 승률 ≥ 80%
- 1.2 미만이면 결과를 운이 주로 정한다

**#89 결과 — 병합** ([PR #91](https://github.com/jeongmo-dot/gravity_orb/pull/91) `eb9e031`, 2026-10-18): 측정 도구만 추가 (`tests/tools/run_mode_skill_measurement.ps1` 한 줄 재실행), 게임 코드·설정 그대로, 해시 동일, 래퍼 340/340 (Codex). Claude 해석 (Codex 표, 재실행 없음):

| 모드 | 길이 G/R | 길이 S/R | 점수 G/R | 점수 S/R | G 같은 시드 승률 | R 길이 변동 | R 점수 변동 |
|---|---|---|---|---|---|---|---|
| CLASSIC (턴 중앙 R 201.5) | 0.76 | 1.05 | 0.12 | 1.01 | 0% | 0.085 | 0.57 |
| SLIME (턴 중앙 R 73) | 0.98 | 0.92 | 0.76 | 0.67 | 54% | 0.33 | 0.39 |
| BLITZ (생존 중앙 R 60.7초) | 0.52 | 0.93 | 0.03 | 0.94 | 0% | 0.25 | 0.59 |

1. **G (욕심) 전략이 잘못 만들어졌다 — Claude 명세 탓**: "그 방향으로 정렬된 반응 쌍"은 대부분 지금 중력축으로 이미 쌓여 있는 구슬 쌍이라, G가 **지금 중력 방향을 계속 다시 고른다**. BLITZ는 같은 방향 스와이프를 무시해 G가 멈춰 버리고 (생존 0.52배, 점수 0.03배), CLASSIC은 같은 벽에 생성만 쌓인다 (길이 0.76배, 점수 0.12배). 원래 BLITZ 휴리스틱은 직전 방향을 뺐는데 공통 정의에서 그것을 빠뜨렸다. **G 결과는 실력 측정으로 쓰지 않는다**
2. **CLASSIC 판 길이는 선택보다 생성 증가가 정한다**: 무작위 봇의 턴 수 변동이 8.5%뿐 (중앙 201.5턴)이고, 막힘 경고를 지키는 S도 4.5%만 더 버틴다 (210.5턴). R은 30판 모두 막힌 방향으로 밀어 끝나고, S도 27판이 네 방향이 다 막힌 뒤 (어쩔 수 없이 고른 수) 끝난다 → 미리보기 없는 봇 기준으로 **버티는 길이는 40턴마다 1개씩 늘어나는 생성이 거의 정한다**. 점수는 변동 57%로 대폭발·콤보 운이 크다
3. **SLIME은 미리보기가 있어야 실력이 보인다**: 미리보기 없는 S·G는 무작위와 같거나 못하다 (0.92·0.98). 판을 복제해 미리 돌려 보는 봇은 공간 우선이 길이 1.28배 (93.5턴), 합체 우선이 점수 1.18배 — 실제로 "생각하면" 나아지지만 §12-M 기준 (1.5배)에는 못 미친다
4. 정리: 세 모드 모두 기준을 넘지 못했다. 다만 **CLASSIC·BLITZ는 쓸 만한 봇이 없어서 생긴 결과**다 (Jolt 상태는 복제가 안 돼 미리보기 봇이 없다). 퍼즐다움을 숫자로 비교하려면 CLASSIC에도 미리보기 봇이 필요하다 — 다음 단계는 사용자 결정 (manual_qa "결정 대기") → 2026-10-18 "A안으로 진행" → §12-M.1 (#90)

### 12-M.1 CLASSIC 미리보기 봇 + G 고쳐 다시 재기 (#90)
사용자 (2026-10-18): #89 결과 설명 후 "A안으로 진행" — CLASSIC에도 미리보기 봇을 두고, G를 고쳐 다시 잰다

**1. G 고침 (세 모드 공통)**: 후보에서 **지금 중력 방향을 뺀다** (S 후보 중 지금 방향 말고 다른 방향이 있을 때. 지금 방향만 남으면 그것). 나머지 정의 (정렬된 반응 쌍 최대, 동률 봇 난수)는 그대로. 원래 BLITZ 휴리스틱과 같은 생각이다. R·S는 그대로

**2. CLASSIC 미리보기 봇 L** — SLIME의 복제 미리보기 봇과 같은 생각을 Jolt에서
- 입력 대기 때마다 지금 판을 **따로 만든 물리 공간 4개** (방향마다 하나, 각자 `World3D`)에 복사한다: 구슬 위치·회전·속도·레벨·색·상태 (유령·입구 대기), 중력, 턴 번호, NEXT 묶음 (뽑힌 내용과 선호 위치 그대로). 네 공간이 동시에 한 턴을 돈다 (생성·중력·반응·안정 판정·1.5초 상한까지 실제 `TurnManager` 규칙 그대로)
- 복사본은 실제 판과 비트 단위로 같지 않아도 된다 (Jolt 접촉 캐시 등) — 봇의 "어림"이면 된다. 복사본은 점수·저장·연출·소리를 바꾸지 않고, 끝나면 지운다
- 평가:
  - **L-공간**: `V = 다음 턴에 막히지 않은 방향 수 × 1,000 + (1 − 점유율) × 1,000`. 그 턴이 게임오버로 끝나면 `−1,000,000`
  - **L-합체**: `V = 그 턴 점수 증가 + L-공간 V`
  - 가장 큰 `V`의 방향 (동률은 봇 난수 × 0.01). 같은 방향 스와이프도 후보 (CLASSIC은 같은 방향도 생성이 들어오는 유효한 수)
- 고른 방향으로 실제 판을 한 턴 진행하고 다시 반복

**3. 선택이 중요한 순간** (L이 있는 CLASSIC·SLIME에서, 퍼즐다움의 직접 지표)
- **치명 회피 턴 비율**: 네 후보 중 적어도 하나는 그 턴에 게임오버, 적어도 하나는 아님인 턴의 비율 — "여기서 잘못 고르면 끝"인 순간이 얼마나 자주 오나
- **선택 폭**: 턴마다 네 후보 중 가장 좋은 것과 가장 나쁜 것의 차 — 다음 턴 막히지 않은 방향 수 차의 평균, 점수 증가 차의 중앙값
- SLIME은 #79 복제 미리보기 봇에 같은 집계를 붙인다

**조건**
| 모드 | 새로 돌릴 것 | 시드 | 상한 |
|---|---|---|---|
| CLASSIC | G (고친 것), L-공간, L-합체 | 1~30 | 600턴 |
| SLIME | G (고친 것) + 미리보기 2개에 "선택이 중요한 순간" 집계 | 1~100 | 250턴 |
| BLITZ | G (고친 것) | 1~30, 0.35초 | 10분 |

- R·S는 #89 결과를 그대로 쓴다 (그 뒤 게임 코드 변경 없음 — 바뀌었으면 다시)
- 보고: #89 표에 새 줄을 더한 세 모드 요약 (실력 비 G/R·L/R, 같은 시드 승률 L vs R, 치명 회피 턴 비율, 선택 폭), 모드별 상세, 측정 시간. L의 턴당 결정 시간 (벽시계)
- 판정 기준은 §12-M 그대로 (길이 1.5배·같은 시드 승률 80%)

**#90 결과 — 병합** ([PR #92](https://github.com/jeongmo-dot/gravity_orb/pull/92) `d9d47a3`, 2026-10-18 — Codex가 PR을 만들지 않아 Claude가 만들어 병합): 측정 도구만, 게임 코드 diff 0, 해시 동일, 래퍼 340/340. CLASSIC 미리보기는 방향별 `SubViewport`·`World3D` 4개에 판·NEXT·난수·점수 상태를 복제해 실제 한 턴 (결정 1회 0.9~1.2초, CLASSIC 측정 약 5시간) (Codex). Claude 해석 (Codex 표, 재실행 없음):

| 모드 | 가장 나은 봇 | 길이 (무작위 대비) | 점수 (무작위 대비) | 같은 시드 승률 | 치명 회피 턴 |
|---|---|---|---|---|---|
| **CLASSIC** | L-합체 (미리보기, 합체 우선) | **1.34배** (269 vs 201.5턴) | **2.41배** | **100%** | 0.4% |
| CLASSIC | G (고친 욕심) | 1.21배 | 1.27배 | 96.7% | — |
| SLIME | 미리보기 공간 | 1.28배 (93.5 vs 73턴) | 0.96배 | 77.5% | 0.6% |
| SLIME | 미리보기 합체 | 1.03배 | 1.18배 | 55.5% | 0.03% |
| BLITZ | G (고친 욕심) | 0.83배 | 1.06배 | 31.7% | — |

1. **실력이 결과로 가장 잘 드러나는 모드는 CLASSIC**: 미리보기 합체 봇이 30판 모두 무작위를 이기고 (100%), 점수 2.4배·길이 1.34배. 미리보기 없는 G도 96.7% 이긴다. SLIME은 가장 나은 봇도 길이 1.28배·같은 시드 77.5%, BLITZ는 봇 전략이 거의 의미 없다 (BLITZ의 실력은 손 빠르기 쪽 — 이 측정의 범위 밖)
2. **CLASSIC에서는 공간을 지키는 수보다 합체로 공간을 만드는 수가 낫다**: L-공간 (막히지 않은 방향·빈 면적만 봄)은 무작위보다 못하다 (길이 0.80배, 대폭발 276 vs 676). 합체·대폭발이 판을 비우는 수단이라, 당장 넓어 보이는 수가 길게는 손해 — 퍼즐로서 좋은 성질 (보이는 것과 좋은 수가 다르다). 다만 1수만 보는 봇의 한계일 수도 있다
3. **"여기서 잘못 고르면 끝"인 턴은 드물다** (CLASSIC 0.4~0.9%, SLIME 0.03~0.6%): 두 모드 모두 실력은 한 수의 생사보다 **여러 턴에 걸친 합체 쌓기**로 드러난다
4. **기준 (길이 1.5배)은 어느 모드도 못 넘었다**: CLASSIC 길이는 40턴마다 1개씩 느는 생성이 위를 막는다 (가장 나은 봇도 269턴). 점수로는 CLASSIC이 2.4배로 뚜렷하다
- 결론 (Claude): **퍼즐로는 CLASSIC이 가장 낫다** — #89 전의 의견을 이번에는 숫자가 받친다. 실력이 더 길게 버티는 것으로도 드러나게 하려면 생성 증가를 늦추는 것이 후보 (지금은 바꾸지 않음 — 사용자 결정)

## 12-R. 단계별 난도 — 색 수와 등장 수를 턴에 따라 늘리기 (CLASSIC·SLIME — #91 측정)

사용자 (2026-10-18): "클래식과 슬라임 모드 둘다 처음에는 색깔 수를 줄였다가 색깔 수와 한번에 등장하는 공 수를 늘리는 건 어때?" → Claude 의견 (좋다 — 첫 판이 쉬워지고 판에 고비가 생김. 점수로 열면 잘하는 사람이 빨리 어려워져 실력 차이가 줄어든다) → 사용자 결정: **턴 수 기준**, 일정은 **후보를 측정해 고른다**

**원칙**
- 새 색·등장 수는 **턴 번호로만** 정한다 (점수·판 상태와 무관 — 누구에게나 같은 일정). SLIME은 원본의 점수 해금을 턴 해금으로 바꾼다 (원본 변경, 사용자 결정)
- 새 색이 열리는 턴의 묶음 **첫 구슬은 새 색** (처음 보는 행성·슬라임이 바로 나온다). SLIME은 원본 규칙 그대로 앞 2개를 새 색으로 + 두 묶음 동안 최대 2개
- 미리보기 (CLASSIC NEXT·THEN, SLIME NEXT)는 그 묶음이 들어갈 **턴의 일정**으로 뽑는다 (2턴 전에 본 것이 그대로 들어온다는 규칙 유지)
- 이번 항목은 **측정만** — 새 설정 필드를 더하되 기본값은 지금 동작 그대로. 고른 일정은 측정 뒤 Claude가 값으로 넣고 (기획서 갱신과 같이), 새 색 등장 안내 연출은 그때 따로

**새 설정 필드** (기본값 = 지금 동작)
- CLASSIC (`GameConfig`): `turn_start_colors` (기본 6), `turn_color_unlock_turns` (기본 빈 배열 — 색이 하나 열리는 턴 목록). 색 순서는 지금 색 번호 순 — 처음 4색 = 화성·지구·천왕성·금성, 5번째 해왕성, 6번째 수성
- 등장 수는 지금 `spawn_count_per_turn` + `spawn_count_ramp_turns` (턴 `1 + ⌊(t − 1) / ramp⌋`개)를 그대로 쓴다
- SLIME (`SlimeConfig`): `color_unlock_mode` (`score` 기본 / `turn`), `color_unlock_turns` (turn일 때 4·5·6·7번째 색이 열리는 턴), `turn_floor_steps` (턴 → 최소 등장 수 표, 기본 30 → 2, 60 → 3 = 원본). 붐빌 때 줄이는 원본 규칙 (10개 미만 3~4 / 16개 미만 2 / 그 외 1)은 그대로, 최소 등장 수만 일정대로 올린다

**후보 일정**

| CLASSIC | 시작 색 | 새 색 (턴) | 등장 수 늘림 |
|---|---|---|---|
| C0 지금 (기준) | 6 | — | 40턴마다 +1 |
| C1 | 4 | 5색 40, 6색 80 | 40턴마다 +1 |
| C2 | 4 | 5색 30, 6색 60 | 50턴마다 +1 |
| C3 | 4 | 5색 50, 6색 100 | 60턴마다 +1 |

| SLIME | 시작 색 | 새 색 (턴) | 최소 등장 수 |
|---|---|---|---|
| S0 지금 (기준, 점수 해금) | 3 | 점수 5만·15만·30만·50만 | 30턴 2 · 60턴 3 |
| S1 | 3 | 15·30·45·60 | 30턴 2 · 60턴 3 |
| S2 | 3 | 20·40·60·80 | 20턴 2 · 40턴 3 · 60턴 4 |
| S3 | 3 | 25·50·75·100 | 25턴 2 · 50턴 3 · 75턴 4 |

**측정** (#89·#90 도구 그대로)
- CLASSIC: 후보마다 시드 1~20, 전략 R·G·L-합체, 600턴 상한. C0은 #89·#90 결과 (30판)를 그대로 쓴다
- SLIME: 후보마다 시드 1~100, 전략 R·G·미리보기 공간·미리보기 합체, 250턴 상한 (MAX 성장 켜짐 — 지금 기본)
- 보고 (후보마다): 전략별 턴·점수 중앙값, **실력 비** (가장 나은 미리보기 봇 / R, 길이·점수), 같은 시드 승률, R 길이 변동, **초반 합체율** (1~30턴의 턴당 합체 수 — 첫 판이 쉬운지), 판 끝 색 수 분포 (각 새 색이 실제로 나온 판 비율), 치명 회피 턴 비율, 측정 시간
- 게임 기본값·물리 해시·사용자 저장 파일 불변 (새 필드는 측정에서만 바꾼다)

**고르는 기준 (Claude)**
1. 무작위 봇 판 길이 중앙값이 지금과 크게 다르지 않게 — CLASSIC 150~250턴, SLIME 60~95턴 (한 판 길이 유지)
2. 그 안에서 **실력 비 (길이)가 가장 큰** 후보 — 1.5배 이상이면 가장 좋다
3. 초반 합체율이 C0·S0보다 높을 것 (첫 판이 쉬워졌는지)
4. 마지막 색이 무작위 봇 판에서도 절반 이상 나올 것 (일정이 판 길이에 맞는지)

**#91 결과 — 병합** ([PR #93](https://github.com/jeongmo-dot/gravity_orb/pull/93) `ea103ff`, 2026-10-19): 새 필드 (기본값 = 지금 동작 — 해시·패리티 그대로), 해금 턴 첫 구슬 강제·미리보기 들어갈 턴 일정, 측정 도구 (`tests/tools/run_staged_difficulty_measurement.ps1`). 래퍼 343/343 (Codex). Claude 해석 (Codex 표·`artifacts/measurements/staged_difficulty_report.json`, 재실행 없음):

| CLASSIC | R 턴 중앙 | L-합체 턴 | 실력 비 길이 / 점수 | 같은 시드 | R 초반 합체/턴 | 5·6색 등장 |
|---|---|---|---|---|---|---|
| C0 지금 | 201.5 | 269 | 1.34 / 2.41 | 100% | 0.510 | — |
| C1 (40·80, 램프 40) | 194 | 277.5 | 1.43 / 3.96 | 100% | 0.590 | 100% |
| **C2 (30·60, 램프 50)** | **221** | **327** | **1.48** / 2.72 | 100% | 0.595 | 100% |
| C3 (50·100, 램프 60) | 257.5 (범위 밖) | 379.5 | 1.47 / 3.14 | 100% | 0.617 | 100% |

| SLIME | R 턴 중앙 | 최고 미리보기 | 실력 비 길이 / 점수 | 같은 시드 | R 초반 합체/턴 | 4·5·6·7색 등장 |
|---|---|---|---|---|---|---|
| S0 원본 (점수 해금) | 73 | 공간 93.5 | 1.28 / 0.96 | 77.5% | 3.11 | 96·65·2·0% |
| S1 (15턴마다) | 64 | 공간 64 | 1.00 / 0.55 | 57% | 2.85 | 100·100·85·66% |
| S2 (20턴마다, 최소 4개) | 52 (범위 밖) | 합체 60 | 1.15 / 1.46 | 57.5% | 2.97 | 100·85·26·1% |
| **S3 (25턴마다, 최소 4개)** | **65.5** | 합체 73 | **1.11 / 1.37** | 56.5% | 3.04 | 97·62·39·0% |

- **CLASSIC → C2**: 기준을 모두 만족한다 — 판 길이 범위 안 (221턴, 지금보다 약 10% 길다), 범위 안 실력 비 최고 (1.48배 — 1.5배 기준에 거의 닿음, 지금 1.34배), 초반 합체가 지금보다 17% 잦다 (첫 판이 쉬워짐), 5·6색이 모든 판에 나온다. 가장 잘 두는 봇은 327턴까지 간다 (지금 269턴) — 실력이 **오래 버티는 것으로도** 드러나기 시작했다
- **SLIME → S3**: 턴 해금 후보는 모두 원본 (S0)보다 실력 비가 낮다. 다만 S0의 높은 실력 비 (공간 1.28배)는 **점수 해금의 허점**에서 온다 — 미리보기 공간 봇은 점수를 덜 내서 (R보다 낮음) 색이 늦게 열리고 그래서 오래 버틴다. "점수를 일부러 안 내야 쉬워지는" 규칙은 사용자가 고른 턴 기준의 이유 그대로다. 턴 후보 중 S3는 판 길이가 범위 안이고 (65.5턴), 4·5번째 색이 원본과 거의 같은 때 나오며 (97·62%, 원본 96·65%), 초반 합체도 원본과 거의 같다 (−2%). 6번째 색은 39%로 원본 (2%)보다 자주 나온다. 7번째 색은 여전히 거의 안 나온다 (판이 그 전에 끝남). 실력 비는 길이 1.11·점수 1.37 — SLIME은 가볍게 즐기는 모드로 본다
- 결정 (Claude, 2026-10-19): **CLASSIC C2, SLIME S3** → §12-R.1 (#92)에서 기본값으로
- **바꿈 (사용자 2026-10-19 "slime 모드의 난이도를 조금 더 증가시키고 싶어") → SLIME S2**: 이미 잰 후보 중 S3보다 어렵다 — 무작위 판 길이 65.5 → **52턴** (약 20% 짧음, 원본 73턴), 색 20턴마다·최소 등장 수 20·40·60턴에 2·3·4개. 실력 비는 오히려 조금 높다 (길이 1.15·점수 1.46 vs S3 1.11·1.37), 5번째 색 85%·6번째 26% 판에서 나온다. §12-R 판 길이 범위 (60~95턴)는 사용자 요청으로 SLIME만 낮춘다

### 12-R.1 단계별 난도 적용 + 새 색 등장 안내 (#92, 기획서 0.14)
**값** (기본값으로)
- CLASSIC: `turn_start_colors` **4**, `turn_color_unlock_turns` **[30, 60]** (**30턴째 묶음부터 5색 (해왕성), 60턴째 묶음부터 6색 (수성)** — 측정과 같은 해석), `spawn_count_ramp_turns` 40 → **50** (1~50턴 1개, 51~100턴 2개 …)
- SLIME: `color_unlock_mode` **turn**, `color_unlock_turns` **[20, 40, 60, 80]**, `turn_floor_steps` **[(20, 2), (40, 3), (60, 4)]** (S2 — 사용자 요청으로 S3에서 바꿈). 붐빌 때 줄이는 원본 규칙·새 색 앞 2개·두 묶음 최대 2개는 그대로
- BLITZ: 바꾸지 않는다 (6색 처음부터)

**새 색 등장 안내** (CLASSIC — SLIME은 원본 메시지 "새로운 색상 해금!  n / 7"을 그대로 쓴다)
- 새 색이 열리는 턴에 입력이 풀리기 전 (그 턴 묶음이 들어오는 순간) 보드 위쪽에 호령 자리 (§12-P 호령과 같은 자리·글꼴)로 **"새 행성 — 해왕성"** / **"새 행성 — 수성"** 1.2초. 글자 옆에 그 행성 2D 그림 (L2 크기). 호령과 겹치면 호령 뒤에 이어서
- NEXT·THEN 미리보기에 그 색이 처음 보일 때 칸 테두리가 그 색으로 한 번 반짝 (0.6초) — 미리 알 수 있게
- 소리: 기존 해금·잭팟 계열 합성음 중 짧은 것 하나 (새 소리 만들지 않음)
- 시작 화면·결과·랭킹은 그대로. 랭킹은 이어서 쓴다 (점수 크기가 비슷 — C2 무작위 점수 중앙 124k, 지금 126k)

**검수**
- 테스트: 기본값에서 CLASSIC 1~29턴 4색만, 30턴 묶음 첫 구슬 해왕성, 60턴 첫 구슬 수성, 등장 수 50턴마다 +1, SLIME 20·40·60·80턴 해금·최소 등장 수 표. 안내가 해금 턴에 한 번만, 미리보기 반짝임 한 번만
- 해시: CLASSIC·SLIME 기본 동작이 바뀌므로 **새 기준 해시**를 보고 (이전 값과 다름이 맞다). BLITZ 해시는 그대로. SLIME 원본 패리티는 `color_unlock_mode = score`·원본 표로 두고 그대로 통과
- 봇 확인: C2·S2로 R 10판씩 — #91 측정과 같은 범위인지 (CLASSIC 무작위 중앙 약 221턴, SLIME 약 52턴)
- 캡처: `52_new_planet_callout` 두 비율 (CLASSIC 30턴 안내 + NEXT 반짝), 기존 `01`·`02` 등 CLASSIC 캡처는 4색으로 바뀐 것 확인

**#92 결과 — 병합** ([PR #94](https://github.com/jeongmo-dot/gravity_orb/pull/94) `3ea4f0b`, 2026-10-19): CLASSIC C2·SLIME S2 기본값, `TurnManager.planet_unlocked` 신호 (해금 턴이 **끝나고** 입력이 풀리기 직전 — 새 행성은 그 턴에 이미 들어와 있고, 안내는 "방금 들어온 그 행성"을 알려 주는 셈), 안내는 호령 대기열 뒤에 이어서, 미리보기 칸 테두리 0.6초 1회. 새 기준 해시 CLASSIC `cf617242…`·SLIME `7ebe5d76…` (BLITZ 그대로), SLIME 원본 패리티 (score 모드) 통과, 봇 확인 R 10판 CLASSIC 중앙 224.5턴·SLIME 50.5턴 (#91 221·52 근처), 래퍼 348/348, 전체 캡처 148장 (Codex). Claude 검수 (`52`·`02` 확인, 재실행 없음): 안내 글자·해왕성 그림·NEXT 보라 테두리 겹침 없음, 시작이 4색
- **#93 결과 — 병합** ([PR #95](https://github.com/jeongmo-dot/gravity_orb/pull/95) `c18e0e2`, 2026-10-19): `SPAWNING`에서 `try_spawn()`이 돌려준 구슬 중 새 색이 있으면 `planet_unlocked` (턴 끝 신호 제거), 행성마다 한 번. Claude 검수 (`52` 확인, 재실행 없음): 해왕성이 왼쪽 입구에 나타난 프레임에 안내가 떠 있다. `52`의 NEXT 보라 테두리는 캡처가 생성 직전에 미리보기 색을 바꿔 생긴 것이라 실제 플레이와 다르다 (실제로는 THEN에 처음 보일 때 한 번)
- **안내 시점 바꿈** (사용자 2026-10-19 "들어오는 순간에 뜨는게 좋지") → #93: `planet_unlocked`를 해금 턴이 끝날 때가 아니라 **그 턴 묶음이 생성되는 순간** (스와이프 → `SPAWNING`에서 `try_spawn` 직후, 새 행성 구슬이 입구에 나타나는 프레임)에 보낸다. 안내 1.2초는 그 턴 움직임과 함께 흐른다. 호령 대기열 규칙 (먼저 온 것이 끝나면 다음)·미리보기 테두리·소리는 그대로. 턴 끝 신호는 없앤다 (게임당 행성마다 한 번)

## 12-JE. 네 번째 모드 JELLY (가칭) — CLASSIC과 SLIME 사이 (기획서 0.15 — #95~#97)

사용자 (2026-10-21): "클래식과 슬라임의 중간 버전이 필요할 것 같아" → Claude 축별 정리 → 사용자 선택: **합체 규칙·FINAL MOVE·대폭발 빼기**를 부드럽게, **새 모드 (4번째)**, 그림은 **"3d 행성이 아닌 3d 젤리로"**

**한 줄**: CLASSIC의 3D 물리·턴·미리보기·단계별 난도 위에서, 같은 색이면 한 단계 작은 것도 먹으며 자라는 3D 젤리. 대폭발은 없고, 막혀도 마지막 기회가 한 번 있다.

- 이름은 가칭 `JELLY` (시작 카드·랭킹 탭·`--mode=jelly`·`GameConfig.GameMode.JELLY` = 3). 사용자가 바꾸면 따른다
- 위치: **CLASSIC보다 쉽고 너그럽고, SLIME보다 생각할 거리가 많다** — 측정으로 확인한다 (§12-JE.4)
- CLASSIC·SLIME·BLITZ의 규칙·해시는 바꾸지 않는다

### 12-JE.1 규칙 (CLASSIC 턴제 위에서 바꾸는 것만)
**흡수 합체** (같은 색)
- 구슬마다 **질량**: L1 = 1, L2 = 2, L3 = 4 … L7 = 64 (`2^(L−1)`). 생성 구슬은 그 레벨의 질량
- 같은 색 둘이 닿고 **레벨 차이가 1 이하**면 합쳐진다. 결과 질량 = 합 (상한 64), 레벨 = 질량으로 (`⌊log2 m⌋ + 1`)
  - 같은 레벨 `L + L` → 정확히 `L+1` (CLASSIC 합체와 같다). 위치는 두 중심의 중점 (CLASSIC 그대로)
  - 한 단계 차이 `L + (L−1)` → **큰 쪽이 작은 쪽을 먹는다**: 레벨 `L` 그대로, 질량 1.5배 (다음 레벨까지 절반). 같은 일을 한 번 더 하면 `L+1`. 위치는 큰 쪽 자리 (먹는 쪽이 그대로 있고 작은 쪽이 빨려 든다)
  - 레벨 차이 2 이상은 반응 없음 (부딪히기만 한다)
- **크기** (→ 2026-10-25 §12-JE.9에서 **레벨 반지름 고정**으로 바뀜): 레벨 사이를 질량으로 보간 — `r = lerp(R[L], R[L+1], (m − 2^(L−1)) / 2^(L−1))` (`R` = CLASSIC `level_radii` 25·40·60·85·100·120·140). L7은 140. 물리 크기도 같이 (기존 `Orb3D` 성장 보간 그대로)
- **L7**: 같은 색 `L7 + L7` → 잭팟 (CLASSIC `MAX_CLEAR` 그대로 — 둘 다 사라짐, 640점, 충격파). 같은 색 `L7 + L6` → L7이 먹는다 (질량 상한 64라 크기 그대로, L6만 사라진다 — 판 청소)
- **점수**: 레벨이 오르면 `score_for_level(새 레벨)` (CLASSIC 합체와 같음), 그대로면 `score_for_level(먹힌 쪽 레벨)`. 콤보 배수·위험 배수·잭팟은 CLASSIC 그대로
- **색 효과** (§7.6)·순차 연쇄 잠금 (§7.5)은 흡수에도 그대로 (세기는 결과 레벨 기준)

**대폭발 없음**: 이 모드는 `BLAST`를 만들지 않는다 — 다른 색끼리는 절대 반응하지 않는다 → **#98 측정 뒤 L5부터 대폭발** (`jelly_blast_min_level` 5 — §12-JE.5. 실력 비가 1.03 → 1.47) → **#120에서 L6부터** (§12-ONE.13)

**FINAL MOVE** (CLASSIC 게임오버 판정을 한 번 미룬다)
- CLASSIC에서 게임오버가 되는 순간 (턴 끝에 입구 대기 구슬이 남음, §11.2) → 게임오버 대신 **FINAL MOVE 대기**
- 다음 스와이프는 **새 구슬 없이** 중력만 바뀐다 (NEXT·THEN은 그대로 다음 턴으로 넘어간다). 입구에서 기다리던 구슬은 계속 기다리다 자리가 나면 들어간다
- 그 턴 끝에 대기 구슬이 모두 들어갔으면 계속, 하나라도 남았으면 게임오버
- 표시: FINAL MOVE 대기 중 보드 위쪽에 "FINAL MOVE" 띠 (노랑 테두리 깜빡임 — SLIME 띠와 같은 생김새, 이 모드 글꼴·크기로) + 메시지 "막혔어요 · 한 번의 이동으로 입구를 비우세요"

**그대로 (CLASSIC과 같음)**: 3D 물리·중력·안정 판정·1.5초 상한, 생성 위치·NEXT·THEN, **단계별 난도** (4색 시작 → 30턴 5색·60턴 6색, 공 50턴마다 +1 — 측정 뒤 조정), 입력 표시 (화살표·막힘 표시 — 이 모드에서 막힘은 FINAL MOVE로 이어진다는 경고), 히트스톱·흔들림

### 12-JE.2 3D 젤리 그림 (사용자: "3d 행성이 아닌 3d 젤리로")
- **색** (CLASSIC 색 번호에 맞춘 SLIME 팔레트): 0 분홍 `#FF7595`, 1 파랑 `#72A7FF`, 2 초록 `#59E2AB`, 3 노랑 `#FFE77A`, 4 보라 `#BC86FF`, 5 주황 `#FFAD63`. 시작 4색 = 분홍·파랑·초록·노랑, 30턴 보라, 60턴 주황. 레벨마다 `lightened(L × 0.018)` (SLIME과 같음)
- **몸통**: 구 메시에 젤리 셰이더 — SLIME 재질 식 (§12-G.6)을 3D 노멀로: `diffuse × 0.34`, 넓은 반사 (`^11 × 0.055`), 날카로운 반사점 (`^72`), 가장자리 빛 (`(1 − n·v)^2.2`), 아래쪽 산란. **빛 방향은 화면 기준 (위·왼쪽)으로 고정**해 구슬이 굴러도 반사점이 늘 같은 자리 — 젤리는 무늬가 없어 구르는 회전이 보이지 않는다. 가장자리가 살짝 비치는 반투명 느낌 (가장자리 알파 0.9 → 안쪽 1.0), 안쪽이 조금 밝은 젤
- **얼굴**: 몸통 앞에 카메라를 보는 얼굴 판 (지금 문양 메시와 같은 방식), 크기 ∝ 반지름. 세로 캡슐 눈 + 반사점, L7은 MAX 표정 (반달눈·볼·미소), 대기 중 깜빡임 — 모양·비율은 SLIME 얼굴 (§12-G.6)과 같게. 얼굴은 **중력 쪽으로 천천히 돈다** (SLIME 규칙)
- **말랑함** (메시만 — 물리 그대로): 떨어질 때 중력 방향으로 늘어남 (최대 `1 + 0.19` / `1 − 0.10`), 부딪히면 찌그러짐 (`1 + 0.18i` / `1 − 0.20i`), 대기 중 숨쉬기 ±1.8%, 합쳐질 때 부풀기 (`visual_scale` 0.88 → 1) — 수치는 SLIME과 같다. 행성에서 끈 늘어남 (§12-P.4)은 젤리에는 맞으므로 이 모드만 켠다 (무늬가 없어 방향 회전이 튀지 않음)
- **연출**: CLASSIC 합체·잭팟·색 효과 연출을 젤리 색으로. 행성 전용 (L6·L7 빛무리·홍염 등)은 MAX 젤리 **반짝임** (몸통 가장자리 흰 빛 맥동)으로 바꾼다. 흡수는 작은 쪽이 큰 쪽으로 빨려 드는 잔상 (SLIME 잔상과 같은 생각, 각자 자기 크기)
- **소리**: CLASSIC "뽁" 계열 그대로 (젤리와 맞다)
- **문양 설정** (색각): 켜면 얼굴 아래쪽에 작은 문양
- 보드·배경·HUD는 CLASSIC 그대로

**#96 1차 결과** (PR #99, 2026-10-22): J5 기본값 (`jelly_blast_min_level` 5), JELLY 전용 `JellyOrbArt` (6색·화면 고정 빛·반투명 가장자리·MAX 흰 맥동), 얼굴 판·깜빡임·문양, 말랑함 (메시 자식만 — 충돌체 그대로), 젤리 색 합체·대폭발·흡수 꼬리, 행성 코로나·홍염 제거. 다른 모드 그림·해시 그대로, JELLY 그림 켜고 끈 해시 동일, 래퍼 364/364, 창 40개 p99 3.51ms, 전체 캡처 162장 (Codex). 젤리 몸통·색·크기 단계·붐비는 판·늘어남은 좋다 (SLIME과 같은 귀여움이 3D로 산다). Claude 검수 (`53_jelly_look_*` 두 비율 확대, 재실행 없음)에서 찾은 것:
- **MAX 얼굴이 위아래로 뒤집혀 있다** (`53_jelly_look_max`·`_levels`의 L7): 반달눈이 `∪`로 아래쪽에, 미소가 `∩`로 눈 **위**에 있어 찡그린 얼굴로 읽힌다. SLIME 원본은 눈이 중심 위 (`−0.12r`)에 `∩`, 미소가 중심 아래 (`+0.12r`)에 `∪`, 볼은 `+0.11r`. 2D 그리기 좌표 (y 아래)를 3D 얼굴 판 (y 위)으로 옮기며 뒤집혔거나 중력 쪽 회전이 180° 어긋난 것으로 보인다. 보통 얼굴은 캡슐 눈이 위아래 대칭이라 티가 안 나지만 반사점 위치 (원본 왼쪽 위)도 같이 뒤집혔을 것이다
- **NEXT·THEN 미리보기가 행성 그대로**다 — JELLY 판에 젤리가 나오는데 미리보기는 화성·지구 그림
- 같은 이유로 새 색 안내도 "새 행성 — 해왕성"과 행성 그림, 미리보기 테두리는 행성 표시색으로 나올 것이다 (§12-R.1)

**#96 추가 요구 1** (같은 브랜치)
1. 얼굴 방향: 중력이 아래일 때 SLIME 원본과 같은 모양 (눈이 위·미소가 아래·볼은 미소 높이 양옆·반사점은 눈의 왼쪽 위). 다른 중력에서는 그 얼굴 전체가 중력 쪽을 아래로 돈다. **회귀 테스트**: 얼굴 텍스처 (또는 판의 화면 투영)에서 중력 아래일 때 미소 중심이 눈 중심보다 화면 아래, 중력 오른쪽이면 미소가 눈보다 화면 오른쪽 — 지금 코드로 실패해야 한다
2. NEXT·THEN 미리보기: JELLY에서는 2D 젤리 (그 색·레벨 밝기, SLIME 재질 식, 캡슐 눈 / L7은 MAX 얼굴) — `OrbVisual`의 JELLY 경로
3. 새 색 안내: JELLY에서는 **"새 젤리 — 보라"** / **"새 젤리 — 주황"** + 그 젤리 2D 그림, 미리보기 테두리는 젤리 색. 소리·시점 (생성 순간)·대기열 그대로. CLASSIC은 그대로
4. 캡처 `53_jelly_look_*` 다시 + `53_jelly_look_unlock` (30턴 새 젤리 안내 + NEXT 젤리) 두 비율. **마지막은 전체 캡처**
5. **MAX 얼굴을 시안 C로 바꾼다** (사용자 2026-10-23 "웃는 얼굴이 안 예뻐" → Claude 시안 4개 [`docs/mockups/jelly_max_faces.png`](mockups/jelly_max_faces.png) → **C. 반짝 눈 + 고양이 입**). 원본 SLIME MAX 얼굴 (가는 반달눈·작은 미소)은 큰 L7 위에서 작고 가늘어 보였다. 길이는 몸통 반지름 `r` 기준, 중력이 아래일 때:
   - 눈: 짙은 남보라 `#1B1630` 타원 (가로 반지름 `0.09r`, 세로 `0.13r`), 중심 `(±0.26r, −0.08r)`
   - 반사점 (두 눈 모두 같은 방향 — 빛이 왼쪽 위): 흰 원 반지름 `0.04r`를 눈 중심 `(−0.03r, −0.06r)`에, 흰 원 `0.02r`를 `(+0.04r, +0.06r)`에
   - 입 `ω`: 반지름 `0.06r` 아래로 볼록한 호 두 개 — `(−0.12r, 0.14r)` → `(0, 0.14r)`, `(0, 0.14r)` → `(0.12r, 0.14r)`, 두께 `0.04r`, 끝 둥글게
   - 볼: `#FF4F7F` 알파 0.45 타원 (가로 `0.12r`, 세로 `0.07r`), 중심 `(±0.46r, 0.16r)`
   - 깜빡임은 보통 얼굴처럼 (눈만 가로선, 입·볼 그대로). MAX 흰 맥동·고리·반짝임은 그대로
   - SLIME 모드의 MAX 얼굴은 원본 그대로 둔다 (이 변경은 JELLY만)

**#96 결과 — 병합** ([PR #99](https://github.com/jeongmo-dot/gravity_orb/pull/99) `7d20bd9`, 2026-10-23): 추가 요구 1의 1~5 반영 — 얼굴 방향 (화면 좌표 회귀 테스트), JELLY NEXT·THEN 2D 젤리, "새 젤리 — 보라/주황" + 젤리 그림·젤리색 테두리, MAX 얼굴 시안 C (`JellyOrbArt` 상수 한 벌을 3D·2D가 공유). 다른 모드 해시 그대로, JELLY 그림 켜고 끈 해시 동일, 래퍼 366/366, 창 40개 p99 3.09ms, 전체 캡처 164장 (Codex). Claude 검수 (`53_jelly_look_max`·`_unlock`·`_levels` 확대, 재실행 없음): 얼굴이 바로 섰고 (눈 위·`ω` 입 아래), 미리보기·안내가 젤리다
- 남은 것 → #97 첫 요구: **3D MAX 얼굴이 시안의 약 60% 크기**다. `Orb3D`가 얼굴 판을 `radius_m × 0.62`로 놓아 (보통 얼굴용 배율), 몸통 반지름 기준 상수가 0.62배로 그려진다 — 눈 간격 `±0.18r`·눈 높이 `0.07r` (명세 `±0.26r`·`0.13r`). 2D 미리보기는 명세에 가깝다. MAX (L7) 얼굴만 판 배율을 몸통 반지름 그대로 (1.0)로 하거나 상수를 판 기준으로 나눠 **3D와 2D가 같은 비율**이 되게. 보통 얼굴은 그대로

### 12-JE.3 앱 연결
- 시작 화면: 카드 4장 — 위 줄 BLITZ·CLASSIC (그대로), 아래 줄을 반으로 나눠 **JELLY (왼쪽)·SLIME (오른쪽)** (각 폭 = 위 카드와 같게, 높이 132 → 150). 아이콘 줄은 아래로 밀리면 비율별로 맞춘다. JELLY 카드: 아이콘 = L3 분홍 젤리 얼굴, 설명 "한 단계 작은 것도 먹고 자라요", BEST, 강조색 `#FF7595`
- 랭킹: JELLY 탭 (열은 CLASSIC과 같게 + FINAL MOVE 횟수), 저장 키 `jelly`, 마지막 모드 `"jelly"`
- 결과 화면: CLASSIC 결과 + "FINAL MOVE n번 버팀"

**#97 결과 — 병합** ([PR #100](https://github.com/jeongmo-dot/gravity_orb/pull/100) `d6a77a5`, 2026-10-23): 시작 화면 카드 4장 (아래 JELLY·SLIME 반씩), JELLY 카드 (L3 분홍 젤리·설명·BEST·`#FF7595`), 랭킹 탭 BLITZ·CLASSIC·JELLY·SLIME (JELLY 열: 점수·최대 콤보·FINAL MOVE·날짜), 저장 키 `jelly`·마지막 모드, 결과 "FINAL MOVE n번 버팀", 왕복 테스트, **3D MAX 얼굴을 몸통 반지름 비율로** (얼굴 판 배율 L7 젤리만 1.0). 래퍼 370/370, 전체 캡처 170장, 사용자 저장 파일 불변 (Codex). Claude 검수 (`54_jelly_shell_*`·`53_jelly_look_max`, 재실행 없음): MAX 얼굴이 시안 C 크기, 카드·랭킹·결과 겹침 없음. 남은 것 → #99:
- **결과 화면의 "최고 천체 — L7 태양"**: `GameOverPanel`이 V3 천체 사다리 이름 (운석·달·바위 행성·고리 행성·가스 거인·별·태양)을 아직 쓴다 — 행성 컬렉션 (#74) 이후 레벨은 크기일 뿐이라 CLASSIC에서도 틀리고, JELLY에서는 젤리인데 "태양"이 나온다
- **아래 줄 반쪽 카드 설명 글자가 너무 작다**: "한 단계 작은 것도 먹고 자라요"가 두 줄로 접히며 위 카드 설명보다 작다 (540 폭 캡처에서 글자 높이 약 8px — 폰에서 1mm 안팎). SLIME 카드도 같다

#### 12-JE.6 결과 화면 이름·반쪽 카드 글자 (#99)
- 결과 화면 최고 레벨 칸: CLASSIC은 **"최고 레벨 — L7"** (레벨 숫자만, 천체 이름 없음), JELLY는 **"최고 젤리 — L7 MAX"** (L7일 때만 MAX, 그 아래는 `L5`처럼). BLITZ·SLIME 결과는 그대로. 천체 이름 표는 지운다
- 아래 줄 카드 설명을 **한 줄**로 짧게 — JELLY "작은 것도 먹고 자라요", SLIME "크기 상관없이 흡수". 글자 크기는 위 카드 설명 (BLITZ "시간 버티기")과 같게. 카드 높이·배치는 그대로, 두 비율에서 잘림 없이
- 검수: 캡처 `54_jelly_shell_{start,result}`·CLASSIC 결과 캡처 두 비율, 테스트 (레벨 칸 문구 세 경우)

**#99 결과 — 병합** ([PR #101](https://github.com/jeongmo-dot/gravity_orb/pull/101) `9cc17a0`, 2026-10-23): `GameOverPanel` 천체 이름 표 (`LEVEL_NAMES_KO`) 삭제, 레벨 칸 CLASSIC "최고 레벨 / L7"·JELLY "최고 젤리 / L5" (L7만 `L7 MAX`). 반쪽 카드 설명 JELLY "작은 것도 먹고 자라요"·SLIME "크기 상관없이 흡수", 글자 18·16 → 28 (위 카드 설명과 같음), 툴팁 문구도 같게. 테스트 세 경우 (CLASSIC L4·JELLY L6·JELLY L7 MAX)와 캡처 검사 추가. 래퍼 370/370, 전체 캡처 170장, 사용자 저장 파일 불변 (Codex). Claude 검수 (`54_jelly_shell_start` 두 비율·`54_jelly_shell_result`·`04_turn_game_over`, 재실행 없음): 설명 한 줄·잘림 없음, 레벨 칸 문구 바름

#### 12-JE.7 젤리 움직임 다듬기 — 지글거림·툭툭 튐 (#101)
사용자 (2026-10-25, 0.15.0 빌드 플레이): "젤리 모드 공이 움직이는 동안 이질감이 크네.. 자연스럽지가 않고 툭 툭 튀는 느낌이야", "지글거림이 있어. 불쾌한 느낌이야" (스크린샷: 중력 오른쪽, 오른쪽 벽에 쌓인 판)

**진단 (Claude, 코드 읽기 — 실행 없음)**: §12-JE.2 말랑함은 "수치는 SLIME과 같다"였는데, 수치만 같고 **방식이 다르다**. SLIME (`SlimeSim._update_motion_visual`·`_update_visual_state`)은 모양 하나 (`deform`)가 목표를 부드럽게 따라가고 축이 중력 기준인데, JELLY (`Orb3D`)는 크기를 매 프레임 새로 계산하거나 한 번에 바꾼다.

| # | 지금 JELLY | 자리 | SLIME 원본 |
|---|---|---|---|
| 1 | **닿을 때마다 찌그러짐을 새로 시작** — 접촉 시작마다 (벽 포함) `play_jelly_impact(clamp(속력 ÷ 1100, 0.18, 1))`. 최소 0.18이라 멈춰 있는 구슬도 한 프레임에 3.6% 이상 튀고, `TRANS_BACK`이라 1을 넘었다 돌아온다. 붐비는 판에서 쉬는 구슬끼리 접촉이 끊겼다 이어질 때마다 반복 → **지글거림의 주범으로 본다** | `Board3D._on_orb_body_entered`, `Orb3D.play_jelly_impact` | 다가오는 상대 속도 ÷ 850 (0부터), 매 프레임 `−4.8/s`로 줄고, 모양이 목표를 따라감 |
| 2 | **늘어남이 속력에서 바로** — `smoothstep(700, 1100, 속력)`를 따라가기 없이 씀. 부딪히는 한 스텝에 1.19 → 1.0. 메시 회전은 속력 700 경계에서 0 과 속도 방향 사이를 순간 전환 | `Orb3D._visual_stretch_ratio`·`_update_visual_transform` | `deform`이 목표를 `delta × 11`로 따라감, 축은 중력 방향 (회전도 `delta × 8`로 따라감) |
| 3 | **찌그러짐 축이 반대** — 메시 로컬 x 줄고 y·z 늘어남. 쉬는 구슬 (회전 0)은 늘 좌우로 눌리고, 떨어져 내려앉는 구슬은 납작해지지 않고 홀쭉해진다 | `Orb3D.play_jelly_impact` | 중력 쪽으로 납작 (가로 `1 + 0.18i`, 중력 쪽 `1 − 0.20i`) |
| 4 | **숨쉬기가 켜졌다 꺼짐** — 구슬마다 속력 140 미만일 때만, 크기 전체를 키움. 경계에서 최대 1.8%씩 튐 | `Orb3D._update_visual_transform` | 판 전체가 멈춘 동안만, 가로 `1 + b`·중력 쪽 `1 − b` |
| 5 | **얼굴과 몸통 축이 어긋남** — 얼굴 판은 얼굴 회전 축에 늘어남 x·y를 곱한다. 몸통이 세로로 늘어날 때 얼굴은 가로로 | `Orb3D._update_visual_transform` | 얼굴도 같은 변형 안에서 그림 |
| 6 | **흡수한 구슬이 한 번에 커짐** — `set_jelly_mass`가 물리·그림 반지름을 즉시 바꿈. 한 단계 작은 것을 먹으면 제자리에서 약 10px 커지며 이웃을 한 스텝에 밀어냄 (툭) | `Orb3D.set_jelly_mass` | — |
| 7 | **화면 164Hz · 물리 120Hz · 보간 없음** — 그림이 `_process`에서 `_body.position`을 그대로 읽어, 164Hz 화면에서 물리 위치가 1프레임·2프레임씩 고르지 않게 보인다 (움직이는 동안 떨림). 사용자 화면 164Hz (RTX 4070 Ti SUPER, 2560 폭). **3D 모드 전체** (CLASSIC·BLITZ도) | `project.godot` `physics_ticks_per_second=120`, `Orb3D._update_visual_transform` | (원본은 화면 갱신마다 그림) |

**고칠 것** — JELLY 말랑함을 SLIME 방식으로 다시 (수치는 SLIME, 속력 기준만 JELLY 판에 맞춤)
1. **젤리 틀**: 구슬마다 틀 회전 하나 — 중력 방향 각으로 `lerp_angle(…, min(delta × 8, 1))`. 몸통 메시와 얼굴 판이 이 틀을 함께 쓴다. JELLY는 속도 방향 회전을 쓰지 않는다 (`JELLY_FACE_TURN_SPEED` 2.4 → 틀 속도 8). 얼굴이 중력 쪽으로 도는 것은 그대로 — 사용자 (2026-10-25) "지금처럼 돌기"
2. **모양 `deform` 하나** (틀 기준 가로, 중력 쪽):
   - 떨어지는 중 목표: `s = clamp(max(0, v·g) ÷ 5800, 0, 0.19)` → `(1 − 0.55s, 1 + s)` — `v·g` = 중력 방향 속력 (px/s), 1100에서 최대 (지금과 같은 자리)
   - 찌그러짐 중 목표: `(1 + 0.18i, 1 − 0.20i)` (SLIME 그대로, 1보다 앞섬)
   - 판이 멈춘 동안 (턴 입력 대기) 목표 `(1, 1)`
   - 따라가기: 매 프레임 `deform = deform.lerp(목표, min(delta × 11, 1))` — 목표로 건너뛰지 않는다
   - `play_jelly_impact`의 즉시 크기 변경·`TRANS_BACK` 트윈, 속력 `smoothstep` 늘어남은 JELLY에서 없앤다
3. **찌그러짐 세기 `i`**: 접촉 이벤트로 켜지 않는다. 물리 스텝마다 속력이 줄어든 양으로 — `i = clamp((|v_prev| − |v_now|) ÷ 1000, 0, 1)`, `i < 0.06`이면 무시, `impact = max(impact, i)`, 매 프레임 `impact −= delta × 4.8` (0 아래로 안 감). 쉬는 구슬 (속력 변화 없음)은 0. 새로 만든 구슬·순간 이동한 구슬은 `v_prev = v_now`로 시작
4. **숨쉬기**: 판이 멈춘 동안만. 가중치 `w`가 `delta × 4`로 0 과 1 사이를 따라가 켜고 끌 때 튀지 않게. 모양에 `(1 + b·w, 1 − b·w)`, `b = sin(위상) × 0.018` (크기 전체가 아니라 가로·중력 쪽 반대로)
5. **얼굴 판**: 몸통과 같은 틀·같은 `deform` (가로 → 얼굴 가로, 중력 쪽 → 얼굴 세로). 합체 부풀기 (`visual_scale` 0.88 → 1)는 지금처럼 둘 다에
6. **흡수 결과 반지름**: 먹는 쪽 반지름 (물리·그림)을 **0.10초** 동안 이전 → 새 반지름으로 키운다 (`_advance_growth`). 같은 레벨 합체 결과 (새 구슬)는 지금 그대로
7. **그림 보간 (3D 모드 전체)**: 그림 위치 = 이전 물리 위치와 지금 물리 위치 사이를 `Engine.get_physics_interpolation_fraction()`으로 보간. 생성·입구 대기 들어감/풀림·합체 결과·물리 끄기 같은 순간 이동은 보간을 처음부터. 물리는 그대로 (렌더만) — 방식 (전역 `physics_interpolation` 또는 직접 보간)은 Codex
- 그대로: 규칙·점수·대폭발·FINAL MOVE, 젤리 셰이더·색·얼굴 그림, CLASSIC·BLITZ 그림 (보간 말고), SLIME 전부. SLIME의 굴림 (`roll`)·통통 튐 (`bob`)은 넣지 않는다

**검수**
- 측정 (고치기 전·후, 헤드리스 가능): 붐비는 판 (JELLY 40개, 턴 입력 대기 3초)에서 ① 찌그러짐 시작 횟수/초 ② 프레임 사이 메시 크기 변화 최대값 ③ 숨쉬기 켜고 끌 때 한 프레임 변화. 바라는 값: ① 0 ② 0.5% 이하 ③ 0.5% 이하
- 내려앉는 순간 (중력 네 방향): 중력 쪽 < 1·가로 > 1 (납작) 테스트, 몸통과 얼굴 축이 같은지 테스트, 한 프레임에 목표로 건너뛰지 않는 테스트
- 보간: 분수 0·0.5·1에서 그림 위치, 순간 이동 뒤 첫 프레임이 이전 위치에서 끌려오지 않는 테스트. 물리 120 / 화면 164를 흉내 낸 프레임 사이 이동량 고르기 (표준편차 ÷ 평균) 전·후
- 해시: CLASSIC·BLITZ·SLIME 그대로 (보간은 렌더만), JELLY는 6번 때문에 바뀜 → 새 값 보고. JELLY 그림 켠·끈 해시 같음
- JELLY 판 길이: 무작위 R × 시드 1~20 중앙값이 #98 J5 (223.5턴)의 ±10% 안
- 캡처 두 비율: `55_jelly_motion_land` (떨어져 내려앉는 0.25초를 10장 띠로 — 늘어남 → 납작 → 돌아옴이 이어지는지), `55_jelly_motion_rest` (붐비는 판 쉬는 순간), 중력 오른쪽 판 한 장
- 창 실행 확인 (사용자 화면과 같은 고주사율이 아니면 그 사실을 적는다)

**#101 1차 결과** ([PR #103](https://github.com/jeongmo-dot/gravity_orb/pull/103), 2026-10-25 Claude 검수 — 병합 보류): 고칠 것 1~7이 명세 식 그대로 들어왔다 (틀 `delta × 8`·`deform` `delta × 11`·낙하 `÷ 5800`·속력 감소 `÷ 1000`·숨쉬기 가중치·흡수 0.10초·렌더 보간, 접촉 찌그러짐 삭제). 래퍼 375/375, CLASSIC·BLITZ·SLIME 해시 그대로, JELLY R 중앙 230.5턴 (범위 안), 숨쉬기 켜짐/꺼짐 4.73% → 0.06% (Codex). Claude 검수 (`55_jelly_motion_*` 직접, 재실행 없음)에서 세 가지와 측정 한 가지가 남았다 → **추가 요구 1**
1. **납작해질 때 얼굴이 몸통에 가려진다** — `55_jelly_motion_land_06~10`에서 눈·입이 거의 사라지고 볼만 남는다. 몸통 메시 z 배율 = `deform.x` (찌그러짐 최대 1.18)이라 몸통 앞면 (`r × 1.18`)이 얼굴 판 (`r + 0.006`)보다 앞으로 나온다. 큰 젤리는 숨쉬기 +1.8%만으로도 가릴 수 있다 (L7 `1.40 m × 0.018 = 0.025 m` > 0.006 m). 고치기 전 찌그러짐 (y·z 1.18)도 같은 이유로 닿을 때마다 얼굴을 가렸을 것 — 지글거림을 키운 원인으로 본다
   - 고치기: 얼굴 판·문양의 z를 몸통 앞면 기준으로 (반지름 × 몸통 z 배율 × 부풀기 배율 + 여유), 또는 몸통 z 배율을 1 이하로. 방식은 Codex
   - 검수: `land_06~08`에서 눈·입이 다 보임, L7 숨쉬기 최고점 캡처, 테스트 (찌그러짐 최대·숨쉬기 최고점·부풀기에서 얼굴 판 z > 몸통 앞면)
2. **새 젤리가 돌면서 나타난다** — `setup`이 틀 회전을 0 (중력 아래 각)으로 두고 `set_gravity`는 목표만 바꿔, 중력이 위·옆이면 생성·합체 결과마다 90~180°를 돌며 나타난다 (매 턴 들어오는 젤리 포함, #96부터 — 그때는 2.4로 더 느리게)
   - 고치기: 새로 생긴 젤리 (생성·합체 결과)는 첫 중력 설정 때 틀 회전을 목표 각으로 바로 맞춘다. 그 뒤 중력이 바뀔 때만 `delta × 8`로 돈다
   - 검수: 테스트 (중력 위·왼쪽·오른쪽에서 생성 직후 틀 각 = 목표 각, 합체 결과도)
3. **레벨이 오르는 흡수는 아직 한 번에 커진다** — `set_jelly_mass`의 "이전 반지름"이 새로 만든 결과 구슬의 반지름 (`radius_for_level(결과 레벨)`)이다. 먹는 쪽이 질량 1.5배 (레벨 사이 크기)일 때 `L + (L−1)` → `L+1`이면 시작이 `R[L+1]`이라 자라지 않고 한 번에 10~12px 커진다 (테스트는 레벨이 그대로인 4 → 6만 확인)
   - 고치기: `CollisionResolver`가 먹는 쪽의 지금 반지름 (`source_radii`)을 시작 반지름으로 넘긴다
   - 검수: 테스트 (질량 6 (72.5) + 2 → 8 (L4 85)이 0.10초 동안 72.5 → 85, 0.05초에 중간)
4. **측정을 실제로 쌓인 판에서 다시** — 쉬는 판 측정·캡처 (`rest`)가 격자에 띄워 둔 배치라 젤리끼리 닿지 않는다 (변경 전에도 찌그러짐 시작 0회 — 접촉이 없어서). 중력으로 떨어뜨려 쌓여 서로 닿은 40개 (턴 3번 이상 뒤)에서 ① 찌그러짐 시작/초 ② 프레임 사이 크기 변화 최대, 그리고 **움직이는 동안** (중력 바꾼 뒤 1.5초) 프레임 사이 크기·틀 회전 변화 최대 — main (변경 전)·이 PR (변경 후). `rest` 캡처도 쌓인 판으로
- 그대로: 1차의 나머지 (식·수치·보간·해시 결과)

**#101 결과 — 병합** ([PR #103](https://github.com/jeongmo-dot/gravity_orb/pull/103) `f02e8ad`, 2026-10-25): 추가 요구 1 반영 — 얼굴 판·문양 z = 몸통 앞면 (`반지름 × 몸통 z 배율` + 여유, 찌그러짐·숨쉬기·부풀기 포함), 새 젤리 (생성·합체 결과)는 첫 중력 설정 때 틀 각을 바로 맞춤, 흡수 성장은 먹는 쪽 지금 반지름에서 (`CollisionResolver` → `set_jelly_mass(…, 시작 반지름)`, 질량 6 → 8이 72.5 → 85). 래퍼 377/377, CLASSIC·BLITZ·SLIME 해시 그대로, JELLY 그림 켠·끈 해시 같음, JELLY 시드 1 새 마지막 상태 `95ecb859…` (209턴), R 중앙 230.5턴 (Codex). 실제로 떨어뜨려 쌓은 40개 (접촉쌍 68~69, 중력 5번) 측정 (Codex 표, Claude 해석):

| 측정 | main (변경 전) | 변경 후 |
|---|---|---|
| 쉬는 판 찌그러짐 시작 | 0회/초 | 0회/초 |
| 쉬는 판 프레임 사이 크기 변화 최대 | 0.027% | 0.027% |
| **움직이는 동안 프레임 사이 크기 변화 최대** (중력 바꾼 뒤 1.5초) | **26.9%** | **2.56%** |
| **움직이는 동안 프레임 사이 틀 회전 최대** | **1.72 rad (약 99°)** | **0.105 rad (약 6°)** |
| 숨쉬기 켜짐/꺼짐 한 프레임 | 4.73% | 0.07% |

- 해석: 사용자가 느낀 "툭 툭 튀는" 것은 **움직이는 동안**이었다 — 한 프레임에 크기 27%·방향 99°가 바뀌었다 (속력 경계에서 늘어남이 켜졌다 꺼지고 메시가 0 ↔ 속도 방향으로 순간 회전). Claude가 주범으로 본 "쉬는 젤리끼리 닿을 때마다 찌그러짐"은 실제 쌓인 판에서도 0회 — **추정이 빗나갔다**. 지글거림은 움직임 튐, 숨쉬기 켜짐/꺼짐, 찌그러질 때 얼굴이 가려졌다 나타남, 164Hz 화면의 보간 없음이 겹친 것으로 본다
- Claude 검수 (`55_jelly_motion_land_06~08`·`breathe_max`·`rest`·`right` 직접, 재실행 없음): 납작할 때도 눈·입이 다 보임, L7 숨쉬기 최고점 얼굴 선명, 쉬는 판은 실제로 쌓인 더미, 오른쪽 중력에서 몸통·얼굴 함께 회전

#### 12-JE.8 대폭발 가능 표시 — 터질 듯한 얼굴 (#102)
사용자 (2026-10-25): 스크린샷의 L5 노랑 젤리 둘레 어두운 고리 (지금 대폭발 가능 표시) → "완전히 바꿔. 대폭발 가능 표시가 뭐 이래" → Claude 시안 A~D ([docs/mockups/jelly_blast_marks.png](mockups/jelly_blast_marks.png)) → 사용자 선택 **C. 터질 듯한 얼굴**

- 지금: `BlastOutline`에 링 셰이더 (`JellyOrbArt._get_outline_shader`, 반지름 0.78~1.0 고리)를 깜빡임 (`blast_blink_period` 0.8)으로 — 어두운 판 위에서 반투명 고리가 탁하게 보인다. JELLY에서는 **없앤다** (CLASSIC·BLITZ 대폭발 표시는 그대로)
- 대상: JELLY에서 대폭발 가능한 젤리 (`blast_enabled_for_level` — 지금 L5 이상). L5·L6은 얼굴이 바뀌고, L7은 **MAX 얼굴 (시안 C) 그대로** 빛만 더한다. `jelly_blast_min_level`이 0이면 아무것도 안 바뀐다
- **터질 듯한 얼굴** (L5·L6, 보통 눈 대신 — 깜빡이지 않음). 좌표는 몸통 반지름 `r` 기준 (위가 음수), 얼굴 판 배율은 MAX처럼 **1.0**

| 부분 | 값 |
|---|---|
| 눈 `>` (왼쪽) | 꺾인 선 `(−0.32, −0.16)` → `(−0.16, −0.04)` → `(−0.32, 0.08)` |
| 눈 `<` (오른쪽) | 좌우 대칭 `(0.32, −0.16)` → `(0.16, −0.04)` → `(0.32, 0.08)` |
| 눈 선 | 굵기 `0.064r`, 끝·꺾임 둥글게, 색 = MAX 얼굴색 `#1B1630` |
| 입 `o` | 중심 `(0, 0.22)`, 반지름 `0.064r × 0.076r`, 색 `#3A1530` |
| 볼 | 중심 `(±0.48, 0.18)`, 반지름 `0.16r × 0.10r`, 색 `#FF4F7F`, 알파 0.6 |

- **은은한 제 색 빛** (L5·L6·L7): 몸통 뒤 (몸통에 가려 가장자리 밖으로만 보이게), 제 색 (`color_for`)을 조금 밝게, 몸통 가장자리에서 바깥 `0.25r`까지 부드럽게 옅어짐. 알파 0.22 ↔ 0.40을 **1.6초 사인**으로 천천히 (한 프레임에 튀지 않게)
- 얼굴 판의 회전·말랑함은 보통 얼굴과 같다 (§12-JE.7 틀·`deform`, 중력 쪽으로 돈다)
- 바뀌는 순간: 흡수·합체로 L5가 되거나 L5로 들어올 때 얼굴이 바뀐다 (합체 부풀기와 같은 순간이라 그대로 바꾼다). L5 미만으로 내려가는 일은 없다
- 2D로 그리는 젤리 얼굴이 있으면 (미리보기·안내 등) 같은 정의를 쓴다 — 지금은 L5 이상이 2D로 그려지는 곳이 없으면 3D만
- 그대로: 규칙·물리·해시 (그림만), CLASSIC·BLITZ·SLIME 그림, 보통 얼굴·MAX 얼굴 그림
- 검수: 캡처 `56_jelly_blast_face` 두 비율 — ① 노랑 L5 + 보라 L5 나란히 (시안 C와 비교), L6, L7 (MAX 얼굴 + 빛) ② 붐비는 판에 대폭발 가능 젤리 여럿 ③ 중력 오른쪽 판. 테스트 — L4 보통 얼굴·L5/L6 터질 듯한 얼굴·L7 MAX + 빛, JELLY 링 셰이더 꺼짐, CLASSIC 대폭발 표시 그대로, 빛 알파가 한 프레임에 0.02 넘게 바뀌지 않음. 모든 모드 해시 그대로

**#102 1차 결과** ([PR #104](https://github.com/jeongmo-dot/gravity_orb/pull/104), 2026-10-25 Claude 검수 — 병합 보류): 링 셰이더 삭제, 터질 듯한 얼굴 (명세 좌표·굵기·색, 얼굴 판 1.0, 깜빡임 없음), 빛 알파 0.22 ↔ 0.40 · 1.6초, `jelly_blast_min_level = 0`이면 없음, 모든 해시 그대로, 래퍼 379/379 (Codex). Claude 검수 (`56_jelly_blast_face` 두 비율 직접·픽셀 값, 재실행 없음)에서 남은 것 → **추가 요구 1**
1. **뒤 빛이 보이지 않는다** — 몸통 가장자리 바로 밖이 배경색 그대로다 (노랑 L5 왼쪽 밖 `(1,4,14)`~`(5,10,22)`). 빛 판을 `−(몸통 앞면 + 0.004)`에 두어, 반지름 1.0 m 이상인 L5~L7은 빛 판이 보드 배경판 (`Board3D` backing z −0.34 m, 격자 −0.31 m)보다 뒤로 가 가려진다
   - 고치기: 빛 판을 배경판·격자보다 앞, 몸통 앞면보다 뒤에 둔다 (예: z −0.30 m 근처 — 몸통 안쪽은 몸통이 가리고 밖으로만 보인다). 방식은 Codex
   - 검수: 몸통 가장자리 밖 `0.1r` 지점 밝기가 배경보다 밝음 (픽셀 값 보고, 알파 최저·최고 두 순간), 확대 캡처
2. **볼이 탁하다** — 초록 L5 볼이 `(147,133,137)` 회갈색 (시안: `#FF4F7F` 60% → 약 `(193,138,161)` 분홍). 얼굴 셰이더가 볼 색을 얼굴 어두운 색 (`max_face_color`)과 `blush × 알파`로 섞은 뒤 알파를 다시 곱해서다. MAX 얼굴 볼 (0.45)도 같은 식
   - 고치기: 눈·입과 겹치지 않는 볼 픽셀은 색 = 볼 색 그대로, 진하기는 알파로만. 터질 듯한 얼굴·MAX 얼굴 둘 다
   - 검수: 노랑·초록·파랑 L5 볼 중심 픽셀 값 보고 (볼 색 × 알파 + 몸통 색 × (1 − 알파)와 ±12 안)
3. **얼굴을 늘 똑바로** — 사용자 (2026-10-25, 중력 오른쪽 캡처 확대를 보고): 얼굴이 중력 쪽으로 90° 돌아 `><`가 `v ^`처럼 읽힌다 → **"똑바로 고정"**. §12-JE.2·§12-JE.7의 "얼굴이 중력 쪽으로 돈다 (지금처럼 돌기)"를 바꾼다
   - 모든 JELLY 얼굴 (보통·터질 듯한·MAX)과 문양은 회전 0 (화면 위가 위)
   - 말랑함은 그대로 중력 기준: 몸통 메시는 지금처럼 틀 회전 + `deform` (구라 회전은 보이지 않음). 얼굴 판은 회전 없이 몸통과 같은 화면 방향으로 늘어나고 납작해진다 — 얼굴 판 변환 = `R(θ) · S(deform) · R(−θ) · 얼굴 크기` (θ = 틀 회전). 중력 오른쪽이면 얼굴은 똑바른 채 가로로 늘어나고 세로로 납작해진다
   - 빛 판은 몸통과 같게 (틀 회전 + `deform`)
   - 검수: 테스트 (중력 네 방향에서 얼굴 판 회전 0, 중력 오른쪽 늘어남에서 얼굴 판 화면 가로 배율 = `deform` 중력 쪽 값), 캡처
4. **캡처 다시** — 지금 `56_jelly_blast_face`는 중력 오른쪽 한 장뿐이라 시안 C와 나란히 비교할 수 없다. 두 비율로 ① 중력 아래: 노랑 L5 + 보라 L5 나란히·L6·L7 (시안 C와 같은 방향) ② 중력 오른쪽 붐비는 판 ③ 1번 빛 확대 (알파 최저·최고)
- 그대로: 1차의 나머지 (얼굴 좌표·빛 알파·주기·해시)

**#102 결과 — 병합** ([PR #104](https://github.com/jeongmo-dot/gravity_orb/pull/104) `d06d898`, 2026-10-25): 추가 요구 1 반영 — 빛 판 z −0.30 m (격자 −0.31 m 앞, 몸통 안쪽은 몸통이 가림, 0..1 UV 판 + 인스턴스 `glow_alpha`), 볼은 볼 색 그대로·알파로만 (눈·입과 겹치는 곳 제외, MAX 얼굴 포함), 모든 JELLY 얼굴·문양 회전 0 + 얼굴 판 `R(θ)·S(deform)·R(−θ)`. 래퍼 380/380, 모든 모드 해시 그대로 (Codex). 픽셀 (Codex 측정): 볼 노랑 `(247,133,126)`·초록 `(192,131,142)`·파랑 `(200,112,170)` (예상과 ±1), 빛 1.1r 휘도 최저 0.173·최고 0.252 (배경 0.078). Claude 검수 (`56_jelly_blast_face_down`·`_right`·`_glow_max` 직접, 재실행 없음): 중력 아래 판이 시안 C와 같음, 중력 오른쪽에서도 얼굴 똑바로, 빛이 가장자리 밖으로 은은하게, L7 MAX 볼도 분홍

#### 12-JE.9 크기는 레벨에 고정 · 배 속에 먹은 젤리 · 뒤 빛 삭제 · 어두운 띠 (#104)
사용자 (2026-10-25, 0.15.1 플레이): "지금 젤리 모드 두 단계 이상 차이나도 합쳐지는 것 같은데", "2레벨 차이도 합쳐지는 것 같고, 3레벨 차이부터 안합쳐지는 거 같아", "합쳐지지 않은 상태에서 변화가 발생하는데 이유가 뭐지", "레벨 말고 크기가 달라질 이유가 있나"

**진단 (Claude, 코드 읽기 — 실행 없음)**: 규칙은 명세대로다 (`ReactionRules._classify_jelly`: 같은 색·레벨 차 1 이하, 레벨 = `⌊log₂ m⌋ + 1` — 2의 거듭제곱에서 반올림 오차 없음). 문제는 **크기가 질량으로 레벨 사이를 보간**한다는 것 (§12-JE.1 "크기"). 한 단계 작은 것을 먹은 젤리는 레벨은 그대로인데 크기는 다음 레벨 쪽으로 커진다.

| 실제 | 반지름 | 눈에는 |
|---|---|---|
| L3 (질량 4) | 60 | L3 |
| L3 + L2 (질량 2 → 6) | 72.5 | L3과 L4 사이 |
| L3 + L2 (질량 3 → 7) | 78.75 | 거의 L4 (85) |
| L4 + L3 (질량 6 → 14) | 96.25 | 거의 L5 (100) |

- "거의 L4"인 L3이 L2 (40)를 먹으면 눈에는 **두 단계 차이 흡수** — 어긋남은 반 단계 남짓이라 세 단계 차이로 보이는 일은 없다 (사용자 관찰과 같다)
- 작은 L1을 먹은 L2는 40 → 47.5로 커지는데 먹힌 쪽이 작아 눈에 잘 안 띈다 → "합쳐지지 않았는데 커진다"
- 퍼즐로서 문제: 크기만 보고 합쳐질지 예측할 수 없다 → 사용자 선택 **"크기는 레벨에 고정"** + 한 번 먹은 표시 시안 ([docs/mockups/jelly_full_marks.png](mockups/jelly_full_marks.png)) **C. 배 속에 먹은 젤리**

**바꿀 것** (규칙·점수·질량 계산은 그대로)
1. **크기 = 레벨 반지름** (`level_radii`) — 물리·그림 모두. 질량 (`jelly_mass`)은 규칙에만 쓴다. `jelly_radius_for_mass(m)` = `radius_for_level(jelly_level_for_mass(m))`. 흡수 성장 0.10초 (#101)는 **레벨이 오를 때만** (이전 레벨 반지름 → 새 레벨 반지름). 레벨이 그대로인 흡수는 크기가 변하지 않는다 (합체 부풀기 `visual_scale` 0.88 → 1은 그대로 — "냠"). §12-JE.1 "크기" 줄을 이것으로 바꾼다
2. **배 속에 먹은 젤리** (시안 C) — 채움 `f = (m − 2^(L−1)) ÷ 2^(L−1)` (0 이상 1 미만). `f > 0`이면 몸통 안 중력 쪽에 같은 색의 작은 젤리가 비친다
   - 위치 (젤리 틀 기준, `r` = 몸통 반지름): 중력 쪽 `0.44r`, 가로 `+0.12r`. 반지름 `0.54r × √f` (f 0.5 → 0.38r, 0.75 → 0.47r). 몸통 윤곽 밖으로는 잘라 낸다
   - 생김새: 몸통 색을 `0.35` 밝게, 알파 0.85, 위·왼쪽 작은 반사점 (흰색 알파 0.7). 얼굴 없음. 몸통 앞·얼굴 뒤 (얼굴을 가리지 않는다)
   - 말랑함은 몸통과 같이 (틀 회전 + `deform`). 얼굴처럼 똑바로 세우지 않는다 — 배 속 젤리는 늘 중력 쪽 (아래)에 있다
   - 바뀔 때: `f`가 바뀌면 (흡수) 0.15초에 걸쳐 커진다. 레벨이 오르면 새 `f`로 (0이면 0.15초에 걸쳐 사라짐). 한 프레임에 튀지 않는다
   - 모든 JELLY 레벨 (L7은 질량 상한 64라 늘 `f = 0`), 터질 듯한 얼굴 (L5·L6)에도
3. **대폭발 가능 뒤 빛 삭제** (사용자 "없애기") — JELLY에서 `BlastOutline`을 쓰지 않는다 (늘 숨김). 대폭발 가능은 터질 듯한 얼굴 `><`만으로 알린다. §12-JE.8 "은은한 제 색 빛"·#102 빛 판은 폐기. CLASSIC·BLITZ 대폭발 표시는 그대로
4. **어두운 띠 원인 찾기** — 사용자 스크린샷 (0.15.1 — 실행 중 프로세스 `build\windows\GravityOrb_v0.15.1.exe` 확인): **보통 얼굴** (대폭발 가능 아님) 젤리 둘레에 제 색을 어둡게 한 띠 (노랑은 올리브, 파랑은 남색)가 몸통 바깥 약 `1.25r`까지. "2,3번 움직이는 동안 계속 있다가 어느 순간 사라졌어", "다른 색깔들도 나와". 띠 크기·색은 #102 빛 판 (`1.25r`, 제 색 × 알파 0.22~0.40)과 같은데, 코드상 빛 판은 `_blast_armed`일 때만 보인다 — 원인 미확정
   - 재현: JELLY 시드 여럿 × 턴 여럿 (R 전략), 프레임마다 모든 젤리에 대해 보이는 자식 메시·알파 (특히 `_blast_armed`가 아닌데 `BlastOutline` 보임), 젤리 중심에서 `1.4r` 안에 0.5초 넘게 보이는 `FeedbackDirector` 연출 노드를 기록 → 원인 보고
   - 3번을 한 뒤에도 띠가 나오면 그 원인도 고친다. 검수: 같은 재현에서 띠 0회
- 그대로: 규칙 (같은 색·레벨 차 1 이하, 질량 합, L7 두 경우, 점수), 대폭발 L5부터, FINAL MOVE, 터질 듯한 얼굴, 얼굴 늘 똑바로, 말랑함 (#101)

**측정** (크기가 바뀌어 물리가 달라진다): R·G·L-합체 × 시드 1~20 × 600턴 — 판 길이 중앙·실력 비 (길이·점수)·초반 합체율, #98 J5 (실력 비 1.47, R 223.5턴 — #101 뒤 230.5)와 나란히. 실력 비가 1.3 아래로 떨어지면 그 사실과 원인 후보를 보고

**#104 결과 — 병합** ([PR #106](https://github.com/jeongmo-dot/gravity_orb/pull/106) `b314221`, 2026-10-25): `jelly_radius_for_mass(m)` = `radius_for_level(jelly_level_for_mass(m))` (물리·그림), 레벨이 그대로인 흡수는 크기 불변·레벨이 오를 때만 0.10초 성장 (L3 60 → 60 → L4 85), 배 속 젤리 (`Belly` 판 — 몸통 앞·얼굴 뒤, 채움 `f`·0.15초 전환·틀 회전 + `deform`), JELLY `BlastOutline` 늘 숨김 (CLASSIC·BLITZ 그대로). 래퍼 381/381, CLASSIC·BLITZ·SLIME 해시 그대로 (Codex). 측정 (Codex 표, Claude 해석):

| JELLY | R 턴 | L 턴 | 실력 비 길이 / 점수 | 같은 시드 (길이) | R 초반 합체/턴 |
|---|---|---|---|---|---|
| #98 J5 (크기 보간) | 223.5 | 328 | 1.47 / 4.15 | — | 0.725 |
| **#104 (크기 레벨 고정)** | **256.5** | **371** | **1.45 / 2.80** | 95% | **0.738** |

- 해석: 판이 조금 길어졌고 (R +15%), 실력 비 (길이)는 그대로 1.45 — CLASSIC C2 (1.48)와 같은 자리. 점수 비가 4.15 → 2.80으로 준 것은 잘 두는 봇의 점수 우위가 줄었다는 뜻 (크기가 레벨에 맞아 큰 젤리끼리의 공간 싸움이 덜하다). 초반 합체 0.738 (CLASSIC 0.595보다 24% 잦음). 바라는 자리 세 항목 (판 150~300·실력 비 1.3 이상·초반 CLASSIC보다 잦음) 모두 안
- **어두운 띠**: 재현하지 못했다 — 크기·색이 맞는 후보는 #102 빛 판 (`1.25r`)뿐인데 코드상 대폭발 가능일 때만 보이고, 계측에서 보통 얼굴에 켜지는 경로를 찾지 못했다. 빛 판을 JELLY에서 늘 숨긴 뒤 R·G·L 60판 계측 (빛 판 보임 0)·흡수 캡처 (0.5초 넘게 남는 연출 0)에서 0회. 다만 60판 측정은 그림 `_process`를 끈 채라 연출 노드는 캡처 장면에서만 확인했다 — **0.15.2에서 사용자 플레이로 다시 본다**
- Claude 검수 (`57_jelly_full_down`·`_right`·`_eat_00~02` 직접, 재실행 없음): `f` 0·0.5·0.75 순서로 배 속 젤리가 커짐, 흡수 60 → 60 (배 속 생김) → 85 (배 속 비움), 중력 오른쪽에서 배 속 젤리가 오른쪽, `><` 얼굴이 배 속 젤리 앞. 배 속 젤리가 시안보다 옅다 (몸통과 같은 계열 색) — 플레이에서 안 보이면 밝기를 올린다

#### 12-JE.10 젤리 둘레 반투명 고리 — 다시 (#109)
사용자 (2026-10-25, Godot 편집기에서 main 실행 — JELLY 단일 앱): "합쳐진 이후로 이 다음 커질 상태가 미리 나오는 것 같은데" + 스크린샷 (중력 아래, 바닥의 젤리 4개)

- **Claude 픽셀 분석**: 초록 젤리 둘레 `(21~24, 46~54, 39~45)`, 파랑 젤리 둘레 `(30, 41, 61~63)` — 각자 **제 색 × 약 0.22**, 몸통 가장자리부터 **약 1.2r**까지, 바깥은 배경 `(1, 1, 9)`. 고리는 초록·큰 파랑 (둘 다 배 속 젤리가 있음 — 방금 흡수)과 맨 왼쪽 작은 파랑 L1 (배 속 없음)에 있고, 노랑에는 없다. 앞선 보고: "2,3번 움직이는 동안 계속 있다가 어느 순간 사라졌어", "다른 색깔들도 나와"
- **원인이 아닌 것**: #102 빛 판 (`BlastOutline`) — #104부터 JELLY에서 늘 숨김·투명도 1인데 그 뒤에도 나온다. 다음 크기를 미리 보여 주는 기능은 명세에 없다. 환경 빛번짐 (bloom)은 꺼져 있다 (`Main3D.tscn` Environment에 glow 없음)
- **#104 재현이 실패한 이유**: 60판 측정은 그림 `_process`를 끈 채였고, 연출 노드 검사는 캡처 장면에서만 했다
- **찾는 법**: 그림을 켠 실제 창 (편집기 또는 Debug 빌드, 기본 창 크기)에서 실제 턴 진행 (봇 입력 가능), 흡수·합체 뒤 3턴을 프레임마다 본다. 고리 영역 (젤리 중심에서 `1.0r~1.3r`) 픽셀이 배경보다 제 색 쪽으로 밝으면 고리. 고리가 보이는 프레임에서 후보를 하나씩 숨겨 사라지는 것을 찾는다 — Orb3D 자식 메시 각각 (Mesh·Adornment·BlastOutline·Belly·Face·Symbol), `FeedbackDirector` 연출 노드 종류별 (glow·ring·particles·flash·light·arc), `ColorEffectVisual`, 스와이프 자국, `Board3D` 장식. 그 노드가 왜 그 크기·투명도로 몇 턴 남는지 보고
- **고치기**: 원인을 없앤다 (명세에 없는 반투명 원판이면 지운다). 고친 뒤 같은 재현에서 고리 0회 (흡수·합체 뒤 3턴 × 20번 이상, 픽셀 검사)

**#109 결과 — 병합** ([PR #109](https://github.com/jeongmo-dot/gravity_orb/pull/109) `f440d10`, 2026-10-25): 원인은 **색 효과 고리 `ColorEffectVisual/ModeRing`** — 합체·흡수마다 결과 젤리 색으로, 결과 반지름에서 색 효과 반지름까지 0.3~0.4초 동안 커지며 (PULL은 줄며) 알파 `1 − 진행`으로 옅어진다. 반응 직후 `1.0r~1.3r`에 걸려 "다음 크기 예고"처럼 보였다. 노랑 (LIFT)은 원래 고리를 숨기는 분기라 노랑에만 없던 것과 맞다. 연출 수명은 정상 (끝나면 반납) — "2~3턴 남았다"는 연쇄 흡수·합체마다 새 고리가 생긴 것으로 본다. 실제 창 (그림 켬)에서 80ms 시점 후보 숨김: 흡수 잔상만 숨기면 남고 `ModeRing`을 숨기면 사라짐. 고침: JELLY에서 `ModeRing`만 끈다 (색 효과 별가루·보드 흔들림·당김 펀치·물리 효과는 그대로, 다른 모드 경로는 그대로). 합체·흡수 20번 + 뒤 실제 턴 60번에서 고리 영역 픽셀 차이 수정 전 8,120 (540×960)·7,975 (540×1170) → 수정 후 0. 래퍼 283/283, JELLY 해시 그대로 (Codex). Claude 검수 (`jelly_halo_post/540x960/case_01_before`·`_after` 직접, 재실행 없음): 고치기 전 분홍 젤리 둘레 고리, 고친 뒤 별가루만
- 반성 (Claude): #102·#104에서 크기·색이 맞는 빛 판을 원인으로 짚었으나 틀렸다. 그림을 끈 측정으로는 화면에만 있는 고리를 잡을 수 없었다 — 화면 문제는 그림을 켠 실제 창에서 후보를 하나씩 숨겨 찾는다

### 12-JE.4 측정 (#95)
- 도구: #89~#91 그대로 — 전략 R·G (고친 것)·L-합체 (미리보기 — 평가에 FINAL MOVE 대기 `−500,000`, 게임오버 `−1,000,000`), 시드 1~20, 600턴 상한
- 비교: CLASSIC (C2, #91)·SLIME (S2, #91) 결과와 나란히
- 보고: 턴·점수 중앙값, 실력 비 (L/R 길이·점수), 같은 시드 승률, 초반 합체율 (1~30턴), FINAL MOVE 발생·성공률, 흡수 (한 단계 차이) 비율, L7 도달·잭팟, 치명 회피 턴
- **바라는 자리**: 초반 합체율 CLASSIC보다 높게, 실력 비 (길이) SLIME (1.15)보다 높게 (1.3 이상이면 좋다), 무작위 판 길이 150~300턴. 벗어나면 단계별 난도 값 (`spawn_count_ramp_turns`, 해금 턴)을 이 모드만 따로 조정하는 후보를 같이 보고

**#95 결과 — 병합** ([PR #97](https://github.com/jeongmo-dot/gravity_orb/pull/97) `f981d5c`, 2026-10-21): `GameMode.JELLY`·`--mode=jelly`, 규칙 질량 `jelly_mass` (물리 질량과 분리), 흡수·L7 두 경우·점수 두 경우·대폭발 없음·FINAL MOVE (띠·안내). 다른 모드 해시 그대로, 래퍼 357/357 (Codex). 그림은 아직 CLASSIC 행성 (#96 전). Claude 해석 (Codex 표, 재실행 없음):

| 모드 (각 무작위 R → 미리보기 L-합체) | R 턴 | L 턴 | 실력 비 길이 / 점수 | 같은 시드 (길이) | R 초반 합체/턴 | R 점수 중앙 |
|---|---|---|---|---|---|---|
| CLASSIC C2 | 221 | 327 | **1.48** / 2.72 | 100% | 0.595 | 124,263 |
| **JELLY** | **154** | 158.5 | **1.03** / 1.17 | 90% | **0.725** | **9,074** |
| SLIME S2 | 52 | 60 | 1.15 / 1.46 | 57.5% | 2.97 | 103,232 |

- 맞은 것: **초반 합체가 CLASSIC보다 22% 잦다** (배우기 쉬움), 판 길이 154턴은 바라는 범위 안 (150~300)
- 빗나간 것: **실력 비 1.03 — 네 모드 중 가장 낮다** (SLIME 1.15보다도 낮음). FINAL MOVE는 거의 모든 판의 끝에 오지만 (R 21번) 살아나는 일이 드물다 (R 5%, L 13%). L7은 60판 모두 0번, 점수는 CLASSIC의 7% (대폭발·연쇄 배수가 없어서)
- **원인 (Claude)**: ① CLASSIC에서 실력이 드러나는 길은 **대폭발**이었다 — 미리보기 봇이 무작위를 이기는 차이 (점수 2.7배·길이 1.48배)는 대부분 대폭발로 판을 치우는 데서 왔다. JELLY는 대폭발을 빼서 판을 비우는 수단이 합체뿐이고, 끝은 생성 증가가 정한다 ② **규칙이 느슨할수록 무작위도 잘 합쳐진다** — 합체의 54%가 한 단계 차이 흡수다. 아무렇게나 밀어도 합쳐지니 잘 두는 것과 차이가 줄어든다 (SLIME이 낮은 것과 같은 이유)
- 다음 단계는 사용자 결정 — #96 (그림)·#97 (앱 연결)은 규칙이 정해질 때까지 **보류** → 2026-10-22 "대폭발 되살려 측정" → §12-JE.5 (#98)

### 12-JE.5 대폭발 되살리기 후보 측정 (#98)
사용자 (2026-10-22): #95 결과 설명 후 "대폭발 되살려 측정"

**후보** (다른 규칙은 #95 그대로 — 흡수·FINAL MOVE·L7)
| 후보 | 대폭발 |
|---|---|
| J0 지금 (#95 결과 재사용) | 없음 |
| J4 | **L4부터** — CLASSIC과 같음: 다른 색·같은 레벨 (표시 레벨) 둘 다 L4 이상이면 둘 다 사라지며 밀어내기. 범위 L4 0.3 · L5 0.55 · L6·L7 판 전체 (`blast_push_radius_by_level`), 점수 `(두 레벨 점수 합) × 5` |
| J5 | **L5부터** — 같은 식, L4끼리는 반응 없음 |

- 판정 순서: ① 같은 색·레벨 차 ≤ 1 → 흡수 (L7+L7 잭팟 포함) ② 다른 색·같은 레벨·둘 다 기준 이상 → 대폭발 ③ 그 외 반응 없음
- "같은 레벨"은 표시 레벨 (질량이 레벨 사이여도 레벨로 비교)
- 대폭발 가능 구슬의 깜빡임 표시는 CLASSIC 그대로 (기준 레벨부터)
- 새 필드: `jelly_blast_min_level` (기본 **0 = 대폭발 없음**, 지금 동작) — 측정에서만 4·5로. 고른 값은 Claude가 넣는다

**측정**: J4·J5 × 전략 R·G·L-합체 × 시드 1~20 × 600턴 (J0은 #95 재사용). 보고는 #95 표에 대폭발 수·L7 도달·점수 더해 CLASSIC C2·SLIME S2와 나란히

**고르는 기준 (Claude)**
1. 실력 비 (길이) **1.3 이상** — SLIME (1.15)보다 확실히 크게. CLASSIC (1.48)보다 조금 낮아도 된다 (중간 자리)
2. 초반 합체율 CLASSIC (0.595)보다 높게 유지
3. 무작위 판 길이 150~300턴
4. 둘 다 맞으면 대폭발이 덜 잦은 쪽 (J5) — 규칙이 더 단순하게 느껴지는 쪽

**#98 결과 — 병합** ([PR #98](https://github.com/jeongmo-dot/gravity_orb/pull/98) `07e973b`, 2026-10-22): `jelly_blast_min_level` (기본 0), JELLY 판정 순서 (흡수 → 대폭발 → 없음), 깜빡임은 기준 레벨부터·질량 흡수로 레벨이 닿으면 바로. 다른 모드 해시 그대로, 래퍼 358/358 (Codex). Claude 검수 (diff·`53_jelly_blast_j5`, 재실행 없음):

| JELLY 후보 | R 턴 | L 턴 | 실력 비 길이 / 점수 | 같은 시드 | R 초반 합체 | 대폭발 (R 20판) |
|---|---|---|---|---|---|---|
| J0 없음 | 154 | 158.5 | 1.03 / 1.17 | 90% | 0.725 | 0 |
| J4 L4부터 | 358 (범위 밖) | 579 | 1.62 / 3.96 | 95% | 0.732 | 1,320 |
| **J5 L5부터** | **223.5** | **328** | **1.47 / 4.15** | **95%** | **0.725** | **188** |
| (CLASSIC C2) | 221 | 327 | 1.48 / 2.72 | 100% | 0.595 | — |

- **결정 (Claude, 2026-10-22): J5** — 네 기준 모두 맞음 (실력 비 1.47 ≥ 1.3, 초반 합체 CLASSIC보다 22% 잦음, 판 길이 범위 안, J4보다 대폭발이 7분의 1). J4는 판이 너무 길고 점수가 폭주한다
- 자리: J5는 깊이·판 길이가 **CLASSIC과 거의 같고** (실력 비 1.47 vs 1.48), 초반이 쉽고 FINAL MOVE로 너그럽다 — "중간 깊이"라기보다 **"더 친절한 CLASSIC"**. SLIME (1.15)보다는 확실히 깊다
- 적용: `jelly_blast_min_level` 기본값 **5** — 테스트가 기본 0을 확인하므로 #96 첫 요구로 함께 바꾼다 (JELLY 새 기준 해시). #96·#97 보류 풀기

## 12-ONE. JELLY 단일 앱 — 다른 모드는 레거시 (기획서 0.16 — #105·#106)

사용자 (2026-10-25): "일단 이 버전을 킵 하고, 젤리 모드 외에는 모두 레거시로 보관해줘. 지금 이후 부터는 젤리 모드 하나만 잡고 개선하자" → 선택: **태그로 보관, main은 JELLY만** · 시작 화면은 **큰 시작 버튼 하나**

### 12-ONE.1 보관 (레거시)
- **네 모드 마지막 버전** = #105 빌드 0.15.2 (BLITZ·CLASSIC·JELLY·SLIME, JELLY는 #104까지). #105 병합 커밋 `4271f88`에 주석 태그 **`legacy-four-modes`** (2026-10-25, 원격에 푸시함). 실행 파일 `build/windows/GravityOrb_v0.15.2.exe`와 이전 버전 파일은 지우지 않는다
- 레거시 모드: **CLASSIC (턴제 행성)·BLITZ (시간 버티기)·SLIME (그래비티 슬라임)**. 이 문서의 해당 절 (§12-B BLITZ, §12-G SLIME, §12-V·§12-W 행성 그림, §12-M·§12-R의 CLASSIC·SLIME 부분, §10.5.1 0.15.2까지 기록)은 지우지 않고 **레거시 기록**으로 남긴다 — 다시 쓸 때는 태그에서 꺼낸다
- 사용자 저장 파일의 다른 모드 기록·키는 그대로 둔다 (앱이 읽지 않을 뿐)

### 12-ONE.2 main = JELLY만 (#106)
- **BLITZ·SLIME은 main에서 지운다**: 코드·씬·HUD·설정 필드·설정 파일 (`config/slime_config.tres`)·테스트·캡처 장면·측정 도구 (`tests/tools/run_slime_parity.ps1` 등)
- **CLASSIC은 고를 수 없게**: 시작 카드·랭킹 탭·실행 인자 없음. 다만 JELLY는 CLASSIC 턴제 위에 지은 모드라 CLASSIC 규칙·턴·물리·반응·생성 코드는 이번에 남긴다 (CLASSIC 전용 분기 — 행성 그림·행성 연출·CLASSIC 합체 규칙 — 정리는 다음 항목). 공통 경로를 지키는 CLASSIC 회귀 테스트도 그때까지 둔다
- `GameConfig.GameMode` 값은 그대로 (TURN 0·BLITZ 1·SLIME 2·**JELLY 3**) — 저장 파일 호환. 쓰지 않는 값은 레거시 주석
- 앱은 늘 JELLY로 시작한다. `--mode`는 없거나 `jelly`만
- **시작 화면**: 로고 (GRAVITY ORB·부제·행성 그림) 그대로 + **큰 JELLY 시작 버튼 하나** (너비 = 지금 위 두 카드 + 사이 간격, 높이 200, L3 분홍 젤리 얼굴 아이콘·"JELLY"·"작은 것도 먹고 자라요"·BEST, 강조색 `#FF7595`) + 아이콘 줄 (랭킹·소리·설정). 누르면 바로 JELLY. 모드 카드 4장은 없다
- **랭킹**: JELLY 하나 (탭 없음, 열은 지금 JELLY 탭 그대로)
- **결과 화면**: 버튼 "모드 선택" → **"처음 화면"** (시작 화면으로)
- 그대로: JELLY 규칙·물리·그림·수치 전부, 소리·설정·랭킹 저장 방식
- 버전: 기획서 0.16 → 이 뒤 빌드는 **0.16.0**부터

**#106 결과 — 병합** ([PR #108](https://github.com/jeongmo-dot/gravity_orb/pull/108) `9157b6c`, 2026-10-25): BLITZ·SLIME 런타임·씬·HUD·설정 필드 (`blitz_*`·`SlimeConfig`)·전용 테스트·측정 도구 76개 파일 삭제 (−20,055줄), `GameMode` 값 그대로·레거시 주석, 앱은 늘 JELLY (`--mode`는 없거나 `jelly`), 시작 화면 큰 JELLY 버튼 하나 (UI 기준 936×200)·아이콘 줄, 랭킹 JELLY 하나, 결과 "처음 화면", 다른 모드 저장 키 보존, `docs/.gdignore`, 프로젝트 버전 **0.16.0**. 래퍼 282/282 (일반 273·장기 5·성능 4), JELLY 그림 켠·끈 해시 `5c96a80c…` 그대로, 내보낸 묶음에 BLITZ·SLIME 문자열 0, 사용자 저장 파일 불변 (Codex). Claude 검수 (`01_jelly_start` 두 비율·`02_jelly_ranking`·`03_jelly_result` 직접, 재실행 없음): 레거시 카드·탭 없음, 잘림 없음. 런타임 삭제 함수는 BLITZ·SLIME 전용 (피버·타이머·시간 보너스·슬라임 소리·BLITZ 생성)이고 새 젤리 안내 연결은 남아 있음
- 남은 것 → #108: **JELLY를 지키던 테스트·캡처까지 함께 지워졌다** — `tests/test_callouts.gd`를 통째로 지워 BLITZ가 아닌 테스트 (`test_jelly_preview_and_unlock_use_jelly_art_and_names`, 턴제 호령 한 연쇄에 한 번, 효과음 음소거·호령 음높이, 호령 끄기 + 해시 보존, 호령 프레임 비용 — 성능 5 → 4)도 사라졌고, 캡처가 105장 → 12장으로 줄며 JELLY 장면 (설정, 기록 없는 시작 화면, 중력 전환·위험·막힘, 입력 표시 준비·계산·거절, 호령·점수 팝업, `53_jelly_look_*`, `55_jelly_motion_*`)도 빠졌다

### 12-ONE.4 쓰지 않는 것 (사용자 결정 — 다시 만들지 않는다)
- **고리 모양 연출·그림 전부** — 사용자 (2026-10-25): `ModeRing` 설명을 듣고 "완전히 삭제하고 다시 사용하지 마", "그 합체가 그만큼 밀어낸다는 것도 말이 안되는 변명이야", "다 지워", "고리를 그리는 거 다 지워". 도넛 (torus)·원 테두리·타원 선 모양으로 그리는 것은 합체·흡수·대폭발·잭팟·MAX·시작 화면 어디에도 두지 않는다 (#110에서 코드째 삭제). 명세에 없는 연출은 넣지 않는다
- **그림자** — 사용자 (2026-10-26): "그런데 나는 그런 그림자를 그리라고 한 적이 없어". 그림자는 2026-10-03 #20 (Jolt 3D 정식 통합)에서 `Main3D.tscn` `KeyLight` `shadow_enabled = true`·`Orb3D.tscn` `Mesh` `cast_shadow = 1`로 들어왔다 (사용자 요청 아님). 빛의 그림자는 쓰지 않는다 (#111에서 끈다)
- **공 바깥의 그림자·외곽선·띠** — 사용자 (2026-10-26): "늘어나더라도 공이 늘어나야지. 저렇게 그림자가 생기거나 다른 외곽선이 생기는 것은 전혀 예뻐보이지 않아". 늘어나고 찌그러지는 것은 **공 자체** (몸통·얼굴·배 속 젤리가 함께)만 — 공을 따라 생기는 어두운 띠·그림자·외곽선은 어떤 이유로도 두지 않는다. #164 (2026-11-28)가 시안 A를 따라 젤리 밑 그림자를 다시 넣었다 (Claude 명세 잘못) → 사용자 "바닥이 없는데 바닥 그림자가 생기는 중" → #165에서 지운다. **시안에 있어도 넣지 않는다**
- **배경 유성** — 사용자 (2026-10-26) "없애기" (#112)
- 남기는 것 (고리가 아님): 젤리 몸통 셰이더의 가장자리 광택, 별가루·섬광·흔들림·멈칫, 보드 테두리를 도는 입력 표시 빛, 보드 격자. **별가루는 같은 간격 원으로 퍼지지 않게 무작위로** (사용자 2026-10-25 "무작위로 흩어지게")
- **#109 설명이 맞지 않는 점** (사용자 2026-10-25: "그 변명이 말이 돼? 이미 그 만큼 다 공간을 잡아먹고 있고 몇턴씩 남아있는데?"): `ModeRing`은 0.3~0.4초짜리라 "몇 턴씩 남는" 고리와 "그만큼 공간을 차지하는" 고리를 설명하지 못한다. Claude 픽셀 확인 (사용자 스크린샷): 맨 왼쪽 작은 파랑과 초록이 몸통이 아니라 **고리끼리 맞닿아** 몸통 사이에 고리 두께만큼 (약 9px) 빈틈 — 고리가 실제 물리 크기를 드러낸 것일 수 있다. 고리 그림만 지우면 보이지 않는 빈틈이 남는다 → #110에서 **물리 반지름과 그린 반지름**을 프레임마다 재고, 고리가 몇 턴 남았던 이유를 레거시 main으로 재현해 밝힌다

**#110 1차 결과** ([PR #110](https://github.com/jeongmo-dot/gravity_orb/pull/110), 2026-10-25 Claude 검수 — 병합 보류): 고리 삭제는 명세대로 — `TorusMesh`·`_create_ring`·`ModeRing`·`Adornment`·`BlastOutline` 0건, 빛 셰이더 `shell`·`rim`·행성 고리·2D 대폭발 원·`CosmicRing2D`·시작 화면 궤도 선 삭제, 남은 `draw_arc` 10건은 MAX 입·행성 표면 선 (닫힌 원 아님). 래퍼 282/282, 해시 그대로 (Codex). Claude 캡처 검수 (`01_jelly_start`·`13~17_jelly_*_effect`, 재실행 없음): 시작 화면 궤도 선 없음, 합체·대폭발·잭팟·MAX 순간 고리 없음.
- **삭제 전 측정 (9번, `9157b6c`) — 사용자 관찰과 맞는다**:
  - "몇 턴씩 남아": 고리 한 개의 수명은 합체 약 294ms (46프레임)·흡수 약 240ms (35프레임)이지만, 매 턴 새 반응이 고리를 다시 만들어 5턴 각각 12·121·93·36·75프레임 보였고, 턴이 끝나 입력을 기다리는 순간에도 5턴 중 3턴 보였다. 5턴 뒤 씬 트리에 고리 노드 5·Torus 메시 21 (풀 포함)
  - "공간을 잡아먹고": **실제였다** — `Orb3D._mesh.scale`에 JELLY `deform`·합체 부풀기 (0.88 → 1)를 곱하는데 충돌 반지름 (`SphereShape3D.radius`)은 그대로라, 1,007프레임 중 899프레임에서 그린 반지름 ≠ 물리 반지름 (최대 14.1px), 맞닿은 7,127표본 중 209프레임 빈틈 (최대 7.8px). 몸통이 물리보다 작게 그려진 만큼 빈 공간
- **Codex가 고친 방식이 문제**: JELLY 몸통 메시 배율을 늘 1로 두어 (`_mesh.scale = Vector3.ONE`) 몸통의 늘어남·찌그러짐·숨쉬기·합체 부풀기를 모두 없앴다 (얼굴·배 속 젤리만 변형 — 동그란 몸통 안에서 얼굴만 늘어난다). 명세에 없는 디자인 변경이다 → 사용자 선택 (2026-10-25): **"말랑함 유지, 작아지지만 않게"**
- **흡수 장면 `14_jelly_absorption_effect`에 점 12개가 같은 간격 원으로 퍼지는 "점선 고리"** (색 효과 별가루 `ModeStardust`) → 사용자 선택: **"무작위로 흩어지게"**
- **추가 요구 1**:
  1. **몸통은 물리 크기보다 작아지지 않는다** — 몸통 그림 배율을 축마다 `max(1, 변형값)`으로: 떨어질 때 중력 쪽 늘어남 (`1 + s`)은 그대로, 가로 줄어듦 (`1 − 0.55s`)은 1로; 찌그러짐의 가로 넓어짐 (`1 + 0.18i`)은 그대로, 중력 쪽 줄어듦 (`1 − 0.20i`)은 1로; 숨쉬기도 `max(1, 1 ± b)`. 몸통 앞뒤 (z) 배율도 1 아래로 가지 않는다
  2. **합체 부풀기는 커지는 쪽으로만** — 지금 0.88 → 1 (작아졌다 돌아옴) 대신 **1.0 → 1.06 (0.08초, 바깥으로 부드럽게) → 1.0 (0.10초)**
  3. 얼굴·배 속 젤리는 몸통과 같은 (위 1·2번을 적용한) 배율을 쓴다 — 얼굴은 똑바로 선 채 (§12-JE.8 추가 요구 1의 `R·S·R⁻¹` 그대로), 얼굴 판 z는 몸통 앞면 기준
  4. 9번 측정을 다시 — 빈틈 프레임 0·최대 0px (그린 반지름 ≥ 물리 반지름이 모든 축에서), 대신 **겹침** (맞닿은 두 젤리의 그린 반지름 합 − 중심 거리)의 최대·지속 시간을 보고 (부딪히는 순간 잠깐 서로 눌려 겹치는 것은 의도)
  5. **색 효과 별가루를 무작위로** — 점마다 방향은 0~360° 무작위, 거리 배율 0.6~1.0·속도 배율 0.7~1.0 무작위로 해서 어느 프레임에도 같은 간격 원으로 보이지 않게. 난수는 효과마다 따로 씨앗을 둔 지역 난수 (전역 난수 금지·물리 해시 그대로·캡처가 매번 같게)
  6. 캡처 다시: 착지 띠 (`land`) — 늘어남·찌그러짐이 다시 보이는지, 흡수·합체 순간 (점선 원 없음·부풀기), 붐비는 쉬는 판 (빈틈 없음), 두 비율
- 그대로: 1차의 고리 삭제 전부

**#110 결과 — 병합** ([PR #110](https://github.com/jeongmo-dot/gravity_orb/pull/110) `3e80e1d`, 2026-10-26): 추가 요구 1 반영 — JELLY 몸통 배율 `max(1, 변형)` (축마다·숨쉬기·z 포함), 합체 부풀기 1.0 → 1.06 (0.08초) → 1.0 (0.10초), 얼굴·배 속 젤리가 몸통과 같은 배율 (얼굴은 똑바로), 색 효과 별가루는 효과마다 씨앗을 둔 지역 난수로 방향 0~360°·거리 0.6~1.0·속도 0.7~1.0. main에서 `TorusMesh`·`_create_ring`·`ModeRing`·`BlastOutline`·`Adornment` 0건. 래퍼 284/284, 해시 그대로 (Codex). 실제 창 재측정 (두 비율): 물리보다 작게 그린 프레임 0·빈틈 0, 고리 0. **겹침 최대 40.8px·한 쌍 최장 약 1.27초** — Claude 계산: 떨어질 때 중력 쪽 늘어남 (최대 19%, `JELLY_STRETCH_MAX`)으로 같은 줄에서 함께 떨어지는 두 젤리가 겹친다 (L5 둘 × 19% ≈ 38px + 부풀기 6%). 이 늘어남은 #101부터 있던 것 (이번에 생긴 것은 충돌 순간 가로 넓어짐 쪽 겹침뿐). Claude가 사용자에게 말한 "0.2초 살짝"은 틀렸다 — 떨어지는 동안 보인다. Claude 검수 (`18_jelly_landing_strip`·`19_jelly_crowded_rest`·`14_jelly_absorption_effect` 직접, 재실행 없음): 세로 늘어남·가로 넓어짐 돌아옴, 쉬는 판 빈틈 없음, 별가루 원 모양 아님. 겹침이 거슬리면 `JELLY_STRETCH_MAX`를 줄이는 것이 다음 후보 (사용자 플레이 뒤)

### 12-ONE.5 인박스 전체 점검 (2026-10-25)
사용자: "제대로 확인해.. 지금 많이 문제가 쌓여있어", "기존 인박스 코덱스와 클로드 주고 받은 내용들 전체적으로 확인하고 미확인 미검수, 폐기할 내용 정리해" → "둘 다 진행해". 두 인박스 (지시 110건·회신 130건)를 번호로 맞추고 회신의 "남은 것"·지시의 보류 표시를 모두 훑었다.

- **미확인** (결과·결정 대기): 인박스 #110 (먼저)·#107·#108, 사용자 결정 (효과음·시작 화면 그림·CLASSIC에서 따라온 연출), 사용자 체감 체크리스트
- **미검수** (닫았지만 근거가 모자랐던 것):
  - #109 원인 설명 (0.3~0.4초 고리)이 "몇 턴 남음·공간 차지"와 맞지 않는다 → #110 9번
  - #104 어두운 띠를 그림을 끈 측정으로 "재현 0"이라 닫았다, #102 빛 판 검수도 같은 관찰을 넘겼다 → #109·#110
  - JELLY 해시 `5c96a80c…`가 #101~#109 내내 같다 (#104 크기 변경에도) — 흡수·대폭발·FINAL MOVE를 지나지 않는 장면 → #108 4번
  - #106에서 테스트 381 → 282·캡처 105 → 12 (JELLY 것까지) — #109는 줄어든 테스트로 검증됨 → #108 1·2번
  - #101 164Hz 보간은 실제 주사율로 잰 적 없음 → 사용자 체감
  - 빌드 #88·#94·#100·#103·#105 시작 화면 카드 실제 클릭 자동화 실패 (0.15.1만 사용자 플레이로 확인)
  - #104 배 속 젤리가 시안보다 옅음 → 사용자 체감
  - #95·#98 캡처 끝 `ObjectDB instances leaked` 경고 4건, 처리 안 됨 → #108 5번
  - Claude가 캡처에서 보고도 짚지 않은 것: `57_jelly_full_eat_02` "NICE!"가 젤리 얼굴을 덮음, `57_jelly_full_right` 보드 왼쪽 흰 줄 → #108 6·7번
  - 실기기 (폰) 성능·터치 검수는 한 번도 없음 → 수동 확인 목록
  - 인박스 "완료 30건 넘으면 보관" 규칙을 지키지 않음 (110건) → 보관함
- **폐기**: CLASSIC·BLITZ·SLIME의 미결 질문·측정·수동 확인 (#29~#32, #54~#62, #79~#91 등, 체크리스트 약 170건), 초기 "수동 확인 보류" (#6~#29), 뒤집힌 명세 (뒤 빛 §12-JE.8, "얼굴이 중력 쪽으로 돈다", 크기 보간 §12-JE.1, "CLASSIC 연출을 젤리 색으로"의 고리, #109 "ModeRing만 숨김"), 낡은 JELLY 체크 항목 ("은은한 빛"·"반쪽 카드 설명"·"164Hz에서 CLASSIC·BLITZ도"·"합체 고리가 겹쳐 보이지 않는가")
- **정리 결과**: 인박스 #1~#100 → [archive/claude_to_codex_001-100.md](archive/claude_to_codex_001-100.md), 수동 확인 목록 정리 전 전체 → [archive/manual_qa_legacy_2026-10-25.md](archive/manual_qa_legacy_2026-10-25.md) (새 목록은 JELLY만), 회신 파일 #100 이하 보관은 Codex (#108 8번)

### 12-ONE.6 가장자리 젤리의 어두운 테두리 — 렌더링 (#111)
사용자 (2026-10-26, 편집기에서 main 실행 — #110 뒤): 스크린샷 (오른쪽 아래 구석 초록 젤리 둘레 어두운 고리), "시작부터 만들어저 있어", "공을 좌우로 보내면 좌우 끝에서 고리가 보이고, 가운데서는 안보이는게 그림자 처럼 느껴져"

- **연출이 아니다**: #110에서 고리 연출·그림 코드를 모두 지웠는데도 나온다. 합체 없이 시작부터 있고, 자리에 따라 (좌우 끝·구석) 생기고 가운데에서는 없다 — 카메라 시점·그리는 순서에 따라 생기는 렌더링 문제로 본다
- **Claude 픽셀 분석** (사용자 스크린샷): 초록 젤리 둘레 `(23~26, 51~56, 43~47)` — 제 색 × 약 0.22, 띠 두께 4~6px, 몸통 반지름의 약 1.2~1.3배까지. 같은 화면 오른쪽 벽 가운데쪽의 분홍·노랑에는 없다. Codex 캡처 `55_jelly_motion_rest` (실제로 쌓인 판)에서도 왼쪽 끝 젤리들은 바깥쪽 (왼쪽·아래)에 어두운 테두리, 가운데 젤리에는 없다. 앞선 사진들 (#104·#109 때)의 고리 젤리도 모두 구석·끝에 있었다 — **#102~#110에서 쫓던 "고리"의 상당 부분이 이것이었을 수 있다**
- **Claude 후보** (확정 아님 — 하나씩 꺼 보고 정한다):
  1. 반투명 그리기 순서 — 보드 유리판 (`Board3D` `Backing`, z −0.34, `blend_mix`)·중력장 (`GravityField`, z −0.31)과 젤리 몸통 (가장자리 알파 0.9, `depth_prepass_alpha`)이 같은 반투명 단계에서 카메라 거리순으로 그려진다. 화면 끝 젤리는 카메라에서 더 멀어 판보다 먼저 그려지고, 깊이를 쓰지 않은 몸통 가장자리를 판이 덮어 어둡게 할 수 있다
  2. 원근 시차 — 몸통 뒤쪽에 있는 무엇 (몸통 크기의 어두운 판·그림자 등)이 화면 끝에서만 바깥으로 비껴 보인다 (가운데에서는 몸통에 가려진다)
  3. 그림자 — `KeyLight` `shadow_enabled = true`, 젤리 `Mesh` `cast_shadow = 1` (#20부터, 사용자 요청 아님 → 원인이든 아니든 #111에서 끈다)
  4. 벽 안쪽 빛 띠 (`InnerGlow`, 벽 기준 z +0.17)·바깥 빛 (`OuterGlow`)
  5. 얼굴·배 속 판 (몸통 앞 평면)의 원근 어긋남
- **움직이는 동안 원 → 타원** — 사용자 (2026-10-26): "위아래, 좌우로 움직이는 동안 공의 형태도 원에서 타원으로 변하는 게 있어. 그것도 같이 검사해". 의도된 것: 말랑함 (§12-JE.7·#110 — 떨어질 때 중력 쪽 최대 `1 + 0.19`, 부딪히면 가로 최대 `1 + 0.18`, 숨쉬기 ±1.8%, 합체 부풀기 1.06). 의도하지 않았을 수 있는 것: 화면 끝 원근 왜곡, 중력이 바뀔 때 틀이 `delta × 8`로 도는 동안 늘어남 축이 비스듬해지는 것, 몸통·얼굴·배 속 판의 배율·회전 어긋남. 어느 것이 얼마인지 #111에서 잰다 — 의도된 말랑함이면 숫자와 함께 사용자에게 (줄일지·끌지), 의도하지 않은 것이면 고친다

**#111 1차 결과** ([PR #112](https://github.com/jeongmo-dot/gravity_orb/pull/112), 2026-10-26 Claude 검수 — 병합 보류): 측정은 사용자 관찰과 맞는다 — 고치기 전 어두운 띠는 끝·구석에서만 (540×960 아래·좌하·우하 45px, 540×1170 67px), 가운데 0. 원인 둘이 겹침: ① 보드 유리판·중력장이 거리순 반투명 그리기에서 끝 쪽 젤리 가장자리를 덮음 (몸통 색 띠) ② 몸통이 보드에 드리운 그림자가 원근으로 끝에서 삐져나옴 (사용자 "그림자 처럼"). 직교 카메라에서 둘 다 사라짐 (원근 탓 확인, 진단만). 움직임: 의도한 늘어남 최대 1.189·평균 1.099, 원근 왜곡 0.0002%, **중력이 바뀔 때 틀이 `delta × 8`로 도는 동안 늘어남 축이 최대 84~90° 기울어 있었다 (버그)**, 얼굴·배 판 원근 어긋남 최대 3.2px. 고침: 그림자 끔 (`shadow_enabled = false`, `cast_shadow = 0` — 소스 0건), 몸통 재질 `render_priority = 10`, 중력이 바뀌면 틀을 즉시 맞춤, 얼굴·배·문양 판을 카메라 쪽 광선 위에 둠. 고친 뒤 아홉 자리 어두운 띠 0, 기울어짐 0.000005°, 판 어긋남 0.00006px. 가장자리 밝힘 (`rim`)은 켠·끈 확대에서 바깥 띠를 만들지 않음 (Claude 확인 — 차이는 테두리가 살짝 밝아지는 정도). 래퍼 286/286, 해시 그대로 (Codex).
- **회귀 (Claude 캡처 검수)**: `08_jelly_full_down`에서 **배 속 젤리가 보이지 않고** (L3 채움 0·0.5·0.75가 모두 같아 보임), `06_jelly_blast_down`·`08`의 터질 듯한 얼굴·MAX 얼굴에서 **볼 (분홍)이 사라졌다**. 몸통 재질만 `render_priority = 10`이라, 반투명 단계에서 얼굴·배 판 (우선순위 0)이 먼저 그려진 뒤 몸통이 그 위를 덮는다 — 깊이를 쓰는 진한 눈·입만 남고 반투명한 볼 (알파 0.45~0.6)·배 속 젤리 (0.85)·눈 가장자리는 덮인다. Codex 회신의 "직접 확인"이 이것을 놓쳤다
- **부작용**: 틀을 즉시 맞추면서 배 속 젤리도 새 중력 쪽으로 한 번에 옮겨 간다 (예전에는 `delta × 8`로 부드럽게 돌았다)
- **추가 요구 1**:
  1. 얼굴·배 속·문양 재질을 몸통보다 나중에 그린다 (`render_priority`를 몸통 10보다 높게 — 예: 배 속 11·얼굴 12·문양 13). 볼·배 속 젤리·눈 가장자리가 #102·#104 때처럼 보이는지 픽셀로 확인 (볼 중심 — 노랑 L5 `(247,133,126)`·초록 `(192,131,142)`·파랑 `(200,112,170)` ±12, 배 속 젤리 채움 0.5·0.75에서 보임)
  2. 연출 (별가루·빛 구름·MAX 반짝임 등)이 몸통 앞에 있어야 할 때 몸통에 덮이지 않는지 확인 — 덮이면 그 재질도 몸통보다 나중에 (고치기 전과 같은 보임새)
  3. 배 속 젤리 위치는 예전처럼 중력 쪽으로 부드럽게 (`delta × 8`) 돈다 — 몸통 늘어남 축만 즉시 맞춘다
  4. 1차 측정 (아홉 자리 띠 0·기울어짐·판 어긋남)을 다시 해 그대로인지, 캡처 두 비율 전체 (볼·배 속·연출이 보이는 장면 확대 포함)
- 그대로: 1차의 그림자 끔·몸통 그리기 순서·틀 즉시 맞춤 (늘어남 축)·판 광선 배치

**#111 결과 — 병합** ([PR #112](https://github.com/jeongmo-dot/gravity_orb/pull/112) `9e546c6`, 2026-10-26): 추가 요구 1 반영 — 반투명 그리기 순서를 몸통 10 → 배 속 11 → 얼굴 12 → 문양 13 → 앞쪽 별가루·MAX 반짝임 14 (깊이 검사 끔)로 고정, 몸 뒤 빛 구름은 그대로. 배 속 젤리 위치만 `_jelly_belly_rotation`으로 `delta × 8` 부드럽게 (늘어남 축은 즉시). 볼 중심 노랑 L5 `(246,132,125)`·초록 `(192,131,142)`·파랑 `(200,112,171)` (예전 값 ±1), 배 속 젤리 보임 `(144,233,197)` vs 숨김 `(91,210,162)`. 아홉 자리 어두운 띠 0·늘어남 기울어짐 0 그대로, main에서 그림자 설정 0건. 래퍼 286/286, 해시 그대로 (Codex). Claude 검수 (`08_jelly_full_down`·`06_jelly_blast_down`·`25_jelly_max_effect_zoom`·`04_jelly_gameplay` 직접, 재실행 없음): 배 속 젤리 (채움 0.5·0.75)·볼 (터질 듯한·MAX)·MAX 반짝임 보임, 끝 쪽 젤리 띠 없음

**#108 1차 결과** ([PR #113](https://github.com/jeongmo-dot/gravity_orb/pull/113), 2026-10-26 Claude 검수 — 병합 보류): 9가지 중 8가지는 명세대로 —
- 호령 테스트 5개 되살림 (`test_jelly_turn_callout_stages_fire_once_per_chain`·`test_jelly_preview_and_unlock_use_jelly_art_and_names`·`test_callout_sound_uses_sfx_mute_and_stage_pitch`·`test_callout_toggle_hides_callout_and_preserves_jelly_state_hash`·`test_callout_frame_cost_report`, 성능 4 → 5), 래퍼 293/293
- **JELLY 기준 해시 새로**: 시드 `1085050` 한 판이 흡수 (레벨 그대로·오름)·L5 대폭발·L7이 L6 먹기·MAX CLEAR·FINAL MOVE 성공·실패를 모두 지남, 그림 켠·끈 같음 `2891601066178f822af63ef863edf9f40f82933979680ea5196ebe0033fa62a8` (이전 `5c96a80c…`를 대신하는 JELLY 물리 기준)
- `ObjectDB instances leaked` — 테스트 끝 직전 효과음 재생이 남긴 `AudioStreamPlaybackWAV` (테스트 코드 쪽) → 고쳐서 0건
- 호령·점수 팝업이 붐비는 판에서 젤리 얼굴을 덮음: 최대 100%, 1초 중 0.908초 (두 비율) — 보고만, 결정은 사용자
- 보드 왼쪽 흰 줄 = `SpaceBackdrop.gd` 배경 셰이더의 유성 (30초마다 0.6초)
- Codex 회신 #100 이하 → `docs/archive/codex_to_claude_001-100.md` (Claude 확인: 원문 5,207줄 중 빠진 줄 0)
- 사라진 빌드 파일: 지운 명령은 기록에서 찾지 못함. `build/windows-debug/`에는 0.11.1·0.13.0·0.13.1·0.14.0이 남아 있어 `build/windows/`만 겨냥한 정리로 본다. 빌드 스크립트가 다른 버전 파일의 경로·크기를 전후로 검사해 빠지거나 바뀌면 실패하게 하고 테스트 (`test_windows_build_preserves_other_version_artifacts`) 추가
- 캡처 31장 되살림 (두 비율 56장씩) — 옛 이름 대응표는 회신에
- **남은 것 → 추가 요구 1 (Claude 캡처 검수)**: 움직임 캡처가 이름과 내용이 다르다 — `44~53_jelly_motion_land_01~10`이 10장 모두 같은 동그란 젤리 (떨어짐 → 착지 → 돌아옴이 없다. 턴 입력 대기 상태라 말랑함 목표가 1로 잡힌 것으로 보임), `55_jelly_motion_rest`·`56_jelly_motion_right`는 공중에 띄운 격자 판 (실제로 쌓인 더미·오른쪽으로 쏠리는 움직임이 아님). 회신의 "착지/호흡/쌓임/오른쪽 중력 직접 확인"은 맞지 않는다
  1. 착지 띠: 젤리를 높이 두고 실제 중력으로 떨어뜨려 (턴 진행 중 — 쉼 상태 아님) 떨어지는 동안·착지 순간·돌아오는 동안을 10장. 각 장의 몸통 가로·세로 배율을 회신에 적어 장마다 달라짐을 보인다
  2. 쌓인 판: 실제로 떨어뜨려 바닥·벽·구석까지 맞닿아 쌓인 더미 (#101 추가 요구 1 때와 같은 방식)
  3. 오른쪽 중력: 쌓인 더미에서 중력을 오른쪽으로 바꾼 뒤 움직이는 도중
  4. 캡처 검사가 "장마다 다름"·"실제 접촉 쌍 수"를 확인해 같은 일이 다시 없게 한다

**#108 결과 — 병합** ([PR #113](https://github.com/jeongmo-dot/gravity_orb/pull/113) `a7625d4`, 2026-10-27): 추가 요구 1 반영 — `44~53` 착지 띠는 실제 L7 하나가 `y = −330`에서 떨어져 5번 장에서 바닥에 닿고 7~9번 반동·10번 정지 (PNG·물리 상태·몸체 비율 모두 10장이 서로 다름 — 캡처 검사가 확인), `55` 쌓인 판은 L1 40개가 실제로 쌓인 더미 (젤리끼리 접촉 54쌍·바닥 17·벽 4·구석 2 — 0이면 캡처 실패), `56` 오른쪽 중력은 같은 더미에서 0.22초 뒤 (움직이는 젤리 39/40). 캡처 중에는 반응 처리를 멈춰 더미가 합쳐 사라지지 않게 하고 끝나면 되돌림. 런타임 코드·설정 그대로. 래퍼 293/293 (성능 5/5), JELLY 기준 해시 `2891601…` (Codex). Claude 검수 (착지 띠 10장·`55`·`56` 직접, 재실행 없음): 떨어지며 세로로 늘어남 → 닿음 → 가로 눌림·반동 → 정지가 이어지고, 쌓인 판 구석 젤리에도 어두운 띠 없음 (#111 확인)

### 12-ONE.7 호령·점수 팝업 자리 · 배경 유성 삭제 (#112)
사용자 (2026-10-26): #108 측정 (붐비는 판에서 호령·팝업이 젤리 얼굴을 최대 100%·1초 중 0.908초 덮음)과 `35_callout_incredible` 캡처를 보고 → **"보드 밖 위쪽으로 옮기기"**, 배경에 30초마다 지나가는 흰 유성 (`SpaceBackdrop.gd` 셰이더 `meteor`, V2 우주 배경에서 들어옴) → **"없애기"**

- **호령** (NICE!·GREAT!·AMAZING!·INCREDIBLE!·UNSTOPPABLE! 등): 보드 위에 뜨지 않고 **보드 밖 위쪽** — 콤보 표시 (`x1 / COMBO n`) 아래와 보드 위쪽 가장자리 사이 빈 공간의 가운데. 보드·HUD·콤보 표시와 겹치지 않게 그 공간 높이에 맞춰 글자 크기를 줄인다 (두 비율에서). 단계별 생김새 (색·금색 반짝임)·소리·나오는 조건은 그대로
- **점수 팝업** (`+1,280`·큰 금색 `+48,600` 등): 젤리 얼굴 위가 아니라 **합쳐진 젤리 옆에 작게 잠깐** — 글자 크기 지금의 70%, 자리는 젤리 중심에서 오른쪽 (`r + 12px`)을 먼저, 보드 밖으로 나가거나 다른 젤리 얼굴을 더 덮으면 왼쪽·위·아래 중 얼굴을 가장 적게 덮는 쪽. 보이는 시간·떠오름·사라짐은 그대로
- **배경 유성 삭제**: `SpaceBackdrop.gd`의 유성 (`meteor`) 코드째 삭제. 별·성운 등 나머지 배경은 그대로
- 검수: #108의 겹침 측정을 다시 — 호령이 젤리 얼굴·보드와 겹치는 비율 0, 점수 팝업이 젤리 얼굴을 덮는 비율·시간 (붐비는 판), 캡처 두 비율 (호령 단계별·점수 팝업 작은 것·큰 것·붐비는 판), 소스에 `meteor` 0

**#112 결과 — 병합** ([PR #114](https://github.com/jeongmo-dot/gravity_orb/pull/114) `c93b468`, 2026-10-27): 호령 다섯 단계 (NICE!~UNSTOPPABLE!)는 콤보 표시 아래·보드 위 빈 공간 가운데, 올라가는 길 전체가 콤보·보드와 겹치지 않게 글자 크기 제한 — 얼굴·보드 겹침 0 (두 비율). 점수 팝업은 글자 70%, 실제 글자 사각형 (1.1배 튀어나옴·60px 상승 포함) 기준으로 오른쪽 `r + 12px` 먼저, 아니면 보드 안에서 얼굴을 가장 적게 덮는 쪽. 배경 유성 코드째 삭제 (`meteor` 0건). 래퍼 294/294, JELLY 기준 해시 그대로 (Codex). Claude 검수 (`57_callout_nice`·`34`·`58`·`35`·`59_callout_unstoppable`·`36`·`37`·`60_popup_crowded` 두 비율, 재실행 없음): 호령은 보드 밖 위쪽 (540×960에서는 보드 위 입력 화살표 바로 위, 겹치지 않음), 팝업은 젤리 옆. **남은 것**: 붐비는 판 (5×5)에서는 옆도 다른 젤리라 팝업이 얼굴을 최대 100%·1초 중 0.892초 덮는다 → 사용자 (2026-10-27) **"지금처럼 두기"**

### 12-ONE.8 JELLY 물리 — 단단한 구슬에서 젤리로 (#115)
사용자 (2026-10-29): 편집기에서 플레이한 뒤 **"물리 엔진이 좀 이상해"**. 증상은 "튕김·미끄러짐"과 "속도·무게감", 상황은 "중력 바꿔 떨어질 때". 방향은 빠르기 **"너무 느려요"**, 레벨 차 **"차이 줄이기"**, 착지 **"살짝만 통"**, 퍼짐 **"구르지 않고 착 붙기"**

**진단** (Claude, 코드 읽기 — 실행 없음): JELLY의 물리값은 모두 CLASSIC (M1, 2026-09-28, 단단한 행성 공)의 것을 그대로 쓴다. JELLY에 맞게 바꾼 물리값은 없다.
- **튕김**: `orb_bounce` 0.15·`wall_bounce` 0.10. Godot은 두 물체의 튕김을 더한다 (`PhysicsMaterial.absorbent` 설명). 그래서 실제 튕김은 젤리끼리 0.30, 젤리-벽 0.25. 튀어 오르는 높이는 튕김² × 떨어진 높이라서, 판 끝에서 끝까지 떨어진 L1은 약 57px 튄다. 자기 지름 50px보다 높다
- **미끄러짐**: 구체가 평면 안에서 마음대로 구른다 (`axis_lock_angular_z` 없음). 마찰은 0.3, `rolling_resistance`는 0이다. 그림은 중력 방향만 따라 돌고 (`Orb3D.gd` `_update_visual_transform()`의 `_mesh.rotation = _jelly_frame_rotation`) 몸이 구르는 것은 보이지 않는다. 그래서 굴러가는 구슬이 얼음 위를 미끄러지는 것처럼 보이고, 쌓인 더미는 굴러서 옆으로 퍼진다
- **빠르기**: L1은 1800 px/s²이고 레벨마다 +25%씩 세다 (L7은 4500). 판을 가로지르는 데 L1은 약 1.0초, L7은 약 0.55초 걸린다 (감쇠 무시)

| 필드 | 지금 | **새 값** | 효과 (감쇠 무시 계산) |
|---|---|---|---|
| `gravity_strength` | 1800 | **3600** | L1이 판을 가로지르는 시간 1.0 → 0.71초, 닿는 속도 약 1800 → 2560 px/s |
| `gravity_level_scale` | 0.25 | **0.05** | L7 = L1 × 1.30 = 4680 px/s² (지금 4500과 비슷 — 0.54초). L1과 L7의 걸리는 시간 차 1.83배 → 1.32배 |
| `orb_bounce` | 0.15 | **0.06** | 젤리끼리 0.30 → 0.12 |
| `wall_bounce` | 0.10 | **0.06** | 젤리-벽 0.25 → 0.12. 판 끝까지 떨어진 L1이 튀는 높이 57 → 13px, L7 42 → 10px. 두 번째 튐은 1px 아래 (한 번만 통) |
| `orb_friction` | 0.3 | **0.6** | |
| `wall_friction` | 0.3 | **0.6** | 젤리와 벽 값을 같게 둬서, 두 마찰을 섞는 규칙 (작은 쪽이든 곱의 제곱근이든)과 상관없이 실제 마찰은 0.6 |
| 회전 | 평면 안에서 구름 | **잠금** (`axis_lock_angular_z = true`, 새 설정 필드 없음) | 구르지 않고 미끄럼 마찰로만 멈춘다. 바닥에서 500 px/s로 밀린 L1은 약 0.23초·58px 안에 멈춘다 (마찰 × 중력 = 2160 px/s²). 지금은 구르느라 속도가 거의 줄지 않는다 |

- 3600은 #58 (2026-10-10)에서 써 본 값이다. 그때 L7 5760 (3600 × 1.6)까지 관통 측정을 통과했다. 이번 L7 4680은 그 안이다
- `GameConfig.gd` 기본값도 같은 값으로 맞춘다
- 그대로 두는 것: `orb_linear_damp` 0.1, 젤리 말랑함 (`JELLY_*` 상수 — 늘어남·눌림·흡수 크기), 규칙·점수, `stable_*`·`max_settle_time`, 색 효과 세기
- 위험: 젤리가 착 붙으면 더미가 덜 퍼져서 같은 색이 덜 만날 수 있다 (판이 더 빨리 찰 수 있다). 측정으로 확인하고, 결과를 보고 Claude가 값을 다시 정한다

**측정** (바꾸기 전 → 후, 같은 시드):
1. 레벨별 (L1·L4·L7) 판을 가로지르는 시간과 닿는 속도
2. 튕김: 판 끝까지 떨어진 L1·L7이 첫 번째·두 번째로 튀어 오른 높이 (px)와 실제 튕김 비율 (되튄 속도 ÷ 닿은 속도). 목표 0.12 ± 0.03. 벗어나도 값은 바꾸지 말고 보고한다 (Godot이 튕김을 섞는 규칙 확인용)
3. 미끄러짐: 쌓인 판 (L1 40개 — #108 `55`와 같은 방식)이 멈춘 뒤 더미의 너비·높이, 오른쪽 중력으로 바꾼 뒤 멈출 때까지 걸린 시간
4. 턴: 자동 플레이 (§12-M #89 방식, 시드 20개 이상)로 평균 턴 시간 (스와이프 → 입력 재개), 1.5초 강제 안정 비율, 턴당 합체 수, 게임 오버까지의 턴 수·점수
5. 관통: 고밀도 판의 최대 관통 (px, 10px 이하 유지), 판 밖 이탈 0
6. 색 효과 (밀기·흔들기·끌기·띄우기): 회전 잠금·마찰을 바꾼 뒤에도 보이는지 — 젤리가 움직인 거리 전/후
7. 캡처 두 비율: 착지 띠 `44~53`, 쌓인 판 `55`, 오른쪽 중력 `56`
8. JELLY 기준 해시는 물리가 바뀌므로 새로 만든다. 시드는 지금처럼 흡수 (레벨 그대로·오름)·L5 대폭발·L7이 L6 먹기·MAX CLEAR·FINAL MOVE 성공·실패를 모두 지나야 하고, 그림을 켜든 끄든 같아야 한다. `1085050`이 이제 다 지나지 않으면 새 시드를 찾는다

**#115 결과 — 병합** ([PR #115](https://github.com/jeongmo-dot/gravity_orb/pull/115) `cf3630f`, 2026-10-30): 값 6개와 젤리 몸 회전 잠금 (`Orb3D.gd` `setup()`의 `axis_lock_angular_z = _is_jelly_visual`)만 바꿨다. 측정은 변경 전 `origin/main`과 같은 조건으로 했다 (Codex):
- 판 가로지르기 / 닿는 속도: L1 1.042초·1669 px/s → **0.733초·2405 px/s**, L4 0.733 → 0.633초, L7 0.567 → 0.558초 (계산값 0.71·0.54초와 맞음)
- 튕김: 실제 비율 0.2496 → **0.120** (목표 0.12 ± 0.03 안 — "Godot은 튕김을 더한다"는 진단과 맞음). 첫 튐 L1 45.7 → 10.5 px, L7 36.0 → 9.7 px, 두 번째 튐 0
- 쌓인 판 (L1 40개): 멈춘 더미 너비 × 높이 960 × 188 → **437 × 256 px**, 오른쪽 중력으로 바꾼 뒤 멈출 때까지 4.03 → 1.23초
- 색 효과로 움직인 최대 거리: 밀기 356 → 231, 흔들기 137 → **17**, 끌기 283 → 66, 띄우기 124 → 62 px (모두 남아 있지만 흔들기가 가장 많이 줄었다)
- 자동 플레이 20시드 (101~120, 같은 방향 패턴, 400턴 상한): 평균 턴 1.515 → 1.391초, 1.5초 강제 안정 99.3% → 49.9%, 최대 관통 27.7 → 9.9 px, 판 밖 이탈 0. **턴당 합체 3.45 → 1.87 (−46%), 게임 오버까지 335 → 192턴 (−43%), 점수 462,849 → 49,209 (−89%)**
- 새 JELLY 기준 해시 `88cc180c…`: 시드 `1085050` 그대로 7가지 사건을 모두 지나고, 그림을 켜든 끄든 같다. 해시 입력에 물리값 6개와 회전 잠금을 넣었다. 래퍼 295/295, Debug 빌드 (Codex)
- Claude 검수 (`50_jelly_motion_land_07`·`55_jelly_motion_rest`·`56_jelly_motion_right`·`13_jelly_merge_effect` 직접, 재실행 없음): 착지 뒤 짧게 한 번 튀고, 더미가 판 전체로 퍼지지 않는다
- **남은 것**:
  1. 위험이 실제로 나타났다 — 판이 빨리 찬다 (위 숫자). 점수가 약 1/9이 되어 예전 물리로 세운 기록 (사용자 저장 파일의 최고 187,750)은 넘기 어렵다. 사용자가 직접 플레이해 본 뒤 결정한다: 그대로 / 마찰 낮추기 / 난도를 따로 낮추기
  2. `55` 더미는 떨어뜨린 격자 모양 그대로 네모난 블록으로 선다. 마찰이 0.6이면 젤리가 다른 젤리 꼭대기에서 31°까지 얹혀 있을 수 있다 (탑처럼 쌓임). 어색하면 1번과 함께 마찰로 조정한다
  3. 예전 물리에서는 턴의 99%가 1.5초 상한까지 기다렸다 (계속 굴러서). 지금도 절반은 상한까지 간다. 턴이 느리게 느껴지면 따로 본다

### 12-ONE.9 마찰 낮추기 — 덜 붙고 조금 퍼지게 (#116)
사용자 (2026-10-30): #115 결과를 보고 결정 대기 "물리 바꾼 뒤 난도"에서 **"마찰 낮추기"**를 골랐다. #115 결과는 봇 20판에서 턴당 합체 −46%, 게임 오버까지 335 → 192턴, 점수 −89%이고, 젤리가 다른 젤리 꼭대기에 31°까지 얹혀 있을 수 있다

- `orb_friction`·`wall_friction` 0.6 → **0.3** (둘을 같게 둔다). 회전 잠금·중력·튕김은 #115 그대로다. 젤리는 구르지 않고 미끄러지다 멈춘다
- 0.3은 #115 전과 같은 숫자지만, 그때는 구슬이 굴러서 마찰이 거의 일하지 않았다. 이번에는 회전 잠금이라 미끄럼 마찰로 멈춘다
- 계산 (L1, 중력 3600 px/s²):

| 마찰 | 바닥에서 500 px/s로 밀린 L1이 멈출 때까지 | 다른 젤리 꼭대기에 얹혀 있을 수 있는 각도 |
|---|---|---|
| 0.15 | 0.93초 · 231px | 8.5° |
| **0.3** | **0.46초 · 116px** | **16.7°** |
| 0.45 | 0.31초 · 77px | 24.2° |
| 0.6 (#115) | 0.23초 · 58px | 31.0° |

- **값을 한 번 더 고를 수 있게 마찰 0.15·0.3·0.45를 모두 잰다** (0.6은 #115 숫자가 기준). 설정에는 0.3만 넣는다. 최종 값은 측정을 보고 Claude가 정하고, 0.3이 아니면 추가 요구로 바꾼다

**측정** (마찰 0.15·0.3·0.45 각각, #115와 같은 도구·조건):
1. 쌓인 판 (L1 40개): 떨어뜨리는 격자의 가로 위치를 조금씩 흐트린다 (±10px, 고정 시드). 정렬된 격자는 마찰과 상관없이 네모 블록으로 서기 때문이다 (#115 `55`). 멈춘 더미의 너비·높이와, 오른쪽 중력으로 바꾼 뒤 멈출 때까지 걸린 시간을 잰다. 0.6도 흐트린 조건으로 다시 잰다
2. 바닥에서 500 px/s로 밀린 L1이 멈출 때까지의 시간·거리 (계산값 확인)
3. 자동 플레이 20시드 (101~120, #115와 같은 패턴·상한): 평균 턴 시간, 1.5초 강제 안정 비율, 턴당 합체 수, 게임 오버까지 턴 수·점수, 최대 관통, 판 밖 이탈
4. 색 효과 네 가지의 최대 이동 거리
5. 마찰 0.3으로 두 비율 전체 캡처 (마지막에)와 새 JELLY 기준 해시 (시드 `1085050`이 7가지 사건을 모두 지나는지)

**#116 결과 — 병합** ([PR #116](https://github.com/jeongmo-dot/gravity_orb/pull/116) `fd53a87`, 2026-10-30): 마찰 두 값만 0.3으로 바꿨다. 쌓인 판 격자는 가로 ±10px 흐트렸다 (시드 `11620261030`). 마찰별 측정 (Codex):

| 마찰 | 더미 너비 × 높이 (px) | 500 px/s로 밀린 L1이 멈출 때까지 | 턴당 합체 | 게임 오버까지 (턴) | 점수 | 1.5초 강제 안정 | 최대 관통 (px) |
|---|---|---|---|---|---|---|---|
| 0.15 | 962 × 592 | 0.94초 · 204px | 3.66 | 351 (16/20판만 끝남) | 483,977 | 96.0% | 34.1 |
| **0.3** | **802 × 484** | **0.53초 · 107px** | **2.76** | **272** | **263,685** | **84.2%** | **15.8** |
| 0.45 | 668 × 490 | 0.39초 · 72px | 2.18 | 218 | 101,182 | 64.3% | 22.1 |
| 0.6 (#115) | 596 × 392 | 0.33초 · 54px | 1.87 | 192 | 49,209 | 49.9% | 9.9 |
| #115 전 (구름) | 960 × 188 (흐트리지 않은 격자) | — | 3.45 | 335 | 462,849 | 99.3% | 27.7 |

- 0.3 채택: 0.6보다 판 길이 +81턴, 점수 5.4배, 턴당 합체 1.48배. #115 전과 비교하면 판 길이 81%, 점수 57%, 합체 80%다. 미끄럼이 멈추는 시간·거리는 계산 (0.46초·116px)과 비슷하다
- 새 JELLY 기준 해시 `d1f7ca9a…` (시드 `1085050`, 7가지 사건, 그림 켠·끈 같음). 래퍼 295/295, Debug 빌드 (Codex)
- Claude 검수 (`55_jelly_motion_rest` 직접, 재실행 없음): **왼쪽 벽에 L1 11개가 한 줄로 선 탑**이 있다. 캡처는 실제 플레이처럼 중력을 왼쪽 → 아래로 바꾼다. 왼쪽 중력에서 벽에 한 줄로 붙어 있던 젤리들이 아래로 떨어지며 서로 바로 위에 얹힌다. 회전을 잠그면 꼭대기에 똑바로 얹힌 젤리를 떨어뜨릴 힘이 없어서 그대로 선다. 구르는 공은 꼭대기에서 버티지 못한다 (#115 전 더미 높이 188px). 마찰 0.15에서도 더미 높이가 592px라서, 마찰만 낮춰서는 탑이 사라지지 않는 것으로 보인다 (0.3 말고는 캡처 없음) → 결정 대기 "벽에 선 젤리 탑"
- 남은 것: 최대 관통 15.8px (#115의 0.6은 9.9px, #115 전은 27.7px. 장기 표준 22시드는 9.4px로 10px 이하). 1.5초 강제 안정 84%

### 12-ONE.10 다시 구르게, 금방 멈추게 — 벽에 선 젤리 탑 없애기 (#117)
사용자 (2026-10-30): #116 검수에서 찾은 "벽에 선 젤리 탑"을 보고 **"다시 구르게, 금방 멈추게"**를 골랐다. `55` 캡처에서 중력을 왼쪽 → 아래로 바꾼 뒤 왼쪽 벽에 L1 11개가 한 줄로 서 있었다

- 원인 (Claude): #115의 회전 잠금. 젤리가 다른 젤리 바로 위에 얹히면, 어긋남이 미끄럼 마찰 각 (마찰 0.3이면 16.7°) 안일 때는 움직이지 않는다. 왼쪽 중력에서 벽을 따라 한 줄로 붙어 있던 젤리들은 아래 중력으로 바꾸면 똑바로 얹히므로 그대로 선다. 구를 수 있는 공은 꼭대기에서 버티지 못한다. 조금만 어긋나도 그 어긋남이 커져 굴러 떨어진다 (#115 전 더미 높이 188px)
- **회전 잠금 해제**: `Orb3D.gd` `setup()`의 `axis_lock_angular_z = _is_jelly_visual`을 없앤다. #115 전처럼 평면 안에서 구른다
- **`orb_angular_damp` 1.0 → 15.0**: 구르는 속도를 강하게 줄인다. 구르는 공의 속도는 1초에 약 (2/7) × (값 + Godot 기본 0.1)의 비율로 준다. 1.0이면 1초에 약 30%만 줄어서 #115 전에는 판 끝까지 굴러갔다
- 그림은 그대로 둔다 (얼굴은 똑바로, 몸이 구르는 것은 보이지 않음)
- 계산 (L1, 중력 3600, 마찰 0.3). 회전 없이 500 px/s로 밀린 L1은 처음에 미끄러지며 돌기 시작하고, 그다음 구르며 느려진다:

| 회전 감쇠 | 30 px/s 아래로 느려질 때까지 (계산) |
|---|---|
| 1.0 (#115 전) | 약 8초 · 1000px 넘게 (벽까지 굴러감) |
| 5 | 약 1.8초 · 260px |
| **15** | **약 0.7초 · 135px** |
| 30 | 약 0.5초 · 120px |
| 회전 잠금 (지금, 마찰 0.3) | 0.46초 · 116px (#116 측정 0.53초 · 107px) |

- 꼭대기에서 어긋남이 커지는 빠르기는 회전 감쇠 15에서도 감쇠가 없을 때의 약 3/4다. 그래서 탑은 무너질 것으로 본다 (측정으로 확인)
- 그대로 두는 것: 중력 3600·레벨 0.05·튕김 0.06·마찰 0.3, `JELLY_*`, 규칙·점수·난도, `stable_*`·`max_settle_time`, 색 효과 세기

**측정** (회전 감쇠 5·15·30 각각과, 지금 (회전 잠금·마찰 0.3)을 기준으로):
1. 탑: `55`와 같은 흐트린 더미에 같은 중력 순서 (…왼쪽 → 아래)를 쓴다. 아래 중력으로 바꾸고 0.5·1.0·1.5·3.0초 뒤의 더미 높이와 "가장 긴 줄"을 잰다. 가장 긴 줄은 바로 아래 젤리 하나에 얹힌 (접촉 방향이 중력과 10° 안) 젤리가 이어진 개수다
2. 바닥에서 회전 없이 500 px/s로 밀린 L1이 30 px/s·1 px/s 아래로 느려질 때까지의 시간·거리 (계산값 확인)
3. 자동 플레이 20시드 (#115·#116과 같은 조건): 평균 턴 시간, 1.5초 강제 안정 비율, 턴당 합체 수, 게임 오버까지 턴 수·점수, 최대 관통, 판 밖 이탈
4. 색 효과 네 가지의 최대 이동 거리
5. 회전 감쇠 15로 두 비율 전체 캡처 (마지막에, `55`에 탑이 없어야 함)와 새 JELLY 기준 해시 (시드 `1085050`이 7가지 사건을 모두 지나는지)

**#117 결과 — 병합** ([PR #117](https://github.com/jeongmo-dot/gravity_orb/pull/117) `ab4a7d8`, 2026-10-30): `Orb3D.gd` `setup()`의 회전 잠금 줄을 지우고 `orb_angular_damp`만 15.0으로 바꿨다. 회전 감쇠별 측정 (Codex, 마찰 0.3, 흐트린 L1 40개 더미 시드 `11620261030`):

| 조건 | 아래 중력 뒤 더미 높이 (px) · 가장 긴 줄 — 0.5 / 1.0 / 1.5 / 3.0초 | 오른쪽 중력 뒤 멈출 때까지 | 밀린 L1이 30 px/s 아래로 | 1 px/s 아래로 |
|---|---|---|---|---|
| 회전 잠금 (#116) | 538·8 / 484·10 / 484·10 / 484·10 | 1.45초 | 0.42초 · 107px | 0.44초 · 107px |
| 감쇠 5 | 572·3 / 252·3 / 173·2 / 138·2 | 2.51초 | 1.62초 · 237px | 12초 안에 못 감 (2.99 px/s) |
| **감쇠 15** | **578·8 / 299·2 / 177·3 / 171·3** | **2.69초** | **0.68초 · 125px** | **12초 안에 못 감 (1.04 px/s)** |
| 감쇠 30 | 589·4 / 319·4 / 237·2 / 182·2 | 2.38초 | 0.48초 · 110px | 0.94초 · 113px |

자동 플레이 20시드 (101~120, #115·#116과 같은 조건. 게임 오버까지 턴·점수는 400턴 상한 전에 끝난 판의 평균):

| 조건 | 게임 오버 | 게임 오버까지 (턴) | 점수 | 턴당 합체 | 평균 턴 | 1.5초 강제 안정 | 최대 관통 (px) |
|---|---|---|---|---|---|---|---|
| 회전 잠금 (#116) | 20/20 | 272 | 263,685 | 2.76 | 1.477초 | 84.2% | 15.8 |
| 감쇠 5 | 16/20 | 335 | 487,194 | 3.54 | 1.510초 | 97.7% | 30.6 |
| **감쇠 15** | **19/20** | **340** | **480,026** | **3.49** | **1.510초** | **97.7%** | **32.9** |
| 감쇠 30 | 20/20 | 332 | 496,587 | 3.36 | 1.509초 | 97.2% | 29.1 |
| #115 전 (구름, 감쇠 1.0) | — | 335 | 462,849 | 3.45 | 1.515초 | 99.3% | 27.7 |

- 15 그대로 채택: 계산 (0.7초·135px)과 측정 (0.68초·125px)이 맞는다 (5·30도 계산과 맞음). 아래 중력 뒤 탑이 1초 안에 무너진다 (가장 긴 줄 8 → 2. 3초의 3은 세 층 더미). 30은 더 빨리 멈추지만 1초에도 줄이 4개 남아 1.5초에야 무너진다 — 턴 상한 1.5초와 겹친다. 5는 1.6초·237px를 굴러 "금방 멈추게"에 맞지 않고, 20판 중 4판이 400턴 상한까지 간다
- 난도가 #115 전 수준으로 돌아왔다: 게임 오버까지 340턴 (#115 전 335), 점수 48만 (46만), 턴당 합체 3.49 (3.45). 예전 물리로 세운 기록 (사용자 최고 187,750)도 다시 넘을 만하다
- 새 JELLY 기준 해시 `a1f64302…` (시드 `1085050`, 7가지 사건, 그림 켠·끈 같음). 해시 입력에 `orb_angular_damp`를 넣었다. 래퍼 295/295, Debug 빌드 (Codex)
- Claude 검수 (`55_jelly_motion_rest`·`56_jelly_motion_right` 두 비율 직접, 재실행 없음): 벽에 선 탑이 없다. 40개가 바닥에 세 층쯤으로 낮게 퍼졌다 (높이 156px, 가장 긴 줄 2). `56`에서 더미가 오른쪽으로 움직인다
- **남은 것**:
  1. 1.5초 강제 안정 84% → 97.7%: 거의 모든 턴이 1.5초 상한까지 기다린다 (#115 전 99.3%와 같음). 턴이 느리게 느껴지면 따로 본다
  2. 최대 관통 32.9px (합체 직후, 시드 120). #115 전 27.7px보다 조금 크다. 장기 표준 22시드는 2D 13.0px·3D 17.1px
  3. 바닥에서 구르던 L1이 1 px/s 아래로 멈추지 않는다. 12초 뒤 속도가 감쇠 5에서 2.99, 15에서 1.04 px/s로 감쇠에 거의 반비례한다. 아주 작은 일정한 힘 (약 6 px/s², 중력의 0.2%쯤)이 계속 미는 것으로 보인다 (원인 미확인. 회전 잠금일 때는 미끄럼 마찰이 막았다). 30 px/s 아래로 느려진 뒤 11초 동안 18px만 움직여 눈에 띄지 않고, 안정 판정 (30 px/s)에도 걸리지 않는다

### 12-ONE.11 90° 꺾을 때 대각선을 지나게 — 왼→아래와 오른→아래를 다르게 (#118)
사용자 (2026-10-30): "지금은 중력이 4방향으로만 작용하잖아, 이것을 8방향으로 늘려서 좌에서 하로 갈 때와 우에서 하로 갈 때가 다른 중력 변화 과정을 거치게". 반대 방향으로 바꿀 때는 **"곧장 뒤집기"**를 골랐다

- 지금: 스와이프하면 공에 걸리는 중력이 그 물리 프레임에 바로 새 방향으로 바뀐다. 판 그림 (중력장 0.30초, 테두리 빛 0.25초)만 돌아간다. 그래서 왼→아래와 오른→아래는 바뀌는 과정이 같다 (곧장 아래)
- **바꿀 것**: 스와이프는 4방향 그대로 둔다. 중력을 90° 꺾을 때는 처음 `gravity_turn_diagonal_time` (새 필드, **0.15초**) 동안 두 방향 사이의 대각선으로 당기고, 그다음 새 방향으로 당긴다
  - 왼 → 아래는 왼아래를 지나고, 오른 → 아래는 오른아래를 지난다. 나머지 6가지 90° 꺾기도 두 방향 사이 대각선을 지난다 (중력 방향은 모두 8가지)
  - 반대 방향 (아래 ↔ 위, 왼 ↔ 오른)과 같은 방향은 지금처럼 곧장 바꾼다 (사용자 결정)
  - 대각선 중력의 세기는 곧은 방향과 같다 (방향만 45° 돌림, 레벨 보정 포함). `Vector2i(-1, 1)`을 그대로 곱하면 √2배가 되므로 정규화한다
  - 시간은 물리 프레임으로 센다 (120Hz에서 18프레임). 값이 0이면 지금과 같다
- 대각선은 **공에 거는 중력에만** 쓴다. 판 안의 모든 공 (전환 중에 새로 나온 공, 합체로 커진 공, 입구에서 풀려난 공 포함)은 그 순간의 실제 중력을 받는다
- 나머지는 모두 지금처럼 **최종 방향**을 쓴다: `TurnManager.gravity`, 신호 (`gravity_changed`·`turn_started`·`visual_gravity_changed`는 최종 방향으로 한 번), 입구·스폰 위치, 막힘·경고, FINAL MOVE, 띄우기 (노랑) 방향, 판 기울임, 중력장·테두리 빛, 배경 시차, HUD
- 턴: 전환이 끝나기 전에는 안정 판정을 쌓지 않는다 (안정 시간 0 유지). 1.5초 상한은 지금처럼 스와이프부터 센다 (턴 길이 그대로)
- 그림: 새 연출은 만들지 않는다. 판 그림은 이미 90° 꺾을 때 그 사이 모서리 쪽으로 돈다 (중력장 각도 보간, 테두리 빛은 가까운 쪽). 젤리 그림은 지금 규칙대로 실제 중력을 따른다
- 계산 (빈 판, 위쪽 가운데에 가만히 있던 L1이 바닥까지 약 900px 떨어질 때, 중력 3600):

| 대각선 시간 | 대각선이 끝날 때 옆 속도 | 바닥에 닿을 때까지 옆으로 간 거리 |
|---|---|---|
| 0 (지금) | 0 | 0 |
| 0.1초 | 255 px/s | 약 175px |
| **0.15초** | **380 px/s** | **약 255px** |
| 0.25초 | 635 px/s | 약 410px |

- 대각선 동안 얻은 옆 속도는 중력이 아래로 바뀐 뒤에도 남는다 (옆으로 당기는 힘도 막는 힘도 없음). 그래서 짧아도 공중에 있는 공은 크게 휜다. 스와이프 직후 입구에서 나오는 새 공이 가장 크게 영향을 받는다. 벽에 붙어 있던 공은 벽이 옆 속도를 막아서 거의 곧장 내려간다
- 0.15초는 판 중력장이 0.30초 동안 90° 도는 중에 45°를 지나는 때다
- 그대로 두는 것: 중력 3600·레벨 0.05·튕김 0.06·마찰 0.3·회전 감쇠 15, 스와이프 판정 (4방향), `JELLY_*`, 규칙·점수·난도, `stable_*`·`max_settle_time`, 색 효과 세기, 그림·연출, CLASSIC (`scripts/core/Board.gd`)

**측정** (대각선 시간 0.1·0.15·0.25 각각과, 지금 (0)을 기준으로):
1. 공 하나: 빈 판에서 중력을 왼쪽 (오른쪽)으로 두고 위쪽 가운데에 L1을 고정해 둔다. 아래로 바꾸는 순간 놓고, 바닥에 닿은 x와 옆으로 간 거리를 잰다 (계산값 확인). 왼→아래와 오른→아래가 좌우 대칭인지 본다
2. 쌓인 더미: `55`와 같은 흐트린 L1 40개를 쓴다. 중력 순서는 …왼 → 아래 (지금 `55`)와, 좌우를 바꾼 …오른 → 아래 두 가지다. 멈춘 더미의 무게중심 x, 너비·높이, 가장 긴 줄을 잰다
3. 자동 플레이 20시드 (#115~#117과 같은 조건. 방향 순서 아래·오른·위·왼·아래·왼·위·오른은 모두 90° 꺾기다). 0은 #117 결과를 기준으로 쓴다. 평균 턴 시간, 1.5초 강제 안정 비율, 턴당 합체, 게임 오버까지 턴 수·점수, 최대 관통, 판 밖 이탈
4. 0.15로 캡처: 새 캡처 3장 (왼→아래 대각선 도중 1장, 같은 더미를 왼→아래·오른→아래로 바꾼 뒤 멈춘 모습 2장)과 두 비율 전체 캡처 (마지막에). 새 JELLY 기준 해시 (시드 `1085050`이 7가지 사건을 모두 지나는지)

**#118 결과 — 병합** ([PR #118](https://github.com/jeongmo-dot/gravity_orb/pull/118) `e8450cc`, 2026-10-30): 판이 최종 방향 (`_gravity_direction`, 4방향)과 따로 공에 거는 실제 방향 (`_actual_gravity_direction`, 정규화)을 갖는다. 90° 꺾기에서만 `gravity_turn_diagonal_time` 동안 대각선으로 당기고, 같은·반대 방향은 곧장 바꾼다. 전환 중에는 안정 시간을 쌓지 않는다. 대각선 시간별 측정 (Codex):

| 대각선 시간 | 공 하나가 옆으로 간 거리 (계산) | 바닥에 닿는 시간 | 멈춘 더미 무게중심 x — 왼→아래 / 오른→아래 |
|---|---|---|---|
| 0 (#117) | 0 | 0.733초 | −59 / +69px |
| 0.1초 | 154px (175) | 0.758초 | −87 / +111px |
| **0.15초** | **234px (255)** | **0.775초** | **−84 / +107px** |
| 0.25초 | 385px (410) | 0.800초 | −104 / +74px |

자동 플레이 20시드 (#117과 같은 조건. 게임 오버까지 턴·점수는 400턴 상한 전에 끝난 판의 평균):

| 대각선 시간 | 게임 오버 | 게임 오버까지 (턴) | 점수 | 턴당 합체 | 1.5초 강제 안정 | 최대 관통 (px) |
|---|---|---|---|---|---|---|
| 0 (#117) | 19/20 | 340 | 480,026 | 3.49 | 97.7% | 32.9 |
| 0.1초 | 18/20 | 356 | 514,135 | 3.65 | 98.3% | 37.2 |
| **0.15초** | **17/20** | **337** | **456,640** | **3.53** | **98.4%** | **38.3** |
| 0.25초 | 15/20 | 337 | 499,110 | 3.63 | 98.8% | 45.8 |

- 0.15 그대로 채택: 공 하나는 왼→아래와 오른→아래가 정확히 좌우 대칭으로 휜다. 더미도 왼→아래는 왼쪽, 오른→아래는 오른쪽으로 더 치우친다 (0은 −59 / +69px, 0.15는 −84 / +107px, 캡처 `62`·`63`은 −93 / +93px). 판 길이·점수·합체는 0과 비슷하다. 다만 400턴 상한까지 간 판이 1판에서 3판으로 늘어 조금 쉬워졌다. 0.25는 관통이 45.8px로 커지는데, 더미 치우침은 0.15보다 크지 않다
- 공 하나 234px는 계산 255px보다 작다. 계산은 선속도 감쇠 (0.1 + Godot 기본 0.1)를 뺐고, 감쇠를 넣으면 약 250px다. 남은 차이는 대각선이 실제로 17스텝만 걸리기 때문으로 보인다 (17스텝이면 약 238px). Claude가 코드를 읽어 본 바로는, 끝내기가 `call_deferred`라서 18번째 물리 프레임의 스텝 전에 최종 방향이 들어간다. 0.142초와 0.150초라 체감 차이는 없어 그대로 둔다
- 새 JELLY 기준 해시 `58e00b4b…` (시드 `1085050`, 7가지 사건, 그림 켠·끈 같음). 해시 입력에 `gravity_turn_diagonal_time`을 넣었다. 래퍼 299/299, Debug 빌드 (Codex)
- Claude 검수 (`61_jelly_gravity_left_down_diagonal`·`62`·`63` 직접 확인, 재실행 없음): `61`에서 공이 왼아래로 가는 중이고 중력장 격자도 왼아래로 휜다. `62`는 왼쪽, `63`은 오른쪽으로 치우쳐 쌓인 더미다. 새 게임은 장면을 다시 불러 판이 새로 만들어지므로 시작할 때 대각선이 끼지 않는다
- 남은 것: 최대 관통 32.9 → 38.3px (합체 직후), 1.5초 강제 안정 98.4%

### 12-ONE.12 공이 빨리 늘어나게, 시작은 색마다 하나씩 (#119)
사용자 (2026-10-30): 턴마다 들어오는 공 수를 물은 뒤 **"첫번째 1개씩 5턴 그 다음부터 매 5턴 마다 공 한개씩 추가"**, **"그리고 시작할 때 아래에 색깔별로 공 하나씩 배치된 상태로 시작"**

**1. 공 늘어나는 간격**
- `spawn_count_ramp_turns` 50 → **5**. `spawn_count_per_turn` 1, `spawn_count_max` 0 (상한 없음)은 그대로다. 턴당 들어오는 공 = 1 + ⌊(턴 − 1) ÷ 5⌋

| 턴 | 지금 (50턴마다) | 새 규칙 (5턴마다) | 그때까지 누적 (새 규칙) |
|---|---|---|---|
| 1~5 | 1 | 1 | 5 |
| 6~10 | 1 | 2 | 15 |
| 26~30 | 1 | 6 | 105 |
| 46~50 | 1 | 10 | 275 |
| 96~100 | 2 | 20 | 1,050 |

- 지금은 한 판 (봇 약 340턴) 동안 약 1,300개가 들어온다. 새 규칙에서는 110턴쯤이면 그만큼 들어온다
- 입구 한 줄에는 L1이 많아야 19개 들어간다 (판 960px, 지름 50px). 위치가 무작위라 실제로는 더 적다. 턴당 19개가 되는 91턴부터는 판이 비어 있어도 한 턴 몫이 다 들어가지 못해 입구에서 기다린다 (→ FINAL MOVE). 그보다 먼저 판이 찰 것으로 본다. 판 길이는 측정으로 본다
- 그대로 두는 것: 색 해금 (4색 → 30턴 5색 → 60턴 6색), 크기 (L1 90%·L2 10%), 미리보기 (NEXT·THEN). 미리보기는 5개까지 보이고, 그보다 많으면 `×n`이 붙는다 (#56·#57). `×n`이 두 자리가 돼도 잘리지 않는지 캡처로 본다

**2. 시작 배치**
- 지금은 무작위 구체 2개 (`initial_orb_count`, 색·레벨 무작위)로 시작한다
- 바꾼 뒤에는 시작 색 (`color_count_for_turn(1)` = 4색)마다 **L1 하나씩**, 4개를 판 아래 바닥에 같은 간격으로 놓고 시작한다. 위치 규칙은 지금 `spawn_initial()`과 같다 (바닥 줄, (i + 1) ÷ (개수 + 1) 위치)
  - 색 순서는 판마다 섞는다 (Spawner의 시드 RNG를 쓰므로 같은 시드면 같은 순서다. Claude 결정). 색마다 하나씩이라 같은 색이 붙어서 시작하지는 않는다
  - 30·60턴에 열리는 색은 넣지 않는다. 해금 안내가 지금처럼 의미가 있게 둔다
  - `initial_orb_count`는 시작 배치에 쓰지 않는다
- 그대로 두는 것: 물리 (중력·튕김·마찰·회전 감쇠·대각선 0.15), 규칙·점수·FINAL MOVE, `stable_*`·`max_settle_time`, 그림·연출

**측정**:
1. 자동 플레이 20시드 (#118과 같은 조건): 지금 (#118 결과)과 새 규칙을 비교한다. 게임 오버 수, 게임 오버까지 턴 (평균·최소·최대), 점수, 턴당 합체, 게임 오버 때 턴당 들어오는 공 수, 들어온 공 총수, FINAL MOVE 횟수·성공, 평균 턴 시간, 1.5초 강제 안정 비율, 최대 관통, 판 밖 이탈
2. 판에 공이 가장 많을 때의 공 수와 물리 프레임 시간 (평균·최대, 기존 성능 측정 방식)
3. 캡처: 시작 화면 (바닥에 4색 L1 4개), 한 턴에 10개 넘게 들어오는 턴의 NEXT·THEN (두 자리 `×n`), 두 비율 전체 캡처 (마지막에). 새 JELLY 기준 해시 (시드 `1085050`이 7가지 사건을 다 지나지 않으면 새 시드를 찾는다)

**#119 결과 — 병합** ([PR #119](https://github.com/jeongmo-dot/gravity_orb/pull/119) `5b77ece`, 2026-10-31): `spawn_count_ramp_turns` 5. `spawn_initial()`은 `color_count_for_turn(1)`의 색을 Spawner 시드 RNG로 섞어 (Fisher–Yates) L1 하나씩 바닥 줄에 놓는다. `initial_orb_count`는 필드만 남고 (기본 2) 런타임은 읽지 않는다. 자동 플레이 20시드 (시드 101~120, #118과 같은 방향·물리·400턴 상한, Codex):

| | #118 (50턴마다) | **#119 (5턴마다)** |
|---|---|---|
| 게임 오버 | 17/20 | **20/20** |
| 게임 오버까지 턴 (평균 / 최소 / 최대) | 337 / 290 / 394 | **79.6 / 72 / 87** |
| 점수 (게임 오버 판 평균) | 456,640 | **604,802** |
| 턴당 합체 | 3.53 | **6.59** |
| 게임 오버 턴의 턴당 생성 수 (평균 / 최소 / 최대) | 7.3 / 6 / 8 | **16.4 / 15 / 18** |
| 한 판에 들어온 공 (게임 오버 판 평균) | 약 1,320 (계산) | **661** |
| FINAL MOVE (횟수 / 성공) | 20 / 3 (15%) | **21 / 1 (4.8%)** |
| 1.5초 강제 안정 | 98.4% | 96.2% |
| 최대 관통 (턴 끝) | 38.3px | 25.4px |
| 판 밖 이탈 | 0 | 0 |
| 판에 공이 가장 많을 때 (시드 평균 / 최대) | 102 / 126개 | 118 / 133개 |
| 그 턴의 물리 프레임 시간 (측정 도구 값, 시드 평균 / 최대) | 25.6 / 43.6ms | 32.3 / 52.8ms |

- 판 길이 337 → 약 80턴 (4분의 1). 게임 오버는 턴당 15~18개가 들어오는 72~87턴에 온다. 명세에서 본 91턴 (빈 판이어도 입구 한 줄에 한 턴 몫이 다 들어가지 못하는 턴)보다 먼저 판이 찬다. 점수는 턴당 합체·콤보가 늘어 오히려 32% 높다. FINAL MOVE는 한 턴 몫이 커서 거의 살리지 못한다 (4.8%). 값은 명세대로 그대로 두고 결과를 사용자에게 보인다 (턴당 상한 `spawn_count_max`는 사용자 결정)
- 물리 프레임 시간: Claude가 측정 코드를 읽어 본 바로는 이 값은 물리 프레임 사이의 실제 시간 (측정 도구가 프레임마다 모든 공을 검사하는 시간 포함, 4프로세스 병렬)과 `TIME_PHYSICS_PROCESS` 중 큰 값이라, 실제 게임의 프레임 시간이 아니다. 같은 도구로 #118보다 26% 늘었는데, 공이 가장 많은 순간이 102 → 118개로 늘었기 때문이다. 최대 공 수 (126 → 133)는 비슷하지만 이제 모든 판이 끝 무렵 이 수에 닿는다. 실제 창의 프레임 시간은 #121 (§12-ONE.14 — 사용자가 "화면을 채울 때쯤 많이 느려진다"고 알림)에서 잰다
- 새 JELLY 기준 해시 `ce7054b6…` (시드 `1085050`, 7가지 사건, 그림 켠·끈 같음). 램프 값을 함께 쓰는 CLASSIC 단계별 난도 해시도 바뀌었다 (`fc099580…`, 레거시). 120턴 생존 장기 테스트는 시드 101이 66턴에 게임 오버하므로 게임 오버까지 이탈·발산이 없는지 보는 테스트로 바꿨다. 래퍼 300/300, Debug 빌드 (Codex)
- Claude 검수 (diff, 캡처 `64_jelly_initial_four_colors`·`65_jelly_preview_double_digit` 두 비율 직접 확인, 재실행 없음): `64`는 바닥에 노랑·초록·파랑·분홍 L1이 같은 간격으로 놓였다. `65`는 NEXT·THEN 모두 5개와 `×11`이 잘리지 않는다. 테스트는 `initial_orb_count`를 99로 둬도 4개만 놓이는지 본다

### 12-ONE.13 대폭발은 L7끼리만 → L6부터 (#120)
사용자 (2026-10-31): **"폭발이 L7 이었으면 L7과 L7이 만났을 때만 폭발"**

- 지금: 다른 색·같은 레벨 젤리가 둘 다 L5 이상이면 닿을 때 대폭발한다 (`jelly_blast_min_level` 5, #98 J5 — §12-JE.5). L5는 판 절반, L6·L7은 판 전체를 밀어낸다
- **바꿀 것**: `jelly_blast_min_level` 5 → **7**. 규칙 코드는 그대로 두고 값만 바꾼다 (판정 `ReactionRules._classify_jelly()`, 표시 `GameConfig.blast_enabled_for_level()`이 이 값을 따른다)

| 닿은 두 젤리 | 지금 (L5부터) | 바뀐 뒤 (L7만) |
|---|---|---|
| 같은 색, 레벨 차 1 이하 | 흡수 (L7+L7은 잭팟) | 그대로 |
| 다른 색 L5+L5 · L6+L6 | 대폭발 (L5 판 절반, L6 판 전체) | **반응 없음** |
| 다른 색 L7+L7 | 대폭발 (판 전체) | 대폭발 (그대로) |
| 다른 색 L4 이하 같은 레벨 · 다른 색 다른 레벨 | 반응 없음 | 그대로 |

- 그래서 L7끼리 만날 때만 둘 다 사라진다: 같은 색이면 잭팟 (지금 그대로), 다른 색이면 대폭발. 점수 (대폭발 `(128 + 128) × 5` = 1,280, 잭팟 640)·밀어내는 범위·연출은 그대로
- 값을 따라 저절로 바뀌는 것: L5·L6의 터질 듯한 얼굴 `><`이 보통 얼굴로 돌아간다 (터질 수 없으므로). L7은 지금처럼 MAX 얼굴이다. 그래서 `><` 얼굴은 판에 나오지 않는다. 얼굴 코드는 지우지 않는다. 봇·측정의 대폭발 판단도 `active_blast_min_level()`을 따른다
- 위험 (기록에서):
  - #98: 대폭발이 없을 때 (J0) 실력 비 (L-합체 ÷ 무작위 판 길이)가 1.03이었다 (잘 두나 아무렇게나 두나 같음). L7은 60판 모두 0번. L5부터 (J5)로 1.47이 됐다
  - #103 (L5부터, #115 물리 전): L7까지 간 판은 무작위 0%, G 5%, L-합체 30%였다. 다른 색 L7 둘이 판에 함께 있어야 대폭발하므로 대폭발은 아주 드물 것으로 본다 → J0에 가깝다
  - 다른 색 L5·L6이 사라지지 않고 남아 판이 빨리 찬다. #119 (5턴마다 +1)와 겹쳐 판이 더 짧아질 수 있다
  - 물리는 #115~#118로 바뀌었고 그 뒤로 실력 비는 재지 않았다. 판 길이·실력 비는 측정으로 본다. 결과가 나빠도 값은 그대로 두고 보고한다 (결과를 사용자에게 보여 주고 정한다)
- 그대로 두는 것: 흡수 규칙·잭팟, `blast_push_radius_by_level`·`blast_speed`·`blast_far_factor`·`blast_score_factor`, 물리, #119 값 (생성 램프·시작 배치), 색 해금, 그림·연출 (새 연출 없음), CLASSIC `blast_min_level` (레거시)

**측정** (#124 병합 뒤 main 기준 — 생성은 10턴마다 +1, 같은 방향 막힘. J5 = 지금, J7 = 새 값):
1. 자동 플레이 20시드 (#124와 같은 조건): J7을 #124 결과 (J5)와 비교한다. 게임 오버 수, 게임 오버까지 턴 (평균·최소·최대), 점수, 턴당 합체, 대폭발 수 (레벨별), 잭팟 수, L7 생성 수, FINAL MOVE 횟수·성공, 게임 오버 때 판에 남은 L5 이상 젤리 수
2. 실력 비 (§12-JE.5 #98 방식, `tests/tools/run_jelly_blast_measurement.ps1`): J5·J7 × 전략 R·G·L-합체 × 시드 1~20. 턴·점수 중앙값, 실력 비 (L ÷ R 길이·점수), 같은 시드 L 우세율, 초반 합체 (1~30턴), 대폭발 수, L7 판 비율, 잭팟 수. 도구가 지금 main에서 돌지 않으면 고쳐서 쓰고 회신에 적는다
3. 캡처: 다른 색 L5+L5·L6+L6이 닿은 채 반응 없이 있는 판 (보통 얼굴), 다른 색 L7+L7 대폭발 순간, 두 비율 전체 캡처 (마지막에). L5·L6 대폭발이나 터질 듯한 얼굴을 보여 주던 기존 캡처 (`06_jelly_blast_down`·`56_jelly_blast_face` 등)는 새 규칙에 맞게 바꾸고, 바꾼 목록을 회신에 적는다
4. 새 JELLY 기준 해시. 7가지 사건의 "L5 대폭발"은 "L7 대폭발 (다른 색 L7+L7)"로 바꾼다. 고정 시드 경로에서 자연스럽게 지나지 않으면 회귀 장면에 젤리를 놓아 만들어도 된다 (방법을 회신에 적는다)
5. ~~(#119 후속) 실제 창 프레임 시간~~ → #121 (§12-ONE.14)로 옮김. #120은 #121 뒤라, J7에서 장면 ③ (합체가 많은 턴)의 프레임 시간만 한 번 더 잰다

**#120 1차 결과** ([PR #124](https://github.com/jeongmo-dot/gravity_orb/pull/124), 2026-10-31 Claude 검수 — **병합 보류**): `jelly_blast_min_level` 7, 회귀의 대폭발 사건을 다른 색 L7+L7로, 캡처 `06_jelly_l5_l6_no_blast`·`07_jelly_l7_blast`·`15` (L7 쌍). 래퍼 308/308, 해시 `5656ac3c…` (Codex). 코드·테스트는 명세대로다 (Claude가 diff와 캡처 `06`을 직접 확인, 재실행 없음). 측정 (Codex, #124 위 — 10턴마다 +1·같은 방향 막힘):

| 봇 20판 (시드 101~120) | J5 (지금) | J7 |
|---|---|---|
| 게임 오버까지 턴 (평균 / 최소 / 최대) | 112.8 / 102 / 129 | **83.0 / 80 / 86** |
| 점수 (평균) | 414,217 | **47,161** |
| 턴당 합체 | 4.90 | 3.34 |
| 대폭발 (레벨별) | 204 (모두 L5) | **0** |
| 잭팟 / L7 생성 | 0 / 0 | 0 / 1 |
| FINAL MOVE (횟수 / 성공) | 22 / 2 | 23 / 3 |
| 게임 오버 때 판의 L5 이상 (평균) | 2.7 | 6.3 |

| 전략 봇 (시드 1~20, 600턴 상한) | R 턴 / 점수 | G 턴 / 점수 | L-합체 턴 / 점수 | 실력 비 L÷R 길이 / 점수 | 같은 시드 L 우세 (길이 / 점수) | 대폭발 (R·G·L) |
|---|---|---|---|---|---|---|
| J5 | 102 / 228,449 | 107 / 274,161 | 122 / 552,477 | 1.20 / 2.42 | 100% / 95% | 132·172·278 |
| J7 | 82 / 48,355 | 83 / 38,062 | 83.5 / 54,658 | **1.02 / 1.13** | 77.5% / 45% | 0·0·0 |

- J7은 다른 색 L7 둘이 함께 닿는 일이 120판 동안 한 번도 없어 대폭발이 사실상 사라졌다 (#98 J0와 같은 상태 — 실력 비 1.03). 다른 색 L5·L6이 판에 남아 (끝날 때 6.3개) 판이 26% 짧아지고 점수는 89% 줄었다
- 참고: J5의 실력 비도 1.20으로 #98 (1.47)·#103 (1.45)보다 낮다. 그 뒤 물리 (#115~#118)와 생성 (#119·#123)이 바뀌었다
- J7 실제 창 장면 ③ (공 112개): 프레임 p99 5.2ms, 게임 ÷ 실제 시간 1.00
- 사용자 결정 (2026-10-31, 결과를 보고): **"L6부터로 다시 재기"** → 추가 요구 1

**추가 요구 1 — L6부터** (같은 브랜치·PR #124에서):
1. `jelly_blast_min_level` 7 → **6**. 다른 색 L5+L5는 반응 없음, 다른 색 L6+L6·L7+L7은 대폭발 (L6·L7 모두 판 전체 밀어내기, 점수 L6 쌍 `(64 + 64) × 5` = 640), 같은 색 L7+L7은 잭팟
2. 얼굴: L6은 터질 듯한 얼굴 `><`, L5는 보통 얼굴, L7은 MAX 얼굴 (값을 따라 저절로)
3. 테스트·회귀: 위 판정과 얼굴. 회귀의 대폭발 사건은 다른 색 L6+L6으로. 새 기준 해시
4. 측정: 1차와 같은 두 측정 (봇 20판, 전략 봇 R·G·L × 20)을 **J6**으로. 표에는 1차의 J5·J7과 나란히 (같은 코드 기준이 아니면 J5도 다시). 대폭발은 레벨별 (L6·L7)
5. 캡처: `06`은 다른 색 L5+L5가 반응 없이 붙어 있고 (보통 얼굴) L6은 `><` 얼굴인 판, `07`은 다른 색 L6+L6 대폭발 순간, `15`는 L6 쌍. 이름은 내용에 맞게 바꾸고 회신에 적는다. 두 비율 전체 캡처 (마지막에)
- 값은 6으로 두고 결과를 보고한다. 병합 여부와 최종 값 (5·6·7)은 결과를 보고 사용자와 정한다

**#120 결과 — 병합 (L6)** ([PR #124](https://github.com/jeongmo-dot/gravity_orb/pull/124) `32ee9d8`, 2026-10-31): 추가 요구 1 반영 — `jelly_blast_min_level` **6**. 다른 색 L5 반응 없음, 다른 색 L6·L7 대폭발, 같은 색 L7 잭팟. 회귀의 대폭발 사건은 다른 색 L6+L6, 새 해시 `5e00b1f7…`, 래퍼 308/308 (Codex). 측정 (Codex, 같은 조건):

| 봇 20판 (시드 101~120) | J5 | **J6** | J7 |
|---|---|---|---|
| 게임 오버까지 턴 (평균 / 최소 / 최대) | 112.8 / 102 / 129 | **87.9 / 80 / 98** | 83.0 / 80 / 86 |
| 점수 (평균) | 414,217 | **90,588** | 47,161 |
| 턴당 합체 | 4.90 | **3.63** | 3.34 |
| 대폭발 (레벨별) | 204 (L5) | **18 (L6)** | 0 |
| FINAL MOVE (횟수 / 성공) | 22 / 2 | 23 / 3 | 23 / 3 |
| 게임 오버 때 판의 L5 이상 (평균) | 2.7 | 5.9 | 6.3 |

| 전략 봇 (시드 1~20) | R 턴 / 점수 | G 턴 / 점수 | L-합체 턴 / 점수 | 실력 비 L÷R 길이 / 점수 | 같은 시드 L 우세 (길이 / 점수) | 대폭발 (R·G·L) |
|---|---|---|---|---|---|---|
| J5 | 102 / 228,449 | 107 / 274,161 | 122 / 552,477 | 1.20 / 2.42 | 100% / 95% | 132·172·278 |
| **J6** | **83.5 / 57,981** | **86 / 51,445** | **95 / 150,686** | **1.14 / 2.60** | **92.5% / 75%** | **9·13·37** |
| J7 | 82 / 48,355 | 83 / 38,062 | 83.5 / 54,658 | 1.02 / 1.13 | 77.5% / 45% | 0·0·0 |

- **결정 (사용자, 2026-10-31 — 세 값을 나란히 본 뒤 "L6부터로 병합", Claude 추천)**: J6은 대폭발이 드물지만 있다 (봇 판당 약 1번, 잘 두는 봇 약 2번) — 사용자가 처음 원한 "큰 젤리끼리만 터지는 드문 순간"에 가깝고, 실력 비 (점수 2.60)가 살아 있다. J7은 대폭발이 사라져 실력 비가 #98 J0 수준 (1.02)이었다
- 대가: 판이 113 → 88턴, 점수 41만 → 9만. 다른 색 L5가 판에 남는다 (끝날 때 L5 이상 5.9개). 판 길이는 생성 램프 (`spawn_count_ramp_turns`)로 따로 맞출 수 있다
- 얼굴: L6 `><`, L5 보통, L7 MAX (값을 따라). 얼굴 코드 보존용 볼 확대 캡처 (`20~22`)만 격리 장면에서 잠시 5로 낮춘다
- Claude 검수 (diff, 캡처 `06_jelly_l5_no_blast_l6_face` 직접 확인, 재실행 없음): 다른 색 L5 둘이 맞닿아도 보통 얼굴로 남고, L6 둘은 `><` 얼굴이다

### 12-ONE.14 공이 많을 때 느려짐 — 가볍게 (#121)
사용자 (2026-10-31): **"공이 많아졌을 때 화면을 채울 때 쯤 많이 느려지네, 좀 더 빠르고 가볍게 할 수 없을까"**

- 배경: #119부터 모든 판이 끝 무렵 판에 공이 약 120개가 된다 (봇 20판: 가장 많을 때 평균 118개, 최대 133개). 한 턴에 15~18개가 들어오고, 판이 차면 들어오지 못한 공이 입구에서 기다린다. 측정 도구의 물리 프레임 시간은 #118보다 26% 늘었지만 (§12-ONE.12 결과), 실제 창의 값은 아직 재지 않았다
- **Claude 코드 읽기 (측정 아님)** — 공 수에 따라 커지고 물리 프레임마다 (초당 120번) 도는 곳:
  1. `Board3D._update_entrance_waiters()`: 입구에서 기다리는 공마다 `find_free_spawn_slot()`이 입구 줄 전체를 5px 간격 (약 180곳)으로 판의 모든 공과 비교한다. 넘겨주는 `placed`에 판의 공이 이미 다 들어 있는데 `find_free_spawn_slot()`이 `_orbs`를 또 더해서, 한 곳마다 공을 두 번씩 (약 2n) 본다. 판이 차 있으면 대부분 실패하므로 180곳을 다 본다. 기다리는 공 16개, 판 120개면 최악 약 16 × 180 × 240 ≈ 70만 번 거리 비교 (GDScript). **"판이 찰 때"에만 커지는 곳은 이것뿐이라 가장 유력하다** — 측정으로 확인한다
  2. `CollisionResolver._scan_geometric_contacts()` (`flush()`에서 매 프레임): 칸 키를 문자열로 만들고 (`"%d:%d"`, 공마다 9번), 닿은 쌍마다 `_pair_can_react()` → `ReactionRules.classify()`가 사전 (Dictionary)을 만든다. 꽉 찬 판은 닿은 쌍이 약 300개다
  3. `TurnManager._all_below_threshold()` → `CollisionResolver.has_pending_reactions()`: 반응 잠금마다 `_current_reaction_partners()`가 모든 공을 돌며 `classify()`한다
  4. `Board3D._update_ghost_orbs()`: 막 들어온 공 (턴마다 최대 18개)마다 `maximum_normal_overlap()`이 모든 공을 돈다
  5. `get_orbs()`는 부를 때마다 새 배열을 만든다. 한 프레임에 여러 번 불린다
  6. 턴 시작 생성 (`try_spawn`·`blocked_spawn_directions()`): 공마다 입구 줄을 훑는다 (턴마다 한 번 튀는 비용)
  - 그리기: 젤리마다 반투명 층 (몸통·배 속·얼굴·문양)이 여러 장이다. 130개면 수백 장. 재지 않았다
- **방법**:
  1. **먼저 잰다** (바꾸기 전): 실제 창 (Debug 빌드 또는 편집기 실행, 한 프로세스, 수직 동기 끔), 540×960. 장면 ① 공 약 120개가 멈춘 판 (기다리는 공 없음) ② 같은 판에 입구에서 기다리는 공 16개 (판이 꽉 참) ③ 합체가 많은 턴 (#119 게임 오버 무렵 — 예: 자동 플레이 시드로 75턴쯤까지). 보고: 프레임 시간 p50·p99·최대, 그 안의 물리 한 스텝 (Jolt)·스크립트 (위 1~6 각각)·그리기 시간, 그린 프레임마다 물리 스텝 수 (따라잡기), 그리기 호출 수, 게임 시간이 실제 시간보다 얼마나 느리게 가는지
  2. **잰 순서대로 고친다**: 규칙·물리 값·느낌·결과는 그대로다. **JELLY 기준 해시가 바뀌면 안 된다** (같은 결과를 더 싸게 내는 고침만). 예: 기다리는 공 탐색에서 겹친 목록 없애기, 비교할 목록을 프레임마다 한 번만 만들어 함께 쓰기, 문자열 키 대신 정수·`Vector2i` 키, 반응 가능 판정을 사전 없이 (같은 규칙), `get_orbs()` 결과를 프레임 안에서 다시 쓰기. 어떤 고침을 할지는 Codex가 측정을 보고 고른다
  3. 결과 (해시)가 바뀌어야만 되는 고침 (예: 매 프레임이 아니라 몇 프레임마다 검사), 물리 주기 (120Hz)를 바꾸는 것, 그림·연출을 줄이는 것은 **하지 않고** 효과 추정과 함께 보고한다 (사용자 결정)
- 목표: 장면 ①~③에서 물리 한 스텝 (스크립트 포함) p99 4ms 이하, 전체 프레임 p99 16.7ms 이하, 게임 시간이 실제 시간과 같은 빠르기. 못 미치면 남은 비용과 원인을 보고한다
- 그대로 두는 것: 규칙·점수, 물리 값·물리 주기, #119 값, 그림·연출, 자동 플레이 결과

**측정**:
1. 장면 ①~③의 고치기 전·후 표 (위 항목별 시간, 공 수, 기다리는 공 수)
2. JELLY 기준 해시 그대로 (`ce7054b6…`, 그림 켠·끈 같음)
3. 자동 플레이 20시드 (#119와 같은 조건)가 #119 결과와 같은지 (판 길이·점수·합체 수가 같아야 한다)
4. 장면 ②는 편집기 실행과 Debug 빌드 창 둘 다 잰다 (사용자가 어느 쪽으로 해 보는지에 따라 다를 수 있다)

**#121 결과 — 병합** ([PR #120](https://github.com/jeongmo-dot/gravity_orb/pull/120) `12bf7a3`, 2026-10-31 — PR 번호와 항목 번호가 다르다): 규칙·값·물리 주기·그림은 그대로 두고, 반복 전수 탐색과 반응 판정의 사전 만들기를 줄였다. 실제 창 (540×960, 수직 동기 끔, 한 프로세스, 편집기 실행) 고치기 전 → 후 (Codex, p50 / p99, ms):

| 장면 | 전체 프레임 | 스크립트 (물리 쪽 합계) | 그린 프레임마다 물리 스텝 (p50 / p99) | 게임 시간 ÷ 실제 시간 |
|---|---|---|---|---|
| ① 공 120개 멈춘 판 | 16.6 / 25.6 → **2.2 / 4.3** | 6.8 / 10.1 → **0.9 / 1.6** | 2 / 3 → 0 / 1 | 1.00 → 1.00 |
| ② ① + 입구 대기 16개 | **104.7 / 109.0** → **2.3 / 4.5** | **12.3** / 13.6 → **0.9 / 1.5** | **8 / 8** → 0 / 1 | **0.64** → **1.00** |
| ③ 75턴 합체 많은 턴 | 8.1 / 26.9 → **2.4 / 5.6** | 5.9 / 9.1 → **0.8 / 4.0** | 1 / 3 → 0 / 1 | 1.00 → 1.00 |

- **원인 (측정으로 확인)**: 물리 한 스텝 (120Hz)의 예산은 8.33ms다. 고치기 전 스크립트만 ① 6.8ms (닿은 쌍 찾기 `flush` p99 9.7ms), ② 12.3ms (기다리는 공 자리 찾기 p99 6.9ms + `flush` 7.5ms)였다. ②에서 예산을 넘자 엔진이 밀린 스텝을 한 프레임에 최대 8번까지 몰아 돌려 프레임이 105ms (약 10fps)가 되고, 그래도 따라잡지 못해 게임이 실제 시간의 0.64배로 느려졌다. 판이 차서 입구에서 공이 기다릴 때만 생기므로 사용자 관찰 ("화면을 채울 때쯤 많이 느려진다")과 맞는다. Claude가 코드만 보고 가장 유력하다고 본 기다리는 공 탐색은 예산을 넘기는 마지막 몫이었고, 늘 도는 닿은 쌍 찾기도 그만큼 비쌌다
- 고친 것: ① 닿은 쌍 찾기 — 문자열 칸 키 → `Vector2i`, 칸 크기를 판의 실제 최대 반지름으로, 이웃 칸을 앞쪽 5칸만 (쌍마다 한 번), 공 값을 배열에 한 번 모아 쓰기, `ReactionRules.can_react()` (사전 없이 `classify() != NONE`과 같은 판정, 모든 색·레벨 조합 테스트), 점유율을 반응마다 다시 세지 않고 더하고 빼기, 쌍 키를 정수로 ② 기다리는 공·입구 경고·턴 생성 — 판의 공을 프레임마다 한 번 모으고 (겹친 목록 없앰), 공마다 입구 줄에서 막는 구간을 계산해 (중력·반지름별로 같은 프레임 안에서 재사용) 180곳을 공 전부와 비교하던 것을 구간 확인으로 ③ 반응 대기 판정 — 잠금이 없으면 바로 끝, JELLY는 색·레벨 묶음에서만 짝을 찾는다 ④ 유령 해제 — 공 목록을 프레임에 한 번
- 같은 결과: JELLY 기준 해시 `ce7054b6…` 그대로 (그림 켠·끈 같음), 자동 플레이 20시드 (#119 조건)의 판 길이·점수·합체·생성·FINAL MOVE·매 턴 기록이 20/20 같다. 고친 함수 넷의 고치기 전·후 같음 테스트 4개. 막는 구간 계산은 경계에서 반올림이 다를 수 있지만 해시·20판에서 차이가 없었다
- 목표 대조: 전체 프레임 p99 16.7ms 이하·실제 시간과 같은 빠르기는 세 장면 모두 맞다. 물리 한 스텝 p99 4ms 이하는 ①② 맞고 (3.3 / 3.2ms), ③은 엔진 모니터 값이 8.8ms로 나왔다. 같은 장면의 전체 프레임 p99가 5.6ms, 스텝 수 p99가 1이라 모니터가 여러 스텝 값을 묶어 되풀이한 것으로 보인다 (Codex). 합체가 몰리는 프레임의 Jolt 한 스텝 시간은 확인하지 못한 채 남긴다
- Debug 빌드 창: 전체 프레임 p99 ① 4.2 / ② 4.3 / ③ 6.1ms, 게임 ÷ 실제 시간 1.00
- 측정기: Debug 빌드·편집기에서 `--full-board-performance --performance-output=<절대 JSON 경로>` (사용자 인수)로 장면 ①~③을 실제 창에서 잰다 (`scripts/platform/FullBoardPerformanceMeasurement.gd`, Release에서는 꺼짐). 그리기 호출은 공 120개에서 약 310~365로 줄이지 않았다
- Claude 검수 (diff, 재실행 없음): `can_react()`가 `classify()`의 모든 갈래와 같은지, 앞쪽 5칸이 모든 쌍을 한 번씩 보는지, 막는 구간이 열린 구간 (경계는 비어 있음)으로 원래 `<` 비교와 같은지, 기다리는 공을 놓은 뒤 구간을 다시 계산하는지 확인했다. 남은 것: `_scan_geometric_contacts()` 안쪽 블록 들여쓰기가 한 단계 깊다 (동작 문제 없음, 다음에 그 함수를 고칠 때 정리)

### 12-ONE.15 미리보기를 판과 같은 크기로 (#122)
사용자 (2026-10-31): NEXT에 큰 노랑·작은 노랑, THEN에 작은 젤리 셋이 보이는 스크린샷과 함께 "이렇게 나오는데 L1, L2 만 들어온다고?" → Claude 설명 (큰 노랑이 L2, 작은 노랑이 L1. 미리보기는 칸에 맞춰 최대 2배로 키우고, THEN은 다시 0.6배) → 시안 A "미리보기를 판 위와 같은 크기로 고정" 선택, **"A로 해줘. NEXT도 같은 크기로"** (THEN도 NEXT와 같은 크기 — 흐림은 그대로)

- 지금: `Hud._render_preview()`가 한 묶음을 `PREVIEW_REGION_SIZE` (480×180)에 맞춰 `preview_scale = min(2.0, 맞춤 배율)`로 키운다. 공 2개면 2배, 5개면 약 1.5배라 같은 L1도 턴마다 크기가 다르고, NEXT의 L2 (반지름 40 × 2배)가 판 위 L4 (반지름 85)와 비슷하게 보인다. THEN은 `UI.tscn`의 `ThenPreview` 노드가 다시 0.6배·알파 0.5다 (#26, §11.10 큐[1] "작고 흐리게")
- **바꿀 것**:
  1. NEXT·THEN 미리보기 젤리가 화면에서 **판 위 같은 레벨 젤리와 같은 크기**로 보인다. 배율은 판의 화면 투영 (`_projected_board_rect()`) 너비 ÷ `board_size`로 정하고, 창 크기·비율이 바뀌면 다시 계산한다. 공 개수와 상관없이 같은 레벨은 늘 같은 크기다
  2. THEN도 NEXT와 같은 크기 (`ThenPreview` 0.6배 → 1.0). 흐림 (알파 0.5)은 그대로 (사용자 결정)
  3. 한 줄이 칸보다 길면 먼저 젤리 사이 간격을 줄이고 (최소 0), 그래도 넘치면 **크기는 그대로** 두고 이웃끼리 같은 만큼 겹쳐 놓는다 (앞 젤리가 위). 배율을 줄이지 않는다
     - 어림 (가로 1080 기준, 판 배율 약 1.04): L1 지름 약 52, L2 약 83. NEXT 칸 (480)에는 L2 5개까지 들어간다. THEN 칸 (약 370)에는 L1 5개 (약 330)는 들어가고, L2가 2개 이상 섞이면 넘친다 (턴당 5개 이상일 때 약 8%)
  4. 칸 안 세로 위치, `×n` 표시, 새 색 반짝임, NEXT·THEN 글자는 그대로
- 그대로 두는 것: 미리보기 개수 (5개까지)·`×n` 규칙, 미리보기 젤리 그림 (`setup_jelly_preview()`), 판·규칙·물리·생성
- 확인: 판 위 몸통과 미리보기 몸통의 화면 지름 (픽셀)을 재서 차이 5% 이내 (젤리가 멈춰 있을 때, 두 비율). JELLY 기준 해시 그대로 (그림만 바뀜)

**#122 결과 — 병합** ([PR #121](https://github.com/jeongmo-dot/gravity_orb/pull/121) `6469966`, 2026-10-31): `Hud`의 미리보기 배율을 `preview_scale_for_width()` = 판 투영 너비 ÷ `board_size`로 고정 (`PREVIEW_REGION_SIZE` 삭제). 간격은 `PREVIEW_GAP` × 배율, 칸 (NEXT·THEN 칸 너비)이 모자라면 `(칸 너비 − 지름 합) ÷ (개수 − 1)`로 줄이고 음수면 같은 양으로 겹친다. `ThenPreview` 0.6배 삭제 (알파 0.5 그대로). 창 크기가 바뀌면 저장해 둔 묶음을 다시 그린다 (새 색 반짝임은 다시 나지 않음). 화면 지름 (캡처 `66`, 멈춘 상태, Codex):

| 화면비 | L1 판 / NEXT / THEN | L2 판 / NEXT / THEN | 차이 |
|---|---|---|---|
| 540×960 | 51.551 / 51.551 / 51.551px | 82.482 / 82.482 / 82.482px | 0% |
| 540×1170 | 51.551 / 51.551 / 51.551px | 82.482 / 82.482 / 82.482px | 0% |

- JELLY 기준 해시 `ce7054b6…` 그대로, 래퍼 306/306, Debug 빌드 (Codex). 새 캡처 `66`~`70` (판과 나란히, NEXT 1·2·5개, THEN L2 5개 겹침)
- Claude 검수 (diff, 캡처 `66`·`70` 직접 확인, 재실행 없음): `66`에서 판 위 노랑 L1·파랑 L2와 NEXT·THEN의 같은 레벨이 같은 크기이고 THEN만 흐리다. `70`에서 THEN의 L2 5개가 줄지 않고 고르게 겹치며 칸 안에 있다. 겹침 순서는 명세 ("앞 젤리가 위")와 달리 뒤 젤리가 위다 — 일정하고 칸 안이라 받아들인다

### 12-ONE.16 공 늘어나는 간격 5턴 → 10턴 (#123)
사용자 (2026-10-31): **"그리고 들어오는 공의 수가 늘어나는 턴 기준도 5턴이 아니라 10턴 단위로 바꿔줘"**

- `spawn_count_ramp_turns` 5 → **10**. `spawn_count_per_turn` 1, `spawn_count_max` 0 (상한 없음)은 그대로다. 턴당 들어오는 공 = 1 + ⌊(턴 − 1) ÷ 10⌋

| 턴 | #119 (5턴마다) | **#123 (10턴마다)** | 그때까지 누적 (#123) |
|---|---|---|---|
| 1~5 | 1 | 1 | 5 |
| 6~10 | 2 | 1 | 10 |
| 11~20 | 3~4 | 2 | 30 |
| 41~50 | 9~10 | 5 | 150 |
| 71~80 | 15~16 | 8 | 360 |
| 91~100 | 19~20 | 10 | 550 |

- #119는 턴당 15~18개가 들어오는 72~87턴에 판이 끝났다 (봇 20판 평균 79.6턴). 10턴마다면 같은 턴에 절반쯤 들어오므로 판이 길어진다 — #119 (약 80턴)와 #118 (약 340턴) 사이로 본다. 입구 한 줄의 L1 한계 (19개)는 181턴에 닿는다
- 그대로 두는 것: 시작 배치 (4색 L1), 색 해금 (30·60턴), 크기 (L1 90%·L2 10%), 미리보기, 물리, 규칙·점수, 대폭발 (#120은 이 뒤에 잰다)

**측정**:
1. 자동 플레이 20시드 (#119와 같은 조건): #118 (50턴마다)·#119 (5턴마다)·#123 (10턴마다)을 나란히. 게임 오버 수, 게임 오버까지 턴 (평균·최소·최대), 점수, 턴당 합체, 게임 오버 때 턴당 들어오는 공 수, 들어온 공 총수, FINAL MOVE 횟수·성공, 1.5초 강제 안정 비율, 최대 관통, 판 밖 이탈, 판에 공이 가장 많을 때의 공 수
2. 새 JELLY 기준 해시 (시드 `1085050`이 7가지 사건을 다 지나지 않으면 새 시드). 두 자리 `×n` 캡처 (`65_jelly_preview_double_digit`)는 턴당 10개 이상인 턴 (91턴 이후)으로 옮긴다. 두 비율 전체 캡처 (마지막에)

**#123 결과 — 병합** ([PR #122](https://github.com/jeongmo-dot/gravity_orb/pull/122) `3336886`, 2026-10-31): `spawn_count_ramp_turns` 10. 자동 플레이 20시드 (시드 101~120, 같은 방향 순서·물리·400턴 상한, Codex):

| | #118 (50턴마다) | #119 (5턴마다) | **#123 (10턴마다)** |
|---|---|---|---|
| 게임 오버 | 17/20 | 20/20 | **20/20** |
| 게임 오버까지 턴 (평균 / 최소 / 최대) | 337 / 290 / 394 | 79.6 / 72 / 87 | **111.1 / 99 / 124** |
| 점수 (게임 오버 판 평균) | 456,640 | 604,802 | **374,038** |
| 턴당 합체 | 3.53 | 6.59 | **4.85** |
| 게임 오버 턴의 턴당 생성 수 (평균 / 최소 / 최대) | 7.3 / 6 / 8 | 16.4 / 15 / 18 | **11.6 / 10 / 13** |
| 한 판에 들어온 공 (평균) | 약 1,392 (계산) | 661 | **668** |
| FINAL MOVE (횟수 / 성공) | 20 / 3 (15%) | 21 / 1 (4.8%) | **22 / 2 (9.1%)** |
| 1.5초 강제 안정 | 98.4% | 96.2% | 96.5% |
| 최대 관통 (턴 끝) | 38.3px | 25.4px | 20.4px |
| 판 밖 이탈 | 0 | 0 | 0 |
| 판에 공이 가장 많을 때 (시드 평균 / 최대) | 102 / 126개 | 118 / 133개 | 110 / 130개 |

- 판 길이 약 80 → 111턴 (+40%). 판이 끝나는 때는 턴당 10~13개가 들어오는 99~124턴이다. 한 판에 들어오는 공 수는 #119와 거의 같다 (661 → 668) — 판이 감당하는 총량은 비슷하고, 천천히 늘어나는 만큼 오래 간다
- 점수는 세 규칙 중 가장 낮다 (37.4만). 턴당 합체가 6.59 → 4.85로 줄어 콤보 배수가 덜 붙는다. #119는 한 턴에 많이 들어와 합체가 몰렸다
- JELLY 기준 해시 `ce7054b6…` 그대로 — 회귀 장면 (`test_jelly_regression`)은 판을 비우고 젤리를 직접 놓아 7가지 사건을 만들므로 생성 램프와 무관하다 (Claude 코드 확인). CLASSIC 단계 진행 해시는 `d0e0a894…`로 바뀜 (레거시). 래퍼 306/306, Debug 빌드 (Codex)
- 캡처 `65_jelly_preview_double_digit`은 91턴 (턴당 10개, `×10`)으로 옮겼다 (Codex 두 비율 확인)
- Claude 검수 (diff·회신, 재실행 없음): 값 한 줄과 테스트 경계값 (1·10·11·20·21·50·51·100·101턴 → 1/1/2/2/3/5/6/10/11), 캡처 턴만 바뀌었다

### 12-ONE.17 같은 방향으로는 밀 수 없게 (#124)
사용자 (2026-10-31): **"그리고 방향 입력 할 때 이전에 입력한 방향을 그대로 유지는 못하게 막아줘."**

- 지금: `allow_same_direction_swipe` true (§11.1 "기본 허용"). 지금 중력과 같은 방향으로 밀면 중력은 그대로이고 새 공만 들어오며 턴이 넘어간다
- **바꿀 것**:
  1. `allow_same_direction_swipe` true → **false**. 이미 있는 판정 (`TurnManager.on_swipe()` — 지금 중력과 같은 방향이면 잠그지 않고 무시)을 쓴다. 턴은 넘어가지 않고 다른 방향 입력을 기다린다
  2. 비교 기준은 **지금 중력 방향**이다. 첫 턴은 시작 중력이 아래라 아래로 밀 수 없다 (Claude 결정 — 시작 배치가 이미 바닥에 놓여 있다). FINAL MOVE의 한 번도 같은 규칙이다
  3. 입력 안내 (`TurnInputIndicator`): 입력을 기다리는 동안 **지금 중력 방향의 화살표와 막힘 표시는 그리지 않는다** — 고를 수 있는 세 방향만 보인다 (Claude 결정). 같은 방향으로 밀었을 때 새 소리·연출은 넣지 않는다 (무시만)
  4. 막힘 경고 계산 (`blocked_spawn_directions()`·`warning_changed`)은 그대로 네 방향을 계산한다 (표시만 3번처럼)
  5. 봇·측정: 자동 플레이 방향 순서 (`tests/spike/run_jolt_3d_measurement.gd` `DIRECTION_PATTERN` 아래·오른·위·왼·아래·왼·위·오른)는 첫 수 "아래"가 시작 중력과 같아 막힌다 → 차례의 방향이 지금 중력과 같으면 순서의 다음 방향을 쓴다 (모든 판 같은 규칙). R·G·L 전략 봇은 지금 방향을 후보에서 뺀다
- 영향: 매 턴 중력을 바꿔야 하므로 같은 쪽으로 계속 쌓는 수가 없어진다. 판 길이·합체가 달라질 수 있다 → 측정
- 그대로 두는 것: 스와이프 판정 (4방향·거리·우세 비율), 반대 방향 곧장·90° 대각선 (#118), 생성·규칙·점수·물리, 그림·연출

**측정**:
1. 자동 플레이 20시드 (위 5번 순서 규칙): #123 결과와 나란히 (§12-ONE.16 측정 1과 같은 항목)
2. 새 JELLY 기준 해시 (회귀 경로에 같은 방향 입력이 있으면 바꾸고 7가지 사건을 다시 지나는지 확인). 캡처: 입력 대기 화면 (지금 중력 방향 화살표 없음) 두 비율, 두 비율 전체 캡처 (마지막에)

**#124 결과 — 병합** ([PR #123](https://github.com/jeongmo-dot/gravity_orb/pull/123) `99240c2`, 2026-10-31): `allow_same_direction_swipe` false. 판정은 기존 `TurnManager.on_swipe()` 그대로 (지금 중력과 같으면 잠그지 않고 무시 — 턴·중력·생성·미리보기·신호 그대로). `TurnInputIndicator.is_direction_selectable()`로 입력 대기 중 지금 방향 화살표·막힘 표시를 그리지 않는다 (처리 중 화면은 그대로). `InputRouter.swipe`는 `TurnManager`만 받으므로 무시된 입력에는 소리·연출이 없다 (Claude 확인). 봇: 순서 봇은 차례 방향부터 순서를 훑어 첫 다른 방향, 전략 봇 (R·G·L)은 세 방향만 후보. 자동 플레이 20시드 (시드 101~120, 400턴 상한, Codex):

| | #123 (같은 방향 허용) | **#124 (막힘)** |
|---|---|---|
| 게임 오버 | 20/20 | **20/20** |
| 게임 오버까지 턴 (평균 / 최소 / 최대) | 111.1 / 99 / 124 | **112.8 / 102 / 129** |
| 점수 (게임 오버 판 평균) | 374,038 | **414,217** |
| 턴당 합체 | 4.85 | **4.90** |
| 게임 오버 턴의 턴당 생성 수 | 11.6 | 11.7 |
| FINAL MOVE (횟수 / 성공) | 22 / 2 (9.1%) | 22 / 2 (9.1%) |
| 1.5초 강제 안정 | 96.5% | 97.3% |
| 최대 관통 (턴 끝) | 20.4px | 31.6px |
| 판 밖 이탈 | 0 | 0 |
| 판에 공이 가장 많을 때 (시드 평균 / 최대) | 110 / 130개 | 114 / 128개 |

- 봇 기준으로는 거의 같다 (판 +1.7턴, 점수 +11%). 순서 봇은 원래 같은 방향을 거의 두지 않았다 (방향 순서가 모두 90° 꺾기, 첫 수만 시작 중력과 같음). 사람의 "같은 방향으로 버티기"가 막히는 효과는 봇 수치에 드러나지 않는다 — 수동 확인으로 본다. 같은 방향 입력 수는 순서 봇 20판·전략 봇 표본 모두 0
- 최대 관통 20.4 → 31.6px은 #118 (38.3px) 범위 안이라 그대로 둔다
- 새 JELLY 기준 해시 `935908ce…` (해시 입력에 `allow_same_direction_swipe`를 넣음, 7가지 사건 그대로, 그림 켠·끈 같음). 과거 궤적을 비교하는 Jolt 장기 테스트 둘은 테스트 안에서만 허용 (true)으로 두고 되돌린다. 래퍼 308/308, Debug 빌드 (Codex)
- Claude 검수 (diff, 캡처 `31_turn_input_ready` 직접 확인, 재실행 없음): 중력 오른쪽에서 오른쪽 화살표가 없고 위·왼쪽과 막힌 아래 (빨간 X)만 보인다

### 12-ONE.18 위에 턴 수·막힘 글자 삭제·랭킹은 턴 (#125)
사용자 (2026-10-31): **"상단에 턴 수도 넣어주고 랭킹에도 최고 턴 값 기록해줘"**, 미리보기 칸 위 빨간 "↑ ← → 막힘" 글자 스크린샷과 함께 **"그리고 이 막힘 표시는 없애줘"**, 랭킹 FINAL MOVE 열 스크린샷과 함께 **"랭킹에서 final move 는 빼고 턴 수 넣어줘"**

- 지금 (가로 1080 기준 좌표, `Hud.hud_layout()`):
  - 위 줄은 소리 버튼 (왼쪽 24~144) · SCORE 판 (가운데 300~780) · BEST 판 (오른쪽 820~1056)이다. 그 아래 줄에는 DANGER (왼쪽, 위험할 때만)·배수·콤보 (가운데)·MAX COMBO (오른쪽)가 있다. 턴 수는 화면 어디에도 없다
  - 미리보기 칸 맨 위의 빨간 글자 판 (`BlockedPanel`·`BlockedLabel`, #52)이 다음 묶음이 막히는 방향을 "↑ ← → 막힘"으로 적는다 (`Hud._on_warning_changed()`). 같은 정보는 판 둘레의 빨간 화살표·✕ (`TurnInputIndicator`)로도 보인다
  - 랭킹 JELLY 열은 순위·점수·최대 콤보·FINAL MOVE (성공 횟수)·날짜다 (`RankingPanel._refresh()`). 기록에는 턴 수 (`turns` = 게임 오버 때 `turn_index`, FINAL MOVE 한 번 포함)가 이미 저장되어 있다 (`SaveStore._ranking_entry()`, #97부터)
- **바꿀 것**:
  1. **위 줄에 턴 판**: 소리 버튼과 SCORE 판 사이에 BEST 판과 같은 모양의 작은 판 (`TurnPanel`)을 둔다. 제목은 `TURN`, 그 아래에 숫자.
     - 위치와 크기는 `hud_layout()`의 `turn_panel`·`turn_title`·`turn` 키로 정한다. 가로는 소리 버튼 오른쪽 끝 + 12부터 SCORE 판 왼쪽 끝 − 12까지 (가로 1080이면 156~288, 폭 132). 세로는 SCORE·BEST 판과 같은 줄 (위 `top`, 높이 150)
     - 판·제목·숫자의 글꼴과 색은 BEST와 같다. 숫자는 `_fit_numeric_label()`로 판 안에 맞춘다 (BEST와 같은 최대 40·최소 18)
     - 다른 HUD 요소는 움직이지 않는다
  2. **숫자는 지금 턴 번호**:
     - 입력을 기다리는 동안은 이제 둘 턴 (`turn_index + 1`)을 보인다
     - 공이 움직이는 동안과 게임 오버 뒤에는 방금 둔 턴 (`turn_index`)을 보인다. 시작 정착 중에는 1이다
     - 그래서 첫 화면은 1이고, 숫자는 다음 입력을 받을 수 있게 될 때 1씩 오른다
     - 생성 램프 (§12-ONE.16 "1~10턴 1개")와 NEXT 미리보기가 같은 번호를 쓴다. 게임 오버 때의 숫자는 랭킹에 저장되는 턴 수와 같다. FINAL MOVE의 한 번도 한 턴으로 센다
     - 숫자가 바뀔 때 연출 (튀기·반짝임·소리)은 넣지 않는다
  3. **막힘 글자 판 삭제**:
     - 지울 것: `BlockedPanel`·`BlockedLabel` 노드, `hud_layout()`의 `blocked_panel`·`blocked` 키, `_on_warning_changed()`의 글자 처리
     - 미리보기 칸의 NEXT·THEN 위치는 그대로 둔다 (칸 위쪽이 빈다)
     - 판 둘레의 빨간 화살표·✕ (`TurnInputIndicator`), `board.set_warning_directions()`, `blocked_spawn_directions()`·`warning_changed` 계산, FINAL MOVE 안내는 그대로다
  4. **랭킹의 FINAL MOVE 열을 턴으로**:
     - 열 제목 `FINAL MOVE` → `턴`. 값은 기록의 `turns`
     - 저장 형식은 그대로다. `final_moves`도 계속 저장하고, 표에만 보이지 않는다
     - 다른 열, 정렬 (점수 순), 10개 제한, 강조는 그대로다
- 그대로 두는 것: SCORE·BEST·MAX COMBO·DANGER·배수·콤보·소리 버튼의 위치와 모양, 결과 화면 (FINAL MOVE 줄 포함), 시작 화면, 저장 파일 형식, 규칙·물리·생성
- 확인:
  1. 테스트 (기본값에서):
     - 턴 숫자: 시작 1 → 입력하면 1 → 공이 멈추고 입력을 기다리면 2 → …. FINAL MOVE의 대기·성공·실패에서도 맞다. 게임 오버 때 숫자 = 랭킹 `turns`. 다시 시작하면 1
     - 막힌 방향이 있을 때도 `BlockedPanel`·`BlockedLabel`이 없다. 판 둘레의 막힘 표시는 그대로다
     - 랭킹 열 제목이 `턴`이고 값이 `turns`다. `FINAL MOVE` 글자는 없다
  2. JELLY 기준 해시 그대로 (그림과 글자만 바뀜)
  3. 실제 창 캡처, 두 비율 (마지막은 두 비율 전체 캡처):
     - 위 줄: 턴 1·점수 0
     - 위 줄: 세 자리 턴 (100턴 이상)과 일곱 자리 점수를 함께. 겹침·잘림 없음
     - 막힌 방향이 있는 입력 대기: 글자 판은 없고 판 둘레 빨간 표시는 있음
     - 랭킹: 턴 열에 기록

**#125 결과 — 병합** ([PR #125](https://github.com/jeongmo-dot/gravity_orb/pull/125) `aa355bd`, 2026-10-31):
- 턴 판: `UI.tscn`에 `TurnPanel`·`TurnTitleLabel`·`TurnLabel` (BEST와 같은 `HudPanel`·`HudDisplaySecondary`·`HudDisplayBold`). `hud_layout()`가 소리 버튼 끝 + 12 ~ SCORE 판 시작 − 12로 `turn_panel`을 계산한다 (1080 기준 156~288, 위 24~174)
- 숫자: `Hud.turn_number_for_state()`. `turn_index` ≤ 0이면 1, 입력 대기면 `turn_index + 1`, 그 밖에는 `turn_index`. `TurnManager.state_changed`마다 다시 그린다 (연출 없음). 다시 시작은 장면을 새로 불러오므로 (`Main.restart()`) 늘 1부터다 (Claude 확인)
- 막힘 글자 판: `BlockedPanel`·`BlockedLabel`, 레이아웃 키, `_on_warning_changed()`·`_direction_symbol()`을 지웠다. `board.set_warning_directions()`·`TurnInputIndicator`는 그대로
- 랭킹: 열 제목 `턴`, 값 `record["turns"]`. 저장 형식 그대로
- JELLY 기준 해시 `5e00b1f7…` 그대로, 래퍼 310/310, Debug 빌드 (Codex). 새 캡처 `71_jelly_turn_hud_three_digit` (TURN 125·SCORE 1234567·BEST 9876543)
- Claude 검수 (diff, 캡처 `71`·`30` (540×1170)·`02`·`65` 직접 확인, 재실행 없음):
  - `71`: 소리·TURN·SCORE·BEST가 한 줄에서 겹치거나 잘리지 않는다
  - `30`: 미리보기 칸 위 글자 판이 없고, 판 아래 빨간 ✕·화살표는 있다
  - `02`: 열 제목 `턴`, 값 84·61
  - 캡처 장면만의 불일치 (게임에는 영향 없음): `65` (NEXT·THEN `×10`)는 미리보기만 91턴으로 꾸며 TURN이 1이다. `71`은 TURN 125인데 NEXT가 1개다. 캡처를 다시 손볼 때 장면의 `turn_index`를 미리보기와 맞춘다

### 12-ONE.19 들어오는 수량을 L1 기준으로 (L2는 2개 또는 3개분)·최대 5 (#126)
사용자 (2026-10-31): **"공이 들어올 때 L1 공이면 1개로 취급, L2 공이면 2개나 3개로 취급해서 수량 계산해줘"**, 이어서 **"그리고 공 수량 최대값은 5개를 맥스로 해줘"**

- 지금 (`Spawner._draw_batch()`): 턴의 수량 `spawn_count_for_turn()` (1 + ⌊(턴 − 1) ÷ 10⌋)만큼 젤리를 뽑는다. 젤리마다 레벨을 `spawn_level_weights` (L1 0.9·L2 0.1)로 따로 정한다. 그래서 L2가 섞이면 같은 수량이라도 들어오는 덩치가 커진다
  - 크기: L1 반지름 25, L2 40 (넓이 2.56배, 부피 4.1배). JELLY 질량 (`jelly_mass_for_level()`)은 L2 = L1 × 2
  - 지금 1턴부터 L2가 10% 섞인다. 그래서 한 턴에 들어오는 L1 환산량은 평균 수량 × 1.1 (L2 = 2로 셀 때) 또는 × 1.2 (L2 = 3으로 셀 때)이다
- **바꿀 것**:
  1. 새 설정 `spawn_level_costs` (PackedInt32Array, 인덱스 0 = L1): 레벨별로 수량을 몇 개분 쓰는지. 값이 없거나 1보다 작으면 1로 본다. **[1, 1]이면 지금과 똑같다**
  2. 턴의 수량 `spawn_count_for_turn()`을 **L1 환산 예산**으로 쓴다. 예산이 남아 있는 동안 젤리를 하나씩 뽑는다
     - 레벨: 남은 예산 안에 드는 (비용 ≤ 남은 예산) 레벨만 후보로 하고, `spawn_level_weights`를 그 후보끼리 다시 나눈 확률로 뽑는다
     - 뽑은 레벨의 비용만큼 예산을 줄인다. L1 비용이 1이므로 예산은 늘 정확히 0에서 끝난다
     - 색·위치 뽑기, 해금 턴 첫 젤리의 새 색, 묶음 안 순서는 지금 그대로
  3. 결과 (L2 = 2개분일 때): 1~10턴 (수량 1)은 L1만 들어온다. L2는 11턴부터 들어온다. 수량 2 → L1 둘 또는 L2 하나, 수량 3 → L1 셋 또는 L1 하나 + L2 하나. L2 = 3개분이면 L2는 21턴부터 들어온다
  4. 미리보기: NEXT·THEN은 위 규칙으로 뽑은 묶음을 그대로 보인다. `×n`은 지금처럼 **젤리 개수**다 (L1 환산 수량이 아님). 예: 91턴 수량 10에 L2 하나 → 젤리 9개, `×9`
  5. `sync_next_batch_size()` (디버그 생성 수 바꾸기·캡처용)도 같은 규칙을 쓴다. 묶음의 비용 합이 새 예산보다 크면 끝에서부터 빼서 예산 이하로 맞춘다. 모자라면 위 규칙으로 더 뽑아 채운다
  6. **수량 최대 5**: `spawn_count_max` 0 (상한 없음) → **5**. 수량 (L1 환산 예산)은 1~10턴 1, 11~20턴 2 … 41턴부터 늘 5다. 젤리 개수는 5 이하 (L2가 섞이면 더 적다). 기존 `spawn_count_for_turn()`의 상한 처리를 그대로 쓴다
- 영향 (어림, 큰 수량에서): 한 턴 젤리 수 ≈ 수량 ÷ 1.1 (2개분) / ÷ 1.2 (3개분). 젤리 질량으로 보면 들어오는 양이 지금보다 약 9% / 17% 줄어 판이 조금 길어진다. 초반 (2개분 10턴·3개분 20턴)에는 L2가 들어오지 않는다
- **위험 (상한 5)**: 지금 판은 턴당 약 9개 (L1 환산 약 10)가 들어오는 88턴 무렵 끝난다. #118 (50턴마다 +1)도 턴당 6~8개일 때 끝났다 (약 340턴). 상한 5에서는 들어오는 양이 합체로 줄어드는 양보다 적을 수 있어 **판이 끝나지 않을 수 있다** (#56에서 상한 3을 없앤 까닭). 색 해금 (60턴에 6색)만으로 끝나는지 잰다
- 그대로 두는 것: 수량 램프 (10턴마다 +1), `spawn_level_weights` (0.9·0.1), 시작 배치 (4색 L1), 색 해금 (30·60턴), 생성 위치·입구 대기·FINAL MOVE·게임 오버, 규칙·점수·물리, 그림·연출

**측정** (`origin/main` 위, 네 경우 모두 같은 코드에서 `spawn_count_max`·`spawn_level_costs`만 바꿔서. 턴 상한은 **600턴** — 그때까지 안 끝난 판은 따로 센다):

| 이름 | `spawn_count_max` | `spawn_level_costs` |
|---|---|---|
| **B** (지금 main) | 0 (상한 없음) | [1, 1] |
| **M0** | 5 | [1, 1] |
| **M2** (기본 후보) | 5 | [1, 2] |
| **M3** | 5 | [1, 3] |

1. 자동 플레이 20시드 (시드 101~120, §12-ONE.17과 같은 조건, 600턴 상한): **B / M0 / M2 / M3**을 나란히. 게임 오버 수, 게임 오버까지 턴 (평균·최소·최대), 점수, 턴당 합체, 대폭발 (레벨별), 한 판에 들어온 젤리 수, 그중 L2 비율, 게임 오버 턴의 젤리 수와 L1 환산 수량, FINAL MOVE 횟수·성공, 1.5초 강제 안정, 최대 관통, 판 밖 이탈, 판에 공이 가장 많을 때의 공 수
2. 전략 봇 R·G·L-합체 × 20 (시드 1~20, §12-ONE.13과 같은 조건, 600턴 상한): B·M0·M2·M3. 턴·점수·실력 비 (L÷R 길이 / 점수)·같은 시드 L 우세·대폭발
3. 테스트: 상한 5에서 41턴 이후 수량 5 (`spawn_count_for_turn()` 경계 40·41·100·500턴 → 4·5·5·5), [1, 1]에서 지금과 같은 묶음 (같은 시드·같은 레벨·색), [1, 2]·[1, 3]에서 묶음 비용 합 = 수량, 남은 예산보다 비싼 레벨이 나오지 않음, 수량 1인 턴은 L1만, 해금 턴 첫 젤리 새 색 그대로, `×n` = 젤리 개수, `sync_next_batch_size()`로 줄이고 늘릴 때도 비용 합 = 수량
4. JELLY 기준 해시: 회귀 장면이 생성 묶음을 쓰지 않으면 그대로 (`5e00b1f7…`). 바뀌면 이유와 새 해시
5. 캡처: L2가 섞인 NEXT (예: 수량 3에 L1 + L2), 두 비율 전체 캡처 (마지막에)
- 기본값은 **M2** (`spawn_count_max` 5, `spawn_level_costs` [1, 2])로 둔다 (상한 5는 사용자, [1, 2]는 Claude — JELLY 질량 규칙 L2 = L1 × 2와 같다). 결과를 보고 사용자와 2·3을 정한다. 600턴 안에 판이 거의 끝나지 않으면 그 사실도 함께 보고한다. 병합은 그 뒤에 한다

**#126 결과 — 병합, M2 채택** ([PR #126](https://github.com/jeongmo-dot/gravity_orb/pull/126) `919ce0e`, 2026-10-31):
- 결정 (2026-10-31 사용자): **L2 = 2개분 (M2)**. `spawn_count_max` 5, `spawn_level_costs` [1, 2]
- 구현: `GameConfig.spawn_cost_for_level()` (없거나 1 미만이면 1). `Spawner._draw_level_for_budget()`이 남은 예산보다 비싼 레벨의 가중치를 0으로 두고 뽑는다. 모든 레벨이 예산 안에 들면 원래 가중치를 그대로 써서 [1, 1]은 예전 RNG 순서와 같다. `_draw_batch()`·`sync_next_batch_size()`는 예산이 0이 될 때까지 뽑고, 넘치면 끝에서 뺀다 (`_batch_cost()`)
- 자동 플레이 20시드 (시드 101~120, 600턴 상한, Codex):

| 항목 | B (0, [1, 1]) | M0 (5, [1, 1]) | **M2 (5, [1, 2])** | M3 (5, [1, 3]) |
|---|---:|---:|---:|---:|
| 게임 오버 / 600턴 미완료 | 20 / 0 | 20 / 0 | 20 / 0 | 20 / 0 |
| 게임 오버 턴 평균 (최소~최대) | 87.85 (80~98) | 120.80 (90~148) | **130.05 (96~166)** | 135.45 (104~165) |
| 점수 평균 | 90,588 | 117,777 | **107,291** | 65,575 |
| 턴당 합체 | 3.63 | 3.32 | 3.11 | 3.09 |
| 대폭발 (모두 L6) | 18 | 40 | 38 | 37 |
| 판당 들어온 젤리 / L2 비율 | 425.5 / 10.0% | 502.0 / 10.0% | 508.9 / 7.7% | 517.2 / 5.6% |
| FINAL MOVE 성공 / 발생 | 3 / 23 | 4 / 24 | 5 / 25 | 4 / 24 |
| 1.5초 강제 안정 | 95.8% | 94.1% | 93.7% | 95.1% |
| 최대 관통 (턴 끝) | 23.6px | 23.6px | 39.4px | 27.7px |
| 판 밖 이탈 | 0 | 0 | 0 | 0 |
| 판에 공이 가장 많을 때 (평균 / 최대) | 105.3 / 115 | 97.5 / 108 | 100.1 / 114 | 95.9 / 110 |

- 전략 봇 R·G·L-합체 × 20 (시드 1~20, 600턴 상한, 모두 게임 오버, Codex): L÷R 길이 / 점수 B 1.14 / 2.60, M0 1.43 / 2.70, **M2 1.46 / 2.02**, M3 1.30 / 1.66. 같은 시드 L 우세 (길이 / 점수) B 92.5% / 75%, M0 95% / 85%, M2 85% / 70%, M3 80% / 65%
- 판단 (Claude):
  - 상한 5의 위험 (판이 끝나지 않음)은 나타나지 않았다. 네 경우 80판 모두 166턴 안에 끝났다
  - M2는 판이 B보다 약 1.5배 길고, 자동 플레이 점수 평균은 B보다 높다. 실력 비 (길이)가 네 경우 중 가장 크다. JELLY 질량 규칙 L2 = L1 × 2와 같다
  - M3은 L2가 5.6%로 줄어 점수가 크게 떨어지고 (평균 6.6만), 실력 비도 줄었다
- 그 밖 (Codex): JELLY 기준 해시 `5e00b1f7…` 그대로, 래퍼 314/314, Debug 빌드. 장기 물리 테스트 (`test_jolt_integration.gd`)는 시드 101이 120턴 안에 끝난다는 가정이 깨져 240턴 또는 게임 오버까지로 바꿨다. 캡처 `65_jelly_preview_double_digit` → `65_jelly_preview_budget_mix` (TURN 21, NEXT L1 + L2). `71`은 미리보기를 125턴 예산에 맞췄다 (§12-ONE.18의 캡처 불일치 해소)
- Claude 검수 (diff, 캡처 `65`·`71` (540×1170) 직접 확인, 재실행 없음):
  - `65`: TURN 21, NEXT L1 + L2 (비용 3, 젤리 2개), THEN L1 3개
  - `71`: TURN 125, NEXT 젤리 4개 (L2 하나, 비용 5), THEN L1 5개
- 남은 것:
  - M2 최대 관통 39.4px는 지금까지 가장 컸던 #118의 38.3px보다 조금 크다 (20판 중 한 순간, 물리는 그대로). 판이 길어진 만큼 지켜본다
  - 한 턴 젤리가 5개를 넘지 않으므로 미리보기 `×n` (`MAX_PREVIEW_COUNT` 5를 넘을 때만 보임)은 실제 게임에서 보이지 않는다

### 12-ONE.20 합쳐지는 과정이 보이게 (#127)
사용자 (2026-10-31): **"공과 공이 합쳐질 때 너무 순식간에 합쳐지는 느낌이야. 합쳐지는 과정이 눈에 보였으면 좋겠어"**

- 지금 (`CollisionResolver.flush()`): 같은 색 두 젤리가 닿은 **그 물리 프레임 (1/120초)** 에 둘 다 `remove_orb()`로 지우고 결과를 `spawn_orb()`로 만든다. 젤리 몸이 상대 쪽으로 움직이는 장면이 없다
  - 같은 레벨 `L + L`: 두 젤리가 사라지고 중점에 `L+1`이 **처음부터 다 큰 크기**로 나타난다 (게임에서 `Board3D.orb_progressive_growth_enabled`는 false라 키움 없음)
  - 흡수 `L + (L−1)`: 작은 쪽이 사라지고, 그 자리에서 빛 덩어리 (`JellyAbsorptionTrail`, 0.24초 — 젤리 몸이 아님)가 큰 쪽으로 미끄러진다. 큰 쪽 반지름은 레벨이 오를 때만 0.10초 (`Orb3D.JELLY_ABSORPTION_GROWTH_DURATION`) 동안 커진다. 레벨이 그대로면 (크기 = 레벨 반지름, §12-JE.9) 크기가 전혀 변하지 않는다
  - 결과의 반응 (부풀기 1.0 → 1.06 → 1.0 0.18초·별가루·소리·점수·충격파·색 효과)도 닿는 순간 한꺼번에 일어난다
  - 그래서 "닿음 → 결과"가 한 프레임에 끝나 보인다 (사용자 관찰과 맞다)
- **바꿀 것** (JELLY만):
  1. 합체를 **닿음 → 과정 → 완성** 세 단계로 나눈다. 새 설정 `jelly_merge_duration` (float, 초) = 과정 길이 T. **0이면 지금과 똑같다** (기준 해시 그대로)
  2. **닿음** (지금 반응을 정하는 그 순간): 규칙 판정 (`ReactionRules.classify()`)은 지금처럼 이때 한다. 두 젤리는 이때부터 완성까지 **다른 어떤 반응 (합체·흡수·대폭발)에도 끼지 않는다**
  3. **과정** (T 동안):
     - 흡수 `L + (L−1)`: 먹는 쪽은 보통 물리 구슬 그대로다 (계속 움직임). 먹히는 쪽은 **물리를 끄고 (충돌 없음) 그림만** 남아, 먹는 쪽의 **지금 위치**로 끌려가며 작아진다. 레벨이 오르면 먹는 쪽 반지름 (물리·그림 함께)이 T 동안 이전 → 새 반지름으로 커진다
     - 같은 레벨 `L + L`: 결과 구슬 (`L+1` 질량·레벨)을 닿는 순간 **중점**에 만든다. 반지름 (물리·그림 함께)은 `R[L]`에서 시작해 T 동안 `R[L+1]`로 커진다. 원래 두 젤리는 물리를 끄고 그림만 남아 결과의 지금 위치로 끌려가며 작아진다 (가운데에서 하나로 녹아드는 모양)
     - L7 + L7 (`MAX_CLEAR`): 두 젤리 모두 그림만 남아 중점으로 끌려가며 작아진다. 결과 구슬은 없다
     - 끌려가는 그림: 진행 `p = 경과 ÷ T`. 위치 `lerp(시작, 목표의 지금 위치, p²)` (처음엔 천천히, 끝에 쏙), 크기 배율 `lerp(1, 0.2, p²)`, 끝나면 지운다. 끌려가는 방향으로 `1 + 0.25p`, 옆으로 `1 − 0.15p` 늘어난다 (말랑하게 빨려 듦). 몸통·얼굴·배 속 젤리에 같은 배율. **결과 (먹는 쪽) 뒤에** 그려 먹혀 들어가며 가려지게 한다
     - 커지는 반지름: `lerp(시작, 끝, smoothstep(p))`. 매 프레임 그린 반지름 = 물리 반지름 (§12-JE.9·#110 "작아지지 않게" 그대로)
     - 먹히는 쪽은 충돌이 없어 이웃이 그 자리로 들어오며 겹쳐 보일 수 있다 — 허용한다 (겹침은 #110에서 의도로 둔 것). 빈틈은 생기지 않는다
  4. **완성** (T 뒤): 지금 닿는 순간에 하던 일을 모두 이때 한다 — `reaction_applied`·콤보·점수·점수 팝업·소리·부풀기 (1.0 → 1.06 → 1.0)·별가루·충격파 (`apply_shockwave`)·색 효과·L7 반짝임·잭팟. 위치는 결과의 지금 위치 (`MAX_CLEAR`는 중점)
  5. **연쇄**: 결과의 반응 잠금 (`chain_reaction_delay` 0.2초)은 **닿는 순간부터** 센다. T ≥ 0.2이면 결과는 완성 직후 다음 합체를 할 수 있다 (연쇄 한 단계 ≈ T). 과정 중에는 2번 규칙으로 잠겨 있다
  6. **턴 끝**: 진행 중인 합체가 있으면 안정으로 보지 않는다. 1.5초 상한 (`max_settle_time`)에 걸려도 **진행 중인 합체는 완성까지 진행한 뒤** 턴을 끝낸다 (상한 뒤에는 새 합체를 시작하지 않는다). 입력을 기다리는 판에 반쯤 합쳐진 젤리가 남지 않는다. 다시 시작·게임 오버 때는 진행 중인 그림을 지운다
  7. 흡수 빛 덩어리 (`JellyAbsorptionTrail`)는 **지운다** — 젤리 몸 자체가 끌려가므로 겹친다. 흡수 성장 0.10초 (`JELLY_ABSORPTION_GROWTH_DURATION`)는 T로 바뀐다 (T = 0일 때만 지금처럼)
- 수치: `jelly_merge_duration` **0.3초 후보** (지금은 사실상 0 + 부풀기 0.18초. 120Hz에서 36프레임). 사용자가 해 보고 빠르다·느리다 하면 이 값만 바꾼다
- 그대로 두는 것: 규칙 (누가 누구와·결과 레벨·질량·위치 규칙 — 같은 레벨은 중점, 흡수는 큰 쪽 자리)·점수 식·콤보 배수, 대폭발 (다른 색 L6, 지금처럼 바로), 생성·입구 대기·FINAL MOVE·게임 오버 판정, `chain_reaction_delay` 값, 젤리 그림 (셰이더·얼굴·말랑함), 다른 연출, CLASSIC·BLITZ·SLIME

**측정** (`origin/main` 위):
1. JELLY 기준 해시: `jelly_merge_duration` 0에서 `5e00b1f7…` 그대로. 0.3에서는 새 해시와 바뀐 이유
2. 자동 플레이 20시드 (시드 101~120, §12-ONE.19와 같은 조건, 600턴 상한): **0 (지금) / 0.3**을 나란히. 게임 오버 수, 게임 오버까지 턴 (평균·최소·최대), 점수, 턴당 합체, 대폭발, 평균 턴 시간, 1.5초 강제 안정 비율, **합체 때문에 턴 끝이 늦어진 턴 비율과 늦어진 시간 (평균·최대)**, 한 턴 최대 연쇄, 동시에 진행 중인 합체 최대 수, 최대 관통, 판 밖 이탈, 판에 공이 가장 많을 때의 공 수
3. 테스트: 닿은 뒤 T 동안 두 젤리가 다른 반응에 끼지 않음, `reaction_applied`가 완성 때 한 번만, 먹히는 쪽 충돌 없음, 커지는 동안 매 프레임 그린 반지름 = 물리 반지름, 끌려가는 그림이 끝난 뒤 남지 않음 (노드 수), 안정·1.5초 상한 모두 진행 중 합체가 완성된 뒤 턴 끝, 상한 뒤 새 합체 없음, T = 0이면 지금과 같은 결과, `MAX_CLEAR` 과정 뒤 잭팟, 다시 시작 때 그림 정리
4. 성능: 꽉 찬 판 (§12-ONE.14 조건)과 동시 합체가 많은 장면의 프레임 시간 전·후
5. 캡처 (**실제 창에서도**): 같은 레벨 (L2 + L2 → L3)·흡수 (L3 + L2, 레벨 그대로)·흡수로 레벨 오름 (L3 질량 6 + L2 → L4) 각각 과정 0·25·50·75·100% 연속 캡처, 두 비율. 마지막에 전체 캡처
- 0.3은 Claude 후보 값이다. 캡처와 플레이로 사용자가 정한다

**중간 리뷰** (2026-10-31, Codex 부분완료 회신과 커밋 전 변경 기준. Claude 재실행 없음):
1. **[버그] 안정 경로가 진행 중 합체를 남긴 채 턴을 끝낼 수 있다.** `TurnManager._physics_process()` 안정 분기는 `sweep_resting_contacts() > 0`일 때만 턴을 이어 간다. 그런데 `flush()`가 돌려주는 값은 **완성된** 반응 수라서, sweep이 새 과정을 **시작만** 하면 0이 나오고 바로 `_on_settled()`가 불린다. 입력 대기 판에 반쯤 합쳐진 젤리가 남고 점수·콤보가 입력 대기 중에 나온다 (위 6번 위반)
   - 고칠 것: 안정 분기에서 sweep 뒤 `active_jelly_merge_count() > 0`이면 `_stable_time = 0`으로 되돌리고 `return` (지금 `sweep > 0`과 같은 처리)
   - 테스트: proximity scan을 끄고 sweep에서만 잡히는 같은 레벨 쌍을 둔 안정 판 → 과정이 끝난 뒤에 턴이 끝나고, `reaction_applied`가 `_on_settled()`보다 먼저 온다
2. **[측정 추가] 상한 뒤로 미뤄지는 합체.** 상한 뒤 `_accepting_new_jelly_merges = false`는 다음 턴 `_begin_settle()`까지 이어진다. 그래서 상한 뒤에 생긴 합체 가능 쌍 (예: 과정이 끝난 결과가 같은 레벨 이웃과 닿음)은 입력 대기 내내 붙은 채 있다가 다음 턴이 시작되면 합쳐진다. 지금 (T = 0)은 상한 sweep이 바로 합친다
   - 20시드 측정 (T = 0·0.3 둘 다)에 더한다: 입력 대기가 시작될 때 합체 가능한 쌍 (proximity 판정과 같은 기준)이 닿아 있는 턴 수·비율, 그런 쌍 수 (평균·최대), 상한 뒤 건너뛰어 다음 턴으로 미뤄진 합체 수
   - 규칙은 지금대로 두고 숫자를 보고 Claude가 정한다
3. **[테스트 보강]** 측정 3번 중 빠진 것: 안정·1.5초 상한 두 경로 모두 진행 중 합체가 완성된 뒤 턴 끝 (`TurnManager` 수준), 상한 뒤 새 합체 없음, `MAX_CLEAR` 과정 뒤 잭팟, 다시 시작 때 끌려가던 그림 노드가 남지 않음, 흡수에서 먹히는 쪽 충돌 꺼짐, 커지는 동안 **매 프레임** 그린 반지름 = 물리 반지름 (같은 레벨·흡수 레벨 상승 둘 다. 지금은 중간 한 점만). T = 0.3 해시도 상수로 고정
4. **[캡처] 실제 게임 모양으로 다시 찍는다.** `_capture_jelly_merge_process_case()`는 두 젤리를 반지름과 상관없이 ±75에 둬서 서로 떨어져 있다 (L2 + L2는 70, L3 + L2는 50 떨어짐). 실제로는 닿은 상태에서 시작하므로 끌려가는 거리가 캡처보다 짧다
   - 중심 거리 = 두 반지름의 합 (닿은 상태)으로 두고 다시 찍는다
   - 앞 장면의 점수 팝업·별가루·콤보 표시가 다음 장면 0%에 남아 있다. 장면마다 효과가 다 끝난 뒤 (또는 지운 뒤) 찍는다
- 1~4와 회신에 남은 측정 2종 (20시드 0/0.3, 성능)을 마치면 커밋·push·PR

**#127 결과 — 병합** ([PR #127](https://github.com/jeongmo-dot/gravity_orb/pull/127) `953459e`, 2026-11-01):
- 구현:
  - 닿음: `CollisionResolver._start_delayed_jelly_merge()`. 먹히는 쪽은 `Board3D.detach_orb_for_merge_visual()` (물리를 끄고 `_orbs`에서 뺌). 결과는 `_merge_reserved`로 예약하고 반응 잠금을 시작한다. 흡수는 먹는 쪽 물리 구슬을 그대로 쓴다 (새 구슬로 바꾸지 않음)
  - 과정: 매 `flush()`의 `_advance_active_jelly_merges()`가 진행하고 `Orb3D.update_merge_visual()`로 끌려가는 그림을 그린다. `Orb3D.set_jelly_mass()`에 성장 시간·smoothstep 인자
  - 완성: `_complete_active_jelly_merge()` — `finish_radius_growth()`·`apply_shockwave()`·`reaction_applied`
  - `TurnManager`: 안정 경로는 sweep 뒤 진행 중 합체가 있으면 계속한다 (중간 리뷰 1). 상한 경로는 새 합체를 막고 진행 중 합체가 끝날 때까지 기다린다. 다시 시작 때 `cancel_active_jelly_merges()`
  - `JellyAbsorptionTrail` 삭제
- 해시: T = 0 `5e00b1f7…` 그대로. T = 0.3 `ee67b19c…` (흡수에서 먹는 쪽이 새 stable-id 구슬로 바뀌지 않고, 완성 시점이 늦어짐). 렌더링 켬/끔 같음
- 자동 플레이 20시드 (시드 101~120, 600턴 상한, Codex):

| 항목 | T = 0 | **T = 0.3** |
|---|---:|---:|
| 게임 오버 / 600턴 미완료 | 20 / 0 | 20 / 0 |
| 게임 오버 턴 평균 (최소~최대) | 130.05 (96~166) | **139.10 (114~184)** |
| 점수 평균 (최소~최대) | 107,291 (18,653~388,398) | 92,665 (35,917~212,005) |
| 턴당 합체 / 대폭발 | 3.11 / 38 | 3.23 / 48 |
| 평균 턴 시간 | 1.498초 | 1.537초 |
| 1.5초 강제 안정 | 93.7% | 96.3% |
| 합체 때문에 늦어진 턴 (지연 평균 / 최대) | 0% | 21.4% (0.146 / 0.300초) |
| 한 턴 최대 연쇄 / 동시 진행 최대 | 14 / — | 14 / 8 |
| 입력 대기 때 닿은 합체 가능 쌍이 있던 턴 (쌍 평균 / 최대) | 0.8% (1.0 / 1) | 3.0% (1.07 / 3) |
| 상한 뒤 다음 턴으로 미뤄진 합체 | 0 | 97 (입력 대기 2,762턴 중) |
| 최대 관통 (턴 끝) / 판 밖 이탈 | 39.4px / 0 | 20.7px / 0 |
| 판에 공이 가장 많을 때 (평균 / 최대) | 100.1 / 114 | 97.1 / 109 |

- 성능 (실제 창 540×960, 프레임 p50 / p99 / max ms, Codex): 정지 120개 3.37 / 4.64 / 5.30 → 3.42 / 4.77 / 5.25, 정지 120개 + 입구 대기 16 3.64 / 5.23 / 5.65 → 3.66 / 5.23 / 5.84, 동시 합체 75개 3.00 / 7.24 / 11.37 → 3.05 / 6.84 / 10.08. 차이 없음
- 테스트 (Codex): 래퍼 317/317. 같은 레벨·흡수 레벨 상승 36프레임 동안 매 프레임 그림 = 물리 반지름, 먹히는 쪽 충돌 꺼짐, 완성 때 반응 한 번, `MAX_CLEAR` 뒤 잭팟, 취소 때 노드 정리, `TurnManager` 안정 sweep·상한 두 경로 모두 완성 뒤 턴 끝, 상한 뒤 새 합체 없음
- Claude 검수 (diff, 캡처 `72`~`86` 두 비율 직접 확인, 재실행 없음): 닿은 상태에서 시작한다. 같은 레벨은 중점 결과가 커지고 두 젤리가 그 뒤로 들어간다. 흡수는 작은 쪽이 늘어나며 작아져 큰 쪽 뒤로 들어가고, 레벨이 오를 때만 큰 쪽이 커진다. 점수·콤보·별가루·팝업은 100%에서만 나온다. 앞 장면 잔상 없음
- 판단 (Claude):
  - 상한 뒤 합체를 다음 턴으로 미루는 규칙은 그대로 둔다. 입력 대기 판에 닿은 같은 젤리가 남는 턴이 0.8% → 3.0%로 는다 (봇 한 판에 약 1번 → 약 4번). 상한 뒤에도 과정을 시작하면 턴이 연쇄만큼 길어지고 (최대 14연쇄), 상한 뒤 바로 합치면 그 합체만 과정이 안 보인다. 플레이에서 거슬리면 다시 정한다
  - 판이 약 9턴 길어지고 평균 점수가 14% 줄었다 (최고 점수 판은 줄고 최저 점수 판은 늘어 폭이 좁아짐). 규칙·점수 식은 그대로다
  - 최대 관통이 39.4 → 20.7px로 줄었다. #126에서 지켜보던 항목은 닫는다
- 남은 것:
  - T = 0.3 해시는 렌더링 무관만 검사하고 상수로 고정하지 않았다 (출력만). 다음 규칙·물리 항목에서 함께 고정한다
  - 0.3초는 후보다. 사용자가 해 보고 정한다

### 12-ONE.21 레벨을 L10까지 잘게 (L10 = 지금 L7 크기)·다른 색 대폭발은 L10끼리만·L10 터치 소폭발 (#128)
사용자 (2026-11-01):
1. **"같은 색 L7 은 대폭발 유지, 다른 색의 경우 L7의 경우만 유지."**
2. **"L2 부터 L7의 단계를 더욱 세분화 L10 까지 늘리는 대신 L10 의 크기를 현재 L7 사이즈로"**
3. **"L10 이 되면 해당 젤리를 터치해서 소폭발을 할 수 있게 해줘"**
- Claude 질문에 대한 답 (2026-11-01): 1번의 L7은 새 체계의 꼭대기 **L10**이다. L10까지 드는 양은 **"둘 다 재 보고 정하기"** (아래 A·B)

**지금**:
- L1~L7 (`orb_max_level` 7). 반지름 `level_radii` 25·40·60·85·100·120·140. JELLY 질량 `jelly_mass_for_level(L)` = 2^(L−1) (L7 = L1 64개분), `jelly_level_for_mass(m)` = ⌊log₂ m⌋ + 1, 배 속 젤리 `Orb3D._jelly_fill_fraction_for_mass()` = (m − 2^(L−1)) ÷ 2^(L−1)
- 같은 색·레벨 차 ≤ 1 → 합체·흡수 (질량 합, 상한 L7 질량). 같은 색 L7+L7 → 잭팟 (`MAX_CLEAR`). 다른 색·같은 레벨·L6 이상 → 대폭발 (`jelly_blast_min_level` 6)
- 레벨 수 7에 묶인 것: `level_scores` (2·4·…·128 = 질량 × 2), `blast_push_radius_by_level` (7칸), `gravity_level_scale` 0.05 (L7 = L1 × 1.3), `shock_level_scale` 0.3 (L7 = × 2.8), 그림·연출의 레벨 숫자 (`JellyOrbArt` `level >= 7`·`level < 7`·`clampi(level, 1, 7)`·`safe_level == 7`·밝기 `LEVEL_LIGHTEN_AMOUNT × 레벨`, `FeedbackDirector` `level >= 6` 등)

**바꿀 것** (JELLY만):
1. **레벨 10단계**: `orb_max_level` 7 → **10**. L1은 그대로 (반지름 25, 질량 1), L10 반지름은 **140** (지금 L7)
2. **레벨별 질량을 표로**: 새 필드 `jelly_level_masses` (PackedFloat32Array, 인덱스 0 = L1)
   - `jelly_mass_for_level(L)` = 표 값. 표 길이가 `orb_max_level`과 다르면 지금 식 2^(L−1)
   - `jelly_level_for_mass(m)` = 표 값 ≤ m (오차 1e-4)인 가장 큰 레벨 (1~`orb_max_level`)
   - 배 속 젤리 = (m − 질량[L]) ÷ (질량[L+1] − 질량[L]). L10은 0 (상한)
3. **두 변형** — 같은 코드에서 값 묶음만 다르다. 측정 도구에서 고를 수 있게 한다:

| | L1 | L2 | L3 | L4 | L5 | L6 | L7 | L8 | L9 | L10 |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| **A** 질량 (L1 몇 개분) | 1 | 2 | 4 | 8 | 16 | 32 | 64 | 128 | 256 | 512 |
| **A** 반지름 | 25 | 40 | 47 | 55 | 64 | 75 | 88 | 102 | 120 | 140 |
| **A** 점수 | 2 | 4 | 8 | 16 | 32 | 64 | 128 | 256 | 512 | 1024 |
| **B** 질량 | 1 | 2 | 3 | 5 | 7 | 11 | 17 | 27 | 42 | 64 |
| **B** 반지름 | 25 | 40 | 52 | 68 | 80 | 92 | 102 | 115 | 128 | 140 |
| **B** 점수 | 2 | 4 | 6 | 10 | 14 | 22 | 34 | 54 | 84 | 128 |
| 지금 (참고) 질량 / 반지름 | 1 / 25 | 2 / 40 | 4 / 60 | 8 / 85 | 16 / 100 | 32 / 120 | 64 / 140 | | | |

   - **A (한 단계마다 2배)**: 규칙이 지금과 같다 — 같은 레벨 둘 → 한 단계 위, `L + (L−1)` → 레벨 그대로·배 속 절반. L10 = L1 512개분 (지금 L7의 8배). 반지름은 L2 40 → L10 140 등비 (단계마다 × 1.17)
   - **B (L10 = 지금 L7과 같은 양)**: L10 = L1 64개분. 질량은 L2 2 → L10 64 등비 (단계마다 약 × 1.54)를 정수로 반올림했다. 같은 레벨 둘 → 한 단계 위 + 배 속 약 절반 (47~75%, L1+L1만 딱 L2). `L + (L−1)` → **한 단계 위** (L2+L1 ~ L9+L8 모두 표로 확인). 반지름은 지금 크기-질량 곡선 (log₂ 질량에서 지금 반지름 사이 선형 보간) 위에 둬서 같은 질량이면 지금과 같은 크기다
   - 점수 `level_scores` = 질량 × 2 (지금과 같은 관계)
   - 기본값은 **B** (Claude 추천 — A는 한 판에 들어오는 양이 L1 약 550~600개분이고 4~6색으로 나뉘어 L10을 거의 만들 수 없다). 최종은 결과를 보고 사용자가 고른다
4. **꼭대기 규칙** (규칙 코드는 그대로, 값만):
   - 같은 색 L10+L10 → 잭팟 (`MAX_CLEAR` 그대로: 둘 다 사라짐, 점수 `score_for_level(10) × max_merge_bonus_factor`, 충격파 × `shock_jackpot_scale`)
   - 다른 색 L10+L10 → 대폭발: `jelly_blast_min_level` 6 → **10**. 다른 색 L9 이하는 반응 없음
   - 같은 색 L10 + L9 → L10이 먹는다 (질량 상한이라 크기 그대로) — 지금 L7 + L6과 같다
   - `blast_push_radius_by_level` 10칸: [0, 0, 0, 0.3, 0.55, 1, 1, 1, 1, 1] (JELLY는 L10 = 판 전체만 쓴다)
   - 터질 듯한 얼굴 `><`은 L10 미만에만 나오므로 판에 나오지 않는다 (#120 J7과 같음). L10은 MAX 얼굴
5. **레벨에 따라 커지는 값은 L10 = 지금 L7**:
   - `gravity_level_scale` 0.05 → **0.0333** (0.3 ÷ 9, L10 = L1 × 1.3)
   - `shock_level_scale` 0.3 → **0.2** (L10 = × 2.8)
   - 그림: 레벨에 비례하는 값 (밝기 `LEVEL_LIGHTEN_AMOUNT × 레벨` 등)은 L1 = 지금 L1, L10 = 지금 L7, 사이는 고르게
   - 꼭대기를 뜻하는 7 (`is_max`, MAX 맥동, 미리보기 텍스처 크기, 터질 듯한 얼굴 제외 등)은 `orb_max_level`로 바꾼다
   - 그 밖에 레벨 숫자로 정한 그림·연출 기준 (`FeedbackDirector` `level >= 6` 등)은 **같은 반지름 이상인 첫 새 레벨**로 바꾼다. 바꾼 곳 전부를 회신에 표로 적는다
   - 결과 화면 `L10 MAX`, HUD·미리보기의 레벨 표시는 `orb_max_level`을 따라 저절로 바뀐다
6. **L10 터치 소폭발** (새 기능):
   - 언제: 입력 대기 (`WAITING_INPUT`, FINAL MOVE 대기 포함). 누를 때와 뗄 때 모두 입력 대기여야 한다. 판이 움직이는 동안은 안 된다
   - 무엇을: 판의 **L10 젤리 하나** (색 상관없음). 입구 대기·유령·합체 진행 중인 젤리는 제외
   - 터치 판정: 누름 → 뗌 이동이 `swipe_min_distance` (80px) 미만이면 터치다 (지금은 아무 일도 안 함). 뗀 자리를 판 평면 좌표로 바꿔, 중심까지 거리 ≤ 반지름 + `jelly_tap_blast_touch_margin` (새 필드 **16**, 판 좌표 px)인 L10 중 가장 가까운 것. 없으면 아무 일도 없다. 스와이프·키보드는 그대로
   - 효과: 그 L10이 사라지고 (질량째 없어짐) 주변 젤리를 바깥으로 밀어낸다. 식은 범위 < 1인 대폭발과 같다 (§7.7 #62: 반경 R 안만 `Δv = blast_speed × lerp(1, blast_far_factor, d ÷ R)`). R = `jelly_tap_blast_radius_factor` (새 필드 **0.3**) × `board_size` = 288px (예전 L4 대폭발 "주변만"과 같은 범위)
   - 점수: `score_for_level(10) × jelly_tap_blast_score_factor` (새 필드 **1.0**) — A 1,024 · B 128. 콤보·위험 배수를 적용한다. 잭팟 (× 5)보다 작게 두어 "둘을 모아 잭팟·대폭발"과 "하나를 바로 쓰기" 사이에 선택이 생기게 한다
   - **턴을 쓰지 않는다**: 턴 수·생성·중력 그대로, `turn_started`·`turn_finished`를 내지 않는다. 터진 뒤 판이 다시 안정될 때까지 (`SIMULATING` — 안정·1.5초 상한·진행 중 합체 규칙 그대로) 생긴 합체를 처리하고 입력 대기로 돌아온다
   - 콤보: 소폭발에서 1로 새로 센다 (이어지는 합체는 2, 3 …). 다음 스와이프에서는 지금처럼 0부터
   - FINAL MOVE 대기는 그대로 남는다 (소폭발로 입구가 비어도 다음 스와이프가 FINAL MOVE다). 소폭발 뒤에는 게임 오버 판정을 하지 않는다 (생성이 없으므로). 경고 방향 (`_update_warnings()`)은 다시 계산한다
   - 연출: 기존 대폭발 연출 (§12-F 히트스톱·흔들림·섬광·파편·소리, 점수 팝업)을 **젤리 하나분·세기 절반**으로 쓴다. 새 연출 없음, 고리 모양 금지. 터치할 수 있다는 표시는 새로 넣지 않는다 (L10은 MAX 얼굴·맥동이 있다)
   - 반응 종류는 새로 하나 둔다 (이름은 Codex — 예: `TAP_BLAST`). 점수·연출·콤보는 지금 반응 경로 (`reaction_applied` → `TurnManager.on_reaction()`)를 탄다
7. 저장: 기록의 `max_level`은 예전 기록 그대로 둔다 (예전 L7이 그때 꼭대기). 사용자 저장 파일은 건드리지 않는다. 예전 기록 표시가 어색한 곳이 있으면 고치지 말고 회신에 적는다

- 그대로 두는 것: 생성 (L1·L2, `spawn_level_weights` 0.9·0.1, 비용 [1, 2] — 두 변형 모두 L2 = 질량 2, 램프·상한 5), 흡수 판정 "같은 색·레벨 차 ≤ 1", `jelly_merge_duration` 0.3·과정 규칙, 색 효과, 물리 (위 5번 두 값 빼고), FINAL MOVE·게임 오버, 랭킹 기준 (턴), 다른 연출, 다른 모드 (레거시 — 깨지는 테스트는 회신에)
- 위험:
  - 다른 색 대폭발을 꼭대기끼리만으로 하는 것은 #120 J7과 같은 조건이다. 그때 봇 120판 동안 대폭발 0번, 실력 비 (L÷R) 길이 1.02 / 점수 1.13이었다 (§12-ONE.13). B는 꼭대기가 지금 L7과 같은 양이라 비슷할 것으로 보고, A는 L10을 거의 못 만들어 0에 가까울 것으로 본다. 소폭발이 그 자리를 얼마나 채우는지 본다
  - A: 큰 젤리가 질량에 비해 작아 (A의 L7 = 질량 64인데 반지름 88) 판이 늦게 찬다. 판이 길어져 600턴 안에 안 끝날 수 있고, 판에 공이 더 많아질 수 있다 (성능)
  - B: 흡수 범위가 질량으로 보면 좁아진다 (지금은 절반 이상이면 먹는다 → B는 약 0.6~0.7 이상, L2가 L1을 먹을 때만 0.5). 합체가 줄어 판이 빨리 찰 수 있다. 대신 흡수·합체마다 레벨이 올라 레벨업이 잦다

**측정** (`origin/main` 위, 600턴 상한 — 안 끝난 판은 따로 센다):

| 이름 | 레벨 | 봇의 소폭발 |
|---|---|---|
| **M** (지금 main 값) | L7, 다른 색 L6부터 대폭발 | — |
| **A0** / **A1** | A, 다른 색 L10끼리만 | 쓰지 않음 / 쓴다 |
| **B0** / **B1** | B, 다른 색 L10끼리만 | 쓰지 않음 / 쓴다 |

- 봇이 소폭발을 "쓴다": 입력 대기 때 L10이 있으면 스와이프하기 전에 터뜨린다. 여러 개면 가장 오래된 것 (`stable_spawn_id`가 작은 것)부터 하나씩, 판이 안정되면 다시 보고 남아 있으면 또 쓴다
- M은 새 코드에 지금 `default_config.tres` 값을 넣어 돌린다
1. 자동 플레이 20시드 (시드 101~120, §12-ONE.20과 같은 조건): M / A0 / A1 / B0 / B1. 게임 오버 수, 게임 오버까지 턴 (평균·최소·최대), 점수 (평균·최소·최대), 턴당 합체, **턴당 레벨업** (레벨이 오른 합체·흡수 수), **레벨별 생성 수** (L3 이상), 판당 최고 레벨 분포, 잭팟, 대폭발, 소폭발, 평균 턴 시간, 1.5초 강제 안정, 최대 관통, 판 밖 이탈, 판에 공이 가장 많을 때 (평균·최대)
2. 전략 봇 R·G·L-합체 × 20 (시드 1~20, §12-ONE.19와 같은 조건): M / A1 / B1. 턴·점수 중앙값, 실력 비 (L÷R 길이 / 점수), 같은 시드 L 우세, 대폭발·잭팟·소폭발 수. G의 반응 쌍 계산은 새 규칙을 따른다
3. 성능: 판에 공이 가장 많을 때가 지금 최대 (114개)를 넘는 변형이 있으면, 그 수로 꽉 찬 판의 실제 창 프레임 시간 (§12-ONE.14 조건, p50·p99·max)
4. 테스트:
   - 질량 표 (A·B 각각): 같은 레벨 둘 → 한 단계 위 (L1~L9), `L + (L−1)` → A는 레벨 그대로·B는 한 단계 위, 질량 상한 L10, 배 속 비율, 표 길이가 다르면 2^(L−1)
   - 꼭대기: 같은 색 L10+L10 잭팟, 다른 색 L10+L10 대폭발, 다른 색 L9+L9 반응 없음, 같은 색 L10+L9 → L10 그대로
   - 소폭발: 입력 대기의 L10만 (L9·입구 대기·유령·`SIMULATING` 중·잠김 중 거절), 80px 미만만 터치 (80px 이상은 스와이프), 여백 16 안·밖, 턴 수·생성·중력 그대로, 끝나면 입력 대기, 점수·콤보 (1부터), FINAL MOVE 대기 유지
   - 해시: M 값에서 JELLY 기준 해시 `ee67b19c…` (§12-ONE.20 T = 0.3) 그대로. 새 기본값 (B, T = 0.3) 해시와 함께 **상수로 고정**한다 (#127에서 남은 일). A 해시는 출력
5. 캡처 (두 비율, 실제 창 포함): A·B 각각 같은 색 L1~L10 크기 한 줄, L10 소폭발 0·50·100%, 다른 색 L10+L10 대폭발 순간, 같은 색 L10+L10 잭팟 순간, 결과 화면 `L10 MAX`. 마지막에 전체 캡처
- 기본값은 B로 두고 결과를 보고한다. A·B와 그 밖의 값 (소폭발 반경·점수 등)은 결과를 보고 사용자와 정한 뒤 병합한다

**#128 1차 결과** ([PR #128](https://github.com/jeongmo-dot/gravity_orb/pull/128) `5f7829e`, 2026-11-01 Claude 검수 — **병합 보류**): 명세대로 구현 (Claude가 diff와 캡처 `87~99`를 직접 확인, 재실행 없음). 래퍼 324/324, M 값 해시 `ee67b19c…` 그대로, 기본 B 해시 `5a525e46…` 상수 고정, A 해시 `06629bb3…` (Codex). 반응 이름 `TAP_BLAST`. 측정 (Codex, 시드 101~120, 600턴 상한):

| 봇 20판 (시드 101~120) | M (지금) | A (A0 = A1) | B (B0 = B1) |
|---|---|---|---|
| 게임 오버까지 턴 (평균 / 최소 / 최대) | 139.1 / 114 / 184 | **223.1 / 199 / 255** | **93.1 / 88 / 97** |
| 점수 (평균) | 92,665 | 127,577 | **24,406** |
| 턴당 합체 / 레벨업 | 3.23 / 2.15 | 3.65 / 2.42 | 2.53 / 2.53 |
| 최고 레벨 (판 수) | L6 19 · L7 1 | L7 18 · L8 2 | L7 4 · L8 15 · L9 1 |
| 잭팟 / 대폭발 / 소폭발 | 0 / 48 / 0 | **0 / 0 / 0** | **0 / 0 / 0** |
| 판의 공 최대 (평균 / 최대) | 97.1 / 109 | 126.8 / 137 | 103.0 / 113 |

| 전략 봇 (시드 1~20) | R / G / L-합체 턴 중앙값 | R / G / L-합체 점수 중앙값 | 실력 비 L÷R 길이 / 점수 | 같은 시드 L 우세 (길이 / 점수) | 대폭발 (R·G·L) |
|---|---|---|---|---|---|
| M | 117.5 / 124.5 / 144 | 55,853 / 68,532 / 107,606 | 1.23 / 1.93 | 82.5% / 70% | 24·36·58 |
| A1 | 196.5 / 208.5 / 233 | 118,631 / 101,758 / 137,610 | 1.19 / 1.16 | 100% / 70% | 0·0·0 |
| B1 | 91 / 92 / 95 | 25,350 / 20,393 / 26,406 | **1.04 / 1.04** | 87.5% / 60% | 0·0·0 |

- A·B 모두 봇이 L10을 한 번도 만들지 못했다 (자동 80판·전략 120판). 그래서 소폭발 0회 (A1 = A0, B1 = B0), 다른 색 대폭발·잭팟 0회 — #120 J7과 같은 상태 (§12-ONE.13)
- B가 짧은 이유 (Claude 분석): "레벨 차 ≤ 1" 흡수가 질량으로 보면 좁아졌다. 지금 L5 (질량 16)는 질량 8~63 (자기의 0.5~4배)을 먹지만, 같은 질량의 B L7 (17)은 11~41 (0.65~2.4배)만 먹는다. 중간 크기에서 합체가 막힌다 — 질량 16~17 생성 M L5 403회 vs B L7 79회 (턴당 0.145 vs 0.042). 대폭발이 없어진 것 (J7에서 판 26% 짧아짐)도 겹친다
- A가 긴 이유: 큰 젤리가 질량에 비해 작다 (A L7 = 질량 64·반지름 88). 질량 64 생성은 M 1회 vs A 116회지만, L10 (512)은 L8 (128) 2회가 최고
- 성능 (A, 실제 창): 정지 137개 프레임 p99 4.5ms, 합체 집중 p99 5.5ms, 실시간 비율 1.00 — 문제 없음
- 그림·연출 레벨 매핑 (Codex): 꼭대기 7 → `orb_max_level` (MAX 얼굴·맥동·미리보기), 밝기·눈 L1~L10 → 기존 L1~L7 범위에 고르게, 성운·약한 흔들림 L4 → L6 (반지름 92), 전면 섬광 L6 → L9 (128), 흔들림·합체 피치는 L10 = 기존 L7 상한. `CelestialOrbArt` 레거시 prewarm은 7 유지. 소폭발 연출은 L10 대폭발 연출 (섬광 포함)을 반경 0.3·세기 0.5로
- 캡처: 소폭발 `89~94`는 L10 하나만 놓고 찍어 주변이 밀리는 모습은 없다 (밀어내기는 테스트로 확인)
- 사용자 결정 (2026-11-01, 결과를 보고): **"B + 레벨 차 2까지 먹기로 재측정"**, 다른 색 대폭발 기준은 **"낮춘 기준도 같이 재기"** → 추가 요구 1

**추가 요구 1 — B 레벨표 + 레벨 차 2까지 흡수, 대폭발 기준 L8·L9·L10** (같은 브랜치·PR #128에서):
1. **흡수 레벨 차를 값으로**: 새 필드 `jelly_merge_level_gap` (int, 기본 **1** = 지금 동작). JELLY 같은 색 합체·흡수는 레벨 차 ≤ 이 값일 때. `ReactionRules._classify_jelly()`·`can_react()`의 `absi(level_a - level_b) <= 1`을 이 값으로 바꾼다. 1이면 지금과 같다 (M·B 해시 그대로)
   - 2일 때 (B 레벨표): `L + (L−2)` → 질량 합으로 레벨 그대로 또는 한 단계 위 (예: L4 5 + L2 2 = 7 → L5, L7 17 + L5 7 = 24 → L7·배 속 70%). 먹는 쪽은 지금처럼 레벨이 큰 쪽. 같은 색 L10 + L8 → L10 (질량 상한), L10 + L10 → 잭팟 그대로
   - 먹는 범위가 지금과 비슷해진다: B L7 (17)이 질량 7~63 (0.4~3.7배)을 먹는다 (지금 L5는 0.5~4배)
   - 다른 색에는 영향 없다 (대폭발은 같은 레벨끼리만)
   - 코드에서 레벨 차 1을 따로 쓰는 곳 (봇·전략 봇 G의 반응 쌍, 측정 도구 등)은 모두 이 필드를 따르게 하고 회신에 목록으로 적는다
2. **다른 색 대폭발 기준** `jelly_blast_min_level` 측정값 **8·9·10**. 어제 정한 #120 L6 (질량 32·반지름 120)과 같은 크기는 B의 L8 (27·115)과 L9 (42·128) 사이다. 대폭발 범위 `blast_push_radius_by_level`은 L8~L10 모두 1 (판 전체) 그대로, 점수 `(sA + sB) × 5` 그대로. 터질 듯한 얼굴 `><`은 지금처럼 기준 이상·L10 미만 (값을 따라 저절로). 대폭발 연출의 레벨 기준은 1차 매핑 그대로 (L8 대폭발은 섬광 없음, L9·L10은 섬광)
3. 그대로: B 레벨표·점수, 같은 색 L10 잭팟, L10 터치 소폭발 (L10만, 1차 값), 합체 과정 0.3초, 생성, 1차의 다른 값
4. 측정 (1차와 같은 조건·같은 코드 위). C = B 레벨표 + 레벨 차 2:

| 이름 | 흡수 레벨 차 | 다른 색 대폭발 | 봇의 소폭발 |
|---|---|---|---|
| M · B (1차) | 1 | M L6부터 · B L10 | — · 쓴다 |
| **C10-0** / **C10** | 2 | L10끼리만 | 쓰지 않음 / 쓴다 |
| **C9** | 2 | L9부터 | 쓴다 |
| **C8** | 2 | L8부터 | 쓴다 |

   1. 자동 플레이 20시드: C10-0·C10·C9·C8. M·B는 해시가 1차와 같으면 1차 숫자를 쓴다. 항목은 1차와 같고, 대폭발은 레벨별 (L8·L9·L10), **L10이 나온 판 수**와 소폭발 수를 더한다
   2. 전략 봇 R·G·L-합체 × 20 (시드 1~20): C10·C9·C8. M·B1은 1차 숫자. 항목은 1차와 같고 소폭발 수와 L10이 나온 판 수를 더한다
   3. 성능: 판의 공 최대가 137을 넘는 변형이 있으면 그 수로 실제 창 프레임 시간 (1차와 같은 장면)
   4. 테스트: `jelly_merge_level_gap` 1·2 판정 (같은 색 `L + (L−2)` 합체는 2에서만, `L + (L−3)`은 둘 다 반응 없음, 2에서 L10 + L8 → L10, L10 + L10 잭팟, 다른 색은 값과 상관없이 같음), M·B 해시 그대로, C10 해시 출력
   5. 캡처 (두 비율, 실제 창): 같은 색 L7이 L5를 먹는 과정 0·50·100% (C — 크기 차가 큰 쌍의 합체 과정 확인), 다른 색 L8+L8 대폭발 순간 (C8). 마지막에 전체 캡처
- 기본값은 1차 그대로 (B: 레벨 차 1, L10끼리만) 두고 결과를 보고한다. 최종 값 (B·C10·C9·C8, 그 밖의 값)은 결과를 보고 사용자와 정한 뒤 병합한다

**#128 2차 결과 — 추가 요구 1** ([PR #128](https://github.com/jeongmo-dot/gravity_orb/pull/128) `f641376`, 2026-11-01 Claude 검수): 새 필드 `jelly_merge_level_gap` (기본 1)을 `ReactionRules.can_react()`·`_classify_jelly()` 두 곳이 읽는다 (봇·전략 G·접촉 쌍 탐색은 `classify()`를 거쳐 따로 복사된 기준 없음 — **정정 2026-11-07**: 턴 대기 판정 `CollisionResolver._has_pending_jelly_reactions()`에 레벨 ±1·다른 색 같은 레벨이 따로 적혀 있었다, §12-ONE.26). 래퍼 326/326, M·B 해시 1차와 같음, C10 해시 `e6d80b50…` (Codex). 캡처 `100~102` (같은 색 L7이 L5를 먹는 과정 0·50·100%)·`103` (다른 색 L8+L8 대폭발, `><` 얼굴)은 Claude가 직접 확인 (재실행 없음). 측정 (Codex, 1차와 같은 조건 — M·B는 1차 숫자):

| 봇 20판 (시드 101~120) | M (지금) | B (1차) | C10-0 = C10 | C9 | **C8** |
|---|---|---|---|---|---|
| 게임 오버까지 턴 (평균 / 최소 / 최대) | 139.1 / 114 / 184 | 93.1 / 88 / 97 | 101.0 / 93 / 111 | 106.8 / 93 / 145 | **131.5 / 94 / 232** |
| 점수 (평균) | 92,665 | 24,406 | 40,824 | 58,885 | **91,390** |
| 턴당 합체 / 레벨업 | 3.23 / 2.15 | 2.53 / 2.53 | 2.84 / 2.50 | 2.92 / 2.57 | 3.20 / 2.82 |
| 최고 레벨 (판 수) | L6 19 · L7 1 | L7 4 · L8 15 · L9 1 | L8 5 · L9 15 | L8 5 · L9 14 · L10 1 | L8 7 · L9 12 · L10 1 |
| 대폭발 (레벨별) | 48 (L6) | 0 | 0 | 8 (L9) | **56 (L8 54 · L9 2)** |
| L10이 나온 판 / 소폭발 / 잭팟 | 0 / 0 / 0 | 0 / 0 / 0 | 0 / 0 / 0 | 1 / 1 / 0 | 1 / 1 / 0 |
| 판의 공 최대 (평균 / 최대) | 97.1 / 109 | 103.0 / 113 | 88.5 / 102 | 89.2 / 97 | 89.3 / 101 |

| 전략 봇 (시드 1~20) | R / G / L-합체 턴 중앙값 | R / G / L-합체 점수 중앙값 | 실력 비 L÷R 길이 / 점수 | 같은 시드 L 우세 (길이 / 점수) | 대폭발 (R·G·L) | L10이 나온 판 (R·G·L) | 소폭발 (R·G·L) |
|---|---|---|---|---|---|---|---|
| M | 117.5 / 124.5 / 144 | 55,853 / 68,532 / 107,606 | 1.23 / 1.93 | 82.5% / 70% | 24·36·58 | — | — |
| B1 | 91 / 92 / 95 | 25,350 / 20,393 / 26,406 | 1.04 / 1.04 | 87.5% / 60% | 0·0·0 | 0·0·0 | 0·0·0 |
| C10 | 97 / 99 / 101 | 34,279 / 27,892 / 37,788 | 1.04 / 1.10 | 77.5% / 55% | 0·0·0 | 0·0·0 | 0·0·0 |
| C9 | 97 / 99 / 103 | 34,279 / 27,892 / 41,546 | 1.06 / 1.21 | 80% / 65% | 1·2·7 | 0·0·1 | 0·0·1 |
| **C8** | **120.5 / 120 / 151** | **102,096 / 60,771 / 132,702** | **1.25 / 1.30** | 80% / 60% | 49·38·76 | 0·1·5 | 0·1·6 |

- 레벨 차 2만으로는 B 93 → C10 101턴 (+8%), 턴당 합체 2.53 → 2.84에 그쳤다. 판 길이는 대부분 돌아올 것이라던 Claude 예상보다 작다. 판 길이를 정하는 것은 다른 색 대폭발 기준이다 (C8 131턴) — #120 J7과 같은 결론
- C8: 판 길이·점수가 M과 비슷하고 레벨업이 잦다 (턴당 2.82, M 2.15). L10과 소폭발이 실제로 나온다 (L-합체 봇 20판 중 5판, 소폭발 6회). L8 (질량 27·반지름 115)은 #120에서 정한 L6 (32·120)과 비슷한 크기다. 약점: 점수 실력 비 1.30 (M 1.93), 판 길이 편차가 크다 (94~232)
- 결정 (사용자, 2026-11-01 — 다섯 값을 나란히 본 뒤): **C8** (Claude 추천). 처음 요청의 "다른 색은 L10끼리만"은 L8부터로 바뀐다 → 추가 요구 2

**추가 요구 2 — 기본값을 C8로** (같은 브랜치·PR #128에서):
1. `jelly_merge_level_gap` 1 → **2**, `jelly_blast_min_level` 10 → **8** (`default_config.tres`와 `GameConfig.gd` 기본값 함께). 그 밖의 값은 1차 B 그대로 (레벨표·점수·소폭발 값 포함)
2. 테스트: 기본값을 가정한 테스트는 새 기본값을 따른다 (다른 색 L8+L8 대폭발, 다른 색 L7+L7 반응 없음, 같은 색 `L + (L−2)` 흡수, `L + (L−3)` 반응 없음 등). 새 기본 (C8) 해시를 상수로 고정하고, 2차 측정 때 C8 인자로 돌린 실행과 같은 해시인지 확인한다. M `ee67b19c…`·B `5a525e46…` 해시는 값 묶음 검사로 남긴다
3. 회귀·캡처: 대폭발 기준·흡수 레벨 차에 따라 내용이 달라지는 장면은 새 기본값으로 다시 찍고, 이름을 바꾼 것은 회신에 적는다. 터질 듯한 얼굴 `><`은 L8·L9에 나온다 (값을 따라 저절로). 두 비율 전체 캡처 (마지막에)
4. 측정은 다시 하지 않는다 (C8 = 위 2차 숫자)
5. 그대로: 새 연출 없음 (고리 모양 금지), 사용자 저장 파일, 검증 빌드는 `-Debug`만
- Done-when: 테스트 통과, 새 기본 해시 고정 (C8 인자 실행과 같음), M·B 해시 그대로, 캡처 보고 → Claude 검수 뒤 병합

**#128 결과 — 병합 (C8)** ([PR #128](https://github.com/jeongmo-dot/gravity_orb/pull/128) `79e12b9`, 2026-11-01): 추가 요구 2 반영 — 기본값 `jelly_merge_level_gap` **2**, `jelly_blast_min_level` **8** (`GameConfig.gd`·`default_config.tres`). 새 기본 해시 `8c1a02e9…` 상수 고정, M `ee67b19c…`·B `5a525e46…`는 명시적 값 묶음 검사로 남김. 래퍼 326/326 (Codex). 기본값 테스트: 다른 색 L7 반응 없음, 다른 색 L8·L9 대폭발, 같은 색 `L + (L−2)` 흡수·`L + (L−3)` 반응 없음, L7 보통·L8·L9 `><`·L10 MAX 얼굴. 캡처 이름 `100~102_jelly_default_l7_l5_*`·`103_jelly_default_l8_blast` (Claude가 diff와 캡처를 직접 확인, 재실행 없음)
- 최종 규칙 (JELLY): L1~L10 (질량 1·2·3·5·7·11·17·27·42·64, 반지름 25·40·52·68·80·92·102·115·128·140, 점수 = 질량 × 2). 같은 색 레벨 차 ≤ 2 (#135부터 ≤ 1, §12-ONE.26) → 흡수·합체 (질량 합, 상한 L10). 다른 색 같은 레벨 L8 이상 → 대폭발 (판 전체, 점수 `(sA + sB) × 5`). 같은 색 L10 + L10 → 잭팟 (128 × 5). 입력 대기 중 L10 터치 (80px 미만) → 소폭발 (반경 0.3 × 판, 점수 L10 × 1, 턴·생성·중력 그대로)
- 숫자 (2차 C8, 봇): 판 131.5턴 (M 139.1), 점수 91,390 (M 92,665), 턴당 레벨업 2.82 (M 2.15), 대폭발 56 (M 48), 실력 비 1.25 / 1.30 (M 1.23 / 1.93), L-합체 봇 20판 중 5판에서 L10·소폭발 6회
- Claude 검수 메모:
  - "C8 인자 실행과 같은 해시" 확인은 회신에 따로 없다. 새 기본값이 2차 C8 측정 인자 (B 레벨표 + 레벨 차 2 + L8, 그 밖은 기본)와 같은 값인 것을 Claude가 `default_config.tres` diff와 측정 JSON (`level_profile` B, `jelly_merge_level_gap` 2, `jelly_blast_min_level` 8)으로 확인했다
  - 캡처 `06_jelly_l5_no_blast_l6_face`·`07_jelly_l6_blast`는 이름이 #120 그대로다. 내용은 새 값을 따른다 (`06`: 질량 16 = L6 보통 얼굴, 질량 32 = L8 `><` / `07`: 다른 색 L10 대폭발). 캡처를 고치는 다음 항목에서 이름을 맞춘다
- 남은 것 (사용자가 해 보고): 점수 실력 비 1.30 (M 1.93)이 낮다. 판 길이 편차가 크다 (94~232턴). 소폭발 값 (반경 0.3·점수 × 1)·터치 표시 없음. 이웃 레벨 크기 차가 작다 (L7 102·L8 115·L9 128·L10 140)

### 12-ONE.22 L8~L10 터치 소폭발·L8 이상 다른 색은 레벨 상관없이 대폭발·레벨별 공끼리 마찰 (#129)
사용자 (2026-11-01, #128 병합 뒤 플레이):
- "L8 공 터치했는데 안터지는데" → Claude: 소폭발은 L10만이고, L8·L9의 `><` 얼굴은 다른 색 같은 레벨과 **닿으면** 대폭발한다는 표시다
1. **"L8~L10 싱글 폭발 가능. 소폭발."**
2. **"L8~L10 서로 다른 색깔과 충돌시 대폭발"** — Claude 질문에 대한 답: **"레벨 상관없이"** (다른 색 L8+L9·L8+L10·L9+L10도 대폭발)
3. **"공끼리의 마찰은 L1~L3 는 마찰 0.3 L4~L7은 0.4, L8~L10 은 0.5 로 마찰 계수 바꿔줘"**

**지금** (#128 C8):
- 소폭발: 입력 대기 중 L10 (`orb_max_level`)만. `CollisionResolver.is_jelly_tap_blast_candidate()`가 `level == orb_max_level`, `apply_jelly_tap_blast()`의 `levels`·`shock_level`이 `orb_max_level`, `ScoreManager.points_for()`의 `TAP_BLAST`가 `score_for_level(orb_max_level) × jelly_tap_blast_score_factor`
- 대폭발: 다른 색·**같은 레벨**·L8 이상 (`ReactionRules._classify_jelly()`·`can_react()`의 `level_a == level_b and cfg.blast_enabled_for_level(level_a)`)
- 마찰: 모든 젤리가 `orb_friction` 0.3 재질 하나 (`Orb3D._shared_physics_material()`), 벽 `wall_friction` 0.3
- `><` 얼굴: L8·L9. L10은 MAX 얼굴

**바꿀 것** (JELLY만):
1. **소폭발 L8~L10**: 새 필드 `jelly_tap_blast_min_level` (int, **8**). 레벨이 이 값 이상인 젤리를 터치로 터뜨린다 (색 상관없음). 그 밖의 조건·판정 (입력 대기, 누름 → 뗌 80px 미만, 반지름 + 16 안에서 가장 가까운 것, 입구 대기·유령·합체 진행 중 제외)은 그대로
   - 반경은 레벨 상관없이 `jelly_tap_blast_radius_factor` 0.3 그대로
   - 점수 = `score_for_level(터진 레벨) × jelly_tap_blast_score_factor` (1.0) → L8 54 · L9 84 · L10 128. 콤보·위험 배수 그대로
   - 반응의 `levels`·`shock_level`은 터진 젤리의 레벨. 연출은 지금처럼 그 레벨의 대폭발 연출을 세기 절반으로 (#128 매핑: L8은 섬광 없음, L9·L10은 섬광). 새 연출·터치 표시 없음
   - 턴을 쓰지 않음, 콤보 1부터, FINAL MOVE 대기 유지, 게임 오버 판정 없음 — 그대로
2. **다른 색 대폭발은 레벨 상관없이**: 새 필드 `jelly_blast_requires_same_level` (bool, **false**). false면 다른 색이고 **둘 다** `jelly_blast_min_level` (8) 이상이면 레벨이 달라도 대폭발. true면 지금처럼 같은 레벨만
   - 같은 색은 지금처럼 흡수·합체가 먼저다 (같은 색 L8+L10 → L10이 먹음)
   - 점수 `(sA + sB) × blast_score_factor` 그대로 (예: L8+L10 = (54 + 128) × 5 = 910)
   - 밀어내기 범위·연출 레벨은 둘 중 큰 레벨 (L8~L10은 모두 판 전체)
   - `can_react()`도 같은 규칙 (봇·측정 도구의 반응 쌍). `><` 얼굴은 그대로 L8·L9
3. **레벨별 공끼리 마찰**: 새 필드 `orb_friction_by_level` (PackedFloat32Array, 인덱스 0 = L1) **[0.3, 0.3, 0.3, 0.4, 0.4, 0.4, 0.4, 0.5, 0.5, 0.5]**. 길이가 `orb_max_level`과 다르면 (빈 배열 포함) 지금처럼 `orb_friction` 하나
   - 젤리 물리 재질을 레벨별로 나눠 공유한다. 흡수·합체로 레벨이 바뀌면 (#127 흡수처럼 먹는 쪽 구슬을 그대로 쓰는 경우 포함) 재질도 바꾼다. 튕김 `orb_bounce`는 그대로
   - 두 젤리가 닿을 때의 마찰은 엔진 규칙대로 **두 값 중 작은 값**이다 (Godot `PhysicsMaterial.rough` 끔 — Jolt에서도 같은지 Codex가 확인해 회신에 적는다). 그래서 L1~L3이 끼면 0.3, L4~L7끼리와 L4~L7·L8~L10 사이는 0.4, **L8~L10끼리만 0.5**. 벽 (`wall_friction` 0.3)과는 늘 0.3이라 "공끼리"만 바뀐다. 엔진 규칙이 작은 값이 아니면 회신에 적는다 (측정은 엔진 규칙 그대로)
4. 예전 값 묶음 (회귀 해시 M·B·C8)은 예전 동작으로 둔다: `jelly_blast_requires_same_level` true, `jelly_tap_blast_min_level` = 그 묶음의 꼭대기 레벨, `orb_friction_by_level` 빈 배열. 해시 그대로여야 한다

- 그대로: 레벨표, 흡수 레벨 차 2, 같은 색 L10 잭팟, 대폭발 기준 L8, 소폭발 반경·점수 배율·여백, 벽 마찰, 생성, 그 밖의 물리
- 위험 (Claude):
  - 소폭발은 턴을 쓰지 않는데, L8은 자주 나온다 (C8 봇 20판에 L8 생성 152번, L10은 1번). L1 27개분을 턴 없이 지울 수 있어 판이 크게 길어지거나 600턴 안에 끝나지 않을 수 있고, 점수가 크게 오를 수 있다. L8을 바로 터뜨릴지 키워서 L10 잭팟을 노릴지 고민이 생기는지, 늘 바로 터뜨리는 게 이득인지 측정으로 본다
  - 레벨 상관없는 대폭발로 대폭발이 늘어 판이 길어진다
  - 마찰: #115에서 0.6은 젤리가 붙어 판이 빨리 찼다 (335 → 192턴). 큰 젤리끼리 덜 미끄러져 더미가 덜 풀릴 수 있다
  - 결과가 나쁠 때 사용자와 정할 후보 (이번에는 만들지 않는다): 소폭발에 턴을 쓰게 하기, L8·L9 소폭발의 점수·반경을 작게, 마찰 값 조정

**측정** (#128과 같은 조건 — 시드 101~120, 600턴 상한, 안 끝난 판은 따로 센다):

| 이름 | 소폭발 | 다른 색 대폭발 | 공끼리 마찰 | 봇의 소폭발 |
|---|---|---|---|---|
| C8 (#128, 지금 main) | L10 | 같은 레벨 L8 이상 | 0.3 하나 | L10이 있으면 쓴다 (#128 2차 숫자) |
| **F** | L10 | 같은 레벨 L8 이상 | 레벨별 | L10이 있으면 쓴다 |
| **D-0** | L8~L10 | 레벨 상관없이 L8 이상 | 레벨별 | 쓰지 않음 |
| **D-save** | 〃 | 〃 | 〃 | 입구 대기 젤리가 있거나 FINAL MOVE 대기일 때만 (가장 큰 것부터, 같으면 오래된 것) |
| **D-all** | 〃 | 〃 | 〃 | L8 이상이 있으면 스와이프 전에 바로 (가장 큰 것부터, 같으면 오래된 것) |

- F는 마찰만 바꾼 것이다 (C8과 비교)
1. 자동 플레이 20시드: F·D-0·D-save·D-all. C8은 해시가 같으면 #128 2차 숫자를 쓴다. 게임 오버 / 미완료, 턴 (평균·최소·최대), 점수 (평균·최소·최대), 턴당 합체·레벨업, 레벨별 생성 수 (L3 이상), 판당 최고 레벨 분포, L10이 나온 판 수, 잭팟, 대폭발 (같은 레벨 / 다른 레벨 쌍을 나눠 레벨별), 소폭발 (레벨별), 평균 턴 시간, 1.5초 강제 안정, 최대 관통, 판 밖 이탈, 판의 공 최대 (평균·최대)
2. 전략 봇 R·G·L-합체 × 20 (시드 1~20): D-0·D-save·D-all. 턴·점수 중앙값, 실력 비 (L÷R 길이 / 점수), 같은 시드 L 우세, 대폭발·잭팟·소폭발 (레벨별), L10이 나온 판 수
3. 성능: 판의 공 최대가 137을 넘는 변형이 있으면 그 수로 실제 창 프레임 시간 (#128과 같은 장면)
4. 테스트:
   - 소폭발: L8·L9·L10은 터지고 L7은 안 터짐, 점수 L8 54·L9 84·L10 128 (콤보 1), 반응의 레벨 = 터진 레벨, 나머지 (턴·생성·중력·FINAL MOVE·입력 대기 복귀)는 기존 테스트 그대로
   - 대폭발: 다른 색 L8+L9·L8+L10·L9+L10 → 대폭발, L7+L8·L7+L7 → 반응 없음, 같은 색 L8+L10 → 흡수 (대폭발 아님), `jelly_blast_requires_same_level` true면 다른 색 L8+L9 → 반응 없음. `can_react()`가 `classify()`와 같은 답
   - 마찰: 레벨별 재질 값, 흡수·합체로 레벨이 오르면 재질이 바뀜, 빈 배열이면 `orb_friction` 하나
   - 해시: M `ee67b19c…`·B `5a525e46…`·C8 `8c1a02e9…` (예전 동작 값 묶음) 그대로, 새 기본값 해시를 상수로 고정
5. 캡처 (두 비율, 실제 창):
   - L8 소폭발 0·50·100% — **주변에 젤리 몇 개를 두어 밀려나는 모습이 보이게** (#128 `89~94`는 L10 혼자였다)
   - 다른 색 L8+L9 대폭발 순간
   - `06_jelly_l5_no_blast_l6_face`·`07_jelly_l6_blast`의 이름을 내용에 맞게 바꾼다 (내용은 L6 보통 얼굴·L8 `><` / 다른 색 L10 대폭발 — #128 남은 것). 바꾼 이름은 회신에
   - 마지막에 전체 캡처
- 기본값은 새 값 (소폭발 L8부터, 레벨 상관없는 대폭발, 레벨별 마찰)으로 두고 결과를 보고한다. 병합은 측정을 사용자와 본 뒤 (판이 끝나지 않는 등 문제가 있으면 값·규칙을 같이 정한다)

**#129 결과 — 병합** ([PR #129](https://github.com/jeongmo-dot/gravity_orb/pull/129) `0fab3b2`, 2026-11-01): 새 필드 `jelly_tap_blast_min_level` 8·`jelly_blast_requires_same_level` false·`orb_friction_by_level` (`GameConfig.jelly_tap_blast_enabled_for_level()`·`jelly_blast_enabled_for_pair()`·`orb_friction_for_level()`). 소폭발 반응의 `levels`·`shock_level`·점수는 터진 레벨, 레벨 다른 대폭발의 범위·연출 레벨은 둘 중 큰 레벨 (`FeedbackDirector._effect_level()`도 `levels`의 최대). 젤리 재질은 마찰 값별로 공유하고 `Orb3D.set_jelly_mass()`에서 레벨이 바뀌면 교체. M·B·C8 해시 그대로 (예전 동작 값 묶음), 새 기본 해시 `2cdf7947…` 고정, 래퍼 328/328 (Codex). 캡처 `104~106` (L8 소폭발 0·50·100% — 주변 젤리가 옆으로 밀림, 섬광 없음)·`107` (다른 색 L8+L9 대폭발), 이름 정리 `06_jelly_l6_normal_l8_blast_face`·`07_jelly_l10_blast` (Claude가 diff와 캡처를 직접 확인, 재실행 없음)
- 마찰 섞기: 테스트는 레벨별 재질 값과 `rough` 끔까지 확인한다. 두 젤리 사이 작은 값 규칙은 Godot 엔진 규칙이며 실제 접촉으로 따로 재지 않았다

| 자동 봇 20판 (시드 101~120) | C8 (#128) | F (마찰만) | D-0 (소폭발 안 씀) | D-save (위기에만) | D-all (생기면 바로) |
|---|---|---|---|---|---|
| 게임 오버 / 미완료 (600턴) | 20 / 0 | 20 / 0 | 20 / 0 | 20 / 0 | 19 / 1 |
| 턴 (평균 / 최소 / 최대) | 131.5 / 94 / 232 | 127.3 / 94 / 192 | 134.9 / 106 / 199 | 141.7 / 106 / 199 | 218.0 / 123 / 467 (끝난 19판) |
| 점수 (평균) | 91,390 | 102,693 | 118,505 | 124,889 | 143,670 (끝난 19판. 20판 160,848) |
| 턴당 합체 / 레벨업 | 3.20 / 2.82 | 3.16 / 2.78 | 3.21 / 2.84 | 3.20 / 2.83 | 3.76 / 3.33 |
| 대폭발 (같은 레벨 / 레벨 다른 쌍) | 56 / — | 49 / 0 | 50 / 13 | 50 / 13 | 7 / 0 |
| 소폭발 | 1 (L10) | 1 (L10) | 0 | 30 (L8 24 · L9 6) | 453 (L8 438 · L9 15) |
| 판의 공 최대 (평균 / 최대) | 89.3 / 101 | 89.7 / 99 | 92.1 / 103 | 97.6 / 106 | 88.4 / 101 |

| 전략 봇 (시드 1~20) | 턴 중앙값 R / G / L | 점수 중앙값 R / G / L | 실력 비 L÷R 길이 / 점수 | 대폭발 R·G·L | 소폭발 R·G·L | 600턴 미완료 R·G·L |
|---|---|---|---|---|---|---|
| C8 (#128) | 120.5 / 120 / 151 | 102,096 / 60,771 / 132,702 | 1.25 / 1.30 | 49·38·76 | 0·1·6 | — |
| D-0 | 119 / 131 / 148 | 97,246 / 74,475 / 131,359 | 1.24 / 1.35 | 37·57·113 | 0·0·0 | 0·0·0 |
| D-save | 124.5 / 137 / 152.5 | 98,800 / 80,324 / 134,740 | 1.23 / 1.36 | 37·57·113 | 35·22·36 | 0·0·0 |
| D-all | 138.5 / 147.5 / 546.5 | 88,939 / 58,701 / 340,644 | 3.95 / 3.83 | 7·0·16 | 153·247·1,138 | 0·0·**8** |

- 마찰 (F): 판 길이 −3% (131.5 → 127.3턴). 벽·작은 젤리는 0.3 그대로라 #115 (전체 0.6, 335 → 192턴)와 달리 영향이 작다
- 레벨 다른 대폭발 (D-0, F와 비교): 20판에 13번 더 (판당 0.65), 판 길이 +6%
- 소폭발을 위기에만 (D-save): 판 길이 +5%, 판당 1.5번. 실력 비 그대로
- 소폭발을 생기면 바로 (D-all): 턴을 쓰지 않아 늘 쓰는 쪽이 생존에 유리하다. 자동 봇 판 길이 +62%·1판 미완료, L-합체 봇 중앙값 546.5턴·**20판 중 8판 600턴 미완료** (회신은 중앙값만 — Claude가 측정 파일 `game_over_count`로 확인). L8이 짝을 만나기 전에 터져 대폭발이 63 → 7번으로 거의 사라진다
- 점수: 턴당 점수는 바로 쓰는 쪽이 낮다 (L-합체 D-save 1,143 vs D-all 719, 측정 파일 `score`·`completed_turns`). R·G 봇은 총점도 아끼는 쪽이 높지만, L-합체 봇은 판이 끝나지 않아 총점도 바로 쓰는 쪽이 높다. 대폭발이 든 턴의 점수가 아끼는 쪽 총점의 33~55%다
- 결정 (사용자, 2026-11-01 — 표를 본 뒤): **그대로 병합** (Claude 추천). 이어서 사용자 "L8,9,10 대폭발 점수를 소폭발 보다 확실히 커질 수 있게", "생존을 선택하냐 점수를 선택하느냐 전략이 될 수 있게" → 다음 항목

### 12-ONE.23 대폭발 점수를 소폭발보다 확실히 크게·소폭발에 턴 쓰기 — 생존이냐 점수냐 (#130)
사용자 (2026-11-01, #129 측정 표를 보고 병합한 뒤):
1. **"L8,9,10 대폭발 점수를 소폭발 보다 확실히 커질 수 있게 해줘"**
2. **"생존을 선택하냐 점수를 선택하느냐 전략이 될 수 있게"**
- Claude: 턴당 점수는 지금도 아끼는 쪽이 높다. 문제는 바로 쓰면 판이 거의 끝나지 않아 오래 버틴 쪽이 총점도 이기는 것이다 (§12-ONE.22 결과). 점수만 / 점수 + 소폭발 대가를 물었고 사용자는 처음에 "점수만 바꾸기"를 골랐다
- 이어서 사용자 **"잠깐 그럼 소폭발의 대가는 뭐가 있을까"** → Claude 후보 (턴 쓰기·위기 때만·쿨다운·충전식) → 사용자 **"턴 쓰기"** (점수 변경과 함께 잰다)

**지금** (#129):
- 대폭발 `(score_for_level(La) + score_for_level(Lb)) × blast_score_factor` (5): L8+L8 540 · L8+L9 690 · L8+L10 910 · L9+L9 840 · L9+L10 1,060 · L10+L10 1,280
- 소폭발 `score_for_level(L) × jelly_tap_blast_score_factor` (1.0): L8 54 · L9 84 · L10 128. 젤리 하나로 치면 대폭발 쪽이 5배
- 잭팟 (같은 색 L10+L10) `score_for_level(10) × max_merge_bonus_factor` (5) = 640
- 모두 콤보·위험 배수를 곱한다 (소폭발은 콤보 1부터)
- 소폭발은 턴을 쓰지 않는다: `TurnManager.try_tap_blast_orb()` → `_is_tap_blast_settle` → 정착 뒤 바로 입력 대기 (`turn_index`·생성·중력·FINAL MOVE 대기 그대로)

**바꿀 것** (JELLY만):
1. **대폭발 점수**: `blast_score_factor` 5 → **15** (식은 그대로) → L8+L8 1,620 · L8+L9 2,070 · L8+L10 2,730 · L9+L9 2,520 · L9+L10 3,180 · L10+L10 3,840
2. **소폭발 점수**: `jelly_tap_blast_score_factor` 1.0 → **0.5** → L8 27 · L9 42 · L10 64. 젤리 하나로 치면 대폭발 쪽이 30배 (L8: 810 vs 27)
3. **소폭발에 턴 쓰기**: 새 필드 `jelly_tap_blast_uses_turn` (bool, **true**). true면 터치가 그 턴의 입력이 된다
   - 입력 대기 중 터치 → 소폭발 (지금과 같은 판정·반경·연출) → 같은 순간에 `on_swipe()`와 같은 턴 시작: `turn_index` +1, 콤보 0, `turn_started` 신호, 그 턴의 NEXT 묶음이 **지금 중력 방향** 입구로 들어온다 (중력은 바꾸지 않는다 — 같은 방향 스와이프 금지 #124와 무관). 생성 램프·색 해금은 턴 수를 따라 진행. 정착 뒤 게임 오버·FINAL MOVE 판정은 보통 턴과 같다
   - FINAL MOVE 대기 중 터치 → 그 FINAL MOVE를 쓴 것이다 (`on_swipe()`의 FINAL MOVE 분기와 같게 — 새 젤리 없이 정착 뒤 판정. 입구가 풀리면 성공, 아니면 게임 오버). 중력은 바꾸지 않는다
   - false면 #129 그대로 (턴을 쓰지 않음)
   - HUD: TURN 숫자·NEXT·THEN은 보통 턴처럼 넘어간다. 새 표시·연출 없음
- 그대로: 소폭발 판정 (L8부터·80px 미만 터치·반지름 + 16·입구 대기·유령·합체 중 제외)·반경 0.3, 대폭발 규칙 (다른 색 둘 다 L8 이상, 레벨 상관없이), 잭팟 점수 (640 — #128·#129 측정에서 0번), 합체 점수, 콤보·위험 배수, 마찰, 생성, 그 밖의 모든 값
- 예전 값 묶음 (M·B·C8, #129 기본 D `2cdf7947…`)은 5 / 1.0 / 턴 안 씀으로 두어 해시 그대로
- 위험 (Claude):
  - 턴 쓰기가 약할 수 있다: L8 하나는 L1 27개분이고 한 턴에 들어오는 양은 L1 1~5개분이라, 터치 한 번으로 여전히 자리가 크게 빈다. 판이 끝나지 않는 문제가 남는지 본다
  - 중력을 바꾸지 않고 한 턴을 넘기는 방법이 새로 생긴다 (스와이프는 같은 방향 금지)
  - 대폭발 한 번이 콤보·위험 배수와 곱해져 판마다 점수 편차가 커진다. 점수 실력 비가 오른다
  - 잭팟 (640)이 모든 대폭발보다 작다 (지금도 L8+L9 690 > 640)
  - 랭킹: 저장된 예전 기록은 그대로 둔다 (예전 점수와 섞인다)

**측정** (#129와 같은 조건 — 시드 101~120 / 1~20, 600턴 상한, 안 끝난 판은 따로 센다):

| 이름 | 대폭발 배율 / 소폭발 배율 | 소폭발에 턴 |
|---|---|---|
| D (#129, 지금 main) | 5 / 1.0 | 안 씀 (§12-ONE.22 결과 숫자) |
| **S** | 15 / 0.5 | 안 씀 |
| **ST** (새 기본) | 15 / 0.5 | 씀 |

- 봇의 소폭발: D-0 (안 씀), D-save (입구 대기 젤리가 있거나 FINAL MOVE 대기일 때만), D-all (L8 이상이 있으면 바로). ST에서는 터치가 그 턴의 입력이다 — D-all은 L8 이상이 있으면 그 턴은 스와이프 대신 터치 (한 턴에 하나, 가장 큰 것부터, 같으면 오래된 것), D-save는 위기일 때 스와이프 대신 터치. ST의 D-0은 S의 D-0과 같으므로 따로 돌리지 않는다
- 측정 도구에 판별 **반응 종류별 점수 합** (합체·대폭발·소폭발·잭팟)을 더한다
1. 자동 플레이 20시드: S × D-0·D-save·D-all, ST × D-save·D-all. S는 판 진행이 #129와 같아야 한다 (턴·대폭발·소폭발 수 — 다르면 회신에)
2. 전략 봇 R·G·L-합체 × 20: 위와 같은 다섯 조합
3. 표: 조합별 게임 오버 / 미완료, 턴 (평균·최소·최대 / 중앙값), 총점 (평균 / 중앙값), 턴당 점수, 종류별 점수 비율, 대폭발 (같은 레벨 / 레벨 다른 쌍)·소폭발 수, 판의 공 최대. 그리고 **아끼기 ÷ 바로 쓰기 총점 비** (D-save ÷ D-all, D-0 ÷ D-all — 자동·R·G·L 각각)
4. 대폭발 배율 10·20: 종류별 점수로 환산한다 (대폭발 점수 × 10/15·20/15). L-합체는 점수를 보고 수를 고르므로 환산은 근사라고 표에 적는다
5. 성능: 판의 공 최대가 137을 넘는 조합이 있으면 그 수로 실제 창 프레임 시간
- 테스트:
  - 점수: 다른 색 L8+L8 1,620 · L8+L10 2,730 · L10+L10 3,840, 소폭발 L8 27 · L9 42 · L10 64 (콤보 1·위험 배수 1)
  - 턴 쓰기 true: 입력 대기 중 소폭발 → `turn_index` +1, 그 턴의 NEXT 묶음이 지금 중력 방향 입구로 들어옴, 중력 그대로, 콤보 0에서 시작, 정착 뒤 게임 오버·FINAL MOVE 판정. FINAL MOVE 대기 중 소폭발 → FINAL MOVE를 씀 (새 젤리 없음, 입구가 풀리면 성공·아니면 게임 오버). L7 터치·판이 움직일 때 터치는 아무 일 없음 (턴도 안 넘어감)
  - 턴 쓰기 false: #129 테스트 그대로 (턴 안 씀, FINAL MOVE 대기 유지)
  - 해시: M·B·C8·D 값 묶음 그대로, 새 기본 해시를 상수로 고정
- 캡처 (두 비율, 실제 창): L8 터치 → 소폭발과 함께 새 젤리가 들어오는 과정 (터치 직전 · 들어오는 중 · 정착 뒤 — TURN 숫자와 NEXT가 넘어간 것이 보이게), `07` (L10+L10 대폭발 +3,840 팝업이 잘리지 않는지), 마지막에 전체 캡처
- 기본값은 ST (15 / 0.5 / 턴 씀)로 두고 결과를 보고한다. 최종 배율 (10·15·20)과 턴 쓰기 여부는 숫자를 사용자와 본 뒤 정하고 병합한다

**#130 결과 — 병합** (2026-11-01, [PR #130](https://github.com/jeongmo-dot/gravity_orb/pull/130) `3bf113e`. 측정·캡처는 Codex, 검수는 Claude — Claude 재실행 없음, 전략 봇 숫자는 측정 파일로 대조)
- 구현: 스와이프와 소폭발이 같은 `TurnManager._start_turn(dir, change_gravity)`를 지난다. 소폭발은 `change_gravity = false` (중력·`gravity_changed` 신호 없음). 턴 쓰기 false는 #129 경로 (`_is_tap_blast_settle`) 그대로
- 테스트 331/331, 해시 M·B·C8·D 그대로, 새 기본 ST `f3ff93474eb3…` 고정. 판의 공 최대 123 (137 미만 — 추가 성능 측정 없음)
- 캡처: `104` → `106`에서 앞 NEXT 다섯 개가 위 입구로 들어오고 중력 그대로, TURN 125 → 126, NEXT·THEN이 넘어감. `07` +3,840 팝업은 두 비율 모두 보드 안
- S의 자동·R·G 진행은 #129 D와 같다 (턴·대폭발·소폭발 수 일치). L-합체는 점수를 보고 수를 고르므로 조금 달라졌다 (D-0 중앙값 148 → 153.5턴)

자동 순서 봇 (시드 101~120, 600턴 상한):

| 조합 | 게임 오버 / 미완료 | 턴 평균 / 중앙 | 총점 평균 / 중앙 | 턴당 점수 | 점수 비율 합체 / 대폭발 / 소폭발 | 대폭발 | 소폭발 |
|---|---:|---:|---:|---:|---:|---:|---:|
| S D-0 (= ST D-0) | 20 / 0 | 134.8 / 130.5 | 214,811 / 99,576 | 1,593 | 32.8 / 67.2 / 0% | 63 | 0 |
| S D-save | 20 / 0 | 141.7 / 136 | 220,942 / 102,545 | 1,559 | 34.5 / 65.4 / 0.11% | 63 | 30 |
| S D-all | 19 / 1 | 237.1 / 192 | 194,402 / 135,608 | 820 | 73.0 / 26.6 / 0.44% | 7 | 453 |
| ST D-save | 20 / 0 | 140.4 / 135 | 217,949 / 100,523 | 1,553 | 33.6 / 66.3 / 0.11% | 63 | 26 |
| ST D-all | 20 / 0 | 179.9 / 170 | 142,913 / 108,821 | 794 | 85.6 / 13.9 / 0.43% | 3 | 282 |

전략 봇 (시드 1~20, 600턴 상한):

| 조합 | R 턴 중앙 · 총점 평균 | G 턴 중앙 · 총점 평균 | L 미완료 · 턴 중앙 · 총점 평균 / 중앙 |
|---|---:|---:|---:|
| S D-0 (= ST D-0) | 119 · 199,111 | 131 · 133,475 | 0 · 153.5 · 362,797 / 264,514 |
| S D-save | 124.5 · 206,612 | 137 · 137,320 | 0 · 159 · 371,586 / 275,356 |
| S D-all | 138.5 · 107,233 | 147.5 · 81,885 | 8 · 546.5 · 370,648 / 364,468 |
| ST D-save | 123 · 203,581 | 137 · 135,650 | 0 · 159.5 · 367,698 / 270,522 |
| ST D-all | 132.5 · 94,768 | 140 · 96,156 | 1 · 309 · 322,056 / 288,699 |

아끼기 ÷ 바로 쓰기 총점 비 (D-save ÷ D-all, 20판 합산. 대폭발 배율 10·20은 반응 종류별 점수로 환산, L은 근사):

| 조합 · 배율 10 / 15 / 20 | 자동 | R | G | L |
|---|---:|---:|---:|---:|
| S | 0.98 / 1.14 / 1.27 | 1.62 / 1.93 / 2.19 | 1.40 / 1.68 / 1.96 | 0.83 / 1.00 / 1.15 |
| **ST** | 1.25 / **1.53** / 1.78 | 1.72 / **2.15** / 2.55 | 1.27 / **1.41** / 1.53 | 0.92 / **1.14** / 1.34 |

- 해석 (Claude):
  - 턴 쓰기로 끝나지 않는 판이 거의 사라졌다: L-합체 바로 쓰기 600턴 미완료 8 → 1판, 중앙값 546.5 → 309턴. 자동 1 → 0판
  - 그래도 잘 두는 봇이 바로 쓰면 아끼는 쪽 (159.5턴)의 약 2배를 산다 — 소폭발은 생존 수단으로 남는다
  - ST ×15에서 L-합체는 바로 쓰기 (턴당 992점, 평균 325턴)와 아끼기 (턴당 2,121점, 평균 173턴)의 총점이 가깝다 (평균 비 1.14, 중앙값 비 0.94) — "생존이냐 점수냐" 갈림길. 자동·R·G는 아끼기가 앞선다 (1.41~2.15)
  - 중앙값으로는 자동·L에서 바로 쓰기가 6~8% 앞선다 — 대폭발이 많이 난 판이 평균을 끌어올린다 (자동 D-0 평균 214,811 / 중앙 99,576)
  - 위기에만 쓰기 (D-save)가 모든 봇에서 평균 총점 1등 (안 쓰기보다 +1.3~2.2%)
  - 배율 10이면 잘 두는 봇은 늘 터뜨리는 게 낫고 (0.92), 20이면 아끼기가 확실히 이겨 (1.34) 소폭발은 위기용만 남는다
  - 잭팟은 0번. 640점이라 가장 작은 대폭발 (1,620)보다 작다 → §12-ONE.24
- 결정: 사용자 **"ST ×15 그대로"** (대폭발 배율 15·소폭발 0.5·턴 씀), 잭팟은 **"다음 차례에 올리기"** → §12-ONE.24·인박스 #131

### 12-ONE.24 잭팟을 대폭발보다 크게 (#131)
사용자 (2026-11-01, #130 병합 때): Claude "잭팟 (같은 색 L10 둘, 640점)이 모든 대폭발보다 작아졌다" → **"다음 차례에 올리기"** (Claude 예: `max_merge_bonus_factor` 5 → 40 = 5,120)

**지금**:
- 잭팟 (`MAX_CLEAR`, 같은 색 L10+L10) 기본 점수 = `score_for_level(orb_max_level) × max_merge_bonus_factor` = 128 × 5 = **640**
- 대폭발은 #130부터 L8+L8 1,620 ~ L10+L10 3,840, 소폭발 L10 64. 모두 콤보·위험 배수를 곱한다
- #128~#130 측정에서 잭팟 0번

**바꿀 것**: `max_merge_bonus_factor` 5 → **40** → 잭팟 **5,120** (L10+L10 대폭발 3,840의 1.33배). 식·콤보·위험 배수 그대로
- 같은 젤리 둘 (L10 두 개 = L1 128개분)이 다른 색이면 대폭발 3,840, 같은 색이면 잭팟 5,120 — 같은 색 L10 둘이 더 어렵다
- 그대로: 잭팟 판정·충격파 (`shock_jackpot_scale`)·연출, 대폭발·소폭발·합체 점수, 소폭발 턴 쓰기, 그 밖의 모든 값
- 공유 값이라 레거시 CLASSIC·SLIME의 L7 잭팟도 같이 커진다 (레거시라 따로 두지 않는다)
- 예전 값 묶음 (M·B·C8·D·ST)은 5로 두어 해시 그대로. 새 기본 해시를 상수로 고정
- 측정: 없음 (잭팟 0번이라 판 진행·다른 점수에 영향 없음)
- 테스트: 잭팟 기본 점수 5,120 (콤보 1·위험 배수 1), 콤보·위험 배수를 곱한 예 하나, `test_config` 기본값
- 캡처 (두 비율, 실제 창): 잭팟 장면 (`16_jelly_jackpot_effect`·`98_jelly_l10_jackpot_b`)에 점수 팝업이 나오면 +5,120이 잘리지 않는지. 팝업이 없는 장면이면 그렇다고 회신. 마지막에 전체 캡처

**#131 결과 — 병합** (2026-11-01, [PR #131](https://github.com/jeongmo-dot/gravity_orb/pull/131) `2b0ced1`. 검증·캡처는 Codex, 검수는 Claude — Claude 재실행 없음)
- `max_merge_bonus_factor` 40 (`GameConfig.gd`·`default_config.tres`). 테스트: 잭팟 기본 5,120, 콤보 3 (×4)·점유율 70% (×4)에서 81,920
- 테스트 331/331, 해시 M·B·C8·D·ST 그대로 (예전 값 묶음에 5를 명시), 새 기본 `3254c77f2bcf…` 고정 (해시 상태에 잭팟 배율을 넣어 구분)
- 캡처: `98_jelly_l10_jackpot_b`는 실제 점수 경로 (`TurnManager` → `ScoreManager` → HUD)로 금색 +5,120 팝업 — 두 비율 모두 보드 안에서 잘리지 않음. `16_jelly_jackpot_effect`는 연출 전용이라 팝업 없음
- 측정 없음 (명세대로)

### 12-ONE.25 색 청소 소폭발 — 색마다 다른 효과 (#133)
사용자 (2026-11-04, 0.16.1 플레이 뒤):
1. **"중반 이후 공이 좀 찾을 때부터 전략적인 부분이 없어지고 루즈해지는 것 같아 해결책 아이디어 몇개 제안해줘"**
2. Claude 후보 5개 (색 청소 소폭발·공 수 줄이기·후반 단계·주문·벽에 역할) → **"1번을 하되 색깔마다 효과가 다르게 할 수 있을까"**
3. Claude 색별 표 + 안내 한 줄 제안 → **"해보자"**

배경 (Claude 추정 — 판 전체 수치로 한 것이고 중반 구간만 잰 적은 없다):
- 판이 차면 스와이프가 더미 전체를 미는 일이 되어 결과를 읽기 어렵다. 무작위 R 119턴, L-합체 153.5턴으로 1.29배뿐이다 (§12-ONE.23 D-0)
- 소폭발을 "어느 색을 치울까"로 바꾸면 물리를 읽지 않아도 판을 보고 고를 수 있고, 공이 많을수록 선택이 선명하다. 색마다 효과가 다르면 어떤 색을 L8까지 키울지가 계획이 된다

**지금** (#131, `CollisionResolver.apply_jelly_tap_blast()`): 터치한 L8 이상이 사라지고, 반경 `jelly_tap_blast_radius_factor` (0.3 × 960 = 288px) 안 젤리를 밀어낸다. 모든 색이 같다. 턴을 쓴다 (`TurnManager.try_tap_blast_orb()` → `_start_turn(gravity, false)`). 점수 `score_for_level(L) × 0.5`, 콤보 1

**바꿀 것** (JELLY만):

1. **공통 — 같은 색 청소**: 터치한 젤리와 **같은 색**이고 레벨 ≤ `jelly_tap_clean_max_level` (새 필드 **3**)인 젤리가 판 어디에 있든 전부 사라진다
   - 제외: 터치한 젤리 자신, 유령, 입구 대기, 합체 연출 중인 젤리
   - 물리에서는 터치한 그 프레임에 빠진다 (NEXT 묶음이 들어오기 전 — 지금 순서 그대로 `_start_turn()` 뒤 다음 물리 프레임에 생성). 그림은 5번
   - 공통에서는 **밀어내지 않는다** (분홍만 민다) — #136부터 모든 색이 민다 (§12-ONE.27)
   - 터치한 젤리는 사라진다 (초록 L8·L9만 예외)
   - 소폭발 한 번이 반응 한 번이다 (콤보 1). 청소된 젤리 수는 콤보로 세지 않는다. 이어지는 합체는 2, 3 … (지금과 같다)
2. **색별 효과** — 새 필드 `jelly_tap_effect_modes` (`PackedInt32Array`, 색 번호 순서), 새 enum `JellyTapEffect { PUSH, NONE, BOMB, QUAKE, GROW, BONUS, MAGNET, REST }`. 비었거나 범위 밖이면 PUSH. PUSH = #131 그대로 (반경 안 밀기), NONE = 공통만

| 색 번호 | 색 | 모드 | 효과 |
|---|---|---|---|
| 0 RED | 분홍 | **BOMB** 폭탄 | 터진 자리에서 `jelly_tap_blast_radius_factor` (288px) 안의 **다른 색** 레벨 ≤ `jelly_tap_clean_max_level`도 같이 사라진다 (중심 거리 기준, 제외 규칙은 1번과 같다). 남은 젤리는 `Board3D.apply_blast_with_radius_factor(position, 0.3)`으로 밀린다 (#131과 같은 힘) |
| 1 BLUE | 파랑 | **QUAKE** 지진 | 판 위 일반 젤리 전부에 질량 무관 속도 변화 `jelly_tap_quake_speed` (새 필드 **900** px/s, 대폭발 `blast_speed`와 같음), 방향은 `Spawner.next_shake_direction()` (지금 SHAKE와 같은 결정론 난수) |
| 2 GREEN | 초록 | **GROW** 성장 | L8·L9는 터지지 않는다. `jelly_mass` + 청소된 젤리 질량 합 (L1 1·L2 2·L3 3, 상한 L10 64), 레벨·크기는 `Orb3D.set_jelly_mass()` 규칙대로 (L9 42·L10 64에서 오른다). **청소할 젤리가 없으면 (추가 요구 1부터 `jelly_tap_grow_min_clean` 3개 미만이면) 터치 후보가 아니다** (`is_jelly_tap_blast_candidate()` false — 아무 일 없고 턴도 안 쓴다). L10은 터치하면 청소만 하고 사라진다 (청소할 젤리가 없어도). 결과 화면 최고 젤리에 자란 레벨을 반영한다 |
| 3 YELLOW | 노랑 | **BONUS** 보너스 | 3번 점수에 `청소 수 × jelly_tap_bonus_points_per_orb` (새 필드 **100**)을 더한다 |
| 4 PURPLE | 보라 | **MAGNET** 자석 | `jelly_tap_magnet_time` (새 필드 **0.5**초) 동안 판의 일반 젤리 (그 사이 들어온 젤리 포함, 입구 대기 제외) 중력이 **터진 자리를 향한다**: 물리 프레임마다 `set_gravity_vector(터진 자리 − 젤리 위치, gravity_strength)`. 끝나면 지금 중력으로 되돌린다. 그동안 `is_gravity_transition_active()`는 true (정착을 세지 않는다). 중심과 거의 같은 자리 (`is_zero_approx`)면 그 프레임은 지금 중력 |
| 5 CYAN | 주황 | **REST** 휴식 | 그 턴 NEXT 묶음이 **들어오지 않는다**. `turn_index` +1·콤보 0·`turn_started`는 그대로, 생성 없이 `_begin_settle()` → `SIMULATING` (`_start_turn()`에 인자 추가). NEXT·THEN은 그대로이고 다음 턴에 그 NEXT가 들어온다. 정착 뒤 판정은 보통 턴과 같다. FINAL MOVE 대기 중이면 지금처럼 FINAL MOVE를 쓴 것이다. 주황은 60턴부터 나오므로 수량 램프 (41턴부터 5)·색 해금 (60턴)과 겹치지 않는다 |

3. **점수** (`ScoreManager.points_for()` `TAP_BLAST`): `기본 = ⌊score_for_level(L) × jelly_tap_blast_score_factor⌋ + Σ⌊score_for_level(청소된 젤리 레벨) × jelly_tap_clean_score_factor⌋ (새 필드 1.0) + (BONUS면 청소 수 × jelly_tap_bonus_points_per_orb)`. 여기에 콤보·위험 배수를 곱한다 (식 그대로). BOMB의 다른 색도 청소에 든다
   - 예: 노랑 L8, 청소 L1 6·L2 3·L3 1 (10개) → 27 + 30 + 1,000 = 1,057. 점유율 50% (×2)면 2,114. 대폭발 L8+L8은 기본 1,620
   - 반응에 `tap_effect`·`clean_levels`를 담는다. 위험 배수의 점유율은 지금처럼 청소 전에 잰다
4. **안내 한 줄** (사용자 "해보자"로 승인된 표시 — 이것만 새로 생긴다): 그 판에서 그 색 L8 이상이 **처음** 생길 때 (합체 결과와 초록 성장 모두) 호령 자리에 글자 한 줄. 판당 색마다 한 번
   - `분홍 L8: 터치하면 폭탄` · `파랑 L8: 터치하면 지진` · `초록 L8: 터치하면 성장` (#134부터 `초록 L8: 작은 초록 3개면 성장`) · `노랑 L8: 터치하면 보너스` · `보라 L8: 터치하면 자석` · `주황 L8: 터치하면 휴식`
   - 글자색 = 그 젤리 색 (`JellyOrbArt.color_for`). 자리·시간·기다림 큐는 새 젤리 안내 (`Hud._show_planet_unlock()`·`_pending_planet_unlocks`)와 같고 그림·소리는 없다. `fx_callouts_enabled` false면 안 나온다. 새 게임에 초기화 (`_reset_callout_tracking()`)
5. **그림**: 명세에 없는 연출은 넣지 않는다. 고리 모양 금지 (§12-ONE.4)
   - 청소되는 젤리: 물리에서 빠진 뒤 (`Board3D.detach_orb_for_merge_visual()`) 그림만 `jelly_tap_clean_visual_time` (새 필드 **0.25**초) 동안 터진 자리로 끌려가며 작아져 사라진다 (`Orb3D.update_merge_visual()`). 별가루·빛·잔상을 더하지 않는다
   - 터치한 젤리: 지금 소폭발 연출 그대로 (`_play_blast_feedback` 세기 0.5, 소리·진동). 초록 L8·L9는 터지는 연출 없이 지금 합체 부풀기 (1.0 → 1.06 → 1.0)와 배 속 젤리만
   - 파랑: 지금 판 떨림 (`_color_frame_shakes`) 1회. 노랑·보라·주황은 더하지 않는다 (플레이 뒤 필요하면 정한다)

새 필드 (GameConfig · `default_config.tres`, 값은 Claude):

| 필드 | 타입 | 값 |
|---|---|---|
| `jelly_tap_clean_max_level` | int | 3 → **2** (추가 요구 1. 0이면 청소 없음) |
| `jelly_tap_clean_score_factor` | float | **1.0** |
| `jelly_tap_clean_visual_time` | float | **0.25** |
| `jelly_tap_grow_min_clean` | int | **3** (추가 요구 1) |
| `jelly_tap_effect_modes` | PackedInt32Array | **[BOMB, QUAKE, GROW, BONUS, MAGNET, REST]** |
| `jelly_tap_quake_speed` | float | **900.0** |
| `jelly_tap_bonus_points_per_orb` | int | **100** |
| `jelly_tap_magnet_time` | float | **0.5** |

- 예전 값 묶음 (`_apply_legacy_score_profile()`, 회귀·측정 모두)은 청소 0·모드 빈 배열 (= PUSH)로 두어 M·B·C8·D·ST·잭팟 해시 그대로. 새 기본 해시를 상수로 고정
- 그대로: 소폭발 판정 (L8부터·80px 미만 터치·반지름 + 16·입구 대기·유령·합체 중 제외), 턴 쓰기, 반경 0.3, 소폭발 점수 배율 0.5, 대폭발·잭팟·합체 규칙과 점수, 콤보·위험 배수, 생성, 물리·마찰, **합체 색 효과** (`shock_color_*` — CLASSIC에서 따라온 것, 플레이 뒤 다시 묻는다)
- 위험 (Claude):
  - 지금 소폭발보다 훨씬 강하다. #129처럼 판이 끝나지 않을 수 있다 → L2·L3으로 잰다
  - L8을 소폭발에 많이 쓰면 대폭발이 줄어 점수가 낮아질 수 있다 (§12-ONE.23 ST D-all 대폭발 3번)
  - 값 100·900·0.5는 Claude 가늠이다. 노랑이 대폭발을 밀어내는지, 지진이 더미를 실제로 푸는지, 자석이 큰 젤리를 만나게 하는지 본다
  - 자석은 판 중심으로 더미를 조이므로 관통이 커질 수 있다
  - 봇은 색을 골라 두지 못한다. 측정은 판 길이·점수 균형만 말해 주고, 재미는 사용자 플레이로 판단한다
  - 랭킹: 저장된 예전 기록은 그대로 둔다 (예전 점수와 섞인다)

**측정** (`origin/main` 위, §12-ONE.23과 같은 조건 — 시드 101~120 / 1~20, 600턴 상한, 안 끝난 판은 따로 센다):

| 이름 | 청소 | 색 효과 |
|---|---|---|
| **J** (#131, 지금 main) | 0 | PUSH (지금 그대로) |
| **C3** | L3 이하 | 전부 NONE |
| **C2** | L2 이하 | 전부 NONE |
| **E3** (새 기본) | L3 이하 | 색별 |
| **E2** | L2 이하 | 색별 |

- 봇의 소폭발: D-0 (안 씀 — 모든 이름에서 같은 판이라 J로 한 번), D-save, D-all (§12-ONE.23). 고르는 규칙을 **청소 수가 가장 많은 것, 같으면 높은 레벨, 같으면 오래된 것**으로 바꾼다 (J는 청소가 0이라 지금과 같다). 후보는 `is_jelly_tap_blast_candidate()` (초록 빈 터치 제외)
- 도구: 인자 `--jelly-tap-clean-max-level`, `--jelly-tap-effect-modes` (`push`·`none`·`color`), 프로필 J (`tests/spike/run_jolt_3d_measurement.gd`, `tests/run_jelly_physics_autoplay.ps1`, `tests/tools/run_jelly_measurement.ps1`)

1. 자동 20시드: J × D-0·D-save·D-all, C3·C2·E3·E2 × D-save·D-all. J의 턴·대폭발·소폭발 수는 #130 ST와 같아야 한다 (다르면 회신에)
2. 전략 봇 R·G·L-합체 × 20: 위 조합에서 C2만 뺀다
3. 표: 조합별 게임 오버 / 미완료, 턴 (평균·최소·최대 / 중앙값), 총점 (평균 / 중앙값), 턴당 점수, 종류별 점수 비율, 대폭발·소폭발 수 (색별), **소폭발당 청소 수** (평균·최대, 색별), 보라 소폭발과 같은 턴의 대폭발 수, 판의 공 최대, 최대 관통, 판 밖 이탈, 1.5초 강제 안정, 아끼기 ÷ 바로 쓰기 총점 비, L÷R 길이 / 점수
4. **E3의 L-합체 D-all 600턴 미완료가 3판 이상이면 회신 맨 앞에 적는다**
5. 성능: 공 100개 이상 판에서 보라 소폭발 동안 실제 창 프레임 시간 1회. 판의 공 최대가 137을 넘는 조합이 있으면 그 수로도

- 테스트:
  - 청소: 같은 색 L1~L3만 사라짐 (다른 색·같은 색 L4·유령·입구 대기는 남음), L2 설정에서 L3은 남음, 청소 0이면 #131과 같다
  - 효과별: 분홍 288px 안 다른 색 L3 이하 제거·밖은 남음·밀기, 파랑 속도 변화 900 (같은 시드면 같은 방향), 초록 질량 합·레벨 오름·상한 64·L8 빈 터치 후보 아님·L10 사라짐, 노랑 점수, 보라 0.5초 동안 중력 방향·끝난 뒤 복귀·그동안 정착 안 함, 주황 `turn_index` +1·생성 0·NEXT·THEN 그대로·다음 턴에 그 NEXT 생성
  - 점수: 위 예 1,057, 콤보 1, 위험 배수는 청소 전 점유율
  - FINAL MOVE 대기 중 색별 소폭발: FINAL MOVE를 쓰고 새 젤리 없음, 청소로 입구가 풀리면 성공
  - 안내 한 줄: 색마다 처음 한 번, 두 번째 L8에서는 안 나옴, 새 게임에 다시, 호령과 겹치면 기다림, 두 비율에서 잘리지 않음
  - 해시: M·B·C8·D·ST·잭팟 묶음 그대로, 새 기본 해시 고정
- 캡처 (두 비율, 실제 창, 실제 경로 `try_tap_blast_orb()`): 6색 × (터치 직전 · 0.1초 뒤 · 정착 뒤), 안내 한 줄 (파랑·주황), 마지막에 전체 캡처
- 기본값은 **E3**로 두고 결과를 보고한다. 청소 범위 (L2·L3)와 값은 숫자를 사용자와 본 뒤 정하고 병합한다

**#133 1차 결과 — 병합 보류, 추가 요구 1** ([PR #133](https://github.com/jeongmo-dot/gravity_orb/pull/133) `de011de`, 2026-11-05. 측정·캡처는 Codex, 검수는 Claude — Claude 재실행 없음)
- 구현은 명세대로다 (diff 대조). 테스트 336/336, 예전 해시 M·B·C8·D·ST·잭팟 상수 그대로 (회신의 "B·C8·D `2cdf7947…`"은 표기 잘못 — 테스트 상수는 B `5a525e46…`·C8 `8c1a02e9…`·D `2cdf7947…`). 캡처 `109`·`112`·`116`·`121`·`126`·`127` 직접 확인: 청소 젤리가 터진 자리로 끌려가며 작아짐, 초록 생존, 안내 한 줄 두 비율 안 잘림, 고리 없음
- J 전략 봇은 다시 재지 않고 #130 ST 원자료를 썼다. 다른 것은 잭팟 배율뿐이고 잭팟 0번이라 받아들인다. 자동 J는 #130 ST와 턴·대폭발·소폭발이 같다

자동 순서 봇 (시드 101~120, 600턴 상한):

| 조합 | 게임 오버 / 미완료 | 턴 평균 / 중앙 | 총점 평균 / 중앙 | 대폭발 | 소폭발 | 청소/회 평균·최대 |
|---|---:|---:|---:|---:|---:|---:|
| J D-save | 20 / 0 | 140.35 / 135 | 217,949 / 100,522 | 63 | 26 | 0 |
| J D-all | 20 / 0 | 179.90 / 170 | 142,913 / 108,821 | 3 | 282 | 0 |
| C3 D-all | 16 / 4 | 339.10 / 284 | 309,183 / 213,668 | 16 | 650 | 3.75 · 13 |
| C2 D-all | 16 / 4 | 330.25 / 277 | 262,209 / 207,952 | 8 | 661 | 3.23 · 11 |
| E3 D-save | 20 / 0 | 150.25 / 140 | 235,091 / 137,528 | 64 | 38 | 12.08 · 29 |
| E3 D-all | 18 / 2 | 293.65 / 240 | 391,881 / 294,181 | 34 | 1,269 | 2.71 · 20 |
| E2 D-save | 20 / 0 | 144.40 / 137 | 222,077 / 108,229 | 63 | 31 | 10.84 · 23 |
| E2 D-all | 19 / 1 | 242.70 / 210 | 285,324 / 203,698 | 24 | 1,142 | 2.27 · 16 |

전략 봇 (시드 1~20, 600턴 상한, 턴 평균 / 총점 평균):

| 조합 | R | G | L-합체 | L 미완료 |
|---|---:|---:|---:|---:|
| J D-save | 122.40 | 133.50 | 173.35 | 0 |
| J D-all | 133.70 | 148.20 | 324.60 | 1 |
| C3 D-save | 137.70 / 293,953 | 137.00 / 138,341 | 191.70 / 423,592 | 0 |
| C3 D-all | 267.50 / 215,209 | 322.45 / 271,334 | 529.95 / 362,484 | 16 |
| E3 D-save | 135.30 / 239,342 | 138.75 / 142,419 | 197.55 / 447,646 | 0 |
| E3 D-all | 220.40 / 227,404 | 293.85 / 264,572 | 524.40 / 884,741 | **15** |
| E2 D-save | 130.20 / 232,350 | 135.40 / 137,959 | 185.20 / 396,532 | 0 |
| E2 D-all | 153.95 / 156,932 | 191.50 / 241,512 | 416.05 / 735,134 | 7 |

- 해석 (Claude):
  - **L3 청소가 너무 강하다.** E3은 판을 늘려 "늘어짐"을 키운다 (자동 D-all 180 → 294턴, L-합체 미완료 15/20). 색 효과 없는 C3도 16/20이라 원인은 공통 청소다. 41턴부터 수량 5로 고정된 판에서 치우는 양이 들어오는 양을 넘는다
  - **아낄 이유가 사라졌다.** 아끼기 ÷ 바로 쓰기 총점 (자동): J 1.53, E2 0.78, E3 0.60. L-합체 D-all은 오래 살고 점수도 높다 (E3 884,741 vs D-save 447,646)
  - **초록 쏠림.** 소폭발 중 초록: 자동 E3 D-all 905/1,269 (회당 청소 1.41개), L-합체 1,955/2,825. 터져도 안 사라져 작은 초록 하나만 있어도 다시 쓸 수 있고, 중력을 그대로 둔 채 턴을 넘기는 수가 된다 (#124 "이전에 입력한 방향을 그대로 유지는 못하게"와 부딪힌다). 살아남은 초록 L8·L9가 대폭발 재료가 되어 D-all 대폭발이 늘고 (자동 C3 16 → E3 34) 점수도 뛴 것으로 보인다 (L-합체 C3 362,484 → E3 884,741 — 추정)
  - 노랑은 대폭발을 밀어내지 않는다 (소폭발 점수 비율 1.87%). 보라 같은 턴 대폭발은 자동 0·L-합체 2번인데, D-all은 L8을 모아 두지 않아 이 조건으로는 판단할 수 없다
- **명세에 없는 변경**: `Hud._update_callout()`이 `_callout_label.visible`이면 호령을 `_pending_turn_callouts`에 넣는다. 안내 한 줄을 지키려는 것이지만 콤보 호령끼리도 줄을 선다 — NICE!가 끝나야 GREAT!가 나오고, `_callout_seen`과 달리 턴 시작에 비워지지 않아 다음 턴까지 밀릴 수 있다. 이를 잡는 테스트가 없다
- 성능: 회신의 물리 프레임 (평균 9.1ms, 공 최대일 때 15.7ms)은 #121의 `--full-board-performance` 지표와 달라 비교할 수 없고, 보라 구간만 따로 잰 값도 아니다
- 사용자 (2026-11-05): 표를 본 뒤 **"L2 + 초록 3개 이상"**

**추가 요구 1**:
1. 기본 청소 레벨: `jelly_tap_clean_max_level` 3 → **2** (`GameConfig.gd`·`default_config.tres`·테스트). BOMB의 다른 색도 L2 이하
2. 초록 최소 청소 수: 새 필드 `jelly_tap_grow_min_clean` (int, **3**). 초록 L8·L9는 청소 대상이 이 수 이상일 때만 터치 후보다 (미만이면 아무 일 없음, 턴 안 씀). 1이면 1차와 같다. L10은 지금처럼 늘 터진다. 측정 인자 `--jelly-tap-grow-min-clean`
3. 호령 되돌리기: `_pending_turn_callouts`·`_show_pending_turn_callout()`과 `_update_callout()`·`_complete_callout()`의 해당 변경을 없앤다. 콤보 호령은 main처럼 앞 호령을 바로 바꾼다
4. 안내 한 줄은 **입력을 기다릴 때** 띄운다: L8 이상이 처음 생기면 큐에만 넣고, 그 턴이 끝나 `WAITING_INPUT`이 되면 띄운다 (호령과 겹치지 않고, 바로 터치할 수 있는 때다). 여러 색이면 차례로. 띄운 뒤 다음 턴 호령이 덮으면 되살리지 않는다. `_track_jelly_tap_effect_callout()`의 상수 8을 `jelly_tap_blast_min_level`로
5. 성능: `--full-board-performance`에 **공 100개 이상 판 + 보라 소폭발** 장면을 더해 #121과 같은 지표로 잰다 (전체 프레임 p50·p99, 스크립트, 스텝 수, 게임 ÷ 실제 시간)
6. 다시 재기 — 이름 **F2** (청소 L2·색별·초록 최소 3): 자동 20시드 D-save·D-all, 전략 R·G·L-합체 × 20 D-save·D-all. 1차 표와 같은 항목에 색별 소폭발 수, 보라 소폭발 수와 같은 턴 대폭발 수 (D-save 따로)를 적어 E2 옆에 놓는다. **F2의 L-합체 D-all 미완료가 3판 이상이면 회신 맨 앞에 적는다**
7. 테스트·해시·캡처: 위 2·3·4번 테스트 (초록 청소 대상 2개 터치 → 아무 일 없음·턴 그대로, 3개 → 성장. 같은 턴 콤보 3 → 5 호령이 바로 바뀌고 다음 턴으로 밀리지 않음. L8이 생긴 턴에는 안내가 없고 입력 대기 때 나옴. 두 색이면 차례로). 새 기본 해시 다시 고정, 예전 해시 그대로. 캡처 `108`~`128` 다시 (두 비율, 마지막 전체 캡처)
- 그대로: 1차의 나머지 전부. 그래도 판이 끝나지 않으면 다음 후보는 후반 압박이다 (수량 상한 5 #126을 넘어야 하므로 사용자 결정). 기본값은 F2로 두고, 숫자를 사용자와 본 뒤 병합한다

**#133 결과 — 병합** ([PR #133](https://github.com/jeongmo-dot/gravity_orb/pull/133) `3760aed`, 2026-11-06 사용자 확인. 브랜치 끝 `0988993`. 측정·캡처는 Codex, 검수는 Claude — Claude 재실행 없음)
- 구현은 추가 요구 1 그대로다 (diff 대조). 테스트 일반 329·장기 4·성능 5 통과, 예전 해시 상수 그대로, 새 기본 해시 `4c4ab4aa…`. 캡처 `114`·`116`·`126` (540×960), `127`·`128` (540×1170) 직접 확인: 작은 초록 3개를 청소한 뒤 초록이 남음, 안내 한 줄 안 잘림, 고리 없음
- 회신의 "콤보가 안내를 덮으면 되살리지 않음 — 자동 (`test_callouts`)"은 해당 테스트가 없다. 코드로는 맞다 (`_show_next_jelly_tap_effect()`가 `pop_front()`한 뒤 띄우고 다시 넣는 경로가 없다). 테스트는 #134에서 더한다

F2 자동 순서 봇 (시드 101~120, 600턴 상한):

| 조합 | 게임 오버 / 미완료 | 턴 평균 / 중앙 | 총점 평균 / 중앙 | 턴당 점수 | 대폭발 | 소폭발 | 청소/회 평균·최대 |
|---|---:|---:|---:|---:|---:|---:|---:|
| F2 D-save | 20 / 0 | 144.40 / 137 | 222,063 / 108,229 | 1,537.83 | 63 | 30 | 11.13 · 23 |
| F2 D-all | 18 / 2 | 287.95 / 243.5 | 286,938 / 220,765 | 996.49 | 34 | 765 | 3.97 · 20 |

F2 전략 봇 (시드 1~20, 600턴 상한, 턴 평균 / 총점 평균):

| 조합 | R | G | L-합체 | L 미완료 |
|---|---:|---:|---:|---:|
| F2 D-save | 130.20 / 232,322 | 135.40 / 137,959 | 185.20 / 396,503 | 0 |
| F2 D-all | 183.15 / 188,525 | 212.45 / 150,413 | 510.70 / 797,804 | **12** |

- 턴당 점수 D-save / D-all: R 1,784 / 1,029 · G 1,019 / 708 · L-합체 2,141 / 1,562 · 자동 1,538 / 996 (D-all이 27~42% 낮다). 아끼기 ÷ 바로 쓰기 총점: R 1.23 · G 0.92 · 자동 0.77 · L-합체 0.50
- 소폭발 색별 (분홍·파랑·초록·노랑·보라·주황): 자동 D-save 7·4·5·6·5·3, 자동 D-all 91·87·373·82·77·55, L-합체 D-all 181·176·611·174·162·162. 초록 비율 E3 → F2: 자동 D-all 71% → 49%, L-합체 D-all 69% → 42%. 초록 회당 청소 자동 3.08·L-합체 3.11
- 보라와 같은 턴 대폭발: 자동 D-save 0·D-all 0, L-합체 D-all 3. 전략 봇 D-save 값은 회신에 없다. 판 밖 이탈 모두 0, 최대 관통 23.55px, 강제 안정 자동 2,675 / 5,383
- 해석 (Claude):
  - **L-합체 D-all 미완료 12/20은 경고 조건 (3판)을 넘고 E2의 7/20보다 길다.** R·G도 E2보다 길다. 작은 초록 1·2개로 턴을 쓰는 손해 수가 사라져 봇이 오래 사는 것으로 보인다 (추정 — 따로 재지 않았다)
  - 초록 쏠림은 줄었다. 다만 초록은 터지지 않아 3개가 되자마자 다시 쓰는 수로 남는다 (회당 청소 3.1개)
  - D-save는 모든 봇이 끝나고 E2와 거의 같다. 소폭발을 쓰면 오래 사는 대신 턴당 점수가 낮고, 아끼기 ÷ 바로 쓰기 총점이 실력에 따라 달라진다 (R 1.23 ~ L-합체 0.50)
  - 봇은 색을 골라 두지 못한다. 재미·중반 루즈함·보라 활용은 플레이로 판단한다

성능 (`--full-board-performance`, 실제 창 540×960·VSync 끔, ms. `artifacts/full_board_performance_133_f2.json`):

| 장면 | 프레임 p50 / p99 / 최대 | 물리 모니터 p50 / p99 | 스크립트 p50 / p99 | 스텝/그리기 p99 | 게임 ÷ 실제 | draw calls p50 / p99 |
|---|---:|---:|---:|---:|---:|---:|
| ① 정지 120 | 3.564 / 5.852 / 6.137 | 2.458 / 6.005 | 1.448 / 1.715 | 1 | 0.9988 | 328 / 328 |
| ② 정지 120 + 대기 16 | 2.673 / 5.487 / 6.375 | 2.495 / 5.463 | 1.124 / 1.840 | 1 | 1.0016 | 360 / 360 |
| ③ 75턴 합체 집중 | 2.649 / 9.708 / 12.350 | 2.578 / 9.570 | 0.866 / 3.378 | 1 | 1.0035 | 329 / 370 |
| ④ 보라 소폭발 119개 (끝 101개) | 3.011 / 14.770 / 17.758 | 3.410 / 3.980 | 1.267 / 4.593 | 2 | 0.9238 | 344 / 375 |

- ④는 #121 목표 프레임 p99 16.7·물리 p99 4를 넘지 않는다. 게임 ÷ 실제 0.92·스텝 2는 0.5초 표본에서 터치 직후 잠깐 밀린 값이다. 이 장면의 판은 4색 (`% 4`)이라 보라 청소 대상이 없고 자석만 잰다
- ①·②의 물리 모니터 p99는 #121 (3.275·3.205)보다 크고 목표 4ms를 넘는다. 스크립트 p99는 #121 (1.627·1.542)과 비슷하고 프레임 p99도 여유가 있어 병합을 막지 않는다. 원인은 재지 않았다
- **빌드 규칙 위반**: Codex가 검증 빌드를 `-Debug` 없이 돌려 `build/windows/GravityOrb_v0.16.1.exe`가 이 브랜치 작업 트리로 덮였다 (회신 QA 줄, 경고 없음). §10.5.1 0.16.1 줄·#134
- 사용자 (2026-11-06): 표를 본 뒤 **"병합하고 플레이"**. 판 길이·후반 압박 (수량 상한 5 #126 넘기기)은 플레이 뒤 정한다

**#134 — Windows 빌드 0.16.2 (#133 포함)·0.16.1 복구·Release 덮어쓰기 막기·초록 안내 문구** (2026-11-06, 명세 Claude):
1. **0.16.1 복구 (맨 먼저)**: `build/windows/GravityOrb_v0.16.1.zip` 안의 `GravityOrb_v0.16.1.exe` (111,111,824바이트)로 `build/windows/GravityOrb_v0.16.1.exe`를 되돌린다. `_BUILD.txt`는 `Commit: 0081c59b45c10cdc29cae7bd74666d8787522107`, `BuiltUtc: 2026-11-02T17:42:34Z` (zip 안 exe 시각)로 고치고 `Note: restored from zip 2026-11-06 (#134)` 한 줄을 더한다. `.console.exe`와 zip은 그대로 둔다
2. **Release 덮어쓰기 막기** (`tools/build_windows.ps1`, Release만. `-Debug`는 지금 그대로): 아무것도 지우기 전에
   - `git status --porcelain`이 비어 있지 않으면 멈춘다 (`_BUILD.txt` 커밋이 실제 내용과 달라지는 것을 막는다)
   - 같은 버전 `GravityOrb_v{버전}.exe`가 이미 있으면 멈춘다. 메시지에 검증 빌드는 `-Debug`라고 적는다. 일부러 다시 만들 때만 새 스위치 `-ReplaceSameVersion` (이 검사만 푼다)
   - 테스트: `tests/test_build_script.gd`에 두 검사와 스위치를 더한다. 실제 확인: 0.16.2를 만든 뒤 같은 명령을 한 번 더 돌려 멈추고 파일 크기·시각이 그대로인 것을 회신에 적는다
3. **초록 안내 문구**: `초록 L8: 터치하면 성장` → **`초록 L8: 작은 초록 3개면 성장`** (숫자는 `jelly_tap_grow_min_clean`에서). 작은 초록이 모자랄 때 눌러도 반응이 없는 이유를 알 수 있게 한다. 나머지 다섯 문장은 그대로
4. **테스트 보강** (`tests/test_callouts.gd`): 표시 중인 안내를 콤보 호령이 덮으면 끝난 뒤 되살아나지 않고, 큐의 다음 안내는 다음 입력 대기 때 나온다
5. **버전**: `project.godot` `application/config/version` `0.16.1` → **`0.16.2`** (기획서 0.16, PATCH +1). 커밋 뒤 깨끗한 트리에서 `.\tools\build_windows.ps1` → `build/windows/GravityOrb_v0.16.2.exe` + `.console.exe` + `_BUILD.txt`
6. **보고**: 빌드 결과 줄·크기, `_BUILD.txt` 커밋 = 브랜치 끝, 내보낸 콘솔 exe 스모크 2종 (기본·`-- --mode=jelly`), 격리 창 (시작 화면·JELLY 직접 실행), 사용자 `save.cfg` 해시 전후 동일, 묶음에 `tests/`·`artifacts/`·`docs/` 없음, 래퍼 통과, 예전 해시·새 기본 해시 그대로, 0.16.1 exe 크기·zip 그대로, 캡처 `114`~`116` 두 비율 (새 문구 안 잘림)
7. **회신에 적을 것**: #132 회신의 다른 버전 파일 12개가 `build/windows/`에 없다 (§10.5.1). Codex가 지웠는지 적는다 (기록이 없으면 "모름"). 되살리지 않는다
- 그대로: 규칙·수치·그림·측정 도구, 해시, 사용자 저장 파일, 명세에 없는 연출·표시, `docs/` (회신 파일 제외)

**#134 결과 — 병합** ([PR #134](https://github.com/jeongmo-dot/gravity_orb/pull/134) `eecfcec`, 2026-11-06. 빌드 커밋 `0e6a3f7` — 같은 코드, 커밋 뒤 깨끗한 트리에서 빌드. 실행·관측은 Codex, 검수는 Claude — 테스트·빌드 재실행 없음)
- 0.16.2: `build/windows/GravityOrb_v0.16.2.exe` 111,123,264바이트, `_BUILD.txt` 커밋 = 브랜치 끝. Claude 직접 확인: 크기·`_BUILD.txt`·SHA-256 `ebeffc4b…` = 회신 값
- 0.16.1 복구: 111,111,824바이트, `_BUILD.txt` 커밋 `0081c59`·복구 Note. Claude 직접 확인: SHA-256 `878591bd…` = zip 안 exe = 회신 값, zip 해시 `3f2cf6f2…` = 회신 값
- Release 보호: 깨끗하지 않은 트리 → 종료 코드 1, 같은 버전 재실행 → 종료 코드 1·exe 그대로 (Codex 실제 명령). `-ReplaceSameVersion`은 같은 버전 검사만 푼다. 회신을 커밋한 뒤 이 스위치로 마지막 빌드를 했고 `_BUILD.txt` 커밋이 브랜치 끝과 같다
- 구현은 명세대로다 (diff 대조). `Hud._showing_jelly_tap_effect`·`_defer_jelly_tap_effect_until_next_wait`는 콤보가 덮은 뒤 다음 안내를 다음 입력 대기로 미루는 데 쓴다. `config/`·`scripts/core/`·`scripts/spike/`·`scripts/fx/` 변경 없음
- 테스트 일반 333·장기 4·성능 5, 예전 해시 6종·색 청소 기본 해시 그대로. 내보낸 exe 스모크 2종, 격리 창 (시작 화면·`--mode=jelly`), 사용자 `save.cfg` 전후 동일 (Codex). 캡처 `116` (540×960)·`115` (540×1170) 직접 확인: 새 문구 한 줄, 안 잘림, 고리 없음. 캡처의 안내는 하네스가 띄운 것이고 실제 시점은 `test_callouts`가 본다
- 못 본 것: 시작 화면 JELLY 카드 실제 클릭은 이번에도 자동화로 하지 않았다 (플레이 첫 클릭으로 확인). 다른 버전 파일 12개는 사용자가 지웠다 (2026-11-06 사용자 확인, §10.5.1)

### 12-ONE.26 같은 색 합체는 레벨 차 1까지·턴 대기 판정 규칙 정리 (#135)
사용자 (2026-11-07):
1. Claude가 지금 합체 규칙을 설명하며 턴 대기 판정에 예전 기준이 남은 것을 알림 → **"정리 명세 넘겨줘"**
2. **"이제 게임이 장기화 되니까 합체 규칙을 더 좁혀서, 1레벨 차이만 합치게 해줘"**

**지금** (0.16.2, #128 C8부터):
- 같은 색이고 레벨 차 ≤ `jelly_merge_level_gap` (**2**)이면 흡수·합체 (`ReactionRules.can_react()`·`_classify_jelly()`). 결과는 질량 합 (상한 L10 = 64), 레벨이 큰 쪽이 먹는다. 같은 레벨이면 가운데에 새 젤리
- `CollisionResolver._has_pending_jelly_reactions()` (`TurnManager._all_below_threshold()` → `has_pending_reactions()`)는 반응 잠금 중인 젤리의 짝을 따로 찾는다. 같은 색은 레벨 ±1, 다른 색은 같은 레벨만 본다. #128 (레벨 차 2)·#129 (다른 색 대폭발은 레벨 상관없이) 뒤 갱신되지 않았다. §12-ONE.21 "#128 2차 결과"의 "따로 복사된 기준 없음"은 이 함수를 놓쳤다
- 영향 (Claude 코드 읽기 — 재지 않음): 기본값에서는 거의 없다. 잠금 (`chain_reaction_delay` 0.2초)은 합체 과정 (`jelly_merge_duration` 0.3초) 시작에 걸리고, 과정이 끝나는 flush에서 풀린다 (`_advance_active_jelly_merges()` → `_queue_released_reaction_contacts()`). 과정 중에는 `has_pending_reactions()`가 `_active_jelly_merges`로 먼저 true를 돌려준다. 합체 과정이 잠금보다 짧은 값 묶음 (0이면 바로 결과)에서만 이 함수가 판정한다

**바꿀 것** (JELLY만):
1. **기본 흡수 레벨 차 2 → 1**: `jelly_merge_level_gap` **1** (`GameConfig.gd` 기본값·`default_config.tres`). 같은 색은 같은 레벨이거나 한 단계 차이일 때만 합쳐진다. 두 단계 이상 차이는 부딪히기만 한다
   - 예: L5는 L4·L5·L6과만 합쳐진다. L1은 L1·L2와만 (지금은 L3도 L1을 먹는다)
   - 그대로: 질량 계산·결과 레벨·먹는 쪽·점수·잭팟 (같은 색 L10 + L10)·합체 과정 0.3초·연쇄 잠금 0.2초
   - 그대로 (레벨 차 값을 읽지 않는다): 다른 색 대폭발 (둘 다 L8 이상, 레벨 상관없이), 터치 소폭발, 색 청소 (L2 이하), 초록 성장
2. **턴 대기 판정을 규칙 한 곳에 맞춘다**: `_has_pending_jelly_reactions()`는 짝 여부를 `_pair_can_react()` (= `ReactionRules.can_react()`)로 정한다. 레벨 범위·같은 레벨 대폭발을 따로 적지 않는다. 후보를 미리 좁힐 때는 같은 색은 `jelly_merge_level_gap`, 다른 색은 `jelly_blast_enabled_for_pair()`를 따른다. 거리 기준 (반지름 합 + `ghost_exit_overlap`)과 유령·입구 대기 제외는 그대로
   - `scripts/`·`tests/spike/`·`tests/tools/`·`tools/`에서 레벨 차나 대폭발 조건을 따로 적은 곳을 찾아 회신에 목록으로 적는다 (고친 곳, 그대로 둔 곳과 이유)
3. **해시**:
   - 예전 묶음 M `ee67b19c…`·B `5a525e46…`·C8 `8c1a02e9…`·D `2cdf7947…`·ST `f3ff9347…`·잭팟 `3254c77f…` 그대로. 기본값을 물려받아 레벨 차가 바뀌는 묶음은 그 묶음에 2를 고정한다
   - 지금 기본 (F2, `4c4ab4aa…`)은 레벨 차 2를 고정한 묶음 **F2**로 남긴다
   - 새 기본 (**G1**) 해시를 상수로 고정한다
   - 2번 정리는 해시를 바꾸지 않을 것으로 본다 (위 "영향"). 바뀌면 어느 묶음이 왜 바뀌었는지 회신에 적는다
4. **테스트**:
   - 기본값 판정: 같은 색 L1 + L2 → L3, L5 + L4 → L6 (질량 12), L10 + L9 → L10 (상한), L10 + L10 → 잭팟. 같은 색 L3 + L1·L5 + L3·L10 + L8 → 반응 없음. 다른 색 L8 + L10 → 대폭발, 다른 색 L7 + L9 → 반응 없음
   - `can_react()`와 `classify()`가 레벨 차 1·2 모두에서 같은 답
   - 대기 판정 (`jelly_merge_duration` 0 묶음 — 잠금이 실제로 쓰이게): 잠금 중 결과에 닿은 짝이 레벨 차 2 설정의 같은 색 L5·L3 → 대기 true, 레벨 차 1 설정의 같은 짝 → false, 다른 색 L8·L10 → true, 다른 색 L7·L9 → false, `jelly_blast_requires_same_level` true면 다른 색 L8·L10 → false
   - 기본값을 가정한 테스트 (`tests/test_config.gd`의 기본 레벨 차 2 등)는 새 기본값을 따른다
5. **측정 G1** (`origin/main` 위, §12-ONE.25 F2와 같은 조건 — 시드 101~120 / 1~20, 600턴 상한, 안 끝난 판은 따로 센다):
   - 자동 20시드 D-save·D-all, 전략 봇 R·G·L-합체 × 20 D-save·D-all
   - 항목: F2 표와 같은 항목 + 턴당 합체 / 레벨업, L10이 나온 판 수, 판의 공 최대. F2 숫자는 #133 회신 그대로 쓰고 (해시 같음) G1 옆에 놓는다
   - **G1의 L-합체 D-all 미완료가 3판 이상이면 회신 맨 앞에 적는다** (F2 12/20)
6. **캡처** (두 비율, 실제 창): 흡수 레벨 차에 따라 내용이 달라지는 장면 (`100~102_jelly_default_l7_l5_*` 등)은 새 기본값으로 다시 찍는다 — 같은 색 L7이 L6을 먹는 과정 0·50·100%. 이름을 바꾼 것은 회신에 적는다. 마지막에 전체 캡처
7. **빌드 0.16.3**: `project.godot` `application/config/version` `0.16.2` → **`0.16.3`** (PATCH +1). 커밋 뒤 깨끗한 트리에서 `.\tools\build_windows.ps1` (Release) → `build/windows/GravityOrb_v0.16.3.exe` + `.console.exe` + `_BUILD.txt`. 그 전 검증 빌드는 `-Debug`. 순서와 보고는 #134와 같다: 마지막 빌드의 `_BUILD.txt` 커밋 = 브랜치 끝, 회신의 크기·SHA-256 = 실제 파일, 빌드 결과 줄 (`mode=Release`), 콘솔 exe 스모크 2종 (기본·`-- --mode=jelly`), 격리 창 (시작 화면·JELLY 직접 실행), 사용자 `save.cfg` 해시 전후 동일, `build/windows/`의 0.16.1·0.16.2 파일 그대로
- 그대로: 다른 규칙·수치 전부 (생성·수량 상한 5·대폭발 L8·소폭발·색 청소 L2·초록 3·점수·물리), 그림·연출 (명세에 없는 연출 없음, 고리 모양 금지), 사용자 저장 파일, `docs/` (회신 파일 제외)
- 위험 (Claude 추정):
  - #128에서 레벨 차 1 → 2는 자동 봇 판을 8%만 늘렸다 (B 93.1 → C10 101.0턴, 그때는 소폭발·청소 없음). 되돌려도 줄어드는 폭이 비슷하게 작을 수 있다. 지금 판을 가장 길게 만드는 것은 소폭발을 바로 쓰는 경우다 (F2 자동 D-save 144.4 · D-all 288.0턴)
  - 작은 젤리가 덜 먹혀 판에 L1·L2가 더 남는다. 색 청소 (L2 이하)가 치울 것이 늘고 초록 3개 조건도 쉽게 찬다. 판을 줄이는 효과를 일부 되돌릴 수 있다
  - 합체가 줄어 점수가 낮아진다. 랭킹은 예전 기록과 섞인다
  - 그래도 길면 다음 후보는 후반 압박이다 (수량 상한 5 #126 넘기기 — 사용자 결정)
- 병합: 값은 사용자가 정했으므로 Claude 검수 뒤 병합하고 G1 숫자를 사용자에게 보인다. 단 G1이 F2보다 판을 늘리거나 자동 D-save 평균이 100턴 아래로 떨어지면 병합 전에 사용자에게 묻는다

**#135 결과 — 병합** ([PR #135](https://github.com/jeongmo-dot/gravity_orb/pull/135) `1001f14`, 2026-11-07 사용자 "그대로 병합". 브랜치 끝·빌드 커밋 `dce78a4`. 측정·캡처·빌드는 Codex, 검수는 Claude — Claude 재실행 없음)
- 구현은 명세대로다 (diff 대조): `jelly_merge_level_gap` **1** (`GameConfig.gd`·`default_config.tres`). `_has_pending_jelly_reactions()`는 같은 색 후보를 `jelly_merge_level_gap`, 다른 색 후보를 `jelly_blast_enabled_for_pair()`로 좁히고 `_group_has_touching_partner()`에서 `_pair_can_react()`로 최종 판정한다. 측정·자동 플레이 스크립트의 기본 레벨 차 1, 측정 요약에 턴당 합체·레벨업 추가. 회신의 사본 목록: 규칙 기준은 `ReactionRules` 하나, `run_jolt_3d_measurement.gd`는 값을 넣고 기록만, 테스트의 레벨 차 2는 예전 묶음·대조용
- 테스트 일반 336·장기 4·성능 5. 예전 해시 6종·F2 `4c4ab4aa…` 그대로 (`_apply_legacy_tap_profile()`과 F2 경로에 레벨 차 2 고정), 새 기본 G1 `d5175565…` (Codex). 대기 판정 테스트 (합체 과정 0, 잠금 결과에 닿은 짝): 같은 색 L5·L3은 레벨 차 2에서만 대기, 다른 색 L8·L10 대기·L7·L9 아님, 같은 레벨 제한이면 L8·L10 아님
- 0.16.3: Claude 직접 확인 — `build/windows/GravityOrb_v0.16.3.exe` 111,123,424바이트, SHA-256 `d2d0b6dd…` = 회신 값, `_BUILD.txt` 커밋 `dce78a4` = 브랜치 끝·Mode Release, 0.16.1·0.16.2 파일 그대로 (0.16.2 SHA-256 `ebeffc4b…`). Release 보호 실제 동작 (깨끗하지 않은 트리·같은 버전 재실행 → 종료 코드 1), 스모크 2종, 격리 창, 사용자 `save.cfg` 전후 동일은 Codex 관측
- 캡처 `100`·`102` (540×960) 직접 확인: 같은 색 L7이 L6을 먹고 **L8**이 된다 (+54 = L8 점수. 레벨은 닿는 순간 정해져 0% 장면부터 `><` 얼굴이고 크기만 0.3초 동안 자란다 — #127부터). 회신의 "L7만 남는"은 표기 잘못이다. 두 캡처 위쪽의 "+5,120"은 앞 장면 (잭팟) 팝업이 남은 것으로 보인다 — 캡처 하네스 문제, 플레이와 무관. 캡처를 고치는 다음 항목에서 정리

G1 자동 순서 봇 (시드 101~120, 600턴 상한):

| 조합 | 게임 오버 / 미완료 | 턴 평균 / 중앙 | 총점 평균 / 중앙 | 턴당 점수 | 턴당 합체 / 레벨업 | 대폭발 / 소폭발 | L10 나온 판 · 판의 공 최대 |
|---|---:|---:|---:|---:|---:|---:|---:|
| F2 D-save | 20 / 0 | 144.40 / 137 | 222,063 / 108,229 | 1,537.83 | 3.149 / 2.782 | 63 / 30 | 0 · 105 |
| **G1 D-save** | 20 / 0 | **101.70** / 100.5 | **29,413** / 29,296 | 289.22 | 2.537 / 2.537 | **3 / 20** | 0 · 117 |
| F2 D-all | 18 / 2 | 287.95 / 243.5 | 286,938 / 220,765 | 996.49 | 3.361 / 2.950 | 34 / 765 | 17 · 95 |
| **G1 D-all** | 20 / 0 | **107.05** / 101.5 | **34,591** / 29,517 | 323.13 | 2.615 / 2.615 | **2 / 86** | 5 · 118 |

G1 전략 봇 (시드 1~20, 600턴 상한, 턴 평균 / 총점 평균):

| 조합 | R | G | L-합체 | L 미완료 | 대폭발 (R·G·L) |
|---|---:|---:|---:|---:|---:|
| F2 D-save | 130.20 / 232,322 | 135.40 / 137,959 | 185.20 / 396,503 | 0 | 39·57·117 |
| **G1 D-save** | 94.40 / 28,240 | 100.10 / 31,659 | 109.90 / 62,732 | 0 | 0·4·11 |
| F2 D-all | 183.15 / 188,525 | 212.45 / 150,413 | 510.70 / 797,804 | 12 | 21·25·133 |
| **G1 D-all** | 98.30 / 29,033 | 102.90 / 31,130 | 119.95 / 48,528 | **0** | 0·3·5 |

- 해석 (Claude):
  - **판 길이는 해결됐다.** 모든 봇·조합이 평균 94~120턴에 끝난다. 소폭발을 늘 써도 오래 살지 못한다 (턴 D-all ÷ D-save: 자동 F2 1.99 → G1 1.05)
  - **대가: L8 이상이 드물다.** 자동 D-save 대폭발 63 → 3, 소폭발 30 → 20, 총점 −87%. 색 청소 소폭발 (#133)·대폭발 (#129·#130)·L10이 거의 나오지 않는다
  - 합체가 모두 레벨업이다 (턴당 합체 = 레벨업). B 레벨표에서 한 단계 차이 흡수는 질량 합이 늘 다음 레벨 이상이라, 흡수해도 레벨이 그대로인 경우와 그 점수 경로 (먹힌 쪽 점수)가 없어진다
  - #128 1차 B (레벨 차 1·대폭발 L10: 자동 93.1턴·24,406점·턴당 합체 2.53 = 레벨업 2.53·대폭발 0)와 거의 같은 판이다. 그때 사용자는 "레벨 차 2까지 먹기"로 넘어갔다. 지금은 대폭발이 L8부터라 조금 남는다
  - 실력 비가 줄었다: D-save L÷R 길이 / 점수 1.42 / 1.71 → 1.13 / 1.53
  - 판의 공 최대가 늘었다 (자동 105 → 117, 전략 최대 125). #121 성능 장면 (120개)과 같은 범위
  - 회신의 병합 전 질문 조건: 자동 D-save 101.70턴 (100 이상), 모든 조합이 F2보다 짧다 → 걸리지 않음. Claude는 점수·L8 이상 감소가 커서 병합 전에 사용자에게 물었다
- 사용자 (2026-11-07): Claude가 "판은 짧아졌지만 대폭발 63 → 3·점수 −87%, B와 비슷"이라고 묻자 **"그대로 병합"**
- 남은 것 (플레이 뒤): 후반 재미 (L8 이상·색 소폭발·대폭발이 드묾), 점수 크기 (랭킹에서 예전 기록과 섞임), 결정 대기 "후반 압박"은 판이 짧아져 필요 없을 수 있다. 캡처 `100~102`의 "+5,120" 잔상

### 12-ONE.27 소폭발·대폭발이 주변 젤리를 확실히 밀기 (#136)
사용자 (2026-11-07, 0.16.3 뒤): **"소폭발과 대폭발 모두 확실하게 주변 젤리들을 밀어냈으면 좋겠어"**

**지금** (코드 읽기):
- 대폭발 (`Board3D.apply_blast()` → `apply_blast_with_radius_factor()`): L8 이상은 판 전체 (`blast_push_radius_by_level` 1). 젤리마다 터진 자리에서 바깥으로 속도 변화 `blast_speed` (900 px/s) × `lerp(1, blast_far_factor 0.4, 거리 ÷ 960)` — 질량과 상관없음
- 소폭발 (`CollisionResolver.apply_jelly_tap_blast()`): 바깥으로 미는 것은 PUSH·BOMB뿐이다. 기본 색 배정에서는 **분홍 하나**만 반경 `jelly_tap_blast_radius_factor` (288px) 안을 민다 (속도 식은 대폭발과 같다). 파랑은 판 전체에 무작위 방향 900, 보라는 터진 자리로 끌기, 초록·노랑·주황은 밀지 않는다 (§12-ONE.25 "공통에서는 밀어내지 않는다")
- 밀린 뒤 바로 중력 (`gravity_strength` 3600 px/s², 레벨마다 +3.33%)이 다시 누른다. 다른 것과 부딪히지 않는다고 쳐도 위로 900 px/s 밀린 젤리는 약 112px만 오르고, 판 끝 쪽 (360 px/s)은 약 18px 오른다. 꽉 찬 판에서는 이웃과 부딪혀 (튕김 0.06) 더 짧다 (Claude 계산 — 재지 않음)

**바꿀 것** (JELLY만):
1. **모든 색 소폭발이 민다**: 새 필드 `jelly_tap_common_push` (bool, 기본 **true**). true면 색과 상관없이 소폭발마다 터진 자리에서 반경 `jelly_tap_blast_radius_factor` 안을 지금 분홍과 같은 식으로 민다
   - 터치한 젤리 자신은 밀지 않는다 (초록 L8·L9는 살아남는다). 청소된 젤리는 이미 빠져 있어 밀지 않는다
   - PUSH·BOMB는 두 번 밀지 않는다 (지금 밀기가 곧 공통 밀기)
   - 파랑 지진: 반경 안은 밀기 + 지진 (둘 다 더한다), 반경 밖은 지진만
   - 보라 자석: 밀기 → 아래 2번 무중력이 끝난 뒤 자석 `jelly_tap_magnet_time` (0.5초)을 시작한다 ("펑 밀렸다가 빨려 들어옴", 모두 0.7초). 그동안 `is_gravity_transition_active()` true
   - 초록·노랑·주황은 효과 그대로에 밀기만 더한다
   - false면 지금과 같다 (예전 묶음)
2. **밀린 젤리는 잠깐 무중력**: 새 필드 `blast_gravity_pause_time` (float 초, 기본 **0.2**). 대폭발·소폭발 밀기 (`apply_blast_with_radius_factor()`)로 속도 변화를 받은 젤리는 이 시간 동안 중력이 0이다 (`constant_force` 0). 끝나면 그때의 중력을 받는다 (중력 전환 대각선, 그 사이의 `set_gravity()`, 자석 — 무중력 중에 다시 걸리는 중력은 끝날 때까지 미룬다)
   - 지진의 무작위 속도와 합체 충격파 (`apply_shockwave()`)는 무중력을 걸지 않는다
   - 입구 대기·유령 젤리는 지금처럼 밀리지 않고 무중력도 없다
   - 다시 밀리면 시간이 처음부터. 타이머는 턴 상태와 상관없이 물리 프레임마다 준다 (1.5초 상한으로 턴이 끝나도 풀린다)
   - 무중력 중인 젤리가 있으면 `is_gravity_transition_active()` true (정착을 세지 않는다 — 자석과 같다)
   - 0이면 지금과 같다
3. **미는 속도를 올린다** (값 변경, Claude): `blast_speed` 900 → **1350**, `blast_far_factor` 0.4 → **0.5**. 소폭발·대폭발이 같은 식을 쓴다. 다른 것과 부딪히지 않는다고 칠 때 가운데 젤리는 무중력 0.2초 동안 270px, 판 끝 쪽 (675 px/s)은 135px 간다 (Claude 계산)
4. **밀림 측정** (새 도구, 실제 물리 — 방법 자유): 공 약 100개 판에서 (a) 가운데 대폭발 (다른 색 L8 + L8), (b) 가운데 소폭발 6색 각각, (c) 바닥 더미 위 노랑 L8 소폭발. 밀린 젤리마다 터진 자리에서 **바깥쪽으로 간 거리** (0.1·0.2·0.4·0.8초 뒤, 중앙값·p90), 0.4초 뒤 50px (L1 지름) 이상 간 비율, 최대 속도, 최대 관통, 판 밖 이탈. 아래 다섯 이름으로:

| 이름 | 소폭발 밀기 | `blast_speed` / `blast_far_factor` | 무중력 |
|---|---|---|---|
| K0 (지금 G1) | 분홍만 | 900 / 0.4 | 0 |
| K1 | 모든 색 | 900 / 0.4 | 0 |
| K2 | 모든 색 | 1350 / 0.5 | 0 |
| K3 | 모든 색 | 900 / 0.4 | 0.2 |
| **K4** (새 기본) | 모든 색 | 1350 / 0.5 | 0.2 |

5. **판 균형 측정 K4** (`origin/main` 위, §12-ONE.26 G1과 같은 조건·항목 — 시드 101~120 / 1~20, 600턴 상한): 자동 D-save·D-all, 전략 R·G·L-합체 × D-save·D-all. G1 숫자는 #135 회신 그대로 쓰고 옆에 놓는다. 대폭발·소폭발 직후 1초 안에 생긴 합체·대폭발 수 (밀려서 생긴 반응)를 따로 센다
6. **성능**: `--full-board-performance`에 공 100개 이상 판 + 가운데 대폭발 장면을 K0·K4로 (#121과 같은 지표)
7. **해시**: 예전 묶음 M·B·C8·D·ST·잭팟·F2·**G1** (`d5175565…`)은 `jelly_tap_common_push` false·속도 900 / 0.4·무중력 0으로 고정해 그대로. 새 기본 (K4) 해시를 상수로 고정
8. **테스트**:
   - 6색 소폭발: 반경 안 다른 젤리가 바깥쪽 속도 변화를 받고 반경 밖은 받지 않는다. 터치한 젤리 (초록 L8 생존 포함)는 밀리지 않는다. 분홍은 한 번만 민다. 파랑은 반경 안 밀기 + 지진, 밖은 지진만
   - 무중력: 밀린 젤리 `constant_force` 0이 0.2초 유지되고 끝나면 그때 중력. 그 사이 `set_gravity()`·대각선 전환이 오면 끝난 뒤 새 중력. 입구 대기·유령은 그대로. 다시 밀리면 처음부터. 0이면 지금과 같다
   - 보라: 밀기 → 무중력 0.2초 → 자석 0.5초 → 지금 중력. 그동안 정착하지 않는다
   - `jelly_tap_common_push` false면 #133과 같다
   - 해시: 예전 8종 그대로, K4 고정
9. **캡처** (두 비율, 실제 창): K0·K4 각각 (a) 대폭발과 (c) 노랑 소폭발을 0·0.1·0.2·0.4초. 마지막에 전체 캡처
10. **빌드 0.16.4**: `project.godot` 버전 `0.16.3` → **`0.16.4`**. 커밋 뒤 깨끗한 트리에서 Release. 그 전 검증 빌드는 `-Debug`. 순서·보고는 #135와 같다 (`_BUILD.txt` 커밋 = 브랜치 끝, 크기·SHA-256, 스모크 2종, 격리 창, 사용자 `save.cfg` 전후 동일, 0.16.1~0.16.3 파일 그대로)

새 필드·값 (GameConfig · `default_config.tres`, 값은 Claude):

| 필드 | 타입 | 값 |
|---|---|---|
| `jelly_tap_common_push` | bool | (새 필드) **true** |
| `blast_gravity_pause_time` | float | (새 필드) **0.2** |
| `blast_speed` | float | 900 → **1350** |
| `blast_far_factor` | float | 0.4 → **0.5** |

- 그대로: 대폭발 조건·범위 (L8 이상 판 전체)·점수, 소폭발 조건·반경 0.3·점수·턴 쓰기, 색 청소·색별 효과 (위 1번 말고), 합체 충격파·`shock_*`, 지진 속도 900, 물리 (마찰·튕김·감쇠·중력), 생성, 그림·연출 (명세에 없는 연출 없음, 고리 모양 금지), 사용자 저장 파일
- 위험 (Claude 추정):
  - 많이 날아가면 우연한 합체·대폭발이 늘어 판 길이·점수가 바뀐다. #135에서 줄인 판 길이가 다시 늘 수 있다 (5번에서 본다)
  - 빠른 속도 + 무중력으로 관통·판 밖 이탈이 늘 수 있다 (§10 안전장치). 위로 밀린 가운데 젤리는 판 절반 넘게 날 수 있다 — 너무 어지러우면 K2·K3 쪽으로 낮춘다
  - 보라 자석이 0.2초 늦게 시작한다. 파랑은 판 전체 지진에 가운데가 더 세게 밀린다
  - 성능: 판 전체가 한꺼번에 빠르게 움직인다 (6번)
- 회신 맨 앞에 적을 것: K4에서 판 밖 이탈 1회 이상 또는 최대 관통 30px 초과, K4 자동 D-save 평균 턴이 G1 (101.70)보다 20% 넘게 다름, K4 L-합체 D-all 미완료 3판 이상
- 병합: Claude 검수 뒤 병합. 위 "맨 앞" 조건이 있으면 병합 전에 사용자에게 묻는다. 세기는 사용자가 해 본 뒤 값 (`blast_speed`·`blast_far_factor`·`blast_gravity_pause_time`)으로 고친다

**#136 결과 — 병합** ([PR #136](https://github.com/jeongmo-dot/gravity_orb/pull/136) `22f1017`, 2026-11-07. 브랜치 끝·빌드 커밋 `9b20ab9`. 측정·캡처·빌드는 Codex, 검수는 Claude — Claude 재실행 없음)
- 회신 맨 앞 조건 없음: K4 판 밖 이탈 0, 최대 관통 22.68px, 자동 D-save 103.55턴 (G1 101.70, +1.8%), L-합체 D-all 미완료 0/20 → 명세대로 Claude 검수 뒤 병합
- 구현은 명세대로다 (diff 대조): `apply_jelly_tap_blast()`는 `jelly_tap_common_push`면 색과 상관없이 `apply_blast_with_radius_factor(…, orb)` (터치한 젤리 제외)를 부르고, 파랑 지진·보라 자석은 그 뒤에 따로 건다. `start_tap_magnet()`에 지연 (무중력 시간)을 더했다. `Orb3D`가 마지막으로 요청받은 중력을 기억하고 무중력이 끝나는 물리 프레임에 다시 건다 — 무중력 중의 `set_gravity_vector()` (중력 전환·자석)는 기억만 한다. 속도 변화가 실제로 생긴 젤리만 무중력. `is_gravity_transition_active()`는 자석 지연·무중력 중에도 true
- 테스트 일반 338·장기 4·성능 5. 예전 해시 8종 (M·B·C8·D·ST·잭팟·F2·G1) 그대로 — 예전 묶음은 공통 밀기 false·무중력 0·900 / 0.4로 고정. 새 기본 K4 `3e929d90…` (Codex)
- 0.16.4: Claude 직접 확인 — `build/windows/GravityOrb_v0.16.4.exe` 111,126,304바이트, SHA-256 `993ab162…` = 회신 값, `_BUILD.txt` 커밋 `9b20ab9` = 브랜치 끝·Mode Release, 0.16.1~0.16.3 파일 그대로 (0.16.3 SHA-256 `d2d0b6dd…`). Release 보호·스모크·격리 창·`save.cfg`는 Codex 관측
- 캡처 직접 확인 (540×960): 대폭발 0.4초 `132` (K0)·`140` (K4) — K4는 젤리가 벽과 위 구석까지 퍼진다. 바닥 더미 위 노랑 0.4초 `136` (K0, 밀기 없음 — 더미 그대로)·`144` (K4) — 가운데가 벌어지고 윗줄이 옆으로 조금 밀린다. 캡처의 콤보·안내 글·"+13,481" 같은 팝업은 앞 장면에서 남은 것 (#135와 같은 하네스 문제)

밀림 측정 (공 약 100개 판, 터진 자리에서 바깥쪽으로 간 거리 px. 0.4초 뒤 중앙값 / p90 · 50px 이상 비율):

| 장면 (밀린 수) | K0 (G1) | K1 모든 색 | K2 + 1350 / 0.5 | K3 + 무중력 0.2 | **K4** (기본) |
|---|---:|---:|---:|---:|---:|
| 가운데 대폭발 (80) | 131.8 / 283.3 · 71% | 131.8 / 282.3 · 71% | 181.9 / 323.3 · 94% | 194.1 / 291.8 · 100% | **204.0 / 361.3 · 100%** |
| 가운데 분홍 소폭발 (32) | 30.9 / 100.7 · 41% | 29.3 / 99.6 · 41% | 38.2 / 100.9 · 44% | 39.6 / 93.7 · 44% | **46.7 / 110.2 · 50%** |
| 가운데 노랑 소폭발 (32) | 밀기 없음 | 23.2 / 105.6 · 44% | 37.0 / 101.4 · 44% | 41.1 / 94.6 · 44% | **47.1 / 111.1 · 50%** |
| 바닥 더미 위 노랑 소폭발 (16) | 밀기 없음 | −18.6 / 28.4 · 0% | −20.2 / 30.3 · 6% | −18.5 / 30.9 · 6% | **−18.6 / 39.4 · 6%** |

- K4 다른 색 가운데 소폭발: 초록·주황 약 47~49, 파랑 50.3 (지진 더함), 보라 32.1 (0.4초에는 자석으로 되돌아오는 중 — 0.2초에는 55.8). K4 측정 최대 관통 13.6px, 이탈 0

판 균형 G1 → K4 (턴 평균 / 총점 평균, 모두 20판 게임 오버):

| 봇 | D-save | D-all |
|---|---:|---:|
| 자동 | 101.70 / 29,413 → **103.55 / 36,625** | 107.05 / 34,591 → **106.20 / 31,408** |
| R | 94.40 / 28,240 → **94.25 / 30,023** | 98.30 / 29,033 → **98.05 / 35,551** |
| G | 100.10 / 31,659 → **98.90 / 29,082** | 102.90 / 31,130 → **102.40 / 28,638** |
| L-합체 | 109.90 / 62,732 → **109.15 / 73,891** | 119.95 / 48,528 → **126.00 / 59,525** |

- 폭발 뒤 1초 안 반응 (K4): 소폭발 뒤 합체가 조금 생긴다 (자동 D-save 소폭발 24번 뒤 합체 32번, L-합체 D-all 161번 뒤 합체 200번·대폭발 1번). 판 길이는 거의 그대로 (자동 ±2%, L-합체 D-all +5%)
- 성능 (118개 판 가운데 대폭발, 실제 창 540×960, K0 / K4): 프레임 p50 5.166 / 6.051ms, p99 9.078 / 9.866ms, 물리 p99 8.023 / 6.231ms, 스크립트 p99 2.913 / 3.319ms, 스텝 1. 프레임 p99는 #121 목표 16.7ms 안. 물리 p99는 둘 다 #121 목표 4ms를 넘는다 (대폭발 장면 자체 — K4가 더 나쁘지 않다). "게임 ÷ 실제"가 1.418 / 1.275로 1을 넘는 이유는 회신에 없다 (확인 안 함)
- 해석 (Claude):
  - **대폭발은 확실히 세졌다**: 0.4초 뒤 바깥 이동 중앙값 132 → 204px, 50px 넘게 밀린 비율 71% → 100%
  - **소폭발은 이제 모든 색이 밀지만 아직 작다**: 탁 트인 곳에서도 중앙값 약 47px (L1 지름 정도), 50px 넘게 50%. 288px 밖의 밀리지 않는 젤리에 막힌다
  - **더미 위 소폭발은 거의 안 밀린다** (중앙값 음수, 50px 넘게 6%). 아래·옆 젤리는 바닥·벽 쪽으로 밀려 갈 데가 없다. L8은 대개 더미 속에 있으니 실제 플레이에서 가장 흔한 경우다. 더 세게 하려면 다음 후보: 소폭발 밀기에 중력 반대쪽 성분 더하기 (더미가 위로 터지게), 소폭발 반경·속도만 따로 올리기 — 사용자 플레이 뒤
  - 판 균형은 거의 그대로다
- 남은 것 (플레이 뒤): 소폭발 세기 (특히 더미 속), 대폭발이 너무 어지럽지 않은지, 보라 "밀었다가 끌기"가 읽히는지. 캡처 하네스의 앞 장면 잔상 (#135부터)

### 12-ONE.28 소폭발은 위로 터지게·들어오는 공 줄이기·합치는 레벨 다시 보기 (#137)
사용자 (2026-11-07, 0.16.4 뒤):
1. **"소폭발도 위로 터지게"**
2. **"한 턴에 들어오는 공 수 줄이기"**
3. **"합치는 레벨 고민"**

**지금**:
- 소폭발 밀기 (#136): 터진 자리에서 바깥으로 `blast_speed` 1350 × `lerp(1, 0.5, 거리 ÷ 288)`, 0.2초 무중력. 더미 위에서 터지면 아래·옆 젤리는 바닥·벽 쪽으로 밀려 거의 안 움직인다 (0.4초 뒤 50px 넘게 6%, §12-ONE.27)
- 들어오는 공 (#126, L1 기준 비용 — L2는 2): 1~10턴 1, 11턴부터 10턴마다 +1, **41턴부터 5** (`spawn_count_per_turn` 1·`spawn_count_ramp_turns` 10·`spawn_count_max` 5)
- 합치는 레벨 (#135 G1): 같은 색 레벨 차 ≤ 1. 판 약 100턴, L8 이상이 드물다 (자동 D-save 대폭발 20판에 4번·소폭발 24번, K4). 레벨 차 2 (F2)는 L8 이상이 흔했지만 (대폭발 63번) 소폭발을 늘 쓰면 판이 288턴까지 늘었다

**Claude 생각 (3번)**:
- 2번과 3번은 판 길이와 L8 이상 빈도를 함께 바꾼다. 공이 덜 들어오면 판이 길어지고 젤리가 클 시간이 생긴다. 그래서 G1의 "L8 이상이 안 나옴"이 덜할 수 있지만, 레벨 차 2와 같이 쓰면 판이 다시 너무 길어질 수 있다 → **둘을 같이 재고 표를 보고 고른다**
- 새 후보 **H6 — 큰 젤리만 두 단계 아래를 먹는다**: 같은 색이면 레벨 차 1은 지금처럼 늘 합쳐지고, 레벨 차 2는 큰 쪽이 **L6 이상**일 때만 (L6이 L4를, L7이 L5를, L8이 L6을, L10이 L8을 먹는다). 작은 젤리는 지금처럼 한 단계만이라 판은 작은 젤리로 차서 압박이 남고, 큰 젤리는 빨리 자라 L8 이상 (대폭발·색 소폭발)이 돌아오기를 노린다
- 반대 ("작은 젤리만 두 단계" — L3이 L1을 먹음)는 고르지 않았다. 작은 젤리를 치우는 효과는 2번 (공 줄이기)과 겹친다

**바꿀 것** (JELLY만):
1. **소폭발은 위로 터진다**: 새 필드 `jelly_tap_lift_speed` (float px/s, 기본 **900**). 0보다 크면 소폭발 밀기 (`jelly_tap_common_push`로 모든 색, #136)의 속도 변화를 이렇게 바꾼다 (대폭발은 그대로):
   - 바깥 방향에서 **중력 쪽 성분은 버린다** (바닥·벽으로 밀어 넣지 않는다). 남은 방향 × `blast_speed × lerp(1, blast_far_factor, 거리 ÷ R)` — 바로 아래 젤리는 이 부분이 0
   - 여기에 **중력 반대쪽**으로 `jelly_tap_lift_speed × lerp(1, blast_far_factor, 거리 ÷ R)`을 더한다. 중력은 그 순간 판 중력 (`Board3D._actual_gravity_direction`)
   - 무중력 0.2초 (#136)·터치한 젤리 제외·보라 자석 지연은 그대로
   - 다른 것과 부딪히지 않는다고 칠 때 가운데 젤리는 무중력 동안 위로 180px, 그 뒤 약 112px 더 오른다 (Claude 계산)
   - 0이면 #136과 같다
2. **들어오는 공 줄이기**: 기본값은 `spawn_count_max` 5 → **4**로 둔다 (31턴부터 4). 최종 값은 아래 측정을 보고 사용자와 정한다
3. **합치는 레벨 H 규칙**: 새 필드 `jelly_merge_wide_gap_min_level` (int, 기본 **0** = 끔). 0보다 크면 같은 색 합체 조건을 `|레벨 차| ≤ jelly_merge_level_gap` **또는** (`|레벨 차| = jelly_merge_level_gap + 1` 이고 큰 쪽 레벨 ≥ 이 값)으로 넓힌다. `ReactionRules.can_react()`·`_classify_jelly()` 두 곳만 읽는다 (#135처럼 대기 판정도 `can_react()`를 따른다). 질량·결과 레벨·먹는 쪽·점수 식은 그대로. 측정 인자 `--jelly-merge-wide-gap-min-level`
4. **측정 — 3 × 3** (`origin/main` 위, 1번 켠 코드로, §12-ONE.26과 같은 조건 — 시드 101~120 / 1~20, 600턴 상한, 안 끝난 판은 따로 센다):

| 이름 | 들어오는 공 상한 (`spawn_count_max`) | 합치는 레벨 |
|---|---|---|
| S5-G1 / S4-G1 / S3-G1 | 5 / **4** / 3 | 레벨 차 1 (지금) |
| S5-G2 / S4-G2 / S3-G2 | 5 / 4 / 3 | 레벨 차 2 (F2 규칙) |
| S5-H6 / S4-H6 / S3-H6 | 5 / 4 / 3 | 레벨 차 1 + L6 이상은 2 |

   - 봇: 자동 D-save·D-all, 전략 R D-save, L-합체 D-save·D-all (9개 × 5 × 20판)
   - 항목: 게임 오버 / 미완료, 턴 평균·중앙·최소·최대, 총점 평균·중앙, 턴당 점수, 턴당 합체 / 레벨업, **L8 이상이 나온 판 수와 판당 L8 이상 생성 수**, L10이 나온 판, 대폭발 / 소폭발 수, 판의 공 최대, 최대 관통 / 이탈, D-save L÷R 길이 / 점수
   - S5-G1은 1번 (위로 터짐)만 다른 지금 값이다. K4 (#136)와 나란히 놓아 1번이 판을 얼마나 바꾸는지 본다
   - 이름마다 한 줄 표 (자동 D-save·D-all과 L-합체 D-all이 먼저). 미완료가 3판 이상인 칸은 굵게
5. **밀림 측정 — 위로 터짐** (#136 도구): 가운데·바닥 더미 위 노랑 소폭발을 `jelly_tap_lift_speed` **0 (K4) / 600 / 900 / 1200**으로. #136 항목에 **중력 반대쪽으로 간 거리** (0.1·0.2·0.4·0.8초, 중앙값·p90)와 0.4초 뒤 50px 이상 비율을 더한다. Claude 목표: 더미 위 50px 이상 비율 6% → 절반 이상
6. **해시**: 예전 묶음 9종 (M·B·C8·D·ST·잭팟·F2·G1·K4 `3e929d90…`)은 `jelly_tap_lift_speed` 0·`jelly_merge_wide_gap_min_level` 0·각자의 `spawn_count_max`로 고정해 그대로. 새 기본 해시 고정
7. **테스트**:
   - 위로 터짐: 중력 아래일 때 터진 자리 바로 아래 젤리는 위로만, 옆 젤리는 옆 + 위, 위 젤리는 위로 (중력 쪽 성분 없음). 중력이 왼쪽이면 "위"는 오른쪽. 반경 밖·터치한 젤리는 그대로. 대폭발은 바뀌지 않는다. 0이면 #136과 같다
   - H 규칙: `jelly_merge_wide_gap_min_level` 6에서 같은 색 L6 + L4 흡수 (→ L6, 질량 16), L7 + L5 흡수, L5 + L3 반응 없음, L6 + L3 반응 없음, 다른 색은 그대로. 0이면 #135와 같다. `can_react()` = `classify()`
   - 들어오는 공: 상한 4면 31턴부터 4, 상한 3이면 21턴부터 3
8. **캡처** (두 비율, 실제 창): 바닥 더미 위 노랑 소폭발 lift 0·900을 0·0.1·0.2·0.4초. 마지막에 전체 캡처
- 기본값: 1번 켬 (900), 2번 상한 4, 3번 끔 (G1) — **S4-G1**으로 두고 결과를 보고한다. 2·3번 최종 값은 표를 사용자와 본 뒤 정하고, 같은 PR에서 추가 요구로 값을 바꾼 뒤 빌드 0.16.5를 만든다 (이번에는 Release 빌드 없음, 검증 빌드는 `-Debug`)
- 그대로: 대폭발 밀기, 무중력·속도 값 (#136), 색별 효과·색 청소, 생성 램프 간격 10턴·시작 수 1·L2 비율, 대폭발 조건, 점수, 물리, 그림·연출 (명세에 없는 연출 없음, 고리 모양 금지), 사용자 저장 파일
- 위험 (Claude 추정):
  - 위로 터진 젤리가 떨어지며 우연한 합체가 늘 수 있다 (1번만 다른 S5-G1 대 K4로 본다)
  - 공을 줄이면 판이 길어진다. G2와 같이 쓰면 #133 F2처럼 끝나지 않는 판이 나올 수 있다
  - H6은 새 규칙이라 "어떤 것끼리 합쳐지나"가 덜 직관적일 수 있다 (L6부터 갑자기 두 단계 아래를 먹음)
  - 봇은 재미를 모른다. 표는 판 길이·L8 이상 빈도·점수 균형만 말해 준다

**#137 1차 결과 — 사용자 선택 S4-G1, 추가 요구 1** ([PR #137](https://github.com/jeongmo-dot/gravity_orb/pull/137) `ce2ed5d`, 2026-11-07. 측정·캡처는 Codex, 검수는 Claude — Claude 재실행 없음)
- 구현은 명세대로다 (diff 대조): 소폭발 경로만 `apply_blast_with_radius_factor(…, apply_tap_lift = true)`. 바깥 방향의 중력 쪽 성분이 양수일 때만 빼고, 중력 반대쪽으로 `jelly_tap_lift_speed × lerp(1, blast_far_factor, d ÷ R)`을 더한다. 대폭발 (`apply_blast`)은 그대로. H 규칙은 `can_react()`·`_classify_jelly()`에 같은 식
- 테스트 340/4/5, 예전 해시 9종 그대로, 새 기본 (S4-G1 + lift 900) `bc5951c0…` 고정. CLASSIC 생성 진행 해시 `1ded23b4…` → `cd9b8fed…` (상한 4 때문 — CLASSIC은 옛 모드). 검증 빌드는 `mode=Debug`만, `build/windows/GravityOrb_v0.16.4.exe` SHA-256 `993ab162…` 그대로 (Claude 확인)
- 캡처 `149`·`152`·`153` (Claude 직접): lift 0은 더미가 그대로, lift 900은 더미 윗줄이 위로 떠오른다. 앞 장면의 점수 팝업·콤보가 남은 것은 알려진 캡처 도구 문제
- **빈틈 (명세 탓)**: `CollisionResolver._has_pending_jelly_reactions()`가 같은 색 후보 레벨을 `±jelly_merge_level_gap`만 훑는다. H 규칙 짝 (L6 + L4)은 막 합쳐져 잠긴 동안 대기 판정에 잡히지 않아, 합체 전에 턴이 끝날 수 있다. 명세가 "`ReactionRules` 두 곳만 읽는다"고 적어 생긴 빈틈이다. 기본값 (H 끔)에는 영향이 없고, 아래 H6 숫자는 조금 어긋났을 수 있다

위로 터짐 (노랑 소폭발, 중력 반대쪽으로 간 거리 중앙값 / p90 px):

| lift | 장면 | 0.1초 | 0.2초 | 0.4초 | 0.8초 | 0.4초 50px 이상 | 최대 관통 | 이탈 |
|---:|---|---:|---:|---:|---:|---:|---:|---:|
| 0 (K4) | 가운데 | -13.8 / 52.0 | -35.0 / 94.2 | -29.4 / 82.5 | -27.9 / 61.1 | 25.0% | 6.1 | 0 |
| 0 (K4) | 더미 위 | 15.3 / 22.9 | 24.2 / 36.1 | 29.8 / 44.0 | 40.0 / 79.0 | 6.2% | 14.5 | 0 |
| 600 | 더미 위 | 38.2 / 56.0 | 78.0 / 106.6 | 102.8 / 135.9 | 102.4 / 145.6 | 87.5% | 14.8 | 0 |
| **900** | 가운데 | 53.6 / 107.3 | 49.4 / 116.0 | -4.4 / 50.4 | -34.7 / 33.5 | 15.6% | 6.9 | 0 |
| **900** | **더미 위** | 55.1 / 73.9 | 116.1 / 143.0 | **154.3 / 207.8** | 131.2 / 157.0 | **100%** | 14.7 | 0 |
| 1200 | 더미 위 | 70.5 / 91.6 | 145.1 / 182.2 | 214.4 / 256.5 | 137.8 / 187.0 | 100% | 14.6 | 0 |

- 목표 (더미 위 50px 이상 6% → 절반 이상)는 600부터 넘는다. 900 그대로. 가운데 장면은 위로 떴다가 0.4초쯤 제자리로 돌아온다

3 × 3 (자동 시드 101~120, 전략 시드 1~20, 600턴 상한. 턴은 평균, `미완료 n`은 600턴까지 안 끝난 판. 마지막 세 칸은 자동 D-save):

| 이름 | 자동 D-save | 자동 D-all (최대) | R D-save | L-합체 D-save | L-합체 D-all | L8 이상 판 / 판당 | 대폭발 / 소폭발 | 총점 평균 |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| K4 (#136, 참고) | 103.55 | 106.20 | 94.25 | 109.15 | 126.00 | — | 4 / 24 | 36,625 |
| S5-G1 | 103.00 | 109.05 (147) | 94.05 | 109.15 | 115.95 | 15 / 1.5 | 4 / 22 | 33,374 |
| **S4-G1** | **124.85** | **138.85 (219)** | **116.80** | **129.85** | **164.75** | **18 / 2.35** | **11 / 24** | **35,568** |
| S3-G1 | 161.95 | 248.45 (441) | 150.20 | 192.55 | 301.80 · 미완료 2 | 20 / 2.7 | 11 / 32 | 37,349 |
| S5-G2 | 145.05 | 290.85 · 미완료 2 | 133.25 | 189.20 | **508.65 · 미완료 11** | 20 / 8.5 | 56 / 44 | 166,615 |
| S4-G2 | 241.45 | **546.40 · 미완료 16** | 166.60 | **371.60 · 미완료 5** | **600 · 미완료 20** | 20 / 18.35 | 145 / 40 | 319,162 |
| S3-G2 | **523.95 · 미완료 11** | **570.65 · 미완료 18** | 297.30 · 미완료 1 | **587.10 · 미완료 19** | **600 · 미완료 20** | 20 / 42.95 | 363 / 33 | 514,475 |
| S5-H6 | 120.05 | 149.20 (251) | 108.80 | 132.75 | 236.30 · 미완료 1 | 20 / 4.5 | 25 / 36 | 119,693 |
| S4-H6 | 156.40 | 274.70 (530) | 133.35 | 178.15 | **514.20 · 미완료 13** | 20 / 7.05 | 44 / 37 | 111,774 |
| S3-H6 | 247.20 | **545.55 · 미완료 15** | 187.75 | **370.55 · 미완료 4** | **598.20 · 미완료 19** | 20 / 11.3 | 84 / 49 | 121,211 |

- 해석 (Claude):
  - 위로 터짐은 판 균형을 거의 바꾸지 않는다 (S5-G1 대 K4: 자동 D-save 103.0 대 103.55턴, 대폭발 4 대 4)
  - G2는 상한을 줄이면 끝나지 않는 판이 된다 (S4-G2 자동 D-all 16/20). S5-G2도 L-합체 D-all 11/20
  - H6도 상한 4·3에서는 늘 터치하는 봇이 끝나지 않는다 (S4-H6 L-합체 D-all 13/20)
  - 다섯 봇 100판이 모두 끝나는 것은 S5-G1·S4-G1뿐이다. S4-G1은 판이 약 21% 길어지고 (자동 D-save 103 → 125턴), L8 이상이 나온 판 15 → 18·판당 1.5 → 2.35, 대폭발 4 → 11
  - 최대 관통은 S4-G2 L-합체 D-all (600턴 판) 33.9px가 이 표에서 가장 크다 (#136 K4 22.68px). S4-G1은 21.2px, 이탈은 모든 칸 0
- 사용자 (2026-11-07): 표를 본 뒤 **S4-G1** (Claude 추천)

**추가 요구 1** (같은 브랜치·PR):
1. 값 확정 — PR 기본값 그대로: `spawn_count_max` **4**, `jelly_merge_level_gap` 1, `jelly_tap_lift_speed` **900**, `jelly_merge_wide_gap_min_level` **0** (필드는 측정용으로 남긴다)
2. 대기 판정 범위: `CollisionResolver._has_pending_jelly_reactions()`의 같은 색 후보 레벨 범위가 `ReactionRules.can_react()`가 허용하는 같은 색 레벨 차를 모두 덮게 한다 (`jelly_merge_wide_gap_min_level > 0`이면 ±(`jelly_merge_level_gap` + 1)). 짝 판정은 지금처럼 `_pair_can_react()`. 레벨 차를 따로 적은 곳이 또 있으면 회신에 목록
3. 테스트: 레벨 차 1·H6에서 막 합쳐져 잠긴 같은 색 L6이 L4에 닿아 있으면 `has_pending_reactions()` true, 같은 조건의 L5 + L3은 false, `jelly_merge_wide_gap_min_level` 0이면 L6 + L4도 false
4. 해시: 모두 그대로 (기본은 H 끔) — 예전 9종, S4-G1 lift `bc5951c0…`, CLASSIC 생성 진행 `cd9b8fed…`
5. 측정·캡처는 다시 하지 않는다 (H6 숫자는 기록으로 남긴다)
6. 버전 **0.16.5**, 커밋 뒤 깨끗한 트리에서 Release (그 전 검증 빌드는 `-Debug`). 보고는 #136과 같다 — exe·console 크기·SHA-256, `_BUILD.txt` 커밋 = 브랜치 끝, 내보낸 console 스모크, 묶음 금지 패턴, `save.cfg` 불변, 0.16.1~0.16.4 파일 그대로
- 그대로: 1차의 나머지 전부. 병합은 Claude 검수 뒤

**#137 결과 — 병합** ([PR #137](https://github.com/jeongmo-dot/gravity_orb/pull/137) `2aab05c`, 2026-11-07 사용자 "S4-G1". 브랜치 끝·빌드 커밋 `62db2c1`. 측정·캡처·빌드는 Codex, 검수는 Claude — Claude 재실행 없음)
- 추가 요구 1은 명세대로다 (diff 대조): `_has_pending_jelly_reactions()`의 같은 색 후보 범위가 `jelly_merge_wide_gap_min_level > 0`이면 ±(gap + 1), 짝은 지금처럼 `_pair_can_react()`. `test_pending_jelly_reactions_follow_merge_gap_and_blast_rule`에 H6 L6 + L4 대기 true·L5 + L3 false·H 0 L6 + L4 false를 더했다. 레벨 차를 따로 적은 곳은 이 함수와 `ReactionRules` 두 곳뿐 (Codex 검색). 기본값은 H 끔이라 새 분기를 타지 않는다 — 해시 모두 그대로 (Codex)
- 회신의 `run_tests.ps1` 줄 (340/4/5, 92.993초)은 1차 회신과 글자까지 같다. 추가 요구 1 뒤의 전체 실행 기록인지 회신만으로는 알 수 없다 (새 단언은 기존 테스트 함수 안이라 개수는 그대로가 맞다). 바뀐 코드는 H가 켜졌을 때만 쓰는 범위 한 줄이라 받아들인다
- 0.16.5: Claude 직접 확인 — `build/windows/GravityOrb_v0.16.5.exe` 111,127,296바이트, SHA-256 `08d41488…` = 회신 값, console `2a3b31dc…`, `_BUILD.txt` 커밋 `62db2c1` = 브랜치 끝·Mode Release. 병합 커밋 `2aab05c`의 트리 = `62db2c1`. 0.16.1~0.16.4 파일 그대로 (0.16.4 SHA-256 `993ab162…`). Release 보호·스모크·묶음 검사·`save.cfg`는 Codex 관측
- 확정 값: `spawn_count_max` **4** (31턴부터 4), `jelly_merge_level_gap` 1, `jelly_tap_lift_speed` **900**, `jelly_merge_wide_gap_min_level` 0
- 남은 것 (플레이 뒤): 위로 튄 젤리가 어지럽지 않은지, 판 길이 (봇 약 125턴)가 늘어지지 않는지, L8 이상이 충분히 보이는지. 캡처 하네스의 앞 장면 잔상 (#135부터)

### 12-ONE.29 소폭발은 사방으로 크게 (#138)
사용자 (2026-11-07, 0.16.5 뒤): **"위로 터지는게 아니라 사방으로 크게"**

**지금** (0.16.5, 코드 읽기):
- 소폭발 밀기 (`CollisionResolver.apply_jelly_tap_blast()` → `Board3D.apply_blast_with_radius_factor(…, apply_tap_lift = true)`): 반경 `jelly_tap_blast_radius_factor` 0.3 (288px), 속도 `blast_speed` 1350 × `lerp(1, blast_far_factor 0.5, 거리 ÷ R)`. 중력 쪽 성분을 빼고 중력 반대쪽으로 `jelly_tap_lift_speed` 900을 더한다 (#137) — 사용자가 원하지 않은 모양
- 같은 `jelly_tap_blast_radius_factor`가 분홍 폭탄 (BOMB)의 다른 색 청소 반경 (`_jelly_tap_clean_targets()`)과 소폭발 그림 크기 (반응의 `blast_radius_factor` → `FeedbackDirector._play_blast_feedback()`)에도 쓰인다
- 사방으로 밀던 #136 (lift 0)의 밀림: 가운데 노랑 소폭발 0.4초 뒤 바깥 이동 중앙값 47px (50px 이상 50%), 바닥 더미 위 노랑 −18.6px (6%). 가운데 대폭발 204px (100%) (§12-ONE.27). 반경 288px 밖의 밀리지 않는 젤리에 막혀 짧다

**바꿀 것** (JELLY 소폭발 밀기만):
1. **위로 터짐 끄기**: `jelly_tap_lift_speed` 900 → **0** (사방으로 — #136과 같은 방향). 필드와 코드는 남긴다
2. **소폭발 전용 반경**: 새 필드 `jelly_tap_push_radius_factor` (float, 판 한 변 비율, 기본 **0.5** = 480px). 소폭발 밀기의 반경과 거리 감쇠의 R만 이 값을 쓴다. 0이면 `jelly_tap_blast_radius_factor`를 쓴다 (= 0.16.5). 분홍 폭탄 청소 반경과 소폭발 그림 크기는 지금처럼 `jelly_tap_blast_radius_factor` 0.3 그대로
3. **소폭발 전용 속도**: 새 필드 `jelly_tap_push_speed` (float px/s, 기본 **1800**). 소폭발 밀기의 `blast_speed` 자리에 쓴다 (`× lerp(1, blast_far_factor, 거리 ÷ R)` 그대로). 0이면 `blast_speed`를 쓴다 (= 0.16.5). 대폭발은 지금처럼 `blast_speed` 1350
   - 다른 것과 부딪히지 않는다고 칠 때 가운데 젤리는 무중력 0.2초 동안 360px, 반경 끝 (900 px/s)은 180px 간다 (Claude 계산). 터진 자리 가까이는 대폭발 (1350)보다 세게 밀지만, 대폭발은 판 전체를 민다
   - 무중력 0.2초·터치한 젤리 제외·분홍 한 번·파랑 밀기 + 지진·보라 밀기 → 무중력 → 자석은 #136 그대로
4. **밀림 측정** (#136·#137 도구): 공 약 100개 판에서 (a) 가운데 노랑 L8 소폭발, (b) 바닥 더미 위 노랑 L8 소폭발, (c) 가운데 대폭발 (T3에서 한 번 — K4와 같은지). 밀린 수, 터진 자리에서 **바깥쪽으로 간 거리** (0.1·0.2·0.4·0.8초, 중앙값·p90), 0.4초 뒤 50px 이상·100px 이상 비율, 최대 속도, 최대 관통, 판 밖 이탈. 아래 이름으로:

| 이름 | `jelly_tap_lift_speed` | 반경 | 속도 |
|---|---:|---:|---:|
| L9 (0.16.5 지금) | 900 | 0.3 | 1350 |
| T0 (#136 방향) | 0 | 0.3 | 1350 |
| T1 | 0 | 0.5 | 1350 |
| T2 | 0 | 0.3 | 1800 |
| **T3** (새 기본) | 0 | **0.5** | **1800** |
| T4 | 0 | 0.7 | 1800 |

   - Claude 목표: T3 가운데 0.4초 중앙값 100px 이상 (#136 47px), 바닥 더미 위 50px 이상 비율 절반 이상 (#136 6%)
5. **판 균형 측정 T3** (`origin/main` 위, §12-ONE.28 3 × 3과 같은 조건·항목 — 시드 101~120 / 1~20, 600턴 상한): 자동 D-save·D-all, 전략 R D-save, L-합체 D-save·D-all. §12-ONE.28 S4-G1 줄 (lift 900) 옆에 놓는다
6. **해시**: 예전 묶음 10종 (M·B·C8·D·ST·잭팟·F2·G1·K4·S4-G1 lift `bc5951c0…`)은 새 두 필드 0으로 고정해 그대로. CLASSIC 생성 진행 `cd9b8fed…` 그대로. 새 기본 (T3) 해시 고정
7. **테스트**:
   - T3, 중력 아래: 터진 자리에서 400px (0.3 밖·0.5 안) 젤리가 바깥쪽으로 `1800 × lerp(1, 0.5, 400 ÷ 480)`을 받고, 500px은 받지 않는다. 바로 아래 젤리는 아래쪽 (사방 — 위로 바꾸지 않음). 터치한 젤리는 그대로
   - 대폭발은 `blast_speed` 1350·레벨 반경 그대로
   - 분홍 폭탄: 400px의 다른 색 L2는 청소되지 않고 밀린다 (청소 반경 0.3 그대로)
   - 새 두 필드 0 + lift 900이면 0.16.5와 같다
8. **캡처** (두 비율, 실제 창): (a) 가운데 노랑과 (b) 바닥 더미 위 노랑을 L9·T0·T3 각각 0·0.1·0.2·0.4초. 마지막에 전체 캡처. 이 장면들은 앞 장면의 점수 팝업·호령·콤보를 지운 뒤 찍는다 (캡처 도구만 — 게임 코드는 그대로)
9. **빌드 0.16.6**: `project.godot` 버전 `0.16.5` → **`0.16.6`**. 커밋 뒤 깨끗한 트리에서 Release (그 전 검증 빌드는 `-Debug`). 보고는 #136과 같다 (exe·console 크기·SHA-256, `_BUILD.txt` 커밋 = 브랜치 끝, 내보낸 console 스모크, 묶음 금지 패턴, `save.cfg` 불변, 0.16.1~0.16.5 파일 그대로)

새 필드·값 (GameConfig · `default_config.tres`, 값은 Claude):

| 필드 | 타입 | 값 |
|---|---|---|
| `jelly_tap_lift_speed` | float | 900 → **0** |
| `jelly_tap_push_radius_factor` | float | (새 필드) **0.5** (0 = `jelly_tap_blast_radius_factor`) |
| `jelly_tap_push_speed` | float | (새 필드) **1800** (0 = `blast_speed`) |

- 그대로: 대폭발 (조건·범위·속도 1350·점수), `blast_far_factor` 0.5, 무중력 0.2, 소폭발 조건·점수·턴 쓰기, 색 청소·색별 효과·분홍 폭탄 청소 반경 0.3, 지진 900, 자석 0.5, 소폭발 그림 크기, 생성 (상한 4)·합치는 레벨 (차 1), 물리, 그림·연출 (명세에 없는 연출 없음, 고리 모양 금지), 사용자 저장 파일
- 위험 (Claude 추정):
  - 터진 자리 가까이는 대폭발보다 세게 민다. 소폭발이 대폭발보다 크게 보일 수 있다 (4번 (a)와 (c)를 비교한다)
  - 많이 날아가면 우연한 합체가 늘어 판 길이·점수가 바뀐다 (5번)
  - 빠른 속도로 관통·이탈이 늘 수 있다
  - 소폭발 그림 (반경 0.3)보다 밀리는 범위 (0.5)가 넓다. 그림은 사용자가 해 본 뒤 정한다
  - 더미 속에서는 사방으로 밀어도 아래·옆 젤리가 바닥·벽에 막힌다 (#136). 반경을 넓혀 더미 윗부분이 함께 밀리기를 노린다
- 회신 맨 앞에 적을 것: T3에서 판 밖 이탈 1회 이상 또는 최대 관통 30px 초과, T3 가운데 노랑 0.4초 중앙값이 대폭발 (c)보다 큼, T3 자동 D-save 평균 턴이 S4-G1 (124.85)보다 20% 넘게 다름, T3 L-합체 D-all 미완료 3판 이상
- 병합: Claude 검수 뒤 병합. "맨 앞" 조건이 있으면 병합 전에 사용자에게 묻는다. 세기는 사용자가 해 본 뒤 값으로 고친다

**#138 결과 — 병합** ([PR #138](https://github.com/jeongmo-dot/gravity_orb/pull/138) `80c3c9c`, 2026-11-07 사용자 "병합" (관통 경고를 들은 뒤). 브랜치 끝·빌드 커밋 `93e19f9`. 측정·캡처·빌드는 Codex, 검수는 Claude — Claude 재실행 없음)
- 회신 맨 앞 경고: T3 가운데 장면 최대 관통 34.0px (> 30). L9·T0~T4 모두 같은 34.0px이다 — 측정 장면이 처음부터 벽에 걸친 100개 배치라 생긴 값이고 T3 탓이 아니다. 판 균형 100판의 최대 관통 21.16px = S4-G1, 이탈 0. 다른 경고 없음 (T3 가운데 40.4px < 대폭발 158.8px, 자동 D-save +2.4%, L-합체 D-all 미완료 0). Claude가 병합 전에 물음 → 사용자 "병합"
- 구현은 명세대로다 (diff 대조): `apply_jelly_tap_blast()`가 `jelly_tap_push_radius_factor` (0이면 `jelly_tap_blast_radius_factor`)로 밀고, `apply_blast_with_radius_factor()`는 소폭발 경로 (`apply_tap_lift` 인자 true)에서만 `jelly_tap_push_speed` (0이면 `blast_speed`)를 쓴다. 청소 반경·그림 `blast_radius_factor`는 0.3 그대로. 테스트 341/4/5 — 400px 젤리 `1800 × lerp(1, 0.5, 400 ÷ 480)`, 아래 젤리는 아래로, 500px은 없음, 대폭발 1350, 분홍 400px 다른 색 L2는 밀리고 청소되지 않음. 예전 해시 10종·CLASSIC 생성 진행 그대로, T3 `7a20210c…` (Codex)
- 0.16.6: Claude 직접 확인 — `build/windows/GravityOrb_v0.16.6.exe` 111,127,664바이트, SHA-256 `2b1f5275…` = 회신 값, `_BUILD.txt` 커밋 `93e19f9` = 브랜치 끝·Mode Release, 병합 커밋 트리 = `93e19f9`. 0.16.1~0.16.5 파일 그대로 (0.16.5 SHA-256 `08d41488…`). Release 보호·스모크·묶음 검사·`save.cfg`는 Codex 관측
- 캡처 직접 확인 (540×960, 앞 장면 잔상 없음): 가운데 24개 배치 0.2초 — `173` (T3) 사방 벽까지 퍼진다, `165` (T0) 중간에서 멈춘다. 바닥 더미 위 — `177`·`178` (T3) 더미 윗부분이 좌우로 크게 벌어진다, `169` (T0) 거의 그대로

밀림 측정 (공 약 100개 판, 터진 자리에서 바깥쪽으로 간 거리 px. 0.4초 뒤 중앙값 / p90 · 50px / 100px 이상 비율):

| 이름 | 가운데 노랑 | 바닥 더미 위 노랑 |
|---|---:|---:|
| L9 (0.16.5, 위로 900) | 19.1 / 123.4 · 44% / 25% | 4.5 / 109.7 · 21% / 14% |
| T0 (0.3 / 1350) | 23.1 / 100.1 · 31% / 13% | 5.2 / 93.8 · 14% / 3% |
| T1 (0.5 / 1350) | 34.6 / 115.9 · 39% / 16% | 6.5 / 55.0 · 16% / 3% |
| T2 (0.3 / 1800) | 20.6 / 106.7 · 38% / 13% | 4.0 / 88.6 · 14% / 3% |
| **T3 (0.5 / 1800)** | **40.4 / 116.9 · 41% / 16%** | **7.1 / 64.2 · 16% / 5%** |
| T4 (0.7 / 1800) | 28.3 / 112.1 · 36% / 16% | 6.2 / 52.1 · 12% / 2% |
| 대폭발 (T3에서) | 158.8 / 304.7 · 89% / 73% | — |

판 균형 S4-G1 (0.16.5) → T3 (턴 평균 / 총점 평균, 모두 20판 게임 오버):

| 봇 | S4-G1 | T3 |
|---|---:|---:|
| 자동 D-save | 124.85 / 35,568 | **127.85 / 44,279** |
| 자동 D-all | 138.85 / 35,344 | **148.40 / 67,395** |
| R D-save | 116.80 / 28,849 | **116.40 / 29,755** |
| L-합체 D-save | 129.85 / 70,641 | **130.15 / 70,157** |
| L-합체 D-all | 164.75 / 56,990 | **168.75 / 54,590** |

- 해석 (Claude):
  - 꽉 찬 판에서는 Claude 목표 (가운데 100px·더미 위 절반)에 못 미친다. 벽과 이웃 젤리에 막힌다. 반경이 속도보다 크게 듣고 (T1 34.6 > T2 20.6), 0.7 (T4)은 0.5보다 덜 밀린다
  - 이번 측정 장면은 #136 (가운데 노랑 K4 47.1px·대폭발 204px)과 달라 숫자를 바로 비교할 수 없다
  - 빈 곳이 있는 판 (캡처)에서는 사방으로 크게 퍼진다 — 사용자가 말한 모양
  - 판 균형은 거의 그대로다 (자동 D-all 점수 +91%는 대폭발 4 → 9)
- 남은 것 (플레이 뒤): 꽉 찬 판에서도 충분히 큰지, 대폭발보다 커 보이지 않는지, 소폭발 그림 (반경 0.3)이 밀리는 범위 (0.5)보다 작아 어색한지. 측정 도구 가운데 장면의 처음 관통 34px

### 12-ONE.30 색은 4가지로·네 색 소폭발 효과 다시 정리 (#139)
사용자 (2026-11-07):
1. **"색상 종류 지금 6가지 인거 4가지로 줄이자"**
2. (0.16.6 플레이, 초록 L8이 터치되지 않음) "녹색은 터치가 안되네?" → Claude: 작은 초록 3개 조건 (#133 추가 요구 1) → **"녹색도 터질 수 있게 함"** → Claude가 세 안 (조건부·늘 커짐·늘 사라짐)을 물음 → **"늘 사라짐"**
3. **"4개의 색깔 터짐 효과 다시 정리"** → Claude 표 → **"폭탄·지진·휴식·자석"** (Claude 추천)

**지금** (코드 읽기):
- 색 수: TURN·JELLY가 함께 쓰는 `turn_start_colors` 4·`turn_color_unlock_turns` [30, 60] (`GameConfig.color_count_for_turn()`, `Spawner._draw_candidate_for_turn()`). 1~29턴은 4색 (색 번호 0~3 = 분홍·파랑·초록·노랑), **30턴에 보라, 60턴에 주황**. 새 색이 열리는 턴에는 묶음의 첫 젤리를 그 색으로 고정하고 (`newly_unlocked_color_for_turn()`), HUD가 NEXT·THEN 칸을 반짝인다 (`Hud._track_preview_unlocks()`). 판이 약 128턴이라 판의 대부분은 5~6색이다
- 색별 효과 (`jelly_tap_effect_modes` [2, 3, 4, 5, 6, 7]): 분홍 폭탄 (BOMB)·파랑 지진 (QUAKE)·초록 성장 (GROW — 터치한 젤리가 살아남아 청소한 작은 초록을 먹고, 작은 초록 3개 이상일 때만 터치 후보)·노랑 보너스 (BONUS — 청소 1개당 +100)·보라 자석 (MAGNET)·주황 휴식 (REST — 그 턴 새 젤리 없음). 모든 색 공통: 같은 색 L2 이하 청소 + 사방 밀기 (#138)
- 안내 한 줄 (`Hud.JELLY_TAP_EFFECT_CALLOUTS`)은 **색 번호**로 문구가 정해져 있다 (초록은 `초록 L8: 작은 초록 %d개면 성장`)
- 효과 로직은 효과 값으로 갈린다 (`CollisionResolver.apply_jelly_tap_blast()`·`is_jelly_tap_blast_candidate()`, `TurnManager` REST, `ScoreManager` BONUS, `FeedbackDirector` QUAKE·GROW) — 배정만 바꾸면 색을 따라간다

**바꿀 것**:
1. **4색**: `turn_color_unlock_turns` [30, 60] → **[]**. 판 내내 분홍·파랑·초록·노랑 (지금 처음 4색 그대로). 새 색 고정·반짝임은 일어나지 않는다. 같은 필드를 쓰는 CLASSIC (옛 모드)도 4색이 된다
2. **효과 다시 나누기**: `jelly_tap_effect_modes` [2, 3, 4, 5, 6, 7] → **[2, 3, 7, 6, 1, 1]**

| 색 | 지금 | 새 기본 |
|---|---|---|
| 분홍 | 폭탄 | 폭탄 (그대로) |
| 파랑 | 지진 | 지진 (그대로) |
| 초록 | 성장 | **휴식** — 그 턴 새 젤리가 들어오지 않는다 |
| 노랑 | 보너스 | **자석** — 밀기 → 무중력 0.2초 → 0.5초 동안 터진 자리로 끌기 |
| 보라·주황 | 자석·휴식 | NONE (공통만 — 4색이라 나오지 않는다) |

   - 성장·보너스는 기본 배정에서 빠진다 (코드·`jelly_tap_grow_min_clean`·`jelly_tap_bonus_points_per_orb`는 그대로 남긴다). 그래서 **모든 색에서 터치한 젤리는 사라지고**, 초록 L8·L9도 작은 초록 수와 상관없이 늘 터치 후보다 (작은 초록 3개 조건은 GROW에만 걸려 있었다)
   - 휴식 (초록)은 #133 그대로: 그 턴 NEXT 묶음이 들어오지 않고 다음 턴에 그 NEXT가 들어온다. 이제 60턴 전에도 나와 생성 램프 경계 (11·21·31턴)에 걸칠 수 있다. **미리보기에 보인 묶음이 그대로 들어와야 한다** (미리보기 = 실제). 지금 구현이 경계에서 어떻게 하는지 회신에 적고, 다르면 미리보기 = 실제가 되게 고친다
3. **안내 한 줄**: 문구를 색 번호가 아니라 **그 색의 효과**로 만든다 — `<색> L8: 터치하면 <효과>` (폭탄·지진·보너스·자석·휴식, NONE·PUSH는 `청소`, GROW는 지금 문구 `작은 <색> N개면 성장`). 기본값에서는 `분홍 L8: 터치하면 폭탄`·`파랑 L8: 터치하면 지진`·`초록 L8: 터치하면 휴식`·`노랑 L8: 터치하면 자석`
4. **판 균형 측정** (`origin/main` 위, §12-ONE.28 3 × 3과 같은 조건·항목 — 시드 101~120 / 1~20, 600턴 상한). 봇: 자동 D-save·D-all, 전략 R D-save, L-합체 D-save·D-all. 항목에 **색별 소폭발 수**·**청소/회 평균**·**휴식으로 건너뛴 턴 수**를 더한다:

| 이름 | 색 | 효과 배정 | `spawn_count_max` |
|---|---|---|---:|
| C6 (0.16.6) | 6 ([30, 60]) | 지금 | 4 |
| C4 | 4 ([]) | 지금 (초록 성장·노랑 보너스) | 4 |
| **C4E** (새 기본) | 4 ([]) | 폭탄·지진·휴식·자석 | 4 |
| C4E-S5 | 4 ([]) | 폭탄·지진·휴식·자석 | 5 |

   - C4는 색만 줄인 효과를 따로 보려는 것, C4E-S5는 판이 너무 길어질 때의 후보다
5. **해시**: 예전 JELLY 묶음 (M·B·C8·D·ST·잭팟·F2·G1·K4·S4-G1 lift·T3 `7a20210c…`)은 [30, 60]·지금 효과 배정으로 고정해 그대로. CLASSIC 생성 진행 해시 (`cd9b8fed…`)는 바뀐다 — 새 값으로 고정하고 회신에 적는다. 새 기본 (C4E) 해시 고정
6. **테스트**:
   - 4색: 기본값에서 `color_count_for_turn()`이 1·29·30·60·600턴 모두 4, `newly_unlocked_color_for_turn()`이 30·60턴에 -1. 기본값 생성 600턴 동안 색 번호 4·5가 나오지 않는다. JELLY 기본 판에서 새 색 반짝임이 없다. [30, 60]이면 지금과 같다
   - 효과: 기본값에서 색 0~3이 BOMB·QUAKE·REST·MAGNET. 초록 L8에 작은 초록 0개여도 터치 후보이고, 터지면 사라지고 턴을 쓰며 그 턴 생성이 없다. 다음 턴에 미리보기 묶음이 들어온다. 램프 경계 (30턴에 휴식)에서도 미리보기 = 실제. 노랑 터치 → 밀기·무중력·자석 순서
   - 안내 문구: 기본값 네 색 문구, 배정을 바꾸면 문구도 효과를 따른다
7. **캡처** (두 비율, 실제 창): 전체 캡처를 새 기본값으로. 새 장면: 초록 휴식 (터치 전·후의 NEXT·THEN·TURN), 노랑 자석 0·0.2·0.4·0.7초, 네 색 안내 한 줄. 보라·주황·새 색 반짝임을 직접 만들어 찍는 장면은 고정 장면으로 남긴다 (지우지 않는다) — 목록을 회신에
8. **빌드 0.16.7**: `project.godot` 버전 `0.16.6` → **`0.16.7`**. 커밋 뒤 깨끗한 트리에서 Release (그 전 검증 빌드는 `-Debug`). 보고는 #136과 같다 (0.16.1~0.16.6 파일 그대로)

- 그대로: 색 그림·표시 색·시작 4색 순서, 공통 청소 (같은 색 L2 이하)·사방 밀기 (#138), 분홍 폭탄 반경 0.3, 지진 900, 자석 0.5초, 휴식 동작 (2번 경계 말고), 생성 비율·상한 4·램프, 합치는 레벨 (차 1), 대폭발, 점수, 물리, 그림·연출 (명세에 없는 연출 없음, 고리 모양 금지), 사용자 저장 파일
- 위험 (Claude 추정):
  - 휴식이 60턴 전부터 자주 나온다 (초록이 판의 약 4분의 1). 판이 길어질 수 있다 — #133 E3처럼 소폭발을 늘 쓰는 봇이 끝나지 않을 수 있다 (C4E L-합체 D-all)
  - 같은 색이 자주 만나 합체가 늘고, 청소가 판의 약 4분의 1을 치워 세진다
  - 대폭발은 다른 색 L8 이상 둘이 만나야 해서 줄 수 있다
  - 성장·보너스가 사라진다. 랭킹 (턴)이 예전 기록과 섞인다
- 회신 맨 앞에 적을 것: C4E L-합체 D-all 미완료 3판 이상, C4E 자동 D-save 평균 턴이 C6과 30% 넘게 다름, 휴식이 램프 경계에서 미리보기와 다르게 들어옴 (고치기 전 관측 포함)
- 병합: Claude 검수 뒤 병합. "맨 앞" 조건이 있으면 병합 전에 사용자에게 묻는다 (C4E-S5와 함께)

**#139 결과 — 병합** ([PR #139](https://github.com/jeongmo-dot/gravity_orb/pull/139) `bdbdce4`, 2026-11-08 사용자 "그대로 병합" (판 길이 경고를 들은 뒤). 브랜치 끝·빌드 커밋 `7a9d2d0`. 측정·캡처·빌드는 Codex, 검수는 Claude — Claude 재실행 없음)
- 회신 맨 앞 경고 두 건: C4E 자동 D-save 평균 367.50턴 = C6 127.85턴의 +187% (경고선 30%), C4E L-합체 D-all 20/20판 600턴 미완료 (경고선 3판). 휴식 램프 경계 경고는 없음. Claude가 병합 전에 물음 (C4E-S5 함께) → 사용자 "그대로 병합" (Claude 추천 — 봇과 사람의 체감이 달라 0.16.7 플레이로 판단)
- 구현은 명세대로다 (diff 대조): 기본값 두 개 (`GameConfig.gd`·`default_config.tres`)와 `Hud._jelly_tap_effect_callout_text()` — 색 이름 (`JELLY_NAMES`, 네 색 추가) + `jelly_tap_effect_for_color()` → `JELLY_TAP_EFFECT_NAMES` (PUSH·NONE `청소`), GROW는 예전 문구, 레벨은 `jelly_tap_blast_min_level`. 효과·생성·`TurnManager` 코드는 바뀌지 않았다
- 휴식 램프 경계: 지금 구현이 이미 미리보기 = 실제다 (고칠 것 없음). 29턴에 초록 휴식 → TURN 30, NEXT·THEN 그대로 → 31턴 입력에 휴식 전 NEXT 3개가 그대로 들어온다. 그래서 휴식 한 번마다 생성 램프가 한 턴 늦어진다. `test_default_yellow_magnet_and_green_rest_preserve_ramp_preview`로 고정
- 테스트 343/4/5. 예전 JELLY 해시 묶음 (M·B·C8·D·ST·잭팟·F2·G1·K4·S4-G1 lift·T3 `7a20210c…`)은 `[30, 60]`·예전 배정을 주입해 그대로, C4E `4a0c467d…` 고정, CLASSIC 생성 진행 `cd9b8fed…` → `52ae7da7…` (CLASSIC도 4색) (Codex)
- 0.16.7: Claude 직접 확인 — `build/windows/GravityOrb_v0.16.7.exe` 111,128,240바이트, SHA-256 `b5252ac0…` = 회신 값, `_BUILD.txt` 커밋 `7a9d2d0` = 브랜치 끝·Mode Release, 병합 커밋 트리 = `7a9d2d0` 트리. 0.16.1~0.16.6 파일 19개 그대로. 검증 빌드 `mode=Debug`. Release 보호·스모크·묶음 검사·`save.cfg`는 Codex 관측
- 캡처 직접 확인 (540×960·540×1170): `180` → `181` 초록 휴식 전후 NEXT `분홍/분홍/초록`·THEN `파랑/노랑/노랑/노랑` 그대로, TURN 30. `182` → `185` 노랑 자석 0.7초에 주변 8개가 가운데로 모인다. `186`~`189` 네 색 문구가 색 글자색과 맞고 잘리지 않는다. 흠: `180`의 TURN 칸이 29가 아니라 앞 장면 값 207이다 — 캡처 장면이 `turn_index`만 바꾸고 HUD를 갱신하지 않은 것 (게임 영향 없음)

판 균형 (평균 턴 · 600턴 미완료 판 수, 각 20판):

| 봇 | C6 (0.16.6) | C4 (색만 4) | **C4E (0.16.7)** | C4E-S5 |
|---|---:|---:|---:|---:|
| 자동 D-save | 127.85 · 0 | 360.65 · 4 | **367.50 · 4** | 184.75 · 0 |
| 자동 D-all | 148.40 · 0 | 575.70 · 19 | **560.05 · 18** | 542.55 · 16 |
| R D-save | 116.40 · 0 | 232.40 · 0 | **234.65 · 0** | 139.70 · 0 |
| L-합체 D-save | 130.15 · 0 | 562.35 · 17 | **563.20 · 17** | 360.65 · 5 |
| L-합체 D-all | 168.75 · 0 | 600 · 20 | **600 · 20** | 578.85 · 18 |

- 자동 D-save 점수 평균 C6 44,279 → C4E 527,712 (약 12배), L8 이상 판당 2.55 → 31.50
- 소폭발 색 비율 (L-합체 D-all): C6 초록 115/205 (56%) → C4E 분홍·파랑·초록·노랑 279/263/265/265 (각 약 25%). 터치당 청소 C6 3.97 → C4E 3.39. 휴식으로 건너뛴 턴 C4E L-합체 D-all 265 (판당 약 13)
- 해석 (Claude):
  - 판이 길어진 건 **색 수** 때문이다 — C4 (효과 그대로) ≈ C4E. 같은 색이 자주 만나 합체가 늘고 L8 이상이 많아지며, 청소 한 번이 판의 약 4분의 1 색을 치운다. 효과 배정은 판 길이를 거의 바꾸지 않는다
  - 초록 3개 조건이 사라져 소폭발이 네 색에 고르게 나뉜다
  - L8 이상을 늘 터치하면 거의 끝나지 않는다 (지배 전략 위험). 한 턴 공 최대 5 (C4E-S5)로도 18/20판이 끝나지 않아 생성량만으로는 막지 못한다
  - 점수가 약 12배라 랭킹이 예전 기록과 섞인다
- 남은 것 (플레이 뒤): 판이 너무 길지 않은가, 늘 터치하면 끝나지 않는가. 길면 다음 항목 후보 — 한 턴 공 최대 5 (자동 D-save 184.75턴, +44.5%), 청소를 L1만으로, 늘 터치 억제 (뒤 둘은 측정 안 함). 캡처 `180` TURN 칸 갱신

### 12-ONE.31 청소는 L1만·색마다 자리 조건 (#140)
사용자 (2026-11-08, #139 병합 뒤):
1. Claude가 4색 판 길이 후보로 "청소를 L1만으로"를 설명 → **"청소를 항상 하는 것이 아니라, 다른 조건을 만드는게 좋을 것 같아. 색깔별로 다르면 더 좋고. 그리고 l1만 청소하는게 좋을 것 같고"**
2. Claude가 세 안 (효과 따라 자리·개수 문턱·맞닿은 사슬)을 물음 → **"효과 따라 자리"** (Claude 추천)
3. 안내 한 줄에 조건도 적을지 → **"조건도 짧게"** (Claude 추천)

**지금** (코드 읽기, 0.16.7):
- L8 이상 터치 → `CollisionResolver._jelly_tap_clean_targets()`: **같은 색 L1·L2 판 전체** (`jelly_tap_clean_max_level` 2) + 분홍 폭탄이면 터진 자리에서 `jelly_tap_blast_radius_factor` 0.3 × `board_size` 960 = 288px 안의 다른 색 L2 이하. 유령·입구 대기·반응 잠김은 뺀다. 청소된 젤리는 0.25초 동안 터진 젤리 쪽으로 끌려가며 작아진다
- 판 좌표는 가운데가 원점, 벽은 ±480 (`Board3D` 반 변 = `board_size × 0.5`), +y가 아래. 지금 중력 방향은 `Board3D.gravity_direction()`, 입구는 중력 반대편 벽
- 노랑 자석 (`Board3D._apply_tap_magnet_gravity()`)은 **판 전체**를 터진 자리로 끈다 — 범위가 없다
- 4색 판 균형 (§12-ONE.30): 터치 한 번에 판의 약 4분의 1 색을 치워 판이 C6의 약 3배 (자동 D-save 127.85 → 367.50턴), 늘 터치하면 거의 끝나지 않는다

**바꿀 것**:
1. **청소는 L1만**: `jelly_tap_clean_max_level` 2 → **1** (같은 색 청소·분홍 덤 모두)
2. **색마다 자리 조건** — 새 필드 `jelly_tap_clean_zone_rule` (bool, 기본 **true**). true이면 효과별로 아래 조건을 만족하는 L1만 청소한다. false이면 0.16.7 규칙 그대로 (같은 색 판 전체 + 분홍 덤)

| 효과 (기본 색) | 청소 대상 (L1만) | 기준 |
|---|---|---|
| BOMB (분홍) | **모든 색** L1 (분홍 포함) | 터진 자리에서 중심까지 ≤ `jelly_tap_blast_radius_factor` 0.3 × 960 = **288px** (지금 분홍 덤과 같은 거리 계산). 판 전체 같은 색 청소는 없다 |
| QUAKE (파랑) | 같은 색 L1 | **바닥 (지금 중력 쪽 벽)에 닿은 것** — 판 어디든. `젤리 중심 · 중력 방향 + 젤리 반지름 ≥ 480 − jelly_tap_quake_floor_margin` (새 필드, **8px**). 다른 젤리 위에 얹힌 것은 아니다 |
| REST (초록) | 같은 색 L1 | **입구 쪽** — 입구 벽 (중력 반대편)에서 중심까지 ≤ `jelly_tap_rest_clean_band_factor` (새 필드, **0.4**) × 960 = **384px** (판의 위 40%, 중력이 아래일 때) |
| MAGNET (노랑) | 같은 색 L1 | 터진 자리에서 중심까지 ≤ `jelly_tap_magnet_clean_radius_factor` (새 필드, **0.5**) × 960 = **480px** (밀렸다가 끌려오는 범위 — 소폭발 밀기 반경과 같은 값) |
| GROW·BONUS·NONE·PUSH | 같은 색 L1 판 전체 | 지금 규칙 (기본 배정에 없음) |

   - **조건이 하나도 안 맞아도 터치는 된다** (사용자 "늘 사라짐" 유지): 그 색 효과·사방 밀기·턴 쓰기·터진 젤리 사라짐·점수는 그대로, 청소만 0개. 터치 후보 판정 (`is_jelly_tap_blast_candidate()`)은 바뀌지 않는다 (GROW만 지금처럼 청소 수 조건)
   - 거리·바닥 판정은 **터치한 순간** (밀기 전) 자리로 한다. 지진은 지금 중력 방향 기준이고, 터치는 입력 대기 중에만 되므로 중력 전환 중은 없다
   - 청소 그림 (0.25초 끌려가며 작아짐)·점수 (`jelly_tap_clean_score_factor`)·제외 규칙 (유령·입구 대기·반응 잠김)은 그대로. 새 연출 없음
3. **안내 한 줄에 조건** (`Hud._jelly_tap_effect_callout_text()`, 규칙이 true일 때):
   - `분홍 L8: 폭탄 · 주변 L1 청소`
   - `파랑 L8: 지진 · 바닥 파랑 L1 청소`
   - `초록 L8: 휴식 · 입구 쪽 초록 L1 청소`
   - `노랑 L8: 자석 · 끌린 노랑 L1 청소`
   - 형식: `<색> L<최소 레벨>: <효과> · <조건> L<청소 최대 레벨> 청소` — BOMB `주변`, QUAKE `바닥 <색>`, REST `입구 쪽 <색>`, MAGNET `끌린 <색>`. GROW·BONUS·NONE·PUSH와 규칙 false는 0.16.7 문구 그대로. 두 비율에서 잘리면 글자 크기를 바꾸지 말고 회신 맨 앞에 적는다
4. **판 균형 측정** (`origin/main` 위, §12-ONE.30과 같은 봇·시드 101~120 / 1~20·600턴 상한·항목 — 색별 터치 수·색별 청소/터치 평균·**색별 청소 0개 터치 비율**·휴식 턴 수 추가):

| 이름 | 청소 규칙 | `jelly_tap_clean_max_level` |
|---|---|---:|
| C4E (0.16.7, 다시 잼) | 판 전체 (false) | 2 |
| C4E-L1 | 판 전체 (false) | 1 |
| Z2 | 자리 (true) | 2 |
| **Z1** (새 기본) | 자리 (true) | 1 |

   - C4E는 §12-ONE.30 표와 같아야 한다 (회귀 확인). C6 (0.16.6)은 §12-ONE.30 값을 기준으로 쓴다 (다시 재지 않는다)
   - C4E-L1은 레벨만, Z2는 자리만 바꾼 효과를 따로 본다
5. **해시**: 예전 JELLY 묶음 (M·B·C8·D·ST·잭팟·F2·G1·K4·S4-G1 lift·T3 `7a20210c…`·C4E `4a0c467d…`)은 규칙 false·L2를 주입해 그대로. 새 기본 Z1 해시 고정. CLASSIC 생성 진행 `52ae7da7…` 그대로
6. **테스트**:
   - 분홍: 288px 안 다른 색·같은 색 L1 청소, 300px L1·288px 안 L2는 남음
   - 파랑: 중력 아래에서 바닥에 닿은 파랑 L1은 판 양 끝까지 청소, 다른 젤리 위에 얹힌 파랑 L1·바닥의 다른 색 L1은 남음. 중력 왼쪽이면 왼쪽 벽 기준
   - 초록: 입구 벽에서 384px 안 초록 L1 청소, 밖은 남음. 중력이 바뀌면 입구 쪽도 바뀐다
   - 노랑: 480px 안 노랑 L1 청소, 밖은 남음
   - 조건 0개: 네 색 모두 터치 후보, 터진 젤리 사라짐, 효과·턴 쓰기 그대로 (초록은 그 턴 생성 없음), 청소 0
   - 규칙 false·L2이면 0.16.7과 같다 (C4E 해시). 안내 문구 네 줄과 규칙 false 문구
7. **캡처** (두 비율, 실제 창): 전체 캡처를 새 기본값으로. 새 장면 — 네 색마다 조건에 맞는 L1·안 맞는 L1·조건 안의 L2를 함께 놓고 터치 전·청소가 끝난 뒤 (0.3초), 네 색 안내 한 줄. #139 `180` 장면의 TURN 칸이 앞 장면 값 (207)으로 남는 것을 고친다 (캡처 도구만 — HUD 턴 칸 갱신)
8. **빌드 0.16.8**: `project.godot` 버전 `0.16.7` → **`0.16.8`**. 커밋 뒤 깨끗한 트리에서 Release (그 전 검증 빌드는 `-Debug`). 보고는 #136과 같다 (0.16.1~0.16.7 파일 그대로)

- 그대로: 4색, 효과 배정 `[2, 3, 7, 6, 1, 1]`·효과 값 (지진 900·자석 0.5초·휴식), 터치 후보 조건, 사방 밀기 (#138), 소폭발 그림 (반경 0.3), 청소 그림·점수 계산, 생성 비율·상한 4·램프, 합치는 레벨, 대폭발, 물리, 그림·연출 (명세에 없는 연출 없음, 고리 모양 금지), 사용자 저장 파일
- 위험 (Claude 추정):
  - 청소가 크게 줄어 판이 C6보다 짧아질 수도 있다 (4색 합체 이득과 청소 감소가 맞선다)
  - 파랑 (바닥에 닿은 L1)·초록 (입구 쪽)은 판 모양에 따라 0개인 터치가 많을 수 있다 — 색별 0개 비율로 본다
  - 분홍이 다른 색 L1까지 치워 네 색 중 가장 셀 수 있다
- 회신 맨 앞에 적을 것: C4E 다시 잰 값이 §12-ONE.30 표와 다름, Z1 자동 D-save 평균 턴이 C6 127.85턴의 ±30% 밖 (89.5 미만 또는 166.2 초과), Z1 L-합체 D-all 600턴 미완료 3판 이상, Z1에서 청소 0개 터치 비율이 90% 이상인 색, 안내 한 줄이 잘림
- 병합: Claude 검수 뒤 병합. "맨 앞" 조건이 있으면 병합 전에 사용자에게 묻는다 (Z2·C4E-L1과 함께)

**#140 결과 — 병합** ([PR #140](https://github.com/jeongmo-dot/gravity_orb/pull/140) `264c85a`, 2026-11-08 사용자 "병합 + 초록 조건 다시" (경고 세 건을 들은 뒤). 브랜치 끝·빌드 커밋 `0e40f0a`, 병합 커밋 트리 = `0e40f0a` 트리. 측정·캡처·빌드는 Codex, 검수는 Claude — Claude 재실행 없음)
- 회신 맨 앞 경고 세 건: Z1 자동 D-save 평균 353.70턴 = C6 127.85턴의 +177% (범위 89.5~166.2), Z1 L-합체 D-all 20/20판 600턴 미완료 (경고선 3판), Z1 초록 청소 0개 터치 572/594 = 96.3% (경고선 90%). C4E 회귀·안내 잘림 경고는 없음. Claude가 병합 전에 물음 → 사용자 "병합 + 초록 조건 다시" (Claude 추천) → 초록 조건 "위쪽 초록 L1 2개" (Claude 추천, §12-ONE.32)
- 구현은 명세대로다 (diff 대조): `CollisionResolver._matches_jelly_tap_clean_rule()` — 규칙 false면 `같은 색 or (BOMB and 거리 ≤ 288)` (= 0.16.7), true면 BOMB 거리 ≤ 288 모든 색, QUAKE 같은 색·`중심 · g + 접촉 반지름 ≥ 480 − 8`, REST 같은 색·`중심 · g + 480 ≤ 384`, MAGNET 같은 색·거리 ≤ 480, 나머지 같은 색. 레벨 상한·제외 규칙·`stable_spawn_id` 정렬은 `_jelly_tap_clean_targets()` 그대로. `Hud._jelly_tap_effect_callout_text()`는 규칙 true일 때 네 효과만 `<색> L8: <효과> · <조건> L1 청소`
- 테스트 345/4/5. 예전 JELLY 해시 묶음 (T3 `7a20210c…`·C4E `4a0c467d…` 포함)·CLASSIC 생성 진행 `52ae7da7…` 그대로, 새 Z1 `4be04897…` 고정 (Codex)
- 0.16.8: Claude 직접 확인 — `build/windows/GravityOrb_v0.16.8.exe` 111,130,272바이트, SHA-256 `0b2254cf…` = 회신 값, `_BUILD.txt` 커밋 `0e40f0a` = 브랜치 끝·Mode Release. 0.16.1~0.16.7 파일 22개 그대로 (모두 25개). 검증 빌드 `mode=Debug`. Release 보호·스모크·묶음 검사·`save.cfg`는 Codex 관측
- 캡처 직접 확인 (540×960): `191` → `192` 분홍 — 288px 안 분홍·파랑 L1이 사라지고 밖 분홍 L1·안 파랑 L2는 남는다. `193` → `194` 파랑 — 바닥 양쪽 파랑 L1이 사라지고 떠 있는 파랑 L1·파랑 L2·바닥 분홍 L1은 남는다. `195` → `196` 초록 — 입구 띠 안 초록 L1만 사라지고 띠 바로 밖 L1·L2는 남는다. `197` → `198` 노랑 — 480px 안 노랑 L1이 사라지고 밖 L1·L2는 남는다. `188` 가장 긴 초록 문구가 540 폭 안 (양 끝 약 13px 여유). `180`·`181` TURN 30 (입력 대기 중 `turn_index + 1`, 터치 뒤 정착 전 `turn_index`). 흠: `192`~`198`에 앞 장면 점수 팝업·칭찬 글자·콤보가 남는다 (캡처 도구, 게임 영향 없음)

판 균형 (평균 턴 · 600턴 미완료 판 수, 각 20판):

| 봇 | C6 (0.16.6) | C4E (0.16.7) | C4E-L1 | Z2 | **Z1 (0.16.8)** |
|---|---:|---:|---:|---:|---:|
| 자동 D-save | 127.85 · 0 | 367.50 · 4 | 358.15 · 4 | 358.55 · 4 | **353.70 · 4** |
| 자동 D-all | 148.40 · 0 | 560.05 · 18 | 583.15 · 19 | 590.30 · 19 | **600 · 20** |
| R D-save | 116.40 · 0 | 234.65 · 0 | 226.00 · 0 | 223.90 · 0 | **220.80 · 0** |
| L-합체 D-save | 130.15 · 0 | 563.20 · 17 | 564.05 · 17 | 563.00 · 17 | **562.40 · 17** |
| L-합체 D-all | 168.75 · 0 | 600 · 20 | 600 · 20 | 600 · 20 | **600 · 20** |

- Z1 색별 (다섯 행 합, 터치 / 청소 / 청소÷터치 / 0개 비율): 분홍 602 / 1,879 / 3.12 / 5.5%, 파랑 577 / 434 / 0.75 / 43.5%, 초록 594 / 73 / 0.12 / 96.3%, 노랑 573 / 908 / 1.58 / 18.2%. 네 색 터치 수는 거의 같다 (각 약 25%)
- 해석 (Claude):
  - 청소를 줄여도 판 길이는 거의 그대로다 (자동 D-save C4E 대비 −3.8%, R D-save −5.9%). 4색 판이 긴 것은 청소가 아니라 색 수 (§12-ONE.30)
  - 늘 터치하면 여전히 끝나지 않는다 (자동 D-all 미완료 18 → 20). 이 봇은 판당 약 57번 터치한다 (Z1 L-합체 D-all 20판 1,145회, 그중 초록 휴식 287회 = 판당 약 14). 늘 터치가 강한 건 청소가 아니라 터치 자체 — L8 하나가 사라지면 L1 27개 양이 빠진다
  - 초록 입구 띠는 거의 비어 있다 — L1은 정착하면 바닥 쪽으로 내려간다. 안내 문구가 거의 일어나지 않는 일을 말하게 된다 → §12-ONE.32
  - 분홍이 가장 세다 (다른 색까지, 터치당 3.12). 파랑은 둘 중 하나꼴로 0개
- 남은 것 (플레이 뒤): 판 길이·늘 터치. 후보는 §12-ONE.30과 같다 (한 턴 공 최대 5 — #139 측정 자동 D-save 184.75턴, 늘 터치 억제). 캡처 장면 사이 잔여는 #141 캡처에서 함께

### 12-ONE.32 초록 휴식 청소는 위쪽 초록 L1 2개 (#141)
사용자 (2026-11-08, #140 검수 중):
1. Claude가 #140 경고 세 건 (초록 청소 0개 터치 96.3%)을 알림 → **"병합 + 초록 조건 다시"** (Claude 추천)
2. Claude가 세 안 (위쪽 초록 L1 2개·입구 띠 넓히기·터진 자리 주변)을 물음 → **"위쪽 초록 L1 2개"** (Claude 추천, 안내 `초록 L8: 휴식 · 위쪽 초록 L1 2개 청소`)

**지금** (코드 읽기, 0.16.8):
- `CollisionResolver._matches_jelly_tap_clean_rule()` REST — 같은 색이고 `중심 · 중력 + board_size ÷ 2 ≤ jelly_tap_rest_clean_band_factor` 0.4 × 960 = 384px (입구 벽에서 중심까지). 레벨 상한·제외 규칙 (유령·입구 대기·반응 잠김)은 `_jelly_tap_clean_targets()`, 결과는 `stable_spawn_id` 순
- Z1 다섯 봇 초록 터치 594회 중 572회 (96.3%) 청소 0개, 터치당 0.12개 (§12-ONE.31 결과). L1은 정착하면 바닥 쪽으로 내려가 입구 띠가 거의 비어 있다

**바꿀 것**:
1. **초록 (REST) 청소 = 입구에 가장 가까운 같은 색 L1 N개**: 새 필드 `jelly_tap_rest_clean_count` (int, 기본 **2**). `jelly_tap_clean_zone_rule`이 true이고 값 > 0이면, 지금 청소 후보 조건 (같은 색·레벨 ≤ `jelly_tap_clean_max_level`·유령·입구 대기·반응 잠김 제외)을 만족하는 젤리를 **입구 벽까지 거리** (`중심 · 중력 + board_size ÷ 2`, 작을수록 입구 쪽) 오름차순, 같으면 `stable_spawn_id` 오름차순으로 세워 앞에서 N개만 청소한다. 판 어디에 있든 고른다 (띠 없음). 값이 0 이하이면 0.16.8 띠 규칙 (`jelly_tap_rest_clean_band_factor`) 그대로
   - 맞는 젤리가 N개보다 적으면 있는 만큼, 없으면 0개 — 터치·휴식·턴 쓰기·터진 젤리 사라짐은 그대로
   - 판정 시점 (터치한 순간, 밀기 전)·지금 중력 기준·청소 그림·점수 계산·터치 후보 조건은 0.16.8 그대로. 최종 목록은 지금처럼 `stable_spawn_id` 순
   - 다른 효과 (BOMB·QUAKE·MAGNET·나머지)는 그대로. REST가 다른 색에 배정되면 그 색에 같은 규칙
2. **안내 한 줄** (`Hud._jelly_tap_effect_callout_text()`, 규칙 true·값 > 0): `초록 L8: 휴식 · 위쪽 초록 L1 2개 청소` — 형식 `<색> L<최소 레벨>: 휴식 · 위쪽 <색> L<청소 최대 레벨> <N>개 청소`. 값 0이면 0.16.8 문구 (`입구 쪽 <색>`). 0.16.8 문구보다 한 글자 길다 — 두 비율에서 잘리면 글자 크기를 바꾸지 말고 회신 맨 앞에 적는다
3. **판 균형 측정** (`origin/main` 위, §12-ONE.31과 같은 봇·시드·600턴 상한·항목 — 색별 터치 수·청소/터치·청소 0개 비율·휴식 턴):

| 이름 | `jelly_tap_rest_clean_count` |
|---|---:|
| Z1 (0.16.8, 다시 잼) | 0 |
| **G2** (새 기본) | 2 |
| G3 | 3 |

   - Z1은 §12-ONE.31 표와 같아야 한다 (회귀 확인)
   - G3은 참고 (2가 약하면 다음 값 후보)
4. **해시**: 예전 JELLY 묶음 (T3 `7a20210c…`·C4E `4a0c467d…` 포함)과 Z1 `4be04897…`은 값 0을 주입해 그대로. 새 기본 G2 해시 고정. CLASSIC 생성 진행 `52ae7da7…` 그대로
5. **테스트**:
   - 중력 아래: 높이가 다른 초록 L1 4개 + 입구에 가까운 초록 L2 + 입구에 가까운 다른 색 L1 → 가장 위 초록 L1 2개만 청소, 아래 초록 L1 2개·L2·다른 색은 남음
   - 초록 L1이 1개면 1개, 0개면 0개 (터치 후보·휴식 (그 턴 생성 없음)·턴 쓰기·원본 사라짐 그대로)
   - 중력 왼쪽 (입구 = 오른쪽 벽): 오른쪽 벽에 가까운 2개
   - 입구까지 거리가 같으면 `stable_spawn_id`가 작은 쪽
   - 값 0이면 0.16.8 띠 규칙 (Z1 해시). 안내 문구 (값 2·값 0)
6. **캡처** (두 비율, 실제 창): 전체를 새 기본값으로. `195`·`196` 초록 장면을 새 규칙으로 (높이가 다른 초록 L1 4개 + 초록 L2 + 다른 색 L1, 터치 전·청소가 끝난 뒤 0.3초), `188` 새 문구. 장면 사이에 점수 팝업·칭찬 글자·콤보가 남지 않게 한다 (캡처 도구만 — #140 `192`~`198`에 앞 장면 것이 남음)
7. **빌드 0.16.9**: `project.godot` 버전 `0.16.8` → **`0.16.9`**. 커밋 뒤 깨끗한 트리에서 Release (그 전 검증 빌드는 `-Debug`). 보고는 #136과 같다 (0.16.1~0.16.8 파일 그대로)

- 그대로: 4색, 효과 배정·효과 값, 청소 L1, 분홍·파랑·노랑 조건과 값, `jelly_tap_rest_clean_band_factor` 0.4 (값 0일 때 씀), 터치 후보 조건, 사방 밀기, 소폭발·청소 그림, 점수 계산, 생성, 합치는 레벨, 대폭발, 물리, 그림·연출 (명세에 없는 연출 없음, 고리 모양 금지), 사용자 저장 파일
- 위험 (Claude 추정):
  - 초록 터치가 조금 세진다. C4E-L1 (같은 색 L1 판 전체)에서 초록 터치당 약 1.9~10.6개였으므로 2개 상한이면 약 1.5~2개로 본다 (노랑 1.58과 비슷)
  - 판 길이는 거의 그대로일 것이다 (#140에서 청소 변화로는 −4% 안팎)
- 회신 맨 앞에 적을 것: Z1 다시 잰 값이 §12-ONE.31 표와 다름, G2 초록 청소 0개 비율 30% 이상, G2 자동 D-save 평균 턴이 Z1 353.70의 ±10% 밖 (318.3 미만 또는 389.1 초과), 안내 한 줄이 잘림
- 병합: Claude 검수 뒤 병합. "맨 앞" 조건이 있으면 병합 전에 사용자에게 묻는다 (G3과 함께)

**#141 결과 — 병합** ([PR #141](https://github.com/jeongmo-dot/gravity_orb/pull/141) `d138c85`, 2026-11-09 사용자 "병합 + 넘칠 때만 글자 줄이기" (안내 잘림 경고를 들은 뒤). 브랜치 끝·빌드 커밋 `25c1857`, 병합 커밋 트리 = `25c1857` 트리. 측정·캡처·빌드는 Codex, 검수는 Claude — Claude 재실행 없음)
- 회신 맨 앞 경고 한 건: 새 안내 `초록 L8: 휴식 · 위쪽 초록 L1 2개 청소`가 540×960·540×1170 모두 오른쪽 끝 ("청소")이 화면 밖으로 잘린다. 글자 크기는 명세대로 그대로. 원인 (Claude, 코드 읽기): `CalloutLabel`은 가운데 정렬이지만 문구가 칸 (`_callout_layout_rect()`, 1080 기준 양옆 40)보다 넓으면 칸이 오른쪽으로만 늘어난다. 0.16.8 문구는 양 끝 약 13px 여유로 들어갔고 새 문구는 한 글자 길다. 나머지 맨 앞 조건 (Z1 다름·G2 0개 30% 이상·G2 판 길이 ±10% 밖)은 없음. Claude가 병합 전에 물음 → 사용자 "병합 + 넘칠 때만 글자 줄이기" (Claude 추천, §12-ONE.33)
- 구현은 명세대로다 (diff 대조): `_jelly_tap_clean_targets()` — 규칙 true·REST·값 > 0이면 후보 (`_matches_jelly_tap_clean_rule()` REST는 값 > 0일 때 같은 색이면 true)를 `중심 · g + 480` 오름차순, 같으면 `stable_spawn_id`로 세워 앞 N개로 자른 뒤 다시 `stable_spawn_id` 순. 값 0 이하는 0.16.8 띠 그대로. `jelly_tap_clean_count()`도 같은 함수. `Hud._jelly_tap_effect_callout_text()` REST·값 > 0 → `<색> L8: 휴식 · 위쪽 <색> L1 <N>개 청소`
- 테스트 347/4/5 (`test_jolt_3d` 37/37 — 사방 중력·동률·제외 규칙·1개·0개·값 0·음수·다른 효과 비침범). 예전 JELLY 해시 묶음 (T3 `7a20210c…`·C4E `4a0c467d…` 포함)·Z1 `4be04897…`·CLASSIC `52ae7da7…` 그대로, 새 G2 `3e688a78…` 고정 (Codex)
- 0.16.9: Claude 직접 확인 — `build/windows/GravityOrb_v0.16.9.exe` 111,130,912바이트, SHA-256 `fb44f13c…` = 회신 값, `_BUILD.txt` 커밋 `25c1857` = 브랜치 끝·Mode Release. 0.16.1~0.16.8 파일 25개 그대로 (모두 28개). 검증 빌드 `mode=Debug`. Release 보호·스모크·묶음 검사·`save.cfg`는 Codex 관측
- 캡처 직접 확인: `195` → `196` (540×960) — 높이가 다른 초록 L1 4개 중 위 2개만 사라지고 아래 2개·더 위의 초록 L2·분홍 L1은 남는다. 장면 사이 점수 팝업·칭찬 글자·콤보 잔여 없음. `188` (두 비율) — 문구 왼쪽은 화면 안, 오른쪽 "청소"가 잘림

판 균형 (평균 턴 · 600턴 미완료 판 수, 각 20판):

| 봇 | Z1 (0.16.8) | **G2 (0.16.9)** | G3 |
|---|---:|---:|---:|
| 자동 D-save | 353.70 · 4 | **352.70 · 4** | 353.50 · 4 |
| 자동 D-all | 600 · 20 | **600 · 20** | 600 · 20 |
| R D-save | 220.80 · 0 | **223.05 · 0** | 222.30 · 0 |
| L-합체 D-save | 562.40 · 17 | **562.10 · 17** | 562.50 · 17 |
| L-합체 D-all | 600 · 20 | **600 · 20** | 600 · 20 |

- Z1 다시 잰 값은 §12-ONE.31 표와 같다 (자동 D-save 분홍 청소÷터치 6.13 → 6.12는 49 ÷ 8 = 6.125의 반올림 차이)
- 초록 (다섯 행 합, 터치 / 청소 / 청소÷터치 / 0개 비율): Z1 594 / 73 / 0.12 / 96.3% → **G2 571 / 906 / 1.59 / 8.2%**. G3은 행별 청소÷터치 1.87~3.00 (늘 터치 두 행 1.87·1.89) — 3개째를 채울 초록 L1이 자주 없다
- G2 다른 색 (다섯 행 합): 분홍 608 / 1,906 / 3.14 / 6.2%, 파랑 575 / 429 / 0.75 / 44.0%, 노랑 576 / 947 / 1.64 / 20.7% — #140과 같은 모양
- 해석 (Claude):
  - 초록 안내가 이제 실제로 일어나는 일을 말한다 (0개 96% → 8%). 초록은 노랑과 비슷한 세기 (1.59 대 1.64)
  - 판 길이는 그대로 (자동 D-save −0.3%) — #140과 같은 결론: 길이는 색 수와 터치 자체
  - 이제 0개가 가장 잦은 색은 파랑 (44%) — 플레이 소감을 본 뒤
- 남은 것: 안내 잘림 → §12-ONE.33 (#142). 판 길이·늘 터치는 플레이 뒤 (§12-ONE.31 남은 것)

### 12-ONE.33 안내 한 줄이 넘칠 때만 글자 줄이기 (#142)
사용자 (2026-11-09, #141 검수 중): Claude가 #141 경고 (새 초록 안내 오른쪽 잘림)를 알림 → **"병합 + 넘칠 때만 글자 줄이기"** (Claude 추천 — 문구는 그대로, 넘치는 안내만 작게, 화면 안 가운데)

**지금** (코드 읽기, 0.16.9):
- `Hud._apply_responsive_layout()` — `_set_control_rect(_callout_label, _callout_layout_rect(...))` (x = `CALLOUT_SIDE_MARGIN` 40, 폭 = 화면 폭 − 80, 1080 기준 1000), 글자 크기 = `clampi(roundi(칸 높이 × 0.48), CALLOUT_FONT_MIN 28, CALLOUT_FONT_MAX 64)`. 세 안내 함수 (`_show_callout()`·`_show_planet_unlock()`·`_show_jelly_tap_effect()`)가 이 함수를 먼저 부른 뒤 `_callout_label.text`를 넣는다
- `CalloutLabel` (`scenes/UI.tscn`)은 가운데 정렬. 문구가 칸보다 넓으면 Label 최소 크기가 칸을 넘어 칸이 **오른쪽으로만** 늘어난다 (`grow_horizontal` 기본) → 오른쪽 끝이 화면 밖. `pivot_offset`은 칸 크기로 정해져 커지는 연출 (0.9 → 1)의 중심도 어긋난다
- 0.16.9에서 넘치는 안내는 `초록 L8: 휴식 · 위쪽 초록 L1 2개 청소` 하나 (캡처 `188`, 두 비율)

**바꿀 것**:
1. **넘칠 때만 글자 줄이기**: 세 안내 함수에서 `_callout_label.text`를 넣은 직후 (`_layout_planet_callout_visual()`처럼 문구 폭을 재는 코드보다 먼저), 지금 글자 크기로 잰 문구 폭 (`font.get_string_size(문구, HORIZONTAL_ALIGNMENT_LEFT, -1, 글자 크기).x` + `outline_size` × 2)이 칸 폭 (`_callout_layout_rect()`의 폭)보다 크면 그 안내의 글자 크기를 `floori(지금 크기 × 칸 폭 ÷ 문구 폭)`으로 줄이고, 폭 안에 들 때까지 1씩 더 줄인다. 하한 `CALLOUT_FONT_MIN` 28 — 28에서도 넘치면 28로 두고 회신 맨 앞에 적는다
   - 넘치지 않는 안내는 글자 크기가 0.16.9와 같다
   - 다음 안내는 `_apply_responsive_layout()`이 칸 크기와 글자 크기를 먼저 되돌리므로 줄인 크기는 그 안내에만 쓰인다. 되돌아가지 않으면 (칸이 늘어난 채 남는 등) 회신에 적는다
   - 줄인 뒤에는 칸이 늘어나지 않으므로 문구는 칸 가운데, 커지는 연출의 중심도 칸 가운데
2. **그대로**: 모든 안내 문구, 칸 자리·높이·여백, `CALLOUT_SIDE_MARGIN`·`CALLOUT_FONT_MIN`·`CALLOUT_FONT_MAX`, 색·외곽선·빛 번짐·연출 (커짐·떠오름·사라짐)·시간
3. **테스트**:
   - 540×960·540×1170 화면 크기에서 초록 REST 안내 (값 2): 글자 크기 < 기본 크기, 잰 문구 폭 ≤ 칸 폭, 칸 (`get_global_rect()`)의 왼쪽·오른쪽 끝이 화면 안
   - 짧은 안내 (`분홍 L8: 폭탄 · 주변 L1 청소`, `새 젤리 — 초록`, 칭찬 글자 `CALLOUT_WORDS` 전부): 글자 크기 = 기본 크기 (`clampi(roundi(칸 높이 × 0.48), 28, 64)`)
   - 긴 안내 바로 다음 짧은 안내 → 기본 크기로 돌아온다
   - 규칙 해시 (G2 `3e688a78…`·Z1 `4be04897…`·T3·C4E·CLASSIC) 그대로 — UI만 바뀐다
4. **캡처** (두 비율, 실제 창): 전체 다시. `188` 문구 양 끝이 화면 안 (왼쪽·오른쪽 여유 px를 적는다). `186`·`187`·`189`와 칭찬 글자·새 젤리 안내 장면은 0.16.9 같은 장면과 글자 크기가 같은지 비교해 적는다
5. **빌드 0.16.10**: `project.godot` 버전 `0.16.9` → **`0.16.10`**. 커밋 뒤 깨끗한 트리에서 Release (그 전 검증 빌드는 `-Debug`). 보고는 #136과 같다 (0.16.1~0.16.9 파일 그대로). 빌드 도구가 버전을 문자열로 비교해 `0.16.10`을 0.16.1과 헷갈리는 곳이 있으면 고치지 말고 회신 맨 앞에 적는다

- 판 균형 측정 없음 (규칙이 바뀌지 않는다 — 해시로 확인)
- 그대로: 게임 규칙·수치·생성·물리, 그림 (명세에 없는 연출 없음, 고리 모양 금지), 사용자 저장 파일
- 회신 맨 앞에 적을 것: `188`이 여전히 잘림, 28로도 넘치는 안내가 있음, 넘치지 않는 안내의 글자 크기가 바뀜, 규칙 해시가 바뀜, `0.16.10` 이름·비교 문제
- 병합: Claude 검수 뒤 병합. "맨 앞" 조건이 있으면 병합 전에 사용자에게 묻는다

**#142 결과 — 병합** ([PR #142](https://github.com/jeongmo-dot/gravity_orb/pull/142) `f9324e2`, 2026-11-09 사용자 "확인" — 맨 앞 경고 없음. 브랜치 끝·빌드 커밋 `4218717`, 병합 커밋 트리 = `4218717` 트리. 캡처·빌드는 Codex, 검수는 Claude — Claude 재실행 없음)
- 구현은 명세대로다 (diff 대조): `Hud._fit_callout_font_to_layout()` → `_fit_callout_font_to_rect()` — 세 안내 함수에서 문구를 넣은 직후 부른다. 잰 폭 (`get_string_size().x` + `outline_size` × 2)이 칸 폭보다 크면 `floori(크기 × 칸 폭 ÷ 폭)`, 그래도 넘치면 1씩 (하한 28). 끝에 `_set_control_rect()`로 칸을 다시 맞추고 `pivot_offset`·`_callout_base_position`을 갱신 (문구를 넣는 순간 늘어난 칸을 되돌림). 레이아웃 계산은 `_apply_responsive_layout()`과 같은 식 (`hud_layout(viewport, _logical_safe_area())`)
- 테스트 348/4/5 (새 `test_callout_font_shrinks_only_for_overflow_and_resets` — 두 비율에서 초록 안내 축소·폭 ≤ 칸·칸이 화면 안, 짧은 안내·칭찬 글자 전부 기본 크기, 긴 안내 다음 기본 크기로 돌아옴). 규칙 해시 G2 `3e688a78…`·Z1 `4be04897…`·T3·C4E·CLASSIC 그대로 (Codex)
- 글자 크기 (Codex 실제 창, 두 비율 같음): `188` 초록 64 → **56**, 외곽선 포함 폭 992 / 칸 1000, 화면 좌우 여유 각 46.8px. `186` (폭 850)·`187` (998)·`189` (998)·칭찬 글자 5개·새 젤리 안내는 64 그대로
- 0.16.10: Claude 직접 확인 — `build/windows/GravityOrb_v0.16.10.exe` 111,131,712바이트, SHA-256 `019521f9…` = 회신 값, `_BUILD.txt` 커밋 `4218717` = 브랜치 끝·Mode Release. 0.16.1~0.16.9 파일 28개 그대로 (모두 31개). 검증 빌드 `mode=Debug`. `0.16.10` 이름·비교 문제 없음 (Codex). Release 보호·스모크·묶음 검사·`save.cfg`는 Codex 관측
- 캡처 직접 확인: `188` (540×960·540×1170) — 문구 한 줄이 판 위 가운데에 다 보인다. `187` (540×960) 파랑 64 그대로
- 참고: `187`·`189`는 64에서 폭 998 / 1000이다. 지금 형식에서 한 글자만 길어져도 이번 규칙으로 줄어든다

### 12-ONE.34 시한 젤리 (#143)
사용자 (2026-11-11, 0.16.10 플레이 뒤):
1. "게임 괜찮은 거 같아" → "전략성과 긴장감이 과제야"
2. Claude가 진단 (압박이 30턴에 멈춤, L8 터치에 손해가 없어 늘 터치가 정답)과 함께 지금 규칙을 고치는 안 (압박 램프·큰 젤리·충전식 터치·다음 턴 추가·위급할 때만 터치)을 물음 → 둘 다 "그대로"
3. "지금 있는 걸 바꾸는게 아니라 새로운 시도가 필요해. 그리고 매번 빌드를 만들 필요는 없어"
4. Claude가 새 장치 네 안 (시한 젤리·주문 받기·좁아지는 판·돌 젤리)을 물음 → **"시한 젤리"** (Claude 추천)

목표: 지금 규칙은 그대로 두고 장치 하나를 얹는다. 숫자가 붙은 젤리가 "이것부터 처리해야 해"라는 급한 목표를 만들어 (긴장감), 중력 방향을 그 젤리에 맞춰 고르게 한다 (전략성). 장치는 설정 하나로 켜고 끈다. 끄면 0.16.10과 같다

**지금** (코드 읽기, 0.16.10):
- `Spawner._draw_batch(turn_index)` — 그 묶음이 놓일 차례 번호로 묶음을 뽑는다 (L1 0.9·L2 0.1, 예산 `spawn_count_for_turn`). 미리보기 `preview_turns` 2 (NEXT·THEN). `try_spawn()`이 `_preview_batches[0]`을 입구에 놓는다. 초록 휴식 턴에는 묶음이 다음 턴으로 미뤄진다
- 합체 (`ReactionRules._classify_jelly()`): 같은 색·레벨 차 ≤ `jelly_merge_level_gap` 1이면 질량을 더하고 (`jelly_level_masses` 1·2·3·5·7·11·17·27·42·64) 질량에 맞는 레벨이 된다. 큰 쪽이 작은 쪽을 흡수
- 턴: `TurnManager._start_turn()`이 `turn_index`를 올리고, `_on_settled()` 일반 경로가 `turn_finished` → 입구 대기 판정 (마지막 한 수·게임오버) → 입력 대기. L8 터치도 턴을 쓰면 같은 경로

**바꿀 것**:
1. **새 필드** (`GameConfig`, 값은 Claude):

| 필드 | 형 | 기본 | 뜻 |
|---|---|---:|---|
| `jelly_timed_enabled` | bool | **true** | 시한 젤리 켜기. false = 0.16.10 그대로 (생성·미리보기·해시 모두) |
| `jelly_timed_first_turn` | int | **20** | 첫 시한 젤리가 놓일 차례 |
| `jelly_timed_interval_turns` | int | **12** | 그 뒤 몇 차례마다 |
| `jelly_timed_level` | int | **3** (#144 → 5) | 시한 젤리 레벨 |
| `jelly_timed_turns` | int | **8** (#145 → 4) | 처음 숫자 (남은 턴) |
| `jelly_timed_burst_count` | int | **6** (#144 → 10) | 0이 되면 생기는 같은 색 L1 수 |
| `jelly_timed_bonus_levels` | int | **1** | 0 전에 합치면 결과에 더하는 단계 |

2. **언제 나오나**: 묶음을 뽑을 때 그 묶음의 차례 번호 T가 `first_turn` 이상이고 `(T − first_turn) % interval == 0`이면 그 묶음의 **첫 젤리**를 시한 젤리로 표시한다 (표시는 묶음에 붙는다 — 예산 맞추기로 첫 젤리가 바뀌면 새 첫 젤리가 표시를 받는다. 초록 휴식으로 묶음이 미뤄지면 표시도 같이 미뤄진다)
   - 새 난수를 뽑지 않는다. 뽑힌 색·자리는 그대로, 레벨만 놓을 때 `jelly_timed_level`로 (예산 계산은 뽑힌 레벨 그대로)
   - 미리보기 (NEXT·THEN)에 들어온 순간부터 시한 젤리를 그 레벨과 숫자로 보여 준다 (계획할 수 있게)
3. **숫자**: 놓일 때 `jelly_timed_turns`. 턴이 끝날 때마다 (`_on_settled()` 일반 경로 — 스와이프·턴을 쓰는 터치 모두, 입구 대기 판정보다 먼저) 1씩 준다. 입구 대기 중인 시한 젤리는 줄지 않는다. 숫자 1 = 이번 한 수가 마지막 기회
4. **성공 — 0 전에 합침**: 시한 젤리가 합체에 들어가면 (어느 쪽이 흡수하든) 결과 젤리의 레벨에 `jelly_timed_bonus_levels`를 더한다 (질량은 그 레벨의 질량, 상한 `orb_max_level`). 결과는 보통 젤리 (숫자 없음). 점수·콤보는 결과 레벨로 지금 계산 그대로
   - 예: 시한 L3 + L3 → 질량 6 = L4 → **L5**. 시한 L3 + L2 → 질량 5 = L4 → **L5**
5. **실패 — 0이 됨** (#147부터 굳은 젤리 — §12-ONE.38): 숫자가 0이 되는 순간 시한 젤리를 없애고 그 자리에 같은 색 L1 `jelly_timed_burst_count`개를 놓는다 (그 자리 둘레에 고르게 놓고 → **#144부터 원본 원 안을 채우듯 뭉쳐 놓는다**, §12-ONE.35. 유령 상태로 시작 — 겹침이 풀리면 보통 젤리). 점수 없음. 그 뒤 정착을 한 번 더 기다린 다음 입구 대기 판정·입력 대기
   - 예: L3 (질량 3) → L1 6개 (질량 6) — 판에 질량 3이 늘고 젤리가 흩어진다
6. **그 밖**: 시한 젤리는 터치 청소 (L1만)·대폭발 (L8 이상)에 들지 않는다 (레벨 3). 합체 말고 판에서 사라지는 길은 게임이 끝나는 것뿐. 둘 이상이 같이 있으면 각자 센다
7. **그림**: 시한 젤리 위에 남은 턴 숫자 (두 비율에서 읽히는 크기, 밝은 글자 + 어두운 외곽선 — #145부터 눈 아래·흰 획 약 20px·외곽선이 몸통 앞, §12-ONE.36. #148부터 글자를 화면 크기에 가깝게 그려 또렷하게, §12-ONE.39). 숫자 말고는 보통 젤리와 같다. **고리·원 테두리·진행 원 금지**, 새 연출 없음 (사라짐·나타남은 지금 합체·생성 그림)
8. **안내 한 줄**: 판에 처음 시한 젤리가 놓일 때 한 번 — `시한 젤리: 8턴 안에 합치면 한 단계 더` (#145부터 `4턴`. 형식 `시한 젤리: <jelly_timed_turns>턴 안에 합치면 한 단계 더`, `jelly_timed_bonus_levels`가 1이 아니면 `<N>단계 더`). 지금 안내 줄 (§12-ONE.33 넘칠 때 줄이기 포함)과 같은 방식, 다른 안내가 떠 있으면 뒤에 줄을 선다
9. **판 균형 측정** (`origin/main` 위, §12-ONE.32와 같은 다섯 봇·시드·20판·600턴 상한. 봇은 시한 젤리를 모른다 — 운으로 성공하는 비율이 기준선):

| 이름 | `level` | `turns` | 나머지 |
|---|---:|---:|---|
| **H8** (새 기본) | 3 | 8 | 위 표 기본 |
| H6 | 3 | 6 | 〃 |
| H10 | 3 | 10 | 〃 |
| H8-L2 | 2 | 8 | 〃 |

   - 꺼짐은 다시 재지 않는다 — G2 해시가 같으면 §12-ONE.32 G2 표가 기준
   - 행마다: 종료/미완료·턴 평균/중앙값(범위)·점수 평균·L8+ 판/판당 (지금 표와 같은 칸) + 판당 시한 젤리 수·성공 / 0이 됨 / 판 끝까지 남음 비율·성공까지 평균 턴·성공 결과 레벨 분포·판 밖 이탈
10. **해시**: 예전 JELLY 묶음 (T3 `7a20210c…`·C4E `4a0c467d…`·Z1 `4be04897…`·G2 `3e688a78…` 포함)은 `jelly_timed_enabled` false 주입으로 그대로. 새 기본 H8 해시 고정 (규칙 경로 해시에 시한 표시·숫자·성공·0이 됨 포함). CLASSIC 생성 진행 `52ae7da7…` 그대로
11. **테스트**:
    - 꺼짐: 생성 묶음·미리보기·해시가 0.16.10과 같다
    - 차례 20·32·44의 묶음 첫 젤리만 시한 (레벨 3, 숫자 8), 색·자리·다음 묶음 난수는 꺼짐과 같다. 초록 휴식으로 미뤄진 묶음도 시한 표시를 지킨다. 미리보기에 시한 표시·레벨이 나온다
    - 숫자는 턴이 끝날 때마다 1씩 (스와이프·턴을 쓰는 터치), 입구 대기 중에는 그대로
    - 성공: 시한 L3 + L3 → L5, 시한 L3 + L2 → L5 (흡수 방향 둘 다), 결과에 숫자 없음
    - 실패: 0이 되면 같은 색 L1 6개, 원본 없음, 점수 0, 정착 뒤에 입구 대기 판정. L1이 판 밖으로 나가지 않는다
    - 안내 한 줄은 첫 시한 젤리 때 한 번
12. **캡처** (두 비율, 실제 창, 새 번호 `199`부터): 판 위 시한 젤리 숫자 8·1, NEXT 미리보기의 시한 젤리, 성공 전·후 (L5가 된 결과), 0이 되기 전·후 (L1 6개), 첫 안내 한 줄. 전체 장면은 새 기본값으로 다시
13. **빌드 없음**: `project.godot` 버전·Release 파일은 건드리지 않는다 (사용자 2026-11-11 "매번 빌드를 만들 필요는 없어"). 확인용 `-Debug` 빌드는 써도 된다

- 그대로: 지금 규칙·수치 전부 (4색, 생성 램프·상한 4, 합체, 터치 효과·청소, 대폭발, 점수 계산, 물리), 그림·연출 (명세에 없는 것 없음, 고리 모양 금지), 사용자 저장 파일
- 위험 (Claude 추정): 봇은 시한 젤리를 노리지 않으므로 성공은 운이다. 같은 색 L2~L4가 8턴 안에 닿을 확률을 대략 40~60%로 본다. 0이 되면 질량 +3이 판당 십여 번 쌓여 판이 짧아질 것이다 (긴장감 쪽으로)
- 회신 맨 앞에 적을 것: H8 성공 비율 20% 미만 또는 80% 초과, H8 자동 D-save 평균 턴이 G2 352.70의 절반 미만 (176.4 미만), 판 밖 이탈 1건 이상, 숫자가 두 비율 중 하나에서 읽기 어렵거나 젤리 밖으로 나감, 안내 한 줄 잘림, 예전 해시가 바뀜
- 병합: Claude 검수 뒤 병합. "맨 앞" 조건이 있으면 병합 전에 사용자에게 묻는다 (H6·H10·H8-L2와 함께)

**#143 결과 — 병합** ([PR #143](https://github.com/jeongmo-dot/gravity_orb/pull/143) `d738bfa`, 2026-11-12 사용자 "병합 + 후속에서 다듬기" (경고와 Claude 검수 지적 두 건을 들은 뒤). 브랜치 끝 `f02a80b`, 병합 커밋 트리 = `f02a80b` 트리. 측정·캡처는 Codex, 검수는 Claude — Claude 재실행 없음. 빌드 없음 — `project.godot` 0.16.10 그대로, Release 미생성)
- 회신 맨 앞 경고 한 건: H8 성공 비율 자동 D-all 90.4%·L-합체 D-save 90.3%·L-합체 D-all 93.1% (상한 80%). 자동 D-save 79.7%·R D-save 74.1%는 범위 안. 나머지 맨 앞 조건 (자동 D-save 176.4턴 미만·판 밖 이탈·숫자·안내 잘림·예전 해시)은 없음 (Codex)
- Claude 검수 지적:
  - **숫자가 읽기 어렵다** (Codex는 "읽힘"으로 적음): `Label3D` `font_size` 20~22·`fixed_size`·`pixel_size` 0.0018이라 540 폭 창에서 L3 위 숫자가 작다. `200` (숫자 1)은 젤리 눈과 섞여 구분이 안 되고, `199` (숫자 8)는 하이라이트에 묻힌다
  - **L1 6개가 원형으로 놓인다** (`_spawn_timed_burst()` — 원본 둘레 같은 간격). 잠깐이지만 고리처럼 보인다 (`205`). 명세 "그 자리 둘레에 고르게"가 원인 — Claude 명세 탓
  - 캡처 `204`·`205`에 콤보·점수 팝업·반짝임 잔여 (캡처 도구)
- 구현은 명세대로다 (diff 대조): `Spawner._apply_timed_marker()` — 묶음을 뽑을 때·예산 맞춘 뒤 차례 번호로 첫 젤리에 표시 (새 난수 없음), `try_spawn()`·`_public_batch()`만 설정 레벨·숫자. `TurnManager._on_settled()` 일반 경로에서 `_advance_timed_jellies()` (입구 대기 제외) → 0이면 `_spawn_timed_burst()` 뒤 정착 한 번 더 (`_is_timed_burst_settle`), 그 다음 입구 대기 판정. 합체 두 경로 (`flush()`·`_start_delayed_jelly_merge()`)에서 시한 젤리가 들면 결과 레벨 + 1·질량 = 그 레벨 질량·`clear_timed()`. 첫 안내는 `timed_jelly_placed` 신호
- 테스트 354/4/5 (새 `test_timed_jelly.gd`). 해시: 예전 JELLY 묶음 (T3·C4E·Z1·G2)·CLASSIC 그대로, 새 H8 `af427045…` 고정 (Codex)
- 캡처 직접 확인 (540×960): `199`·`200` 판 위 숫자 (위 지적), `201` NEXT의 시한 L3 숫자 8 — 읽힘, `204` → `205` 0이 되면 초록 L1 6개 (원형). `206` 안내 한 줄은 57 / 64로 줄어 잘림 없음 (Codex 수치)

판 균형 (자동 D-save · R D-save, 각 20판. 성공 / 0이 됨은 시한 젤리 비율):

| 이름 | 평균 턴 (G2 352.70 · 223.05) | 시한/판 | 성공 / 0이 됨 | 성공까지 턴 |
|---|---:|---:|---:|---:|
| **H8** (L3·8) | 301.20 · 165.30 | 23.85 · 12.55 | 79.7 / 18.4% · 74.1 / 22.3% | 1.53 · 1.51 |
| H6 (L3·6) | 319.40 · 187.35 | 25.30 · 14.35 | 77.5 / 21.1% · 69.7 / 28.2% | 1.21 · 1.21 |
| H10 (L3·10) | 330.55 · 182.15 | 26.40 · 13.90 | 85.2 / 13.1% · 80.2 / 15.8% | 2.08 · 1.97 |
| H8-L2 (L2·8) | 355.20 · 186.05 | 28.35 · 14.25 | 92.4 / 6.9% · 88.4 / 9.1% | 1.02 · 1.33 |

- 늘 터치·L-합체 행은 H8 성공 90.3~93.1%. 400판 모두 판 밖 이탈 0건
- 해석 (Claude):
  - **봇이 노리지 않아도 놓이고 1~2턴 안에 저절로 합쳐진다.** L3는 같은 색 L2~L4 사이로 떨어져 거의 바로 짝을 만난다. 숫자 8이 거의 쓰이지 않아 "이것부터 처리해야 해"가 생기지 않는다 — 장치의 목표 (긴장감)를 못 채움
  - 숫자를 6 → 10으로 바꿔도 성공은 70~85%에 머문다 — 숫자가 아니라 짝이 너무 흔한 것이 원인. 레벨을 올려 짝을 드물게 해야 한다
  - 판은 짧아졌다 (자동 D-save −14.6%, R D-save −25.9%): 시한 젤리가 L3로 놓이고 (질량 +2) 성공해도 한 단계 더 (질량 +1~+4), 0이 되면 +3. 점수는 자동 D-save +11%
- 남은 것: 레벨·숫자·L1 수 다시 고르기, 숫자 크기, L1 뭉쳐 놓기, 캡처 잔여 → §12-ONE.35 (#144)

### 12-ONE.35 시한 젤리 다듬기 — 짝이 드문 레벨·큰 숫자·뭉친 L1 (#144)
사용자 (2026-11-12, #143 검수 중): Claude가 성공 비율 경고 (저절로 1.5턴 만에 합쳐짐)·숫자 읽기 어려움·L1 원형 배치를 알림 → **"병합 + 후속에서 다듬기"** (Claude 추천)

**지금** (코드 읽기, `d738bfa`): §12-ONE.34 "#143 결과" 구현 문단. 숫자는 `Orb3D` `%TimedLabel` (`Label3D`, `font_size` `clampi(roundi(반지름 × 0.28), 20, 22)`, `pixel_size` 0.0018, `fixed_size`, 외곽선 3, 앞면 위치 + 반지름 × 0.1 위). L1은 `TurnManager._spawn_timed_burst()`가 원본 반지름 + L1 반지름 + `spawn_margin` 거리에 같은 간격으로 놓는다

**바꿀 것**:
1. **짝이 드문 레벨로 다시 재기** — 판 균형 측정 (§12-ONE.34와 같은 다섯 봇·시드·20판·600턴 상한·같은 칸). `first_turn` 20·`interval` 12·`bonus_levels` 1은 그대로. L1 수 = 그 레벨 질량 + 3 (H8의 L3 → 6과 같은 규칙 — 0이 되면 늘 질량 +3):

| 이름 | `jelly_timed_level` | `jelly_timed_turns` | `jelly_timed_burst_count` |
|---|---:|---:|---:|
| K4-8 | 4 | 8 | 8 |
| K5-8 | 5 | 8 | 10 |
| K5-10 | 5 | 10 | 10 |
| K6-10 | 6 | 10 | 14 |

   - **새 기본값 고르는 규칙** (값은 Claude가 미리 정한 규칙): 자동 D-save와 R D-save 성공 비율이 **둘 다 40~60%**인 이름. 여럿이면 두 비율 평균이 50%에 가장 가까운 것, 같으면 레벨이 낮은 것. 그 이름의 세 값을 `default_config.tres` 기본으로 두고 해시를 고정한다. 하나도 없으면 두 비율 평균이 50%에 가장 가까운 것을 기본으로 두고 회신 맨 앞에 적는다
   - 봇은 여전히 시한 젤리를 노리지 않는다 (운으로 반쯤 성공 → 노리면 더 잘 되는 것이 전략성)
2. **숫자를 크고 또렷하게**: 판 위 숫자는 540×960 창에서 **글자 높이 18px 이상** (새 기본 레벨 젤리 기준), 굵은 글꼴 (HUD 숫자와 같은 굵은 서체), 흰 글자 + 어두운 외곽선 4 이상. 자리는 젤리 **아래쪽 절반 가운데** — 눈·입·하이라이트와 겹치지 않는다. 숫자는 젤리 윤곽 안. 크기는 젤리 반지름에 비례해도 되고 고정이어도 되지만 위 조건을 지킨다. NEXT·THEN 숫자는 지금 그대로 (읽힘)
3. **L1을 그 자리에 뭉쳐 놓기**: 0이 되면 L1 `burst_count`개를 원본이 있던 원 **안을 채우듯** 촘촘히 놓는다 (예: 가운데부터 육각으로 채움, 넘치면 바깥으로 한 겹씩). **같은 간격 원형 배치 금지** (고리처럼 보임). 유령 상태로 시작·점수 없음·정착 한 번 더는 그대로. 판 밖 이탈 0
4. **캡처** (두 비율, 실제 창): `199`~`206` 다시 — 새 기본값, 숫자 8·1 크기 (`199`·`200`에서 숫자 글자 높이 px를 적는다), 0이 되기 전·후 (`204`·`205` 뭉친 L1). 장면 사이 콤보·점수 팝업·칭찬 글자·반짝임 잔여 지우기 (§12-ONE.32의 `_clear_capture_hud_residue()`처럼, 캡처 도구만)
5. **해시**: 예전 JELLY 묶음 (T3·C4E·Z1·G2)은 `jelly_timed_enabled` false 주입, H8 `af427045…`은 L3·8·6 주입으로 그대로. 새 기본 해시 고정. CLASSIC 그대로
6. **테스트**: 새 기본 레벨·숫자·L1 수, L1 뭉쳐 놓기 (모든 L1 중심이 원본 원 안 + L1 반지름 이내, 같은 간격 원형이 아님, 판 안), 숫자 크기·자리 (가능하면 화면 투영으로 글자 높이·눈과 겹치지 않음)
7. **빌드 없음**: `project.godot` 버전·Release 파일은 건드리지 않는다. 확인용 `-Debug`는 써도 된다

- 그대로: 시한 젤리 규칙 (차례·새 난수 없음·숫자 줄어드는 때·성공 +1·0이 되면 L1·점수 없음·안내 한 줄 문구 형식), 지금 규칙·수치 전부, 그림·연출 (명세에 없는 것 없음, 고리 모양 금지), 사용자 저장 파일
- 위험 (Claude 추정): L5·L6은 판에 같은 색 짝이 L3보다 훨씬 드물어 성공이 40~60%로 내려갈 것이다. 대신 0이 되면 L1이 10~14개라 판이 더 빨리 찰 수 있다 (질량은 +3 그대로지만 개수가 많다)
- 회신 맨 앞에 적을 것: 40~60% 규칙에 맞는 이름이 없음, 새 기본 자동 D-save 평균 176.4턴 미만, 판 밖 이탈 1건 이상, 숫자 글자 높이 18px 미만이거나 눈·하이라이트와 겹침, 예전 해시 (H8 포함)가 바뀜
- 병합: Claude 검수 뒤 병합. "맨 앞" 조건이 있으면 병합 전에 사용자에게 묻는다

**#144 결과 — 병합** ([PR #144](https://github.com/jeongmo-dot/gravity_orb/pull/144) `bd2ccbe`, 2026-11-12 사용자 "병합 + 후속 #145" (맨 앞 경고와 Claude 검수 지적을 들은 뒤). 브랜치 끝 `9f3b7f2`, 병합 커밋 트리 = `9f3b7f2` 트리. 측정·캡처는 Codex, 검수는 Claude — Claude 재실행 없음. 빌드 없음 — `project.godot` 0.16.10 그대로, Release 미생성, 확인용 Debug만)
- 회신 맨 앞 경고 한 건: **40~60% 규칙에 맞는 이름 없음** → 규칙대로 두 비율 평균이 50%에 가장 가까운 **K5-8** (L5·8·10, 평균 63.69%)을 새 기본으로. 나머지 맨 앞 조건 (자동 D-save 176.4턴 미만·판 밖 이탈·예전 해시)은 없음 (Codex)
- Claude 검수 지적: **판 위 숫자가 눈과 겹친다** (Codex는 "겹치지 않음"으로 적음). 캡처 파일 픽셀 측정 (Claude — 다시 찍지 않고 Codex 캡처만 읽음):
  - 540×960 `199`·`200`: L5 젤리 y 440~520, 눈 (어두운 픽셀) y 472~487, 숫자 (흰 픽셀) y 477~512 → **10~11줄 겹침**. 540×1170도 같음 (눈 577~592, 숫자 582~617)
  - 숫자 높이 32~35px — 18px 기준은 넘지만 눈 아래 남은 높이 (약 33px)보다 커서 위로 올라감
  - **어두운 외곽선이 캡처에 보이지 않는다** (`outline_size` 4). 흰 획만 보여 '8'은 흰 테두리 상자, '1'은 눈에서 흘러내린 막대처럼 보인다 (`199`·`200`·`202`·`204`)
  - 자동 테스트 (`test_board_timed_number_uses_bold_font_lower_half_and_dark_outline`)는 "숫자 자리가 젤리 가운데보다 아래"와 속성값만 본다 — 겹침·외곽선 표시를 못 잡음
- 구현은 명세대로다 (diff 대조): 기본 `jelly_timed_level` 3 → 5, `jelly_timed_burst_count` 6 → 10 (`GameConfig.gd`·`default_config.tres`). `TurnManager._timed_burst_offsets()` — 가운데 하나 + 육각 겹 (`_hex_ring_offsets()`), 마지막 겹이 덜 차면 그 겹에서 고르게 뽑음, 간격 = min(L1 지름 + `spawn_margin`, (원본 반지름 + L1 반지름) ÷ 가장 먼 겹 거리). 숫자: `Orb3D.tscn` `%TimedLabel` 글꼴 Orbitron 굵기 700 (`FontVariation`)·외곽선 4, `Orb3D.gd` 자리 앞면 + 반지름 × 0.34 아래·`font_size` `clampi(roundi(반지름 × 0.14), 12, 16)`. 측정 도구에 `--jelly-timed-burst-count` 추가
- 테스트 357/4/5 (새: K5-8 해시, 뭉친 L1 — K6·14개가 원본 원 + L1 반지름 안·반지름 띠 3개 이상·판 안·유령·같은 색, 숫자 속성). 해시: 새 기본 K5-8 `0aade400…` 고정, H8 `af427045…` (L3·8·6 주입)·G2·Z1·T3·C4E·CLASSIC 그대로 (Codex)
- 캡처 직접 확인 (540×960 `199`~`206`, 540×1170 `199`·`200`): `205` 초록 L1 10개 — 가운데 + 둘레 6 + 바깥 3, 원형이 아니라 한 덩어리. `204`~`206` 콤보·팝업·칭찬 글자 잔여 없음. `206` 안내 한 줄 잘림 없음. 숫자는 위 지적

판 균형 (자동 D-save · R D-save, 각 20판. 성공 / 0이 됨은 시한 젤리 비율):

| 이름 (레벨·숫자·L1) | 평균 턴 (G2 352.70 · 223.05) | 시한/판 | 성공 / 0이 됨 | 두 성공 평균 | 성공까지 턴 |
|---|---:|---:|---:|---:|---:|
| K4-8 (4·8·8) | 278.95 · 180.45 | 22.05 · 13.95 | 77.1 / 20.4% · 72.8 / 21.9% | 74.93% | 1.74 · 1.57 |
| **K5-8** (5·8·10) | 211.15 · 153.65 | 16.60 · 11.85 | 65.4 / 29.5% · 62.0 / 31.6% | **63.69%** | 1.88 · 2.03 |
| K5-10 (5·10·10) | 313.05 · 148.30 | 25.10 · 11.25 | 73.5 / 22.9% · 65.3 / 28.0% | 69.42% | 2.38 · 2.28 |
| K6-10 (6·10·14) | 365.00 · 199.65 | 29.55 · 15.75 | 73.6 / 23.4% · 67.0 / 27.0% | 70.31% | 2.46 · 2.36 |

- 시한 젤리를 노리는 쪽 (L-합체 D-save) K5-8 성공 79.9% — 자동 D-save보다 14.5%p 높다. 400판 모두 판 밖 이탈 0건
- 해석 (Claude):
  - 레벨은 L5부터 성공을 거의 못 낮춘다 (K5-10 69.42% ↔ K6-10 70.31%) — 큰 젤리는 몸이 커서 더 많이 닿는다. 숫자가 듣는다 (L5에서 10 → 8: −5.7%p)
  - K5-8은 판이 짧아졌다 — 자동 D-save 211.15턴 (G2 대비 −40%, H8 301.20 대비 −30%), R D-save 153.65 (G2 대비 −31%). 0이 될 때 L1 10개가 판을 빨리 채운다 (긴장감 쪽). 20판 범위 93~525로 편차가 크다
  - 노리면 더 잘 된다는 방향은 맞다 (+14.5%p)
- 남은 것: 숫자 자리·외곽선, 숫자 (턴)를 줄여 40~60% 다시 맞추기 → §12-ONE.36 (#145)

### 12-ONE.36 시한 젤리 숫자 자리·외곽선, 숫자 (턴) 다시 재기 (#145)
사용자 (2026-11-12, #144 검수 중): Claude가 40~60% 미충족 경고·판 위 숫자와 눈 겹침·외곽선 안 보임을 알림 → **"병합 + 후속 #145"** (Claude 추천)

**지금** (코드 읽기, `bd2ccbe`): 기본 L5·숫자 8·L1 10개. 판 위 숫자 `Orb3D` `%TimedLabel` (`Label3D`): Orbitron 굵기 700, `font_size` `clampi(roundi(반지름 × 0.14), 12, 16)`, `outline_size` 4, `outline_modulate` (0.02, 0.035, 0.07, 0.96), `pixel_size` 0.0018, `fixed_size`, `billboard`, `no_depth_test`, 자리 = 앞면 + 반지름 × 0.34 아래. 캡처 (540×960): 숫자 높이 32~35px, 눈 아래쪽과 10~11줄 겹침, 어두운 외곽선 안 보임 (§12-ONE.35 "#144 결과")

**바꿀 것**:
1. **숫자를 눈 아래에**: 540×960 창, 기본 레벨 (L5) 젤리 위 숫자의 **흰 획 높이 18~22px**. 외곽선까지 포함한 숫자 전체가 **눈 아래 끝보다 2px 이상 아래**, 젤리 윤곽 안 (2px 이상 여유). 눈은 쉬는 상태 기준, 입·하이라이트와도 겹치지 않는다. 가로는 젤리 가운데. 글꼴·굵기·흰 글자는 그대로. NEXT·THEN 숫자는 그대로
2. **어두운 외곽선이 보이게**: `outline_size` 4가 캡처에 보이지 않는 원인을 찾아 회신에 적고 고친다. 기준: 캡처에서 숫자 흰 획 바로 바깥 (1~2px)에 젤리 몸통보다 확실히 어두운 테두리가 보인다. 노랑 (`199`)·초록 (`204`)·빨강 (`202`) 젤리에서 테두리 픽셀 밝기와 바로 옆 몸통 밝기 (0~255)를 적는다. 숫자 뒤에 다른 그림 (원판·배경 원·고리) 추가 금지
3. **숫자 (턴)를 줄여 다시 재기**: §12-ONE.35와 같은 다섯 봇·시드·20판·600턴 상한·같은 칸. 레벨 5·L1 10개·`first_turn` 20·`interval` 12·`bonus_levels` 1 그대로:

| 이름 | `jelly_timed_turns` |
|---|---:|
| K5-7 | 7 |
| K5-6 | 6 |
| K5-5 | 5 |
| K5-4 | 4 |

   - 근거 (#144): 레벨은 L5부터 성공이 거의 그대로 (K5-10 ↔ K6-10), 숫자는 L5에서 10 → 8일 때 −5.7%p. K5-8은 다시 재지 않는다 — §12-ONE.35 값을 쓴다
   - **새 기본값 고르는 규칙** (Claude가 미리 정함): 자동 D-save와 R D-save 성공 비율이 **둘 다 40~60%**이고 **자동 D-save 평균 턴이 176.4 이상**인 이름. 여럿이면 두 비율 평균이 50%에 가장 가까운 것, 같으면 숫자가 큰 것. 그 숫자를 `default_config.tres` 기본으로 두고 해시를 고정한다. **하나도 없으면 기본은 K5-8 그대로** (값 변경 없음) 두고 회신 맨 앞에 적는다
4. **캡처** (두 비율, 실제 창): `199`~`206` 다시 — 숫자 자리·외곽선, 새 기본 숫자 (`199` 처음 숫자, `200` 숫자 1), 안내 한 줄의 숫자. 회신에 `199`·`200` 두 비율의 눈 y 범위·숫자 y 범위 (외곽선 포함)·사이 간격·숫자 흰 획 높이를 **캡처 픽셀로 잰 값**으로 적는다
5. **해시**: 예전 묶음 (T3·C4E·Z1·G2·H8)·CLASSIC 그대로. 기본이 바뀌면 K5-8 `0aade400…`은 L5·8·10 주입으로 그대로, 새 기본 해시 고정
6. **테스트**: 숫자 위 끝 (글자 높이 반 + 외곽선)이 눈 아래 끝보다 아래인지 같은 좌표계에서 확인 (가능하면 화면 투영). 지금 테스트 ("젤리 가운데보다 아래")로는 이번 겹침을 못 잡았다. 새 기본 숫자
7. **빌드 없음**: `project.godot` 버전·Release 파일은 건드리지 않는다. 확인용 `-Debug`는 써도 된다

- 그대로: 시한 젤리 규칙 (차례·새 난수 없음·숫자 줄어드는 때·성공 +1·0이 되면 L1 뭉쳐 놓기·점수 없음·안내 한 줄 문구 형식), 레벨 5·L1 10개, 지금 규칙·수치 전부, 그림·연출 (명세에 없는 것 없음, 고리 모양 금지), 사용자 저장 파일
- 위험 (Claude 추정): #143 L3에서 숫자 8 → 6은 성공을 2~4%p만 낮췄다 (대부분 1~2턴 안에 합쳐짐). K5-6은 60% 언저리, K5-4는 50%대로 본다. 숫자가 짧을수록 0이 되는 일이 늘어 판이 짧아져 176.4턴 조건에 걸릴 수 있다
- 회신 맨 앞에 적을 것: 규칙에 맞는 이름이 없음 (K5-8 유지), 판 밖 이탈 1건 이상, 숫자가 눈·입·하이라이트와 겹치거나 흰 획 높이가 18~22px 밖, 외곽선이 캡처에서 안 보임, 예전 해시 (K5-8 포함)가 바뀜
- 병합: Claude 검수 뒤 병합. "맨 앞" 조건이 있으면 병합 전에 사용자에게 묻는다

**#145 결과 — 병합** ([PR #145](https://github.com/jeongmo-dot/gravity_orb/pull/145) `53487f0`, 2026-11-13 사용자 "인박스 확인". 회신 맨 앞 경고 0건, Claude 검수 지적 없음 (작은 흠 하나 — 아래). 브랜치 끝 `c3b2ca3`, 병합 커밋 트리 = `c3b2ca3` 트리. 측정·캡처는 Codex, 검수는 Claude — Claude 재실행 없음. 빌드 없음 — `project.godot` 0.16.10 그대로, Release 미생성, 확인용 Debug만)
- 고르는 규칙대로 **K5-4** (L5·숫자 4·L1 10개)가 새 기본. 규칙에 맞는 이름은 K5-5 (평균 54.8%)·K5-4 (48.0%) — 50%와의 거리 2.0%p인 K5-4. K5-7·K5-6은 자동 D-save가 60%를 넘어 제외 (Codex 선택 도구, Claude 표 대조)
- 구현은 명세대로다 (diff 대조): 기본 `jelly_timed_turns` 8 → 4 (`GameConfig.gd`·`default_config.tres`). 판 위 숫자 `Orb3D.tscn` `%TimedLabel` `font_size` 7·`outline_render_priority` 126 (채움 `render_priority` 127), `Orb3D.gd` 자리 = 앞면 + 반지름 × **0.52** 아래·`font_size` `clampi(roundi(반지름 × 0.08), 7, 11)`. 측정 도구 `run_timed_jelly_balance.ps1`에 K5-7~K5-4
- **외곽선이 안 보이던 원인** (Codex 진단, Claude diff 확인): 흰 채움은 `render_priority` 127인데 외곽선은 기본 `outline_render_priority` −1이라 우선순위 10~12의 젤리 몸통·얼굴 뒤에 그려졌다. 126으로 올려 몸통 앞·채움 뒤
- 테스트 358/4/5 (새: K5-4 기본 해시 `bc86d257…`, 숫자 화면 투영 — 위 끝 ≤ 눈 아래 끝 − 2px·아래 끝 ≥ 젤리 아래 끝 + 2px, 외곽선 우선순위 12 < x < 채움). 해시 K5-8 `0aade400…` (L5·8·10 주입)·H8·G2·Z1·T3·C4E·CLASSIC 그대로 (Codex)
- 캡처 직접 확인 (Claude — Codex 캡처 파일만 읽음, 540×960·540×1170 `199`~`206`):
  - `199` '4'·`200` '1'이 눈 아래, 흰 획 둘레에 어두운 외곽선이 보인다 — 노랑 `199`·빨강 `202`·초록 `204`. 두 비율 같음. '4'·'1'이 숫자로 읽힌다
  - 픽셀 (Claude 줄별 측정, 540×960 `199`, x 245~295): 눈 어두운 줄 y 472~487 (488은 흐린 픽셀 2개), 489 빈 줄, 숫자 외곽선 띠 y 490부터, 흰 획 약 y 495~512. 눈 아래 끝 → 숫자 위 끝 사이 2줄 — 기준 (2px 이상) 충족. Codex 값 (눈 472~487, 숫자 491~515, 사이 3px, 흰 획 20px)과 1px 차
  - 외곽선 / 바로 바깥 몸통 밝기 (Codex, 0~255): 노랑 109 / 162, 빨강 108 / 148, 초록 92 / 138
  - `201` NEXT '4', `205` 초록 L1 10개 한 덩어리, `206` 안내 `시한 젤리: 4턴 안에 합치면 한 단계 더` 잘림 없음
  - 작은 흠: `202` (성공 장면)는 캡처 도구가 `set_timed(8, 20)`으로 고정해 숫자 '8'이 보인다 — 기본 4에서는 나오지 않는 숫자. 캡처만의 문제, 게임 영향 없음. 다음에 캡처를 손볼 때 같이

판 균형 (자동 D-save · R D-save, 각 20판, 600턴 상한. 성공 / 0이 됨은 시한 젤리 비율):

| 이름 (숫자) | 평균 턴 (G2 352.70 · 223.05) | 자동 종료/미완료 | 시한/판 | 성공 / 0이 됨 | 두 성공 평균 | 성공까지 턴 | 규칙 |
|---|---:|---:|---:|---:|---:|---:|---|
| K5-8 (8, #144 값) | 211.15 · 153.65 | 20/0 | 16.60 · 11.85 | 65.4 / 29.5% · 62.0 / 31.6% | 63.7% | 1.88 · 2.03 | ✗ |
| K5-7 (7) | 271.35 · 167.55 | 15/5 | 21.65 · 12.80 | 64.7 / 32.3% · 54.3 / 40.6% | 59.5% | 1.65 · 1.55 | ✗ 자동 60% 넘음 |
| K5-6 (6) | 360.75 · 176.00 | 15/5 | 28.85 · 13.70 | 65.3 / 32.6% · 51.5 / 42.7% | 58.4% | 1.31 · 1.57 | ✗ 자동 60% 넘음 |
| K5-5 (5) | 252.45 · 147.25 | 19/1 | 19.90 · 11.20 | 57.8 / 39.7% · 51.8 / 42.4% | 54.8% | 1.09 · 1.08 | ○ |
| **K5-4** (4) | 273.40 · 178.25 | 16/4 | 21.70 · 13.85 | 49.8 / 47.9% · 46.2 / 49.1% | **48.0%** | 0.97 · 0.83 | **○ 50%에 가장 가까움** |

- 시한 젤리를 노리는 쪽 (L-합체 D-save) K5-4 성공 66.3% — 자동 D-save보다 16.5%p 높다. 새 400판 모두 판 밖 이탈 0건
- 해석 (Claude):
  - 처음으로 목표 "운으로 반쯤, 노리면 더"에 맞았다 (48% / 66%)
  - 숫자 8 → 4에서 성공 자동 −15.6%p · R −15.8%p. 자동 D-save는 7·6에서 거의 그대로 (64.7 · 65.3%)이고 5부터 내려간다 — 자동 봇은 놓이고 1~2턴 안에 저절로 합쳐지는 일이 많다
  - 성공은 놓이고 평균 1턴 안 (0.97 · 0.83) — 4턴은 "놓이자마자 짝을 찾아 줘야 하는" 급한 목표다
  - 판 길이는 숫자 순서와 맞지 않는다 (K5-6 361 > K5-4 273 > K5-8 211). 20판 범위 62~600에 600턴 상한 미완료 판이 섞여 판 길이로는 우열을 가리기 어렵다. 다섯 이름 모두 176.4턴 이상
- 남은 것: 손으로 해 보기 (빌드를 요청하면 — `manual_qa_pending.md` 시한 젤리 항목), `202` 캡처 숫자 고정

### 12-ONE.37 시한 젤리가 0이 되면 다른 색 L1 (#146)
사용자 (2026-11-13, #145 병합 뒤): "시한 폭탄이 리미트 도달해도, 같은 색깔로 L1이 생기면 아무 의미가 없잖아. 바로 합쳐지는데" → Claude 진단·선택지 → **"다른 색 L1로"** (Claude 추천)

**지금** (코드 읽기, `4c37082`):
- `TurnManager._advance_timed_jellies()`가 숫자 0인 시한 젤리마다 `_spawn_timed_burst()`를 부른다 → 원본을 없애고 **원본 색** L1 `jelly_timed_burst_count` (10)개를 `_timed_burst_offsets()` 자리 (가운데 + 육각 1겹 6 + 2겹 꼭짓점 3)에 유령으로 놓는다. 간격 = min(L1 지름 + `spawn_margin` = 54, (L5 반지름 80 + L1 반지름 25) ÷ 2 = 52.5) = **52.5** — L1 지름 50보다 2.5 넓어 서로 거의 붙어 있다
- 겹침이 없어 유령이 곧 풀리고, 같은 색·레벨 차 0 (`jelly_merge_level_gap` 1)이라 바로 서로 합쳐진다. 질량: L5 7 → L1 10개 10 → 합치면 L2·L3·L4를 거쳐 다시 L5 (질량 10) 언저리로 돌아간다
- 그 합체들은 보통 반응이라 `on_reaction()`에서 콤보 (`turn_combo += 1`)·점수가 붙는다 → 0이 되는 것이 벌이 아니라 보상일 수 있다
- 정황: #145 K5-4 (0이 됨 47.9%)의 자동 D-save 판 길이 273.40턴 > K5-8 (0이 됨 29.5%) 211.15턴 — 0이 되는 일이 늘어도 판이 짧아지지 않았다
- 원인은 명세다 (Claude): §12-ONE.34 5번 "같은 색 L1"에 §12-ONE.35 (#144) "원본 원 안에 뭉쳐"가 더해져 바로 합체가 됐다

**바꿀 것**:
1. **0이 되면 다른 색 L1**: 자리·개수·유령 시작·점수 없음은 그대로, 색만 바꾼다. 쓰는 색 = 그 차례에 나오는 색 (`color_count_for_turn()` — JELLY는 판 내내 4색: 0 분홍·1 파랑·2 초록·3 노랑) 중 **시한 젤리 색을 뺀 색**. 4색이면 3색
2. **붙은 자리끼리 색이 다르게**: `_timed_burst_offsets()`의 육각 격자에서 이웃 (격자 거리 1)인 두 L1은 색이 다르다. 방법 (권장): 축 좌표 (q, r)에서 칸 = (q − r) mod 3, 색 = (시한 젤리 색 + 1 + 칸) mod 색 수. 지금 10개 배치 (가운데·1겹 6·2겹 꼭짓점 3)는 칸별 1·3·6개 — 고르지 않아도 된다. 새 난수 없음
   - 시한 젤리 색을 뺀 색이 3색보다 적을 때 (지금 설정에서는 없음): 그 색들을 차례로 — 이웃 같은 색을 허용
3. **켜고 끄기**: 새 필드 `jelly_timed_burst_other_colors` (bool, 기본 **true**). false = #145 그대로 (원본 색) — false 주입으로 K5-4 해시 `bc86d257…`이 그대로여야 한다
4. **판 균형 다시 재기** (다른 색 규칙, L5·숫자 4 고정. §12-ONE.36과 같은 다섯 봇·시드·20판·600턴 상한·같은 칸):

| 이름 | `jelly_timed_burst_count` |
|---|---:|
| B10 | 10 (지금) |
| B8 | 8 |
| B6 | 6 |

   - 칸 추가: **0이 된 정착 안에서 터진 L1끼리 합친 수** (판당·0이 됨 한 번당), 터진 L1이 그 정착 안에서 판 위 다른 젤리와 합친 수
   - **새 기본값 고르는 규칙** (Claude가 미리 정함): 자동 D-save와 R D-save 성공 비율이 **둘 다 40~60%**이고 **자동 D-save 평균 턴이 176.4 이상**인 이름 중 **L1 수가 가장 많은 것** (벌이 가장 센 것). 그 수를 `default_config.tres` 기본으로 두고 해시를 고정한다. **하나도 없으면 B10 그대로** 두고 회신 맨 앞에 적는다
   - 비교 기준: #145 K5-4 (같은 색 10개) 표 값 — 다시 재지 않는다
5. **캡처** (두 비율, 실제 창): `205` (0이 된 직후) 다시 — L1이 시한 젤리와 다른 색, 붙은 L1끼리 다른 색. **새 `207`**: 0이 된 정착이 끝난 뒤 (유령이 풀리고 멈춘 상태) — 터진 L1이 합쳐지지 않고 남아 있는지. `202`는 숫자를 `jelly_timed_turns` 기본으로 (#145 작은 흠 — 지금 '8' 고정)
6. **테스트**: 터진 L1 색이 원본 색과 다르고 나오는 색 범위 안, 이웃 (중심 거리 ≤ 간격 + 작은 여유) L1끼리 색이 다름, false 주입 = #145 그대로 (K5-4 해시 `bc86d257…`). 해시: 시한 젤리를 끈 묶음 (T3·C4E·Z1·G2)·CLASSIC 그대로. 시한 젤리를 켠 묶음 (H8·K5-8 주입)은 0이 될 때 색이 바뀌어 달라질 수 있다 — 새 값으로 고치고 회신에 옛 값·새 값을 함께 적는다. 새 기본 해시 고정
7. **빌드 없음**: `project.godot` 버전·Release 파일은 건드리지 않는다. 확인용 `-Debug`는 써도 된다

- 그대로: 시한 젤리 규칙 나머지 (차례·숫자 4·숫자 줄어드는 때·성공 +1·L5·뭉쳐 놓는 자리·유령 시작·점수 없음·안내 한 줄), 판 위 숫자, 지금 규칙·수치 전부, 그림·연출 (명세에 없는 것 없음, 고리 모양 금지 — 색만 바뀐다), 사용자 저장 파일
- 위험 (Claude 추정): 0이 되는 일이 판당 약 10번 (K5-4 자동 D-save 21.7 × 47.9%)이라 다른 색 L1 10개가 매번 판에 남으면 판이 크게 짧아질 수 있다 — 그래서 8·6을 같이 잰다. L1 6개면 질량은 7 → 6으로 줄지만 세 색으로 흩어져 정리가 어렵다. 터진 L1이 판 위 같은 색 젤리와 닿아 합쳐지는 것은 보통 규칙대로다. 격자에서 두 칸 떨어진 같은 색 L1 (중심 거리 약 91)은 정착 중 굴러 만나 합쳐질 수 있다 — 측정 칸으로 본다
- 회신 맨 앞에 적을 것: 규칙에 맞는 이름 없음 (B10 유지), 0이 된 정착 안 터진 L1끼리 합체가 0이 됨 한 번당 평균 1건 이상, 판 밖 이탈 1건 이상, 시한 젤리를 끈 해시 바뀜, false 주입 K5-4 해시 바뀜
- 병합: Claude 검수 뒤 병합. "맨 앞" 조건이 있으면 병합 전에 사용자에게 묻는다

**#146 결과 — 병합 보류** ([PR #146](https://github.com/jeongmo-dot/gravity_orb/pull/146) 브랜치 끝 `99a703f`, 병합하지 않음. 2026-11-14 사용자 "병합 보류·벌 다시 설계" → "회색 돌로 굳기" (§12-ONE.38). 측정·캡처는 Codex, 검수는 Claude — Claude 재실행 없음)
- 회신 맨 앞 경고 한 건: 기본 B10에서 0이 될 때마다 터진 L1끼리 합체가 평균 1건 이상 — 자동 D-save 1.908·자동 D-all 1.786·R D-save 1.543·L-합체 D-save 1.667·L-합체 D-all 1.835. 나머지 맨 앞 조건은 없음 — B10·B8·B6 모두 고르는 규칙을 충족해 규칙대로 B10 (Codex)
- 구현은 명세대로다 (diff 대조): `TurnManager._timed_burst_color()` — 그 차례 색 수에서 원본 색을 뺀 색 (원본 + 1부터 차례로), 칸 = (q − r) mod 3. `_timed_burst_cells()`·`_project_hex_cell()`로 자리는 그대로. 새 필드 `jelly_timed_burst_other_colors` (true). 측정용 `timed_burst_internal_merge_count`·`timed_burst_board_merge_count`. 테스트 361/4/5, false 주입 K5-4 `bc86d257…` 그대로, 시한 젤리를 끈 해시 그대로 (Codex)
- 캡처 직접 확인 (Claude — Codex 캡처 파일만 읽음): `205` 초록 L5 → 노랑 1·분홍 3·파랑 6 (칸 1·3·6), 붙은 자리끼리 다른 색. `207` (정착 뒤, 빈 판) 10개 → 7개 (파랑 L1·L2·L2·L1, 분홍 L2·L1, 노랑 L1) — 3쌍 합체, 화면에 `x8 COMBO 4`·`NICE!`·`+32` (실패 직후 칭찬). 두 비율 같음. `202` 숫자 4

판 균형 (자동 D-save · R D-save, 각 20판, 600턴 상한. 성공 / 0이 됨은 시한 젤리 비율):

| 이름 | 평균 턴 | 성공 / 0이 됨 | 두 성공 평균 | 터진 L1끼리 합체 (0이 됨 한 번당) | 판 위 젤리와 합체 (〃) |
|---|---:|---:|---:|---:|---:|
| K5-4 같은 색 10개 (#145) | 273.40 · 178.25 | 49.8 / 47.9% · 46.2 / 49.1% | 48.0% | (재지 않음) | (재지 않음) |
| **B10** (다른 색 10개) | 282.45 · 165.20 | 54.4 / 43.3% · 40.2 / 54.3% | 47.3% | 1.908 · 1.543 | 1.892 · 1.862 |
| B8 | 296.95 · 160.10 | 53.8 / 43.7% · 46.3 / 49.6% | 50.1% | 0.908 · 0.942 | 1.237 · 1.264 |
| B6 | 328.80 · 161.35 | 54.6 / 43.3% · 42.4 / 51.6% | 48.5% | 0.388 · 0.628 | 0.744 · 0.946 |

- 해석 (Claude):
  - L5로 다시 뭉치는 일은 없어졌다 — 정착 뒤 10개 중 약 6개가 따로 남는다 (터진 L1끼리 1.9 + 판 위 젤리와 1.9)
  - 색이 3개뿐이라 두 칸 떨어진 자리 (중심 거리 약 91)는 같은 색일 수밖에 없고, 칸이 1·3·6으로 한 색에 몰린다 → 정착 중 무더기가 흘러내리면 같은 색끼리 만난다
  - 그 합체가 보통 반응이라 콤보·점수·칭찬이 붙는다 (`207`) — 실패가 보상처럼 보인다
  - 판 길이로 벌이 보이지 않는다 — 자동 D-save는 같은 색보다 길고 (282 ↔ 273), R D-save만 7% 짧다. L1 10개 = 질량 10은 평소 들어오는 양 (턴당 최대 5)의 두 턴치라 판을 채우는 힘이 작다. 사람에게 진짜 손해는 키우던 L5를 잃는 것인데 봇은 이를 아까워하지 않는다
- 결정: Claude가 경고·콤보·칭찬·판 길이를 알림 → 사용자 "병합 보류·벌 다시 설계" → 선택지 (회색 돌로 굳기·같은 색 한 단계 아래로·다음 생성 늘리기·다른 색 L1 + 칭찬 없앰) → **"회색 돌로 굳기"** → §12-ONE.38 (#147). PR #146은 병합하지 않고 #147 병합 때 닫는다

### 12-ONE.38 시한 젤리가 0이 되면 회색 굳은 젤리 (#147)
사용자 (2026-11-14, #146 검수 중): Claude가 경고 (터진 L1끼리 0이 될 때마다 1.5~1.9쌍 합체)·실패 직후 콤보·칭찬·봇 판 길이로 벌이 보이지 않음을 알림 → "병합 보류·벌 다시 설계" → **"회색 돌로 굳기"** (Claude 추천)

**지금** (main `0d0dedb`): 0이 되면 원본 색 L1 10개 (#145, §12-ONE.36). #146 (다른 색 L1)은 병합하지 않았다 — 이 항목은 main 위에서 하고 #146 브랜치를 쓰지 않는다

**바꿀 것**:
1. **0이 되면 굳는다**: 시한 젤리 숫자가 0이 되는 순간 (지금 `_advance_timed_jellies()` 자리) 그 젤리를 없애지 않고 **굳은 젤리**로 바꾼다. 자리·레벨·크기·질량·속도 그대로 (L5 반지름 80). L1을 쏟지 않는다. 점수 없음
2. **굳은 젤리 규칙**:
   - **어떤 젤리와도 반응하지 않는다** — 같은 색 합체, 다른 색 대폭발, 터치 청소 (L1), 색 청소 소폭발의 청소 대상, 터치 소폭발 대상 모두 아님. 원래 색은 반응에 쓰지 않는다
   - 물리는 보통 젤리 그대로 — 중력·마찰·밀기 (소폭발·대폭발의 미는 힘 포함)를 받는다. 입구 대기 판정·방향 경고·게임 오버 판정에서 보통 젤리처럼 자리를 차지한다
   - **남은 턴**: 굳을 때 `jelly_timed_stone_turns`. 굳은 턴 끝에는 줄지 않고, 그 뒤 턴이 끝날 때마다 (`_on_settled()` 일반 경로, 시한 젤리 숫자와 같은 때) 1씩 준다
   - **0이 되면 부서져 사라진다** (점수 없음). 사라진 뒤 정착을 한 번 더 기다린 다음 입구 대기 판정·입력 대기 (지금 0이 된 뒤 정착과 같은 방식). 그 정착 안 합체는 보통 규칙대로
   - 같은 턴 끝에 굳기와 부서지기가 함께 일어나면 둘 다 처리하고 정착은 한 번
3. **그림**:
   - **몸통 색만 회색** — 기준 sRGB (0.55, 0.57, 0.60): 분홍·파랑·초록·노랑 어느 것과도 헷갈리지 않고 배경보다 밝게. 얼굴·하이라이트·젤리 모양은 그대로
   - 판 위 숫자: 시한 젤리 숫자와 같은 `%TimedLabel` (자리·크기·흰 글자·어두운 외곽선 그대로)에 **남은 턴**
   - 새 연출 없음 — 굳을 때는 색과 숫자만 바뀌고, 부서질 때는 지금 있는 사라짐 그림 하나를 그대로 쓴다 (회신에 어느 것을 썼는지 적는다). 고리·원 테두리·파편 금지
4. **안내 한 줄**: 판에서 처음 굳은 젤리가 생길 때 한 번 — `굳은 젤리: <jelly_timed_stone_turns>턴 동안 합칠 수 없음`. 지금 안내 줄과 같은 방식 (§12-ONE.33 넘칠 때 줄이기, 다른 안내가 떠 있으면 뒤에 줄을 선다)
5. **새 필드**: `jelly_timed_stone_enabled` (bool, 기본 **true**. false = #145 그대로 — 원본 색 L1 `jelly_timed_burst_count`개, K5-4 해시 `bc86d257…` 유지), `jelly_timed_stone_turns` (int, 기본은 아래 측정으로 고름)
6. **판 균형 측정** (L5·숫자 4 고정. §12-ONE.36과 같은 다섯 봇·시드·20판·600턴 상한·같은 칸):

| 이름 | `jelly_timed_stone_turns` |
|---|---:|
| S6 | 6 |
| S12 | 12 |
| S18 | 18 |

   - 칸 추가: 판당 굳은 젤리 수, 동시에 있던 굳은 젤리 최대, 게임이 끝날 때 판에 있던 굳은 젤리 수, **굳은 젤리가 반응 (합체·대폭발·청소)에 들어간 수** (0이어야 한다)
   - **새 기본값 고르는 규칙** (Claude가 미리 정함): 자동 D-save와 R D-save 성공 비율이 **둘 다 40~60%**이고 **자동 D-save 평균 턴이 176.4 이상**인 이름 중 **남은 턴이 가장 긴 것** (벌이 가장 센 것). 그 값을 `default_config.tres` 기본으로 두고 해시를 고정한다. **하나도 없으면 S6**을 기본으로 두고 회신 맨 앞에 적는다
   - 비교 기준: #145 K5-4 (같은 색 L1 10개) 표 값 — 다시 재지 않는다
7. **캡처** (두 비율, 실제 창): `204` (숫자 1인 시한 젤리)·`205` (0이 된 직후 — 회색 굳은 젤리, 숫자 = 남은 턴)·**새** `207` (굳은 젤리 숫자 1)·`208` (부서진 뒤 정착)·`209` (첫 굳은 젤리 안내 한 줄). `202`는 숫자를 `jelly_timed_turns` 기본으로 (#145 작은 흠 — 지금 '8' 고정). 굳은 젤리 몸통과 숫자가 두 비율에서 읽히는지 본다
8. **테스트**: 0이 되면 굳은 젤리 (자리·레벨·크기 그대로, L1 없음, 점수 0), 같은 색 L4·L5·L6과 닿아도 합쳐지지 않음, 다른 색 L6 이상과 닿아도 대폭발 없음, 터치 청소·색 청소 대상 아님, 남은 턴이 줄고 0에서 사라진 뒤 정착, 안내 한 줄 한 번, false 주입 = #145 그대로 (K5-4 해시 `bc86d257…`). 해시: 시한 젤리를 끈 묶음 (T3·C4E·Z1·G2)·CLASSIC 그대로, 켠 묶음 (H8·K5-8 주입)은 바뀌면 옛 값·새 값을 함께 적는다. 새 기본 해시 고정
9. **빌드 없음**: `project.godot` 버전·Release 파일은 건드리지 않는다. 확인용 `-Debug`는 써도 된다

- 그대로: 시한 젤리 규칙 나머지 (차례·숫자 4·숫자 줄어드는 때·성공 +1·L5·미리보기·시한 젤리 안내 한 줄), 판 위 숫자 자리·모양, 지금 규칙·수치 전부, 사용자 저장 파일. `jelly_timed_burst_count`는 `jelly_timed_stone_enabled`가 false일 때만 쓴다
- 위험 (Claude 추정): 0이 되는 일이 판당 약 10번 (K5-4 자동 D-save 21.7 × 47.9%)이라 S18이면 굳은 젤리가 늘 1~2개 판에 있다. L5 하나는 판 넓이의 약 2.2% (지름 160, 판 960)지만 합쳐지지 않아 자리를 오래 막고, 입구 근처에 서면 게임 오버로 바로 이어질 수 있다. 너무 세면 판 길이가 176.4턴 아래로 내려간다 — 그래서 6·12·18을 같이 잰다
- 회신 맨 앞에 적을 것: 규칙에 맞는 이름 없음 (S6 기본), 굳은 젤리가 반응에 들어간 일 1건 이상, 판 밖 이탈 1건 이상, 시한 젤리를 끈 해시 바뀜, false 주입 K5-4 해시 바뀜
- 병합: Claude 검수 뒤 병합. "맨 앞" 조건이 있으면 병합 전에 사용자에게 묻는다

**#147 결과 — 병합** ([PR #147](https://github.com/jeongmo-dot/gravity_orb/pull/147) `2371786`, 2026-11-14 사용자 "병합 + 후속: 숫자 고치기" (Claude 검수 지적을 들은 뒤). 회신 맨 앞 경고 0건. 브랜치 끝 `47d13fb`, 병합 커밋 트리 = `47d13fb` 트리. 측정·캡처는 Codex, 검수는 Claude — Claude 재실행 없음. 빌드 없음 — `project.godot` 0.16.10 그대로, Release 미생성, 확인용 Debug만. [PR #146](https://github.com/jeongmo-dot/gravity_orb/pull/146)은 병합하지 않고 닫음 — 브랜치 `timed-burst-colors`는 남김)
- 규칙대로 **S18** — S6·S12·S18 모두 고르는 규칙을 충족해 남은 턴이 가장 긴 S18 (Codex 선택 도구, Claude 표 대조)
- 구현은 명세대로다 (diff 대조):
  - `TurnManager._advance_timed_jellies()` — 굳은 젤리 남은 턴을 먼저 줄이고 (0이면 `_remove_timed_stone()` → `CollisionResolver.remove_jelly_with_clean_visual()` = 터치 청소의 줄어드는 그림), 그다음 숫자 0인 시한 젤리를 `_harden_timed_jelly()` (false면 `_spawn_timed_burst()`). 그래서 굳은 턴에는 줄지 않는다. 굳기·부서지기가 있으면 정착 한 번 더
  - `Orb`·`Orb3D` `is_timed_stone`·`timed_stone_turns_remaining`·`set_timed_stone()`·`decrement_timed_stone_turn()`. 몸통 `JellyOrbArt.stone_body_material()` (sRGB 0.55, 0.57, 0.60), 2D 미리보기 `stone_preview_texture_for()`, 숫자는 `%TimedLabel`
  - 반응 제외: `CollisionResolver._pair_can_react()`·`_is_valid_reaction_orb()`, `flush()`가 분류 전에 `_pair_can_react()`를 확인
  - HUD 안내 `굳은 젤리: %d턴 동안 합칠 수 없음` — 다른 안내가 있으면 뒤에 줄 선다. 새 필드 `jelly_timed_stone_enabled` true·`jelly_timed_stone_turns` 18
- 테스트 362/4/5. 해시: 시한 젤리를 끈 G2·Z1·T3·C4E·CLASSIC 그대로, false 주입 K5-4 `bc86d257…` 그대로, H8 `af427045…` → `790bb962…`, K5-8 `0aade400…` → `3b814220…`, 새 기본 (K5-4 + S18) `463995c4…` (Codex)
- 캡처 직접 확인 (Claude — Codex 캡처 파일만 읽음): `205` 회색 굳은 젤리·숫자 18·얼굴과 하이라이트 그대로, `207` 숫자 1, `208` 사라진 뒤 잔여 없음, `209` 안내 한 줄 두 비율 잘림 없음, `202` 숫자 4
- **Claude 검수 지적 — 두 자리 숫자가 읽히지 않는다**: `205` ×5 확대 (두 비율 같음)에서 '18'이 '1目'·'13'처럼 뭉개진다. 540×960 줄별 밝기 (x 244~296, y 486~522): 몸통 124~154, 흰 획 대부분 175~224, 225 이상은 몇 픽셀뿐. '1'은 위쪽 깃발만 밝고 세로 획이 흐리며, 숫자 둘레가 어두운 상자처럼 보인다. 한 자리 '1' (`207`)은 읽힌다 → 18~10의 9턴 동안 숫자를 읽기 어렵다
  - 원인 (Claude 코드 읽기, 추정): `%TimedLabel` `font_size` 7 (L5) + `pixel_size` 0.0018 + `fixed_size` — 글자를 약 7px로 그린 뒤 화면에서 약 3배 (흰 획 약 20px)로 키운다. `Orbitron[wght].ttf.import`는 MSDF 꺼짐 (`multichannel_signed_distance_field=false`). `outline_size` 4도 글자 픽셀 기준이라 화면에서 약 12px. #145의 '4'·'1'은 모양이 단순해 버텼다

판 균형 (자동 D-save · R D-save, 각 20판, 600턴 상한. 성공 / 0이 됨은 시한 젤리 비율):

| 이름 | 평균 턴 (G2 352.70 · 223.05) | 성공 / 0이 됨 | 두 성공 평균 | 굳음/판 | 동시 최대 | 끝날 때 남은 굳은 젤리/판 | 굳은 젤리 반응 |
|---|---:|---:|---:|---:|---:|---:|---:|
| K5-4 같은 색 L1 10개 (#145) | 273.40 · 178.25 | 49.8 / 47.9% · 46.2 / 49.1% | 48.0% | — | — | — | — |
| S6 | 367.05 · 191.85 | 53.3 / 45.0% · 45.2 / 50.2% | 49.3% | 13.30 · 7.50 | 1 · 1 | 0.25 · 0.10 | 0 |
| S12 | 343.35 · 176.00 | 54.7 / 43.2% · 48.9 / 46.7% | 51.8% | 11.85 · 6.30 | 2 · 1 | 0.70 · 0.50 | 0 |
| **S18** | **197.00 · 159.20** | 49.7 / 45.8% · 49.0 / 45.3% | **49.4%** | 7.00 · 5.55 | 2 · 2 | 0.70 · 0.95 | 0 |

- 300판 모두 판 밖 이탈 0, 굳은 젤리 반응 0 (다섯 봇 모두)
- 해석 (Claude):
  - 처음으로 벌이 판 길이에 보인다 — S18 자동 D-save 197.00턴 (같은 색 273.40 대비 −28%), R D-save 159.20 (−11%)
  - S6·S12는 같은 색보다 판이 **길다** (367 · 343). 굳은 젤리가 부서질 때 L5 (질량 7)가 점수 없이 사라져 판이 빈다 — 빨리 부서지면 벌이 아니라 판 청소가 된다. 18턴은 버텨야 자리를 막는 손해가 더 크다
  - 성공 비율은 세 이름 모두 45~55% — 굳는 규칙은 성공에 거의 영향이 없다
  - 20판 표본이라 판 길이 편차가 크다 (S12 자동 D-save 105~600)
- 남은 것: 두 자리 숫자 읽기 → §12-ONE.39 (#148). 손으로 해 보기 (빌드를 요청하면)

### 12-ONE.39 시한 젤리·굳은 젤리 숫자를 또렷하게 (#148)
사용자 (2026-11-14, #147 검수 중): Claude가 굳은 젤리 위 두 자리 숫자 ('18')가 뭉개져 읽기 어렵다고 알림 → **"병합 + 후속: 숫자 고치기"** (Claude 추천)

**지금** (main `2371786`): `scenes/Orb3D.tscn` `%TimedLabel` (`Label3D`): Orbitron 굵기 700 (`FontVariation`), `pixel_size` 0.0018, `fixed_size`, `billboard`, `no_depth_test`, `outline_size` 4, `outline_modulate` (0.02, 0.035, 0.07, 0.96), `render_priority` 127·`outline_render_priority` 126. `scripts/spike/Orb3D.gd` `font_size` `clampi(roundi(반지름 × 0.08), 7, 11)` (L5 → 7), 자리 = 앞면 + 반지름 × 0.52 아래. `assets/fonts/Orbitron[wght].ttf.import` `multichannel_signed_distance_field=false`. 증상·추정 원인: §12-ONE.38 "#147 결과"

**바꿀 것**:
1. **글자를 화면 크기에 가깝게 그린다**: 화면에 보이는 크기는 그대로 두고, 작게 그린 글자를 크게 늘리는 일을 없앤다. 방법은 Codex가 고른다 — 예: `font_size`를 올리고 `pixel_size`를 같은 비율로 내림, 또는 Orbitron MSDF. 원인 (늘려서 흐려짐인지)을 확인해 회신에 적고, 고른 방법과 이유를 적는다
2. **외곽선 두께**: 화면에서 흰 획 바깥 **2~3px**. 색은 그대로
3. **크기·자리는 #145 기준 그대로**: 540×960 L5에서 흰 획 높이 18~22px, 외곽선 포함 숫자 전체가 눈 아래 끝보다 2px 이상 아래, 젤리 윤곽 안 (두 자리 포함 3px 이상 여유), 가로 가운데
4. **읽힘 기준** (540×960 캡처 픽셀, 밝기 0~255 BT.709):
   - 숫자마다 모든 획의 가운데 밝기 **225 이상** ('8'의 가로 세 줄과 세로 획, '0'의 둘레, '1'의 세로 획 전체)
   - '8'의 두 구멍·'0'의 구멍 가운데는 흰 획과 구분된다 (밝기 175 미만)
   - 외곽선은 바로 바깥 몸통보다 40 이상 어둡다 (#145 기준과 같음)
   - 대상: 굳은 젤리 '18'·'10'·'1', 시한 젤리 (노랑) '4'·'1'
5. **그대로**: 글꼴 (Orbitron 굵기 700), 흰 글자, 외곽선 색, 굳은 젤리 몸통 색 (0.55, 0.57, 0.60), 숫자 자리 규칙, NEXT·THEN 숫자, HUD 글자, 규칙·수치 전부, 연출 (명세에 없는 것 금지 — 숫자 뒤 원판·배경 원·고리 금지)
6. **캡처** (두 비율, 실제 창): `199` (시한 4)·`200` (시한 1)·`205` (굳은 18)·`207` (굳은 1)·**새 `210`** (굳은 10). 각 숫자의 **×5 확대 조각** (최근접 확대)을 `artifacts/screens/<비율>/zoom/`에 만들고, 회신에 경로와 4번 측정값을 적는다
7. **테스트**: 화면에 보이는 글자 높이 ÷ 글자를 그리는 크기 (`font_size`. MSDF면 그 방식에 맞는 확인) ≤ **1.2**를 같은 좌표계에서 확인, 외곽선 화면 두께 2~3px, 기존 눈 아래·윤곽 안 테스트를 두 자리 ('18')로도. 해시는 모두 그대로 (그림만 바뀜) — 새 기본 (K5-4 + S18) `463995c4…`, false 주입 K5-4 `bc86d257…`, G2·Z1·T3·C4E·CLASSIC·H8 `790bb962…`·K5-8 `3b814220…`
8. **빌드 없음**: `project.godot` 버전·Release 파일은 건드리지 않는다. 확인용 `-Debug`는 써도 된다

- 위험 (Claude 추정): Orbitron 가져오기 설정 (MSDF)을 바꾸면 Orbitron을 쓰는 다른 글자 (HUD 숫자 등)도 같이 바뀔 수 있다 — 그러면 `%TimedLabel` 전용 글꼴 자원으로 나누거나 1번의 다른 방법을 쓴다. HUD 캡처를 #147과 비교해 바뀐 곳이 없는지 본다. 두 자리를 키우면 가로가 윤곽 밖으로 나갈 수 있다 — 3번 여유를 먼저 지킨다
- 회신 맨 앞에 적을 것: 4번 읽힘 기준을 못 맞춘 숫자, 흰 획 높이 18~22px 밖, 숫자가 눈·윤곽과 겹침, HUD 등 다른 글자 모양이 바뀜, 해시 바뀜
- 병합: Claude 검수 뒤 병합. "맨 앞" 조건이 있으면 병합 전에 사용자에게 묻는다

**#148 결과 — 병합** ([PR #148](https://github.com/jeongmo-dot/gravity_orb/pull/148) `ea253f5`, 2026-11-14 사용자 "확인". 회신 맨 앞 경고 0건, Claude 검수 지적 없음. 브랜치 끝 `a8ab266`, 병합 커밋 트리 = `a8ab266` 트리. 캡처·측정은 Codex, 검수는 Claude — Claude 재실행 없음. 빌드 없음 — `project.godot` 0.16.10 그대로, Release 미생성, 확인용 Debug만)
- 원인 확인 (Codex): `font_size` 7로 그린 글자가 화면에서 약 3배로 늘어났고, 외곽선 4 (글자 픽셀)도 화면 약 12px로 늘어 '8'의 구멍과 획 사이를 덮었다 — Claude 추정과 같음
- 구현 (diff 대조): 전역 Orbitron 가져오기·MSDF는 그대로 두고 `%TimedLabel`만 바꿨다 — `Orb3D.tscn` `font_size` 7 → **28**, `pixel_size` 0.0018 → **0.00045** (곱 0.0126 그대로 → 화면 크기·자리 그대로). `Orb3D.gd` `font_size` `clampi(roundi(반지름 × 0.32), 28, 44)` (예전 식의 4배), `outline_size` 4 그대로 → 화면 약 2.6~2.7px. 상수 `TIMED_LABEL_PIXEL_SIZE`·`TIMED_LABEL_FONT_SCALE`·`TIMED_LABEL_FONT_MIN`·`TIMED_LABEL_FONT_MAX`·`TIMED_LABEL_OUTLINE_SIZE`
- 테스트 362/4/5 (숫자 테스트를 두 자리 '18'로 — 글꼴·픽셀 크기, 윤곽 안 좌우 3px, 눈 아래). 해시 모두 그대로 — 새 기본 `463995c4…`, false 주입 K5-4 `bc86d257…`, G2·Z1·T3·C4E·CLASSIC·H8·K5-8 (Codex). 화면 높이 ÷ 그리는 크기 테스트는 목표 높이 20px를 상수로 넣어 계산한다 (화면 투영으로 재지 않음) — 캡처 픽셀 측정이 뒷받침
- Codex 픽셀 측정 (540×960, 두 비율 같음): 흰 획 높이 굳은 18px·시한 19px, 획 가운데 최저 225~255, '8' 구멍 135·128, '0' 안쪽 135·102, 외곽선 화면 2.57~2.71px, 몸통보다 40 이상 어두움
- 캡처 직접 확인 (Claude — Codex 캡처와 ×5 확대 조각만 읽음): 굳은 '18'·'10'·'1', 노랑 '4'·'1' 모두 또렷 (두 비율). '0'은 Orbitron 글꼴의 빗금 0. 540×960 `205`·`210` 줄별 밝기 (x 228~312): 눈 아래 끝 y 487 → 숫자 외곽선 위 끝 y 492 (사이 빈 줄 489~491), 흰 획 y 494~511 (18px — 기준 18~22px의 아래 끝), 외곽선 아래 끝 y 513 → 젤리 윤곽까지 '1' 아래 모서리 약 5px·가운데 7px, 좌우 약 12px. '8' 두 구멍·'0' 안쪽이 몸통 밝기로 보인다
- HUD·NEXT·THEN·Orbitron 가져오기 변경 없음 (diff: `Orb3D.tscn`·`Orb3D.gd`·테스트·캡처 도구만)

### 12-ONE.40 상한 뒤에 닿은 합체도 그 턴 안에 (#149)
사용자 (2026-11-14): **"턴 타임 아웃 때문에 공이 안합쳐지는 경우가 있는데, 타임 아웃 추가 시간 줘서 그 턴 안에 합쳐지게 해줘"**

**지금** (코드 읽기, main `c135baf`):
- `TurnManager._physics_process()`: `settle_elapsed`가 `max_settle_time` (1.5초)에 닿으면 `CollisionResolver.set_accepting_new_jelly_merges(false)` — 그 뒤 닿은 합체 가능 쌍은 `flush()`에서 `_deferred_jelly_merge_pairs`로 빠지고 시작하지 않는다. 진행 중 합체가 끝나면 `sweep_resting_contacts()` (이것도 미뤄짐) → `_on_settled()` → 입력 대기. 미뤄진 쌍은 입력 대기 내내 닿은 채 있다가 다음 턴 `_begin_settle()` 뒤에 합쳐진다
- #127 측정 (그때 설정): 턴의 96.3%가 1.5초 상한으로 끝남 (젤리가 완전히 멈추지 않음), 입력 대기 때 닿은 합체 가능 쌍이 있던 턴 3.0% (봇 한 판에 약 4번), 미뤄진 합체 97건 / 입력 대기 2,762턴. 그때 Claude 판단: "규칙은 그대로, 플레이에서 거슬리면 다시" (§12-ONE.20 "#127 결과") → 이번에 사용자가 거슬린다고 함
- 진행 표시: `TurnInputIndicator._classic_busy_progress()` = `settle_elapsed / max_settle_time` (0~1로 자름)

**바꿀 것** (JELLY만):
1. **상한 뒤 합체 연장**: `settle_elapsed`가 `max_settle_time`에 닿아도 새 합체를 바로 막지 않고 **합체 연장**에 들어간다
   - 연장 중에는 새 합체를 받는다 (닿은 합체 가능 쌍은 바로 과정 시작 — 상한 전과 같음). 움직임이 멈추기를 기다리지는 않는다
   - 매 프레임: 진행 중 합체 0 **그리고** 닿은 합체 가능 쌍 0 (`sweep_resting_contacts()`·proximity 판정과 같은 기준)이면 바로 턴 끝 (`_on_settled()`). 그래서 닿은 쌍이 없으면 지금과 같은 시점 (1.5초)에 끝난다
   - **연장 상한** `jelly_merge_extension_max` (초, 새 필드, 기본 **1.5** — 턴 최대 3.0초, 기획서 0.3 이전 상한과 같음): 연장이 이만큼 지나면 지금처럼 새 합체를 막고 진행 중 합체가 끝나면 턴 끝. 그때 남은 쌍만 다음 턴으로 미룬다
   - 연장 중 합체는 그 턴의 반응 — 콤보·점수·칭찬은 지금 규칙대로 이어진다
   - 시작 정착·터치 소폭발 정착·시한 젤리 전환 정착 (굳기·부서지기)에도 같은 규칙
   - CLASSIC·BLITZ 등 JELLY 밖 모드는 지금 그대로
2. **진행 표시**: 연장 중에는 가득 찬 상태 (1) 그대로. 새 그림·연출 없음
3. **새 필드**: `jelly_merge_extension_max` (float, 기본 1.5). **0 = 지금 그대로** (상한에서 바로 막음) — 0 주입으로 지금 해시가 모두 그대로여야 한다
4. **측정**: 자동 플레이 (§12-ONE.38과 같은 다섯 봇·시드·20판·600턴 상한, 지금 기본 설정 = 시한 젤리 L5·4·굳은 젤리 18) **E0 (0, 지금)·E1.5 (1.5)** 나란히:
   - 입력 대기 때 닿은 합체 가능 쌍이 있던 턴 수·비율, 쌍 (평균·최대) — 지금 있는 `input_waiting_touching_merge_*`
   - 다음 턴으로 미뤄진 합체 수 (`deferred_jelly_merge_count`)
   - 연장을 쓴 턴 비율, 연장 시간 (평균·최대), 연장 상한에 닿은 턴 수
   - 평균 턴 시간, 1.5초 상한으로 끝난 턴 비율, 판 길이·점수·턴당 합체·대폭발, 시한 젤리 성공/굳음, 판 밖 이탈
   - 값 1.5는 고정 (고르는 규칙 없음). 해석은 Claude
5. **테스트**: 상한 뒤에 닿은 같은 색 쌍이 그 턴 안에 합쳐지고 `reaction_applied`가 `_on_settled()`보다 먼저 온다, 닿은 쌍이 없으면 연장 없이 상한에서 바로 턴 끝, 연쇄가 이어져도 연장 상한에서 턴 끝 (새 합체를 막고 진행 중 합체 완성 뒤), 연장 중 합체가 같은 턴 콤보로 셈, 진행 표시 1 유지, 0 주입 = 지금 그대로, JELLY 밖 모드 그대로
   - 해시: **0 주입이면 모두 지금 값 그대로** (새 기본 `463995c4…`, false 주입 K5-4 `bc86d257…`, G2·Z1·T3·C4E·H8·K5-8). 기본 (1.5)에서는 상한 뒤 합체가 앞당겨져 JELLY 해시가 바뀔 수 있다 — 바뀐 것은 새 값으로 고치고 회신에 옛 값·새 값을 함께 적는다. CLASSIC 그대로
6. **캡처**: 전체 캡처를 두 비율로 다시 찍어 바뀐 장면이 없는지 본다 (정지 장면은 그대로여야 한다)
7. **빌드 없음**: `project.godot` 버전·Release 파일은 건드리지 않는다. 확인용 `-Debug`는 써도 된다

- 그대로: `max_settle_time` 1.5·`stable_duration` 0.33·안정 임계, 합체 과정 시간 (`jelly_merge_duration` 0.3), 규칙·점수·수치 전부, 그림·연출, 사용자 저장 파일
- 위험 (Claude 추정): 연장은 닿은 쌍이 있을 때만 써서 대부분의 턴은 그대로 1.5초다 (#127 기준 약 3%의 턴). 젤리가 계속 조금씩 움직여 연장 중에 새 쌍이 계속 닿으면 3.0초까지 늘 수 있다 — 연장 상한에 닿는 턴 수로 본다. 연장 중 연쇄가 콤보를 늘려 점수가 조금 오를 수 있다
- 회신 맨 앞에 적을 것: E1.5에서 입력 대기 때 닿은 쌍이 남은 턴이 0.5% 넘음, 평균 턴 시간이 0.2초 이상 늚, 연장 상한에 닿은 턴이 1% 넘음, 판 밖 이탈 1건 이상, 0 주입 해시 바뀜
- 병합: Claude 검수 뒤 병합. "맨 앞" 조건이 있으면 병합 전에 사용자에게 묻는다

**#149 결과 — 병합** ([PR #149](https://github.com/jeongmo-dot/gravity_orb/pull/149) `7876b8f`, 2026-11-14 사용자 "측정 없이 병합". 브랜치 끝 `d56a4f0`, 병합 커밋 트리 = `d56a4f0` 트리. 테스트·캡처는 Codex, 검수는 Claude — Claude 재실행 없음. 빌드 없음 — `project.godot` 0.16.10 그대로, Release 미생성, 확인용 Debug만)
- **측정 (4번) 없음**: Codex가 사용자 지시 ("풀테스트를 요청하기 전까지 대규모 시뮬레이션을 반복하지 말고 최소 테스트만")로 E0·E1.5 200판을 멈췄다. Claude가 물음 → 사용자 "측정 없이 병합", 앞으로도 "기본은 최소 테스트" (인박스 작성 규칙에 적음). 측정 도구 `tests/tools/run_merge_extension_balance.ps1`와 계측값 (`merge_extension_turn_count`·`merge_extension_seconds_sum/max`·`merge_extension_capped_turn_count`)은 들어갔다 — 풀테스트를 요청하면 돌린다
- 구현 (diff 대조):
  - `TurnManager._physics_process()` 상한 분기: `_should_extend_jelly_merges()` (JELLY이고 `jelly_merge_extension_max` > 0)이면 `max_settle_time + jelly_merge_extension_max` 전까지 매 프레임 `sweep_resting_contacts()` 뒤 `active_jelly_merge_count()`·`touching_jelly_merge_pair_count()`를 보고, 둘 다 0이면 `_finish_capped_settle()`. 연장 상한에서는 예전처럼 `set_accepting_new_jelly_merges(false)` → 진행 중 합체 완성 뒤 턴 끝. 0이거나 JELLY 밖이면 예전 경로 그대로
  - `CollisionResolver.touching_jelly_merge_pair_count()` = `_scan_geometric_contacts(false, false)`가 MERGE·MAX_CLEAR 쌍 수를 돌려준다. 접촉 기준은 합체를 실제로 넣는 proximity 판정과 같다 (`GEOMETRIC_CONTACT_TOLERANCE` 2, `_is_valid_reaction_orb()` — 굳은 젤리 제외, 유령·입구 대기 제외) → 세었는데 합쳐지지 않아 연장을 끝까지 쓰는 경우는 코드상 보이지 않는다 (Claude)
  - 진행 표시: `_classic_busy_progress()`가 0~1로 잘라 연장 중 1 (테스트에 2.25초 표본)
- 테스트 364/4/5 (새: 상한 뒤 닿은 쌍이 같은 턴 콤보 2로 합쳐지고 `reaction_applied`가 `turn_finished`보다 먼저, 닿은 쌍이 없으면 바로 끝, 연장 상한에서 새 합체를 막고 진행 중 합체 완성 뒤 끝·남은 쌍은 다음 턴, 0 주입 = 예전 상한 동작). 해시 출력 모두 그대로 (Codex). 전체 캡처 두 비율 — 정지 장면 변경 없음 (Codex)
- 위험 (Claude, 측정 없음): 연장은 닿은 쌍이 있을 때만 쓴다 (#127 기준 약 3%의 턴). 연쇄가 이어지면 턴이 3.0초까지 늘 수 있다 — 손으로 해 보며 본다 (`manual_qa_pending.md`)

### 12-ONE.41 시한 젤리 숫자 5~10·실패하면 회색 돌 (1안·2안) (#150)
사용자 (2026-11-14, #149 병합 뒤): "회색 되면 일정 턴 지나면 그냥 사라지네?" → "하나도 재미없는 구조야. 벌칙도 아니고. 새로 들어올 때 숫자 몇으로 들어와?" (Claude: 4) → 사용자 안:
1. **"시한 젤리 들어올 때 숫자 5 ~ 10 사이"**
2. **"시한 도달하면 맵 전체에 골고루 회색 공이 끼어들어오게 하는 것 1안"**
3. **"시한 도달하면 그대로 굳은 회색 공으로 전환 (해제 없음, 폭발에 인접할 때만 역으로 깨져서 해당 레벨 -> L1 이 되면 소멸) - 2안"**
- Claude 질문에 대한 답 (2026-11-14): 숫자는 **매번 5~10 무작위**, 1안·2안은 **둘 다 만들어 비교** (기본 2안), 1안은 **시한 젤리 사라짐 + 회색 L1 5개**, 깨지는 범위는 **폭발이 미는 범위 안**

**지금** (main `d2d1a18`): 시한 젤리는 숫자 4 고정 (`jelly_timed_turns`). 0이 되면 그 자리에서 굳은 젤리 (회색, 숫자 = 남은 턴) → 18턴 뒤 점수 없이 사라짐 (#147, §12-ONE.38). 폭발: 대폭발 (`ReactionRules.Type.BLAST`, 다른 색 L8 이상) → `Board3D.apply_blast()` (미는 범위 `blast_push_radius_by_level` × 판 — L8 이상 1.0 = 판 전체), 터치 소폭발 (`TAP_BLAST`, L8 이상) → `apply_blast_with_radius_factor()` (`jelly_tap_push_radius_factor` 0.5 × 판), 잭팟 (`MAX_CLEAR`) → `apply_shockwave()`

**바꿀 것** (JELLY):
1. **시작 숫자 5~10 무작위**: 시한 젤리마다 처음 숫자를 **5~10 정수 중 고르게** 뽑는다 (새 필드 `jelly_timed_turns_min` 5·`jelly_timed_turns_max` 10). 묶음에 시한 표시가 붙을 때 뽑아 NEXT·THEN에도 그 숫자를 보여 준다
   - 난수는 **따로 둔 난수열** (`Spawner` 안, 판 시드에서 만든 별도 `RandomNumberGenerator`)에서 뽑는다 — 젤리 색·자리·레벨 뽑기 순서는 지금과 같아야 한다 (같은 시드면 같은 젤리가 들어온다)
   - `jelly_timed_turns_min` ≤ 0이면 지금처럼 `jelly_timed_turns` 고정 (회귀용)
   - 시한 젤리 안내 한 줄은 **그 젤리의 숫자**로: `시한 젤리: <N>턴 안에 합치면 한 단계 더`
2. **실패 방식** 새 필드 `jelly_timed_fail_mode` (int): **0** = 지금 그대로 (#147 — `jelly_timed_stone_enabled`에 따라 18턴 굳은 젤리 또는 #145 L1), **1** = 1안, **2** = 2안. 기본 **2**
3. **회색 돌 공통 규칙** (1안의 회색 공·2안의 돌):
   - 어떤 반응에도 안 들어간다 (합체·대폭발·터치 청소·색 청소·터치 소폭발 대상 아님 — #147 그대로). 물리·입구 점유·게임 오버 판정은 보통 젤리
   - **시간으로 풀리거나 사라지지 않는다**. 판 위 숫자 없음
   - **폭발이 미는 범위 안에 있으면 한 단계 깨진다**: 대폭발 (`apply_blast()` 범위), 터치 소폭발의 미는 범위 (`jelly_tap_push_radius_factor` × 판 — **#150 병합 때 사용자 결정: 파랑 지진 (`apply_tap_quake()`)은 판 전체를 흔드니 판 전체**), 잭팟 (`MAX_CLEAR` `apply_shockwave()` 범위). 폭발 한 번에 한 단계 (한 폭발이 같은 돌을 두 번 세지 않음, 폭발이 여러 번이면 각각). 미는 힘은 지금처럼 받는다
   - 깨지면 레벨 −1 — 반지름·질량은 그 레벨 값, 몸통은 회색 그대로. **깨진 결과가 L1 이하면 사라진다** (L5 돌은 4번, L1 회색 공은 1번). 점수 없음. 사라지는 그림은 #147과 같은 터치 청소 그림, 작아지는 것은 지금 크기 바뀜 그림 — 새 연출 없음 (고리·파편 금지)
4. **2안 (`jelly_timed_fail_mode` 2)**: 숫자가 0이 되면 그 자리에서 **회색 돌** (레벨·크기 그대로, L5). 3번 규칙만 따른다
5. **1안 (`jelly_timed_fail_mode` 1)**: 숫자가 0이 되면 시한 젤리는 점수 없이 사라지고 (터치 청소 그림), **회색 L1 5개** (새 필드 `jelly_timed_scatter_count` 5)가 **판 전체에 골고루** 들어온다
   - 자리: 판 안쪽 고른 격자 후보 (예: 5 × 5) 중에서 이미 있는 젤리·먼저 고른 자리와 **가장 먼 자리부터** 차례로 고른다 — 새 난수 없음
   - 유령으로 시작 (지금 생성과 같음) — 겹침이 풀리면 보통 회색 공. 3번 규칙을 따른다
6. **안내 한 줄** (첫 실패 때 한 번, #147 안내 대신): 2안 `굳은 젤리: 폭발로만 깰 수 있음`, 1안 `회색 공: 폭발로만 깰 수 있음`. 지금 안내 줄과 같은 방식
7. **캡처** (가벼운 모드 — 540×960만, 그 장면만): `199` (시한 젤리 처음 숫자 — 5~10 중 하나), `205` (2안 0 직후 회색 돌, 숫자 없음), **새** `211` (2안 — 대폭발·소폭발 뒤 한 단계 깨진 돌 L4), **새** `212` (1안 — 0 직후 판 곳곳의 회색 L1 5개), `209` (2안 첫 안내 한 줄)
8. **테스트** (가벼운 모드 — 바뀐 테스트 파일만, 전체 회귀·봇 측정·Debug 빌드 없음):
   - 숫자: 5~10 안, 같은 시드면 같은 숫자, **같은 시드의 젤리 색·자리·레벨 순서가 지금과 같음**, NEXT·THEN·안내 한 줄이 그 숫자
   - 2안: 0 → 회색 돌 (L5, 시간으로 안 사라짐 — 30턴 지나도 그대로), 범위 안 대폭발·소폭발·잭팟 → 한 단계, 범위 밖 → 그대로, 한 폭발에 한 단계만, L2 돌이 깨지면 사라짐, 반응 0
   - 1안: 0 → 시한 젤리 없어지고 회색 L1 5개가 서로·다른 젤리와 떨어진 자리에 유령으로, 폭발 범위 안이면 사라짐
   - 해시: `jelly_timed_fail_mode` 0 + `jelly_timed_turns_min` 0 주입 → 지금 기본 `463995c4…` 그대로. 새 기본 (2안 + 5~10) 해시 고정. 시한 젤리를 끈 G2·Z1·T3·C4E·CLASSIC 그대로
9. **빌드 없음**: `project.godot` 버전·Release 파일은 건드리지 않는다
- 평일 (풀테스트, 사용자가 요청하면): 1안·2안 × 다섯 봇 × 20판 판 길이·성공·굳음·돌 수·깨진 수 — 이번 Done-when 아님

- 그대로: 시한 젤리 차례 (20턴부터 12턴마다)·L5·성공 +1·숫자 줄어드는 때, `jelly_timed_turns` 4 (회귀용으로 남김), 지금 규칙·수치 전부, 사용자 저장 파일
- 위험 (Claude 추정, 측정 없음): 대폭발은 L8 이상이라 미는 범위가 판 전체 — 대폭발 한 번이면 모든 돌이 한 단계 깨진다. 소폭발은 판의 반. 폭발이 드문 판에서는 돌이 쌓여 판이 빨리 막힐 수 있다. 숫자 5~10은 지금 4보다 길어 성공이 늘고 실패는 줄 것이다
- 회신 맨 앞에 적을 것: 같은 시드의 젤리 순서가 바뀜, 0 주입 해시 바뀜, 돌이 반응에 들어감, 판 밖 이탈
- 병합: Claude 검수 뒤 병합. "맨 앞" 조건이 있으면 병합 전에 사용자에게 묻는다

**#150 결과 — 병합** ([PR #150](https://github.com/jeongmo-dot/gravity_orb/pull/150) `7b80999`, 2026-11-14 사용자 "그대로 병합" (Claude가 파랑 지진 차이를 알린 뒤). 회신 맨 앞 경고 0건. 브랜치 끝 `d5888e8`, 병합 커밋 트리 = `d5888e8` 트리. 테스트·캡처는 Codex, 검수는 Claude — Claude 재실행 없음. **주말 가벼운 모드** — 바뀐 테스트 파일 2개 (`test_timed_jelly.gd` 18/18·`test_config.gd` 16/16)와 540×960 캡처 5장만. 전체 회귀·봇 측정·540×1170·Debug 빌드 없음. 빌드 없음)
- 구현 (diff 대조):
  - 숫자: `Spawner._apply_timed_marker()`가 `_draw_timed_turns()` — `_timed_rng` (`init_rng()`에서 판 시드 ^ `TIMED_SEED_SALT` 0x71A1ED)로 5~10. 기존 `_rng`는 그대로 → 같은 시드의 젤리 색·자리·레벨 순서 그대로 (Codex 1~45턴 대조 0건). 미리보기 후보의 `timed_turns`가 그대로 판 젤리·안내 한 줄로 간다
  - 실패: `TurnManager._advance_timed_jellies()` — `jelly_timed_fail_mode` 1 `_spawn_timed_scatter()` (원본 터치 청소 그림, 5 × 5 격자 후보에서 기존 젤리·고른 자리와 여유가 가장 큰 곳부터, 유령), 2 `_harden_timed_jelly(orb, true)` (영구), 0 예전 그대로. 영구 돌은 남은 턴을 줄이지 않는다
  - 깨짐: `CollisionResolver._break_timed_stones_from_explosion()` — 대폭발 (`apply_blast()` 대상 중 `in_range`), 잭팟 (지연 합체 완성 `_complete_active_jelly_merge()`의 `apply_shockwave()` 대상), 터치 소폭발 (`apply_blast_with_radius_factor()` 대상 중 `in_range` + **지진 대상**). 한 폭발에 돌마다 한 번 (`stable_spawn_id`). `Orb.break_timed_stone()` — L2 이하면 터치 청소 그림으로 제거, 아니면 레벨 −1 질량
  - `Board3D.apply_shockwave()`: 거리 0인 젤리도 대상 목록에 넣음 (힘은 주지 않음 — 물리 그대로)
  - 안내: 2안 `굳은 젤리: 폭발로만 깰 수 있음`, 1안 `회색 공: 폭발로만 깰 수 있음`, 0 예전 문구. 시한 젤리 안내는 그 젤리의 숫자
- **명세와 다른 점 — 사용자 결정으로 유지**: 파랑 터치 소폭발의 지진 (`apply_tap_quake()`)은 판 전체를 흔들고 대상 목록에 범위 표시가 없어, 파랑 L8을 터치하면 **판 위 모든 돌이 한 단계** 깨진다 (명세는 터치 소폭발 모두 판의 절반). "폭발이 미는 범위" 규칙에도 맞고 파랑이 돌 깨기 역할을 얻는다 → Claude 추천 → 사용자 "그대로 병합". 위 3번 규칙에 반영
- 해시: mode 0 + min 0 주입 `463995c4…`, H8 `790bb962…`, K5-8 `3b814220…`, K5-4 (L1) `bc86d257…` 그대로, 새 기본 (2안 + 5~10) `83e4f6c8…` 고정 (Codex). 시한 젤리를 끈 G2·Z1·T3·C4E·CLASSIC은 가벼운 모드라 다시 돌리지 않음 — 기존 `_rng`를 건드리지 않는 구조라 위험 낮음 (Claude). 평일 풀테스트 때 확인
- 캡처 직접 확인 (Claude, 540×960): `199` 노랑 L5 '5', `205`·`209` 숫자 없는 회색 L5와 안내 한 줄 (잘림 없음), `211` 회색 L4, `212` 빈 판에서 회색 L1 5개가 네 모서리와 가운데
- 위험 (Claude, 측정 없음): 대폭발 (L8 이상 — 판 전체)·파랑 터치는 모든 돌을 깬다. 폭발이 드문 판에서는 돌이 쌓인다. 1안 회색 공은 빈 판에서 모서리로 가 입구 근처를 막을 수 있다
- 남은 것: 손으로 해 보기 (빌드를 요청하면), 평일 풀테스트 (1안·2안 봇 비교, 시한 젤리를 끈 해시, 540×1170 캡처)

### 12-ONE.42 시한 젤리가 굳을 때·돌이 깨질 때 효과음 (#151)
사용자 (2026-11-14, 빌드 요청을 멈추고): **"시한 젤리가 회색 젤리로 바뀔 때 효과음을 추가하고 싶어. 어떤게 좋을까"**
- Claude가 후보 세 가지를 합성해 들려줌 (A 낮은 쿵 · B 내려가는 두 음 실패음 · C 갈라지는 딱딱 소리 뒤 쿵) → 사용자 **"C 쩌적·쿵"**. 돌이 폭발에 깨질 때도 소리를 낼지 물음 → 사용자 **"깨질 때도"**

**지금** (main `f00ceae`):
- 효과음은 모두 `SfxBank`가 코드로 합성한다 (`assets/sfx/` 없음): 합체 팝·대폭발·호령 차임·스와이프·입력 대기 틱. `FeedbackDirector`가 `reaction_ready` (합체·폭발)·`turn_started`·`state_changed`에 묶어 재생
- 시한 젤리가 굳을 때 (`TurnManager._advance_timed_jellies()` → `_harden_timed_jelly()`·`_spawn_timed_scatter()`) 소리가 없다. 첫 안내 한 줄도 차임 없음. `timed_stone_created` 신호는 판에서 첫 번만 나온다 (안내용)
- 돌이 깨질 때: 반응 사전에 `timed_stone_break_count`가 있다 (BLAST·TAP_BLAST·MAX_CLEAR). 소리는 그 폭발 소리뿐 (TAP_BLAST의 GROW 효과는 폭발 소리도 없다)

**바꿀 것** (JELLY):
1. **새 소리 `stone`** (`SfxBank`, 다른 소리와 같은 방식 — `res://assets/sfx/stone.wav`·`.ogg`가 있으면 그것, 없으면 합성). 합성 (Claude 미리 듣기 C와 같게):
   - 0.34초, 44.1 kHz 16비트 모노. 노이즈는 지금 결정적 노이즈 (`_high_pass_noise()`, 다른 소리와 겹치지 않는 오프셋)
   - **갈라짐 4번**: 시작 0.000·0.021·0.039·0.064초, 세기 1.00·0.70·0.85·0.55. 한 번은 고역 노이즈 × e^(−t/0.0016) 10ms (× 0.9 × 세기) + 사인 핑 2900·2300·3300·2600 Hz × e^(−t/0.006) 30ms (× 0.22 × 세기)
   - **쿵**: 0.072초에 시작, 0.26초. 주파수 125 → 62 Hz 지수 하강 (0.12초 동안, 그 뒤 62 Hz), 위상 누적, 배음 1·0.45·0.22 (1·2·3배), 어택 1.5ms 직선 × e^(−t/0.07), × 0.75
   - 모두 더한 뒤 최대 진폭이 **0.80**이 되게 맞춘다
2. **굳을 때**: 시한 젤리가 실패해 회색이 되는 순간 `stone`을 **음 높이 1.0, `sfx_volume_db` + 2 dB**로 한 번
   - 2안 (`_harden_timed_jelly(orb, true)`)·1안 (`_spawn_timed_scatter()`)·실패 방식 0의 18턴 돌 (`_harden_timed_jelly()`) 모두. #145 L1 터짐 (`_spawn_timed_burst()`, 방식 0 + 굳기 꺼짐)은 소리 없음
   - 한 번의 `_advance_timed_jellies()`에서 여럿이 굳어도 **한 번만**
   - 판마다 첫 번만 나오는 `timed_stone_created`와 따로, **실패할 때마다** 나오는 신호를 `TurnManager`에 새로 두고 (`FeedbackDirector.bind()`에서 TurnManager일 때 연결) 그 신호로 재생한다
   - 18턴 돌이 시간이 다 돼 사라질 때 (`_remove_timed_stone()`, 방식 0)는 소리 없음
3. **깨질 때**: 반응의 `timed_stone_break_count` > 0이면 `stone`을 **음 높이 `pow(2, 4/12)` (1.26, 4반음 위), `sfx_volume_db` − 3 dB**로 **반응당 한 번** (돌 여럿이 깨져도 한 번). 폭발 소리와 같은 때에 함께 낸다. 폭발 소리를 내지 않는 TAP_BLAST GROW에서도 깨진 돌이 있으면 낸다. 돌이 사라지는 마지막 단계도 같은 소리
4. 효과음 끄기 (`sfx_enabled` false·SFX 버스 음소거)를 지금 소리와 똑같이 따른다. `play_called` 종류 이름은 `stone` (굳을 때)·`stone_break` (깨질 때)
5. **검수용 파일**: 합성한 `stone`을 `artifacts/sfx/stone.wav`로 저장해 커밋 (게임은 이 파일을 읽지 않는다 — `res://assets/sfx/`가 아님). 회신에 길이·최대 진폭
6. **테스트** (가벼운 모드 — 바뀐 테스트 파일과 해시 테스트만):
   - `stone` 스트림: 길이 0.34초 (±0.005), 최대 진폭 0.80 (±0.01), 두 번 만들면 같은 바이트
   - 2안·1안·방식 0 (18턴 돌)에서 시한 숫자가 0이 되는 턴 끝에 `stone` 한 번 (음 높이 1.0), 두 시한 젤리가 같은 턴에 굳어도 한 번, #145 L1 터짐·18턴 돌이 사라질 때는 없음
   - 깨진 돌이 있는 BLAST·TAP_BLAST (GROW 포함)·MAX_CLEAR 반응마다 `stone_break` 한 번 (음 높이 1.26), 깨진 돌 0이면 없음
   - `sfx_enabled` false면 둘 다 재생 0
   - 해시: 소리만 바뀌므로 지금 기본 해시 그대로
7. 캡처 없음 (소리만). **빌드 없음** — 빌드는 #152

- 그대로: 다른 소리 전부 (합성·크기·음 높이·재생 시점), 진동 (새 진동 없음), 안내 한 줄 (차임 없음 그대로), 그림·연출, 규칙·수치·해시, 사용자 저장 파일
- 위험 (Claude 추정): 깨질 때 소리는 큰 폭발 소리 (+4 dB)와 겹쳐 묻힐 수 있다 — 갈라짐 핑이 2.9~4.2 kHz (1.26배)라 폭발의 낮은 소리 위로는 들릴 것으로 본다. 빌드에서 손으로 듣고 판단한다 (`manual_qa_pending.md`)
- 회신 맨 앞에 적을 것: 해시 바뀜, 다른 소리의 합성·크기·시점이 바뀜, 굳을 때 한 턴에 소리가 두 번 이상, 효과음 끄기를 따르지 않음
- 병합: Claude 검수 뒤. "맨 앞" 조건이 있으면 병합 전에 사용자에게 묻는다

**#151 결과 — 병합** ([PR #151](https://github.com/jeongmo-dot/gravity_orb/pull/151) `0faf2b0`, 2026-11-14 사용자 "확인". 브랜치 끝 `3e1446a`, 병합 커밋 트리 = `3e1446a` 트리. 테스트는 Codex, 검수는 Claude — Claude 재실행 없음. 가벼운 모드 (주말) — 전체 회귀·캡처·Debug 빌드 없음. 빌드 없음 — #152)
- 구현 (diff 대조):
  - `SfxBank._synthesize_stone()`: 갈라짐 4번 (시작·세기·핑 주파수 상수 `STONE_CRACK_*`, 노이즈 `_high_pass_noise(index + 23011 + crack_index × 7919)`) + 0.072초 쿵 (125 → 62 Hz, 배음 1·0.45·0.22, × 0.75) → 최대 0.80로 맞춤. `res://assets/sfx/stone.*`가 있으면 그것. `play_stone()` (1.0, `sfx_volume_db` + 2)·`play_stone_break()` (`STONE_BREAK_PITCH` 1.259921, `sfx_volume_db` − 3), 둘 다 `sfx_enabled`를 본다
  - `TurnManager`: 새 신호 `timed_stone_hardened` — `_harden_timed_jelly()`·`_spawn_timed_scatter()`가 bool을 돌려주고 `_advance_timed_jellies()`가 모아 **한 번** emit. `_spawn_timed_burst()`·`_remove_timed_stone()`은 신호 없음. `timed_stone_created` (첫 안내용)는 그대로
  - `FeedbackDirector`: `bind()`에서 TurnManager일 때 연결 → `play_stone()`. `_play_reaction_sfx()`: GROW가 아니면 지금처럼 폭발 소리, 그 뒤 `timed_stone_break_count` > 0이면 `play_stone_break()` 한 번 (GROW에서도)
- 검수용 `artifacts/sfx/stone.wav`: 44.1 kHz 16비트 모노 0.340초, 30,034바이트, 최대 진폭 0.800012 (Codex)
- 테스트 `test_feedback.gd` 13/13·`test_timed_jelly.gd` 19/19 (새: 합성 길이·최대·결정성, 굳기 신호 → `stone` 한 번 1.0·+2 dB, BLAST·TAP_BLAST·MAX_CLEAR → `blast` 뒤 `stone_break` 한 번 1.26·−3 dB, GROW → `stone_break`만, 깨진 돌 0 → 없음, `sfx_enabled` false → 0, 2안 둘이 같은 턴 → 신호 한 번, 1안·방식 0 → 한 번, 18턴 돌 만료·#145 L1 터짐 → 없음). 해시 기본 `83e4f6c8…`·방식 0 `463995c4…`·K5-4 `bc86d257…`·H8·K5-8 그대로 (Codex). 맨 앞 경고 0건
- 남은 것: 폭발 소리와 겹친 깨짐 소리가 들리는지, 굳을 때 소리가 어울리는지는 #152 빌드에서 손으로 (`manual_qa_pending.md`)

### 12-ONE.43 합체 소리 — 합쳐진 크기마다 다른 음 (#153)
사용자 (2026-11-14, #152 빌드 전): **"합칠 때 나오는 사운드는 합치는 크기에 따라서 소리가 달라지게 해줘"**
- Claude: 지금도 결과 레벨에 따라 음 높이가 바뀌지만 (L2 1.35배 → L10 0.75배) 소리가 0.03~0.06초 "똑"이라 차이가 거의 안 들린다. 연쇄 반음 상승도 섞인다. 후보 셋을 합성해 들려줌 (A 같은 "똑"에 음 높이 폭·크기만 넓게 · B "뽁" + 클수록 낮고 긴 젤리 몸통 · C "똑" + 클수록 계단처럼 올라가는 실로폰 음) → 사용자 **"C 커질수록 높은 음"**
- C에서는 지금의 ±3% 음 높이 흔들림이 정해진 음을 최대 반음 절반 어긋나게 한다 → 흔들림 on·off를 들려줌 → 사용자 **"끄기"**. 연쇄 반음 상승은 그대로

**지금** (main `447a187`):
- MERGE 반응마다 `FeedbackDirector._play_reaction_sfx()` → `SfxBank.play_merge(result_level, chain, stable_spawn_id)` → `_pop_stream` 한 번 (`_synthesize_pop()`: `_pop_sample(t, 1.0, i)` × 0.82, 0.045초), 크기 `sfx_volume_db`
- 음 높이 `merge_pitch()` = `lerp(1.35, 0.75, (L − 2) / (orb_max_level − 2))` × `2^(min(chain − 1, sfx_chain_semitones_max) / 12)` × (1 + `pitch_jitter(stable_spawn_id)`, ±`sfx_pitch_jitter` 0.03). `pitch_scale`라 길이도 0.033~0.060초로 바뀐다
- (§12-F 글은 "L2 1.35 … L7 0.75" — #128에서 꼭대기가 L10이 된 뒤로는 L10 0.75)

**바꿀 것** (합체 소리만):
1. **레벨별 합체 소리 9개** (결과 L2~L10) — `SfxBank._ready()`에서 한 번 만든다. 레벨 L마다 `res://assets/sfx/merge_<L>.wav`·`.ogg` (예: `merge_7.wav`)가 있으면 그것, 없으면 합성. 합성 (Claude 미리 듣기 C와 같게):
   - 0.30초, 44.1 kHz 16비트 모노
   - 표본 i (t = i / 44100) = `clamp(pop(t) × 0.70 + note_L(t) × 0.55, −1, 1)`
   - pop(t) = 지금 합체 "똑" 그대로: `_pop_sample(t, 1.0, i) × 0.82` (0.045초 뒤 0)
   - note_L(t) = `(sin(2π f t) + 0.25 × sin(2π × 3.9 f × t) × e^(−t/0.02)) × min(t / 0.002, 1) × e^(−t/0.09)`
   - f (C장조 5음계, 클수록 높게): L2 523.25 (도) · L3 587.33 (레) · L4 659.26 (미) · L5 783.99 (솔) · L6 880.00 (라) · L7 1046.50 (높은 도) · L8 1174.66 · L9 1318.51 · L10 1567.98 Hz
   - Claude 계산 (미리 듣기 스크립트): 첫 3ms 클릭에서 레벨마다 16~27표본이 ±1에 잘린다 (지금 "똑"도 40표본). 4ms 뒤 최대 진폭 0.79~0.97
2. **고르기·재생**: `play_merge()`는 Lc = clamp(result_level, 2, 10)의 소리를 낸다
   - 음 높이 = `2^(min(chain − 1, sfx_chain_semitones_max) / 12)` × (1 + `pitch_jitter(stable_spawn_id)`) — **레벨 계수 (1.35 → 0.75)는 뺀다** (레벨은 음으로 구분한다). 연쇄 상승은 그대로
   - 크기 = `sfx_volume_db` + **3 × (Lc − 2) / 8 dB** (L2 +0 · L6 +1.5 · L10 +3)
   - 반응당 한 번·재생 시점·`sfx_enabled`·`play_called` 이름 `merge`는 그대로
3. **흔들림 끄기**: `sfx_pitch_jitter` 0.03 → **0.0** — `config/default_config.tres` 값은 Claude가 이 명세 커밋에서 바꿨다 (§4 #153 행). Codex: `GameConfig.gd` 선언 기본값도 0.0, `tests/test_config.gd` 기본값 기대 0.03 → 0.0 (이 명세 커밋 뒤 main에서 이 한 줄이 틀린다). `pitch_jitter()` 코드는 남긴다
4. **정리**: 합체가 `_pop_stream`을 더 쓰지 않는다. 다른 곳에서 쓰지 않으면 `_pop_stream`·`POP_ASSET_PATHS`·`pop_stream()`을 지운다 (테스트는 새 소리로). `_pop_sample()`은 대폭발과 새 합체 소리가 쓰므로 그대로
5. **검수용 파일** `artifacts/sfx/merge_levels.wav`: 0.25초 무음 뒤 L2 → L10 아홉 소리를 0.5초 간격으로, 각 소리에 레벨 크기 (3 × (L − 2) / 8 dB)를 진폭으로 곱해 섞고 ±1로 자름, 끝에 0.5초 무음. 게임은 읽지 않는다 (`res://assets/sfx/`가 아님). 회신에 길이·최대 진폭·SHA-256
6. **테스트** (가벼운 모드 — 바뀐 테스트 파일과 해시 테스트만):
   - 9개 소리: 길이 0.30초 (±0.005), 두 번 만들면 같은 바이트
   - 각 소리 0.05~0.20초 구간에서 그 레벨 f의 세기가 이웃 레벨 f (L − 1·L + 1)의 세기보다 크다 (Goertzel 등)
   - `play_merge(L, 1, id)` (흔들림 0): 그 레벨 소리, 음 높이 1.0, 크기 `sfx_volume_db` + 3 × (L − 2) / 8 — L2 +0·L10 +3. L1 → L2 소리, L11 → L10 소리
   - 연쇄: chain 2 → `2^(1/12)`, chain 13·30 → 2.0 (상한 그대로)
   - 흔들림: 테스트에서 `sfx_pitch_jitter`를 0.03으로 두면 같은 `stable_spawn_id`는 같은 음 높이 (지금 테스트를 옮김)
   - `sfx_enabled` false면 재생 0
   - `test_config` 기본 `sfx_pitch_jitter` 0.0
   - 해시: 소리만 바뀌므로 지금 기본 해시 그대로 (기본 `83e4f6c8…`·방식 0 `463995c4…`·K5-4 `bc86d257…`·H8·K5-8)
   - 관측만: `SfxBank._ready()` 합성 시간 (headless 한 번, ms) — 소리 9개가 늘어 시작이 느려지는지
7. 캡처 없음 (소리만). **빌드 없음** — 빌드는 #152 (#153 병합 뒤)

- 그대로: 연쇄 반음 상승·상한 `sfx_chain_semitones_max` 12, 다른 소리 전부 (대폭발 안의 "뽁" 7개·잭팟·호령·스와이프·입력 대기 틱·돌), 합체 그림·연출, 진동, 규칙·수치 (`sfx_pitch_jitter` 외), 해시, 사용자 저장 파일
- 위험 (Claude 추정): 소리가 0.03~0.06초 → 0.30초로 길어져 합체가 잦을 때 겹쳐 시끄러울 수 있다. 보이스 12개 라운드로빈은 그대로라 긴 합체 소리가 많으면 대폭발·돌 소리 보이스를 일찍 끊을 수 있다. 연쇄 상승이 반음 단위라 연쇄 중 겹친 음이 5음계를 벗어나 어긋나게 들릴 수 있다. 빌드에서 손으로 듣고 판단한다 (`manual_qa_pending.md`)
- 회신 맨 앞에 적을 것: 해시 바뀜, 다른 소리의 합성·크기·시점이 바뀜, 합체 소리 횟수·시점이 바뀜, 효과음 끄기를 따르지 않음
- 병합: Claude 검수 뒤. "맨 앞" 조건이 있으면 병합 전에 사용자에게 묻는다

**#153 결과 — 병합** ([PR #152](https://github.com/jeongmo-dot/gravity_orb/pull/152) `816cd25` — GitHub PR 번호 152, 인박스 #152 빌드와 다름. 2026-11-14 사용자 "확인". 브랜치 끝 `20bde7c`, 병합 커밋 트리 = `20bde7c` 트리. 테스트는 Codex, 검수는 Claude — Claude 재실행 없음. 가벼운 모드 (주말) — 전체 회귀·캡처·Debug 빌드 없음. 빌드 없음 — 인박스 #152)
- 구현 (diff 대조):
  - `SfxBank`: `MERGE_FREQUENCIES` 9개 (명세 값), `_synthesize_merge(L)` = `clamp(_pop_sample(t, 1.0, i) × 0.82 × 0.70 + note × 0.55, −1, 1)` 0.30초 (note 식 명세 그대로). `_ready()`에서 L2~L10 (`res://assets/sfx/merge_<L>.wav`·`.ogg` 먼저)
  - `play_merge()` → `merge_stream(clamp(L, 2, 10))`·`merge_volume_db()` (`sfx_volume_db` + 3 × (L − 2) / 8)·`merge_pitch()` (연쇄 × (1 + 흔들림) — 첫 인자는 쓰지 않고 시그니처만 유지). 반응당 한 번·호출 자리 그대로
  - `_pop_stream`·`POP_ASSET_PATHS`·`pop_stream()`·`_synthesize_pop()` 삭제, `_pop_sample()` 그대로 (대폭발·새 합체). `GameConfig.gd` 선언 기본 `sfx_pitch_jitter` 0.0, `test_config` 기대 0.0
- 검수용 `artifacts/sfx/merge_levels.wav`: 5.050초, 445,454바이트, 최대 진폭 1.000000 (첫 클릭이 ±1에 잘림 — 명세 1번 계산과 같다), SHA-256 `EBDE289C…` (Codex)
- `_ready()` 합성 시간 (9개): headless 55.9·61.5 ms (Codex)
- 테스트 `test_feedback.gd` 14/14·`test_config.gd` 16/16·`test_timed_jelly.gd` 19/19 (새: 9개 길이·결정성, Goertzel 0.05~0.20초 목표 음 > 이웃 레벨 음, 레벨별 스트림·음 높이 1.0·+0~+3 dB, L1 → L2·L11 → L10, 연쇄 2 → 2^(1/12)·13·30 → 2.0, 흔들림 0.03이면 같은 id 같은 음, 끄면 재생 0, 기본 지터 0.0). 해시 기본 `83e4f6c8…`·방식 0 `463995c4…`·K5-4 `bc86d257…`·H8 `790bb962…`·K5-8 `3b814220…` 그대로 (Codex). 맨 앞 경고 0건
- 남은 것: 크기 차이가 들리는지, 합체가 몰릴 때 시끄러운지, 연쇄 중 음이 어긋나게 들리는지, 12보이스에서 폭발·돌 소리가 끊기는지는 인박스 #152 빌드에서 손으로 (`manual_qa_pending.md`)

### 12-ONE.44 시한 젤리 숫자 — 100턴 전 10~15, 뒤 5~10 (#154)
사용자 (2026-11-14, 0.16.11 빌드 뒤): **"시한젤리는 5는 좀 난이도가 높은 것 같아 처음 100 턴 미만 구간에서는 10~15 로 하고, 그 이상이 되면 5~10으로 하자"**

**지금** (main `f700710`):
- `Spawner._apply_timed_marker(batch, turn_index)` — 시한 차례 (`_is_timed_turn()`: 20턴부터 12턴마다)면 묶음 첫 젤리에 `timed_turns = _draw_timed_turns()`
- `_draw_timed_turns()`: `jelly_timed_turns_min` ≤ 0이면 `jelly_timed_turns` (4) 고정, 아니면 `_timed_rng.randi_range(5, 10)` (#150)
- `turn_index`는 그 묶음이 판에 들어오는 턴 (위 턴 수와 같은 값). 묶음이 미리보기에 뽑힐 때 숫자도 정해진다

**바꿀 것** (JELLY 시한 젤리 처음 숫자만):
1. 새 필드 `jelly_timed_early_turn_limit` (int) **100**, `jelly_timed_early_turns_min` (int) **10**, `jelly_timed_early_turns_max` (int) **15** (§4 #154 행)
2. `_draw_timed_turns(turn_index)` — 그 시한 젤리가 **판에 들어오는 턴**으로 고른다:
   - `jelly_timed_turns_min` ≤ 0 → 지금처럼 `jelly_timed_turns` 고정 (맨 먼저 — 숫자 고정 해시 그대로)
   - `turn_index` < `jelly_timed_early_turn_limit`이고 `jelly_timed_early_turns_min` > 0 → `_timed_rng.randi_range(early_min, max(early_max, early_min))`
   - 그 밖 → 지금처럼 `randi_range(min, max(max, min))` (5~10)
   - 기본 차례로는 20·32·44·56·68·80·92턴 (7개)이 10~15, 104턴부터 5~10
   - 시한 젤리 하나에 `_timed_rng` 한 번 — 뽑는 횟수는 지금과 같다. `_rng` (색·자리·레벨)는 건드리지 않는다
   - `jelly_timed_early_turn_limit` ≤ 0 → 지금과 똑같다 (회귀용)
3. NEXT·THEN·판 위 숫자·안내 한 줄 (`시한 젤리: <N>턴 안에 합치면 한 단계 더`)은 지금처럼 그 젤리의 숫자. 두 자리는 지금도 10이 나오므로 새 그림 없음
4. **테스트** (가벼운 모드 — `test_timed_jelly.gd`·`test_config.gd`만, 전체 회귀·봇 측정·Debug 빌드 없음):
   - 기본값 100 / 10 / 15
   - 여러 시드에서 20~92턴 시한 젤리 숫자는 10~15 안, 104턴 뒤는 5~10 안
   - 경계: limit 32를 넣으면 20턴 → 10~15, 32턴 → 5~10 (미만 기준)
   - 같은 시드 → 같은 숫자. 같은 시드의 젤리 색·자리·레벨 순서가 지금과 같음 (#150처럼 1~45턴 대조)
   - 해시: `jelly_timed_early_turn_limit` 0 주입 → 지금 기본 `83e4f6c8…` 그대로. 숫자 고정 해시 (`jelly_timed_turns_min` 0) — 방식 0 `463995c4…`·K5-4 `bc86d257…`·H8 `790bb962…`·K5-8 `3b814220…` 그대로. 새 기본 (100 / 10 / 15) 해시 고정, 회신에 값
5. **캡처** (가벼운 모드 — 540×960 한 장): `199` (시한 젤리 처음 숫자 — 이제 10~15 중 하나). 두 자리 숫자가 판 위·NEXT에서 또렷한지 (#148)
6. **빌드 없음**: `project.godot` 버전·Release 파일은 건드리지 않는다

- 그대로: 시한 젤리 차례 (20턴부터 12턴마다)·L5·성공 +1·실패 2안 (영구 회색 돌)·돌 깨짐, `jelly_timed_turns_min` 5·`jelly_timed_turns_max` 10 (100턴부터 그대로 쓴다), 다른 규칙·수치, 사용자 저장 파일
- 위험 (Claude 추정, 측정 없음): 100턴 전 숫자가 평균 7.5 → 12.5로 길어져 성공이 늘고 돌이 덜 생긴다. 104턴에 숫자가 갑자기 짧아져 난도가 계단처럼 오른다 (따로 알리는 안내 없음). 봇 측정은 평일에 사용자가 원하면
- 회신 맨 앞에 적을 것: 같은 시드의 젤리 순서가 바뀜, 숫자 고정 해시 4개나 limit 0 해시가 바뀜, 범위 밖 숫자
- 병합: Claude 검수 뒤. "맨 앞" 조건이 있으면 병합 전에 사용자에게 묻는다

**#154 결과 — 병합** ([PR #154](https://github.com/jeongmo-dot/gravity_orb/pull/154) 병합 커밋 `aab61d8`. **Claude 검수 전에 병합됨** — 2026-11-15 09:56 KST `jeongmo-dot` 계정의 merge commit (squash 아님), 브랜치 `codex/timed-early-range` 끝 `3b0ba46`, 병합 커밋 트리 = `3b0ba46` 트리. 회신의 "Claude 코드·이미지 검수 pass"·"사용자 승인 조건에 따라 PR 병합 진행"은 이 인박스 담당 Claude의 검수가 아니다. 커밋 6개 중 5개 작성자 `ProjectManager <projectmanager@localhost>`. 병합 뒤 Claude 검수: 2026-11-15 사용자 "확인" — 아래, 차단 지적 0건. 테스트는 Codex, Claude 재실행 없음. 가벼운 모드 (주말) — 전체 회귀·봇 측정·Debug 빌드 없음. 빌드 없음. 인박스 상태 요청 회신은 [PR #155](https://github.com/jeongmo-dot/gravity_orb/pull/155) `5e03f76`)
- 구현 (diff 대조):
  - `GameConfig.gd` 선언·`default_config.tres` `jelly_timed_early_turn_limit` 100·`jelly_timed_early_turns_min` 10·`jelly_timed_early_turns_max` 15
  - `Spawner._draw_timed_turns(turn_index)`: `jelly_timed_turns_min` ≤ 0 → `jelly_timed_turns` 고정 (맨 먼저, 뽑기 없음). limit > 0·턴 < limit·early min > 0 → `randi_range(early_min, max(early_max, early_min))`. 그 밖 5~10. `_timed_rng` 한 번, `_rng` 그대로 — 명세 그대로
  - 명세 앵커 밖 `Hud.gd` (후속 커밋 `3b0ba46`): 다른 안내 뒤로 밀려 나중에 뜨는 시한 안내가 그 젤리 숫자 대신 `jelly_timed_turns` (4)·`jelly_timed_bonus_levels`를 쓰던 버그 수정 — 놓일 때 신호의 turns·bonus를 보관해 쓰고 새 게임에서 지운다. 이 경로는 #143부터 있었고 #150 (5~10 무작위) 뒤 숫자가 틀렸다 (0.16.11 빌드에 있음). 명세 3번 (안내 숫자 = 그 젤리 숫자)에 맞는 수정이라 받아들인다
- 테스트 (Codex): `test_timed_jelly.gd` 23/23·`test_config.gd` 16/16 (Hud 수정 뒤). 새: 기본값·선언 기본값, 시드 3개 × limit 100·32로 1~140턴 — 같은 시드 같은 묶음, 색·자리·레벨 순서 = limit 0, 차례 20·32·…·140 그대로, 턴 < limit → 10~15·그 밖 5~10, 늦은 구간 숫자 = limit 0 숫자 (뽑기 한 번). 고정 우선 (상태 그대로), early min 0·−1 → 5~10, max < min → min, limit −1 → 5~10. 밀린 안내 14턴·2단계·한 번·초기화
- 해시 (Codex 관측, 테스트 상수): 새 기본 `8c6eb2f7…`. limit 0 `83e4f6c8…`·방식 0 `463995c4…`·K5-4 `bc86d257…`·H8 `790bb962…`·K5-8 `3b814220…` 그대로 — 기존 상수는 diff에서 바뀌지 않았다 (Claude 확인). 맨 앞 경고 0건
- 캡처 (Claude가 봄, 저장소 밖 `C:\Workspace\repos\tools\ProjectManager\.runtime\`): `199` 540×960 — 판 위 10·NEXT 15, 두 자리 잘림 없이 또렷, SHA-256 `6cd8b722…` = 회신 값. 후속 `qa154-followup` — THEN 14, 20턴 판 진입 14와 안내 `시한 젤리: 14턴 안에 합치면 한 단계 더`
- 남은 것: 100턴 전 숫자가 덜 급해 해볼 만해졌는지, 104턴에 5~10으로 짧아지는 게 갑작스럽지 않은지는 빌드에서 손으로 (`manual_qa_pending.md`)

### 12-ONE.45 같은 색 합체 레벨 차 2 다시 시도 — 시한 젤리는 1 (#155)
사용자 (2026-11-15, #154 확인 뒤):
1. **"지금은 1 레벨 차이만 병합하잖아. 2레벨 차이 병합 시도해보자"**
2. Claude가 예전 측정 (#137 S4-G2)과 시한 젤리 짝이 넓어지는 위험을 알림 → **"시한 젤리는 그대로 1레벨 차이만 병합"**

**지금** (main `2b762fe`):
- 같은 색은 레벨 차 ≤ `jelly_merge_level_gap` (**1**)이면 흡수·합체. #135 (2026-11-07, 사용자 "1레벨 차이만 합치게")부터 1, #128 C8~#134는 2. H 규칙 `jelly_merge_wide_gap_min_level` 0 (끔, #137)
- 판정 경로 (모두 색·레벨만 넘긴다 — 시한 여부를 모른다):
  - `ReactionRules.can_react(color_a, level_a, color_b, level_b, cfg)`·`classify(…, mass_a, mass_b)` → `_classify_jelly()`
  - `CollisionResolver._pair_can_react(a, b)` — 돌이면 false, 아니면 `can_react()`. `flush()`는 이것을 먼저 보고 `classify()`
  - `CollisionResolver` 근접 훑기 (약 1250행) — 배열 `colors`·`levels`로 `can_react()` → `classify()`
  - `CollisionResolver._has_pending_jelly_reactions()` — 후보 레벨 범위 ±`jelly_merge_level_gap` (H면 +1), 최종은 `_pair_can_react()`
  - 측정·캡처의 예측: `tests/spike/run_jolt_3d_measurement.gd` (약 1940·1985행)·`tests/spike/capture_screens.gd` (약 531행) `classify()`
- 시한 젤리: `Orb3D`·`Orb` `is_timed` (숫자가 남은 동안 true), 0이 되면 회색 돌 (`is_timed_stone`, 어떤 반응도 없음). 성공하면 결과는 보통 젤리 (+1단계)
- 예전 측정 (#137 §12-ONE.28, 2026-11-07 — 4색 고정·L1 청소 조건·시한 젤리·회색 돌 전): `spawn_count_max` 4에서 레벨 차 2 (S4-G2)는 자동 D-save 241턴 (S4-G1 125), 자동 D-all 20판 중 16판·L-합체 D-all 20판 모두 600턴에 안 끝남, 대폭발 145번 (S4-G1 11), 총점 약 9배

**바꿀 것** (JELLY만):
1. **보통 젤리 레벨 차 1 → 2**: `jelly_merge_level_gap` **2** (`GameConfig.gd` 선언 기본값·`default_config.tres` 둘 다 — §4 행). 같은 색은 같은 레벨·한 단계·**두 단계** 차이까지 합쳐진다 (L3이 L1을, L7이 L5를 먹는다). 세 단계 이상은 부딪히기만 한다
2. **시한 젤리는 1 그대로**: 새 필드 `jelly_timed_merge_level_gap` (int) **1** (§4 #155 행). 같은 색 쌍 중 **하나라도 숫자가 남은 시한 젤리** (`is_timed`이고 돌 아님)이면 레벨 차 ≤ 이 값일 때만 합쳐진다. H 규칙 넓히기는 시한 쌍에 쓰지 않는다. 음수 (−1)이면 `jelly_merge_level_gap`을 따른다 (회귀·대조용)
   - 예 (기본값): 시한 L5는 같은 색 L4·L5·L6과만 (지금과 같다). 같은 색 L3·L7과는 부딪히기만 한다. 보통 L5는 L3~L7과 합쳐진다
   - 성공으로 생긴 젤리는 보통 젤리라 그 뒤로는 레벨 차 2. 돌은 그대로 어떤 반응도 없다
   - 다른 색 쌍 (대폭발 L8 이상)은 그대로 — 시한 여부를 보지 않는다
3. **규칙 한 곳**: 같은 색 레벨 차 상한을 고르는 곳을 `ReactionRules` 하나에 둔다 — `can_react()`·`classify()`가 선택 인자 (예: `timed_pair: bool = false`)를 받고, false면 지금과 같은 답. 위 판정 경로 다섯 곳이 모두 시한 여부를 넘긴다:
   - `_pair_can_react()`·`flush()`의 `classify()`·근접 훑기 (배열에 시한 여부 추가)
   - `_has_pending_jelly_reactions()` 후보 범위는 두 상한 중 큰 값 (H면 +1)으로 덮고, 최종은 `_pair_can_react()`
   - 측정·캡처 예측도 같은 인자를 넘긴다 (봇이 시한 L5 + L3을 합쳐질 것으로 보지 않게). 측정은 하지 않는다
   - 레벨 차를 따로 적은 곳이 또 있으면 회신에 목록 (고친 곳, 그대로 둔 곳과 이유)
4. **해시**: 지금 테스트의 해시 상수 (`test_jelly_regression.gd` 14종, `test_timed_jelly.gd` 6종)는 하나도 바꾸지 않는다. 기본값을 물려받아 레벨 차가 바뀌는 묶음은 그 묶음에 `jelly_merge_level_gap` 1을 고정한다 (시한 상한 1과 같아 답이 그대로). 새 기본 (보통 2·시한 1) 전체 규칙 경로 해시 **GAP2**를 상수로 하나 더 고정하고 회신에 값
5. **테스트** (가벼운 모드 — 전체 회귀·봇 측정·Debug 빌드 없음):
   - 돌리는 파일: `test_config.gd`·`test_rules.gd`·`test_jelly_regression.gd`·`test_timed_jelly.gd`, 고친 경로를 다루는 파일, 기본 레벨 차 1에 기대던 테스트 (같은 색 두 단계 차이를 놓고 반응 없음을 기대하거나 기본값 물리 경로를 쓰는 곳 — 찾아서 1을 고정). 찾은 목록을 회신에
   - 기본값: `jelly_merge_level_gap` 2·`jelly_timed_merge_level_gap` 1 (선언·`.tres`)
   - 보통 젤리 판정 (`can_react()` = `classify()`): 같은 색 L3 + L1 → L3 (질량 4), L7 + L5 → L7 (질량 24), L5 + L3 → L5 (질량 10), L6 + L4 → L6 (질량 16), L10 + L8 → L10 (상한), L4 + L1·L8 + L5 → 반응 없음. 다른 색 L8 + L10 → 대폭발, L7 + L9 → 반응 없음
   - 시한 판정: 시한 L5 + 같은 색 L4·L6 → 합체·성공 보너스 +1 (그대로), 시한 L5 + 같은 색 L3·L7 → 반응 없음 (시한이 먹는 쪽·먹히는 쪽 둘 다). `jelly_timed_merge_level_gap` −1이면 시한 L5 + L3 → 합체·보너스 +1. 돌 + 같은 색 L4 → 반응 없음 (그대로)
   - 경로 일치: 같은 시한·보통 쌍에서 `_pair_can_react()`·`flush()`·근접 훑기가 같은 답
   - 대기 판정: 막 합쳐져 잠긴 같은 색 **보통** L5가 L3에 닿아 있으면 `has_pending_reactions()` true, **시한** L5 + L3이면 false, 시한 L5 + L4면 true
6. **캡처 없음**. **빌드 없음** — `project.godot` 버전·Release 파일은 건드리지 않는다 (사용자가 빌드를 요청하면 따로)

- 그대로: 다른 규칙·수치 전부 (`spawn_count_max` 4·대폭발 L8·소폭발·색 효과·L1 청소·시한 젤리 차례·L5·숫자 #154·성공 +1·회색 돌·점수·물리), 그림·소리·안내 (명세에 없는 것 금지, 고리 금지), 사용자 저장 파일
- 위험 (Claude 추정, 측정 없음):
  - 판이 크게 길어지거나 끝나지 않을 수 있다 (#137 S4-G2). 그 뒤 들어온 시한 젤리·영구 회색 돌 (벌)이 판을 줄이는 쪽이라 그때보다는 덜할 수 있지만 재지 않았다
  - 숫자가 붙은 젤리만 규칙이 달라 "L7이 L5를 먹는데 왜 이 L5는 안 먹지?"가 헷갈릴 수 있다 (따로 알리는 안내 없음)
  - 보통 젤리가 빨리 자라 판의 레벨 분포가 바뀐다 — 시한 L5의 짝 (L4·L6)이 늘지 줄지는 재지 않았다
  - 합체·대폭발이 늘어 점수가 크게 오른다 (#137 S4-G2 약 9배). 랭킹에서 예전 기록과 섞인다
  - 작은 젤리가 더 잘 먹혀 판에 L1이 덜 남는다 — 색 효과의 L1 청소가 치울 것이 줄어든다
  - 가벼운 모드라 돌리지 않은 테스트 파일에 기본 레벨 차 1에 기대는 곳이 남아 있을 수 있다 — 평일 전체 회귀에서 드러난다
- 되돌리기: `jelly_merge_level_gap` 1 (시한 상한 1과 같아 지금과 같은 판정)
- 봇 측정 (평일이나 사용자가 원하면): 지금 기본 (1)과 GAP2를 다섯 봇 × 20판, 600턴 상한 — 판 길이·안 끝난 판·점수·대폭발·시한 젤리 성공/돌
- 회신 맨 앞에 적을 것: 지금 해시 상수가 바뀜, 시한 여부를 넘기지 못한 판정 경로가 남음, 레벨 차를 따로 적은 곳 발견
- 병합: Claude 검수 뒤. "맨 앞" 조건이 있으면 병합 전에 사용자에게 묻는다

**#155 1차 검수 — 추가 요구 1** ([PR #156](https://github.com/jeongmo-dot/gravity_orb/pull/156) `0ecc064`, 2026-11-15 사용자 "확인" → Claude 지적 → **"고친 뒤 병합"**. 검수는 Claude — Claude 재실행 없음)
- 구현은 명세대로다 (diff 대조):
  - `ReactionRules.jelly_merge_level_gap(cfg, timed_pair)` — 시한 쌍이고 `jelly_timed_merge_level_gap` ≥ 0이면 그 값, 아니면 `jelly_merge_level_gap`. `_jelly_same_color_can_merge()` — H 넓히기는 시한 쌍이 아닐 때만. `can_react()`·`classify()` 선택 인자 `timed_pair` (기본 false)
  - `jelly_merge_candidate_level_gap()` = max(보통 (H면 +1), 시한) — 대기 판정 후보 범위
  - `CollisionResolver._is_timed_pair()` (`is_timed`이고 돌 아님, 둘 중 하나) → `_pair_can_react()`·`flush()` `classify()`·근접 훑기 (배열 `timed`). 측정 `_count_skill_reaction_pairs()`·`_count_touching_jelly_merge_pairs()`·캡처 예측도 넘긴다
  - `GameConfig.gd` 선언·`.tres` `jelly_merge_level_gap` 2·`jelly_timed_merge_level_gap` 1
- 테스트 (Codex): `test_config` 16/16·`test_rules` 21/21·`test_jelly_regression` 1/1·`test_timed_jelly` 24/24·`test_full_board_performance_equivalence` 5/5. 보통 판정 (L3 + L1·L7 + L5·L5 + L3·L6 + L4·L10 + L8 흡수, L4 + L1·L8 + L5 없음, 다른 색 그대로), 시한 판정 (L4·L6 합체, L3·L7 없음 — 순서 둘 다, H 무시, −1이면 L3 합체), 경로 (`_pair_can_react()`·근접 훑기·`flush()` 시한 먹는 쪽, 먹히는 쪽은 `_pair_can_react()`), 성공 보너스 (L4·L6, −1이면 L3), 돌 반응 없음, 대기 판정 (보통 L5·L3 true, 시한 L5·L3 false, 시한 L5·L4 true, 시한 L6·L4 H6 false). 같은 색 L8 + L10은 이제 흡수 (L10, 상한) — 다른 색은 대폭발 그대로
- 해시: 지금 상수 20종 그대로 (기본을 물려받는 묶음은 보통 1 고정 — `test_jelly_regression` 기존 경로, `test_timed_jelly` H8·K5-8·K5-4·돌·early·limit 0). 새 **GAP2** `89670fce…` (Codex). GAP2는 그 테스트의 다른 묶음처럼 **시한 젤리를 끈** 전체 경로라 시한 상한은 해시에 들어가지 않는다 — 시한 판정은 위 통합 테스트가 맡는다
- **Claude 지적 — 측정 래퍼의 레벨 차 기본값 1**: `tests/run_jelly_physics_autoplay.ps1` `[int]$JellyMergeLevelGap = 1`·`tests/tools/run_jelly_measurement.ps1` `[int]$JellyMergeLevelGap = 1`이 늘 `--jelly-merge-level-gap=1`을 넘긴다. 인자를 안 주고 봇을 돌리면 게임 기본 (2)이 아니라 1로 잰다. #135에서 그때 기본 (1)에 맞춰 둔 값이다. 회신의 "과거 명시 프로필"은 이름 붙은 묶음 (`run_four_color_balance`·`run_merge_extension_balance`·`run_tap_push_balance`·`run_timed_jelly_balance`·`run_spawn_merge_matrix`, `run_jolt_3d_measurement.gd` 약 2134·2148·2162행, `capture_screens.gd` 약 1538행)에는 맞지만 이 두 래퍼의 기본값은 아니다

**추가 요구 1** (같은 브랜치 `merge-gap-2`):
1. 두 래퍼의 `$JellyMergeLevelGap` 기본을 **−1 = 넘기지 않음**으로 바꾼다. 0 이상을 주면 지금처럼 `--jelly-merge-level-gap=<값>`을 넘긴다. 그래서 인자 없이 돌리면 `default_config.tres` 값을 따른다 (앞으로 기본이 바뀌어도 어긋나지 않게)
2. 요약·결과 파일의 `jelly_merge_level_gap`은 래퍼 인자가 아니라 **실제 쓰인 값** (측정 쪽 `Config.data`가 찍는 값)을 적는다. `jelly_timed_merge_level_gap`도 같이 적는다 (새 인자는 만들지 않는다)
3. 이름 붙은 묶음 (위 목록)은 그대로 1 — 예전 측정 재현용. 회신에 목록과 이유
4. 확인 (가벼운 모드 — 측정 아님): 두 래퍼를 인자 없이 시드 1개·짧은 턴 상한 (예: 30턴)으로 한 번씩 돌려 요약에 레벨 차 2·시한 1이 찍히는지, `-JellyMergeLevelGap 1`을 주면 1이 찍히는지. 판 길이 등 수치는 보고하지 않아도 된다. 바뀐 테스트 파일이 있으면 그 파일만 다시 돌린다
- 그대로: 게임 코드·설정·해시, 1차 구현 전부
- 회신 맨 앞에 적을 것: 인자 없이 돌린 요약에 2가 아닌 값이 찍힘, 게임 코드나 해시가 바뀜

**#155 추가 요구 1 결과·측정 1 — 추가 요구 2** ([PR #156](https://github.com/jeongmo-dot/gravity_orb/pull/156) `cf9d5f9`, 2026-11-15 사용자 "확인". 검수는 Claude — Claude 재실행 없음)
- 추가 요구 1은 명세대로다 (diff 대조, `523bab0`): 두 래퍼 `$JellyMergeLevelGap` 기본 −1 (0 이상일 때만 인자를 넘김), 결과의 실제 `jelly_merge_level_gap`·`jelly_timed_merge_level_gap`을 요약에 적고 결과끼리 다르면 멈춤, `run_jolt_3d_measurement.gd` 기록에 시한 상한 추가. 확인용으로 autoplay에 `-SeedCount` (1~20, 기본 20)만 더했다. 인자 없이 1시드 30턴 → 2 / 1, `-JellyMergeLevelGap 1` → 1 / 1 (Codex). 이름 붙은 묶음은 1 그대로 (회신 목록 = 1차 검수 목록). 게임 코드·해시 그대로
- 참고 (이번 범위 밖): `run_jelly_measurement.ps1` `[int]$SpawnCountMax = 4`도 설정 값을 따로 적은 기본값이다 — 지금 설정과 같아 어긋나지 않는다
- **측정 1** (사용자가 Codex에게 직접 요청 — 주말 가벼운 모드 해제. 코드 그대로 `523bab0`, fixed 120fps, 자동 시드 101~120·전략 시드 1~20, 600턴 상한, 레벨 차만 바꿈. 시한 상한 1·`spawn_count_max` 4·시한 10~15/5~10·영구 돌):

| 봇 | GAP1 평균 턴 / 미완료 | GAP2 평균 턴 / 미완료 | 평균 점수 GAP1 → GAP2 | 대폭발 GAP1 → GAP2 |
|---|---:|---:|---:|---:|
| 자동 D-save | 203.05 / 0 | **578.65 / 19** | 277,833 → 942,655 | 132 → 738 |
| 자동 D-all | 560.35 / 17 | **586.85 / 20** | 267,453 → 264,236 | 14 → 25 |
| R D-save | 160.90 / 0 | **552.40 / 16** | 170,373 → 1,360,958 | 82 → 653 |
| L-합체 D-save | 402.90 / 5 | **586.70 / 19** | 834,006 → 1,114,276 | 410 → 772 |
| L-합체 D-all | 582.90 / 18 | **573.85 / 20** | 274,788 → 283,374 | 14 → 44 |

  - 미완료 GAP1 40 → GAP2 **94** / 100판. 판 밖 이탈 0, 최대 관통 27.06 → 25.39px (Codex)
  - 시한 젤리 성공률 77.84% → 78.42%, 돌 생성 616 → 972 (판이 길어서). 판당 L8 이상 자동 D-save 17.30 → 88.05 (Codex)
  - Claude 직접 확인: `artifacts/jelly_physics_autoplay_155_gap{1,2}_auto_save.json` — 레벨 차 1 / 2·시한 1 / 1, 미완료 0 / 19, 평균 203.05 / 578.65
  - 해석 (Claude): GAP2는 봇 기준으로 판이 거의 끝나지 않는다 — #135 때 사용자가 레벨 차를 1로 좁힌 이유 ("게임이 장기화")와 반대 방향. 시한 젤리 성공률은 시한 상한 1 덕분에 거의 그대로다
- 결정: Claude가 측정을 알림 → 선택지 (코드만 병합·기본 1 / GAP2로 병합해 직접 / GAP2 + 압박 측정 / 보류) → 사용자 **"GAP2 + 압박 측정"** → (추가 요구 2를 올린 직후) **"일반 젤리와 시한 젤리 모두 합치는 것은 2 레벨 차이까지. 어렵게 하는 방법은 더 생각해보자"**

**(취소) 추가 요구 2 — GAP2에 들어오는 공 늘리기 측정**: 2026-11-15 인박스에 올린 뒤 Codex가 시작하기 전에 사용자 "일반 젤리와 시한 젤리 모두 합치는 것은 2 레벨 차이까지. 어렵게 하는 방법은 더 생각해보자" — 어렵게 하는 방법은 측정 전에 다시 정한다. 취소한 내용 (기록): GAP2-S5 (`-SpawnCountMax 5`)·GAP2-S6 (`-SpawnCountMax 6`)을 측정 1과 같은 조건 (다섯 봇 × 20판, 600턴)으로 재고, D-save 세 봇이 모두 미완료 ≤ 1판이고 자동 D-save 평균 142~264턴인 이름을 고르려 했다

**추가 요구 2 — 시한 젤리도 레벨 차 2** (같은 브랜치 `merge-gap-2`·같은 PR):
1. `jelly_timed_merge_level_gap` 기본 1 → **−1** (`GameConfig.gd` 선언과 `default_config.tres` 둘 다 — §4 #155 행). 시한 쌍도 보통 상한 (2)을 따른다. 시한 상한 코드·필드는 그대로 둔다 (다시 나눌 때 값 하나)
   - 예 (기본값): 시한 L5는 같은 색 L3~L7과 합쳐지고 성공 보너스 +1. 돌은 그대로 반응 없음
2. 테스트 (가벼운 모드 — `test_config.gd`·`test_rules.gd`·`test_timed_jelly.gd`, 바꾼 파일만):
   - 기본값 −1 (선언·`.tres`)
   - 기본값 판정: 시한 L5 + 같은 색 L3·L7 → 합체 (`can_react()` = `classify()`), 통합 경로에서 성공 보너스 +1
   - 시한 상한 1을 명시하면 지금 테스트처럼 L4·L6만 (L3·L7 없음, H 무시) — 1차 테스트는 값을 명시해 그대로 남긴다
   - 해시: 지금 상수 20종·GAP2 `89670fce…` 그대로 (GAP2는 시한 젤리를 끈 경로, 시한 해시 묶음은 보통 1 고정이라 시한도 1). 바뀌면 회신 맨 앞에
3. 측정·캡처·빌드 없음
- 위험 (Claude 추정): 측정 1에서 시한 상한 1일 때 성공률 78%. 짝이 L3~L7로 넓어져 더 오르고 돌이 줄어든다 — 어렵게 하는 방법을 정할 때 같이 본다
- 회신 맨 앞에 적을 것: 해시 상수가 바뀜, 게임 코드 변경이 필요했음
- 병합: ~~Claude 검수 뒤 바로 병합~~ → 추가 요구 3 (터치 문턱 측정)과 값 반영까지 같은 PR에서 마친 뒤 한 번에 병합 (판이 거의 끝나지 않는 GAP2만 main에 들어가지 않게)

**어렵게 하는 방법 — 사용자 결정** (2026-11-15): Claude가 후보를 냄 — A. L8 터치 문턱 올리기 (추천), B. 5번째 색, C. 들어오는 공 늘리기, D. 주기적인 방해 젤리, E. 시한 젤리 더 자주. 근거: 측정 1에서 GAP2는 판당 L8 이상이 자동 D-save 17.30 → 88.05로 늘어 터치 효과·대폭발이 넘친다 → 사용자 **"A로 하고 9·10 둘 다 측정해줘"**

**추가 요구 3 — 터치 문턱 9·10 측정** (같은 브랜치 `merge-gap-2`·같은 PR, **추가 요구 2를 마친 브랜치 끝에서**. 코드·설정·해시 변경 없음 — 인자로만):
1. 이름 두 개 (레벨 차·시한 상한·`spawn_count_max`는 인자 없이 = 기본 2 / −1 / 4. 대폭발 문턱 `jelly_blast_min_level` 8 그대로):
   - **GAP2-T9**: `-JellyTapBlastMinLevel 9` — L9·L10만 터치 (소폭발·색 효과·청소)
   - **GAP2-T10**: `-JellyTapBlastMinLevel 10` — L10만 터치
2. 조건은 측정 1과 같다 — 다섯 봇 (자동 D-save·D-all, R D-save, L-합체 D-save·D-all) × 20판, 자동 시드 101~120·전략 시드 1~20, fixed 120fps, 600턴 상한, 병렬 그대로. 이름당 100판, 모두 200판. 사용자가 측정을 요청했으므로 주말이어도 이 측정은 한다. 다른 테스트·캡처·빌드 없음
3. 표: 측정 1의 GAP1 (T8)·GAP2 (T8) 숫자를 그대로 옆에 놓고 같은 항목 — 봇별 평균 턴 / 미완료, 평균 점수, 대폭발, **터치 (소폭발) 횟수/판**, 시한 성공률·돌 생성/판, 판당 L8 이상·L10, 판 밖 이탈·최대 관통. 각 요약의 실제 `jelly_tap_blast_min_level`·레벨 차·시한 상한·`spawn_count_max` 값도 적는다
   - 측정 1의 GAP2는 시한 상한 1이고 이번은 −1이다 — 표에 그 차이를 적는다 (GAP2-T8을 다시 재지는 않는다)
4. **판단 기준** (Claude가 미리 정함): D-save 세 봇 (자동·R·L-합체)이 **모두 미완료 ≤ 1판**이고 **자동 D-save 평균 턴이 142~264** (GAP1 203.05 ± 30%). D-all 두 봇은 GAP1에서도 17~18판 미완료라 참고로만. 둘 다 맞거나 둘 다 안 맞아도 그대로 적는다 (고르는 것은 사용자)
5. 기본값은 바꾸지 않는다 — 값은 표를 본 뒤 사용자와 정하고 추가 요구 4로 같은 PR에 반영한다 (그때 `test_config` 기본값·L8 터치에 기대는 테스트·얼굴 표시 등 문턱을 쓰는 곳을 같이 본다)
- 참고 (Claude 코드 읽기): 색 효과 안내 한 줄 (`Hud.gd` 약 1502~1542행)은 문턱 값을 읽어 `L%d`로 쓰므로 값을 바꾸면 따라간다. 두 래퍼의 `$JellyTapBlastMinLevel` 기본 8은 설정 값을 따로 적은 기본값이다 — 이번엔 명시해서 넘기므로 영향 없음
- 위험 (Claude 추정): T10은 L10이 드물면 터치를 거의 못 써 판이 너무 짧아질 수 있다 (D-save 봇은 위기에만 터치). 대폭발 (다른 색 L8 이상 둘)은 그대로라 T9·T10에서도 L8·L9가 대폭발 재료로 남는다
- 회신 맨 앞에 적을 것: 기준에 맞는 이름 없음, 판 밖 이탈 1건 이상, 최대 관통 30px 이상, 요약의 실제 값이 지정과 다름

**#155 추가 요구 2·3 결과 — 추가 요구 4** ([PR #156](https://github.com/jeongmo-dot/gravity_orb/pull/156) `1cf4b92`·`6f1f7fe`, 2026-11-15 사용자 "확인". 검수는 Claude — Claude 재실행 없음)
- 추가 요구 2는 명세대로다 (diff 대조, `1cf4b92`): `GameConfig.gd` 선언·`.tres` `jelly_timed_merge_level_gap` −1. `test_config` 기본값 −1, `test_rules` 기본값에서 시한 L5 + L3·L4·L6·L7 합체 (`can_react()`·`classify()`), 상한 1을 명시한 테스트는 그대로 (L4·L6만, L3·L7 없음, H 무시), `test_timed_jelly` 통합 경로 (`_pair_can_react()`·근접 훑기·L3·L7 성공 보너스). 테스트 61/61, 시한 해시 6개 그대로, 게임 코드·해시 상수 변경 없음 (Codex)
- 추가 요구 3 (`6f1f7fe`)의 코드 변경은 집계기 하나다: autoplay 래퍼가 `-SpawnCountMax`를 안 주면 요약에 `null`을 적던 것을 원시 결과의 실제 값으로 적고, 시드끼리 다르면 멈춘다. 받아들인다
- **측정** (Codex. 조건은 측정 1과 같다 — 다섯 봇 × 20판, 600턴 상한. D-save 세 봇과 자동 D-save 세부):

| 이름 | 터치 문턱 / 시한 상한 | 자동 D-save 평균 턴 / 미완료 | R D-save | L-합체 D-save | 자동 D-save 터치/판 | 자동 D-save 대폭발 (20판) | 자동 D-save 시한 성공률 / 돌·판 |
|---|---|---:|---:|---:|---:|---:|---:|
| GAP1-T8 (측정 1) | 8 / 1 | 203.05 / 0 | 160.90 / 0 | 402.90 / 5 | 1.95 | 132 | 66.14% / 4.60 |
| GAP2-T8 (측정 1) | 8 / 1 | 578.65 / 19 | 552.40 / 16 | 586.70 / 19 | 0.15 | 738 | 76.69% / 10.75 |
| GAP2-T9 | 9 / −1 | **600.00 / 20** | **585.30 / 19** | **600.00 / 20** | 0.00 | 812 | 94.08% / 2.85 |
| GAP2-T10 | 10 / −1 | **600.00 / 20** | **584.90 / 19** | **600.00 / 20** | 0.00 | 812 | 94.08% / 2.85 |

  - D-all (참고): T9·T10 모두 자동·L-합체 20 / 20판 미완료. 터치/판 자동·L-합체 T8 74.10 / 72.90 → T9 13.35 / 11.50 → T10 0.40 / 0.45, 대폭발 (20판) T8 25 / 44 → T9 668 / 720 → T10 810 / 833
  - 판 밖 이탈 0, 최대 관통 25.54px. 요약의 실제 값 (터치 문턱·레벨 차·시한 상한·`spawn_count_max`·대폭발 문턱)은 지정과 같다 (Codex)
  - Claude 직접 확인: `artifacts/jelly_physics_autoplay_155_gap2_t{9,10}_auto_{save,all}.json` — 터치 문턱 9 / 10, 레벨 차 2, 시한 −1, `spawn_count_max` 4, 대폭발 문턱 8. 자동 D-save 미완료 20 / 20·소폭발 0 / 0·대폭발 812 / 812. 측정 1 `..._155_gap2_auto_save.json` 소폭발 3 (20판)
- 해석 (Claude): **기준에 맞는 이름 없음 — A안 (터치 문턱)의 가정이 틀렸다**
  - GAP2의 D-save 봇은 측정 1에서도 거의 터치하지 않았다 (자동 D-save 20판에 3번). 판이 끝나지 않는 이유는 터치 효과가 아니라 합체와 대폭발 (다른 색 L8 이상 둘)이다 — 자동 D-save 대폭발 132 → 738 → 812
  - 그래서 T9·T10의 자동 D-save는 숫자가 똑같다 (둘 다 터치 0). 문턱은 D-all 봇의 터치만 줄였고, 터치로 없애던 L8·L9가 대폭발 재료로 남아 D-all 대폭발이 늘었다
  - GAP2-T8 → T9의 D-save 악화 (578.65 → 600)는 문턱이 아니라 추가 요구 2 (시한 상한 1 → −1) 때문으로 본다: 시한 성공률 76.69% → 94.08%, 돌 10.75 → 2.85/판. 시한 젤리의 압박이 거의 빠졌다
  - 측정 1 뒤 Claude가 적은 근거 ("판당 L8 이상 17.30 → 88.05 → 터치 효과가 넘친다")는 터치 횟수를 보지 않은 추정이었다
- 결정: Claude가 결과와 함께 선택지를 냄 — 대폭발 문턱 9·10 측정 (Claude 추천), 들어오는 공 5·6 측정, 둘 다, GAP1로 되돌리기 → 사용자 **"들어오는 공 늘리기 5·6 측정"**. 터치 문턱은 8 그대로 (T9·T10은 반영하지 않는다). 추가 요구 3의 5번에 적은 "값 반영 = 추가 요구 4"는 추가 요구 5로 밀린다

**추가 요구 4 — 들어오는 공 5·6 측정** (같은 브랜치 `merge-gap-2`·같은 PR, 브랜치 끝 `6f1f7fe`에서. 코드·설정·해시 변경 없음 — 인자로만):
1. 이름 두 개 (레벨 차·시한 상한·터치 문턱은 인자 없이 = 기본 2 / −1 / 8. 대폭발 문턱 `jelly_blast_min_level` 8 그대로):
   - **GAP2-S5**: `-SpawnCountMax 5` (1~10턴 1개, 10턴마다 +1, 41턴부터 5)
   - **GAP2-S6**: `-SpawnCountMax 6` (51턴부터 6)
2. 조건은 측정 1·추가 요구 3과 같다 — 다섯 봇 (자동 D-save·D-all, R D-save, L-합체 D-save·D-all) × 20판, 자동 시드 101~120·전략 시드 1~20, fixed 120fps, 600턴 상한, 병렬 그대로. 이름당 100판, 모두 200판. 사용자가 측정을 골랐으므로 주말이어도 이 측정은 한다. 다른 테스트·캡처·빌드 없음
3. 표: GAP1-S4·GAP2-S4 (측정 1, 시한 상한 1)·GAP2-T9 (추가 요구 3, 시한 −1)를 옆에 놓고 같은 항목 — 봇별 평균 턴 / 미완료, 평균 점수, 대폭발, 터치 횟수/판, 시한 성공률·돌 생성/판, 판당 L8 이상·L10, 판 밖 이탈·최대 관통. 각 요약의 실제 `spawn_count_max`·레벨 차·시한 상한·터치 문턱·대폭발 문턱도 적는다
   - 시한 −1·터치 8·공 4 (GAP2-S4 새 기본)는 따로 재지 않는다. D-save 봇은 T9에서 터치가 0~0.10/판이라 GAP2-T9 D-save가 가장 가까운 참고다 — 표에 그렇게 적는다
4. **판단 기준** (Claude가 미리 정함, 추가 요구 3과 같다): D-save 세 봇 (자동·R·L-합체)이 **모두 미완료 ≤ 1판**이고 **자동 D-save 평균 턴이 142~264** (GAP1 203.05 ± 30%). D-all 두 봇은 참고로만. 둘 다 맞거나 둘 다 안 맞아도 그대로 적는다 (고르는 것은 사용자)
5. 기본값은 바꾸지 않는다 — 값은 표를 본 뒤 사용자와 정하고 추가 요구 5로 같은 PR에 반영한다 (그때 `spawn_count_max` 기본값을 쓰는 테스트와 `run_jelly_measurement.ps1` `[int]$SpawnCountMax = 4` 기본값을 같이 본다)
- 참고 (Claude 코드 읽기): `run_jelly_physics_autoplay.ps1` `$SpawnCountMax`는 기본 −1 (넘기지 않음)이고 이제 요약에 실제 값을 적는다. `run_jelly_measurement.ps1`은 기본 4를 늘 넘기므로 5·6을 명시하면 된다. 두 래퍼의 터치 문턱 기본 8은 지금 설정과 같다
- 위험 (Claude 추정): 공이 늘면 판이 빨리 차서 레벨 차 2의 이점을 상쇄할 수 있지만, 합체 재료도 같이 늘어 L8 이상·대폭발이 더 잦아지면 S5·S6도 끝나지 않을 수 있다. S6은 51턴부터 6이라 중반 압박이 갑자기 커질 수 있다
- 회신 맨 앞에 적을 것: 기준에 맞는 이름 없음, 판 밖 이탈 1건 이상, 최대 관통 30px 이상, 요약의 실제 값이 지정과 다름
- 병합: 추가 요구 4 측정 → 사용자 값 결정 → 추가 요구 5 반영 → Claude 검수 뒤 한 번에 병합. 둘 다 기준 밖이면 다음 방법 (대폭발 문턱 등)이나 GAP1 되돌리기를 사용자와 다시 정한다

**#155 추가 요구 4 결과 — 추가 요구 5** ([PR #156](https://github.com/jeongmo-dot/gravity_orb/pull/156) `a284778`, 2026-11-15 사용자 "확인". 검수는 Claude — Claude 재실행 없음)
- 코드·설정·해시 변경 없음 (`6f1f7fe` → `a284778` diff는 main 병합과 회신 파일뿐)
- **측정** (Codex. 조건은 측정 1과 같다 — 다섯 봇 × 20판, 600턴 상한. 레벨 차 2·시한 −1·터치 문턱 8·대폭발 문턱 8):

| 이름 | 공 상한 / 시한 상한 | 자동 D-save 평균 턴 / 미완료 | R D-save | L-합체 D-save | 자동 D-save 대폭발 (20판) | 자동 D-save 판당 L8 이상 |
|---|---|---:|---:|---:|---:|---:|
| GAP1-S4 (측정 1) | 4 / 1 | 203.05 / 0 | 160.90 / 0 | 402.90 / 5 | 132 | 17.30 |
| GAP2-S4 (측정 1) | 4 / 1 | 578.65 / 19 | 552.40 / 16 | 586.70 / 19 | 738 | 88.05 |
| GAP2-T9 (추가 요구 3) | 4 / −1 | 600.00 / 20 | 585.30 / 19 | 600.00 / 20 | 812 | 95.05 |
| GAP2-S5 | 5 / −1 | **600.00 / 20** | **600.00 / 20** | **600.00 / 20** | 956 | 114.20 |
| GAP2-S6 | 6 / −1 | **584.80 / 19** | **446.80 / 7** | **600.00 / 20** | 1,077 | 128.20 |

  - D-all (참고): S5 자동·L-합체 20 / 20판 미완료, S6 20 / 20. 터치/판 S5 88.75 / 92.90, S6 104.85 / 107.05
  - 판 밖 이탈 0, 최대 관통 28.67px (S6 R D-save — 30px 기준 아래지만 가장 큰 값). 요약의 실제 값은 지정과 같다 (Codex)
  - Claude 직접 확인: `artifacts/jelly_physics_autoplay_155_gap2_s{5,6}_auto_{save,all}.json` — `spawn_count_max` 5 / 6, 레벨 차 2, 시한 −1, 터치 문턱 8, 대폭발 문턱 8. 자동 D-save 미완료 20 / 19·대폭발 956 / 1,077. `jelly_rules_measurement_155_gap2_s{5,6}_strategy_save.json` R 미완료 20 / 7, L-합체 20 / 20
- 해석 (Claude): **기준에 맞는 이름 없음.** 공이 늘면 합체 재료도 늘어 판당 L8 이상 (88 → 114 → 128)과 대폭발 (738 → 956 → 1,077)이 같이 늘었다. 효과가 보인 것은 S6의 R D-save 하나 (미완료 7). 추가 요구 3과 합쳐 보면 GAP2에서 판을 비우는 주된 길은 대폭발 (다른 색 L8 이상 둘)이다
- 결정: Claude가 결과와 함께 선택지를 냄 — 대폭발 문턱 9·10 측정 (Claude 추천), 대폭발 9·10 + 공 5, GAP1로 되돌리기, 5번째 색 검토 → 사용자 **"대폭발 문턱 9·10 측정"**. 공 상한은 4 그대로 (S5·S6은 반영하지 않는다). 값 반영은 추가 요구 6으로 밀린다

**추가 요구 5 — 대폭발 문턱 9·10 측정** (같은 브랜치 `merge-gap-2`·같은 PR, 브랜치 끝 `a284778`에서. 코드·설정·해시 변경 없음 — 인자로만):
1. 이름 두 개 (레벨 차·시한 상한·`spawn_count_max`·터치 문턱은 기본 = 2 / −1 / 4 / 8):
   - **GAP2-B9**: `-JellyBlastMinLevel 9` — 다른 색 L9 이상 둘이 닿아야 대폭발. L8은 대폭발 재료가 아니다 (터치는 그대로 L8부터)
   - **GAP2-B10**: `-JellyBlastMinLevel 10` — 다른 색 L10 둘만 대폭발
   - 두 래퍼 모두 `[int]$JellyBlastMinLevel = 8`을 늘 넘기므로 9·10을 명시하면 된다. 다른 인자는 넘기지 않는다 (`run_jelly_measurement.ps1`의 `$SpawnCountMax`·`$JellyTapBlastMinLevel` 기본 4·8은 지금 설정과 같다)
2. 조건은 측정 1·추가 요구 3·4와 같다 — 다섯 봇 (자동 D-save·D-all, R D-save, L-합체 D-save·D-all) × 20판, 자동 시드 101~120·전략 시드 1~20, fixed 120fps, 600턴 상한, 병렬 그대로. 이름당 100판, 모두 200판. 사용자가 측정을 골랐으므로 주말이어도 이 측정은 한다. 다른 테스트·캡처·빌드 없음
3. 표: GAP1-B8·GAP2-B8 (측정 1, 시한 상한 1)·GAP2-T9 (추가 요구 3, 시한 −1 — D-save 봇은 터치가 0~0.10/판이라 B8·시한 −1의 가장 가까운 참고)를 옆에 놓고 같은 항목 — 봇별 평균 턴 / 미완료, 평균 점수, 대폭발, 터치 횟수/판, 시한 성공률·돌 생성/판, 판당 L8 이상·L10, 판 밖 이탈·최대 관통. 각 요약의 실제 대폭발 문턱·터치 문턱·레벨 차·시한 상한·`spawn_count_max`도 적는다
   - 래퍼 요약의 `jelly_blast_min_level`은 인자를 그대로 적는다. 원시 결과에 실제 값이 있으면 그것으로 확인하고, 없으면 회신에 그렇게 적는다
   - 판이 끝난 판의 평균 턴도 따로 적는다 (B10에서 판이 너무 짧아지는지 보려고)
4. **판단 기준** (Claude가 미리 정함, 추가 요구 3·4와 같다): D-save 세 봇 (자동·R·L-합체)이 **모두 미완료 ≤ 1판**이고 **자동 D-save 평균 턴이 142~264** (GAP1 203.05 ± 30%). D-all 두 봇은 참고로만. 둘 다 맞거나 둘 다 안 맞아도 그대로 적는다 (고르는 것은 사용자)
5. 기본값은 바꾸지 않는다 — 값은 표를 본 뒤 사용자와 정하고 추가 요구 6으로 같은 PR에 반영한다
- 참고 (Claude 코드 읽기): 문턱은 `GameConfig.active_blast_min_level()` 하나로 판정 (`ReactionRules.gd` 약 50·93행 — `jelly_blast_enabled_for_pair()`), 근접 훑기 묶음 (`CollisionResolver.gd` 약 1359행), 대기 공 예고 깜빡임 (`Hud.gd` 약 717행 `set_blast_armed`)에 쓰인다. 값을 바꾸면 이 셋이 같이 따라간다. 값 반영 때 `test_config` 기본값·L8 대폭발에 기대는 테스트·해시 묶음·색 효과 안내 등 "L8 대폭발"을 적은 곳을 같이 본다
- 위험 (Claude 추정): B10은 L8·L9가 대폭발로 빠지지 않고 판에 쌓여 판이 너무 짧아질 수 있다 (142턴 아래). 같은 색 큰 공끼리는 계속 합체하므로 L10이 늘고, 큰 공이 쌓이면 관통이 커질 수 있다 (S6에서 이미 28.67px)
- 회신 맨 앞에 적을 것: 기준에 맞는 이름 없음, 판 밖 이탈 1건 이상, 최대 관통 30px 이상, 요약의 실제 값이 지정과 다름
- 병합: 추가 요구 5 측정 → 사용자 값 결정 → 추가 요구 6 반영 → Claude 검수 뒤 한 번에 병합. 둘 다 기준 밖이면 다음 방법이나 GAP1 되돌리기를 사용자와 다시 정한다

**#155 추가 요구 5 결과 (부분 — 179/200판) — 추가 요구 6** ([PR #156](https://github.com/jeongmo-dot/gravity_orb/pull/156) `57fb9b5`, 2026-11-16 사용자 "확인". 검수는 Claude — Claude 재실행 없음)
- 코드·설정·해시 변경 없음 (`a284778` → `57fb9b5` diff는 main 병합과 회신 파일뿐). 회신 맨 앞 경고: 21판 누락, 최대 관통 30px 넘음
- **측정** (Codex. 레벨 차 2·시한 −1·공 상한 4·터치 문턱 8, 다섯 봇 × 20판, 600턴 상한):

| 이름 | 자동 D-save 평균 턴 / 미완료 | R D-save | L-합체 D-save | 자동 D-save 대폭발 (20판) | 최대 관통 px |
|---|---:|---:|---:|---:|---:|
| GAP1-B8 (측정 1) | 203.05 / 0 | 160.90 / 0 | 402.90 / 5 | 132 | 27.06 |
| GAP2-B8 (측정 1, 시한 1) | 578.65 / 19 | 552.40 / 16 | 586.70 / 19 | 738 | 25.39 |
| GAP2-B9 | **483.80 / 10** | 239.30 / 0 | **544.15 / 13** | 333 | **36.23** |
| GAP2-B10 | **159.25 / 0** | **160.10 / 0** | **201.84 / 0 (19판)** | 16 | **36.42** |

  - D-all (참고): B9·B10 모두 자동·L-합체 미완료 20판 (B10 L-합체 D-all은 0판). 자동 D-all은 B9·B10 숫자가 같다 — D-all은 L8을 바로 터치해 L9·L10이 생기지 않으므로 대폭발 0
  - **누락 21판**: B10 L-합체 D-save 시드 17, L-합체 D-all 시드 1~20 (시도한 것은 1~4). 결과 JSON 없이 끝났다 (Codex: 래퍼·완료 파일 재사용·단독 실행 모두 약 5분 뒤 종료)
  - Claude 직접 확인 (로그·파일 시각만): 실패한 판의 `stdout`·`godot.log`는 엔진 첫 줄 (69~71바이트)뿐, `stderr` 0바이트. 시드 17은 00:07:40 시작 → 00:13:35 로그 닫힘 (약 6분) — 같은 묶음의 정상 판 (예: 시드 16, 202턴, 약 3분)이나 B9 L-합체 D-all의 600턴 판 (약 4분 40초)보다 길다. 측정 스크립트는 턴이 멈추면 `turn_timeout`을 기록하고 러너 오류면 `push_error` 뒤 종료 코드 1로 끝나는데 (`run_jolt_3d_measurement.gd` 약 201·912행) 둘 다 흔적이 없다. 회신에 종료 코드가 없다
  - Claude 직접 확인: `artifacts/jelly_physics_autoplay_155_gap2_b{9,10}_auto_{save,all}.json` — 대폭발 문턱 9 / 10, 레벨 차 2, 시한 −1, 공 4. 자동 D-save 미완료 10 / 0·평균 483.80 / 159.25·대폭발 333 / 16. `jelly_rules_measurement_155_gap2_b9_strategy_save.json` R 미완료 0·L-합체 13
  - **관통 30px 넘는 세 건** (Claude가 원시 결과에서 읽음 — 턴 끝 쌍 관통): B9 R D-save 시드 5 턴 188 L7·L2 36.23px, B9 L-합체 D-save 시드 15 턴 170 L3·L3 33.94px, B10 L-합체 D-save 시드 8 턴 127 L4·L2 36.42px. 모두 `normal_pile`, 두 공 다 합체 결과 (생긴 지 42~7,559프레임). 큰 공이 아니라 작은·중간 공 사이다
- 해석 (Claude):
  - B9는 기준 밖. **B10은 관측된 79판에서 D-save 세 봇 미완료 0, 자동 D-save 159.25턴으로 기준 안** — 단 L-합체 D-save 1판·L-합체 D-all 20판이 빠져 판정은 미뤄 둔다
  - 이전 위험 추정 둘은 틀렸다: B10이 너무 짧아지지 않았고 (159턴, 끝난 판 평균도 같음), 30px 넘는 관통은 큰 공이 아니라 작은 합체 결과 사이에서 났다
  - 실력 차가 줄었다: L-합체 D-save / R D-save 평균 턴 비 GAP1 2.50 → B10 1.26 (19판 기준). `run_jelly_measurement.ps1`은 1.3 아래면 조정 후보를 붙인다 (약 477행)
  - 조용히 끝나는 판은 측정 도구 바깥 (도구 시간 제한·세션 중단)일 수도, 게임이 비정상 종료한 것일 수도 있다. 후자면 플레이어도 겪을 수 있는 문제다
- 결정: Claude가 결과와 함께 선택지를 냄 — 죽는 원인 진단 + B10 마저 측정 (Claude 추천), B10으로 정하고 진단·반영 같이, GAP1로 되돌리기 → 사용자 **"죽는 원인 진단 + B10 마저 측정"**. 값 반영은 추가 요구 7로 밀린다

**추가 요구 6 — B10 판이 결과 없이 끝나는 원인 진단·나머지 21판** (같은 브랜치 `merge-gap-2`·같은 PR, 브랜치 끝 `57fb9b5`에서. 게임 수치·기본값 변경 없음. 평일이라 테스트는 아래 6번 범위):
1. **재현과 기록** — B10 (`-JellyBlastMinLevel 10`, 나머지 기본)의 L-합체 D-save 시드 17과 L-합체 D-all 시드 1을 하나씩 단독 실행:
   - Codex 명령 도구의 시간 제한을 판 하나보다 충분히 길게 (30분 이상) 두거나 백그라운드로 띄우고 끝날 때까지 기다린다. **지난 시도들을 어떻게 띄웠고 시간 제한이 몇이었는지** 회신에 적는다 (약 5분에 끝난 것이 도구 시간 제한 때문인지 가리려고)
   - 종료 코드 (10진·16진. 예: `0xC00000FD` 스택 넘침, `0xC0000005` 접근 위반), 걸린 시간, 가능하면 최대 메모리
   - 마지막으로 끝낸 턴: 측정 스크립트에 턴마다 한 줄 진행 출력 (턴·공 수·L10 개수·점수 정도, 바로 flush)을 넣어도 된다 — 측정 도구 변경, 인자로 켜고 기본은 끔
   - Windows 응용 프로그램 이벤트 로그에 Godot 충돌 기록이 있으면 적는다 (읽기만)
2. **분류**: (가) 바깥에서 끊김 (도구 시간 제한·세션 중단) — 게임 문제 아님, 측정 절차만 고친다 / (나) Godot 비정상 종료 — 마지막 턴과 그때 판 상태 (공 수·레벨 분포·진행 중인 반응), 어느 코드 경로인지 좁힌다 / (다) 측정 스크립트가 JSON 없이 끝냄 — 스크립트 버그
3. (나)이고 원인이 게임 코드면: 회신에 근거 (재현 시드·턴·스택 또는 좁힌 코드 경로)와 고칠 방법, 그리고 **지금 main 설정 (GAP1·대폭발 8)에서도 닿을 수 있는 경로인지** (코드 읽기로). 규칙·수치를 바꾸지 않는 국소 수정이면 같은 PR에서 고치고 재현 상태를 작게 만든 회귀 테스트를 더한다. 규칙·수치를 건드려야 하면 고치지 말고 `상태: 질문`
4. 원인을 정리한 뒤 **B10 나머지 21판** (L-합체 D-save 시드 17, L-합체 D-all 시드 1~20)을 추가 요구 5와 같은 조건으로 채워 B10 표를 100판으로 다시 낸다. 게임 코드를 고쳤다면 B10 100판 전체를 고친 코드로 다시 잰다
   - 표: 추가 요구 5 표와 같은 항목 + L-합체 D-save / R D-save 평균 턴 비
5. **관통**: B10 100판에서 턴 끝 쌍 관통 30px 넘는 턴 수 (봇별)·가장 큰 다섯 건 (시드·턴·두 공 레벨·생긴 뒤 프레임·`category`). 위 세 건이 턴 끝 한 순간인지 다음 턴까지 남는지 원시 결과로 알 수 있으면 적고, 없으면 그렇게 적는다 (B9는 다시 돌리지 않는다)
6. 테스트: 게임 코드를 고쳤다면 전체 회귀 + 해시 상수 (바뀌면 회신 맨 앞). 측정 도구만 고쳤다면 그 도구를 쓰는 짧은 확인만. 캡처·빌드 없음
- 회신 맨 앞에 적을 것: 원인을 못 찾음, 게임 코드 문제로 확인됨 (main 설정에서도 닿으면 특히), 해시 상수가 바뀜, B10이 기준 밖으로 바뀜, 판 밖 이탈 1건 이상, 최대 관통 30px 이상, 요약의 실제 값이 지정과 다름
- 병합: 추가 요구 6 → 사용자 값 결정 → 추가 요구 7 반영 → Claude 검수 뒤 한 번에 병합

**#155 추가 요구 6 결과 — 추가 요구 7 (직접 해보기)** ([PR #156](https://github.com/jeongmo-dot/gravity_orb/pull/156) `18513eb`, 2026-11-16 사용자 "확인". 검수는 Claude — Claude 재실행 없음)
- 진단 (Codex): 결과 없이 끝났던 두 판 (L-합체 D-save 시드 17, L-합체 D-all 시드 1)을 일반 엔진 exe (`Godot_v4.8-dev3_win64.exe`)로 단독·시간 제한 없이 실행 → 둘 다 600턴·종료 코드 0·JSON 생성 (373.94초·283.58MB / 209.15초·266.63MB). Windows 응용 프로그램 로그의 Godot 충돌 기록 0건. 분류: 게임 비정상 종료나 JSON 누락 경로가 아니라 콘솔 런처 (`_console.exe`)를 거친 실행이 바깥에서 끊긴 것 — 끊은 주체는 특정하지 못했다
- 측정 도구 (diff 대조): `run_jolt_3d_measurement.gd` `--jolt-turn-progress` (기본 꺼짐, 턴마다 한 줄)·턴별 `turn_end_pair` 기록 (늘 켜짐 — 원시 JSON이 커진다). `run_jelly_measurement.ps1` 기본 실행 파일을 일반 exe로, 실제 PID 생존 확인·종료 코드 10/16진·경과 시간·최대 메모리 기록, `-TurnProgress`. 게임 코드·설정·해시 그대로. 받아들인다
- **B10 100판** (Codex. 레벨 차 2·시한 −1·공 4·터치 8·대폭발 10):

| 봇 | GAP1-B8 (측정 1) 평균 턴 / 미완료 | GAP2-B10 |
|---|---:|---:|
| 자동 D-save | 203.05 / 0 | **159.25 / 0** |
| R D-save | 160.90 / 0 | **160.10 / 0** |
| L-합체 D-save | 402.90 / 5 | **221.75 / 1** (끝난 판 201.84) |
| 자동 D-all / L-합체 D-all | 560.35 / 17 · 582.90 / 18 | 600 / 20 · 600 / 20 |

  - 자동 D-save: 대폭발 132 → 16 (판당 6.60 → 0.80), L10 나온 판 3 → 19 / 20, 터치/판 1.95 → 3.20, 시한 성공률 66.14% → 80.08%·돌/판 4.60 → 1.55, 평균 점수 277,833 → 134,831
  - L-합체 / R D-save 평균 턴 비 2.50 → 1.29 (Codex 1.28618)
  - 턴 끝 쌍 관통 30px 넘는 턴은 100판에 1턴 (L-합체 D-save 시드 8 턴 127, L4·L2 36.42px — 다음 턴 최대 4.42px). 판 밖 이탈 0. 요약의 실제 값은 지정과 같다
- 판단 (Claude): **B10은 미리 정한 기준을 처음 통과했다** (D-save 세 봇 미완료 0 / 0 / 1, 자동 D-save 159.25턴). 대신 대폭발이 판당 6.6 → 0.8로 거의 사라지고, L10이 거의 매 판 나오고, 실력 차 (L-합체/R)가 2.50 → 1.29로 줄어든다. 봇이 잴 수 없는 느낌의 변화라 사용자가 정한다
- 2026-11-16: Claude가 선택지 (직접 해보고 결정 (Claude 추천)·B10 채택·GAP1로 되돌리기)를 물었으나 사용자가 질문 창을 닫았다 — **값 결정 대기**. 그동안 Codex 할 일 없음
- 2026-11-22: 사용자 "#155 내용 다시 설명" → Claude가 처음부터 다시 설명 (요청·판이 끝나지 않는 문제·판단 기준·시도 네 가지·B10의 대가·선택지) → 사용자 **"1번으로 해줘"** = 직접 해보고 결정 (Claude 추천). B10 값을 브랜치에 넣어 사용자가 에디터에서 해 본다 → 추가 요구 7

**추가 요구 7 — B10 직접 해보기 (시험 커밋)** (같은 브랜치 `merge-gap-2`·같은 PR, 브랜치 끝 `18513eb`에서. 2026-11-22 일요일 — 가벼운 모드):
1. **main 병합 먼저**: `origin/main` (지금 `554ce89`)을 `merge-gap-2`에 병합한다. 지금 브랜치 (마지막 main 병합 `2503781`, 2026-11-16)에는 #156 (막힘 화살표 빨강·✕ 삭제, PR #157 `45dbdd3`)·#156 후속 (PR #158 `41a2bf3`)이 없다 — 그대로 해 보면 사용자가 지운 빨강·✕가 다시 보인다
   - 충돌은 main 쪽 동작을 지키며 푼다. `run_jolt_3d_measurement.gd`는 두 쪽이 다 고쳤다 (브랜치: `--jolt-turn-progress`·턴별 `turn_end_pair`, main: `_create_fixture()`·`_create_preview_fixture_shell()`의 `blocked_direction_tracking_enabled = true`) — 병합 뒤에도 둘 다 있어야 한다 (D-save 봇은 막힘 방향을 읽는다)
2. **값**: `jelly_blast_min_level` 8 → **10** — `GameConfig.gd` 선언 기본값과 `default_config.tres` 둘 다. 다른 값은 이 브랜치 그대로 (레벨 차 2·시한 −1·터치 문턱 8·공 상한 4·`jelly_blast_requires_same_level` false) — 추가 요구 5·6에서 잰 GAP2-B10과 같은 설정
3. **코드·그림·소리·안내는 바꾸지 않는다.** 문턱을 읽는 곳은 값을 저절로 따른다 (Claude 코드 읽기, main 기준 행): 판정 `ReactionRules.gd` 40·84행 (`active_blast_min_level()`), 근접 훑기 `CollisionResolver.gd` 1347행, NEXT 예고 깜빡임 `Hud.gd` 717행, 판 위 깜빡임 `Orb.set_blast_armed()` (`blast_enabled_for_level()`), `><` 얼굴 `JellyOrbArt.gd` 230행 (`blast_ready and level < orb_max_level`)
   - 그래서 화면에서: L8·L9의 `><` 얼굴·대폭발 깜빡임이 없어진다. L10은 지금처럼 MAX 얼굴. 다른 색 L8·L9끼리는 부딪히기만 한다. 터치 소폭발·색 효과 안내는 `jelly_tap_blast_min_level` 8을 읽어 그대로
   - 화면 글에 대폭발 레벨을 숫자로 적은 곳은 Claude 검색 (`scripts/`·`scenes/`·`config/`)에서 없었다. 찾으면 고치지 말고 회신에
4. **테스트는 고치지 않는다** — 값이 정해지면 추가 요구 8에서 한다. 대신:
   - 기본 대폭발 8·지금 GAP2 기본 해시에 기대는 테스트 목록 (파일·테스트 이름·이유)을 코드 읽기로 회신에 (돌려서 찾지 않아도 된다)
   - main 병합 확인: `test_turn_input_indicator.gd`·`test_rankings.gd`·`test_turn_manager.gd` (#156·#156 후속)와 `test_rules.gd`·`test_timed_jelly.gd` (#155 판정)를 돌린다. 실패는 위 목록 안 (대폭발 8·GAP2 해시 기대)인지만 본다
   - headless 스모크 한 번: 메인 씬을 짧게 띄워 종료 코드 0·`SCRIPT ERROR` 0
5. 커밋 (main 병합 커밋 → 값 커밋) → push (`merge-gap-2`, PR #156). **공유 작업 트리를 `merge-gap-2`에 둔 채 끝낸다** (커밋되지 않은 변경 없음) — 사용자가 에디터에서 바로 해 본다. 다른 브랜치로 옮겨야 할 일이 생기면 회신에 적는다
6. 봇 측정·전체 회귀·캡처·빌드 없음 (주말, B10은 100판을 이미 쟀다)
- 건드리지 말 것: 다른 값·규칙, 그림·소리·안내 (명세에 없는 것 금지, 고리 금지), 해시 상수·테스트 기대 (추가 요구 8), 사용자 저장 파일, `project.godot` 버전·`build/windows/` (빌드 없음), `docs/` (회신 파일 제외)
- 회신 맨 앞에 적을 것: main 병합 충돌을 main 쪽 동작대로 풀지 못한 곳, 병합 뒤 측정 픽스처에 `blocked_direction_tracking_enabled = true`가 빠짐, 돌린 테스트 가운데 목록 밖 실패, 스모크 에러, 공유 트리를 `merge-gap-2`에 두지 못함, 대폭발 레벨을 숫자로 적은 화면 글
- 그 뒤: 사용자가 에디터에서 해 보고 정한다 — B10 채택 → 추가 요구 8 (기본값 테스트·GAP2-B10 해시 상수·대폭발 8에 기대던 테스트, 평일이면 전체 회귀) → Claude 검수 → 병합 (§4 `jelly_blast_min_level` 행·기획서는 그때). 다른 값·GAP1이면 사용자와 다시 정한다. 공유 트리를 main으로 돌리는 것은 그때 지시
- 사용자에게 알릴 것 (Claude): 이 브랜치에서 낸 점수도 같은 `save.cfg` 랭킹·최고점수에 들어간다

**#155 추가 요구 7 결과 — GAP1 유지로 끝남** ([PR #156](https://github.com/jeongmo-dot/gravity_orb/pull/156) `3a6dd34`, 2026-11-22 사용자 "코덱스 내용 확인". 검수는 Claude — Claude 재실행 없음)
- main 병합 `441d45f` (부모 `18513eb`·`d30a346`). Claude diff 대조: 브랜치와 main의 차이는 #155 파일 14개뿐이고, #156·#156 후속 파일 (`TurnInputIndicator.gd`·`Board.gd`·`SaveStore.gd`·`TurnManager.gd`, 테스트 4개)은 main과 같다. `run_jolt_3d_measurement.gd`에 `blocked_direction_tracking_enabled = true` 두 곳 (`_create_fixture()`·`_create_preview_fixture_shell()`)·`--jolt-turn-progress`·턴별 `turn_end_pair`가 다 있다. `docs/`는 회신 파일만 main과 다르다
- 값 커밋 `3a6dd34`: `GameConfig.gd`·`default_config.tres`의 `jelly_blast_min_level` 8 → 10 두 줄 + 회신. 다른 값 그대로 (레벨 차 2·시한 −1·터치 8·공 4·같은 레벨만 false)
- 테스트 (Codex 관측, 고치지 않음): `test_turn_input_indicator` 2/2·`test_rankings` 3/3·`test_turn_manager` 13/13·`test_timed_jelly` 24/24, `test_rules` 19/21 — 실패 2개 (`test_jelly_blast_default_l8_threshold_and_gap_two_absorption_precedence`·`test_jelly_explicit_gap_one_rule_examples`)는 기본 L8·L9 대폭발 기대. headless 스모크 (`--quit-after 300 -- --mode=jelly`) 종료 코드 0·`SCRIPT ERROR` 0
- 추가 요구 8에서 고칠 목록 (Codex 코드 읽기): `test_config.gd` L8 기본값, `test_rules.gd` 위 두 테스트, `test_jelly_regression.gd` `EXPECTED_GAP2_DEFAULT_HASH`. `test_jelly_visuals.gd`·`test_jolt_3d.gd`의 L8 그림 테스트는 8을 직접 넣어 기본값과 무관
- 대폭발 레벨을 숫자로 적은 화면 글 0건 (Codex 검색 — Claude 검색과 같다). 공유 트리 = `merge-gap-2` `3a6dd34`, 깨끗함 (Claude 확인). 맨 앞 경고 0건
- 다음: 사용자가 에디터에서 해 보고 정한다 — B10 채택 → 추가 요구 8 / 다른 값·GAP1 → 다시 정함

**#155 결정 — 지금 그대로 (GAP1), 병합 안 함** (2026-11-22) — **아래 "#155 결정 바뀜"으로 대체됨**
- 사용자 "b10이 뭐였지?" → Claude가 다시 설명 (GAP2는 판이 끝나지 않아 다른 색 대폭발을 L10끼리만 — 지금과 비교 표: 판 길이 203 → 159턴, 대폭발 판당 6.6 → 0.8, 점수 약 28만 → 13만, 실력 차 2.5 → 1.3배. 선택지 채택 / 다른 값 / 지금 (GAP1)으로 되돌리기) → 사용자 **"지금 그대로 유지"** = GAP1
- [PR #156](https://github.com/jeongmo-dot/gravity_orb/pull/156) 병합하지 않고 닫음 (Claude). 브랜치 `merge-gap-2` (끝 `3a6dd34`)는 지우지 않는다 — 측정 도구 보강 (`run_jelly_measurement.ps1` 실제 PID·종료 코드·최대 메모리, `--jolt-turn-progress`, 턴별 `turn_end_pair`)과 시한 쌍 레벨 차 상한 코드 (`jelly_timed_merge_level_gap`)가 거기에만 있다. 필요하면 따로 항목으로 가져온다
- main 그대로: `jelly_merge_level_gap` 1, `jelly_blast_min_level` 8, 새 필드 없음. 공유 트리는 main으로 돌림 (Claude, `git status` 깨끗 확인 뒤)
- §4: `jelly_merge_level_gap` 행을 1로 되돌리고, `jelly_timed_merge_level_gap` 행은 main에 없는 필드로 표시
- 측정 결과 (GAP2 B8·T9·T10·S5·S6·B9·B10)는 위 기록 그대로 — 다음에 합체 규칙을 바꿀 때 참고

**#155 결정 바뀜 — 레벨 차 2 유지, 판당 대폭발 수를 먼저 본다** (2026-11-22)
- 사용자 **"오래가는 것보다 한 판하는 동안 대폭발을 여러번 볼 수 있는게 중요해"** → Claude가 GAP1 숫자 (자동 D-save 판당 대폭발 6.6, 자동 D-all 0.7 — 터치 소폭발과 대폭발이 같은 L8 재료를 쓴다)와 후보를 냄 → 사용자 **"L2 차이 병합은 유지"**
- 경위 (Claude): 앞의 "지금 그대로 유지"를 GAP1로 읽고 [PR #156](https://github.com/jeongmo-dot/gravity_orb/pull/156)를 닫았다. 사용자 뜻은 레벨 차 2 유지 — PR을 다시 연다. B10 (판당 대폭발 0.8)은 채택하지 않는다
- 새 판단 기준 (사용자): 판 길이보다 **판당 대폭발 수**. 판이 끝나는 것은 조건으로만 본다 (끝나지 않는 판은 안 된다). 앞으로 측정표에는 판당 대폭발·첫 대폭발 턴 (중앙값)·200턴까지 대폭발을 D-save·D-all 둘 다 적는다
- 이미 있는 측정에서 다시 뽑음 (Claude — `artifacts/jelly_physics_autoplay_155_*/seed_*.json`의 `turn_rows[].blast_count`·`first_blast_turn`, 다시 돌리지 않음). 자동 봇 20판, 600턴 상한:

| 설정 | 봇 | 평균 턴 / 미완료 | 판당 대폭발 | 첫 대폭발 (중앙값) | 200턴까지 대폭발 | 터치/판 |
|---|---|---|---:|---:|---:|---:|
| GAP1 (main) | D-save | 203.1 / 0 | 6.60 | 56 | 5.90 | 1.95 |
| GAP1 (main) | D-all | 560.4 / 17 | 0.70 | 186 (12판은 0번) | 0.30 | 63.60 |
| GAP2·대폭발 8·터치 8·시한 1 (측정 1) | D-save | 578.6 / 19 | 36.90 | 42 | 11.20 | 0.15 |
| GAP2·대폭발 8·터치 8·시한 1 (측정 1) | D-all | 586.9 / 20 | 1.25 | 215 (4판은 0번) | 0.50 | 74.10 |
| GAP2·대폭발 8·터치 9 (추가 요구 3) | D-save | 600.0 / 20 | 40.60 | 42.5 | 12.15 | 0.00 |
| GAP2·대폭발 8·터치 9 (추가 요구 3) | D-all | 600.0 / 20 | 33.40 | 42.5 | 10.10 | 13.35 |
| GAP2-S6 (공 6, 추가 요구 4) | D-save | 584.8 / 19 | 53.85 | 44.5 | 15.95 | 0.30 |
| GAP2-B9 (추가 요구 5) | D-save | 483.8 / 10 | 16.65 | 62 | 6.20 | 3.45 |
| GAP2-B9 (추가 요구 5) | D-all | 600.0 / 20 | 0.00 | — (20판 모두 0번) | 0.00 | 80.90 |
| GAP2-B10 (추가 요구 5) | D-save | 159.2 / 0 | 0.80 | 97 (13판은 0번) | 0.70 | 3.20 |

- 읽기 (Claude):
  - GAP2·대폭발 8은 대폭발이 GAP1의 약 두 배 (200턴까지 12 대 6)이고 첫 대폭발도 빠르다 (42 대 56턴)
  - 바로 터치하는 봇은 터치 문턱 8이면 대폭발을 거의 못 본다 (GAP1 0.70·GAP2 1.25/판). 터치 문턱 9면 200턴까지 10번 — 대폭발 재료 (L8)를 터치가 먹지 않는다
  - 문제는 판이 끝나지 않는 것 하나다. GAP2에서는 대폭발이 판을 비우는 주된 길이라, 지금까지 판을 끝낸 방법 (B9·B10)은 모두 대폭발을 줄이는 쪽이었다. 공을 늘리면 (S5·S6) 합체 재료도 늘어 대폭발이 같이 늘었다
- 다음: 대폭발을 줄이지 않고 판을 끝낼 방법을 사용자가 고른다. 고른 뒤 추가 요구 8을 다시 쓴다 — 추가 요구 7에 적은 "B10 채택이면 추가 요구 8 (테스트·해시)"은 쓰지 않는다
- 공유 트리는 main 그대로 (에디터 = GAP1). 브랜치 `merge-gap-2` 끝 `3a6dd34`는 대폭발 10이 기본이라 지금 해 볼 값이 아니다
- 결정: Claude 후보 (바탕은 레벨 차 2·대폭발 8·터치 9) — **A. 들어오는 공을 상한 없이 계속 늘리기** (Claude 추천: 공이 늘수록 대폭발도 늘었다 — 공 4 → 6에서 200턴까지 12.15 → 15.95), B. 한 판을 턴 수로 (예: 200턴), C. 회색 돌 압박 (시한 젤리 더 자주·짧게) → 사용자 **"A로 하고 터치도 L9로 바꿔줘. L9 부터 얼굴 표정이 바뀌는거야?"**
  - 대폭발 문턱은 ~~8로 되돌린다~~ → 표정 결정으로 9 → ~~"폭발 결정"으로 10~~ → **9로 바로잡음** (아래 "규칙 바로잡음") (~~L10끼리만~~ — 문턱은 B10과 같지만 터치 9·공 늘리기와 함께 다시 잰다). 터치 문턱 9는 사용자 결정. 공 상한은 측정 뒤 사용자가 고른다. 값 반영은 추가 요구 9에서 한 번에
  - 얼굴 (Claude 코드 읽기): `><` 얼굴은 **대폭발 문턱**을 따른다 — `Orb3D.gd` 약 243·448행 `_blast_armed = cfg.blast_enabled_for_level(level)` → `JellyOrbArt.face_material_for(color, level, _blast_armed)` (약 225행), 얼굴 크기도 같은 값 (`Orb3D.gd` 약 1131행). 터치 문턱은 얼굴과 무관하다. 대폭발 8·터치 9면 L8은 `><` 얼굴이지만 터치되지 않고, L9부터 터치된다. 색 효과 안내 글 ("보라 L9: 터치하면 …")은 터치 문턱을 읽어 따라간다 (`Hud.gd` 약 1502·1542·1557행, 처음 뜨는 때 `TurnManager.gd` 약 365행). L9를 따로 보이게 할지는 사용자에게 물었다 — 답을 받기 전에는 그림을 바꾸지 않는다
- 표정 결정: 사용자 "폭발이 가능할 때 표정이 바뀌도록 해줘" → Claude가 뜻을 물음 (지금처럼 L8부터 / 터치 가능한 L9부터 / 터질 상대가 있을 때만 / 두 단계 표정) → 사용자 **"L9부터 표정 변화, 터치로 폭발 가능. L9, L10만 대폭발 가능 ( L10 표정 다르게 )"**
  - = **대폭발 문턱 9·터치 문턱 9**. 얼굴은 대폭발 문턱을 따르므로 그림 코드는 바꾸지 않는다 — L9 `><`, L10은 지금의 MAX 얼굴 (`is_max` — `JellyOrbArt.gd` 약 243행, 얼굴 셰이더 약 452행)로 이미 다르다. L8은 보통 얼굴·대폭발 없음·터치 없음
  - 위험 (Claude 추정, 사용자에게 알림): 대폭발과 터치가 같은 L9 재료를 다시 나눠 쓴다 (GAP1에서 둘 다 L8일 때 바로 터치하는 봇 판당 0.70). GAP2-B9 (터치 8)은 자동 D-save 판당 16.65·200턴까지 6.20으로 대폭발 8 (40.60·12.15)의 절반쯤이다. 공을 늘리는 A가 이를 얼마나 메우는지 추가 요구 8에서 본다
- 폭발 결정: 사용자 **"L9 터치는 일반 폭발이고 L10 끼리만 다른 색 닿으면 대폭발 하도록"**·**"그리고 일반 폭발과 대폭발을 구분해서 횟수를 기록해줘"** → Claude가 물음 (L10도 터치되는지 / 횟수를 어디에 적을지) → 사용자 **"L10도 터치 됨"**·**"측정표에만"**
  - ~~= **대폭발 문턱 10·터치 문턱 9**~~ — **Claude가 잘못 읽음** (아래 "규칙 바로잡음": 사용자 뜻은 대폭발 L9·L10). 위 표정 결정의 "대폭발 9"를 바꾼다. 레벨별: L8 이하 — 보통 얼굴·대폭발 없음·터치 없음 / L9 — `><` 얼굴·대폭발 없음·터치 (일반 폭발 = 소폭발) / L10 — MAX 얼굴·다른 색 L10과 닿으면 대폭발·터치 (일반 폭발)
  - 얼굴: L9 `><`·L10 MAX 얼굴은 그대로 원한다. 지금 코드는 얼굴이 대폭발 문턱만 따라서 대폭발 10이면 L9가 보통 얼굴이 된다 → **얼굴 규칙을 바꾼다 (추가 요구 9)**: `><` 얼굴·큰 얼굴 = 폭발할 수 있는 레벨 (터치 문턱 이상 **또는** 대폭발 문턱 이상)이고 L10 아래. L10은 MAX 얼굴 그대로. `_blast_armed`·`is_blast_armed()` (대폭발 판정 뜻)는 바꾸지 않고 얼굴용 값을 따로 둔다
  - 횟수: 게임 화면 (결과 창·HUD)은 그대로. 봇 측정표에만 판당 일반 폭발 (터치 — L9·L10 나눠서)과 대폭발을 나란히 적는다. 원시 결과의 `blast_count`는 대폭발만, `tap_blast_count`는 일반 폭발만 센다 (Claude 확인 — GAP1 자동 D-all 턴별 `blast_count` 합 0.70 = 요약 대폭발, 터치 63.60은 따로)
  - 위험 (Claude 추정, 사용자에게 알림): 대폭발 10은 공 4·터치 8에서 판당 0.80 (자동 D-save 20판 중 13판 0번, GAP2-B10). 터치 9면 L8이 터치로 빠지지 않아 L10까지 갈 재료는 늘지만, L10도 터치되므로 바로 터치하는 봇은 대폭발이 거의 없을 수 있다. 공 늘리기 (A)로 L10이 얼마나 자주 생기는지가 핵심

**추가 요구 8 — 들어오는 공 계속 늘리기 측정 (A)** (2026-11-22 표정·폭발 결정 뒤 고침 — 대폭발 8 → 9 → **10**, GAP2-A4 추가, 일반 폭발·대폭발 나눠 적기. 같은 브랜치 `merge-gap-2`·같은 PR, 브랜치 끝 `3a6dd34`에서. 게임 코드·설정·해시 변경 없음 — 인자로만. 측정 집계 보강은 된다):
1. 바탕 (모든 이름): 레벨 차 2·시한 −1 (브랜치 기본), **`-JellyBlastMinLevel 10 -JellyTapBlastMinLevel 9`** (대폭발 10은 브랜치 기본과 같지만 두 래퍼의 `$JellyBlastMinLevel` 기본이 8이라 꼭 넘긴다). `spawn_count_per_turn` 1·`spawn_count_ramp_turns` 10 그대로 (1~10턴 1개, 10턴마다 +1)
2. 이름 네 개:
   - **GAP2-A4**: `-SpawnCountMax 4` (지금 기본 — 31턴부터 4개). 대폭발 10·터치 9 바탕은 잰 적이 없어 기준 줄로 잰다
   - **GAP2-A8**: `-SpawnCountMax 8` (71턴부터 8개)
   - **GAP2-A10**: `-SpawnCountMax 10` (91턴부터 10개)
   - **GAP2-A0**: `-SpawnCountMax 0` = 상한 없음 (`GameConfig.spawn_count_for_turn()`은 0 이하면 상한을 두지 않는다 — 191~200턴 20개). 측정 스크립트는 0을 받는다 (`run_jolt_3d_measurement.gd` 약 2245행 `maxi(…, 0)`)
   - 참고 줄 (다시 재지 않음): GAP2-B10 (추가 요구 6 100판 — 대폭발 10·터치 8·공 4), GAP2-T9 (추가 요구 3 — 대폭발 8·터치 9·공 4)
3. 조건: 측정 1과 같다 — 다섯 봇 (자동 D-save·자동 D-all·R D-save·L-합체 D-save·L-합체 D-all) × 20판, 600턴 상한
4. 표 (참고 줄 GAP2-B10·GAP2-T9를 옆에): 봇별 평균 턴 / 미완료, 끝난 판 평균 턴, **판당 대폭발**, **판당 일반 폭발 (터치 — L9·L10 나눠서, `tap_blast_count_by_level`)**, **첫 대폭발 턴 중앙값 (대폭발 0번인 판 수)**, **200턴까지 대폭발 (판 평균)**, 판당 L10 생성, 평균 점수, 시한 성공률·돌/판, 판당 L8 이상, 게임 오버 때 한 턴 공 수 평균, 최대 동시 공 수·턴 물리 ms 최대, 판 밖 이탈·최대 관통. 각 요약의 실제 `spawn_count_max`·대폭발 문턱·터치 문턱·레벨 차·시한 상한도 적는다
   - 첫 대폭발·200턴까지 대폭발은 판별 원시 결과 (`first_blast_turn`·`turn_rows[].blast_count`)에서 센다. 집계기에 넣어도 되고 따로 세어도 된다 (어떻게 셌는지 회신에). R·L-합체 원시 결과에 턴별 기록이 없으면 그렇게 적는다
   - 참고 줄 자동 봇 값은 Claude가 뽑은 숫자를 쓴다 (위 "#155 결정 바뀜" 표 — GAP2-B10 D-save 0.80 / 97 (13판 0번) / 0.70·D-all 0.00, GAP2-T9 D-save 40.60 / 42.5 / 12.15·D-all 33.40 / 42.5 / 10.10). R·L-합체는 Codex가 같은 방법으로 센다
5. **판단 기준** (Claude가 미리 정함): D-save 세 봇 (자동·R·L-합체)이 **모두 미완료 ≤ 1판**인 이름 가운데 **자동 D-save 판당 대폭발**이 가장 많은 것. 판 길이 범위는 보지 않는다 (사용자 기준 — 판당 대폭발). D-all 두 봇의 미완료·판당 대폭발도 같이 적는다 (바로 터치하는 봇도 대폭발을 보는지). 일반 폭발 수는 기준에 넣지 않고 나란히 적는다. 판 밖 이탈 0·최대 관통 30px 아래. 고르는 것은 사용자
6. 테스트: 게임 코드를 바꾸지 않으므로 없음. 측정 집계기를 고치면 그 도구의 테스트가 있을 때 그것만
- 위험 (Claude 추정): 대폭발 10은 공 4에서 판이 끝났지만 (GAP2-B10 D-save 미완료 0) 대폭발이 판당 0.80이었다 — 공을 늘려 L10이 충분히 생기는지가 핵심. L10도 터치되므로 바로 터치하는 D-all 봇은 대폭발이 거의 없을 수 있다. A0은 후반에 한 턴 공이 너무 많아 입구가 막혀 갑자기 끝날 수 있다 — 게임 오버 때 한 턴 공 수로 본다. 공이 많아 턴 시간·물리 부하·관통이 늘 수 있다 (S6에서 28.67px)
- 시작: #157 PR을 올린 뒤 (평일 측정). 공유 트리를 이 브랜치로 바꾸면 회신에 적는다
- 회신 맨 앞에 적을 것: 판 밖 이탈 1건 이상, 최대 관통 30px 이상, 요약의 실제 값이 지정과 다름 (특히 0이 상한 없음으로 들어가지 않음), 결과 없이 끝난 판

**추가 요구 8 결과** (`merge-gap-2` `16b93bf`, 2026-11-23 Codex 회신 — 400/400판, 판 밖 이탈 0, 실제 설정 불일치 0, 결과 없는 판 0. Claude 재실행 없음. 대폭발 10·터치 9):

| 이름 (공 상한) | 자동 D-save 평균 턴 / 미완료 | 대폭발/판 | 200턴까지 | L10 생성/판 | 자동 D-all 대폭발/판 | D-save 세 봇 미완료 |
|---|---:|---:|---:|---:|---:|---|
| GAP2-A4 (4) | 178.25 / 0 | 0.85 | 0.85 | 2.70 | 0.00 (600턴, 20판 안 끝남) | 0 / 0 / 1 |
| GAP2-A8 (8) | 103.85 / 0 | 0.00 | 0.00 | 0.55 | 0.00 | 0 / 0 / 0 |
| GAP2-A10 (10) | 97.20 / 0 | 0.05 | 0.05 | 0.60 | 0.00 | 0 / 0 / 0 |
| GAP2-A0 (없음) | 97.30 / 0 | 0.05 | 0.05 | 0.65 | 0.00 | 0 / 0 / 0 |

- 판정 (Claude): **채택할 이름 없음**. 기준 ("미완료 ≤ 1판 가운데 자동 D-save 판당 대폭발 최다")은 A4 (0.85)를 고르지만, 사용자 목표 (한 판에 대폭발 여러 번)에 한참 못 미친다. A4는 L-합체 D-all 최대 관통 38.33px (시드 2·턴 337)·32.58px로 30px도 넘었다
- 원인 (Claude 해석): 공을 늘리면 판이 약 100턴에 끝나 L10까지 크지 못한다 (자동 D-save L10 2.70 → 0.55~0.65/판). 대폭발 L10은 다른 색 L10 둘이 닿아야 해서 더 드물다
- 관통: 30px 넘은 판은 대폭발 10 바탕의 L-합체 봇에서만 나왔다 (A4 D-all 38.33·32.58, 참고 GAP2-B10 D-save 36.42). A8·A10·A0은 28.64·27.96·25.14
- 집계기 보강 (Codex): 두 래퍼에 첫 대폭발 중앙값·0회 판·200턴까지 대폭발·L10 생성·끝난 판 평균·게임 오버 공 수·최대 공/물리 ms, `tests/tools/run_spawn_ramp_balance.ps1` (실제 설정이 다르면 멈춤)

**규칙 바로잡음** (2026-11-23): Claude가 결과를 알리며 다음 측정을 물음 → 사용자 **"l9와 l10도"**·**"l9와 l10도 대폭발 하게 해달라고 했는데 무슨말이야?"**
- 사용자 뜻은 처음 표정 답 ("L9부터 표정 변화, 터치로 폭발 가능. L9, L10만 대폭발 가능 ( L10 표정 다르게 )") 그대로다. Claude가 그 뒤의 "L10 끼리만 다른 색 닿으면 대폭발"을 "대폭발은 L10끼리만"으로 잘못 읽어 추가 요구 8을 대폭발 10으로 고쳤다
- 규칙: ~~대폭발 문턱 9·터치 문턱 9~~ (Claude가 표를 보이고 물음 → 사용자 "그렇게 해줘" → 곧이어 **"아니 잠깐만 l9와 l9가 만나면 일반 폭발이지, 둘 중 하나는 l10 이어야지"** → Claude가 다른 색 L9+L9를 물음 (닿아도 안 터짐 / 닿으면 일반 폭발) → **"닿아도 안 터짐"**)
  - = **대폭발은 다른 색 두 공이 모두 L9 이상이고 그중 하나가 L10일 때** (L9+L10·L10+L10). L9+L9는 닿아도 아무 일 없다. 터치 문턱 9. 레벨 차 2·시한 −1 그대로
  - 설정으로는 대폭발 문턱 9 + **새 짝 조건 "짝 중 높은 쪽이 L10 이상"** (지금 코드는 "두 공 다 문턱 이상"만 있다 — 아래 추가 요구 8-2에서 넣는다)

| 레벨 | 얼굴 | 터치 | 다른 색과 닿으면 |
|---|---|---|---|
| L8 이하 | 보통 | 없음 | 없음 |
| L9 | `><` | 일반 폭발 | 상대가 L10이면 대폭발 (L9끼리는 아무 일 없음) |
| L10 | MAX | 일반 폭발 | 상대가 L9·L10이면 대폭발 |

- 얼굴은 대폭발 문턱을 따르므로 대폭발 문턱 9면 지금 코드 그대로 L9 `><`·L10 MAX다 — **얼굴 규칙 변경은 필요 없다** (아래 추가 요구 9의 얼굴 규칙 줄은 취소). 새 짝 조건은 얼굴과 무관하다

**추가 요구 8-2 — 대폭발 짝 조건 (한쪽 L10) + 공 늘리기 다시 측정** (2026-11-23 다시 씀 — 처음 쓴 "대폭발 9·터치 9만"은 L9+L9도 대폭발이라 취소. 같은 브랜치 `merge-gap-2`·같은 [PR #156](https://github.com/jeongmo-dot/gravity_orb/pull/156), 브랜치 끝 `16b93bf`에서. 규칙으로 밸런스를 바꾸는 측정이라 여러 판 봇 플레이 허용. 평일 — 전체 회귀):
1. **새 설정 — 짝 조건** (Codex가 `GameConfig` 새 필드로. 이름 예: `jelly_blast_pair_top_min_level`):
   - 뜻: 다른 색 대폭발 짝에서 **높은 쪽 레벨이 이 값 이상**이어야 한다. **0이면 끔** (지금과 같다)
   - 판정은 `GameConfig.jelly_blast_enabled_for_pair()` 한 곳에 넣는다: 지금 조건 (두 공 다 대폭발 문턱 이상, `jelly_blast_requires_same_level`) + `max(level_a, level_b) >= 새 값` (새 값 > 0일 때만)
   - JELLY 대폭발 판정 경로가 모두 이 함수를 쓰는지 확인한다 (`ReactionRules.gd` 약 77·139행, `CollisionResolver.gd` 약 962행). 근접 훑기 그룹 나누기 (`CollisionResolver.gd` 약 1359행 `active_blast_min_level()`)는 후보만 고르므로 문턱 그대로 둬도 된다 — 다르게 판단하면 회신에
   - **봇** (자동·R·L-합체)이 대폭발 짝을 찾거나 아껴 둘 공을 고를 때 쓰는 판정도 이 조건을 따르는지 확인한다. 따르지 않으면 맞추고, 확인한 곳을 회신에 적는다
   - `default_config.tres` 기본은 **0** — 브랜치 기본 동작·해시 상수 (20종 + GAP2) 그대로
   - 얼굴·`is_blast_armed()`·NEXT 미리보기 깜빡임 (`Hud.gd` 약 717행)은 대폭발 문턱만 따른다 — 바꾸지 않는다
2. 측정 인자: 두 래퍼와 `run_spawn_ramp_balance.ps1`에 새 값을 넘기는 인자 (예: `-JellyBlastPairTopMinLevel`, 기본 −1 = 넘기지 않음). 요약에 실제 값을 적는다
3. 바탕 (모든 이름): 추가 요구 8과 같고 인자만 **`-JellyBlastMinLevel 9 -JellyBlastPairTopMinLevel 10 -JellyTapBlastMinLevel 9`**
4. 이름 네 개 — 추가 요구 8과 같은 공 상한: **GAP2-P4** (`-SpawnCountMax 4`), **GAP2-P8** (8), **GAP2-P10** (10), **GAP2-P0** (0 = 상한 없음)
   - 참고 줄 (다시 재지 않음, 같은 집계기로): GAP2-A4 (추가 요구 8 — 대폭발 L10끼리·터치 9·공 4), GAP2-B9 (추가 요구 5 — 대폭발 9·터치 8·공 4), GAP2-T9 (대폭발 8·터치 9·공 4)
5. 조건·표·집계: 추가 요구 8의 3·4와 같다 (다섯 봇 × 20판, 600턴). 표에 **판당 L9 생성**과 **대폭발 짝 레벨 (L9+L10 / L10+L10 횟수)**을 넣는다
6. 판단 기준 (Claude가 미리 정함): D-save 세 봇이 **모두 미완료 ≤ 1판**인 이름 가운데 **자동 D-save 판당 대폭발**이 가장 많은 것. 판 밖 이탈 0·최대 관통 30px 아래. D-all 두 봇의 판당 대폭발·일반 폭발도 나란히 적는다. 고르는 것은 사용자
   - 미완료 ≤ 1판인 이름이 하나도 없으면 그렇게 적고, 이름마다 미완료 수·판당 대폭발을 나란히 적는다
7. 테스트:
   - 짝 조건 (문턱 9·새 값 10): L9+L9 false, L9+L10·L10+L9·L10+L10 true, L8+L10 false. 새 값 0이면 L9+L9 true (지금과 같음). `jelly_blast_requires_same_level` true + 새 값 10이면 L10+L10만 true
   - 판정 경로가 같은 결과인지 (다른 색 L9+L9가 닿아도 대폭발 없음, L9+L10은 대폭발) 장면·규칙 테스트 하나
   - 기본값 0 테스트, 해시 상수 그대로, 전체 회귀 (평일)
- 위험 (Claude 추정, 사용자에게 알림): 대폭발마다 L10이 하나는 있어야 하므로 판당 대폭발은 L10 생성 수를 넘기 어렵다. 추가 요구 8에서 자동 D-save L10 생성은 공 4에서 판당 2.70, 공 8 이상에서 0.55~0.65였다 — 이 규칙이면 판당 대폭발이 많아야 2~3번일 수 있다
- 회신 맨 앞에 적을 것: 해시 상수가 바뀜, 새 조건을 따르지 않는 판정 경로·봇이 남음, 판 밖 이탈 1건 이상, 최대 관통 30px 이상, 요약의 실제 값이 지정과 다름, 결과 없이 끝난 판
- 공유 트리: #157 (`ui-b-hud`)과 같은 트리를 쓰므로 바꾸면 회신에 적는다

- 그 뒤 (2026-11-23 바로잡음 — 추가 요구 8-2 뒤): 사용자가 공 상한을 고르면 추가 요구 9 — 기본값 반영 (**대폭발 10 → 9**·**새 짝 조건 0 → 10**·터치 8 → 9·`spawn_count_max` 4 → 고른 값), ~~얼굴 규칙~~ (대폭발 9면 필요 없음 — 위 "규칙 바로잡음"), 기본값 테스트·GAP2 기본 해시·대폭발 8/터치 8 기대 테스트 (`test_jelly_visuals.gd` 약 137~140행 L8 armed 기대 포함), L8 보통·L9 `><`·L10 MAX 얼굴 캡처 한 장, 평일이면 전체 회귀 → Claude 검수 → 병합 (§4 행·기획서는 그때)

**추가 요구 8-2 결과** (`merge-gap-2` `fe95b90`, 2026-11-23 Codex 회신 — 400/400판, 판 밖 이탈 0, 실제 설정 불일치 0, 결과 없는 판 0. Claude 재실행 없음 — 회신과 집계 JSON `artifacts/measurements/spawn_ramp_pair_balance.json`을 읽음. 대폭발 9·짝 조건 10·터치 9):

| 이름 (공 상한) | 자동 D-save 평균 턴 / 미완료 | 대폭발/판 | 200턴까지 | 첫 대폭발 중앙값 (0번 판) | L9 / L10 생성/판 | 짝 L9+L10 / L10+L10 | D-save 세 봇 미완료 (자동·R·L-합체) | R·L-합체 D-save 대폭발/판 | 자동 D-all 대폭발/판 | 최대 관통 px |
|---|---:|---:|---:|---:|---:|---:|---|---:|---:|---:|
| GAP2-P4 (4) | 380.95 / 3 | **8.05** | 3.70 | 88.5 (2) | 21.10 / 9.45 | 7.60 / 0.45 | 3 / 0 / **12** | 2.05 / 11.85 | 0.30 (20판 안 끝남) | **38.67** (L-합체 D-save)·38.33 (L-합체 D-all) |
| GAP2-P8 (8) | 103.0 / 0 | 0.30 | 0.30 | 82.5 (16) | 3.10 / 0.45 | 0.30 / 0 | 0 / 0 / 0 | 0.05 / 1.40 | 0.25 | 23.76 |
| GAP2-P10 (10) | 99.6 / 0 | 0.40 | 0.40 | 83 (15) | 3.35 / 0.60 | 0.40 / 0 | 0 / 0 / 0 | 0.05 / 1.50 | 0.20 | 27.95 |
| GAP2-P0 (없음) | 98.4 / 0 | 0.40 | 0.40 | 83 (15) | 3.30 / 0.55 | 0.40 / 0 | 0 / 0 / 0 | 0.05 / 1.50 | 0.20 | 25.14 |
| 참고 GAP2-A4 (4, 대폭발 L10끼리) | 178.25 / 0 | 0.85 | 0.85 | 116 (9) | 5.55 / 2.70 | — | 0 / 0 / 1 | 0.30 / 3.25 | 0.00 | 38.33 |

- 판정 (Claude): 기준 ("D-save 세 봇 미완료 ≤ 1판 가운데 자동 D-save 판당 대폭발 최다")은 P10·P0 (0.40 동률)을 고르지만, 판당 0.4는 사용자 목표 (한 판에 대폭발 여러 번)에 못 미친다 → **기준만으로 채택할 이름 없음**. 사용자에게 결과를 알리고 다음 방향을 묻는다
- P4만 대폭발이 여러 번 난다 (자동 D-save 8.05·L-합체 D-save 11.85, 거의 L9+L10). 그러나 판이 길다 — 자동 D-save 끝난 판 평균 342턴, 600턴 안에 안 끝난 판 자동 3/20·L-합체 12/20. L-합체 최대 관통 38.67px로 30px를 넘었다
- 원인 (Claude 해석): 공 4에서는 대폭발이 판을 비워 판이 길어지고, 공 8 이상에서는 첫 L10이 생길 무렵 (첫 대폭발 중앙값 약 83턴) 판이 약 100턴에 끝난다 — 공 상한 4와 8 사이에 절벽이 있다. 같은 공 4에서 대폭발 L10끼리 (A4) 0.85 → 짝 조건 (P4) 8.05로, 짝 조건 자체는 대폭발을 크게 살린다
- 바로 터치하는 D-all 봇은 모든 이름에서 판당 대폭발 0.05~0.75 (L9를 바로 터치하므로 L10까지 가지 않는다)
- 코드 (Claude diff 확인): `jelly_blast_pair_top_min_level` (기본 0) — `jelly_blast_enabled_for_pair()`에서 두 공 문턱 검사 뒤 `max(level_a, level_b) >= 값` (0 이하면 끔). 판정 경로 `ReactionRules.gd` 77·139행·`CollisionResolver.gd` 962행이 모두 이 함수를 쓴다. 1359행 근접 훑기는 문턱만 (명세대로). 봇은 `ReactionRules.classify()` 결과를 따른다 (Codex). 테스트: 짝 조건 예시 (`test_rules.gd`), Jolt 접촉 경로 L9+L9 반응 0·L9+L10 BLAST 1 (`test_jolt_3d.gd`), 기본 0 (`test_config.gd`). 회귀 383/383·4/4·5/5 (Codex 관측)
- 해시: 명세는 "해시 그대로"였지만 Codex가 기본 해시 12개 (`test_jelly_regression.gd`)·L8 기대 테스트 2개 (`test_rules.gd`)·`test_config` 기본값 기대를 브랜치 기본 (대폭발 10 — 추가 요구 7에서 일부러 남긴 실패)에 맞췄다. 명세가 "전체 회귀 통과"와 "해시 그대로"를 함께 요구해 서로 어긋났다 (Claude 명세 잘못). 회신 맨 앞이 아니라 Done-when에 적혔다. 새 필드 0은 코드상 지금과 같다. 추가 요구 9에서 기본값을 바꾸며 다시 맞추므로 받아들인다
- 참고 줄 GAP2-B9는 새 집계기에서 대폭발 0·0번 판 0으로 나왔다 (추가 요구 5 회신은 자동 D-save 16.65). 옛 원시 결과를 새 집계기가 제대로 읽지 못한 것으로 보고 쓰지 않는다
- 회신 표에는 평균 턴·첫 대폭발·200턴까지·L10 생성·터치 수가 빠졌다 (명세 5 — 추가 요구 8과 같은 표). 집계 JSON에 있어 Claude가 읽었다
- 다음: 사용자에게 물음 — 공 상한 5·6 더 재기 / P4를 에디터에서 직접 해 보기 / P10·P0 고르기. #158은 사용자 순서 ("157과 155 로 추가요구 8 먼저 진행한 다음에 나머지 진행하자")대로 이제 시작한다

**사용자 결정 — 일반 폭발 흐름** (2026-11-23, 추가 요구 8-2 결과를 보고 — Claude가 세 가지를 물음: 공 상한 5·6 더 재기 / P4 직접 해 보기 / P10·P0 고르기): 사용자 **"1번으로 하면서 일반 폭발이 자주 나오는 흐름을 보고 싶어 대폭발은 많이 나오지 않아도 돼. 기대할 수 있는 정도면 된다고 봐."**
- 우선순위 바뀜: ~~한 판에 대폭발 여러 번~~ (2026-11-22 "오래가는 것보다 한 판하는 동안 대폭발을 여러번 볼 수 있는게 중요해") → **일반 폭발 (터치)이 자주 나오고, 대폭발은 노리면 기대할 수 있는 정도**. 판이 끝나야 하는 것은 그대로
- 1번 = 공 상한 5·6 더 재기 → 아래 추가 요구 8-3
- 열린 결정 (사용자 2026-11-23 "이제 재미에서 점수를 쌓는 재미를 줄지 스테이지 목표를 주고 다음 스테이지를 노리는 방식으로 할지 정해야 할 것 같아"): 점수 쌓기 / 스테이지 목표. 정해지면 판이 끝나는 조건이 바뀔 수 있다 (스테이지면 목표·턴 제한으로 끝남)

**추가 요구 8-3 — 공 상한 5·6 + 일반 폭발 흐름** (2026-11-23. 같은 브랜치 `merge-gap-2`·같은 [PR #156](https://github.com/jeongmo-dot/gravity_orb/pull/156), 브랜치 끝 `fe95b90`에서. 규칙으로 밸런스를 바꾸는 측정이라 여러 판 봇 플레이 허용 — 200판. 평일 측정):
1. **측정 도구** (게임 코드 아님): 턴별 기록 `turn_rows`에 그 턴의 일반 폭발 수 (예: `tap_blast_count`)를 더한다 — 자동 플레이·전략 봇 원시 결과 둘 다. 지금 턴별 기록에는 대폭발 (`blast_count`)만 있다 (Claude가 8-2 원시 결과 `jelly_physics_autoplay_155_gap2_p10_auto_all/seed_101.json`에서 확인). 집계기에 아래 4의 흐름 칸을 더한다
2. 바탕: 추가 요구 8-2와 같다 — `-JellyBlastMinLevel 9 -JellyBlastPairTopMinLevel 10 -JellyTapBlastMinLevel 9`, 레벨 차 2·시한 −1, `spawn_count_per_turn` 1·`spawn_count_ramp_turns` 10, 다섯 봇 (자동 D-save·자동 D-all·R D-save·L-합체 D-save·L-합체 D-all) × 20판, 600턴
3. 이름 두 개: **GAP2-P5** (`-SpawnCountMax 5` — 41턴부터 5개), **GAP2-P6** (`-SpawnCountMax 6` — 51턴부터 6개)
   - 참고 줄 (다시 재지 않음, 같은 집계기로): GAP2-P4·P8·P10·P0 (추가 요구 8-2)
4. 표 (회신에 칸을 모두 적는다 — 8-2 회신에서 빠졌던 칸 포함):
   - 8-2 칸: 봇별 평균 턴 / 미완료, 끝난 판 평균 턴, 판당 대폭발, 대폭발 0번 판 수, 첫 대폭발 턴 중앙값, 200턴까지 대폭발, 판당 L9·L10 생성, 대폭발 짝 L9+L10 / L10+L10, 게임 오버 때 한 턴 공 수, 평균 점수, 판 밖 이탈·최대 관통. 각 요약의 실제 설정값
   - **일반 폭발 흐름 (새 칸)**: 판당 일반 폭발 (L9·L10 나눠서), **100턴당 일반 폭발**, 첫 일반 폭발 턴 중앙값, 일반 폭발 사이 간격 중앙값 (턴), 일반 폭발 없이 지나간 가장 긴 구간 (판 평균, 턴)
   - 흐름 칸 가운데 턴별 기록이 필요한 것 (첫 일반 폭발·간격·가장 긴 구간)은 P5·P6만. 참고 줄은 100턴당만 (판당 일반 폭발 ÷ 평균 턴 × 100)
5. **판단 기준** (Claude가 정함 — 위 사용자 결정에 맞춰 바꿈):
   1. 판이 끝남: D-save 세 봇이 **모두 미완료 ≤ 1판** (그대로)
   2. 대폭발 기대: **L-합체 D-save 대폭발 0번 판 ≤ 5/20** — 대폭발을 노리고 키우는 봇이 네 판 중 세 판은 한 번 이상 본다. 자동 D-save도 나란히 적는다
   3. 1·2를 만족하는 이름 가운데 **D-all 두 봇 (자동·L-합체)의 100턴당 일반 폭발 평균**이 가장 많은 것
   4. 판 밖 이탈 0·최대 관통 30px 아래
   - 참고 줄까지 같은 기준으로 견준다. Claude가 8-2 집계로 미리 대 본 값: P4 아님 (D-save 미완료 3/0/12·관통 38.67), P8 아님 (L-합체 대폭발 0번 판 6), **P10 맞음** (L-합체 0번 판 4·D-all 100턴당 12.96·18.03 → 평균 15.5), P0 맞음 (0번 판 4·11.52·14.29 → 12.9)
   - 고르는 것은 사용자
6. 테스트: 게임 코드를 바꾸지 않으므로 전체 회귀 없음. 측정 도구를 고쳤으므로 스모크 1판씩 (자동 플레이·전략 봇)으로 새 칸이 원시 결과·요약에 있는지 본다. 측정 도구 테스트가 있으면 그것만
- 위험 (Claude 추정): P4는 D-all 두 봇이 600턴 안에 한 판도 끝나지 않았다 (20/20). P5·P6도 D-all이 끝나지 않으면 "일반 폭발을 바로 쓰는 사람에게는 판이 안 끝난다"는 뜻이다 — 사용자에게 알린다
- 회신 맨 앞에 적을 것: 판 밖 이탈 1건 이상, 최대 관통 30px 이상, 요약의 실제 값이 지정과 다름, 결과 없이 끝난 판, D-all 두 봇 가운데 미완료 6판 이상
- 시작: **#158 PR을 올린 뒤** (공유 트리를 함께 쓴다). 공유 트리를 이 브랜치로 바꾸면 회신에 적는다
- 그 뒤: 사용자가 공 상한을 고르면 추가 요구 9 (기본값 대폭발 9·짝 조건 10·터치 9·공 상한)

**추가 요구 8-3 결과** (회신 `53d74dd`, 2026-11-23. 검수는 Claude — 회신·측정 도구 diff·집계 JSON `artifacts/measurements/spawn_ramp_pair_flow_balance.json`을 읽음, Claude 재실행 없음):
- 회신 맨 앞 경고: D-all 미완료 6판 이상 — P5 자동 19/20·L-합체 20/20, P6 자동 14/20·L-합체 20/20. P5 최대 관통 33.03px (R D-save). 판 밖 이탈 0·설정 불일치 0·결과 없는 판 0 (Codex 관측)
- 도구 (Claude diff 확인): `run_jolt_3d_measurement.gd`에 `_turn_tap_blast_count` — `_record_shock_event()`에서 일반 폭발마다 더하고 턴 행 `tap_blast_count`로 남긴다. 두 집계기에 `Get-TapBlastFlowSummary` (첫 일반 폭발·간격 중앙값·가장 긴 공백)와 `tap_blasts_per_100_turns`. 공 상한 집계기는 기준 1·2·4로 거르고 3으로 순위를 매기며, 참고 줄은 8-2 보고서에서 판당 일반 폭발 ÷ 평균 턴 × 100. 보고서 이름을 `spawn_ramp_pair_flow_balance.json`으로 바꿔 8-2 보고서를 남겼다. 전략 래퍼의 `Process` 핸들 `Dispose()`. 게임 코드·기본값·해시 그대로. 턴 행 67,382개 모두 새 칸, 턴 합계 7,557 = 판 합계 7,557 (Codex 관측)
- 간격은 한 턴에 여러 번이면 0턴도 센다 (명세에 정하지 않음 — Codex가 적음). 받아들인다

| 이름 | D-save 세 봇 미완료 (자동·R·L-합체) | L-합체 D-save 대폭발/판 (0번 판) | D-all 미완료 (자동 / L-합체) | D-all 평균 턴 (자동 / L-합체) | D-all 100턴당 일반 폭발 (자동 · L-합체 → 평균) | 최대 관통 px | 기준 |
|---|---|---:|---:|---:|---:|---:|---|
| GAP2-P4 | 3 / 0 / 12 | 11.85 (3) | 20 / 20 | 600 / 600 | 12.72 · 12.59 → 12.66 | 38.67 | 아님 (1·4) |
| GAP2-P5 | 0 / 0 / 4 | 9.45 (3) | 19 / 20 | 581.3 / 600 | 14.37 · 15.05 → 14.71 | 33.03 | 아님 (1·4) |
| **GAP2-P6** | 0 / 0 / 0 | 3.85 (5) | **14 / 20** | 518.8 / 600 | 16.30 · 17.13 → **16.72** | 29.50 | **맞음 — 1위** |
| GAP2-P8 | 0 / 0 / 0 | 1.40 (6) | 2 / 10 | 249.2 / 426.2 | 16.03 · 19.09 → 17.56 | 23.76 | 아님 (2) |
| GAP2-P10 | 0 / 0 / 0 | 1.50 (4) | 0 / 0 | 143.9 / 220.8 | 12.96 · 18.03 → 15.50 | 27.95 | 맞음 |
| GAP2-P0 | 0 / 0 / 0 | 1.50 (4) | 0 / 0 | 121.6 / 138.6 | 11.52 · 14.29 → 12.90 | 25.14 | 맞음 |

- P4·P8·P10·P0은 추가 요구 8-2 측정 (다시 재지 않음). D-all 평균 턴은 미완료 판을 600턴으로 센 평균
- 판정 (Claude): 기준은 **P6**을 고른다 (1·2·4 통과, D-all 100턴당 16.72 — P10 15.50·P0 12.90보다 많다). 다만 2 (0번 판 5/20)와 4 (29.50px)는 경계에 붙어 있다
- 기준이 놓친 것 (Claude 명세 빈틈): 기준 1은 D-save 세 봇만 봤다. "일반 폭발 자주"에 가장 가까운 플레이는 바로 터치하는 D-all인데, P6에서 D-all은 600턴 안에 자동 14/20·L-합체 20/20이 끝나지 않는다 — 사용자 조건 "판이 끝나야 한다"에 어긋난다 (8-3 명세 "위험"에 적은 것이 그대로 나옴). 다섯 봇이 모두 끝나는 이름은 P10·P0뿐
- P6과 P10의 차이: 일반 폭발 100턴당 16.72 대 15.50 (+8%)으로 작다. 크게 다른 것은 (1) D-all 판이 끝나는가 (P10은 144·221턴에 모두 끝남, P6은 거의 안 끝남), (2) 대폭발을 노리는 봇 (L-합체 D-save) 판당 대폭발 3.85 대 1.50
- 흐름 (P5·P6 D-all): 첫 일반 폭발 중앙값 55.5~59턴, 그 뒤 간격 중앙값 3~4턴, 가장 긴 공백 판 평균 56~57.5턴 — 가장 긴 공백은 판 시작부터 첫 L9가 생길 때까지다. 공 수는 50턴까지 P6·P8·P10·P0이 같으므로 (P5만 41턴부터 5) 첫 일반 폭발 시점은 공 상한으로 앞당겨지지 않는다 (Claude 해석). D-save 봇은 급할 때만 터치해 100턴당 0.9~2.5
- 다음: 사용자에게 물음 — P10 (Claude 추천: 다섯 봇이 모두 끝남, 일반 폭발 거의 같음) / P6 (기준 1위, 노리면 대폭발 더 많음, 바로 터치하면 판이 거의 안 끝남). 점수 쌓기·스테이지 결정과 얽힌다 — 스테이지 (목표·턴 제한으로 끝남)라면 P6의 안 끝나는 문제는 작아진다. 사용자가 고르면 추가 요구 9

**사용자 결정 — 공 상한 6** (2026-11-24, 추가 요구 8-3 결과를 보고 — Claude가 P10 (추천: 다섯 봇 모두 판이 끝남)·P6 (기준 1위, 노리면 대폭발 더 많음, 바로 터치하면 판이 거의 안 끝남)을 표로 보이고 물음): 사용자 **"p6"**
- `spawn_count_max` 4 → **6** (51턴부터 한 턴 6개). 바로 터치하는 플레이에서 판이 길어지는 것 (D-all 600턴 안에 자동 14/20·L-합체 20/20 미완료)을 보고 골랐다. 대신 노리는 플레이는 대폭발을 더 본다 (L-합체 D-save 판당 3.85)
- 판 길이는 플레이에서 본다. 점수 쌓기·스테이지 결정이 나면 판이 끝나는 조건과 함께 다시 본다

**추가 요구 9 — 기본값 반영 (GAP2-P6)** (2026-11-24 화요일 — 평일 검증. 같은 브랜치 `merge-gap-2`·같은 [PR #156](https://github.com/jeongmo-dot/gravity_orb/pull/156), 브랜치 끝 `53d74dd`에서. 여러 판 봇 측정 없음 — 8-3에서 쟀다):
1. **main 병합 먼저**: `origin/main` (지금 `24b147f` — 브랜치의 마지막 main 병합 `3c8791b` 뒤로는 문서만 바뀜)을 병합한다
2. **값** — `GameConfig.gd` 선언 기본값과 `default_config.tres` 둘 다:

| 필드 | 지금 (브랜치) | 바꿀 값 |
|---|---:|---:|
| `jelly_blast_min_level` | 10 | **9** |
| `jelly_blast_pair_top_min_level` | 0 (끔) | **10** |
| `jelly_tap_blast_min_level` | 8 | **9** |
| `spawn_count_max` | 4 | **6** |

   - 그대로: `jelly_merge_level_gap` 2, `jelly_timed_merge_level_gap` −1, `spawn_count_per_turn` 1, `spawn_count_ramp_turns` 10, `jelly_blast_requires_same_level` false. 그러면 8-3에서 잰 GAP2-P6과 같은 설정이 된다
3. **코드·그림·소리·안내는 바꾸지 않는다** — 문턱을 읽는 곳은 값을 따른다. 결과는 위 "규칙 바로잡음" 레벨 표와 같아야 한다:
   - L8 이하: 보통 얼굴, 터치 없음, 대폭발 없음
   - L9: `><` 얼굴, 터치하면 일반 폭발, 다른 색 L10과 닿으면 대폭발 (L9끼리는 아무 일 없음)
   - L10: MAX 얼굴, 터치하면 일반 폭발, 다른 색 L9·L10과 닿으면 대폭발
   - NEXT 예고·판 위 깜빡임은 대폭발 문턱을 따라 L9부터. 색 효과 안내 글은 터치 문턱 9를 따른다
   - 화면 글에 레벨 숫자를 박아 둔 곳 (예: "L8")을 찾으면 고치지 말고 회신에 적는다
4. **측정 래퍼 기본**: `tests/run_jelly_physics_autoplay.ps1` (`$JellyBlastMinLevel` 8·`$JellyTapBlastMinLevel` 8)과 `tests/tools/run_jelly_measurement.ps1` (8·8·`$SpawnCountMax` 4)는 인자를 주지 않으면 옛 값을 넘겨 게임 기본값을 덮는다
   - 이 기본을 −1 (넘기지 않음 = 게임 기본값을 따름)로 바꾼다. `$JellyMergeLevelGap` −1과 같은 방식이다 (#155 추가 요구 1)
   - 이 기본에 기대던 다른 측정 스크립트는 값을 직접 넘기도록 맞추고 목록을 회신에 적는다
5. **테스트** (평일 — 풀테스트에 가깝게):
   - 기본값 테스트 (`test_config.gd`)를 새 값으로
   - 옛 기본 (대폭발 10·터치 8·공 상한 4)에 기대던 테스트를 새 기본에 맞춘다. 예상되는 곳: `test_rules.gd`의 L8 기대, `test_jelly_visuals.gd` 약 137~140행의 L8 armed 기대, `test_jelly_regression.gd`의 GAP2 기본 해시. 고친 테스트를 회신에 적는다 (파일·테스트 이름·옛 기대 → 새 기대)
   - 기본 설정 그대로 규칙 예시 하나: 다른 색 L9+L9는 닿아도 반응 없음, L9+L10은 대폭발, L9 터치는 일반 폭발, L8 터치는 없음
   - 전체 회귀 (일반·장기·성능)와 headless 스모크 (메인 씬 종료 코드 0, `SCRIPT ERROR` 0)
   - 측정 스모크 1판: 자동 플레이 래퍼를 대폭발·터치·공 상한 인자 없이 돌린다. 요약의 실제 설정이 대폭발 9·짝 10·터치 9·공 상한 6·레벨 차 2·시한 −1이어야 한다
6. **캡처** (실제 창, 두 비율): 같은 판에 L8·L9·L10 젤리가 보이는 입력 대기 한 장 (L8 보통 얼굴, L9 `><`, L10 MAX)과 그 셋을 확대한 한 장
7. 빌드 없음 (사용자가 요청할 때만)
- 건드리지 말 것: 다른 값·규칙, 그림·소리·안내 (명세에 없는 것 금지, 고리 금지), 사용자 저장 파일, `project.godot` 버전·`build/windows/`, `docs/` (회신 파일 제외)
- 끝낼 때 공유 트리를 `merge-gap-2`에 두고, 커밋하지 않은 변경을 남기지 않는다. 사용자가 병합 전에 에디터에서 해 볼 수 있다
- 회신 맨 앞에 적을 것:
  - GAP2 기본 해시 밖의 해시가 바뀜
  - 위 예상 목록 밖의 테스트를 고침
  - 레벨 숫자를 박은 화면 글
  - 스모크 요약 설정이 지정과 다름
  - main 병합 충돌
  - 판 밖 이탈, 관통 30px 이상
- 그 뒤: Claude 검수 → 사용자 "병합" → squash 병합. §4 행 (`jelly_blast_min_level`·`jelly_tap_blast_min_level`·`spawn_count_max`·`jelly_merge_level_gap`과 새 `jelly_blast_pair_top_min_level`)과 기획서는 Claude가 병합 때 고친다

**추가 요구 9 결과 — 검수 통과** (`96e9281`, main 병합 `776432d`. 2026-11-24 사용자 "확인". 검수는 Claude — 회신·diff·캡처 4장을 봄, Claude 재실행 없음):
- 값 (Claude diff 확인): `GameConfig.gd` 선언과 `default_config.tres` 둘 다 대폭발 9·짝 10·터치 9·공 상한 6. 레벨 차 2·시한 −1·턴당 1·램프 10·같은 레벨 false 그대로. 게임 코드·그림·소리·안내 변경 없음
- 측정 래퍼: 두 래퍼의 대폭발·터치·공 상한 기본이 −1이다 (인자 생략 = 게임 기본값). 요약은 원시 보고서의 실제 값을 적고, 판마다 값이 다르면 멈춘다. 전략 래퍼는 빈 인자를 거른다 (`run_jelly_measurement.ps1` 191행). 옛 측정 스크립트 9개는 옛 값 (대폭발·터치 8)을 직접 넘겨, 다시 재도 예전과 같은 설정이다
- 회신 맨 앞 경고 (받아들임):
  - GAP2 밖 해시 6개: `test_spawner.gd` CLASSIC 진행 해시 1개 (공 상한 기본은 모든 모드가 쓴다 — 다른 모드는 legacy)와 `test_timed_jelly.gd` 5개 (기본 설정으로 도는 시한 젤리 경로). 기본값이 바뀐 결과다
  - 예상 밖 테스트 4개: `test_callouts.gd` (색 효과 안내 "L8:" → "L9:" — 안내가 터치 문턱을 따른 결과로 명세 3대로), `test_jolt_3d.gd` (기본 얼굴·접촉·터치 경계를 새 규칙으로, 터치 효과 테스트는 문턱 값을 읽게), `test_spawner.gd`·`test_timed_jelly.gd` (위 해시)
- 회귀 해시: GAP2 기본 해시 `d49a9d7b…`. 기본 대폭발 사건은 다른 색 L9+L10으로 바뀌었다. 옛 프로필 해시 (G2·Z1·T3·C4E 등)는 `_apply_pre_gap2_defaults()`와 옛 색 프로필에 옛 값 (대폭발 10·짝 0·터치 8·공 4)을 적어 그대로 둔다 — 옛 프로필을 재현하는 테스트라 맞다
- 규칙 테스트 (`test_rules.gd` `test_jelly_default_blast_and_tap_thresholds`): 기본 설정에서 L9+L9 아님, L9+L10·L10+L9·L10+L10 대폭발, L8+L10 아님, L9 터치 됨, L8 터치 안 됨. 옛 L8 문턱 테스트는 짝 조건 0을 적어 그대로 둔다
- 캡처 (Claude 직접 확인, 두 비율 같음):
  - `228` 입력 대기: 노랑 L8은 보통 얼굴 (세로 눈 둘), 보라 L9는 `><`와 볼터치, 파랑 L10은 MAX 얼굴 — "규칙 바로잡음" 레벨 표와 같다
  - `229` 확대: L8 왼쪽 끝과 L10 오른쪽 끝이 화면 밖으로 조금 잘린다 (가장자리 화소가 노랑 #FFEE8B·파랑 #7CA7EF). 회신의 "잘림 없음"과 다르지만 확인용 캡처 틀 문제이고 게임과 무관하다. `228`에서는 셋 다 온전하다
- Codex 관측: 일반 383/383·장기 4/4·성능 5/5. 측정 스모크는 설정 일치·이탈 0·관통 4.35px, 장기 회귀 관통 최대 20.99px
- PR 제목 "같은 색 합체 레벨 차 2, 시한 젤리는 1"은 옛 내용이다 (시한은 추가 요구 2에서 레벨 차를 따르게 바뀌었고, 그 뒤 대폭발 짝·터치·공 상한이 더해짐). squash 커밋 제목은 Claude가 병합 때 새로 쓴다
- 다음: 사용자 "병합" → squash 병합 → §4 행·기획서

**사용자 요청 — L9·L10 얼굴 맞바꾸기** (2026-11-24, 추가 요구 9 검수 뒤 `228` 캡처를 보고): 사용자 **"lv 9 용 표정과 lv 10 용 표정을 바꿔줘"** — Claude는 두 얼굴을 서로 맞바꾸는 것으로 읽었다. 규칙·값·얼굴 크기는 그대로다.

| 레벨 | 지금 얼굴 | 바꾼 뒤 |
|---|---|---|
| L8 이하 | 보통 (세로 캡슐 눈 둘) | 그대로 |
| L9 | `><` | **반짝 얼굴** (지금의 L10 MAX 얼굴) |
| L10 | MAX (반짝 얼굴) | **`><`** |

- 반짝 얼굴 (지금 L10 — 얼굴 셰이더 `is_max` 갈래, `JellyOrbArt.gd` 452행): 세로로 긴 타원 눈 둘과 눈마다 흰 반짝이 둘, ω 입, 볼터치 (`MAX_BLUSH_ALPHA` 0.45), 깜빡임 (깜빡일 때 눈이 가로선). 색 `MAX_FACE_COLOR`
- `><` 얼굴 (지금 L9 — `is_blast_ready` 갈래, 481행): `><` 눈, 작은 o 입 (`BLAST_MOUTH_COLOR`), 볼터치 (`BLAST_BLUSH_ALPHA` 0.60), 깜빡임 없음. 색 `MAX_FACE_COLOR`
- 두 얼굴은 모양·색·볼터치·깜빡임을 지금 그대로 들고 레벨만 바꾼다. 얼굴 크기는 지금도 L9·L10 둘 다 몸 반지름 1.0이라 바뀌지 않는다 (`Orb3D.gd` 약 1131행)
- 위 "규칙 바로잡음" 레벨 표와 추가 요구 9 명세 3의 얼굴 칸은 이 결정으로 바뀐다 (터치·대폭발 칸은 그대로)

**추가 요구 10 — L9·L10 얼굴 맞바꾸기** (2026-11-24 화요일 — 평일 검증. 같은 브랜치 `merge-gap-2`·같은 [PR #156](https://github.com/jeongmo-dot/gravity_orb/pull/156), 브랜치 끝 `96e9281`에서. 여러 판 봇 측정 없음 — 규칙 변경 아님):
1. **얼굴 고르는 규칙** — 지금 규칙 (`JellyOrbArt.face_material_for()` 225~244행: `is_max = level >= orb_max_level`, `uses_blast_face = blast_ready and level < orb_max_level`)에서 두 모양만 맞바꾼다:
   - 최고 레벨 (`orb_max_level`, 기본 10) → `><` 얼굴
   - 폭발 준비 (`blast_ready` = `Orb3D._blast_armed`, 대폭발 문턱 이상)이고 최고 레벨 아래 → 반짝 얼굴
   - 그 밖 → 보통 얼굴
   - 기본 설정에서는 L8 보통·L9 반짝·L10 `><`. 대폭발 문턱을 8로 적는 옛 프로필이면 L8·L9 반짝·L10 `><`
   - 어떻게 바꿀지 (셰이더 갈래를 맞바꿀지, 넘기는 값을 바꿀지)는 Codex가 정한다. 유니폼·상수 이름이 그리는 모양과 어긋나면 (예: `is_max`가 `><`를 그림) 읽기 어려우니 모양 기준 이름으로 맞추기를 권한다. 이름을 바꾸면 회신에 적는다
   - 머티리얼 캐시 키와 `prewarm()`이 지금처럼 쓰이는지 본다
2. **바꾸지 않는 것**: `_blast_armed`·`is_blast_armed()` (대폭발 판정 뜻), 얼굴 크기, 깜빡임 주기, 판 위 대폭발 깜빡임·NEXT 예고 깜빡임, 규칙·값, 소리, 안내 글
3. **2D `OrbVisual`** (`_draw_jelly_face()` 246행 — L10이면 `_draw_jelly_max_face()`, `><` 없음): JELLY의 2D 미리보기는 NEXT (들어오는 공 L1·L2)와 색 효과 안내 공 (`Hud.gd` `PLANET_UNLOCK_ORB_LEVEL` 2)뿐이라 L9·L10을 그리지 않는다 (Claude 코드 읽기). 고치지 않는다. 2D로 L9·L10을 그리는 화면을 찾으면 고치지 말고 회신에 적는다
4. **테스트** (평일 — 풀테스트에 가깝게):
   - 얼굴 기대를 새 짝으로: `test_jelly_visuals.gd` `test_jelly_default_l8_normal_l9_blast_face_and_l10_max_face` (L7·L8 보통, L9 반짝, L10 `><`), `test_jolt_3d.gd` 약 254~275행 (L9 반짝, 질량이 늘어 L10이 된 공은 `><`로 바뀜), `tests/spike/capture_screens.gd` 약 408~410행 확인. 이름이 옛 짝을 말하는 테스트는 이름도 고친다
   - 기대는 모양으로 확인한다 — 유니폼 이름이 바뀌어도 "L9 = 반짝, L10 = `><`"가 읽히게
   - 얼굴 크기 테스트 (`test_jelly_max_face_uses_body_radius_while_regular_faces_keep_original_scale`)는 고치지 않고 통과해야 한다
   - 전체 회귀 (일반·장기·성능)와 headless 스모크 (메인 씬 종료 코드 0, `SCRIPT ERROR` 0). 그림만 바꾸므로 회귀 해시는 바뀌면 안 된다
5. **캡처** (실제 창, 두 비율): `228`·`229` 장면을 새 얼굴로 다시 찍는다 — 같은 판에 L8·L9·L10이 보이는 입력 대기 한 장 (L8 보통, L9 반짝, L10 `><`)과 셋을 확대한 한 장. 확대는 셋이 모두 틀 안에 들어오게 넓힌다 (`229`는 L8 왼쪽·L10 오른쪽 끝이 잘렸다). L9 반짝 얼굴이 깜빡이는 순간은 피한다
6. 빌드 없음 (사용자가 요청할 때만)
- 건드리지 말 것: 두 얼굴의 모양·색·크기 자체, 보통 얼굴, 규칙·값, 소리·안내 (명세에 없는 것 금지, 고리 금지), 사용자 저장 파일, `project.godot` 버전·`build/windows/`, `docs/` (회신 파일 제외)
- 끝낼 때 공유 트리를 `merge-gap-2`에 두고, 커밋하지 않은 변경을 남기지 않는다. 사용자가 병합 전에 에디터에서 해 볼 수 있다
- 회신 맨 앞에 적을 것: 회귀 해시가 바뀜, 위 예상 목록 밖의 테스트를 고침, 2D로 L9·L10을 그리는 화면, 이름을 바꾼 유니폼·상수
- 그 뒤: Claude 검수 → 사용자 "병합" → squash 병합. §4 행과 기획서 (얼굴 줄 포함)는 Claude가 병합 때 고친다

**추가 요구 10 결과 — 검수 통과** (`25c9a54`, main 병합 `55dbb3c`. 2026-11-24 사용자 "확인". 검수는 Claude — 회신·diff·캡처를 봄, Claude 재실행 없음):
- 코드 (Claude diff 확인, `JellyOrbArt.gd`만): `face_material_for()`가 `uses_sparkle_face = blast_ready and level < orb_max_level`, `uses_squeezed_face = level >= orb_max_level`을 넘긴다. 셰이더 불리언 이름을 모양 기준으로 바꿈 — `is_max` → `is_sparkle_face`, `is_blast_ready` → `is_squeezed_face`. 갈래 안의 모양·색·볼터치 (반짝 0.45, `><` 0.60)·깜빡임 수식은 그대로라 두 얼굴이 생김새를 그대로 들고 레벨만 바뀐다. 캐시 키·리소스 이름에 두 값이 모두 들어간다. 수치 상수 (`MAX_*`·`BLAST_*`)는 2D `OrbVisual`과 같이 쓰여 이름 그대로 — 받아들임. 다른 코드에 옛 유니폼 이름을 읽는 곳 없음 (Claude grep)
- 바뀌지 않은 것: `_blast_armed`·`is_blast_armed()`, 얼굴 크기, 깜빡임 주기, 규칙·값, 소리·안내, 2D `OrbVisual`
- 테스트: `test_jelly_visuals.gd` (L7·L8 보통, L9 반짝, L10 `><`, 옛 문턱 L8 반짝, `><` 상수는 L10 머티리얼에서), `test_jolt_3d.gd` (질량으로 L10이 되면 `><`로 바뀜), `capture_screens.gd` 확인 줄. 이름도 새 짝으로 고침
- Codex 관측: 집중 61/61, 일반 383/383·장기 4/4·성능 5/5, 회귀 해시 변경 0, 장기 관통 최대 20.99px, 스모크 오류 0
- 캡처 (Claude 직접 확인): `228` 노랑 L8 보통 얼굴, 보라 L9 반짝 눈·ω 입·볼터치, 파랑 L10 `><` 눈·o 입·볼터치. `229` 확대는 셋이 모두 틀 안에 들어온다 (확대 반폭 190 → 260)
- 찾은 문제 — 두 비율 캡처가 아니다: `540x960/`·`540x1170/`의 `228`이 같은 파일 (md5 `ef1005be…`)이고 크기가 **540×749**다 (`229`도 같은 파일, 480×480). 래퍼는 `--resolution 540x960`·`540x1170`을 넘기지만 창이 그 높이를 받지 못했다 (Claude 추정: 그때 화면이 창보다 작아 OS가 줄임). `219`~`227` (11-23)은 540×960·540×1170으로 맞다. 회신의 "두 비율에서 실제 창으로"는 맞지 않다. 추가 요구 9의 `228`·`229`도 같았을 수 있다 (덮어써져 확인 불가 — Claude는 추가 요구 9 검수에서 크기를 재지 않고 "두 비율 같음"으로 적었다)
  - 이 항목은 얼굴 그림만 바꿨고 얼굴은 화면 비율과 무관하므로 막지 않는다
  - 다음에 할 것 (별도, 사용자 확인 뒤): 캡처 래퍼가 저장한 이미지 크기가 요청한 비율과 다르면 실패로 끝내기
- 작은 것: `test_jelly_visuals.gd` `test_max_face_projects_smile_below_eyes_and_stays_upright`는 아직 L10 공을 만들고 반짝 얼굴 상수를 읽는다. 상수는 모든 머티리얼에 들어가 통과하지만, 이제 반짝 얼굴은 L9라 테스트 대상이 L9여야 맞다. 막지 않는다
- 다음: 사용자 "병합" → squash 병합 → §4 행·기획서 (얼굴 줄: L9 반짝·L10 `><`)

**#155 결과 — 병합** ([PR #156](https://github.com/jeongmo-dot/gravity_orb/pull/156) squash `d44a166`, 2026-11-24 사용자 "병합"): 브랜치 끝 `25c9a54` (추가 요구 10). squash 제목은 PR 제목 (옛 "시한 젤리는 1")이 아니라 지금 내용으로 새로 씀
- main 기본값: `jelly_merge_level_gap` 2·`jelly_timed_merge_level_gap` −1·`jelly_blast_min_level` 9·`jelly_blast_pair_top_min_level` 10·`jelly_tap_blast_min_level` 9·`spawn_count_max` 6 (§4 각 행)
- 레벨 표 (최종): L8 이하 — 보통 얼굴·터치 없음·대폭발 없음 / L9 — 반짝 얼굴·터치하면 일반 폭발·다른 색 L10과 닿으면 대폭발 (L9끼리는 아무 일 없음) / L10 — `><` 얼굴·터치하면 일반 폭발·다른 색 L9·L10과 닿으면 대폭발
- 기획서 0.16.37. 공유 트리는 main으로 돌리고 로컬 `merge-gap-2`는 지움 (원격 브랜치는 남음)
- 남은 것: 판 길이는 플레이에서 본다 (바로 터치하는 플레이는 600턴 안에 잘 안 끝남 — 추가 요구 8-3). 점수 쌓기·스테이지 결정과 함께 다시 본다. 캡처 래퍼가 요청한 비율과 다른 크기로 저장해도 통과하는 것 (추가 요구 10 결과)은 사용자 확인 뒤 별도 항목

### 12-ONE.46 막힘 경고 표시 삭제 — 화살표의 빨강·✕ (#156)
사용자 (2026-11-16, 에디터에서 플레이 중 — 아래 중력, 위 화살표가 빨강 + ✕인 스크린샷): **"그리고 지금 게임 UI에서 4방향 화살표 중에서 입력이 안되는 방향 표시가 잘못되어 있어. 아래로 내려갈 수 없을 때 (이미 아래쪽 중력이라) 위 방향이 금지로 나오고 있어"** → Claude가 지금 설계를 설명 (빨강 ✕ = 그 방향으로 기울이면 새 공이 들어올 입구가 막혀 FINAL MOVE가 된다는 경고, 지금 중력 방향은 화살표를 그리지 않음) → 사용자 **"위험 표시 하지말라고 그 뒤에 했었는데, 남아있네."**

- 경위 (Claude): #125 (§12-ONE.18)에서 사용자는 미리보기 칸 위 "↑ ← → 막힘" 글자 스크린샷과 함께 "그리고 이 막힘 표시는 없애줘"라고 했다. Claude는 글자 판만 지우고 판 둘레의 빨간 화살표·✕는 "그대로"로 명세했다 — 사용자 뜻보다 좁게 읽었다. 이번에 남은 막힘 경고를 화면에서 모두 지운다
- 지금 (`TurnInputIndicator.gd`, main 기준):
  - 입력 대기 중 고를 수 있는 세 방향 화살표를 그린다. 지금 중력 방향은 그리지 않는다 (`is_direction_selectable()` — #124)
  - `blocked_directions`에 든 방향은 빨강 `BLOCKED_COLOR` `#FF3B30` 화살표 + 작은 ✕ (`arrow_color()`·`_draw_blocked_mark()` — #77). 막힘 = 그 방향으로 기울이면 다음 묶음이 들어올 자리가 없음 (`Board3D.blocked_spawn_directions()`). 그 방향으로 미는 것은 막지 않는다 — 밀면 FINAL MOVE ("막혔어요 · 한 번의 이동으로 입구를 비우세요")
- **바꿀 것**:
  1. 막힌 방향 화살표도 다른 방향과 같은 색·모양·크기·숨쉬기 (`READY_COLOR`). ✕를 그리지 않는다. 쓰는 곳이 없어지는 `BLOCKED_COLOR`·`_draw_blocked_mark()`·`blocked_mark_bounds()`·`BLOCKED_MARK_*` 상수·`_blocked_directions`·`warning_changed` 구독은 지운다
  2. 지금 중력 방향 화살표는 지금처럼 그리지 않는다 (#124 그대로). 움직이는 중 스와이프의 회색 화살표 0.3초도 그대로
  3. 화면의 다른 곳에 막힘 경고가 남아 있으면 같이 지운다 — 예: `Board3D.set_warning_directions()`가 판 그림 (벽 색·빛)에 쓰이는 곳 (#77에서 테두리 빨강은 지웠다). 지운 곳을 회신에 적는다
- 그대로: `blocked_spawn_directions()`·`warning_changed` 계산과 `TurnManager.blocked_directions` (봇 D-save·측정이 쓴다), FINAL MOVE 안내 (실제로 막힌 뒤의 안내), DANGER 글자·점유율 위험 빛 (막힘 경고가 아님 — 이번 범위 밖), 규칙·물리·생성
- 확인 (평일 — 풀테스트에 가깝게):
  1. 테스트: `test_turn_input_indicator.gd` — 막힌 방향이 있어도 화살표 색이 `READY_COLOR`이고 ✕가 없다 (빨강·✕를 기대하던 단언을 새 기대로). 지금 중력 방향 화살표는 여전히 없다. 막힘 표시에 기대던 다른 테스트 (`test_space_board_visuals.gd`·`test_jolt_integration.gd` 등)는 새 기대에 맞추고 목록을 회신에 적는다
  2. 전체 회귀 + JELLY 해시 상수 그대로 (그림만 바뀜)
  3. 실제 창 캡처, 두 비율: `18_board_blocked` (막힌 방향이 있는 입력 대기)를 새 기대로 — 세 화살표가 모두 같은 색, 빨강·✕ 없음, 지금 중력 방향 화살표 없음. 화소 검사도 새 기대로
  4. 빌드 없음
- 브랜치: main에서 새 브랜치 (#155의 `merge-gap-2`와 따로) → PR
- 회신 맨 앞에 적을 것: 해시 상수가 바뀜, 화살표 밖의 다른 곳에도 막힘 경고가 있었음 (지운 곳), 막힘 표시를 지우려면 규칙·봇 판정까지 바꿔야 했음

**#156 결과 — 병합** ([PR #157](https://github.com/jeongmo-dot/gravity_orb/pull/157) squash `45dbdd3`, 브랜치 `remove-blocked-warning` 끝 `d514b87`, 2026-11-16 사용자 "확인" → "병합해줘". 검수는 Claude — Claude 재실행 없음)
- 코드: `TurnInputIndicator.gd` — `BLOCKED_COLOR`·`BLOCKED_MARK_*`·`_blocked_directions`·`warning_changed` 구독·`_on_warning_changed()`·`_draw_blocked_mark()`·`blocked_mark_bounds()`·`_blocked_mark_center()` 삭제. `arrow_color()`는 늘 `READY_COLOR`. 지금 중력 방향 숨김 (`is_direction_selectable()`)·움직이는 중 회색 거절 화살표는 그대로
- 맨 앞 경고 "화살표 밖에도 막힘 경고가 있었음": 2D `Board.gd`의 `_draw()`가 `_warning_directions` 벽에 빨간 선 (`WARNING_FRAME_COLOR` `#FF3B30`, 12px)을 그렸다 → 함께 삭제. Claude 확인: 실제 게임은 `run/main_scene` = `Main3D.tscn` (`Board3D`)이고, 2D `Main.tscn`·`Board.tscn`은 테스트·2D 비교용이라 플레이 화면에는 보이지 않던 선이다 → 받아들임 (사용자 "병합해줘")
  - `Board3D._update_warning_visuals()`는 막힘 방향과 상관없이 벽을 `METAL_FRAME_COLOR`로 칠한다 (#77). `Board3D`에 남은 `WARNING_FRAME_COLOR`는 `_danger_color()` (점유율 위험 빛, 배수 4 이상)뿐 — 범위 밖
- 그대로 (diff 확인): `blocked_spawn_directions()`·`warning_changed` 계산·`TurnManager.blocked_directions`, `set_warning_directions()` (값만 보관), FINAL MOVE, 규칙·설정
- 테스트 (Codex 관측): 일반 375/375·장기 4/4·성능 5/5, 종료 코드 0, JELLY 해시 상수 그대로. `test_turn_input_indicator.gd` — 막힌 LEFT도 `READY_COLOR`, ✕ 그리기 함수 없음, ✕ 경계 단언 삭제. `test_space_board_visuals.gd`·`test_jolt_integration.gd`는 기대 변경 없이 통과
- 캡처: 지금 이름은 `30_board_blocked` (명세의 `18_`은 예전 번호). 아래 막힘·오른쪽 중력. Claude가 두 장 (540×960·540×1170)을 직접 봄 — 위·왼쪽·아래 화살표가 같은 하늘색, 오른쪽 숨김, ✕·빨간 선 없음. Claude 화소 세기 (R > 200·G < 110·B < 110): 두 장 모두 0
- 빌드 없음. 평일 검사. 기획서 0.16.36
- 남은 것: DANGER 글자·점유율 위험 빛도 지울지 사용자에게 물음 (답 대기, 이번 범위 밖)

**#156 후속 — 저장 실패·막힘 계산 (Codex 직접 작업, 병합)** ([PR #158](https://github.com/jeongmo-dot/gravity_orb/pull/158) squash `41a2bf3`, 커밋 `7dbb61f`, 2026-11-21 사용자 "코덱스 내용 확인" → "병합해줘". 이 인박스의 지시 없이 Codex가 전체 코드 리뷰 지적 3건을 고친 것. 검수는 Claude — Claude 재실행 없음)
- `SaveStore.gd`: 기존 `save.cfg`의 `ConfigFile.load()`가 실패하면 그 경로에 덮어쓰지 않고 오류를 돌려준다 (`_save_rankings_and_best()`·`_save_value()`). `add_ranking()`은 저장이 실패하면 `{rank: 0, record: {}}` — 새 기록 배지를 띄우지 않는다
  - 결과: 저장 파일이 깨지면 그 뒤 기록·설정이 조용히 저장되지 않는다 (안내 문구 없음). 기존 기록을 지키는 쪽을 고른 것
- `TurnManager.blocked_direction_tracking_enabled` (기본 false): 일반 플레이에서는 `_update_warnings()`의 네 방향 막힘 계산을 하지 않는다 — `blocked_directions`는 비어 있고 `warning_changed`도 나오지 않는다. #156 뒤로 화면에서 이 값을 쓰는 곳이 없다
  - **앞으로 측정·봇 명세에서**: 막힘 방향을 읽는 봇 (D-save)은 TurnManager에 이 값을 true로 켜야 한다. 지금은 `run_jolt_3d_measurement.gd`의 `_create_fixture()`·`_create_preview_fixture_shell()`, `test_game_over_measurement.gd`가 켠다
  - Claude 확인: FINAL MOVE·게임오버는 `entrance_waiting_orbs()`로 판정해 막힘 계산과 무관. `blocked_spawn_directions()`·`Spawner.peek_next()`는 난수를 쓰지 않고 상태를 바꾸지 않아 진행 순서·해시가 같다
- 테스트 (Codex 관측): 관련 5개 파일 37/37 (`test_rankings` 3/3·`test_turn_manager` 13/13·`test_score_flow` 11/11·`test_game_over` 7/7·`test_frontend` 3/3), headless 실행 오류 0건. 주말 — 전체 회귀·캡처 없음 (화면 변경 없음). 빌드 없음
- 남은 점: 새 테스트는 저장 폴더가 없는 경우만 본다. 깨진 파일을 읽지 못할 때 덮어쓰지 않는 경로는 직접 테스트하지 않는다


### 12-ONE.47 UI B안 — 따뜻한 젤리 (#157 게임 중 화면·결과 창·바탕, #158 판)
사용자 (2026-11-22, 다른 모바일 퍼즐 게임 UI 이미지 2장): **"다른 모바일 퍼즐게임 UI야 이걸 참고해서 우리게임 UI를 개선하고 싶어"** → **"어떻게 클로드와 코덱스가 업무를 분담해서 진행하면 될까"** → Claude가 분담 (방향·목업·명세·검수 Claude / 구현·테스트·캡처 Codex / 느낌 사용자)과 세 방향 (A 우주 유지·B 따뜻한 젤리·C 섞기)을 제안 → **"세 방향 다 그려서 보여줘"** → Claude가 게임 중 화면·결과 창 목업 6장 (Design 캔버스, 비공개) → **"B가 좋아보이는데 저 게임 프레임 옆에 삼각형은 제발 없애줘"** → Claude가 B 목업에서 판 둘레 삼각형 (= 지금 방향 화살표 `TurnInputIndicator`)을 지우고 게임에서도 지운다고 알림 → **"응 명세부터 써줘"**

- 참고 이미지에서 가져오는 것: 장르에서 흔한 UI 패턴만 — 두꺼운 테두리와 아래 두께로 눌릴 것 같은 카드·버튼, 크림 카드, 리본 제목, 칸 무늬 판. 참고 게임의 그림·캐릭터·로고·글은 가져오지 않는다
- 가져오지 않는 것: 상점·하트·재화·출석·지도·부스터·레벨 별 — 게임에 없는 기능 (명세에 없는 기능 금지)
- 목업 원본: [mockups/ui_b/B_game.dc.html](mockups/ui_b/B_game.dc.html)·[B_result.dc.html](mockups/ui_b/B_result.dc.html) — Design 캔버스 형식이라 런타임 없이는 열리지 않는다. 수치 확인용 (인라인 style). 목업은 540 폭 화면 기준이고 **게임 논리 좌표 (1080 폭, `display/window/size/viewport_width`)에서는 ×2**. 아래 수치는 모두 논리 px. 목업의 젤리·판은 그림 설명용 — 실제 3D 젤리는 그대로
- 나누기: **#157** 2D 화면 (HUD·결과 창·화살표 삭제·글꼴) + 화면 바탕 / **#158** 판 바닥·판 틀 (3D) / **#159** 시작 화면·랭킹·설정 — Claude가 B 목업을 먼저 그려 사용자에게 보인 뒤 명세
- 시작 조건: **2026-11-23 (월)부터**. #155 추가 요구 8 (공 계속 늘리기 측정)보다 먼저 — 규칙 값과 상관없는 화면 일이라 main에서 한다. 캡처가 많은 일이라 평일 풀테스트 (주말에는 시작하지 않는다)

**B 색 (토큰)**

| 이름 | 값 | 쓰는 곳 |
|---|---|---|
| `b_bg` / `b_bg_dot` | #FFF0E3 / #FFD9C4 | 화면 바탕 / 바탕 점 |
| `b_card` | #FFFAF3 | 카드·보조 버튼 면 |
| `b_line` | #F39AB4 | 카드 테두리, 판 틀 바깥 선 |
| `b_depth` | #D9718F | 카드 아래 두께, 호령 그림자 |
| `b_pink` / `b_pink_depth` | #F2557F / #B8325C | 소리 버튼·NEXT 꼬리표·리본 / 그 두께 |
| `b_pink_soft` | #FFD1DE | THEN 꼬리표 |
| `b_well` | #FFEEF3 | 결과 숫자 칸·NEXT/THEN 칸 |
| `b_text` | #5B2A3C | 숫자·본문 |
| `b_label` | #A8405F | 칸 제목·보조 글·보조 버튼 글 |
| `b_gold_text` | #A86200 | BEST 숫자 |
| `b_mint` / `b_mint_depth` / `b_mint_text` | #6FDC9F / #2F9E65 / #0F3D26 | 다시 하기 |
| `b_badge` / 테두리 / 두께 / 글 | #FFD75E / #E8A92E / #C98A14 / #5A3A00 | 최고 기록 배지 |
| `b_callout` | #FF5D8F | 호령·점수 팝업 |
| `b_gold` / 외곽선 / 두께 | #FFC233 / #A86200 / #7A4500 | 높은 단계 호령·큰 점수 |
| `b_danger` / `b_danger_depth` / `b_danger_card` | #FF5A6E / #C2334A / #FFF1F1 | DANGER·FINAL MOVE |
| `b_dim` | rgba(90, 40, 60, 0.45) | 결과 창 뒤 어둡게 |

**부품** (논리 px):
1. **카드**: 면 `b_card`, 테두리 8 `b_line`, 모서리 36, **아래 두께 10 `b_depth`** — 같은 모양의 진한 판을 10 아래에 흐림 없이 겹쳐 그린다 (Godot `StyleBoxFlat` 그림자는 흐린 그림자라 이 모양이 아니다)
2. **분홍 버튼** (소리): 면 `b_pink`, 테두리 없음, 모서리 36, 두께 10 `b_pink_depth`, 아이콘 흰색. 누른 상태는 면이 두께만큼 내려가고 두께 0 (상태 모양만 — 지금 `ButtonMotion` 움직임은 그대로, 새 연출 없음)
3. **주 버튼** (다시 하기): 면 `b_mint`, 모서리 36, 두께 12 `b_mint_depth`, 글 `b_mint_text` 52
4. **보조 버튼** (랭킹·처음 화면): 카드와 같은 면·테두리·두께, 글 `b_label` 42
5. **배지** (최고 기록!): 면 `b_badge`, 테두리 6 #E8A92E, 모서리 28, 두께 8 #C98A14, 글 #5A3A00 40
6. **칸**: 면 `b_well`, 모서리 32, 테두리·두께 없음
7. **꼬리표**: NEXT 면 `b_pink`·글 흰색 34, THEN 면 `b_pink_soft`·글 `b_label` 30, 모서리 20, 좌우 여백 32
8. **리본** (결과 창 제목): 680×124, 면 `b_pink`, 같은 모양의 `b_pink_depth` 판을 12 아래에. 양 끝을 안으로 접은 모양 — 꼭짓점 (0, 0)·(100%, 0)·(94%, 50%)·(100%, 100%)·(0, 100%)·(6%, 50%). 글 "GAME OVER" 흰색 72 + 흐림 없는 그림자 (0, 6) `b_pink_depth`. 카드 위 가장자리에 걸친다 (리본 위끝 = 카드 위끝 − 60, 가운데)
9. **테두리 글** (호령·점수 팝업): 채움 색 + 보이는 두께 6의 외곽선 + 흐림 없는 그림자 (0, 16). Godot `outline_size`가 보이는 두께와 어떻게 맞는지는 Codex가 확인해 맞춘다
- 모서리는 모두 둥근 사각형. **원·타원 테두리 (고리) 모양 부품은 없다** (§12-ONE.4)

**글꼴 — 주아 (Jua)**: Google Fonts `ofl/jua/Jua-Regular.ttf` (SIL OFL 1.1)를 바꾸지 않고 `assets/fonts/`에 넣는다. `SOURCE.md`에 출처 커밋·SHA-256, `OFL.txt`에 저작권 줄. 주아에 없는 글자는 Noto Sans KR Medium으로 (폴백). #157 화면의 모든 글 (숫자·영문 포함)을 주아로. 시작·랭킹·설정은 #159까지 지금 글꼴

**#157 요구** (2D 화면 + 화면 바탕):
1. 테마: 주아·B 부품을 **새 테마 형식**으로 만든다. 지금 `HudPanel`·`HudIconButton`·`HudDisplay*` 등은 시작·랭킹·설정이 같이 쓰므로 바꾸지 않는다 (#159에서 정리)
2. **위 칸** (`Hud.hud_layout()` 배치 그대로):
   - 소리 버튼 (`HudSoundButton`) → 분홍 버튼. 켜짐·꺼짐 아이콘 그대로
   - TURN·SCORE·BEST 판 → 카드. 제목 글 30 `b_label`. 숫자 `b_text` (BEST는 `b_gold_text`) — TURN 60, SCORE 최대 68·최소 40, BEST 최대 52·최소 24 (`_fit_numeric_label()` 줄이기 그대로). 점수 차르르·튕김·BEST 반짝임 그대로
   - MAX COMBO 32 `b_label`. COMBO 글 (`ComboLabel`)·배수 글 (`MultiplierLabel`)은 `b_text` + 흰 외곽선 (크기 그대로)
   - DANGER 판·글 → 카드 모양 (면 `b_danger_card`, 테두리 `b_danger`, 두께 `b_danger_depth`), 글 `b_danger_depth`. 켜지는 조건·깜빡임 그대로 — 지울지는 사용자 답 대기라 이번에 정하지 않는다
3. **호령** (`CalloutLabel`): 단계 색 NICE #FF7AA2 · GREAT #FF5D8F · AMAZING #F2557F — 흰 외곽선 + 그림자 `b_depth`. INCREDIBLE·UNSTOPPABLE `b_gold` — 외곽선 #A86200 + 그림자 #7A4500. 안내 호령 (시한 젤리·돌·색 효과 열림)은 `b_text` + 흰 외곽선. 크기·자리·시간 그대로. 반짝이 (`CosmicSparkle`)는 색만 #FFD75E·#FF8FB0·#FFFFFF (모양·개수·시간 그대로)
4. **점수 팝업** (`ScorePopup`): 보통 `b_callout` + 흰 외곽선, 금색 (`GOLD_COLOR`를 쓰던 큰 점수) `b_gold` + 외곽선 #A86200, 식 글 (`FORMULA_COLOR`) `b_text` + 흰 외곽선. 크기·움직임·자리 그대로
5. **FINAL MOVE 띠** (`JellyFinalMoveBanner`): 카드 모양 (면 `b_card`, 테두리 6 `b_danger`, 두께 8 `b_danger_depth`), 제목 `b_danger_depth`, 안내 `b_text`. 자리·문구 그대로
6. **NEXT/THEN** (`PreviewShelf`): 카드. NEXT·THEN 글 → 꼬리표. 젤리 자리 뒤에 칸 (`b_well`) — NEXT 200×200, THEN 152×152, 젤리는 칸 가운데. 개수 글 (`NextCountLabel`·`ThenCountLabel`) `b_label`. 젤리 크기·미리보기 그림·열림 반짝임 그대로
7. **방향 화살표 삭제**: `TurnInputIndicator` 노드·스크립트와 그 테스트를 지운다 — 밀 수 있는 세 방향 꺾쇠 화살표, 숨쉬기, 움직이는 중 회색 거절 깜빡임 모두. **입력 규칙은 그대로**: 지금 중력 방향으로 밀면 아무 일 없음 (#124), 움직이는 중 입력은 지금처럼 처리. 대신하는 표시는 넣지 않는다
8. **결과 창** (`GameOverPanel`): 카드 (테두리 10, 모서리 56, 두께 20), 폭 880, 위 여백 116 (리본 자리), 안 여백 좌우 56·아래 64, 줄 사이 32. 제목 → 리본. SCORE 32 `b_label`, 점수 124 `b_text`. 최고 기록 배지 → 배지. 네 숫자 (턴 수·최대 콤보·최고 젤리·FINAL MOVE)는 2×2 칸 (`b_well`, 사이 20, 칸 안 위아래 여백 24) — 제목 30 `b_label` / 값 60 `b_text` (FINAL MOVE 값 56). 다시 하기 → 주 버튼 (높이 132), 랭킹·처음 화면 → 보조 버튼 (높이 116, 사이 24). 뒤 어둡게 (`ResultDimmer`) `b_dim`. 점수 차르르·창 등장 움직임·버튼 동작 그대로
9. **화면 바탕** (`SpaceBackdrop`): 우주 (별·성운) → `b_bg` 위에 `b_bg_dot` 점 (지름 10, 간격 68 격자). 중력 따라 살짝 움직이는 것 (parallax) 그대로. 위험 빛 (`danger_tint`)은 켜지는 조건 그대로, 색만 `b_danger`
10. **그대로** (#158·#159): 판 바닥 (우주 격자)·판 틀·중력 빛, 시작 화면·랭킹·설정, 3D 젤리·얼굴·빛, 규칙·물리·소리, 디버그 HUD
- 사이에 보이는 모습: #157만 병합되면 판 속은 아직 어두운 우주다 (#158에서 바뀜). 결과 창에서 여는 랭킹·처음 화면도 아직 우주다 (#159)
- 테스트: `test_turn_input_indicator.gd` 삭제, 화살표에 기대던 다른 테스트·캡처 코드 정리 (목록 회신). HUD 배치·겹침 테스트 (`test_screen_layout.gd` 등) 통과. 규칙·물리 해시 상수 그대로. 평일 — 전체 회귀
- 캡처 (실제 창, 540×960·540×1170 두 비율): ① 게임 중 — 호령 (GREAT! 이상) + COMBO + 점수 팝업이 함께 보이는 순간, 시한 젤리가 있는 판 ② 결과 창 — 최고 기록 배지 ③ FINAL MOVE 띠 ④ DANGER 켜짐 ⑤ 시한 젤리 안내 호령 ⑥ 큰 점수 (금색) 팝업. 지금 캡처 번호를 쓰는 화면은 그 번호를 새 기대로. Claude는 확대·화소로 글 잘림·겹침을 다시 잰다
- 빌드 없음
- 회신 맨 앞에 적을 것: 해시 상수가 바뀜, 주아에 없어 폴백으로 그린 글자 (목록), 글 잘림·겹침, 화살표를 지우며 입력 동작이 바뀜, 시작·랭킹·설정 모습이 바뀜, 명세에 없는 움직임·연출을 넣어야 했음

**#157 검수 (2026-11-23)** ([PR #159](https://github.com/jeongmo-dot/gravity_orb/pull/159), 브랜치 `ui-b-hud` 끝 `4344f63`. Claude가 Codex 회신·diff·캡처 12장 (`artifacts/screens/540x960`·`540x1170`의 213~218)을 확대·화소로 확인. Claude 재실행 없음):
- 맞음: 카드·분홍 소리 버튼·민트 다시 하기·보조 버튼·배지, 리본 680×124·결과 창 폭 880, NEXT 칸 200·THEN 칸 152, 2×2 칸, 위험 빛 색. `TurnInputIndicator` 노드·스크립트·테스트 삭제, `TurnManager` 변경 없음. 해시 상수 그대로, 일반 377/377·장기 4/4·성능 5/5. 시작·랭킹·설정 그대로. 결과 창 세로 자리는 예전과 같은 방식 (540×1170에서도 위쪽)
- 문제 (병합 전에 고친다):
  1. **호령·점수 팝업이 두 겹으로 보인다 — 명세 잘못 (Claude)**. 부품 9의 그림자 (0, 16)은 목업 호령 글 124 (목업 62px, 그림자 8px)에 맞춘 값이다. 그런데 "#157 요구" 3은 호령 크기를 그대로 두게 했다 (`CALLOUT_FONT_MAX` 64). 그래서 그림자가 글 높이의 약 1/4이 됐다. 점수 팝업은 목업에 그림자가 없는데 (+240: 흰 외곽선만) 부품 9에 넣었다. Codex 구현은 명세대로다
  2. 외곽선: 명세는 "보이는 두께 6, `outline_size`와 어떻게 맞는지는 Codex가 확인"이었는데 회신에 없다. Claude 측정 (`outline_size` 6): 판 위 +960은 흰 외곽선이 1화면 px (논리 약 2)다. 크림 바탕의 GREAT!에는 순백 화소가 없다 (`!` 획 옆 가장 밝은 화소 #FFF3E9·#FFC6D4)
  3. **배경 점이 명세의 두 배 넘게 크고 성기다**. 명세는 지름 10·간격 68 (540 폭 화면에서 5·34)이다. 캡처는 지름 12·간격 가로 75·세로 77.5 화면 px (논리 24·150·155)이고 두 비율이 같다. 셰이더가 바탕 쿼드의 UV를 1080×1920으로 보는데 쿼드가 화면보다 크기 때문이다. 가로·세로 간격도 3% 다르다
  4. FINAL MOVE 띠: 안내 글이 테두리 안쪽에서 좌우로 2화면 px (논리 4)만 떨어져 있다 (540×960 y 337~343 화소). 글 영역을 띠보다 좌우 40씩 넓게 (`band_rect.size.x + 80`) 그리므로 더 긴 글은 테두리를 넘는다. 글꼴을 `Jua-Regular.ttf` FontFile로 바로 써서 Noto 폴백이 없다 — "·"는 OS 글꼴로 그려지고 기기마다 다르다
  5. **폴백 글자: 회신의 "0개"와 다르다**. 주아 (cmap 2519자, Claude 확인)에는 × (U+00D7)와 · (U+00B7)가 없다
     - ×를 쓰는 곳: 배수 `×%s`, NEXT/THEN 개수 `×%d`, `DANGER ×%s`, 점수 식
     - ·를 쓰는 곳: FINAL MOVE 안내, 결과 배지 "새 기록 · %d위", 색 효과 안내 호령
     - 확대하면 ×가 주아 숫자보다 얇다. 명세상 Noto 폴백은 허용이다. 문제는 목록이 빠진 것이다
     - 그 뒤 사용자가 ×를 주아의 영문 `x`로 바꾸기로 했다 (아래 추가 요구 1의 4)
  6. 점수 식 글 (`ScorePopup` Formula): 명세 "#157 요구" 4의 "`b_text` + 흰 외곽선"인데 외곽선이 없다. 판이 아직 어두워서 (#158 전) 짙은 글이 거의 보이지 않는다
  7. 회신의 "`mockups/ui_b/` 원본 없음": 링크는 `docs/` 기준이다. `docs/mockups/ui_b/B_game.dc.html`·`B_result.dc.html`에 있다 (main·브랜치 모두)
- 시작 시각: 명세는 2026-11-23 (월) 시작이었는데 2026-11-22 (일) 22시에 캡처·전체 회귀를 돌렸다. 결과에는 영향이 없다

**#157 추가 요구 1** (같은 브랜치 `ui-b-hud`·같은 [PR #159](https://github.com/jeongmo-dot/gravity_orb/pull/159)):
1. 테두리 글 비율 — 부품 9를 목업 비율로 고친다:
   - **호령** (`CalloutLabel` — 단계 호령·안내 호령 모두)
     - 그림자: 아래로 `round(글 크기 × 0.13)` (목업 8/62), 가로 0, 흐림 없음
     - 외곽선: 보이는 두께 `글 크기 × 0.05` (목업 3/62), 최소 논리 2
     - `_fit_callout_font_to_rect()`로 글이 줄면 그림자·외곽선도 줄어든 크기로 다시 계산한다
     - 색은 그대로
   - **점수 팝업** (보통·금색)
     - **그림자 없음** (목업)
     - 외곽선: 보이는 두께 `글 크기 × 0.08` (목업 +240: 2/24), 최소 논리 2
     - 금색 외곽선 #A86200 그대로
   - **식 글**: 흰 외곽선, 보이는 두께 논리 2, 그림자 없음, 크기 그대로
   - "보이는 두께" = 획 밖으로 나온 외곽선 폭이다. Godot `outline_size`와의 관계를 재서 회신에 적는다 (예: 캡처에서 세로 획을 지나는 한 줄의 외곽선 화소 수)
   - COMBO 글·배수 글·결과 리본 글은 그대로
2. **배경 점**: 화면에서 지름 10·간격 68 (논리 px, 540 폭 화면에서 5·34)로 맞춘다. 가로·세로 간격을 같게 하고, 두 비율에서 같게 한다. 방법 (쿼드 크기를 셰이더에 넘기기, 화면 좌표로 계산 등)은 Codex가 정한다. 중력 따라 움직임 (parallax)·위험 빛은 그대로
3. **FINAL MOVE 띠**:
   - 글꼴: 테마의 주아 FontVariation (Noto 폴백 포함)을 쓴다. FontFile을 바로 쓰지 않는다
   - 안내 글을 띠 안에 둔다. 테두리 안쪽 좌우 여백은 논리 24 이상이다
   - 띠 폭 = max(420, 글 폭 + 2 × (6 + 24)), 최대 화면 폭 − 80. 최대 폭에서도 넘치면 글 크기를 줄인다 (24 → 최소 18). 글 영역을 띠보다 넓게 그리지 않는다
   - 세로 자리·제목·문구는 그대로
4. **곱하기 표시·폴백 글자** (2026-11-23: Claude가 지금의 × (Noto)와 주아 영문 x를 나란히 그린 비교 그림을 보임 → 사용자 **"3번이 좋네. 그렇게 수정하게 해주고 나머지도 수정안 진행시켜"**):
   - **× (U+00D7)를 주아의 영문 소문자 `x`로 바꾼다**. #157 화면의 네 곳이다:
     - 배수 글 (`Hud.gd` 약 895행)
     - NEXT/THEN 개수 (약 611·618행)
     - `DANGER` 칸 (약 1203행)
     - 점수 식 인수 (약 984·986행)
     - `UI.tscn`의 처음 글 (`×1`·`DANGER ×1`·`×8`)도 같이 바꾼다
   - 글 크기·색·자리는 그대로
   - 이 글을 기대하는 테스트·캡처 확인 문자열도 `x`로 바꾼다 (`test_score_flow.gd`·`test_score_popups.gd`·`test_screen_layout.gd`·`tests/spike/capture_screens.gd` — 바꾼 목록을 회신에 적는다). 테스트 설명 글 안의 ×는 그대로 둬도 된다
   - · (U+00B7)는 Noto 폴백 그대로 둔다 (FINAL MOVE 안내, "새 기록 · %d위", 색 효과 안내 호령)
   - #157 화면의 모든 글이 테마의 주아 FontVariation을 거치는지 확인한다 (FontFile 직접 사용 0개). 회신에 남은 폴백 글자와 쓰는 곳을 적는다
5. 테스트:
   - 호령 그림자·외곽선이 글 크기 비율을 따르는지 (최대·최소 글 크기 두 경우), 점수 팝업 그림자 0
   - FINAL MOVE: 안내 글 폭 + 좌우 여백 ≤ 띠 안쪽 폭 (지금 문구와 더 긴 시험 문구 두 개)
   - #157 화면 노드가 FontFile을 직접 쓰지 않는지
   - 평일이므로 전체 회귀, 해시 상수 그대로
6. 캡처: 같은 12장 (`-UiBOnly`)을 다시 찍는다. 회신에 화소 측정값을 적는다:
   - 배경 점 지름과 가로·세로 간격 (두 비율)
   - GREAT!·+960·금색 팝업: 그림자 아래 거리와 외곽선 화소 수
   - FINAL MOVE 안내 글 좌우 끝에서 테두리 안쪽까지 거리
   - 식 글 외곽선이 보이는지
- 순서: #155 추가 요구 8 측정이 공유 트리에서 돌고 있으면 끊지 않는다. 측정이 끝난 뒤에 하거나 따로 작업 트리에서 한다. 공유 트리 브랜치를 바꾸면 회신에 적는다
- 회신 맨 앞에 적을 것: 해시 상수가 바뀜, 폴백 글자 목록, 글 잘림·겹침, 명세에 없는 움직임·연출
- 빌드 없음

**#157 결과 — 병합** ([PR #159](https://github.com/jeongmo-dot/gravity_orb/pull/159) squash `e556757`, 브랜치 `ui-b-hud` 끝 `07555c8`, 2026-11-23 사용자 "병합". 검수는 Claude — Codex 캡처 12장 확대·화소 측정, Claude 재실행 없음):
- 추가 요구 1 확인:
  - 호령 그림자 `round(글 크기 × 0.13)`, 외곽선 `max(2, round(글 크기 × 0.05))`
  - 점수 팝업 그림자 없음·외곽선 `× 0.08`, 식 글 흰 외곽선 2
  - 배경 점을 화면 좌표 (`SCREEN_UV × viewport_size`)로 계산 — Claude 측정: 두 비율 모두 간격 34×34 화면 px, 지름 6 (안티앨리어싱 포함)
  - FINAL MOVE는 테마 주아·띠 폭 맞춤 (Codex 측정: 안쪽 여백 15 화면 px)
  - × → 주아 `x`, 남은 폴백 글자는 `·` 하나
  - 일반 379/379·장기 4/4·성능 5/5, 해시 그대로 (Codex 관측)
- #158에서 볼 것: 판 바닥이 반투명이라 크림 바탕 점이 어두운 판 너머로 희미하게 비친다 (Claude 확대 — 판 안 점이 바탕 34px 격자와 같은 자리). 바둑판 바닥에서 바탕 점이 비치지 않게 하거나, 비치면 회신에 적는다

**#158 요구** (판 — 3D, ~~#157 병합과 #155 추가 요구 8 측정이 끝난 뒤~~ → #157 병합됨 (2026-11-23 `e556757`)·#155 추가 요구 8-2 측정 회신 뒤 (2026-11-23 `fe95b90` 회신 받음 — 시작) — 2026-11-22 사용자 "157과 155 로 추가요구 8 먼저 진행한 다음에 나머지 진행하자"):
1. **판 바닥**: 우주 격자 (중력 쪽으로 휘는 선, `Board3D` 바닥 셰이더) → 바둑판 무늬, 두 색 #F3E6FB·#FDF8FF, 한 변 10칸. 휘어짐 없음
2. **판 틀** (보이는 벽): 지금 금속색 (`METAL_FRAME_COLOR` #26384E) → 흰 띠 16 + 바깥 선 8 `b_line` + 아래 두께 28 `b_depth` (목업 B 판 틀 ×2). 바닥 모서리 32
3. **중력 빛** (중력 쪽 벽이 밝아지는 것, `GRAVITY_GLOW_COLOR` #D7EEFF) → #FF8FB0. 켜지는 때·시간 그대로. #157 뒤로 지금 중력 방향을 알려 주는 표시는 이것뿐이다 — 흰 틀 위에서 보이는지 캡처로
4. 점유율 위험 빛 (`_danger_color()`, 배수 4 이상)·대폭발·청소·밀기 그림은 그대로. 밝은 바닥에서 안 보이는 것이 있으면 회신에 (고치지 않음)
5. 젤리 그림 그대로. 밝은 바닥에서 노랑 L1·시한 숫자 (흰 글)·회색 돌이 구별되는지 캡처로 — 빛·그림자 조정은 하지 않고 회신에
6. 기울기 (`VisualTilt`)·판 크기·물리 벽 위치·입구 그대로 (그림만)
- 테스트: 판 그림 테스트 (`test_space_board_visuals.gd` 등)를 새 기대로, 해시 상수 그대로. 평일 — 전체 회귀
- 캡처 (두 비율): 첫 판·꽉 찬 판·중력 바꾸는 중 (빛)·대폭발 순간·시한 숫자·회색 돌·FINAL MOVE
- 회신 맨 앞에 적을 것: 해시 상수가 바뀜, 물리 벽·판 크기가 바뀜, 밝은 바닥에서 안 보이는 젤리·그림, 명세에 없는 연출을 넣어야 했음

**#158 1차 결과** ([PR #160](https://github.com/jeongmo-dot/gravity_orb/pull/160), 브랜치 `ui-b-board-3d` 끝 `637001c`, 2026-11-23 Claude 검수 — **병합 보류**. Codex 캡처 `219`~`225` 두 비율 14장을 확대·화소로 확인, Claude 재실행 없음):
- 맞는 것:
  - 바닥: 불투명 바둑판 10×10, 두 색 #F3E6FB·#FDF8FF (화소 값 그대로), 둥근 모서리. 판 안 크림 바탕 점 비침 없음 (#157 검수 지적 해결)
  - 중력 빛 #FF8FB0: 쉴 때 (아래 중력, `219` 540×960) 아래 흰 띠 안쪽에 화면 4px 선. 전환 중 (`221`) 오른쪽·아래에 보인다
  - 노랑 L1·시한 숫자·회색 돌·대폭발 반짝이 (`222` — 밝은 칸에서 대비는 낮지만 모양은 보임) 구별된다
  - 우주 격자·중력 휘어짐·금속 모서리 삭제. 물리 벽·판 크기 그대로 (보이는 벽 상자만 바깥으로 8논리 px — 물리와 무관). 해시 그대로, 회귀 379/379·4/4·5/5 (Codex 관측)
- **고칠 것 1 — 분홍 바깥 선이 안 보이고 모서리가 각진다** (목업 B 판: `box-shadow: 0 0 0 8px #fff, 0 0 0 12px #f39ab4, 0 14px 0 12px #d9718f`, 모서리 16 — 목업 px):
  - 쉴 때 (`219` 540×960) 화소: 왼쪽·오른쪽·위 모두 크림 → 흰 12px → 바둑판. **#F39AB4 바깥 선이 네 변 어디에도 없다.** 아래는 흰 5 → 중력 빛 4 → 흰 2 → #D9718F 두께 15. 목업 (540 폭 화면)은 흰 8 + 분홍 4 + 아래 두께. 540×1170도 같다
  - 기울었을 때 (`224`·`225` 두 비율): 왼쪽 위 모서리에 흰 사각형 끝이 둥근 틀 밖으로 계단처럼 튀어나오고, 분홍 선은 변 일부에만 보인다
  - 원인 (Claude 코드 읽기): 보이는 흰 벽 `BoxMesh` (깊이 0.28, `Board3D.gd` `_add_visual_wall()`)가 뒤쪽 둥근 판 (`FrameBand`·`FrameOutline`·`FrameDepth`, z −0.38~−0.40) 앞에 있어, 원근 카메라에서 상자 앞면이 더 크게 비쳐 바깥 선을 덮는다. 상자 끝은 각져 있어 기울면 모서리 밖으로 보인다
- **고칠 것 2 — 위험 빛 캡처가 없다**: 명세 4 ("점유율 위험 빛 그대로, 밝은 바닥에서 안 보이는 것이 있으면 회신에")를 볼 캡처가 없다. `220` 꽉 찬 판은 위험 상태를 켜지 않았다 (`capture_screens.gd` 약 406행 — `set_danger_state` 없음, 틀 바깥 화소 크림 그대로). 캡처 목록에 위험 상태를 넣지 않은 것은 Claude 명세 빠뜨림

**#158 추가 요구 1** (2026-11-23, 같은 브랜치 `ui-b-board-3d`·같은 PR. 평일 — 전체 회귀):
1. **판 틀을 목업처럼**: 실제 창에서 쉴 때와 가장 기울었을 때 모두 — 네 변에 흰 띠 16 + 분홍 바깥 선 8 (#F39AB4)이 보이고 (540 폭 화면에서 흰 8·분홍 4px), 아래는 그 밖으로 두께 28 (#D9718F). 띠·선 모서리는 바닥 모서리 32에 이어서 둥글다 (띠 48·선 56 — 지금 `_add_frame_layer()` 반지름 그대로). 각진 상자 끝이 둥근 틀 밖으로 보이지 않는다
   - 방법은 Codex가 고른다 (예: 보이는 흰 상자를 그리지 않고 둥근 판이 흰 띠를 맡게, 또는 상자를 틀 판과 같은 깊이로 납작하게). 중력 빛·위험 빛이 붙어 있는 노드는 그대로 동작해야 한다
   - 물리 벽 위치·판 크기·기울기·입구 그대로. 해시 그대로
2. **중력 빛**: 고친 틀에서도 지금처럼 흰 띠 안쪽에 #FF8FB0 선으로 보이는지 — 특히 쉴 때 아래 중력에서 아래쪽 진분홍 두께와 구별되는지 회신에 (고치지 않음 — 안 보이면 알림)
3. **위험 빛 캡처 추가**: 꽉 찬 판에 위험 상태 ×1.5 (호박색)·×4 (빨강)를 켠 캡처 두 장씩 (두 비율). 흰 틀·크림 바탕에서 보이는지 회신에 (고치지 않음)
4. 캡처 (두 비율): `219`~`225` 다시 + 위험 두 장. 회신에 **화소 측정**: 쉴 때 (`219`)와 기운 캡처 하나에서 네 변 가운데의 흰 띠·분홍 선·아래 두께 폭 (화면 px), 모서리 확대 한 장씩
5. 테스트: 판 그림 테스트 새 기대 (틀 층 순서·크기), 해시 그대로, 전체 회귀
- 회신 맨 앞에 적을 것: 해시 상수가 바뀜, 물리 벽·판 크기가 바뀜, 분홍 선이 어느 변·어느 기울기에서든 안 보임, 위험 빛이 안 보임
- 순서: 이 추가 요구를 먼저 하고, #155 추가 요구 8-3 (측정)은 그 회신 뒤에 시작한다 (공유 트리)

**#158 결과 — 병합** ([PR #160](https://github.com/jeongmo-dot/gravity_orb/pull/160) squash `daf0e24`, 브랜치 `ui-b-board-3d` 끝 `1e7dbe5`, 2026-11-23 사용자 "병합". 검수는 Claude — Codex 캡처 `219`~`227` 두 비율 18장·모서리 확대 4장을 확대·화소 측정, Claude 재실행 없음):
- 추가 요구 1 확인:
  - 보이는 흰 벽 `BoxMesh`를 그리지 않고 (노드는 중력·위험 빛 앵커로 남김) 둥근 `FrameBand`·`FrameOutline`·`FrameDepth`가 틀을 맡는다. 중력 빛은 z −0.31로 틀 가까이
  - Claude 화소 (540×960·540×1170 같음): 쉴 때 (`219`) 왼쪽·오른쪽·위 분홍 #F39AB4 4 + 흰 8 화면 px, 아래 흰 띠 안 중력 빛 #FF8FB0 3 + 경계 2, 분홍 선 4, #D9718F 두께 15. 가장 기울었을 때 (`224`) 분홍 4 + 흰 8, 모서리 둥글고 각진 상자 끝 없음 — 목업 B (흰 8·분홍 4)와 같다
  - 위험 빛 ×1.5 호박색 (`226`)·×4 빨강 (`227`) 흰 틀·크림 바탕에서 보인다
  - 일반 379/379·장기 4/4·성능 5/5, 해시 그대로 (Codex 관측)
- 사용자에게 알린 것 (고치지 않음): 아래 중력일 때 중력 빛 (3px)이 비슷한 분홍 바깥 선과 1px 떨어져 나란해 은은하다 — #157 뒤 유일한 중력 표시라 플레이에서 안 보이면 굵기·색을 다시 본다. 위험 빛은 변마다 사각형이라 모서리가 각지고 겹친다 (원래 모양)

### 12-ONE.48 캡처 크기 검사 — 요청한 비율과 다르면 실패 (#160)
사용자 (2026-11-24, #155 병합 뒤 "캡처 도구가 요청한 비율과 다른 크기로 찍어도 통과하는 문제"를 듣고): **"고쳐줘"**. 인박스 번호 #160은 GitHub [PR #160](https://github.com/jeongmo-dot/gravity_orb/pull/160) (#158 판)과 다르다

**본 것** (#155 추가 요구 10 검수, §12-ONE.45 "추가 요구 10 결과"):
- `artifacts/screens/540x960/`과 `540x1170/`의 `228_jelly_gap2_l8_l9_l10.png`가 같은 파일 (md5 `ef1005be…`)이고 크기가 **540×749**다. `229` 확대도 두 폴더가 같은 파일이다. 같은 폴더의 `219`~`227` (2026-11-23)은 540×960·540×1170으로 맞다
- `tests/capture_screens.ps1`은 비율마다 `--windowed --resolution 540x960` (또는 `540x1170`)으로 Godot를 띄운다 (`project.godot`: 기본 뷰포트 1080×1920, 창 540×960, `canvas_items`·`expand`). 저장되는 그림은 창 크기라 창이 요청한 높이를 받지 못하면 그 크기로 저장된다. Claude 추정: 그때 화면 (쓸 수 있는 영역)이 창보다 낮아 창이 줄었다
- 지금 검사가 놓치는 것:
  - `tests/spike/capture_screens.gd` `_capture()` (약 3213행)·`_capture_zoom()` (약 3271행)·`_capture_timed_number_zoom()`은 뷰포트 그림 크기를 보지 않고 저장한다
  - 래퍼는 기대 파일이 **있는지**만 본다 (약 330행 `Test-Path`). 크기를 보지 않고, 이번 실행이 만든 파일인지도 보지 않아 예전 실행의 파일이 남아 있으면 통과한다
  - 회신의 "두 비율 실제 창"은 이 검사들을 믿고 적혔다

**요구:**
1. **찍기 전에 크기 확인 (GDScript)**: 래퍼가 비율마다 기대 크기를 넘긴다 (예: `--capture-expected-size=540x960`). 전체 화면 캡처와 확대·숫자 확대 캡처의 원본 (`get_viewport().get_texture().get_image()`)이 기대 크기와 다르면 **저장하지 않고** 실패한다
   - 출력: `CAPTURE_SIZE_MISMATCH file=… expected=540x960 actual=540x749` + 그때 화면 정보 (`DisplayServer.screen_get_usable_rect()`·`screen_get_scale()`·`window_get_size()`)
   - 실패 경로는 기존 `_fail()`처럼 종료 코드 0이 아니게 끝나고, 임시 저장 파일 복구도 기존처럼 한다
   - 기대 크기 인자가 없으면 (래퍼 없이 손으로 띄울 때) 지금처럼 검사 없이 찍는다
2. **래퍼 검사 (PowerShell)**: 비율마다 실행이 끝난 뒤
   - 전체 화면 기대 파일 (`$expectedFiles`)의 PNG 머리 (IHDR) 폭·높이가 그 비율의 `Resolution`과 같아야 한다. 확대 파일 (`$expectedZoomFiles`, 480×480)은 480×480인지 본다
   - **이번 실행이 쓴 파일만 통과**: 실행 시작 시각보다 나중에 쓰인 파일이어야 한다 (또는 실행 전에 기대 파일을 지운다 — `artifacts/`는 git 밖이다. 어느 쪽인지 회신에)
   - 어긋나면 파일·기대·실제를 적고 `throw` (종료 코드 0 아님)
   - `SCREEN_CAPTURE_RESULT` 줄에 실제 크기를 함께 적는다
3. **원인 확인과 제 크기로 찍기**: 이 PC에서 540×960·540×1170 창이 왜 540×749가 됐는지 확인해 회신에 적는다 (화면 해상도·배율·쓸 수 있는 영역)
   - `tests/` 안에서만 고쳐 화면이 작아도 요청한 크기의 실제 창으로 찍을 수 있으면 그렇게 한다 (예: 시작 뒤 창 크기·위치를 다시 정하기). 렌더 경로를 바꾸는 방법 (보이지 않는 `SubViewport`에 따로 그리기 등)은 쓰지 않는다 — 실제 게임 창 그림이어야 한다
   - 이 PC에서 안 되면 억지로 맞추지 말고 1·2의 실패로 멈추게 둔 뒤, 실패 출력과 필요한 화면 높이를 회신에 적는다
4. **지금 남은 캡처 훑기**: `artifacts/screens/540x960/`·`540x1170/` 아래 전체 화면 PNG (`zoom/` 폴더와 확대 파일 제외) 가운데 크기가 폴더 이름과 다른 파일 목록을 회신에 적는다. 고치지는 않는다 (다시 찍는 것은 5의 `228`·`229`만)
5. **`228`·`229` 다시 찍기**: `-Gap2DefaultsOnly`로 두 비율. 3에서 제 크기가 나오면 두 폴더의 `228`이 540×960·540×1170이고 md5가 달라야 한다. 안 나오면 실패 출력을 회신에 적는다
6. 테스트 (평일):
   - 정상 경로: 5의 실행 (종료 코드, `SCREEN_CAPTURE` 줄의 크기)
   - 크기 다름 경로: 일부러 기대 크기를 틀리게 넘겨 (예: Godot를 `--capture-expected-size=540x961`로 직접 띄움) 실패하는지 — 종료 코드, `CAPTURE_SIZE_MISMATCH` 줄, 파일이 저장되지 않았는지
   - 예전 파일 경로: 기대 파일이 이미 있는데 실행이 실패하면 래퍼도 실패하는지
   - `tests/run_tests.ps1` 전체 한 번과 headless 스모크 (게임 코드는 안 바뀌므로 해시 그대로여야 한다)
7. 빌드 없음
- 건드리지 말 것: 게임 코드 (`scripts/`·`scenes/`)·`project.godot`·`config/`, 캡처 장면의 내용·구도·이름 (크기 검사 외), 다른 캡처 묶음 다시 찍기, 사용자 저장 파일, `build/windows/`, `docs/` (회신 파일 제외)
- 브랜치: main에서 새 브랜치 → PR
- 회신 맨 앞에: 이 PC에서 두 비율 크기가 나오는지 (안 나오면 이유와 필요한 화면 높이), 4의 크기 다른 파일 수, 게임 코드·`project.godot`를 고쳐야만 했던 것, 해시가 바뀜

**#160 검수 (Claude, 2026-11-26, PR [#161](https://github.com/jeongmo-dot/gravity_orb/pull/161) `3522714`) — 병합 보류, 추가 요구 1**
- 된 것:
  - GDScript `_capture_source_size_matches()`가 `_capture()`·`_capture_zoom()`·`_capture_timed_number_zoom()`의 원본 그림을 저장 전에 본다. 인자가 없으면 그대로, 어긋나면 `CAPTURE_SIZE_MISMATCH`와 화면 정보를 찍고 종료 코드 1
  - 래퍼는 실행 전에 그 실행의 기대 파일을 지우고, 실행 뒤 PNG 머리 (IHDR) 크기를 본다
  - 원인 (Codex 관측): 화면 1024×768·작업 영역 1024×720에서 장식된 창이 540×749로 줄었다. 캡처 때만 테두리 없는 창 + `window_set_size()`로 요청 크기를 맞춘다. 렌더 경로는 그대로
  - `-Gap2DefaultsOnly` 결과 — Claude가 파일 머리·md5를 읽고 그림을 봤다: `228` 540×960 (md5 `37c298ed…`)·540×1170 (`53225875…`), `229` 두 비율 480×480. L8 보통·L9 반짝·L10 `><`, 잘림 없음, 1170 쪽은 세로 여백이 더 있다
  - `run_tests.ps1` 392/392, 해시 그대로, 게임 코드 변경 0
- **문제 — 스위치 없는 기본 실행 (전체 캡처)이 늘 실패한다.** Codex가 실제로 돌린 것은 `-Gap2DefaultsOnly`뿐이다:
  1. 래퍼는 `$expectedFiles`의 모든 파일을 비율 크기로 본다. 그런데 기본 목록에 `_capture_zoom()`이 루트에 쓰는 확대 6장 (`20_jelly_yellow_cheek_zoom.png`~`25_jelly_max_effect_zoom.png`, 480×480)이 있다 → `20`에서 `Capture size mismatch … expected=540x960 actual=480x480`
  2. 래퍼는 `$expectedZoomFiles`를 모두 480×480으로 본다. 그런데 기본 목록의 숫자 확대 5장 (`zoom/199·200·205·207·210_…_5x.png`)은 `_capture_timed_number_zoom()`이 48px를 5배로 키운 **240×240**이다 (지금 파일도 240×240 — Claude가 머리를 읽어 확인)
  - 2는 Claude 명세 탓이다: 요구 2에 "확대 파일 (`$expectedZoomFiles`, 480×480)"이라고 `_capture_zoom()`만 보고 적었다. 1은 Codex가 요구 4 훑기에서 `_zoom` 파일을 뺐으면서 기본 목록 검사에는 그대로 둔 것이다
  - 참고: `zoom/219_ui_b_board_rest_corner_5x.png`·`zoom/224_ui_b_board_tilt_corner_5x.png` (280×280)은 어느 목록에도 없어 검사되지 않는다. `-TimedOnly`는 확대 목록을 비워 숫자 확대를 보지 않는다

**#160 추가 요구 1** (같은 브랜치·같은 PR. 2026-11-26 목요일 — 평일. #161보다 먼저):
1. **파일마다 기대 크기를 목록에 적는다**: 이름 패턴으로 짐작하지 않는다. 예: `@{ Path = "20_jelly_yellow_cheek_zoom.png"; Size = "480x480" }`, 전체 화면은 `Size`를 비워 비율 `Resolution`. 종류별 크기:
   - 전체 화면 = 비율 (540×960 / 540×1170)
   - `_capture_zoom()` 출력 = 480×480 (`20`~`25`, `229`)
   - `_capture_timed_number_zoom()` 출력 = 240×240 (48 × 5)
   - UI B 모서리 `_5x` = 그 함수의 출력 크기 (지금 파일 280×280)
   - 확대 크기를 GDScript가 정하는 곳 (함수·상수)을 래퍼 목록 옆 주석에 적는다
2. **모드마다 목록이 그 모드가 쓰는 파일을 다 담는다**: 기본·`-TimedOnly`·`-UiBOnly`·`-UiBBoardOnly`·`-Gap2DefaultsOnly`. 지금 빠진 것 (`-TimedOnly`의 숫자 확대 5장, `-UiBBoardOnly`의 모서리 확대 2장 — 그 모드가 쓴다면)을 더한다. 실행 전 지우기도 같은 목록으로
3. **다섯 모드를 모두 실제로 돌린다** (두 비율): 모드·비율별 종료 코드, 검사한 파일 수 (전체 화면 / 확대), 크기 다름 0. 기본 실행은 전체 캡처라 오래 걸린다 — 평일이라 돌린다. 실패하면 첫 실패 줄을 회신 맨 앞에
4. 크기 다름 경로 하나 더: 확대 파일 크기가 다를 때 래퍼가 실패하는지 (예: 숫자 확대 기대를 일부러 480×480으로 바꿔 한 번 — 끝나면 되돌림)
5. 래퍼만 바뀌면 `run_tests.ps1`는 생략한다. GDScript를 고치면 `run_tests.ps1` 한 번
6. 빌드 없음
- 건드리지 말 것: 지금과 같다 (게임 코드·`project.godot`·`config/`, 캡처 장면 내용·구도·이름, 사용자 저장 파일, `build/windows/`, `docs/` (회신 파일 제외))
- 회신 맨 앞에: 다섯 모드 가운데 실패한 것, 목록에 없던 파일을 쓰는 모드

**#160 추가 요구 1 검수 (Claude, 2026-11-26, PR [#161](https://github.com/jeongmo-dot/gravity_orb/pull/161) `b5a8251`) — 통과, 사용자 "병합" 대기**
- 래퍼 (`4945442`): 목록 항목마다 기대 크기 — 전체 화면 = 비율, `_capture_zoom()` 출력 (`20`~`25`·`229`) = 480×480, `_capture_timed_number_zoom()` 출력 5장 = 240×240 (크기를 정하는 함수를 주석에). 모드는 하나만 (`-Gap2DefaultsOnly` > `-UiBBoardOnly` > `-UiBOnly` > `-TimedOnly` — 장면 쪽 우선순위와 같음), 실행 전 지우기와 검사가 같은 목록. 기본 목록에 `211`·`212` 추가. `-TimedOnly`도 두 비율. UI B 모서리 `zoom/219`·`224` `_5x` (280×280)는 지금 장면이 쓰지 않는 예전 파일이다 (Codex 확인)
- 확대 크기 다름 경로: `229` 기대를 240×240으로 바꾸면 래퍼가 `expected=240x240 actual=480x480`으로 실패 (끝나고 되돌림)
- 기본 실행은 처음에 크기가 아니라 **기존 장면 검사 세 곳**에서 실패했다 (`4945442` 회신). 원인 (Claude가 코드로 본 것):
  - K0·K4 대폭발 장면은 L8+L8 쌍인데, #155 추가 요구 9 기본값 (대폭발 9·짝 10)에서는 터지지 않는다
  - 볼터치 `20`~`22`는 L5 (문턱을 5로 낮춤)에서 `><` 얼굴 볼 자리와 고정 색을 봤다. 추가 요구 10 얼굴 맞바꾸기 뒤로 그 젤리는 반짝 얼굴이다
  - 시한 성공 장면은 합친 뒤 없어진 `first`를 읽었다
  - → #155 병합 뒤 스위치 없는 기본 전체 캡처가 끝까지 돈 적이 없었다. 이제는 종료 코드로 드러난다
- 장면 검사 수리 (`b5a8251`): 사용자가 Codex에 직접 요청했다. 명세의 "캡처 장면 내용 건드리지 말 것" 밖이지만 사용자 결정이다. 바뀐 것은 `tests/spike/capture_screens.gd`의 검사 쪽뿐이고, 장면 구도·이름은 그대로다
  - 시한 성공: 합치기 전에 기대 레벨을 계산한다 (순서만 바뀜)
  - K0·K4: 반응 한 번 동안만 대폭발 문턱 8·짝 조건 0, 끝나면 되돌린다. 충격 비교 장면이라 옛 L8 쌍을 유지한다. 실제 게임 규칙에서는 L8+L8이 터지지 않는다
  - 볼터치: 얼굴을 숨긴 몸 픽셀에 반짝 얼굴 볼 (`MAX_BLUSH_*`, 알파 0.45)을 합성한 기대값과 비교한다. 허용 12 그대로 (실제 최대 차 1). `><` 얼굴 볼 (L10)은 픽셀 검사가 없어졌다 — 필요하면 나중에 L10 장면으로 더한다
- Claude 확인 (다시 실행하지 않고 Codex 산출물로):
  - 두 비율 폴더 PNG 머리: 전체 화면은 각 폴더 비율, 480×480 7장, 240×240 5장, 280×280 2장 (위 예전 파일)
  - 두 비율에서 바이트가 같은 파일 8장 (`20`~`22`, 숫자 확대 5장): 쓴 시각이 비율마다 다르다 (23:11·23:12). 1170은 세로만 늘어 화면 배율이 같으므로 확대 조각이 같을 수 있다 (`228`에서 세로 여백만 늘어난 것과 맞음). 나머지 357장은 다르다
  - 그림: `20` (L5 노랑 반짝 얼굴, 볼 자리 맞음), `203_jelly_timed_success_after_bonus` (합친 젤리 하나), `137` K4 (540×960)·`130` K0 (540×1170) 대폭발 — 이상 없음
- 수치 (Codex): 기본 두 비율 `exit=0 ratios=2 files=426` (비율마다 전체 202·확대 11, 목록과 실제 출력 차이 0), 네 선택 모드 두 비율 종료 0 (`4945442` 때 — 장면 수리는 그 모드들이 부르는 함수를 건드리지 않음), `run_tests.ps1` 392/392, GAP2 해시 `d49a9d7b…` 그대로, 게임 코드 변경 0
- 참고: 이번 실행 화면은 작업 영역 2560×1392라 1024×720 화면의 테두리 없는 창 경로는 다시 타지 않았다. 크기가 어긋나면 이제 실패로 멈춘다
- Done-when 모두 충족 → 사용자 "병합" (2026-11-26) → squash 병합 `b49ab20` (PR #161). 로컬 브랜치 `capture-size-validation` 삭제, 원격 브랜치는 남김. 새 설정 필드가 없어 §4·기획서는 그대로. 다음: #161

### 12-ONE.49 터치 소폭발 L5부터·L3 두 개로 나뉨 (#161)·터치할 수 있는 젤리 표시 (#162)
사용자 (2026-11-25, #155 병합 `d44a166` 뒤): **"L9 와 L10 차이가 적어서 문제인것 같아 소폭발 조건을 대폭 낮춰야 할 것 같아"** → Claude 질문 (문턱: L5~L8 봇 측정 뒤 고르기 (Claude 추천) / L7·L6·L5 바로, 표시: 지금 그대로 (Claude 추천) / 표시 넣기) → 사용자 **"L5로 바로"**, **"표시 넣기"**. 인박스 번호 #161·#162는 GitHub PR 번호와 다르다
- Claude 해석 (질문에 적어 보임): 지금은 L9가 되자마자 "터치해서 일반 폭발"과 "L10까지 키워 대폭발" 가운데 하나만 고를 수 있어 일반 폭발이 늦다 — 추가 요구 8-3에서 첫 일반 폭발 중앙값 55.5~59턴, 가장 긴 공백은 판 시작부터 첫 L9까지 (§12-ONE.45)
- 측정 없이 바꾼다 (사용자 선택). Claude가 본 위험: 터치가 훨씬 일찍·자주 되고 터치마다 색 청소가 L1을 치우므로 판이 더 길어질 수 있다 (P6에서 바로 터치하는 봇은 이미 600턴 안에 잘 안 끝났다). 일찍 터뜨리면 L9·L10이 덜 생겨 대폭발도 줄 수 있다. 판 길이·대폭발은 플레이에서 보고, 필요하면 그때 잰다
- 대폭발 규칙 (다른 색 L9+L10·L10+L10)과 얼굴은 그대로
- **시한 젤리 터치 막기** (같은 날 추가): 사용자가 "안전할까? 좋은 선택일까?"를 물었고, Claude가 코드에서 명세 빈틈을 찾아 알렸다 — 시한 젤리는 L5로 놓인다 (`jelly_timed_level` 5). 터치 후보 조건 `CollisionResolver.is_jelly_tap_blast_candidate()`는 굳은 젤리만 빼고 (`_is_valid_reaction_orb()`의 `is_timed_stone`) 숫자가 도는 시한 젤리는 빼지 않는다. 그래서 문턱 5에서는 놓이자마자 터치로 없앨 수 있어 "숫자 안에 합치기" 긴장이 사라진다. 사용자 **"시한 젤리 터치는 당연히 막아야하지"** → #161 요구 2
- Claude가 같이 물은 "#161에 봇 비교 (터치 문턱 5·7·9) 붙이기"에는 사용자가 따로 답하지 않았다. 그래서 처음 선택 ("L5로 바로" — 측정 없음)을 유지한다
- **터치하면 L3 두 개로 나뉨** (같은 날 추가): 사용자 **"l5 그대로 하되 효과는 아예 사라지는게 아니라 작은 l3로 나뉘는 걸로 하는건 어때?"** → Claude 질량 표와 질문 → 사용자 조각 수 **"항상 2개"**, 조각 색 **"서로 다른 색"** → #161 요구 3
  - Claude 근거 (추정): 공 상한 6에서 한 턴에 들어오는 질량은 약 6.6 (6개 × 평균 1.1 — L1 90%·L2 10%). 터치한 젤리가 사라지면 L5 터치가 −7이라 들어오는 양과 비슷해, 매 턴 터치하면 판이 차지 않는다. 두 조각으로 나뉘면 작은 터치는 판을 거의 비우지 않고 (판이 끝난다), 크게 키운 터치일수록 자리가 많이 난다 (키울 이유)
  - 조각 색 (Claude가 정함 — 사용자 "서로 다른 색"): 하나는 **터치한 젤리 색**, 하나는 **그다음 색**. 같은 색 두 조각은 서로 닿으면 바로 다시 합쳐 L4가 된다 (같은 색·레벨 차 2 이내, 결과 레벨 = 질량 합 6 → L4). 새 난수를 쓰지 않는다 — 터치가 NEXT 예고를 바꾸지 않게 한다

| 터치한 레벨 | 질량 | 조각 | 남는 질량 | 판에서 빠지는 질량 (지금은 전부) |
|---|---|---|---|---|
| L5 | 7 | L3 × 2 | 6 | 1 (지금 7) |
| L6 | 11 | L3 × 2 | 6 | 5 (지금 11) |
| L7 | 17 | L3 × 2 | 6 | 11 (지금 17) |
| L8 | 27 | L3 × 2 | 6 | 21 (지금 27) |
| L9 | 42 | L3 × 2 | 6 | 36 (지금 42) |
| L10 | 64 | L3 × 2 | 6 | 58 (지금 64) |

| 레벨 | 얼굴 | 터치 (일반 폭발) | 다른 색과 닿으면 |
|---|---|---|---|
| L4 이하 | 보통 | 없음 | 없음 |
| L5~L8 | 보통 (#162에서 표시를 더함) | **됨 — L3 두 개로 나뉨** (지금은 안 됨) | 없음 |
| L9 | 반짝 | 됨 — L3 두 개로 나뉨 (지금은 사라짐) | 상대가 L10이면 대폭발 (L9끼리는 아무 일 없음) |
| L10 | `><` | 됨 — L3 두 개로 나뉨 (지금은 사라짐) | L9·L10과 대폭발 |
| 시한 젤리 (숫자가 남음, 지금 L5로 놓임) | 보통 + 숫자 | **안 됨** (레벨 상관없이 — 요구 2) | 지금 규칙 그대로 |

- 터치 점수는 지금 식 그대로 (터진 젤리 레벨 점수 × `jelly_tap_blast_score_factor` 0.5 + 색 청소 점수): L5 7·L6 11·L7 17·L8 27·L9 42·L10 64. 조각은 점수가 없다
- 대폭발 (L9+L10·L10+L10)은 나뉘지 않는다 — 지금 그대로

**#161 요구** (2026-11-25 수요일 — 평일 검증. main에서 새 브랜치 → PR. 공유 트리라 #160 추가 요구 1 (§12-ONE.48)을 마치고 그 PR을 갱신한 뒤 시작. 이미 시작했으면 같은 브랜치에 더한다. 여러 판 봇 측정 없음 — 사용자가 측정 없이 고름):
1. **값**: `jelly_tap_blast_min_level` 9 → **5** — `GameConfig.gd` 선언 기본값과 `default_config.tres` 둘 다. 다른 값은 그대로
2. **시한 젤리 터치 막기** (사용자 "시한 젤리 터치는 당연히 막아야하지"): `CollisionResolver.is_jelly_tap_blast_candidate()`의 기본 조건에 "숫자가 남은 시한 젤리가 아님" (`not orb.is_timed`)을 더한다. 레벨·색·문턱 값과 상관없이 숫자가 도는 동안은 후보가 아니다. 새 설정 필드는 만들지 않는다
   - 이 함수 하나가 터치 판정 (`TurnManager.on_tap()` — 후보만 고르므로 시한 젤리는 건너뛰고, 반지름 + 여백 안의 다른 후보가 있으면 그것을 고른다), `try_tap_blast_orb()`, 봇 후보 (`tests/spike/run_jolt_3d_measurement.gd`)를 모두 거른다. 다른 곳에 따로 조건을 두지 않는다. 후보 판정을 거치지 않고 레벨만 보는 곳을 찾으면 회신에
   - 시한 젤리를 눌러도 아무 일 없다 (턴 안 씀, 소리·연출·안내 없음) — 지금 L4를 누를 때와 같다
   - 시한 성공 (숫자 0 전에 합침)의 결과 젤리는 `clear_timed()`로 보통 젤리가 되므로 문턱 이상이면 터치된다. 굳은 젤리는 지금처럼 안 된다
   - 시한 젤리가 밀리거나, 청소·대폭발에 휘말리는 규칙은 그대로
   - 문턱 9에서는 시한 젤리가 L5로 놓이고 합치면 시한이 풀리므로 동작이 같아야 한다 — 회귀 해시가 이 요구 때문에 바뀌면 회신 맨 앞에
3. **터치하면 L3 두 개로 나뉨** (사용자 "작은 l3로 나뉘는 걸로" → "항상 2개"·"서로 다른 색"): 새 필드 `jelly_tap_split_level` (int, 기본 **3**)·`jelly_tap_split_count` (int, 기본 **2**). `jelly_tap_split_level` > 0이고 `jelly_tap_split_count` > 0이면, `CollisionResolver.apply_jelly_tap_blast()`에서 터치한 젤리가 사라지는 경우 (지금 `_board.remove_orb(orb)` 쪽 — 기본 색 효과 배정 BOMB·QUAKE·REST·MAGNET·NONE 모두) 그 자리에 조각을 놓는다. 0이면 지금처럼 사라지기만 한다 (= 0.16.37)
   - 조각: 레벨 `jelly_tap_split_level`, `jelly_tap_split_count`개. 레벨과 상관없이 같은 수다 (L5~L10 모두 L3 × 2). 시한·굳음 아님, 보통 젤리
   - 색: 첫 조각은 터치한 젤리 색. 둘째부터는 **활성 색** (`spawn_color_weights` 값 > 0인 색 번호) 가운데 터치한 색 다음 번호부터 차례로 (끝에서 0으로 돈다), 터치한 색은 건너뛴다. 기본 (6색 모두 활성): 분홍 0 → 0·1, 색 5 → 5·0. 활성 색이 터치한 색 하나뿐이면 모든 조각이 그 색이다. 난수를 쓰지 않는다
   - 자리: 터치한 젤리 중심을 지나고 **지금 중력에 수직인 선** 위에 중심 대칭으로 늘어놓는다 (2개면 중심 ± L3 반지름 — 서로 맞닿음). 판 안으로 자르기는 `TurnManager._spawn_timed_burst()`와 같은 식 (중심이 `board_size ÷ 2 − 조각 반지름` 안)
   - 조각은 **유령으로 시작** (`enter_ghost_state(Config.data.ghost_alpha)`, 속도 0) — 겹침은 지금 유령 규칙대로 풀린다. 조각은 이 터치의 밀기·흔들기를 받지 않도록 밀기 (`apply_blast_with_radius_factor`)·흔들기 (`apply_tap_quake`) **뒤에** 놓는다. 보라 끌어당기기 (`start_tap_magnet`)는 시간 효과라 조각도 받아도 된다
   - 진단 이벤트 `tap_split`. 반응 결과에 조각 정보를 넣을지는 Codex가 정해 회신에
   - 점수·콤보·턴 쓰기·색 청소·안내는 그대로. 조각은 점수·생성 통계에 들지 않는다 (측정 요약에 따로 셀지는 Codex가 정해 회신에)
   - 연출·소리는 더하지 않는다 — 지금 터치 연출 그대로이고, 조각은 유령으로 나타난다. 고리 금지
   - 옛 값 묶음 (회귀 해시 M·B·C8 등 예전 동작을 고정하는 묶음)은 `jelly_tap_split_level` 0으로 둔다 — 해시 그대로여야 한다
4. **그 밖의 코드·그림·소리·안내는 바꾸지 않는다** — 터치 문턱을 읽는 곳이 값을 따른다: 터치 판정, 색 청소 효과, 색 효과 안내 글과 처음 뜨는 때 (`TurnManager.gd` 약 365행), 봇. 터치 연출은 지금처럼 그 레벨 대폭발 연출의 절반 세기 — L5~L7에서 어떻게 보이는지는 캡처로 본다. 문턱을 읽지 않고 레벨 숫자를 박아 둔 곳, "사라진다"는 뜻의 안내 글을 찾으면 고치지 말고 회신에 적는다
5. 얼굴·판 위 깜빡임·NEXT 예고는 대폭발 문턱 (9)을 따르므로 그대로다 — L5~L8은 보통 얼굴. 표시는 #162 (시안을 고른 뒤 명세)
6. 측정 래퍼는 기본 −1 (게임 기본값을 따름 — #155 추가 요구 9)이라 새 값을 따른다. 새 필드 두 개에 측정 인자 (`--jelly-tap-split-level`·`--jelly-tap-split-count`, 기본 −1 = 게임 기본값)를 더한다. 측정 스모크 1판으로 요약의 실제 설정이 터치 5·나뉨 L3 × 2·대폭발 9·짝 10·공 상한 6·레벨 차 2인지 본다
7. **테스트** (평일 — 풀테스트에 가깝게):
   - `test_config.gd` 기본값 (터치 5, 나뉨 3·2)
   - 시한 젤리 (요구 2): 기본 설정에서 숫자가 남은 시한 L5는 `is_jelly_tap_blast_candidate()` false, `try_tap_blast_orb()` false (턴·`turn_index` 그대로). 시한 젤리와 보통 L5가 겹친 자리를 `on_tap()`으로 누르면 보통 L5가 터진다. 시한 성공 결과 젤리는 후보다. 굳은 젤리는 후보가 아니다. 문턱을 1로 낮춰도 시한 젤리는 후보가 아니다
   - 나뉨 (요구 3): 기본 설정 L5 터치 → 터치한 젤리는 없고 L3 두 개 (색 = 터치한 색·다음 활성 색, 시한 아님, 유령 시작, 속도 0, 지금 중력에 수직 대칭), 점수는 지금 식 그대로, `turn_index` +1. L10 터치도 L3 두 개. 색 5 터치 → 5·0. 활성 색이 하나뿐이면 두 조각 모두 그 색. 판 가장자리 터치 → 조각 중심이 판 안. `jelly_tap_split_level` 0 → 조각 없음 (지금 동작). 조각은 터치 후보가 아니다 (L3 < 5)
   - 터치 문턱 9에 기대던 테스트를 새 기본에 맞춘다. 예상: `test_rules.gd` `test_jelly_default_blast_and_tap_thresholds` (L5 터치 됨·L4 안 됨), `test_callouts.gd` 안내 글 "L9:" → "L5:", `test_jolt_3d.gd` 터치 경계·터치 뒤 젤리 수, 회귀 시나리오가 터치를 쓰면 GAP2 기본 해시. 고친 테스트를 회신에 (파일·테스트 이름·옛 기대 → 새 기대)
   - 전체 회귀 (일반·장기·성능)와 headless 스모크
8. **캡처** (실제 창, 두 비율 — #160 크기 검사가 들어간 뒤면 그 검사로): 처음 뜨는 색 효과 안내 (글이 L5), L5 터치 소폭발 순간과 조각이 보이는 직후, L7 터치 소폭발 순간, L10 터치 직후 (조각 두 개)
9. 빌드 없음 (사용자가 요청할 때만)
- 건드리지 말 것: 다른 값·규칙 (요구 2·3 말고), 대폭발, 얼굴·그림·소리·안내 글 (값을 따라 바뀌는 숫자 말고), 고리 금지, 사용자 저장 파일, `project.godot` 버전·`build/windows/`, `docs/` (회신 파일 제외)
- 회신 맨 앞에: GAP2 기본 해시 밖의 해시가 바뀜, 위 예상 목록 밖의 테스트를 고침, 레벨 숫자를 박아 둔 곳, 후보 판정을 거치지 않는 터치·봇 경로, 측정 스모크 설정이 다름, 판 밖 이탈·관통 30px 이상, 조각이 놓인 턴에 판 밖 이탈·1.5초 강제 안정
- 그 뒤: Claude 검수 → 사용자 "병합" → squash 병합. §4 (`jelly_tap_blast_min_level` 행, 새 필드 행)와 기획서는 Claude가 병합 때 고친다

**#161 검수 (Claude, 2026-11-27, PR [#162](https://github.com/jeongmo-dot/gravity_orb/pull/162) `acbe514`) — 병합 보류, 추가 요구 1**
- 된 것 (Claude가 diff로 봄):
  - 값: `jelly_tap_blast_min_level` 5, 새 필드 `jelly_tap_split_level` 3·`jelly_tap_split_count` 2 — `GameConfig.gd` 선언과 `default_config.tres` 둘 다
  - 요구 2: `is_jelly_tap_blast_candidate()` 기본 조건에 `not orb.is_timed` 한 줄. 터치 판정·`try_tap_blast_orb()`·봇이 이 함수를 거친다
  - 요구 3: `apply_jelly_tap_blast()`에서 원본이 사라질 때만 (`not source_survives`) `_spawn_jelly_tap_fragments()`를 부른다. 순서 = 원본 제거 → 밀기·흔들기 → 굳은 젤리 깨기 → 조각. 끌어당기기는 조각보다 먼저 시작하지만 시간 효과라 조각도 받는다 (명세대로)
    - 자리 = 원본 중심 ± L3 반지름 × 중력 수직축, 중심을 `board_size ÷ 2 − 반지름` 안으로 자름
    - 색 = 원본, 그다음 `spawn_color_weights` > 0인 색을 원본 다음 번호부터 차례로 (원본 제외, 없으면 원본 색)
    - `spawn_orb(색, 3, 자리, Vector2.ZERO, 0)` 뒤 `enter_ghost_state(ghost_alpha)`·진단 `tap_split`. 반응 결과에 `tap_split_count`
    - 조각도 `spawn_orb()`라 `stable_spawn_id`를 하나씩 쓴다. 스포너 난수·NEXT는 건드리지 않는다
  - 옛 값 묶음 (`_apply_legacy_color_profile()`·`_apply_pre_gap2_defaults()`)은 나뉨 0, 회귀 스냅샷 복원에 포함. 해시 변경 0 (Codex)
  - 테스트: 새 3개 (시한·겹침 입력 / 기본 L5 나뉨 — 자리·속도·턴·점수 / L10·색 5 → 5·0·활성 색 하나·가장자리·필드 0). 기대를 바꾼 테스트는 명세 예상 목록 안이다. GROW 테스트 대상이 L5가 되어 L7·질량 23 (청소 질량 합)을 기대하는 것도 문턱을 따른 결과다
  - 측정 인자 두 개 (기본 −1), 원시 측정에 턴별 조각 수·이탈·강제 안정 여부
- Claude 확인 (다시 실행하지 않고 Codex 산출물로):
  - `230`~`234` PNG 머리: 각 폴더 비율 (540×960·540×1170), md5는 비율마다 다르다
  - 그림 (540×960 다섯 장, 540×1170 `232`):
    - `230` 안내 "분홍 L5: 폭탄 · 주변 L1 청소"
    - `231`·`233` 터치 순간: 분홍·파랑 L3가 가로로 맞닿는다 (중력 아래 → 수직축 가로)
    - `232`·`234` 조각은 다시 합치지 않고 아래로 떨어진다. 초록 L4는 밀려 움직인다
    - 점수 14 → 21 → 38 → 102 = L5 7·L7 17·L10 64 (명세 표와 같음), 턴 1·2·3
    - `231` ×4 확대: 점수 글 `+7`과 터치 반짝이가 조각 앞에 그려진다 — 가려지지 않는다
- 회신 맨 앞 "분리 턴 10개 중 6개가 1.5초 안정화 상한": **문제 아님 — Claude가 정한 기준이 잘못됐다.** 1.5초 강제 안정은 예전부터 거의 모든 턴에서 일어난다 (예전 20판 측정 93.7~98.4%). 이번 1판도 전체 40턴 가운데 36턴 (90%)이고, 분리 턴 (6/10)이 더 많지 않다. 이탈 0, 최대 벽 관통 27.61px (< 30)
- **빠진 것 — 스위치 없는 기본 전체 캡처를 돌리지 않았다.** #160 검수에서 본 대로 규칙이 바뀌면 기존 장면이 옛 규칙을 가정한 곳이 조용히 깨진다. 이번 변경은 기존 장면에 닿는다:
  - 기존 장면에서 터치를 부르는 곳이 여섯 군데다 (`capture_screens.gd`의 `try_tap_blast_orb()`·`apply_jelly_tap_blast()` — `104`·`105` L8 터치 턴, 색별 터치 효과 before/`_010`, `180`·`181` REST, `182`~`185` MAGNET, 청소 범위 before/after, 터치 밀기 비교). 이제 터치 뒤에 L3 두 개가 생긴다
  - 색 효과 안내는 젤리가 처음 터치 문턱에 닿을 때 뜬다. L5~L8을 놓는 기존 장면에 안내가 새로 뜨거나 글이 L9 → L5로 바뀔 수 있다
  - 요구 8에 이 실행을 적지 않은 것은 Claude 명세 빈틈이다

**#161 추가 요구 1** (같은 브랜치·같은 PR. 2026-11-27 금요일 — 평일):
1. **기본 전체 캡처**: `tests/capture_screens.ps1`을 스위치 없이, 두 비율. 실행 전에 `artifacts/screens/` 두 비율 폴더 (`zoom/` 포함)의 파일별 md5를 적어 둔다. `SCREEN_CAPTURE_SUITE` 줄 (종료 코드·파일 수·크기 다름·없는 파일)을 회신에
2. **장면 검사가 실패하면**: `tests/spike/capture_screens.gd`의 검사 쪽만 새 기본값 (터치 5·나뉨 L3 × 2·시한 제외)에 맞춘다. 장면 구도·이름·파일 목록은 그대로
   - 옛 값을 반응 한 번 동안만 고정하는 방법 (#160의 K0·K4처럼)은 장면 목적이 옛 동작 비교일 때만 쓴다. 그 밖의 장면은 지금 게임 그대로 찍는다 — 터치 뒤 조각이 보이는 것이 맞다
   - 고친 곳마다: 장면·파일 번호, 옛 가정 → 새 가정
3. **바뀐 기존 캡처 목록** (번호): 실행 전후 md5가 다른 기존 파일 (`230`~`234` 말고)을 이유별로 나눈다
   - 가. 터치 뒤 조각이 보인다 (위 여섯 장면)
   - 나. 색 효과 안내가 새로 뜨거나 글이 바뀌었다
   - 다. 그 밖 — 이유를 모르면 모른다고 적는다. 같은 코드에서도 실행마다 달라지는 파일이면 그렇다고 적는다
   - 이 목록은 Claude가 그림을 볼 곳이다. 겹침·잘림 판정은 Claude가 한다
4. 게임 코드·값은 바꾸지 않는다. 캡처 코드만 바뀌면 `run_tests.ps1`는 생략하고 PowerShell 구문 검사·`git diff --check`만 한다. 게임 코드를 고쳐야 할 것 같으면 고치지 말고 회신 맨 앞에
5. 빌드 없음
- 건드리지 말 것: #161과 같다 + 게임 코드 (`scripts/`·`config/`)
- 회신 맨 앞에: 기본 실행 실패 (첫 실패 줄), 검사를 고친 장면, 게임 코드를 고쳐야 할 것

**#161 추가 요구 1 검수 (Claude, 2026-11-27, 회신 `5ac1b1a`) — 통과 (병합 뒤 확인)**
- 병합: PR [#162](https://github.com/jeongmo-dot/gravity_orb/pull/162)는 2026-11-27 20:55 (KST)에 squash 병합되었다 (`b97b639`, jeongmo-dot 계정). 이 검수보다 먼저다. `5ac1b1a`과 `b97b639`의 차이는 main의 Claude 문서 커밋 `d40ca8e`뿐이다. 병합된 코드는 Claude가 본 `acbe514`과 같고, 더해진 것은 회신 파일뿐이다
- Codex 결과:
  - 기본 전체 캡처 두 비율 `exit=0 ratios=2 files=426`. 크기 다름·없는 파일·장면 검사 수리·게임 코드 수리 모두 0
  - 실행 전후 md5가 다른 기존 파일은 138개다 (비율마다 같은 번호). 가 조각 63, 나 안내 4 (`71`·`87`·`89`·`90`), 다 그 밖 71
- Claude 확인 (다시 실행하지 않았다. Codex가 남긴 `before/`와 지금 `artifacts/screens/`를 비교했다. 지금 파일은 #162 기본 실행 (21:00 무렵) 결과라 #162 별이 섞일 수 있다):
  - 가 `181` REST: 터치한 자리에 초록·노랑 L3 두 개
  - 나 `71`·`87`: 판 위 안내 자리에 "보라 L5: 터치하면 청소"가 뜬다. 판·HUD와 겹치지 않는다
  - 다 71개 (540×960 픽셀 비교, 채널 차 16 초과):
    - 점수 숫자 줄 (y 43~67)만 다르다: `180`·`182`·`191`~`197`·`199`~`212` 등. 같은 실행에서 앞 장면 점수가 이어지는 누적 점수라, 앞 터치 장면이 바뀌면 따라 바뀐다
    - 젤리 한가운데 수십~수백 픽셀이 다르다: `13`·`14`·`17`·`40`·`42`·`76`·`81`·`86`·`100`~`102`. 확대해 보면 합체 반짝이 입자 자리가 다르다 (실행마다 다른 입자)
    - `126`·`127` 색 안내 장면: 앞서 터뜨린 주황의 L3 조각 둘 (주황·분홍)이 판 아래에 남아 있다. 실제로는 가 (조각)이다
    - `139` K4 대폭발 0.20초: 점수가 다르고, `DANGER ×1.04` 배지와 판 테두리 파란 빛이 새로 보인다. 원인은 모른다. 장면 검사는 통과했으므로 고치지 않는다
  - 결론: 실패 0. 바뀐 캡처는 조각·안내·누적 점수·입자 차이로 설명된다. `139` 하나만 원인을 모른다
- 덧: Godot 에디터가 `artifacts/inbox-161-full-capture-…/`의 CSV를 번역 리소스로 가져와 `*.translation`·`*.csv.import`가 생겼다 (20:59). `artifacts/` 안이라 게임 동작에는 영향이 없다
- Done-when 모두 충족. 병합 `b97b639` (PR #162). 로컬 브랜치 `jelly-tap-split` 삭제, 원격 브랜치는 남김. §4 (`jelly_tap_blast_min_level` 행·새 필드 `jelly_tap_split_level`/`jelly_tap_split_count` 행)와 기획서 0.16.38 (원본·`docs/reference/` 사본)은 Claude가 같은 커밋에서 고쳤다

**#162 터치할 수 있는 젤리 표시 — B 반짝 별** (사용자 "표시 넣기" → Claude 시안 4개 (A 볼터치·B 반짝 별·C 광택 쓸기·D 통통 — 캔버스 https://claude.ai/artifact/3UBqrUcD7LRjih3RZtVPz2, 사용자 열람용. Codex는 아래 수치만 쓴다) → 사용자 2026-11-26 **"B로 하자"**)
- 지금 누르면 터지는 젤리의 오른쪽 위에 흰 별 하나가 천천히 반짝인다. 시안: L4 없음, L5·L8·L9·L10 있음 (L9 반짝 얼굴·L10 `><` 얼굴과 함께)
- 고리 모양이 아니다 (2026-10-25 금지 — 도넛·원 테두리·궤도 선). 얼굴과 따로 그린다

| 항목 | 값 (R = 젤리의 지금 반지름. 좌표는 얼굴 기준 — x 오른쪽·y 아래, 얼굴 셰이더 `p`와 같은 방향) | 시안 B |
|---|---|---|
| 모양 | 끝이 네 개인 별. 끝 (0, ±s)·(±s, 0), 변은 안으로 굽은 2차 곡선 (끝에서 끝으로, 조절점 (±s/6, ±s/6)) | `M 0 -0.24 Q 0.04 -0.04 0.24 0 …` |
| 크기 s (중심에서 끝까지) | 0.24 R × 깜빡임 배율 | 0.24 |
| 중심 | (+0.66 R, −0.68 R) — 오른쪽 위 테두리에 걸친다. 위·오른쪽 끝은 젤리 밖으로 조금 나간다 | `translate(0.66 -0.68)` |
| 채움 | 흰색 `#FFFFFF` | 같음 |
| 테두리 | `#E2789A`, 두께 = s × 0.125 (깜빡임 배율을 같이 따른다) | 0.03 ÷ 0.24 |
| 깜빡임 | 주기 1.6초. w = 0.5 − 0.5·cos(2π·(t + 시차) ÷ 1.6), 배율 = 0.7 + 0.45·w, 불투명도 = 0.55 + 0.45·w | `twinkle` 1.6s ease-in-out, 0.7↔1.15, 0.55↔1 |
| 시차 | 색 번호 × (1.6 ÷ 6)초 — 여섯 색이 모두 다르다. 난수 없음 (같은 색끼리는 같이 반짝인다) | 젤리마다 0.4초씩 어긋남 |
| 시간 t | `JellyOrbArt`의 공유 `animation_time` (캡처 때 4.25초로 고정되는 값) | — |

**#162 요구** (#161 병합 뒤 main에서 새 브랜치 → PR. 공유 트리이고 #161의 터치 후보 판정 (문턱 5·시한 젤리 제외)을 쓴다. 여러 판 봇 측정 없음 — 규칙이 바뀌지 않는다):
1. **보이는 조건 = 지금 누르면 터진다**: `TurnManager.state == State.WAITING_INPUT`이고 `CollisionResolver.is_jelly_tap_blast_candidate(orb)`가 참. 레벨을 따로 보지 않는다. 그러면 아래가 저절로 따라온다:
   - 기본 (#161 뒤) L5 이상 보통 젤리에 있고 L4 이하에는 없다. 문턱 값을 바꾸면 따라간다
   - 숫자가 남은 시한 젤리·굳은 젤리·유령 (터치 조각 포함)·입구 대기·반응 잠금 젤리에는 없다. 시한 성공으로 보통 젤리가 되면 생긴다
   - 색 효과가 GROW인 색 (기본 배정에는 없음)은 청소 대상이 `jelly_tap_grow_min_clean`보다 적으면 없다
   - JELLY 말고는 없다. NEXT 예고·결과 창·HUD에는 없다
   - 판정은 `TurnManager`가 한다 (`Orb3D`는 판을 모른다): `WAITING_INPUT`인 동안 물리 프레임마다 판 위 젤리를 다시 판정해 젤리에 켜기·끄기를 알린다 (함수 이름은 Codex). `WAITING_INPUT`을 떠나면 (발사·터치·끝) 모두 끈다. 판 위 젤리는 수십 개라 비용이 작다 — `on_tap()`도 같은 반복을 한다
   - 켜고 끌 때 0.15초 동안 불투명도로 서서히 바꾼다 — 턴마다 툭 생겼다 사라지지 않게
2. **그리는 곳**: 얼굴 셰이더 안에 그리지 않는다 — L5~L8 얼굴 판은 반지름 × 0.62 (`Orb3D._update_visual_transform()`의 `face_radius_ratio`)라 별 자리 (0.66 R, −0.68 R)가 판 밖이다. `Orb3D`에 따로 판을 둔다 (예: `TapMark` — `JellyOrbArt.face_mesh()` 사각형 재사용)
   - 자리·회전은 얼굴을 따른다: 얼굴 회전 (`_jelly_frame_rotation`, 합치는 동안 `_merge_visual_rotation`) — 중력이 바뀌면 얼굴과 함께 돈다 (늘 얼굴 기준 오른쪽 위). 젤리 출렁임·합치기 배율은 별의 **자리**만 따르고, 별 모양은 늘이지 않는다 — **잘못된 전제: 얼굴은 돌지 않는다 (늘 화면에 똑바로). "#162 추가 요구 1"이 고친다 — 별은 늘 화면 오른쪽 위**
   - 앞뒤: 얼굴 (앞 거리 +0.006·`render_priority` 12)보다 앞. 기호 (+0.008)와의 순서는 Codex가 정해 회신에
   - 재질은 하나를 함께 쓴다 (`JellyOrbArt`에 새 셰이더·재질, `_apply_animation_time()`이 시간을 넣는다). 젤리마다 다른 값 (시차·켜짐 정도)은 `instance uniform` — 배 셰이더의 `fill_fraction`·`visual_alpha`와 같은 방식. 젤리 불투명도 (`_visual_alpha`)를 곱한다
   - 수치는 `JellyOrbArt` 상수로 둔다 (`TAP_MARK_*` 같은 이름 — 얼굴 수치와 같은 곳). 새 `GameConfig` 필드 없음
3. 별은 누르는 자리를 바꾸지 않는다 (터치 판정 = 반지름 + `jelly_tap_blast_touch_margin` 그대로). 소리·안내 글·다른 연출을 더하지 않는다. 규칙·값·얼굴·NEXT 그대로
4. **테스트** (그림만 바뀐다 — 물리·회귀 해시가 그대로여야 한다. 실행하는 날이 평일이면 전체 회귀·성능, 주말이면 핵심 테스트):
   - 기본 설정 `WAITING_INPUT`: L4 꺼짐, L5·L8·L9·L10 켜짐. 숫자가 남은 시한 L5 꺼짐 → 시한 성공 결과 켜짐. 유령 L5 꺼짐 → 유령이 끝나면 켜짐. 입구 대기·굳은 젤리 꺼짐
   - 발사 → `SIMULATING`이면 모두 꺼짐 → 안정되어 `WAITING_INPUT`이면 다시 켜짐. L5 터치 → 그 젤리는 없고 L3 조각 두 개는 꺼짐
   - `jelly_tap_blast_min_level`을 9로 바꾸면 L5~L8 꺼짐 (값을 따름)
   - 자리: 판 평면에서 별 중심 = 젤리 중심 + 얼굴 기준 (0.66 R, −0.68 R) (중력 아래면 화면 오른쪽 위). 중력이 왼쪽이면 얼굴과 같은 각도로 돈 자리
   - 시차: 색마다 다른 값, 같은 판을 다시 만들면 같은 값. 재질은 젤리 수만큼 늘지 않는다 (공유 재질 수 테스트가 바뀌면 회신에)
   - 전체 회귀·headless 스모크
5. **캡처** (실제 창, 두 비율, #160 크기 검사로. 새 파일은 래퍼 목록에 크기와 함께 넣는다):
   - 새 장면: 기본 설정 `WAITING_INPUT` 판에 L4·L5·L8·L9·L10 (서로 다른 색 — 시안처럼) + 숫자가 남은 시한 L5 + 유령 L5. 별은 L5·L8·L9·L10에만
   - 같은 장면의 두 순간: L5 별이 가장 클 때 (w = 1)와 가장 작을 때 (w = 0) — `animation_time`을 그 값으로
   - L5 별 확대 (`_capture_zoom()` 480×480)
   - 중력이 왼쪽 (또는 오른쪽)일 때 한 장 — 별이 얼굴과 함께 돈 것
   - 발사 직후 (`SIMULATING`) 한 장 — 별 없음
   - 이미 있는 장면에 별이 새로 보이는 것은 바라던 변화다. 어느 파일에 생겼는지 회신에 (번호 목록)
6. 빌드 없음 (사용자가 요청할 때만)
- 건드리지 말 것: 규칙·값 (터치 문턱·나뉨·대폭발·점수), 얼굴 (눈 깜빡임 포함)·몸 그림 (L10 몸 깜빡임 포함)·NEXT 예고·HUD·안내 글·소리, 터치 판정 반지름, 고리 금지, 사용자 저장 파일, `project.godot` 버전·`build/windows/`, `docs/` (회신 파일 제외)
- 회신 맨 앞에: 물리·회귀 해시가 바뀜, 성능 테스트 기준을 넘음, 후보 판정이 아니라 레벨로 켜는 곳, 캡처에서 별이 잘리거나 얼굴·이웃 젤리에 가려짐, 별을 그리려고 얼굴·몸 그림을 바꿈
- 그 뒤: Claude 검수 (캡처 확대·픽셀) → 사용자 "병합" → squash 병합. 기획서 (원본·`docs/reference/` 사본)의 표시 설명은 Claude가 병합 때 적는다. 새 설정 필드가 없어 §4는 그대로

**#162 검수 (Claude, 2026-11-27, PR [#163](https://github.com/jeongmo-dot/gravity_orb/pull/163) `90bdefc`) — 병합 보류, 추가 요구 1**
- 된 것 (Claude가 diff로 봄):
  - `JellyOrbArt`: `TAP_MARK_*` 상수. 공유 재질 하나 (`jelly_tap_mark_shader`, `render_priority` 14). `instance uniform` 세 개 (시차·켜짐 정도·`visual_alpha`). `_apply_animation_time()`이 시간을 넣는다. 캡처용으로 `freeze_animation_for_capture(time)`에 시각 인자가 생겼다 (기본값 4.25 그대로)
  - 셰이더 모양:
    - 사분면마다 끝 (1, 0) → (0, 1), 조절점 (c, c)인 2차 곡선을 음함수 x + y = 0.5 + c + (0.5 − c)(x − y)²로 그린다. Claude가 곡선 식을 풀어 같은 식이 나오는 것을 확인했다
    - 테두리는 경계선 양쪽으로 합쳐 s × 0.125다 (SVG 테두리와 같은 방식)
    - w·배율·불투명도 식이 표와 같다
    - 판 반 크기 0.36 R은 가장 큰 별 끝 0.276 R + 테두리 반 0.017 R보다 크다
  - `TurnManager`: `WAITING_INPUT`인 물리 프레임마다 `_update_jelly_tap_marks(true)`를 부른다. `WAITING_INPUT`에 들어오거나 떠날 때 `_set_state()`도 판정한다. 판정은 `is_jelly_tap_blast_candidate()` 하나이고, 레벨로 켜는 곳은 없다
  - `Orb3D`: 0.15초 `move_toward`. 앞 거리 +0.010·우선순위 14로, 얼굴 (+0.006·12)과 기호 (+0.008·13)보다 앞이다
  - Codex 결과: 테스트 397/397, 해시 그대로, 200구 근접 탐색 p95 1.204ms (< 1.5ms). 기본 전체 캡처 두 비율 `exit=0 files=436`, `-JellyTapSplitOnly` 종료 0
- Claude 확인 (다시 실행하지 않고 Codex 캡처로):
  - 크기: `235`·`236`·`238`·`239`는 각 폴더 비율, `237`은 두 비율 모두 480×480
  - `235` (w = 1): 별이 있는 젤리 = L5 분홍·L8 초록·L9 노랑·L10 보라 (오른쪽 위). 없는 젤리 = L4 파랑·시한 주황·유령 파랑
  - `236` (t = 0): 색마다 크기·진하기가 다르다 (시차)
  - `239` 발사 직후: 별 0
  - `237` 확대: 끝이 네 개인 오목한 흰 별과 분홍 테두리가 오른쪽 위 테두리에 걸친다. 시안 B와 같다
- **문제 — 중력이 바뀌면 별만 다른 모서리로 간다 (얼굴은 돌지 않는다).** `238` (중력 왼쪽)에서 얼굴은 `235`와 똑같이 똑바로인데, 별은 모두 **오른쪽 아래**에 있다. 기존 장면 `34_callout_great`에서는 별이 모두 **왼쪽 위**다
  - 원인은 Claude 명세의 잘못이다. 얼굴 판은 `jelly_upright_deform_basis(face_rotation, …)`로 그리는데, 이 함수는 회전이 없는 대칭 늘림이다. `face_rotation`은 출렁임 축의 방향만 정하고, 얼굴은 늘 화면에 똑바로다. `test_max_face_projects_smile_below_eyes_and_stays_upright`도 같은 뜻이다
  - 명세 요구 2는 "얼굴 회전 (`_jelly_frame_rotation`)을 따라 돈다"고 적었다. Codex는 그대로 자리를 `rotated(Vector3.BACK, face_rotation)`, 판을 `Basis(Vector3.BACK, face_rotation)`으로 돌렸다. 테스트 "left: follows face"도 같은 잘못된 전제를 확인한다
  - 플레이에서 보이는 것: 중력을 바꿀 때마다 별이 젤리의 다른 모서리로 옮겨 간다. 얼굴은 그대로다

**#162 추가 요구 1** (같은 브랜치·같은 PR #163. 2026-11-27 금요일 — 평일):
1. 별은 얼굴처럼 **늘 화면 기준 오른쪽 위**에 있다. 중력이 바뀌어도 다른 모서리로 옮기지 않는다
   - 자리: (0.66 R, −0.68 R)을 화면 축 그대로 쓴다 (`rotated(Vector3.BACK, face_rotation)`를 뺀다). 출렁임·합치기 배율은 지금처럼 `jelly_upright_deform_basis(face_rotation, jelly_content_deform, 1.0)`로 자리에만 준다. 얼굴 판과 같은 늘림이다
   - 판: 회전 없이 `mark_radius` 크기만 준다. 별 모양은 돌지도 늘지도 않는다
   - 합치는 동안 (`_merge_visual_rotation`)도 같다. 얼굴 판과 같은 늘림만 받는다
2. 테스트: "left: follows face"를 바꾼다
   - 중력 왼쪽·오른쪽·위에서 별 중심 = 젤리 중심 + 출렁임 늘림 × (0.66 R, 위로 0.68 R). 늘림이 없으면 중력 아래와 같은 자리다
   - 판 basis에 회전이 없다
   - 고친 테스트 이름을 회신에 적는다
3. 캡처: 기본 전체 캡처, 두 비율 (새 장면이 기본 목록에 있다)
   - `238`의 별 자리가 `235`와 같아야 한다 (얼굴처럼)
   - `34`처럼 중력이 아래가 아닌 기존 장면에서 별이 어디에 있는지 번호와 함께 회신에 적는다 (모두 오른쪽 위인지)
4. 전체 회귀 (`run_tests.ps1`): 게임 코드가 바뀐다
5. 빌드 없음
- 건드리지 말 것: #162와 같다
- 회신 맨 앞에: 해시 변경, 별이 오른쪽 위가 아닌 캡처, 성능 기준 넘음

**#162 추가 요구 1 검수 (Claude, 2026-11-27, PR [#163](https://github.com/jeongmo-dot/gravity_orb/pull/163) `304abbc`) — 통과, 병합 `4bd42b5`**
- 회신 맨 앞: 해시 변경 0, 오른쪽 위가 아닌 별 0, 성능 기준 넘음 0
- 된 것 (Claude가 diff로 봄):
  - `Orb3D._update_visual_transform()`: 별 자리 (0.66 R, −0.68 R)를 돌리지 않는다. 출렁임·합치기 늘림 `jelly_upright_deform_basis(face_rotation, jelly_content_deform, 1.0)`만 자리에 준다. 판은 `Basis.from_scale(mark_radius, mark_radius, 1)`이라 회전이 없다. 합치는 동안도 같은 식이다. 요구 1과 같다
  - 테스트 `test_tap_mark_follows_face_rotation_and_shares_material_across_colors` → `test_tap_mark_stays_upper_right_and_shares_material_across_colors`. 네 중력 방향에서 별 중심과 판 basis를 본다. 중력 왼쪽·늘림 (1.12, 1.04)에서 중심 = (0.66 R, −0.68 R) × (1.04, 1.12)인지 본다. 합치는 동안 중심과 판도 본다
  - 캡처 검사 `_report_capture_tap_marks()`: 보이는 별마다 화면 투영 자리가 젤리 중심의 오른쪽 위가 아니면 실패한다. 로그에 중력 방향을 적는다
- Codex 결과:
  - 기본 전체 캡처 두 비율 `exit=0 ratios=2 files=436`
  - 전체 회귀 397/397 (일반 388·장기 4·성능 5). JELLY 해시 21개 그대로
  - 200구 근접 탐색 best p95 0.788ms (< 1.5ms)
  - 빌드 없음
- Claude 확인 (다시 실행하지 않고 Codex 캡처·로그로):
  - `238` (중력 왼쪽): 별 넷 (L5 분홍·L8 초록·L9 노랑·L10 보라)이 `235`와 같은 오른쪽 위에 있다. L5 분홍을 나란히 확대해도 자리·모양이 같다
  - `34` (중력 오른쪽): 별 넷 모두 오른쪽 위에 있다. 첫 검수 때 왼쪽 위였던 장면이다
  - 캡처 로그: `34`~`37`·`57`~`59` (중력 오른쪽)는 각 4개, `71` (아래)은 1개, `235`~`238`은 모두 `upper_right=true`
- Done-when 모두 충족. 병합은 사용자 "병합" 뒤에 한다. 병합 때 기획서에 별 표시를 적는다 (§4 변경 없음)
- 병합: 2026-11-27 22:57 (KST) 사용자 "병합" → PR #163 squash 병합 `4bd42b5`. 로컬 브랜치 `codex/jelly-tap-star` 삭제, 원격 브랜치는 남김. 기획서 0.16.39 (원본·`docs/reference/` 사본): 바뀐 점 한 줄, 터치 소폭발 항목의 표시 설명. §4 변경 없음

**#163 터치할 수 있는 젤리 표시 — 별 대신 지나가는 광택 (시안 C)** (사용자 2026-11-28 "별이 뜨기보다 반투명한 광택이 지나가는 방식으로 해줘" — #162 시안 4개 중 C "광택 쓸기". 캔버스 https://claude.ai/artifact/3UBqrUcD7LRjih3RZtVPz2 는 사용자 열람용이고, Codex는 아래 수치만 쓴다)
- #162의 반짝 별을 없앤다. 대신 같은 젤리 (지금 누르면 터지는 젤리)의 몸 위로 반투명한 흰 광택 띠가 비스듬히 지나간다. 띠는 몸 밖으로 나가지 않고, 눈·입·볼은 띠 위에 그대로 보인다
- 보이는 조건·판정·0.15초 켜고 끄기는 #162 그대로다 (`TurnManager._update_jelly_tap_marks()` → `Orb3D.set_tap_mark_enabled()`. 이름은 그대로 둬도 된다)
- 고리 모양이 아니다 (곧은 띠)

| 항목 | 값 (R = 젤리 반지름. p = 화면에서 본 젤리 몸 위의 자리 — 중심 (0, 0), 테두리까지 1, x 오른쪽·y 아래) | 시안 C |
|---|---|---|
| 띠 기울기 | 화면 기준으로 고정한다. 띠를 가로지르는 축 a = (cos 25°, sin 25°) = (0.906, 0.423). 띠는 위쪽이 오른쪽으로 기운 "/" 모양이다. 중력·출렁임·합치기 회전을 따라 돌지 않는다 | `rotate(25)` |
| 띠 폭 | 0.36 R (중심선에서 양쪽 0.18 R) | `width 0.36` |
| 밝기 k | d = p·a − c, k = 0.75 × max(0, 1 − \|d\| ÷ 0.18). 중심선이 0.75이고 양 끝으로 곧게 줄어 0이 된다 | 흰색 0 → 0.75 → 0 |
| 색 | 몸 색에 흰색을 k × 켜짐 세기만큼 섞는다 | 흰 띠 위에 눈 |
| 움직임 c | 주기 2.8초. u = min(1, frac((t + 시차) ÷ 2.8) ÷ 0.55), c = −1.7 + 3.4 × smoothstep(0, 1, u). 앞 1.54초에 띠가 왼쪽 위 밖 (−1.7)에서 오른쪽 아래 밖 (+1.7)으로 지나가고, 뒤 1.26초는 밖에서 쉰다 (안 보임) | `sheen 2.8s ease-in-out`, 0~55% −1.7 → +1.7, 55~100% 그대로 |
| 시차 | 색 번호 × 0.7초 (2.8 ÷ 4 — 판의 네 색이 차례로 지나간다). 난수 없음. 같은 색끼리는 같이 지나간다 | 젤리마다 0.7초씩 |
| 시간 t | `JellyOrbArt`의 공유 `animation_time` | — |
| 켜짐 세기 | #162의 0.15초 켜고 끄기 값 (0~1) | — |

참고 (캡처 시각): c = 0 (띠가 젤리 한가운데)은 frac((t + 시차) ÷ 2.8) = 0.275일 때다. 분홍 (색 0)·보라 (4)는 t = 0.77초, 노랑 (3)은 t = 1.47초다. 분홍의 c = −0.6 / +0.6은 t = 0.585 / 0.955초다

**#163 요구** (main에서 새 브랜치 → PR. 2026-11-28 토요일이라 주말 가벼운 모드. 규칙이 안 바뀌어 봇 측정 없음):
1. **별을 없앤다**: `Orb3D.tscn`의 `TapMark` 노드, `Orb3D`의 `_tap_mark` 자리·판·`visual_alpha` 코드, `JellyOrbArt.tap_mark_material()`과 별 셰이더, 별 수치 상수 (`TAP_MARK_CENTER`·`SIZE`·`CONTROL`·`STROKE_*`·`PERIOD`·`MIN_*`·`SCALE_RANGE`·`PLANE_RATIO`·`FRONT_OFFSET`). 0.15초 값은 남긴다 (이름은 Codex)
2. **광택은 몸 셰이더에 그린다** (`JellyOrbArt._get_body_shader()`):
   - 켜짐 세기는 젤리마다 다르다 → `instance uniform float` (배 셰이더 `fill_fraction`과 같은 방식). `Orb3D`가 0.15초 켜고 끄기 값을 몸 (`_mesh`)에 넣는다. 재질이 바뀌어도 (합체로 레벨 변화·돌) 값이 이어져야 한다
   - 시차는 색마다 다르다 → 몸 재질이 색·레벨마다 따로라서, 재질을 만들 때 보통 `uniform`으로 넣는다. 돌 재질은 0
   - 수치는 `JellyOrbArt` 상수 (`TAP_SHEEN_*` 같은 이름)로 두고 셰이더에 넘긴다. 새 `GameConfig` 필드 없음
   - p: 젤리가 판 어디에 있어도 c = 0이면 띠 중심선이 젤리 중심을 지나야 한다. 카메라가 원근 (FOV 25°)이라 시선 공간 법선의 x·y를 그대로 쓰면 판 가장자리 젤리에서 띠가 최대 약 0.2 R 어긋난다. 바로잡는 방법은 Codex가 고르고 회신에 적는다 (예: 젤리 중심 방향 `NODE_POSITION_VIEW`에 수직인 평면으로 법선을 투영)
   - 띠는 몸 표면에 그리므로 몸 밖으로 나가지 않는다. 몸이 찌그러질 때 띠가 조금 휘는 것은 괜찮다
   - 켜짐 세기가 0이면 몸 색이 지금과 같다 (돌·NEXT 미리보기·후보가 아닌 젤리 모두)
   - 얼굴 (`render_priority` 12)과 배 속 그림 (11)은 지금처럼 몸 위에 그린다. 띠는 그 아래로 지나간다 (시안처럼 눈 아래)
3. 그 밖은 그대로다: 보이는 조건 (#162 요구 1), 터치 판정 반지름, 소리·안내 글, 규칙·값, 얼굴 (눈 깜빡임 포함)·L10 몸 깜빡임
4. **테스트** (주말 — 핵심 테스트: `tests/test_jelly_visuals.gd`·`tests/test_jolt_3d.gd`·헤드리스 스모크):
   - `TapMark` 노드와 별 재질이 없다. 공유 재질 수가 하나 준다
   - 후보 젤리: 몸의 instance 값 (켜짐 세기)이 0에서 0.15초 뒤 1이 되고, 끄면 0.15초 뒤 0이 된다. #162 켜짐/꺼짐 테스트를 이 값으로 바꾼다
   - 몸 재질의 상수: 주기 2.8, 지나가는 비율 0.55, ±1.7, 폭 반 0.18, 밝기 0.75, 25°, 시차 = 색 번호 × 0.7
   - 재질이 바뀐 뒤에도 켜짐 세기가 이어진다
   - 고친 테스트와 없앤 테스트 이름을 회신에 적는다
   - 평일에: 전체 회귀·성능 (회신에 "주말 — 평일에")
5. **캡처** (실제 창, 두 비율, #160 크기 검사. 항목 장면만 찍는다. 새 스위치 (예: `-JellyTapSheenOnly`)로 #162 장면 자리 (`235`~`239`)를 바꾼다. 파일 이름은 Codex가 정하고 회신에 목록을 적는다):
   - 나란히 장면 (#162 `235`와 같은 젤리들), t = 0.77초: 분홍 L5·보라 L10의 띠가 한가운데. 초록·노랑은 띠가 밖에 있어 안 보인다
   - 같은 장면, t = 1.47초: 노랑 L9 (반짝 얼굴)의 띠가 한가운데
   - L5 분홍 확대 (`_capture_zoom()` 480×480) 세 장: t = 0.585·0.77·0.955초 (c = −0.6·0·+0.6)
   - 중력 왼쪽, t = 0.77초: 띠 기울기가 중력 아래와 같다
   - 발사 직후 (`SIMULATING`, 켜짐 세기가 0이 된 뒤), t = 0.77초: 띠 없음
   - 캡처 검사: 띠가 있는 장면에서 후보 젤리 수와 켜짐 세기를 로그에 적는다. #162의 오른쪽 위 검사는 없앤다
   - 평일에: 기본 전체 캡처 (별이 있던 기존 장면이 바뀐다)
6. 빌드 없음
- 건드리지 말 것: 규칙·값, 얼굴·몸 그림 (세기 0일 때), NEXT·HUD·안내 글·소리, 터치 판정 반지름, 고리 금지, 사용자 저장 파일, `project.godot` 버전·`build/windows/`, `docs/` (회신 파일 제외)
- 회신 맨 앞에: 핵심 테스트 실패나 해시 변경, 띠가 몸 밖으로 나감, 띠가 눈·입 위에 그려짐, 후보가 아닌 젤리에 띠, 별이 남은 곳
- 그 뒤: Claude 검수 (캡처 확대·픽셀) → 사용자 "병합" → squash 병합. 기획서 (원본·`docs/reference/` 사본)의 표시 설명은 Claude가 병합 때 고친다. §4 그대로

**#163 검수 (Claude, 2026-11-28, PR [#164](https://github.com/jeongmo-dot/gravity_orb/pull/164) `0382254`) — 통과, 병합 `bdaa6ca`**
- 회신 맨 앞: 핵심 테스트 실패 0, 해시 변경 0 (`JELLY_VISUAL_STATE_HASH` 그대로), 몸 밖 띠·눈 위 띠·후보가 아닌 젤리의 띠·남은 별 0
- 된 것 (Claude가 diff로 봄):
  - 별: `TapMark` 노드, `tap_mark_material()`과 별 셰이더, 별 상수가 없어졌다. 공유 재질은 181 → 180. 0.15초 값은 `TAP_SHEEN_FADE_SECONDS`
  - 몸 셰이더: `TAP_SHEEN_*` 상수 (25°·2.8·0.55·1.7·0.18·0.75·0.7)를 재질 uniform으로 넘긴다. 시차 = 색 번호 × 0.7 (재질 uniform), 켜짐 세기 = `instance uniform tap_sheen_strength`. 돌 재질은 `tap_sheen_enabled = false`. 세기가 0이면 띠를 계산하지 않아 몸 색이 그대로다
  - p (원근 보정): 꼭짓점 단계에서 젤리 중심 (`MODELVIEW_MATRIX[3]`)과 메시 반지름 (`length(VERTEX)`)을 넘긴다. 조각 단계에서 표면 점을 시선을 따라 중심 깊이로 옮기고, 화면 축 차이를 반지름으로 나눈다. y는 뒤집어 화면 아래가 +다. 출렁임 늘림은 몸 노드 배율이라 p에 그대로 들어가고, 띠는 곧게 남는다
  - 띠: d = p·a − c, 밝기 0.75 × max(0, 1 − |d| ÷ 0.18). `ALBEDO`만 흰색으로 섞는다 (`EMISSION`은 띠를 섞기 전 색)
  - `Orb3D`: 0.15초 값을 `_mesh`의 `tap_sheen_strength`에 넣는다. 보이는 조건은 #162 그대로다
  - 테스트: `test_tap_sheen_uses_body_uniforms_and_survives_material_changes` (별 노드 없음·재질 수·uniform·시차·0 ↔ 1·레벨과 돌 재질로 바뀐 뒤 세기 유지). `test_jelly_tap_sheen_follows_turn_and_configured_threshold`와 터치 테스트 세 개가 몸의 세기를 본다. #162 테스트의 "JELLY가 아니면 표시 없음" 확인은 빠졌다. `set_tap_mark_enabled()`가 JELLY가 아니면 목표를 0으로 두고, JELLY만 개발 중이라 막지 않는다
- Codex 결과: `test_jelly_visuals.gd` 22/22, `test_jolt_3d.gd` 44/44, 헤드리스 스모크 종료 0. `-JellyTapSheenOnly` 두 비율 `exit=0 files=14`. 전체 회귀·성능·기본 전체 캡처는 주말이라 평일에
- Claude 확인 (다시 실행하지 않고 Codex 캡처·로그로):
  - `235` (t = 0.77초): 분홍 L5·보라 L10 한가운데에 "/" 띠가 있다. 초록·노랑·L4·시한·유령에는 없다. 로그 세기 [0, 1, 1, 1, 1, 0, 0]
  - `236` (t = 1.47초): 노랑 L9 한가운데에 띠가 있고, 반짝 눈·입이 띠 위에 보인다
  - `237a`·`237b`·`237c` (L5 확대): 띠가 왼쪽 → 가운데 → 오른쪽으로 가고, 몸 윤곽 밖으로 나가지 않는다. 눈은 띠 위에서도 그대로 검다
  - 픽셀 (`237b` 480×480. 젤리 반지름 약 178 px, 중심 (240, 240). y = 330 가로줄): 띠가 x 164~232 (가로 폭 68 px, 계산 70 px). 가장 밝은 곳은 x 198 (계산 198), 색 (251, 219, 226). 몸 (238, 118, 146)에 흰색 0.75를 섞은 값 (G 계산 221)과 같다. `237a`는 같은 줄에서 왼쪽 테두리 쪽에 있다 (c = −0.6 계산 x 80)
  - `238` (중력 왼쪽): 띠 기울기가 `235`와 같다
  - `239` (발사 뒤): 띠가 없고, 세기가 모두 0
  - 540×1170 `235`도 같다
- Done-when 모두 충족 (주말 범위). 병합은 사용자 "병합" 뒤에 한다. 병합 때 기획서 0.16.40 (원본·`docs/reference/` 사본)의 표시 설명을 고친다. 전체 회귀·기본 전체 캡처는 평일에
- 덧: 예전 별 캡처 (`235_jelly_tap_mark_peak.png` 등 비율마다 다섯 개)가 `artifacts/screens/`에 남아 있다. 이름이 바뀌어 덮이지 않았다. 게임과 상관없다
- 병합: 2026-11-28 12:18 (KST) 사용자 "병합" → PR #164 squash 병합 `bdaa6ca`. 로컬 브랜치 `codex/jelly-tap-sheen` 삭제, 원격 브랜치는 남김. 기획서 0.16.40 (원본·`docs/reference/` 사본): 바뀐 점 한 줄, 터치 소폭발 항목의 표시 설명. §4 변경 없음. 전체 회귀·기본 전체 캡처는 아래
- 병합 뒤 전체 확인 (2026-11-28, 사용자 "지금 돌려줘" — 주말이지만 사용자 요청이라 Claude가 main `558b0c3`에서 직접 실행):
  - 전체 회귀 `tests/run_tests.ps1`: 397/397 (일반 388·장기 4·성능 5), 종료 0. 해시 줄 21개가 #162 추가 요구 1 회귀 (`artifacts/inbox-162-followup-regression.log`)와 모두 같다
  - 성능: 200구 근접 탐색 best p95 1.254ms (< 1.5ms). Codex의 0.788ms보다 높고 다른 프레임 비용도 30~80% 높다. 근접 탐색은 셰이더와 상관없고 사용자가 같은 컴퓨터를 쓰는 중이었다 — 부하 차이로 본다
  - 기본 전체 캡처 `tests/capture_screens.ps1`: `exit=0 ratios=2 files=440` (#163 확대 세 장으로 436 → 440). 사용자 저장 파일 `save.cfg`의 시각·크기가 실행 전후 같다
  - 실행 전 파일 (#162 추가 요구 1 전체 캡처)과 md5 비교: 비율마다 109개 같음, 106개 다름 (두 비율이 같은 번호):
    - 별 → 광택: `34`~`37`·`57`~`59`는 별이 사라지고 후보 젤리 몇 개에 띠가 보인다 (그 순간 띠가 몸 위에 있는 색만). `71`은 별 하나가 사라졌다
    - 그 밖 (`07`~`17`·`25`·`40`·`42`·`76`~`203`의 합체·폭발·터치 장면): 합체 반짝이·폭발 입자 자리 차이다. `100`·`133`을 나란히 확대해 확인했다. 띠는 없다. `16`은 채널 차 16을 넘는 픽셀이 0이다
  - 결론: 실패 0, 광택이 기존 장면에 잘못 생긴 곳 없음. 실행 기록은 Claude scratchpad (`reg163.log`·`cap163.log`)

**#164 젤리 몸 다시 그리기 — A 말랑 젤리 + C 광택 + 매끈한 경계** (사용자 2026-11-28 "광택이 너무 안예쁘네.. 더 다층의 레이어로 하고 전체적인 젤리 비주얼이 프로토 수준이야. 확실히 퀄업이 필요해 경계면도 깔끔하지 않고, 젤리 느낌이 나지 않아" → Claude 시안 A 말랑 젤리·B 유리 캔디·C 모찌 젤리 (캔버스 https://claude.ai/artifact/Rqz39mpo5Lt8MVM2XEqBQM — 사용자 열람용, Codex는 아래 수치만 쓴다) → **"젤리는 A"**, **"광택은 C"**)
- Claude 진단 (코드와 캡처 `235`·`237b`로):
  - 경계가 계단처럼 깨진다: `gl_compatibility`에 3D MSAA가 꺼져 있고, 구 메시가 32 × 16 (L1은 14 × 8)이라 큰 젤리 윤곽이 각진다
  - 경계에 하얀 선이 번진다: 몸 셰이더가 가장자리로 갈수록 흰색으로 밝히고 (`rim`), 가장자리 불투명도가 0.90이라 판의 밝은 색이 비친다
  - 젤리 느낌이 없다: 몸이 한 겹 그러데이션 + 점 반사 하나라 불투명한 공처럼 보인다
  - 광택: 흰 띠 한 줄 (#163)이라 납작하다
- 바꾸는 것: 몸 그림 (몸 셰이더와 NEXT·THEN 미리보기 그림), 광택 모양, 경계, 젤리 밑 그림자 (시안 A에 있다). 얼굴·배 속 그림·기호·규칙은 그대로다
- 고리 모양이 아니다: 테두리 선이 없다. 가장자리 색은 몸 그러데이션의 끝 색이고, 그림자는 꽉 찬 타원이다

좌표: p = #163과 같은 화면 기준 몸 위 자리 (중심 0, 테두리까지 1, x 오른쪽·y 아래, 원근 보정 그대로). 타원 거리 e: 중심 c·반지름 (a, b)·회전 θ (시안 SVG의 `rotate(θ)`와 같은 방향 — y 아래 좌표에서 시계 방향)일 때 dx = p − c, q = (dx.x·cos θ + dx.y·sin θ, −dx.x·sin θ + dx.y·cos θ), e = |(q.x ÷ a, q.y ÷ b)|. 층은 아래에서 위로 쌓고, 각 층은 색 = mix(색, 층 색, 층 세기)

색 (젤리마다 — `body_material_for()`에서 계산해 재질에 넣는다): base = 지금 `color_for(색, 레벨)` 그대로 (레벨마다 밝아지는 것 포함). light = base.lerp(흰색, 0.66). deep = HSV(h, min(1, s × 1.20), v × 0.88). edge = HSV(h, min(1, s × 1.36), v × 0.79). 돌은 base = `STONE_BODY_COLOR`, 규칙은 같다

| 층 (아래 → 위) | 값 | 시안 A·C |
|---|---|---|
| 0 몸 바탕 | t = min(1, \|p − (0.12, 0.28)\| ÷ 1.36). 색·불투명도는 네 점 사이를 곧게: t 0 → light·0.95, 0.5 → base·0.90, 0.86 → deep·0.93, 1 → edge·0.97. 몸 불투명도는 이 값 하나다 (위 층은 색만 바꾼다) | `radialGradient cx .56 cy .64 r .68` |
| 1 속 빛 | 중심 (0.12, 0.42), 반지름 (0.60, 0.40), 회전 0, 층 색 light, 세기 0.55 × (1 − smoothstep(0.55, 1.45, e)) | 흐린 타원, 0.55 |
| 2 오른쪽 아래 반사 | 중심 (0.50, 0.52), 반지름 (0.16, 0.06), 회전 −45°, 흰색, 세기 0.40 × (1 − smoothstep(0.40, 1.60, e)) | 0.4 |
| 3 흐린 창 반사 | 중심 (−0.36, −0.50), 반지름 (0.38, 0.20), 회전 −32°, 흰색, 세기 0.50 × (1 − smoothstep(0.80, 1.20, e)) | 0.5 |
| 4 광택 (C) | 축 a·시각 c(t)·시차·켜짐 세기 s는 #163 그대로. 이동 범위만 ±1.7 → **±2.0**. d = p·a − c. 넓은 층: 흰색, 세기 0.30 × max(0, 1 − \|d\| ÷ 0.45) × s. 앞 빛줄: 흰색, 세기 0.65 × max(0, 1 − \|d − 0.30\| ÷ 0.025) × s (넓은 층 다음에 쌓는다) | 폭 0.9·0.3, 앞 줄 +0.3·폭 0.05·0.65 |
| 5 또렷한 반사 | 중심 (−0.50, −0.38), 반지름 (0.10, 0.065), 회전 −32°, 흰색, 세기 0.95 × (1 − smoothstep(1 − w, 1 + w, e)), w = `fwidth(e)` (화면 1픽셀) | 0.95 |
| 6 작은 점 | 중심 (−0.27, −0.66), 반지름 0.035 (원), 흰색, 세기 0.90 × (1 − smoothstep(1 − w, 1 + w, e)) | 0.9 |
| 7 L10 몸 깜빡임 | 지금 식 그대로 (`rim × max_pulse`를 흰색으로 더함) — 이 층에서만 `rim`을 쓴다 | — |

| 그 밖 | 값 |
|---|---|
| 지우는 것 | 지금 몸의 빛 계산 (`diffuse`·`broad`·`sharp`·`rim` 밝히기·`lower_scatter`), 가장자리 불투명도 0.90. `EMISSION`으로 따로 밝히지 않는다 — 최종 색은 위 층을 쌓은 `ALBEDO` 하나 |
| 경계 | 3D MSAA 4배 (`rendering/anti_aliasing/quality/msaa_3d`). 젤리 구 메시는 모든 레벨 64 (radial) × 32 (rings) |
| 그림자 | 젤리마다 몸 아래 판 위에. 화면 기준 고정 (중력·출렁임을 따르지 않는다). 중심 = 젤리 중심 + 화면 아래로 1.06 R, 반지름 (0.78 R, 0.11 R), 색 deep, 불투명도 0.25 × (1 − smoothstep(0.64, 1.36, e)) × 젤리 불투명도 (유령이면 같이 옅다). 크기는 지금 반지름 (자라기·합치기 배율)을 따른다. 어떤 젤리 몸보다도 먼저 그린다 — 다른 젤리 위에 올라오지 않는다 |
| NEXT·THEN 미리보기 | `_preview_texture_for_base()` 그림도 층 0~3·5·6 (광택·그림자·L10 깜빡임 없음). 가장자리 부드럽게 하는 지금 알파 식은 그대로 |
| 시안 A에서 안 가져오는 것 | 없음 (시안 A의 층은 모두 위 표에 있다) |

**#164 요구** (main에서 새 브랜치 → PR. 2026-11-28 토요일이라 주말 가벼운 모드. 규칙이 안 바뀌어 봇 측정 없음):
1. **몸 셰이더** (`JellyOrbArt._get_body_shader()`): 위 표 층 0~7로 바꾼다. 수치는 `JellyOrbArt` 상수 (`JELLY_BODY_*` 같은 이름)로 두고 재질 uniform으로 넘긴다. light·deep·edge 색은 재질을 만들 때 계산한다. 새 `GameConfig` 필드 없음
2. **광택**: #163 상수 중 이동 범위 1.7 → 2.0, 띠 한 줄 (반 폭 0.18·밝기 0.75) → 넓은 층 (반 폭 0.45·0.30) + 앞 빛줄 (+0.30·반 폭 0.025·0.65). 보이는 조건·0.15초·시차·25°·2.8초·0.55는 그대로
3. **경계**: `project.godot` 3D MSAA 4배, 구 메시 64 × 32 (`Orb3D._shared_mesh_for_level()` — L1의 14 × 8도). MSAA가 캡처나 Compatibility 렌더러에서 안 먹으면 회신 맨 앞에 적고, 대신 몸 셰이더에서 p 반지름 1 근처를 `fwidth`로 부드럽게 하는 안을 회신에 (적용은 Claude 판정 뒤)
4. **그림자**: `Orb3D.tscn`에 새 노드 (예: `Shadow`, `face_mesh()` 사각형 재사용). 재질은 하나를 함께 쓰고, 젤리마다 다른 값 (색·불투명도)은 `instance uniform`. 그리는 순서 (`render_priority`)는 모든 몸 (10)보다 앞. JELLY가 아니면 없다
5. **NEXT·THEN 미리보기**: 같은 층으로 그림을 다시 만든다 (위 표)
6. 그대로: 얼굴 (눈 깜빡임 포함)·배 속 그림·기호·시한 숫자·HUD·안내 글·소리, 규칙·값, 터치 판정, 광택이 보이는 조건
7. **테스트** (주말 — 핵심 테스트: `tests/test_jelly_visuals.gd`·`tests/test_jolt_3d.gd`·헤드리스 스모크):
   - 색 규칙: 분홍 (`PALETTE[0]`) L5의 light·deep·edge가 표 식과 같다 (돌 하나도)
   - 몸 재질 uniform이 표 수치와 같다. 광택 상수가 바뀐 값이다
   - 그림자: JELLY 젤리마다 있고, 자리 = 중심 + 화면 아래 1.06 R, 그리는 순서가 몸보다 앞, 유령이면 불투명도가 같이 준다. JELLY가 아니면 없다
   - `msaa_3d` = 4배, 구 메시 64 × 32 (L1 포함)
   - 미리보기 그림: 가운데 픽셀과 왼쪽 위 가장자리 근처 픽셀이 표 식과 같은 색 (허용 오차는 Codex)
   - 물리·회귀 해시 그대로 (핵심 테스트 안의 것)
   - 평일에: 전체 회귀·성능
8. **캡처** (실제 창, 두 비율, #160 크기 검사. 항목 장면만 — 새 스위치 (예: `-JellyLookOnly`). 파일 이름과 목록은 회신에):
   - #163 나란히 장면 t = 0.77초 (분홍·보라 광택 가운데)·1.47초 (노랑)
   - L5 분홍 확대 세 장: 넓은 층 가운데가 c = −0.6·0·+0.6일 때 (c = 0은 0.77초 그대로. 나머지 두 시각은 이동 범위 2.0으로 다시 계산해 회신에)
   - **경계 확대**: 보라 L10 오른쪽 위 가장자리를 `_capture_zoom()` 480 × 480으로 (540 × 960 기준 원본 (330, 440)에서 70 × 70 — Claude 시안의 "지금" 확대와 같은 자리)
   - 중력 왼쪽 t = 0.77초, 발사 직후 (광택 없음)
   - 기존 장면: `40_jelly_look_max`, `42_jelly_look_absorption` (배 속), NEXT·THEN이 보이는 장면 하나 (예: `71`), 굳은 돌이 보이는 장면 하나 (번호는 Codex)
   - 평일에: 기본 전체 캡처 (모든 젤리 그림이 바뀐다)
9. 빌드 없음
- 건드리지 말 것: 규칙·값, 얼굴·배 속 그림·기호·시한 숫자, HUD·안내 글·소리, 터치 판정, 광택 보이는 조건, 고리 금지 (테두리 선·도넛 모양 없음), 사용자 저장 파일, `project.godot` 버전·`build/windows/`, `docs/` (회신 파일 제외)
- 회신 맨 앞에: 핵심 테스트 실패나 해시 변경, MSAA가 안 먹는 곳, 경계에 하얀 선이 남은 캡처, 그림자가 다른 젤리 위에 그려진 곳, 얼굴이 가려지거나 흐려진 곳, 고리처럼 보이는 것
- 그 뒤: Claude 검수 (캡처 확대·픽셀) → 사용자 "병합" → squash 병합. 기획서 (원본·`docs/reference/` 사본)의 그림 설명은 Claude가 병합 때 고친다. §4 그대로

**#164 검수 (Claude, 2026-11-28, PR [#165](https://github.com/jeongmo-dot/gravity_orb/pull/165) `20d1261`) — 병합 보류, 추가 요구 1**
- 된 것 (Claude가 diff로 봄):
  - 몸 셰이더: 층 0~7이 표 순서·수치와 같다. 타원 회전 식이 명세의 q와 같다 (미리보기는 축 방향 부호만 다르고 거리는 같다). 지금 빛 계산·가장자리 0.90·`EMISSION`이 지워졌다. L10 깜빡임만 `rim`을 쓴다
  - 색: `_body_hsv_color()`로 deep·edge, light는 0.66 섞기. 몸·돌 재질이 같은 함수로 만든다
  - 광택: 이동 2.0, 넓은 층 0.45·0.30, 앞 빛줄 +0.30·0.025·0.65
  - 경계: `msaa_3d=2` (4배), JELLY 메시 64 × 32 (L1 포함, JELLY가 아니면 그대로)
  - 그림자: `Shadow` 노드, 공유 재질 `render_priority` 9, 색 deep·유령 불투명도는 `instance uniform`. 재질이 바뀌는 모든 곳에서 `_apply_visual_transparency()`가 그림자 색을 다시 넣는다
  - 미리보기: 같은 층 (광택·그림자·깜빡임 없음)
- Codex 결과: `test_jelly_visuals.gd` 24/24, `test_jolt_3d.gd` 44/44, `JELLY_VISUAL_STATE_HASH` 그대로, 스모크 0. `-JellyLookOnly` 두 비율 `exit=0 files=24`, 로그에 `msaa_3d=2 radial_segments=64 rings=32`
- Claude 확인 (다시 실행하지 않고 Codex 캡처로):
  - 경계: `235` 원본의 보라 L10 오른쪽 위 (330, 440) 70 × 70을 Claude가 5배 (최근접)로 잘라 #163 캡처와 나란히 봤다. 계단이 중간색 픽셀로 바뀌었고 하얀 번짐 선이 없다 (Codex `240`은 선형 확대라 원본 픽셀은 Claude가 따로 봤다)
  - 몸: 창 반사·또렷한 반사·작은 점·오른쪽 아래 반사·속 빛이 보이고, 젤리 밑 그림자가 판 위에 있다. 얼굴은 그대로 읽힌다. 돌 (`205`)·배 속 (`42`)·NEXT 여러 개 (`71`)도 같은 몸이다
  - 광택: `237b` 가로줄 (y = 300) 픽셀로 넓은 층은 G가 최대 +16 (밝은 몸 위라 약 6%), 앞 빛줄은 +19~69. 명세 수치 그대로지만 눈에는 가는 줄 하나로 보인다 → 사용자에게 캡처를 보여 주고 물었다: **"넓은 층 진하고 넓게"** (세기 0.30 → 0.50, 반 폭 0.45 → 0.60)
- **문제 — NEXT 미리보기 둘레에 네모 테두리**: `40`·`42` (두 비율)에서 NEXT의 보라 L10 미리보기 둘레에 연보라 네모 선 (약 3픽셀)이 새로 생겼다. #163 캡처 (`before_163/…/42`)에는 없다. THEN (분홍)·`71`의 작은 NEXT에는 보이지 않는다. 원은 그대로고 원 밖 사각형 가장자리에 선이 있다 — 미리보기 그림의 원 밖 픽셀이 투명하지 않은 것으로 보인다 (새 코드는 원 밖 픽셀을 `Image.create(…, FORMAT_RGBAF)` 기본값에 맡기고, 예전 코드는 `Color.TRANSPARENT`를 직접 넣었다. L10은 512 크기). 원인은 Codex가 확인한다. Codex 회신의 "흰 테두리 없음"은 경계 확대만 본 것이다

**#164 추가 요구 1** (같은 브랜치·같은 PR #165. 2026-11-28 토요일 — 주말 가벼운 모드):
1. NEXT 미리보기 네모 테두리를 없앤다. 원인을 찾아 회신에 적는다. 원 밖 픽셀은 크기 (384·512)와 상관없이 완전히 투명해야 한다
2. 광택 넓은 층: 세기 0.30 → **0.50**, 반 폭 0.45 → **0.60** (사용자 "넓은 층 진하고 넓게"). 앞 빛줄·이동 범위·시각은 그대로
3. 테스트: 미리보기 그림 두 크기 (보통 레벨 384, L10 512)에서 원 밖 픽셀 (네 모서리·네 변 가운데 바깥·가장자리 줄 전체) 알파가 0. 광택 상수 새 값
4. 캡처 (항목 장면, 두 비율): `-JellyLookOnly` 다시. 더해서 `42`의 NEXT 칸을 `_capture_zoom()` 480 × 480으로 한 장 (네모 선이 없는지 픽셀로 본다)
5. 빌드 없음
- 건드리지 말 것: #164와 같다
- 회신 맨 앞에: 네모 테두리의 원인, 같은 증상이 있던 다른 곳 (THEN·다른 레벨·돌 미리보기 등), 핵심 테스트 실패나 해시 변경

**#164 추가 요구 1 검수 (Claude, 2026-11-28, PR [#165](https://github.com/jeongmo-dot/gravity_orb/pull/165) `1d3064d`) — 병합 보류, 추가 요구 2**
- 된 것 (Claude가 diff로 봄):
  - 미리보기 그림: 작업 이미지를 투명으로 채우고 맨 바깥 한 픽셀을 비운다 (일반·돌, 384·512). 원 안 알파 식은 그대로
  - 광택 넓은 층 세기 0.50·반 폭 0.60. 앞 빛줄·이동 범위·시각 그대로
  - HUD: `_track_preview_unlocks()`가 TURN에서만 `_flash_preview_slot()`을 부르고, JELLY 테두리 색 분기 (`JellyOrbArt.color_for(color_index, level)`)를 지웠다. `test_callouts.gd`도 "JELLY는 네모를 그리지 않는다"로 바뀌었다
- Codex 결과: `test_jelly_visuals.gd` 25/25, `test_callouts.gd` 14/14, `test_jolt_3d.gd` 44/44, `JELLY_VISUAL_STATE_HASH` 그대로, 스모크 0. `-JellyLookOnly` 두 비율 `exit=0 files=26`
- **네모 선은 Claude 진단이 틀렸다**: 미리보기 그림의 원 밖 픽셀이 아니라 기존 HUD 기능이다 — 새 색이 NEXT·THEN에 처음 나올 때 0.60초 동안 그 색으로 `ReferenceRect` 테두리를 띄운다 (`_flash_preview_slot()`). `40`·`42` 캡처가 마침 그 순간이었다. Codex 진단 (원 밖 비투명 픽셀 0개, 보라 L7 NEXT·주황 L5 THEN에서도 재현)이 맞다. 추가 요구 1의 1번 "네모 테두리를 없앤다" 때문에 기존 기능이 JELLY에서 꺼졌다 → 사용자에게 알리고 물었다: **되살린다** (추가 요구 2의 2번)
- **외곽선**: 사용자 "결과 확인해줘 아직도 외곽라인이 예쁘게 나오지 않네". Claude가 `235` 원본을 최근접 확대로 본 원인은 두 가지다:
  1. 몸 색 중심이 p = (0.12, 0.28) (오른쪽 아래쪽)이라 edge 색이 왼쪽 위 가장자리에만 닿는다. 오른쪽 아래 가장자리는 base 쪽 밝은 색이라 밝은 판에 묻혀 윤곽이 한쪽만 보인다 (노랑 L9 오른쪽 아래가 가장 심하다)
  2. MSAA 4배는 픽셀마다 덮임 단계가 다섯 개 (0·¼·½·¾·1)뿐이라 540 × 960에서 거의 가로·세로인 가장자리에 1픽셀 계단이 남는다
- 시안 (캔버스 "외곽선": 지금 / ① 매끈하게만 / ② 가장자리 또렷하게 — 바깥 20% 서서히 진하게 / ③ 가장자리 진하게 — 바깥 14% 더 짙게) → 사용자 **"1번"** = 몸 색은 그대로 두고 가장자리 픽셀만 부드럽게. 테두리 선·밝은 테두리는 고리 금지 때문에 시안에서 뺐다

**#164 추가 요구 2** (같은 브랜치·같은 PR #165. 2026-11-28 토요일 — 주말 가벼운 모드):
1. **몸 가장자리 알파 깎기** (사용자 "1번"). `_get_body_shader()` fragment 끝을 아래처럼 바꾼다:
   ```glsl
   float facing = dot(normalize(NORMAL), normalize(VIEW));
   float facing_step = max(length(vec2(dFdx(facing), dFdy(facing))), 0.000001);
   float edge_alpha = smoothstep(0.0, 1.0, facing / (2.0 * edge_feather_px * facing_step));
   ALBEDO = color;
   ALPHA = body.a * edge_alpha;
   ```
   - 새 상수 `JELLY_BODY_EDGE_FEATHER_PX = 1.5` (창 픽셀) → uniform `edge_feather_px`
   - 식의 뜻: 구의 바깥선 가까이에서 facing ≈ √(2e / R) (e = 바깥선까지 화면 픽셀, R = 반지름 픽셀)이므로 facing / |∇facing| ≈ 2e다. 그래서 반지름과 상관없이 바깥선 안쪽 약 1.5 픽셀 동안 알파가 0 → 1로 이어진다. 기준이 화면 p의 r = 1이 아니라 facing = 0이므로 찌그러진 몸에도 맞는다. 바깥선 밖으로 외삽된 픽셀은 facing < 0이라 알파 0
   - 몸 색·층 0~7·알파 표 (0.95 / 0.90 / 0.93 / 0.97)·광택·그림자 그대로. 선·밝은 테두리·진한 테두리 띠를 새로 그리지 않는다 (고리 금지)
   - 돌 몸 (`stone_body_material()`)은 같은 셰이더라 같이 바뀐다. 미리보기 그림 (CPU)·얼굴·배 속 셰이더는 그대로
   - MSAA 4배·메시 64 × 32는 그대로 둔다
   - 안 먹으면 (Compatibility에서 `NORMAL`이 찌그러짐을 따르지 않아 한쪽만 얇아짐, 가장자리가 너무 빠져 몸이 작거나 흐려 보임, L1처럼 작은 몸에서 깨짐) 값을 바꾸지 말고 회신에 캡처와 함께 적는다
2. **새 색 미리보기 깜빡임 되살리기**: `Hud.gd` `_track_preview_unlocks()`·`_flash_preview_slot()`을 main (`a21bda9`)과 같게 되돌린다 — JELLY에서도 새 색이 NEXT·THEN에 처음 나올 때 0.60초 테두리, 색은 `JellyOrbArt.color_for(color_index, level)`. 추가 요구 1의 미리보기 그림 투명 처리 (원 밖 알파 0·바깥 한 픽셀 비우기)는 그대로 둔다
3. 테스트 (핵심): `test_callouts.gd`의 JELLY 테두리 색 검사를 main 내용으로 되돌린다 (추가한 TURN 확인은 남겨도 된다). `test_jelly_visuals.gd`에 몸 재질 `edge_feather_px` = 1.5 (돌 몸 포함). 해시 그대로
4. 캡처 (항목 장면, 두 비율): `-JellyLookOnly` 다시. 더해서 원본 픽셀 확인용으로 추가 요구 1 캡처와 **같은 좌표**를 최근접 5배로 잘라 나란히 (전 | 후) 세 곳:
   - `235` 보라 L10 오른쪽 위 (330, 440) 70 × 70 — 진한 가장자리
   - 노랑 L9 오른쪽 아래 — 밝은 판에 묻히는 가장자리
   - 거의 가로인 위 가장자리 한 곳 (초록 등)
   - 좌표는 회신에 적고, 세 곳마다 바깥선을 가로지르는 한 줄 (판 → 몸 6픽셀)의 RGB를 전·후로 적는다
   - 캡처 장면에 찌그러진 몸 (착지·눌림)이나 돌이 있으면 그 경계도 한 곳
   - `40`·`42`에서 새 색 깜빡임 테두리가 다시 보이는지 (젤리 색)
5. 빌드 없음
- 건드리지 말 것: #164와 같다 (몸 색·층 수치·광택·그림자·미리보기 그림 포함). 2번의 `Hud.gd` 되돌리기만 예외
- 회신 맨 앞에: 핵심 테스트 실패나 해시 변경, 알파 깎기가 안 먹는 곳 (찌그러진 몸·L1·돌), 몸이 작거나 흐려 보이는 곳, 고리처럼 보이는 것

**#164 광택 다시 — 참고 영상 (사용자 2026-11-28)**
- 흐름: 사용자가 다른 게임 화면 (아이템 칸) 한 장을 주며 "광택이 지나가는 효과 첨부 이미지 같은 느낌으로" → 정지 화면이라 Claude가 시안을 네 번 냈다 (두 줄 반짝 / 넓고 완만 / 판 전체 한 줄 / 밝기 고르게 더하기). 모두 "그라데이션이 끊어져 있다" ("10% 20% 40% 60% 40% 20% 10%로 이어져야 되는데 10, 20, 60, 20, 40, 10 느낌") → 사용자 녹화 영상 (114 × 108, 3.2초) → Claude가 프레임별 밝기를 재서 시안 A·B·C (캔버스 "광택 비교") → 사용자 **"C로 해줘"**
- 영상에서 잰 것 (30 fps):
  - 크림색 빛이 칸 안의 **모든 것 위로** (아이콘 포함) 왼쪽 위 → 오른쪽 아래로 약 0.2초에 지나간다
  - 지나가는 방향 단면: 뒤 꼬리가 칸 폭의 약 60%에 걸쳐 완만하게 올라가고, 꼭대기 약 15%, 앞 끝 약 16%에서 부드럽게 끝난다. 꼭대기는 크림색으로 약 90% 덮는다
  - 지나간 뒤 칸 전체에 옅은 잔광 (약 15~20%, 0.25초). 0.45초 뒤 칸 전체가 55%까지 밝아졌다 0.45초에 꺼진다 (C에는 없음). 주기 약 1.5초
- 끊겨 보인 원인 (Claude): 지금 광택은 몸 셰이더 안에서 흰색을 섞는다. 그래서 얼굴·반사 자국 **아래**에 깔리고, 세기 (넓은 층 0.50)가 몸의 밝기 무늬 (밝은 가운데·진한 가장자리·반사 자국)보다 약하다. 흰색 섞기는 이미 밝은 곳에서 거의 안 보이므로 띠의 언덕이 몸 무늬에 따라 조각난다 (`235` 보라 L10 얼굴 아래 줄 측정: 가장 밝은 곳이 가운데가 아니라 진한 가장자리 쪽). 참고 영상은 진한 빛이 모든 것 위를 덮어 언덕이 끊기지 않는다
- C = 영상의 빛 + 잔광을 0.4초에 걸쳐 지나가게 (작은 젤리에서도 그러데이션이 보이게), 2초마다. 몸 전체가 밝아지는 부분은 뺐다

**#164 추가 요구 3** (같은 브랜치·같은 PR #165. 추가 요구 2와 함께 해도 된다. 2026-11-28 토요일 — 주말 가벼운 모드):
1. 몸 셰이더의 광택 (층 4: 넓은 층 + 앞 빛줄)과 그 uniform·상수 (`TAP_SHEEN_ANGLE_DEGREES`·`TAP_SHEEN_SWEEP_FRACTION`·`TAP_SHEEN_TRAVEL`·`TAP_SHEEN_HALF_WIDTH`·`TAP_SHEEN_BRIGHTNESS`·`TAP_SHEEN_STREAK_*`)를 지운다. 몸 층 0~3·5~7과 색은 그대로
2. **새 광택 덮개**: 젤리마다 `MeshInstance3D` 하나 (`Sheen`). 몸과 같은 메시·같은 변환 (`_mesh`의 자식으로 두면 찌그러짐·합체 배율·회전을 그대로 따른다)
   - 재질: `render_mode unshaded, blend_mix, depth_draw_never, depth_test_disabled, cull_back;` `render_priority` **13** (얼굴 12 위, 효과 14 아래). 깊이 검사를 끄는 이유: 얼굴·배 속 판이 몸보다 카메라 쪽에 있어서, 깊이 검사를 하면 눈 자리에서 빛이 끊긴다
   - p: 몸 셰이더와 같은 식 (화면 축, 반지름 단위, y 아래)
   - 빛 단면: 지나가는 방향 u = (1, 1) / √2 (화면 오른쪽 아래, 45°). x = dot(p, u) − rear(c) (띠 뒤끝부터 앞쪽으로 잰 거리, 반지름 단위)

     | x 구간 | 알파 |
     |---|---|
     | x < 0 또는 x ≥ 1.82 | 0 |
     | 0 ≤ x < 1.20 (꼬리) | PEAK × (x / 1.20)^1.5 |
     | 1.20 ≤ x < 1.50 (꼭대기) | PEAK |
     | 1.50 ≤ x < 1.82 (앞 끝) | PEAK × (1 − smoothstep(0, 0.32, x − 1.50)) |

     PEAK = 0.90
   - 이동: c = mod(animation_time + phase, 2.0) (주기 안 시각, 초). rear(c) = mix(−2.82, 1.0, smoothstep(0, 1, clamp(c / 0.40, 0, 1))). 앞 끝이 몸 바깥 (−1)에서 들어와 꼬리 시작이 반대쪽 몸 바깥 (+1)에서 나간다
   - 잔광 g(c): c < 0.30이면 0, 0.30 → 0.44초에 0 → 0.20 (선형), 0.44 → 0.80초에 0.20 → 0 (선형), 그 뒤 0
   - 합친 알파 A = 1 − (1 − band)(1 − g). `ALBEDO` = 크림 (244, 236, 198) / 255, `ALPHA` = A × `tap_sheen_strength` × edge_alpha (추가 요구 2의 가장자리 깎기와 같은 식 — 덮개 가장자리가 몸 가장자리와 맞게)
   - 주기 2.0초. 색마다 시작을 0.7초씩 (`TAP_SHEEN_PHASE_STEP` 그대로), 켜고 끄기 0.15초 (`TAP_SHEEN_FADE_SECONDS` 그대로)
   - 새 상수: `TAP_SHEEN_COLOR = Color8(244, 236, 198)`, `TAP_SHEEN_PERIOD = 2.0`, `TAP_SHEEN_SWEEP_SECONDS = 0.40`, `TAP_SHEEN_DIRECTION_DEGREES = 45.0`, `TAP_SHEEN_PEAK = 0.90`, `TAP_SHEEN_TAIL = 1.20`, `TAP_SHEEN_PLATEAU = 0.30`, `TAP_SHEEN_LEAD = 0.32`, `TAP_SHEEN_TAIL_POWER = 1.5`, `TAP_SHEEN_AFTERGLOW_TIMES = Vector3(0.30, 0.44, 0.80)` (시작·꼭대기·끝, 초), `TAP_SHEEN_AFTERGLOW_PEAK = 0.20`
   - `tap_sheen_strength`는 덮개 인스턴스에 넣고, 0이면 덮개를 숨긴다. 유령 불투명도: `_apply_visual_transparency()`에서 몸·얼굴과 같은 `transparency`. 덮개 재질도 `animation_time` 갱신 목록에 넣는다
3. 그대로: 광택이 보이는 조건 (누를 수 있는 젤리), 돌 (광택 없음), NEXT·THEN 미리보기 (광택 없음), 몸 층·색, 얼굴·배 속 그림, 그림자. 기호 (`OrbSymbols`, 13)와 순서가 같으니 둘이 한 젤리에 겹치면 기호가 위에 와야 한다 — 아니면 회신
4. 테스트 (핵심): 몸 셰이더에 광택 코드·uniform이 없다. 덮개 재질 수치 (위 상수), `render_priority` 13, 깊이 검사 끔. 단면 표본 (x = 0·0.6·1.2·1.35·1.66·1.82 → 0·0.318·0.90·0.90·0.45·0). 잔광 표본 (c = 0.2·0.44·0.62·0.9 → 0·0.20·0.10·0). 누를 수 없는 젤리·돌·미리보기에서 덮개가 숨겨짐. 해시 그대로
5. 캡처 (항목 장면, 두 비율): `-JellyLookOnly` 다시. 더해서 광택이 켜진 보라 L10 (없으면 가장 큰 젤리) 480 × 480 확대를 한 주기 안 c = 0.05·0.12·0.20·0.28·0.36·0.50초에 한 장씩 (빛이 얼굴을 덮고 지나가는 과정과 잔광)
6. 빌드 없음
- 회신 맨 앞에: 핵심 테스트 실패나 해시 변경, 덮개가 몸 밖으로 나오거나 이웃 젤리 위에 그려지는 곳, 빛이 얼굴 아래로 지나가는 곳, 기호·효과와의 순서 문제
- 참고: 캔버스 https://claude.ai/artifact/Rqz39mpo5Lt8MVM2XEqBQM 의 "광택 비교" C (게임 크기의 1.5배, 시안은 젤리 그림을 그대로 두고 덮개만 움직인다)

**#164 추가 요구 2·3 검수 (Claude, 2026-11-28, PR [#165](https://github.com/jeongmo-dot/gravity_orb/pull/165) `0b51c38`) — 병합 보류, 추가 요구 4**
- 된 것 (Claude가 diff로 봄):
  - 몸·덮개가 같은 `SCREEN_BODY_SHADER` (p 계산)와 `EDGE_FEATHER_SHADER` (`body_edge_alpha`)를 쓴다. 몸 `ALPHA = body.a × body_edge_alpha(NORMAL, VIEW)`, `JELLY_BODY_EDGE_FEATHER_PX = 1.5`
  - `Hud.gd`: main과 같다 (diff 0줄). `42` NEXT 확대에 젤리 색 테두리가 다시 보인다
  - 옛 광택 uniform·상수·코드가 지워졌다. `Sheen`은 `Mesh`의 자식이고 메시를 공유한다 (JELLY는 `setup()`에서 늘 `_ensure_unique_radius_resources()`를 거쳐 연결). 재질은 `render_priority` 13·깊이 검사 끔·`blend_mix`, 단면·잔광 식과 상수가 명세와 같다. 색별 시작은 인스턴스 값, 돌·세기 0이면 숨김, 유령 `transparency`도 따른다
- Codex 결과: `test_jelly_visuals.gd` 25/25, `test_callouts.gd` 14/14, `test_jolt_3d.gd` 44/44, 해시 그대로, 스모크 0, `-JellyLookOnly` 두 비율 종료 0. 기호와 겹치는 장면에서 기호가 덮개 위에 보인다
- Claude 확인 (다시 실행하지 않고 Codex 캡처로):
  - 광택: `241a`~`241f` (0.05~0.50초) — 0.12초에 왼쪽 위로 띠가 들어오고, 0.20초에 눈·입이 크림색에 잠기고, 0.50초에 몸 전체에 옅은 잔광. 참고 영상의 프레임 흐름과 같다. `235` 판에서 덮개가 몸 밖이나 이웃 위로 나오지 않는다 → 통과
  - **외곽: 거의 바뀌지 않았다.** `540x960-nearest5-comparison.png` 네 곳 모두 계단이 전과 거의 같다. 6픽셀 RGB 표에서 전이 폭은 여전히 약 1픽셀이고 경계만 안쪽으로 약 1픽셀 옮겨졌다 (초록 위쪽: 판·판·섞임·몸 → 판·판·판·섞임·몸)
  - 원인은 **명세 식의 잘못**이다. 화면 픽셀 차분으로 잰 |∇facing|는 바깥선 가까이에서 해석값보다 작아 facing / |∇facing|가 2e보다 크게 나오고, 그래서 램프가 1.5픽셀이 아니라 1픽셀 안에서 끝난다. 게다가 중심이 바깥선 밖인 픽셀은 facing < 0이라 알파 0이 되어, MSAA가 주던 바깥쪽 부분 덮임까지 사라진다
- 사용자에게 보고하고 물었다 (같은 PR에서 두 방법 비교 캡처 / 광택만 먼저 병합) → **"1번"** (같은 PR에서 비교)

**#164 추가 요구 4** — 외곽선 두 방법 비교 캡처 (같은 브랜치·같은 PR #165. 2026-11-28 토요일 — 주말 가벼운 모드. 고르기 전 비교라 변형 설정은 커밋하지 않는다):
1. 변형 세 가지를 같은 장면·같은 좌표로 캡처한다 (540×960만 — 비교용):
   - 지금: `JELLY_BODY_EDGE_FEATHER_PX` 1.5
   - A: 1.5 → **3.0** (몸·돌·덮개 모두)
   - B: 3D를 2배 해상도로 그린다 — `rendering/scaling_3d/scale` = 2.0 (bilinear), 깎기 1.5 그대로. 먼저 Compatibility 렌더러와 `canvas_items` 늘이기에서 1보다 큰 값이 실제로 3D 내부 해상도를 키우는지 확인한다. 안 되면 B는 빼고 이유를 회신한다
2. 결과물:
   - 네 곳 (보라 (330,440)·노랑 (200,552)·초록 (363,304)·돌 (270,439)) 70 × 70을 최근접 5배로 지금 | A | B 나란히 한 장
   - 같은 네 곳의 판 → 몸 6픽셀 RGB 표 (세 변형)
   - `235` 판의 (140,330) 260 × 260을 최근접 2배로 지금 | A | B 나란히 한 장 (실제 크기에 가까운 인상)
   - 몸 크기: 보라 L10의 보이는 가로 지름 (판 대비 알파 0.5 기준, 픽셀)을 세 변형에서
   - B의 비용: 같은 장면에서 프레임 시간 (평균·최대, ms)을 지금과 B로 짧게 (이 PC 기준)
3. 변형은 임시로 바꿔 캡처한 뒤 되돌린다 (상수·`project.godot` 커밋 없음, 워킹트리 깨끗하게). 캡처 도구에 변형 스위치가 필요하면 도구만 커밋해도 된다. 테스트 추가 없음
4. 빌드 없음
- 회신 맨 앞에: B가 되는지, 세 변형의 계단 차이 (Codex 관측), 몸 크기 차이, B의 프레임 시간
- 사용자가 고르면 고른 설정만 반영하는 작은 요구가 따로 간다

**#164 추가 요구 4 결과 (Codex `0849bd0`, Claude 확인 2026-11-28) — 사용자 "B"**
- B가 된다: Compatibility + `canvas_items`에서 3D 내부 버퍼가 540×960 → 1080×1920, 최종 화면은 540×960
- Claude가 `edges-nearest5.png`·`board-nearest2.png`와 6픽셀 RGB 표로 본 것:
  - 지금 (1.5): 전이 약 1픽셀, 계단 보임
  - A (3.0): 전이 약 2픽셀 (초록 위쪽 판 → 0.25 → 0.72 → 몸), 가장 부드럽지만 살짝 흐릿. 보라 L10 지름 −1.39px
  - B (3D 2배, 1.5): 전이 약 1픽셀이지만 또렷하고 가장자리 밝기의 들쭉날쭉함이 줄었다. 지름 +0.49px. 프레임 간격 평균 +0.038ms (RTX 4070 Ti SUPER)
  - 2배 확대 (실제 크기에 가까움)에서는 셋의 차이가 작다
- 사용자에게 두 장을 보여 주고 물었다 (A / B / A+B 비교 한 번 더) → **"B"**

**#164 추가 요구 5** — B 적용 (같은 브랜치·같은 PR #165. 2026-11-28 토요일 — 주말 가벼운 모드):
1. `project.godot`: `rendering/scaling_3d/scale` = **2.0**, 모드 bilinear (추가 요구 4의 B와 같은 설정). `JELLY_BODY_EDGE_FEATHER_PX` 1.5·MSAA 4배·메시 64 × 32 그대로
2. 3D 내부 해상도가 두 배가 되므로, 화면 픽셀 크기에 기대는 3D 셰이더·효과 (`SCREEN_PIXEL_SIZE`·`VIEWPORT_SIZE`·`FRAGCOORD`·픽셀 단위 두께 등)를 찾아 회신에 적는다. 모양이 바뀌는 곳이 있으면 고치지 말고 캡처와 함께 적는다 (`fwidth`로 재는 것은 그대로 맞는다)
3. 테스트 (핵심): 프로젝트 설정 값 (배율 2.0·bilinear), 해시 그대로
4. 캡처 (두 비율): `-JellyLookOnly` 다시 + 효과가 보이는 기존 JELLY 장면 세 장 (터짐·합체·흡수 — 이름은 Codex가 고른다) 지금과 나란히. 경계 확대 `240`
5. 빌드 없음
- 회신 맨 앞에: 핵심 테스트 실패나 해시 변경, 화면 픽셀에 기대어 모양이 바뀐 3D 셰이더·효과, 2D (HUD·미리보기)가 흐려지거나 바뀐 곳
- 그 뒤: Claude 검수 → 사용자 "병합" → squash 병합. 기획서 (원본·`docs/reference/` 사본)의 젤리 그림 설명 (몸 A·광택 덮개·외곽)은 Claude가 병합 때 고친다

**#164 추가 요구 5 검수 (Claude, 2026-11-28, PR [#165](https://github.com/jeongmo-dot/gravity_orb/pull/165) `e2be12a`) — 병합 보류, 추가 요구 6**
- 된 것: `project.godot`에 `scaling_3d/mode=0`·`scaling_3d/scale=2.0` 두 줄만 (코드 변경 없음). `test_jelly_visuals.gd` 26/26 (배율·모드 검사), `test_jolt_3d.gd` 44/44, 해시 그대로, 스모크 0, `-JellyLookOnly` 두 비율 38장 종료 0. 화면 픽셀 감사: 프로덕션 셰이더에 `SCREEN_PIXEL_SIZE`·`FRAGCOORD` 없음, `SpaceBackdrop`은 논리 뷰포트 기준, `TimedLabel3D`는 `fixed_size`
- Claude 확인 (Codex 캡처): `edge-540x960.png` L10 가장자리 계단이 부드러워졌다. 시한 숫자 7·배경 점은 테두리가 살짝 부드러워진 정도. HUD 점수·NEXT·THEN은 픽셀이 같다 (Codex 측정)
- **문제 — 작은 십자 반짝이가 가늘고 옅어졌다**: `effects-540x960.png`의 합체 (`13`)·흡수 (`14`)·터짐 (`15`)에서 십자 입자가 2배 쪽이 눈에 띄게 옅다 (흡수 장면 3배 확대로 확인). 입자 선 두께가 화면 약 1픽셀이라 2배로 그린 뒤 줄이면 반 픽셀이 되어 절반쯤 옅어진다. 위치·범위는 같다
- 사용자에게 보여 주고 물었다 (두께를 되돌리기 / 그대로) → **"반짝이는 없애줘"**

**#164 추가 요구 6** — JELLY의 십자 반짝이 입자 없애기 (같은 브랜치·같은 PR #165. 2026-11-28 토요일 — 주말 가벼운 모드):
1. JELLY 모드에서 아래 입자를 만들지 않는다 (모두 같은 십자 별 모양 — `_new_effect_particle_shader()`·`ColorEffectVisual._star_material()`):

   | 어디서 | 노드 이름 | 언제 |
   |---|---|---|
   | `FeedbackDirector` 합체 | `JellyMergeStardust` | 합체·흡수 |
   | `FeedbackDirector._create_jelly_max_feedback()` | `JellyMaxSparkle` | 최고 레벨 합체·MAX 정리 (잭팟) |
   | `FeedbackDirector._play_blast_feedback()` | `BlastDebris`·`BlastSparks`·`BlastTwinklingStars` | 대폭발·톡 터짐·FINAL MOVE |
   | `ColorEffectVisual` | `ModeStardust` 점 (PUSH·PULL·LIFT) | 합체·MAX 정리 색 효과 |

   - JELLY가 아닌 모드 (보관용)는 그대로 둔다 — 모드로 갈라 막는다 (설정 값 `fx_color_effect_visuals_enabled`를 끄면 PULL 펀치까지 사라지므로 쓰지 않는다)
2. 그대로: 빛 구름 (`JellyMaxCloudPulse`·`BlastNebulaL4`·`BlastSupernova`·`BlastLocalFlash`), 빛 (`_create_light`), 화면 번쩍 (L9 이상), 흔들림·히트스톱, 젤리 펀치 (`play_visual_punch`·`play_visual_pull_punch`), 소리, 색 효과의 물리 (밀기·당기기·흔들기), 젤리 얼굴의 반짝 눈·L10 깜빡임, 광택 덮개
3. 테스트 (핵심): JELLY에서 합체·흡수·최고 레벨 합체·대폭발·톡 터짐·MAX 정리 때 위 이름의 입자가 0개이고 `ColorEffectVisual` 점이 보이지 않는다 (빛 구름·빛은 그대로 생긴다). 지금 이 입자 수를 확인하는 기존 테스트는 JELLY 기대값을 0으로 고친다 (보관 모드 기대값은 그대로). 해시가 바뀌면 이유와 새 값을 회신
4. 캡처 (두 비율): 기존 `13` 합체·`14` 흡수·`15` 터짐과 MAX 정리 (잭팟) 장면을 지금 (`e2be12a`)과 나란히. `-JellyLookOnly`는 이번에 다시 하지 않아도 된다
5. 빌드 없음
- 회신 맨 앞에: 핵심 테스트 실패나 해시 변경, 위 표 밖에서 찾은 십자 입자 (있으면 지우지 말고 이름·장면을 회신), 지운 뒤 효과가 비어 보이는 장면

**#164 마무리 (Claude, 2026-11-28)**
- 추가 요구 6 검수 (`28f5410`): `FeedbackDirector`는 JELLY에서 `JellyMergeStardust`·`JellyMaxSparkle`·`BlastDebris`·`BlastSparks`·`BlastTwinklingStars`를 만들지 않고, `ColorEffectVisual`은 JELLY에서 점을 숨긴다 (보관 모드 그대로). 빛 구름·빛·번쩍임·흔들림은 같은 분기에 남았다. `test_feedback.gd` 14/14·`test_jelly_visuals.gd` 27/27·`test_jolt_3d.gd` 44/44, 해시 그대로. `13`~`16` 두 비율에서 십자 입자 없음 — 합체·흡수는 결과 젤리와 짧은 펀치 외 연출이 거의 남지 않는다 (사용자에게 알림, 추가 연출 없음)
- 사용자 "병합" → PR [#165](https://github.com/jeongmo-dot/gravity_orb/pull/165) squash 병합 `9c3cbca`. 로컬 브랜치 삭제, 원격 브랜치는 남김
- 기획서 0.16.41 (원본·`docs/reference/` 사본): 몸 A·그림자·미리보기, 외곽 3D 2배, 크림색 광택 덮개, 십자 반짝이 입자 없음
- 평일에: 전체 회귀·기본 전체 캡처 (3D 2배 해상도가 모든 장면에 걸린다)

**#165 젤리 밑 그림자 없애기** (사용자 2026-11-28, 캡처 — 분홍 젤리 아래 옅은 타원 — "바닥이 없는데 바닥 그림자가 생기는 중")
- Claude 진단:
  - #164 요구 4의 그림자 (`Shadow` 노드)다. 시안 A에 있어 Claude가 명세에 넣었다 (사용자 요청 아님). 자리가 늘 젤리 중심 + 화면 아래 1.06 R로 고정이라, 젤리가 공중에 있든 다른 젤리 위에 얹혀 있든 중력이 어느 쪽이든 그 밑에 바닥 그림자가 생긴다. 판은 정면에서 보는 벽이라 젤리 밑에 바닥이 없다
  - **명세 잘못 (Claude)**: §12-ONE.4 "공 바깥의 그림자·외곽선·띠" (사용자 2026-10-26 — 어떤 이유로도 두지 않는다)를 어겼다. Codex 구현은 명세대로다
- **#165 요구**:
  1. JELLY 젤리 밑 그림자를 지운다 (숨기기가 아니라 코드·노드를 없앤다):
     - `scenes/Orb3D.tscn` `Shadow` 노드
     - `scripts/spike/Orb3D.gd` `_shadow`와 그 쓰임 (`setup()`의 보이기·메시·재질, `_apply_visual_transparency()`의 색·불투명도, `_update_visual_transform()`의 자리·크기)
     - `scripts/core/JellyOrbArt.gd` `JELLY_BODY_SHADOW_OFFSET`·`_RADII`·`_FALLOFF`·`_ALPHA`, `_shadow_material`, `shadow_material()`, 그리고 `prewarm()`·재질 초기화·`shared_material_count()`의 그림자 몫
  2. 그대로: 몸 층·색, 광택 덮개, 얼굴·배 속 그림·기호, 그리는 순서 (몸 10·배 11·얼굴 12·기호·광택 13·효과 14), 경계 (MSAA 4배·메시 64 × 32·깎기 1.5·3D 2배), NEXT·THEN 미리보기 (원래 그림자 없음), 빛의 그림자 끔 (#111), 규칙
  3. 젤리 둘레에 어두운 타원·띠·외곽선을 그리는 것이 또 있으면 지우지 말고 이름·장면을 회신
  4. 테스트 (주말 핵심): `test_jelly_visuals.gd`
     - `test_jelly_shadow_follows_radius_and_ghost_alpha_below_bodies()` → "JELLY·보관 모드 젤리에 `Shadow` 노드가 없다"로 바꾼다
     - `prewarm()` 재질 수 기대값에서 그림자 하나를 뺀다 (광택 덮개 재질은 그대로)
     - `test_jelly_scene_lighting_and_all_orb_meshes_disable_shadows()`는 그대로
     - 해시가 바뀌면 이유와 새 값을 회신
  5. 캡처 (두 비율): `-JellyLookOnly` 다시 + L5 확대 한 장을 `9c3cbca`와 나란히 (젤리 밑이 판 색 그대로인지). 기본 전체 캡처는 평일에
  6. 빌드 없음
- 공유 트리에 커밋 안 된 `project.godot` 변경이 있다 (사용자 편집기 저장 — 기본값 `scaling_3d/mode=0` 줄이 빠지고 `scaling_3d/scale=2.0` 순서만 바뀜, 값은 같다). 커밋에 넣지 말고 되돌리지도 않는다
- 회신 맨 앞에: 핵심 테스트 실패나 해시 변경, 젤리 둘레에 남은 어두운 타원·띠·외곽선

**#165 검수 (Claude, 2026-11-29 — PR [#166](https://github.com/jeongmo-dot/gravity_orb/pull/166) `109f058`, 재실행 없음)**
- diff: `Orb3D.tscn` `Shadow` 노드, `Orb3D.gd`의 `_shadow`·`setup()` 보이기·재질·`_apply_visual_transparency()` 색·불투명도·`_update_visual_transform()` 자리·크기, `JellyOrbArt.gd`의 `JELLY_BODY_SHADOW_*` 4개·`_shadow_material`·`shadow_material()`·`prewarm()`·`clear_cache()`·`shared_material_count()` 몫이 지워졌다. `scripts`·`scenes`·`tests`에 남은 그림자 참조 없음 (`cast_shadow` 끔만 남음). 광택·몸·얼굴·그리는 순서 그대로
- 테스트: 그림자 테스트를 "JELLY·보관 모드 젤리에 `Shadow` 노드 없음"으로 바꾸고 MSAA·메시 검사는 유지, `prewarm()` 재질 수 +2 → +1. `test_jelly_visuals.gd` 27/27, 해시 `70dde5ab…` 그대로 (Codex)
- 캡처 (`-JellyLookOnly` 두 비율 38장): `237b` L5 확대 전 (`artifacts/inbox-165-before/`) | 후 — 젤리 밑 옅은 타원이 사라지고 판 체크 무늬가 그대로 보인다. 몸·광택·얼굴은 같다. `235`·`238` (여러 젤리·왼쪽 중력)에서 젤리 둘레에 어두운 타원·띠·외곽선 없음
- 통과. 사용자 "병합" 대기. 병합할 때 기획서 0.16.42: 0.16.41의 "젤리 밑에 옅은 그림자" 문구를 지운다

**#165 마무리 (Claude, 2026-11-29)**
- 사용자 "병합" → PR [#166](https://github.com/jeongmo-dot/gravity_orb/pull/166) squash 병합 `b753c74`. 로컬 브랜치 삭제, 원격 브랜치는 남김
- 기획서 0.16.42 (원본·`docs/reference/` 사본): 변경 기록, 그림 설명에서 젤리 밑 그림자 문구 정리, "젤리 그림자·외곽선 없음" 항목 (2026-10-26 결정을 기획서에도 적음)
- 평일에: 전체 회귀·기본 전체 캡처 (#164 3D 2배와 함께)

### 12-ONE.50 NEXT·THEN 칸 넓히기 — 두 칸 470, 6개까지 (#166)
사용자 (2026-11-29, NEXT `x6`·THEN `x6`에서 젤리가 겹친 캡처): "여기 공의 위치가 더 넓게 나와야 할 것 같아. 6개 위치. 공이 커지는 것을 고려해서" → 시안 (캔버스 `NextSlots`) → 2026-12-04 **"C로 해줘"**

- 원인 (Claude): #157 명세 (§12-ONE.47 6번)가 칸을 NEXT 200×200·THEN 152×152로 정했다. #122 (§12-ONE.15) 때 칸은 약 480·370이었다. 미리보기 젤리는 판 위와 같은 크기 (배율 = 판 투영 너비 ÷ `board_size`, 가로 1080에서 약 1.031)라 L1 지름 약 51.6, L2 약 82.5, 시한 L5 약 165다. NEXT 200 칸에서는 L1 4개 (지름 합 약 206)부터 겹친다. 또 `MAX_PREVIEW_COUNT` 5라 6개째는 `x6` 글자로만 나온다
- Claude의 첫 시안 A·B는 시한 L5를 줄여 그려 #122 결정 ("판 위와 같은 크기")을 어겼다. 그래서 거두었다
- 한 묶음에서 나올 수 있는 것 (규칙 그대로):
  - 개수 예산은 10턴마다 1씩 늘어 최대 6이다 (`spawn_count_max` 6, 51턴부터). L1은 1, L2는 2를 쓴다 (가중치 0.9·0.1)
  - 시한 젤리 (`jelly_timed_level` 5)는 묶음 맨 앞 하나를 바꾼다. 개수는 늘지 않는다
  - 가장 넓은 묶음은 시한 L5 + L1 5개다. 지름 합 410 × 1.031 ≈ 422.7

**#166 요구** (C안 — 좌우 배치는 그대로 두고 두 칸을 같은 크기로 넓힌다. 2026-12-04 금요일 — 평일, 풀테스트에 가깝게):
1. `Hud.hud_layout()`의 칸 (선반 `preview_shelf`는 지금 그대로 — 가로 1080에서 1000 × 340):
   - 칸 폭 `well_w = (shelf.size.x − 60) / 2` (선반 1000이면 470), 높이 200
   - `next` = Rect2(shelf.x + 20, shelf_top + 110, well_w, 200)
   - `then` = Rect2(shelf.x + 40 + well_w, shelf_top + 110, well_w, 200) — 두 칸 사이 20, THEN도 NEXT와 같은 높이·크기
   - `next_label` = Rect2(`next` 가운데 x − 80, shelf_top + 62, 160, 48), `then_label` = Rect2(`then` 가운데 x − 70, shelf_top + 68, 140, 42) — 꼬리표가 각 칸 가운데 위에 오고, 아래 끝이 칸 위 끝에 닿는다
   - `next_count` = Rect2(`next_label` 오른쪽 끝 + 8, shelf_top + 66, 80, 40), `then_count` = Rect2(`then_label` 오른쪽 끝 + 8, shelf_top + 69, 80, 40)
   - 1080 × 1920 값 (논리 px, 위치·크기):

     | 이름 | x | y | 폭 | 높이 |
     |---|---|---|---|---|
     | NEXT 칸 | 60 | 1650 | 470 | 200 |
     | THEN 칸 | 550 | 1650 | 470 | 200 |
     | NEXT 꼬리표 | 215 | 1602 | 160 | 48 |
     | THEN 꼬리표 | 715 | 1608 | 140 | 42 |
     | NEXT 개수 글 | 383 | 1606 | 80 | 40 |
     | THEN 개수 글 | 863 | 1609 | 80 | 40 |
2. `MAX_PREVIEW_COUNT` 5 → **6**. 개수 글 `x%d`는 지금처럼 묶음이 이 값보다 클 때만 보인다 (지금 규칙으로는 나오지 않는다)
3. 칸 안 좌우 여백 **12**: 새 상수 `PREVIEW_WELL_PADDING_X = 12.0`. `_render_preview()`가 `preview_item_centers()`에 `region.size.x − 2 × PREVIEW_WELL_PADDING_X`를 넘긴다 (470이면 446). 간격 규칙은 #122 그대로다 — 기본 `PREVIEW_GAP` × 배율, 모자라면 줄이고, 그래도 넘치면 크기는 그대로 두고 겹친다
   - 어림 (배율 1.031, 폭 446):

     | 묶음 | 지름 합 | 간격 |
     |---|---|---|
     | L1 6개 | 309.3 | 16.5 (기본) |
     | 시한 L5 + L1 5개 (가장 넓음) | 422.7 | 약 4.7 |
     | L1 4개 + L2 1개 | 288.7 | 16.5 (기본) |
     | L2 5개 (캡처 `70`) | 412.4 | 약 8.4 |

   - 세로: 시한 L5 (지름 약 165)가 칸 가운데 + 8에 있으면 위 여백 약 25.5, 아래 약 9.5다
4. 그대로:
   - 젤리 세로 자리 (칸 가운데 + 8)·가운데 모으기·공 크기 (판 투영 배율)·THEN 알파 0.5
   - 칸 색·모서리, 꼬리표 색·글자 크기, 미리보기 그림·시한 숫자
   - 새 색 깜빡임 테두리: 칸 (= 미리보기 영역)과 같은 크기라 같이 커진다. 색·시간은 그대로
   - 선반 (`PREVIEW_SHELF_HEIGHT` 340·자리·색), 위 HUD, 판
5. `scenes/UI.tscn`의 `NextPreviewWell`·`ThenPreviewWell`·꼬리표·개수 글 기본 offset을 1번 표 값으로 맞춘다. 편집기 보기용이고, 실행 때는 `hud_layout()`이 덮는다
6. 테스트 (평일):
   - `tests/test_screen_layout.gd`:
     - `test_preview_orbs_match_board_scale_and_count_uses_actual_jelly_items()`: 개수 1·2·5·6·7. 6까지는 다 그리고 개수 글을 숨긴다. 7이면 6개를 그리고 `x7`을 보인다
     - 새 테스트 (배치): 1080 × 1920과 1080 × 2340에서 두 칸이 470 × 200이고 1번 식 자리에 있다. 두 칸이 선반 안에 있고 서로 겹치지 않는다 (사이 20). 꼬리표는 칸 가운데 위·선반 안, 개수 글은 선반 안이다
     - 새 테스트 (가장 넓은 묶음): 실제 장면의 판 투영 배율로 NEXT에 시한 L5 (`radius_for_level(jelly_timed_level)`) + L1 5개를 넣는다. 간격 ≥ 0이고, 모든 젤리가 칸 안 좌우 여백 12 안과 칸 위아래 안에 있다. L1 6개는 간격 = `PREVIEW_GAP` × 배율
     - #157 칸 크기 검사 (200·152) → 두 칸 모두 470 × 200
   - `hud_layout()`을 쓰는 다른 테스트 (`test_callouts.gd` 등) 통과
   - 전체 회귀 `tests/run_tests.ps1`, 해시
7. 캡처 (두 비율, 평일이라 기본 전체 캡처 + 크기 검사):
   - 기존 `66`~`70`·`201`이 새 칸으로 나온다
   - 새 장면 둘 (번호는 Codex가 빈 번호로):
     - NEXT·THEN 각각 L1 6개
     - NEXT 시한 L5 + L1 5개, THEN L1 4개 + L2 1개
   - 회신에 두 비율의 배율, 가장 넓은 묶음의 간격, 젤리 끝과 칸 끝 사이 최소 거리 (좌·우·위·아래)를 적는다
   - 이 전체 회귀·전체 캡처가 #164·#165의 평일 확인 (3D 2배·그림자 삭제 뒤 모든 장면)을 겸한다
8. 빌드 없음. 여러 판 봇 플레이 없음 (UI 항목)

- 시안: 캔버스 https://claude.ai/artifact/UMGhZ1B851S4yKAdLM3LSU 보드 `NextSlots` — "C · 넓은 두 칸"·"가장 넓은 묶음"·"초반" 줄. 좌표는 선반 기준이고 바깥 테두리를 포함한다
- 회신 맨 앞에: 핵심 테스트 실패나 해시 변경, 두 비율의 배율·가장 넓은 묶음 간격, 칸·꼬리표가 다른 HUD와 겹치는 곳, 전체 캡처에서 깨진 장면

**#166 검수 (Claude, 2026-12-04 — PR [#167](https://github.com/jeongmo-dot/gravity_orb/pull/167) `cf0af43`, 재실행 없음)**
- diff:
  - `hud_layout()`의 칸 폭 `(shelf − 60) × 0.5`·두 칸 자리·꼬리표·개수 글이 명세 식과 같다
  - `MAX_PREVIEW_COUNT` 6. `PREVIEW_WELL_PADDING_X` 12를 `_render_preview()`가 칸 폭에서 양쪽으로 뺀다
  - 간격·겹침 규칙, 판 투영 배율, THEN 알파는 그대로다. `UI.tscn` 기본 offset은 1번 표와 같다
- 테스트 (`test_screen_layout.gd` 10/10, Codex):
  - 개수 1·2·5·6·7
  - 두 비율 칸 배치: 470 × 200, 사이 20, 꼬리표가 칸 가운데, 모두 선반 안
  - 가장 넓은 묶음: 간격 ≥ 0, 좌우 여백 12, 세로로 칸 안
  - #157 칸 크기 검사는 반응형 식으로 바뀌었다
  - L1 6개 간격 = `PREVIEW_GAP` × 배율은 테스트에 없다. 대신 Claude가 `242`에서 중심 간격 68 논리 px (51.6 + 16.5)를 확인했다
- 범위 밖 수정: `test_color_effect_visuals.gd` JELLY 기대값 2개를 고쳤다 (십자 입자 12·1 → 0). #164 추가 요구 6 때 고쳤어야 할 오래된 기대값인데, 주말이라 전체 회귀를 돌리지 않아 남아 있었다. 명세와 맞으므로 받아들인다
- 캡처 (Claude가 봄: `242`·`243`·`201`·`70`·`67` 두 비율 선반 확대, `243` 전체 화면):
  - 두 비율이 같다
  - `243` (시한 L5 + L1 5개)은 겹치지 않는다. 큰 젤리 왼쪽 끝은 논리 72 (칸 60 + 여백 12), 마지막 L1 오른쪽 끝은 약 517 (칸 안 끝 518)이다
  - `70` (L2 5개)은 이제 겹치지 않는다. 판과 위 HUD는 그대로다
- **전체 회귀 미완료**:
  - 장기 묶음 (반복 시뮬레이션)은 사용자 요청으로 중단했다
  - 일반 묶음은 위 2건 말고는 결과 수가 회신에 없다
  - 해시 `70dde5ab…`는 그대로다
  - 기본 전체 캡처 두 비율 446장은 크기 검사 종료 0이다. 낱장으로 본 것은 `242`·`243`뿐이다 (Codex)
- 판정: 통과. 사용자 "병합" 대기

**#166 마무리 (Claude, 2026-12-05)**
- 사용자 "전체 회귀 마저 진행하고 병합" → Claude가 PR 머리 `cf0af43`에서 `tests/run_tests.ps1` 전체를 돌렸다 (사용자 직접 요청 — 주말이지만 따른다): 일반 394/394·장기 4/4·성능 5/5, 래퍼 종료 0, 114초. `JELLY_VISUAL_STATE_HASH` `70dde5ab…` 그대로
- 이것으로 #164·#165의 평일 확인 (3D 2배·그림자 삭제 뒤 전체 회귀, 기본 전체 캡처 크기 검사)도 끝났다
- PR [#167](https://github.com/jeongmo-dot/gravity_orb/pull/167) squash 병합 `576104a`. 로컬 브랜치 삭제, 원격 브랜치는 남김
- 기획서 0.16.43 (원본·`docs/reference/` 사본): 변경 기록, 미리보기 항목에 "NEXT·THEN 칸이 같은 크기, 한 턴 최대 6개를 모두 보여 준다"

### 12-ONE.51 화면 흔들림 없애기 — 젤리만 흔들린다 (#167)
사용자 (2026-12-11): "지금 공 합쳐질 때마다 쉐이크 들어가는 공 색깔이 있어?" → Claude: 파랑 → **"공이 흔들려야 하는데 화면이 흔들려서, 불쾌감만 주고 있어."** → Claude: 화면이 흔들리는 곳이 두 군데 더 있다 (파랑 터치 소폭발의 판 흔들림, 대폭발·터치 소폭발·잭팟의 카메라 흔들림) → **"둘 다 없애"**

- 지금 JELLY에서 화면이나 판이 흔들리는 곳은 세 군데다:

  | 언제 | 무엇이 | 코드 | 세기 |
  |---|---|---|---|
  | 파랑 합체·파랑 잭팟 (SHAKE 색 효과, #74 재배치) | 판·틀 (`Board3D/VisualTilt` 위치) | `FeedbackDirector._play_color_effect_visual()`의 `_color_frame_shakes` | 최대 6px, 0.25초 (`COLOR_SHAKE_*`). 레벨과 상관없이 매번 |
  | 파랑 터치 소폭발 (지진 `QUAKE`) | 판·틀 | `play_reaction_visuals()`의 `_color_frame_shakes` | 같음 |
  | 대폭발·터치 소폭발·잭팟·FINAL MOVE 터짐 | 카메라 (`h_offset`·`v_offset` — 3D 화면 전체) | `_play_blast_feedback()` 끝의 `_start_reaction_shake()` → `_update_shake()` | `fx_shake_px` 16 × 레벨 배율 × 세기, `fx_shake_time` 0.4초 × 세기 (터치 소폭발은 세기 0.5) |

- 젤리가 흔들리는 것은 따로 있다 (물리): 파랑 합체는 `Board3D.apply_shockwave()`가 판 위 젤리 (유령·입구 대기 제외)마다 무작위 방향 속도 `green_shake_speed` 150 × (1 + 0.2 × (레벨 − 1)) (상한 600, 잭팟은 둘 다 × 3)를 주고, 지진 터치 소폭발도 젤리를 무작위 방향으로 민다 (`Board3D` 지진 경로). 사용자가 원하는 흔들림은 이쪽이다

**#167 요구** (2026-12-11 금요일 — 평일, 풀테스트에 가깝게):
1. JELLY에서 위 표의 세 흔들림을 모두 없앤다. 판·틀 위치와 카메라 `h_offset`·`v_offset`이 늘 0이다
   - 보관 모드 (JELLY가 아닌 모드)는 그대로 둔다. 모드로 갈라 막는다
   - 설정 값 (`fx_enabled`·`color_effects_enabled`·`fx_color_effect_visuals_enabled`·`fx_shake_px`·`fx_shake_time`)으로 끄지 않는다. 다른 연출이나 보관 모드까지 바뀐다
2. 그대로:
   - 젤리 흔들기: 파랑 합체 SHAKE 물리 (방향·세기·상한·잭팟 배율), 지진 터치 소폭발의 젤리 밀기
   - `default_config.tres` 값, 다른 색 효과·터치 효과
   - 히트스톱, 번쩍임 (L9 이상), 빛 구름·빛, 젤리 펀치, 소리, 진동 (햅틱)
   - 중력을 바꿀 때 판 기울기 (`VisualTilt` 회전 — 흔들림이 아니라 기울기다)
3. 위 표 밖에서 JELLY의 판·틀·카메라·화면을 흔드는 코드를 찾으면 지우지 말고 이름·장면을 회신한다
4. 테스트 (평일):
   - `test_color_effect_visuals.gd` `test_jelly_keeps_color_feedback_without_ring_geometry()`: JELLY 파랑 합체에서 `active_color_frame_shake_count()` 0, `_process()` 뒤에도 `VisualTilt` 위치 (0, 0)
   - 새 검사 (JELLY):
     - 파랑 잭팟 (MAX_CLEAR)과 지진 터치 소폭발도 판 흔들림 0
     - 대폭발 (L10 + L10)·터치 소폭발·잭팟 뒤 `_process()`를 몇 번 돌려도 카메라 `h_offset`·`v_offset` 0
     - 파랑 합체에서 판 위 젤리는 여전히 속도 변화를 받는다 (`apply_shockwave()` 결과나 속도로)
   - 보관 모드 검사 (`test_shake_moves_board_visual_frame_not_camera_and_restores()`, `test_gravity_switch_feedback.gd` `test_tilt_rotation_and_blue_frame_shake_position_coexist_and_restore()`, 카메라 흔들림 검사)는 그대로 통과
   - 전체 회귀 `tests/run_tests.ps1`. 해시는 그대로여야 한다 (물리는 바뀌지 않는다). 바뀌면 이유와 새 값을 회신
5. 캡처 (두 비율):
   - 파랑 합체 0.08초 뒤, 대폭발 0.08초 뒤 각 한 장을 지금 (`ae16756`)과 나란히. 판 틀 왼쪽 위 모서리 좌표 (창 픽셀)를 전·후로 적는다. 기존 장면이 있으면 그것을 쓰고, 없으면 새로 만든다 (번호는 Codex가 빈 번호로)
   - 기본 전체 캡처 (평일) + 크기 검사
6. 빌드 없음, 여러 판 봇 플레이 없음 (연출 항목)

- 기획서: 병합 때 (1) 3.5 「색별 반응 효과」 표를 지금 배정으로 고친다. 표는 아직 0.9.2 기준 (파랑 흡인·초록 진동)이고, 실제는 #74부터 파랑 흔들기·보라 끌기다. JELLY 네 색은 분홍 밀기·파랑 흔들기·초록 밀기·노랑 띄우기. (2) JELLY 연출 설명에서 화면 흔들림을 지운다 (0.16.41 "빛 구름·번쩍임·흔들림…" 등)
- 회신 맨 앞에: 핵심 테스트 실패나 해시 변경, 표 밖에서 찾은 흔들림 코드, 흔들림을 뺀 뒤 대폭발이 밋밋해 보이는 장면

**#167 검수 (Claude, 2026-12-11 — PR [#168](https://github.com/jeongmo-dot/gravity_orb/pull/168) `cda1594` 초안, 재실행 없음)**
- diff (`FeedbackDirector.gd` 세 줄):
  - `play_reaction_visuals()`: 지진 터치 소폭발의 `_color_frame_shakes`가 JELLY가 아닐 때만 생긴다
  - `_play_color_effect_visual()`: SHAKE 판 흔들림이 JELLY가 아닐 때만 생긴다
  - `_start_reaction_shake()`: JELLY면 바로 돌아간다. 대폭발·터치 소폭발·잭팟·FINAL MOVE의 카메라 흔들림이 모두 이 함수 하나를 거친다
  - 모드로만 갈랐고 설정 값·젤리 물리 (`Board3D.apply_shockwave()`)·히트스톱·번쩍임·빛·소리·판 기울기는 손대지 않았다. 보관 모드 경로는 그대로다
- 테스트 (Codex, 종료 코드는 못 받음): `test_color_effect_visuals.gd` 9/9, `test_feedback.gd` 14/14, `test_gravity_switch_feedback.gd` 7/7, `test_shockwave.gd` 13/13
  - JELLY 파랑 합체: 판 흔들림 0, 0.08초 뒤 `VisualTilt` 위치 0
  - JELLY 대폭발·터치 소폭발 (지진)·잭팟: 0.04초씩 세 번 돌리는 동안 판 흔들림 0·틀 위치 0·카메라 `h_offset`·`v_offset` 0
  - 보관 모드 판 흔들림·기울기 검사는 그대로 통과
  - 명세의 "JELLY 파랑 합체 뒤 젤리 속도 변화" 검사는 없다. 물리 코드 (`apply_shockwave()`)는 바뀌지 않았고 `test_shockwave.gd`가 SHAKE 물리를 본다 — 받아들인다
- 표 밖 흔들림 (Codex 회신): `scripts/core/Board.gd` (2D)의 `apply_blast()` → `_update_blast_effect()`가 틀 위치를 흔든다. 게임은 `Main3D.tscn` → `Board3D`라 JELLY에서 쓰이지 않는다 (Claude 확인: `run/main_scene`, `Board3D`에 틀 위치를 바꾸는 코드 없음). 그대로 둔다
- 캡처: `-JellyEffectsOnly` 두 비율 10장 (`13`~`17`) 크기 검사 종료 0. Claude가 `13`·`15`·`16`을 봤다. 판·틀·HUD 자리는 그대로다. 정지 화면이라 흔들림 차이는 보이지 않는다. `15` 대폭발은 #164에서 입자를 뺀 뒤라 옅은 빛 구름만 보인다 (Codex: "다소 담백")
- **남은 것**: 전체 회귀·해시 재측정, 기본 전체 캡처, 명세 5번의 0.08초 전·후 캡처와 틀 모서리 좌표
  - 0.08초 전·후 캡처는 빼도 된다 (Claude). 테스트가 0.04~0.12초 동안 틀 위치와 카메라 오프셋 0을 직접 본다
- 판정: 코드는 통과. 전체 회귀·해시가 끝나면 병합할 수 있다

**#167 남은 확인 (Claude, 2026-12-11 — PR [#168](https://github.com/jeongmo-dot/gravity_orb/pull/168) `c9ea742`, 재실행 없음)**
- `cda1594` 뒤 커밋은 main 병합 (`302e659`)과 Codex 회신뿐이다. 코드·테스트는 검수한 그대로다
- 전체 회귀 (Codex 로그 `artifacts/inbox-167-regression.log`를 Claude가 확인): 일반 394/394·장기 4/4·성능 5/5, 래퍼 종료 0. `JELLY_VISUAL_STATE_HASH` `70dde5ab…` 그대로
- 기본 전체 캡처 (`artifacts/inbox-167-full-capture.log`): `SCREEN_CAPTURE_SUITE exit=0 ratios=2 files=446`
- 0.08초 전·후 캡처는 검수에서 뺀 대로 하지 않았다
- 판정: 통과. 사용자 "병합" 대기 (PR은 초안이라 병합 때 준비 상태로 바꾼다)

**#167 재검수 (Claude, 2026-12-12 — PR [#168](https://github.com/jeongmo-dot/gravity_orb/pull/168) `c9ea742`, 새 커밋 없음, 재실행 없음)**
- 흔들림 코드 전수 확인 (`scripts/` 전체 grep):
  - 카메라 `h_offset`·`v_offset`를 바꾸는 곳은 `_update_shake()` 하나. 값을 넣는 `_start_reaction_shake()`의 호출처 둘 (`_play_blast_feedback()`, 보관 모드 탄생 연출)이 모두 JELLY에서 막혔다
  - 판 틀 위치를 바꾸는 곳은 `_set_color_frame_offset()` 하나. `_color_frame_shakes`에 넣는 곳 둘 (지진 터치 소폭발, SHAKE 색 효과)이 모두 JELLY에서 막혔다
  - JELLY 잭팟은 `_create_jelly_max_feedback()`으로 가서 원래 카메라 흔들림이 없었다. 파랑 잭팟의 판 흔들림은 SHAKE 색 효과 쪽에서 막혔다
  - 남은 움직임은 중력 기울기 (`Board3D.play_visual_tilt()`, 회전)와 설정·랭킹 패널 슬라이드뿐이다. 명세에서 유지하기로 한 것이다
  - `_start_reaction_shake()`는 카메라 값만 정한다. 진동 (`Haptics.gd`)은 다른 경로라 영향이 없다
- 테스트가 빈 검사가 아님을 확인: 테스트 틀에서 카메라가 감독 노드의 형제라 `_camera`가 잡히고, `fx_enabled`가 켜져 있다. 막지 않았다면 0.04초 시점 카메라 오프셋이 0이 아니다
- 캡처 픽셀 비교: 두 비율에서 `13`(파랑 합체)·`15`(대폭발)·`16`(잭팟)·`17`(최대 레벨)의 판 틀 왼쪽 위 모서리를 움직임 없는 장면 `188`과 ±4px 범위로 맞춰 봤다. 모두 어긋남 0px이다. 캡처 시점의 한 장면이라 보조 증거로만 본다
- 판정: 그대로 통과. 사용자 "병합" 대기

**#167 마무리 (Claude, 2026-12-12)**
- 사용자 "병합" → PR [#168](https://github.com/jeongmo-dot/gravity_orb/pull/168) 초안 해제, 머리 `c9ea742` 일치 확인 뒤 squash 병합 `2e7b230`. 로컬 브랜치 삭제, 원격 브랜치는 남김
- 기획서 0.16.44 (원본·`docs/reference/` 사본): 변경 기록, 3.5절 「색별 반응 효과」 표를 지금 배정으로 (분홍 폭발·파랑 지진·초록 밀어내기·노랑 역중력. 0.9.2·0.12 배정과 보관 모드 보라·은백은 아래 줄로), 6장 색별 효과·대폭발 연출 줄에 "JELLY는 0.16.44부터 화면을 흔들지 않는다", 9.5절 반짝이 줄에서 "흔들림"을 빼고 「화면 흔들림 없음」 항목 추가. 0.16.41 변경 기록 줄의 "흔들림"은 그때의 기록이라 그대로 둔다

### 12-ONE.52 게임성 평가 — 전략성·흥미·재미 점수와 점수 올릴 방법 (#168)

- 사용자 2026-12-12: "현재 게임의 전략성과 흥미, 재미요소 모두 부족하다고 판단됨. 현재 게임 상태를 반복해서 테스트 하며 각각 점수를 판정. 점수를 상승 시킬 방법을 클로드, 코덱스 각각 제안해줘"
- 범위: 평가와 제안만 한다. 코드·설정은 바꾸지 않는다. 어느 제안을 쓸지는 사용자가 고른다

**#168 측정 (Claude, 2026-12-12 — main `511cd35`, 기본 설정 그대로)**
- 측정 래퍼의 옛 프로필 인자 (`--jelly-level-profile=D` 등)를 거치지 않고 `tests/spike/JoltMeasurement.tscn`을 바로 실행했다:
  `--game-mode=jelly --jolt-ticks=120 --jolt-max-turns=400 --jolt-no-determinism --skill-strategy=<r|g|l_merge> --jelly-tap-blast-bot=<none|save|all>`
  - 시드 1~10, 봇 6종 × 10판 = 60판, 동시 실행 4, 1,381초, 실패 0
  - 결과 파일의 실제 설정: 합체 차이 2, 대폭발 9·짝 상단 10, 터치 5·L3 두 조각, 공 상한 6, 4색
  - 앱 데이터는 임시 폴더로 돌렸다. 측정은 점수를 저장하지 않는다 (`save_path = ""`)
- 원시 결과: `artifacts/claude_eval_168/<봇>_s<시드>.json`, 집계: `artifacts/claude_eval_168/summary.json` (gitignore, 로컬)
- 봇:

| 봇 | 방향 고르기 | 터치 소폭발 |
|---|---|---|
| `r_none` | 무작위 | 쓰지 않음 |
| `r_save` | 무작위 | 입구가 막혔거나 FINAL MOVE일 때만 |
| `g_save` | 합칠 쌍이 가장 많아지는 쪽 (어림 판단) | 막혔을 때만 |
| `lm_none` | 세 방향을 한 턴씩 물리로 미리 돌려 보고 빈자리 + 점수가 가장 좋은 쪽 | 쓰지 않음 |
| `lm_save` | 위와 같음 | 막혔을 때만 |
| `lm_all` | 위와 같음 | 쓸 수 있으면 늘 씀 |

- 결과 (판 평균, 따로 적은 것 제외):

| 지표 | r_none | r_save | g_save | lm_none | lm_save | lm_all |
|---|---:|---:|---:|---:|---:|---:|
| 턴 (400턴 미완료) | 88.7 (0) | 100.3 (0) | 93.4 (0) | 145.6 (0) | 150.6 (0) | 400 (**10**) |
| 점수 중앙값 | 53,159 | 110,323 | 65,641 | 436,556 | 444,027 | 371,669 |
| 점수 최소 ~ 최대 | 45,081 ~ 821,780 | 47,202 ~ 822,584 | 45,376 ~ 98,652 | 79,701 ~ 1,673,903 | 87,503 ~ 1,708,524 | 324,911 ~ 393,240 |
| 총점 중 대폭발 몫 | 8.2% | 8.2% | 1.3% | 44.1% | 43.6% | 0% |
| 총점 중 가장 큰 1턴 / 5턴 몫 | 29.6% / 67.0% | 31.4% / 66.0% | 22.3% / 56.3% | 42.0% / 67.1% | 41.0% / 65.6% | 3.2% / 13.5% |
| 턴당 합체 | 3.18 | 3.20 | 3.17 | 3.93 | 3.92 | 3.94 |
| 반응 없는 턴 | 13.2% | 11.8% | 9.3% | 7.0% | 6.4% | 1.1% |
| 3연쇄 이상인 턴 | 55.4% | 56.0% | 57.1% | 65.6% | 66.3% | 81.1% |
| 대폭발 / 100턴 (0회 판) | 0.18 (8) | 0.18 (8) | 0.09 (9) | 1.88 (1) | 1.82 (1) | 0 (10) |
| 첫 대폭발 턴 중앙값 | 67 | 67 | 65 | 66 | 66 | — |
| 터치 소폭발 / 100턴 | 0 | 3.47 | 2.91 | 0 | 1.73 | **90.22** |
| 잭팟 | 0 | 0 | 0 | 0 | 0 | 0 |
| L10에 닿은 판 | 3 | 3 | 3 | 10 | 10 | 0 |
| FINAL MOVE / 판 (살아난 비율) | 1.0 (0%) | 3.7 (49%) | 2.8 (52%) | 1.4 (17%) | 2.7 (53%) | 0 |
| 시한 젤리 성공률 / 돌 생성 | 85% / 0.3 | 82% / 0.4 | 78% / 0.6 | 87% / 1.0 | 85% / 1.3 | 94% / 1.6 |
| 턴당 점수 1~50턴 / 51~150턴 | 225 / 3,483 | 225 / 3,394 | 207 / 1,323 | 218 / 6,064 | 218 / 5,995 | 171 / 1,000 |
| 1.5초 상한에 걸린 턴 | 89.8% | 86.2% | 92.8% | 92.1% | 91.3% | 96.9% |

- 한 턴 미리 보기 봇 (`lm_none`·`lm_save`, 2,935턴)의 선택 지표:
  - 세 방향의 점수가 서로 다른 턴 96.5~96.7%, 가장 좋은 쪽과 나쁜 쪽의 점수 차 중앙값 375~376
  - 막히는 방향 수가 방향마다 다른 정도: 턴당 0.35
  - 어느 방향이냐에 따라 게임이 끝나느냐가 갈린 턴: 1.7~2.0%
- 관측 요약:
  1. 실력 차이는 **물리를 정확히 미리 계산할 때만** 난다. 한 턴 미리 보기 봇은 무작위보다 턴 1.64배·점수 중앙값 8배다. 합칠 쌍을 세는 어림 봇은 무작위와 비슷하다 (턴 93 대 89, 점수 중앙값 6.6만 대 5.3만)
  2. 방향 선택은 거의 매 턴 점수를 바꾸지만 사람이 그 차이를 미리 읽을 단서가 적다. 생사가 갈리는 턴은 2% 정도다
  3. 콤보는 저절로 난다. 무작위로 둬도 턴의 55%가 3연쇄 이상이고 최대 콤보 중앙값은 10.5다
  4. 점수는 몇 턴에 몰린다. 가장 큰 5턴이 총점의 약 66%다. 같은 봇끼리도 점수가 20배까지 벌어진다
  5. 대폭발은 미리 보기 봇만 판당 평균 3.2회 본다 (0~11회). 무작위·어림 봇은 10판 중 8~9판에서 한 번도 못 본다. 잭팟은 60판 동안 0회다
  6. 터치를 쓸 수 있을 때마다 쓰면 판이 끝나지 않는다 (`lm_all` 400턴 10/10, 턴의 90%가 터치, 대폭발 0, 턴당 점수는 `lm_save`의 27%). 막혔을 때만 쓰면 효과가 작다 (`lm_save`와 `lm_none`의 차이는 턴 +3%)
  7. 첫 50턴은 턴당 점수가 51~150턴의 3.6~6.5%다. 51턴 뒤에는 새 요소가 나오지 않는다 (4색 고정, 공 상한 6에 닿음)
- 한계: 봇은 재미·손맛·읽기 쉬움을 재지 못한다. 미리 보기 봇은 다음 한 턴의 물리를 정확히 아는 봇이라 사람보다 훨씬 멀리 본다

**#168 Codex 요청**
- 지금 main의 JELLY를 Claude와 따로 평가하고, 세 점수와 점수를 올릴 방법을 제안한다. 요구는 인박스 #168
- **아래 「#168 Claude 판정·제안」은 Codex가 회신을 올린 뒤에 읽는다** (독립 제안이 목적). 위 「#168 측정」은 읽고 써도 된다

**#168 Claude 판정·제안 (Codex는 회신 뒤에 읽는다)**
- 채점 (10점 만점, 세부 배점 합):

| 항목 | 점수 | 세부 |
|---|---:|---|
| 전략성 | **4** | 실력 차이 2/4 (정확한 물리 예측으로만 남), 선택의 무게와 읽힘 1/3 (결과는 갈리지만 읽을 단서가 적음), 계획 수단 1/3 (터치는 막혔을 때만 쓰면 효과가 작고 늘 쓰면 판이 끝나지 않음, 잭팟 0) |
| 흥미 | **5** | 사건 밀도 2/3 (반응 없는 턴 6~13%로 적지만 대부분 저절로 남), 진행에 따른 변화 1/3 (51턴 뒤 새 요소 없음, 첫 50턴이 느림), 긴장 1/2 (생사가 갈리는 턴 2%), 판 길이와 끝맺음 1/2 (보통 90~150턴, 터치만 쓰면 끝나지 않음) |
| 재미 | **5** | 큰 보상 2/4 (콤보는 잦지만 대폭발은 보통 판에서 거의 못 보고 잭팟 0), 선택과 보상의 연결 1/3 (가장 큰 5턴이 총점의 66%), 손맛 2/3 (젤리 몸·늘어남·음 높이는 좋음. 반짝이·화면 흔들림을 뺀 뒤 큰 순간을 받쳐 줄 연출이 적음) |

- 제안 (효과가 큰 것부터. 크기 S·M·L은 구현 규모):

| # | 무엇을 바꾸나 | 오를 점수 (예상) | 크기 | 위험 | 확인할 봇 지표 |
|---|---|---|---|---|---|
| C1 | **들어올 자리 보여 주기** — NEXT 젤리가 들어올 벽 위 자리를 스와이프 전에 미리 정해 두고, 손가락을 끄는 동안 그 방향의 입구 자리를 판 테두리에 작은 색 점으로 보여 준다 (지금은 스와이프 순간 벽을 따라 무작위) | 전략 +2 | M | 테두리가 복잡해짐 → 끄는 방향 하나만 보여 준다. 점은 고리 모양이 아니다 | 입구 자리를 쓰는 어림 봇이 무작위보다 턴 1.3배·점수 중앙값 2배 이상 |
| C2 | **터치 충전** — 터치 소폭발은 충전 1을 쓴다. L5 이상을 만들 때 1씩 차고 최대 3 | 전략 +1, 흥미 +0.5 | S~M | "일반 폭발을 자주"와 부딪힐 수 있음 → 충전 속도로 맞춘다 | `lm_all`도 400턴 안에 10/10 끝남, 터치 100턴당 5~15회, `lm_save`와 `lm_none`의 차이가 커짐 |
| C3 | **주문 (중간 목표)** — 20턴마다 주문 하나 (예: "파랑 L7 만들기", "한 턴에 4연쇄", "시한 젤리 2개 살리기"). 10턴 안에 이루면 터치 충전 +1 또는 점수 보너스 | 흥미 +2, 전략 +1 | M~L | 화면 글이 늘어남 | 주문 성공률: 미리 보기 봇 50~70%, 무작위 20~40% |
| C4 | **큰 보상이 손에 닿게** — 잭팟을 "같은 색 L10 두 개"에서 "L10을 만들면"으로 바꾼다. 원하면 대폭발 문턱도 한 단계 낮춘다 (L9끼리. 0.16.37 결정을 되돌리는 것이라 따로 고른다) | 재미 +1.5 | S | 판이 너무 쉽게 비워질 수 있음 | 미리 보기 봇 잭팟 판당 0.5회 이상, 무작위 봇의 대폭발 0회 판이 절반 이하, 판 길이 변화 ±20% 안 |
| C5 | **점수 곡선 다듬기** — 콤보 배수를 2^(n−1) (최대 ×128)에서 n배 (최대 ×8)로 줄이고, 고른 행동 (터치·주문·대폭발)의 점수 몫을 키운다 | 재미 +1, 전략 +0.5 | S | 지금 기록과 비교가 끊김 → 랭킹을 나누거나 초기화 | 가장 큰 5턴 몫 40% 아래, 같은 봇 점수 편차 (변동 계수) 0.5 아래 |
| C6 | (작은 것) **대폭발 손맛을 젤리로** — 터진 자리에서 가까운 젤리부터 차례로 출렁인다 (젤리만 움직임, 화면은 그대로) | 재미 +0.5 | S | 없음 | 캡처·직접 플레이 |

- 모두 적용했을 때 예상: 전략 4 → 7, 흥미 5 → 7, 재미 5 → 7. 예상치이며, 하나씩 넣고 같은 60판 측정으로 확인한다
- 권하는 순서: C2 (작고, 판이 끝나지 않는 구멍을 막음) → C1 → C5 → C4 → C3. C6은 아무 때나 함께 넣을 수 있다

**#168 Codex 회신 검수 (Claude, 2026-12-12 — PR [#169](https://github.com/jeongmo-dot/gravity_orb/pull/169) `f45c5fe`)**
- 바뀐 파일: `docs/jeongmo_codex_to_claude.md`만 (+20줄). 게임 코드·설정·테스트·빌드 변경 없음. 추가 측정 0판 (Claude 60판 결과 사용)
- Done-when: 세 점수·채점 기준·근거 수치 — 맞음 / 제안 5개, 여섯 칸 (구현 크기는 상승폭 칸에 함께) — 맞음 / 추가 측정 없음 — 해당 없음 / 회신 맨 앞에 세 점수와 1순위 제안 — 맞음
- 인용 수치 대조: `summary.json`과 위 측정표와 모두 같다 (턴 88.7·145.6·93.4, 점수 중앙값 53,159·436,556, 턴당 점수 225·3,483, 3연쇄 55.4%, 터치 90.22회/100턴, 대폭발 0회 판 8/10·1/10, 대폭발 몫 약 44%, 방향별 점수가 다른 턴 96.5~96.7%)
- 작은 차이: 1.5초 상한 86~97%를 "조사할 신호"로 적었다. 이 값은 강제 정착 기준선 (턴의 약 94~98%가 1.5초에서 끝남)과 같은 범위라 경고 기준이 아니다
- 독립성 한계: Codex가 읽어도 되게 한 「#168 측정」의 관측 요약 1~7에 Claude의 해석이 이미 들어 있었다 (읽을 단서가 적다, 터치만 쓰면 끝나지 않는다, 대폭발이 드물다, 첫 50턴이 느리다). Codex 제안 1~4가 Claude의 C2·C1·C3·C4와 방향이 같은 것은 이 요약의 영향일 수 있다. 다음 독립 평가에서는 측정 절에 숫자만 둔다
- 점수 비교 (10점 만점):

| 항목 | Claude | Codex |
|---|---:|---:|
| 전략성 | 4 | 4.5 |
| 흥미 | 5 | 4 |
| 재미 | 5 | 4 |

- 제안 대응:

| 방향 | Claude | Codex | 차이 |
|---|---|---|---|
| 터치에 대가 | C2 — L5 이상을 만들면 충전 +1, 최대 3, 터치에 1 사용 | 1 — 연속 사용에 충전 소모, 합체로 회복. 지금 규칙을 비교군으로 | 충전이 차는 조건 |
| 방향을 고를 단서 | C1 — 들어올 자리를 스와이프 전에 정해 테두리에 점으로 표시 (규칙 변경) | 2 — 합체 후보·입구 막힘 위험을 간단히 표시 (물리 결과 예측은 안 함) | 규칙을 바꾸나, 표시만 하나 |
| 중간 목표 | C3 — 20턴마다 주문, 10턴 안에 이루면 보상 | 3 — 초반부터 단계적으로 작은 목표, 소규모 보상 | 거의 같음 |
| 큰 보상 | C4 — 잭팟을 "L10을 만들면"으로 (대폭발 문턱은 따로 선택) | 4 — L9·L10 대폭발 후보를 조작할 때 알려 주고, 보상 분산을 비교 | 규칙 완화 대 표시 |
| 점수 곡선 | C5 — 콤보 배수 최대 ×128 → ×8 | — | Claude만 |
| 결과 요약 | — | 5 — 턴 끝에 내 선택으로 생긴 핵심 결과 하나와 현재 위험을 짧게 | Codex만 |
| 대폭발 손맛 | C6 — 가까운 젤리부터 출렁임 (화면 그대로) | — | Claude만 |

- Codex 지적 중 받아들이는 것: 예상 상승폭은 서로 더할 수 없다 (Claude의 "모두 적용 시 7·7·7"은 합산이라 근거가 약하다). 제안은 하나씩 A/B로 넣고 같은 60판으로 잰다. 8점 이상은 사람 플레이로만 판정한다
- Claude 권고 (사용자 선택 전): 1순위는 **터치에 대가 주기**. 두 쪽이 모두 첫째로 꼽았고, 크기가 작고, 2026-11-23 원칙 "게임은 끝나야 한다"를 지금 규칙이 어기고 있다 (`lm_all` 400턴 10/10). 충전 규칙과 수치는 사용자가 방향을 고른 뒤 Claude가 정한다
- 상태: 검수 통과. PR #169 병합은 사용자 "병합" 뒤
- 사용자 2026-12-12 "더 근본적인 해결책이 필요할 것 같아" → Claude 근본 원인·방향 제안 → "a로 가자". 위 C1~C6과 Codex 1~5는 보류하고 A안 시험판으로 간다 (§12-ONE.53)

### 12-ONE.53 내가 놓는 젤리 — 시험판 (#169, A안)

- 사용자 2026-12-12: "더 근본적인 해결책이 필요할 것 같아" → Claude가 근본 원인 두 가지와 방향 A·B·C를 제안 → "a로 가자"
- 근본 원인 (§12-ONE.52 측정 기준):
  1. **한 턴에 플레이어가 정하는 것은 세 방향 중 하나뿐이다.** 결과의 대부분은 무작위 (젤리 최대 6개의 자리·색)와 물리 (판 전체 쏠림, 닿기만 하면 되는 합체, 합체마다 주변을 미는 충격파, 1.5초에서 끊긴 뒤 이어지는 움직임)가 정한다. 근거: 무작위 봇도 턴의 55%가 3연쇄 이상, 어림 봇 ≈ 무작위, 1.5초 상한에 걸린 턴 86~97%, 점수 배수 (연쇄 최대 ×128 × 위험 배수)가 혼돈에 붙음 → 전략성·재미
  2. **목표가 버티며 점수 쌓기 하나뿐이다.** 51턴 뒤 새 요소 없음, 대폭발·잭팟이 보통 판에서 거의 안 보임 → 흥미
  - 수치 조정으로는 풀리지 않았다: JELLY 7주 동안 대폭발 문턱 4번, 터치 문턱 3번, 한 턴 공 수 5번, 합체 범위 3번을 바꿨다
- A안은 원인 1을 푼다: 플레이어가 놓는 젤리 1개가 턴의 주인공이 되고, 무작위와 저절로 생기는 움직임을 줄인다. 원인 2 (B안 — 스테이지 목표)는 A안을 확인한 뒤에 정한다
- 범위: **시험판.** 스위치 하나 (`jelly_aim_enabled`)로 켜고 끈다. 끄면 지금 게임과 같다. 시험 브랜치에서는 켜 둔다. main 병합과 기본값은 사용자가 해 본 뒤 정한다
- A안으로 되돌리게 되는 결정 (시험판에서만): 한 턴 공 상한 6 (2026-11-24 사용자 P6), #166 NEXT·THEN 6개 칸의 쓰임 (칸은 그대로 두고 1~7개를 그린다)

**규칙 (스위치 켜짐, JELLY만)**

| # | 항목 | 지금 | 시험판 |
|---|---|---|---|
| 1 | 들어오는 자리 | 입구 벽을 따라 무작위 | 스와이프를 시작한 점을 입구 벽에 비춘 자리 (아래 「조준」) |
| 2 | 한 턴에 들어오는 젤리 | 공 수 예산 (10턴마다 +1, 51턴부터 6) | 플레이어 젤리 1개. 비 오는 턴에만 무작위 L1이 함께 (아래 「젤리 비」) |
| 3 | 플레이어 젤리 레벨 | L1 90%·L2 10% | L1 45%·L2 30%·L3 17%·L4 8% |
| 4 | 합체 충격파 | 합체 (MERGE)마다 주변을 민다 (색별 폭발·지진·밀어내기·역중력) | 합체는 밀지 않는다. 합체 색 효과 그림도 없다. 잭팟 (MAX_CLEAR)·대폭발·터치 소폭발은 그대로 |
| 5 | 턴 상한 | 1.5초 | 2.5초. 다 멈추면 그 전에 끝나는 것, 합체 연장 규칙은 그대로 |
| 6 | 같은 방향 스와이프 | 무시 (0.16.8) | 그대로 무시. 허용하면 중력을 바꾸지 않고 떨어뜨리기만 하는 게임이 된다 |
| 7 | 터치 소폭발 턴 | NEXT가 지금 입구로 (무작위 자리) | 터치한 점을 지금 입구 벽에 비춘 자리로 들어온다. 새 젤리가 없는 터치 (휴식 효과)는 그대로 |
| 8 | 시한 젤리 | 시한 턴에 묶음 맨 앞 젤리가 시한 L5 | 같다. 그 턴의 플레이어 젤리가 시한 L5가 되고 플레이어가 놓는다 |
| 9 | FINAL MOVE·게임오버·점수·대폭발·터치 조건·4색·시작 판 | — | 그대로 |

**조준**
- 누른 점을 `Board3D.screen_position_to_plane()`으로 판 평면에 옮기고, 새 중력의 입구 벽 (중력 반대쪽 벽)을 따르는 축 성분만 쓴다. 아래로 쓸면 위 벽의 x, 왼쪽으로 쓸면 오른쪽 벽의 y. 젤리가 벽 안에 들어가도록 `spawn_line()`의 범위로 자른다
- 그 자리가 다른 젤리와 겹치면 지금처럼 벽을 따라 가장 가까운 빈자리 (`find_free_spawn_slot()`의 preferred_position). 빈자리가 없으면 지금처럼 입구에서 기다린다
- 키보드 입력 (디버그)은 벽 가운데
- **조준 미리 보기**: 입력 대기 (`WAITING_INPUT`) 중에 끄는 동안, 지금까지의 움직임이 방향으로 판정되면 (`SwipeDetector.classify()`와 같은 기준) 그 방향 입구 벽의 조준 자리에 NEXT 플레이어 젤리를 판 위와 같은 크기, 불투명도 50%로 그린다
  - 방향이 바뀌면 따라 바뀌고, 판정이 풀리면 숨긴다. 놓으면 사라지고 진짜 젤리가 그 자리에서 들어온다
  - 지금 중력과 같은 방향 (무시되는 입력)과 잠긴 동안 시작한 끌기에는 그리지 않는다
  - 그림자·외곽선·고리·안내선은 그리지 않는다

**젤리 비**
- 비 오는 턴: 5턴부터 5턴마다 (5, 10, 15 …). 그 턴에 플레이어 젤리와 함께 무작위 L1이 들어온다
- 개수: min(2 + floor((턴 − 1) ÷ 25), 6) — 1~25턴 2개, 26~50턴 3개, 51~75턴 4개, 76~100턴 5개, 101턴부터 6개
- 자리: 지금 규칙 그대로 입구 벽을 따라 무작위. 플레이어 젤리 자리를 먼저 잡는다. 색: 4색 균등
- NEXT·THEN: 플레이어 젤리를 맨 앞에, 비 젤리를 뒤에 그린다 (칸·크기·가운데 모으기는 지금 그대로)

**새 설정 필드** (Codex 추가. `GameConfig.gd` 기본값은 아래 값이되 `jelly_aim_enabled`만 false — 지금 동작. 시험 브랜치 `default_config.tres`에는 `jelly_aim_enabled = true`)

| 필드 | 값 |
|---|---|
| `jelly_aim_enabled` | false (시험 브랜치 true) |
| `jelly_aim_level_weights` | (0.45, 0.30, 0.17, 0.08) — L1~L4 |
| `jelly_aim_rain_first_turn` | 5 |
| `jelly_aim_rain_interval_turns` | 5 |
| `jelly_aim_rain_count_start` | 2 |
| `jelly_aim_rain_count_step_turns` | 25 |
| `jelly_aim_rain_count_max` | 6 |
| `jelly_aim_merge_shock` | false (true면 지금처럼 합체가 민다 — 비교용) |
| `jelly_aim_max_settle_time` | 2.5 |

**봇·측정** (규칙으로 밸런스를 바꾸는 변경이라 허용. 평일에 한다 — 주말에 시작하면 구현·테스트·캡처까지 하고 측정은 "주말 — 평일에". 동시 실행 4 이하)
- 측정 도구 인자: `--jelly-aim=on`, `--jelly-aim-rain-interval=N`
- 새 봇 전략 (`--skill-strategy=`):
  - `ar`: 방향 무작위 (지금 중력 제외) + 자리 무작위 (벽 범위에서 균등)
  - `ag` (어림 — 물리 계산 없음): 방향 3개 × 벽을 따라 9자리 (양 끝 포함 같은 간격). 판을 지금 그대로 두고, 새 젤리가 입구에서 새 중력 방향으로 곧게 갈 때 처음 닿는 젤리를 찾는다 (선분과 중심 거리가 두 반지름 합 이내인 것 중 가장 앞). 그 젤리가 같은 색이고 합칠 수 있으면 (레벨 차 ≤ 합체 범위) 10 + 결과 레벨, 아무것도 닿지 않으면 1, 그 밖은 0. 막힌 방향은 지금 `s`처럼 피하고, 같은 점수는 무작위
  - `al`: 방향 3개 × 5자리 (벽 범위의 0.1·0.3·0.5·0.7·0.9)를 지금 `l_merge`처럼 한 턴 물리로 미리 돌려 고른다
  - 터치: `save`·`all` 그대로. 터치 턴의 들어오는 자리는 터치한 젤리 위치를 입구 벽에 비춘 자리
- 판 구성 (시드 1~10, 400턴 상한, `al`만 시드 1~5):

| 압박 | `ar` save | `ag` save | `ag` all | `al` save |
|---|---:|---:|---:|---:|
| 비 5턴마다 (기본) | 10 | 10 | 10 | 5 |
| 비 3턴마다 | 10 | 10 | 10 | — |

- 비교군은 지금 게임의 #168 60판 (`r_save`·`g_save`·`lm_save`·`lm_all`). 다시 돌리지 않는다
- 보고 (판 구성마다): §12-ONE.52 측정표와 같은 지표 + 턴 평균 시간 (초), 2.5초 상한에 걸린 턴 비율, 판 위 젤리 수 평균
- 성공 기준 (A안 가설):
  1. `ag`가 `ar`보다 턴 1.3배 이상, 점수 중앙값 2배 이상 (지금: `g_save` 대 `r_save` 턴 0.93배, 점수 중앙값 0.60배)
  2. `ar`의 3연쇄 이상 턴 30% 이하 (지금 무작위 55~56%)
  3. 모든 판이 400턴 안에 끝난다 (`ag` all 포함)
  4. `ag` save 판 길이 중앙값 80~250턴
  - 1~3이 맞고 4만 벗어나면 비 간격·개수로 맞춘다 (값은 Claude가 정한다). 1이나 2가 맞지 않으면 A안 가설이 틀린 것이라 사용자에게 보고하고 다음을 정한다
- 판정의 중심은 사용자 플레이다. 봇 숫자는 가설 확인용이다

**테스트**
- 새 테스트 (스위치 켬): 조준 자리 (4방향, 벽 끝 자르기), 빈자리면 조준 자리에 생성·겹치면 가장 가까운 빈자리, 비 턴과 개수 (4·5·10·25·26·101턴), 플레이어 젤리 레벨 분포 (시드 고정), 합체가 이웃을 밀지 않음·잭팟은 밂, 터치 턴의 들어오는 자리, 같은 방향 무시, 조준 미리 보기가 방향 판정에 따라 보였다 숨음
- 스위치 끔: 기존 핵심 테스트 통과, JELLY 시각 상태 해시 `70dde5ab…` 그대로. 평일이면 전체 회귀도 한다
- 캡처 (실제 창, 두 비율): 아래로 끄는 중 조준 미리 보기, 왼쪽으로 끄는 중 조준 미리 보기, 비 오는 턴의 NEXT 칸
- 전체 캡처·빌드는 하지 않는다 (시험판)

### 12-ONE.3 다음 (JELLY 개선)
- CLASSIC 전용 분기 정리 (행성 그림·연출·규칙 — JELLY가 안 쓰는 것)
- 결정 대기에서 이어지는 것: 효과음 (합성·녹음), 시작 화면 그림 (지금 행성 — JELLY에 맞게?)
- 사용자 플레이 소감에 따라

## 13. 알려진 함정 (Godot 4)

| 함정 | 대응 |
|---|---|
| `Orb.tscn`의 `CircleShape2D`가 인스턴스 간 공유되어 반지름을 바꾸면 모든 구체가 같이 변함 | `setup()`에서 `CircleShape2D.new()` |
| `FontVariation.variation_opentype`에 문자열 키 `"wght"`를 넣으면 (4.8-dev3, `.tres`·코드 모두) 굵기가 적용되지 않고 기본 인스턴스로 그려진다 (#66) | 키를 `TextServerManager.get_primary_interface().name_to_tag("wght")` 정수(2003265652)로. 적용 여부는 글리프 윤곽 비교로 검사 |
| `window/stretch/aspect="expand"`에서 `Camera3D` 기본 `keep_aspect`(세로 기준)는 세로로 긴 화면에서 3D 장면을 키워 좌우를 자른다 (#66) | 9:16보다 긴 화면은 `KEEP_WIDTH` + 9:16 환산 가로 화각 (`Main.configure_camera_for_viewport`). 배치 검사는 실제 카메라 투영으로 |
| `Label`에 칸보다 넓은 문구를 넣으면 최소 크기가 칸을 넘어 칸이 `grow_horizontal` 쪽 (기본 오른쪽)으로만 늘어난다. 가운데 정렬이어도 화면 밖으로 잘리고 `pivot_offset`도 어긋난다. 문구를 줄여도 칸은 저절로 줄지 않는다 (#141) | 문구를 넣은 뒤 폭을 재서 넘치면 글자 크기를 줄이고 칸 크기를 다시 맞춘다 (`Hud._fit_callout_font_to_rect()`, #142) |
| RigidBody2D·CollisionShape2D 스케일 변경은 물리가 무시하거나 깨짐 | 크기 연출은 `Visual` 노드만 |
| `body_entered` 안에서 `add_child`/`queue_free` → "Can't change this state while flushing queries" | 기록 후 `flush()`에서 처리 (7장) |
| 잠든 바디가 새 힘에 반응하지 않음 | `can_sleep = false` |
| 빠른 구체가 벽을 뚫음 | 두꺼운 벽 + `CCD_MODE_CAST_SHAPE` |
| `emulate_touch_from_mouse`로 마우스·터치 이벤트 이중 입력 | 제스처 source 고정 (5.5) |
| `contact_monitor` 꺼짐 또는 `max_contacts_reported = 0`이면 `body_entered` 미발생 | 둘 다 설정 |
| `PhysicsDirectSpaceState2D` 쿼리를 물리 프레임 밖에서 호출하면 실패 | 공간 쿼리는 `_physics_process` 흐름에서만 |
| `preload`한 리소스는 캐시 공유 → 런타임 수정이 원본 참조 전체에 퍼짐 | `Config`에서 `duplicate(true)` 한 번, 모두 `Config.data` 참조 |
| 고속 구체가 다른 구체에 밀려 벽 안으로 수십 px 파고듦 (60Hz 최대 53px, 시드 1047에서 중심 이탈) | 240 tick/s + `contact_max_allowed_penetration = 0.1` (방향당 2초·22시드 기준 최대 8.6px). solver 반복 증가·120Hz·`default_contact_bias` 상향은 효과 없음. M10에서 모바일 비용 재평가 |
| `Engine.time_scale` 복구 누락 | 히트스톱 종료 타이머 + `_exit_tree`에서 1.0 복구 |
| 전역 난수 사용 시 시드 재현 불가 | 5.9의 RNG만. 리뷰 시 `grep -rn "randf\|randi\|shuffle\|pick_random" scripts` |
