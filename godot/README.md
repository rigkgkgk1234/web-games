# 재의 이름 — Godot 판 (서장)

웹판(저장소 맨 위의 `index.html` · `js/` …)의 서장을 Godot 4.5 로 옮긴 것입니다. 이 폴더 안에서만 돌아가며, 웹판 파일은 건드리지 않습니다.

## 열고 실행하기

1. [godotengine.org](https://godotengine.org/download)에서 **Godot 4.5** (.NET 이 붙지 않은 것)를 받습니다. 설치 없이 바로 실행됩니다.
2. 처음 뜨는 창에서 **가져오기(Import)** → 이 폴더의 `project.godot` 을 고릅니다.
3. **F5** 를 누르면 게임이 시작됩니다.

실행 파일로 만들려면 위쪽 메뉴 **프로젝트 → 내보내기(Export)** 를 엽니다. Windows · Linux · Android 설정이 들어 있습니다. 처음 한 번은 Godot 이 안내하는 대로 내보내기 틀(export templates)을 받아야 하고, Android 는 Java 와 Android SDK 도 있어야 합니다. 안드로이드 앱은 웹판 앱과 따로 깔립니다.

| 조작 | 키보드 | 마우스 · 터치 | 게임패드 |
| --- | --- | --- | --- |
| 걷기 | ← → · A D | 갈 곳을 누름 | 방향키 · 왼쪽 스틱 |
| 대사 넘기기 · 조사 · 결정 | Space · Enter · E · Z | 누름 | A |
| 고르기 | ↑ ↓ · 숫자 1 ~ 9 | 누름 | 방향키 |
| 메뉴 · 뒤로 | Esc · X | ≡ | B · Start |
| 읽은 대사 빨리 넘기기 | Ctrl 누르고 있기 | 빨리 | |
| 전체 화면 | F11 | 설정 | |

## 어디서 무엇을 고치나

| 고치고 싶은 것 | 파일 |
| --- | --- |
| 대사 · 선택지 | `story/ch0.txt` (문법은 `scripts/core/story_parser.gd` 맨 위) |
| 마을 · 선착장의 소품, 사람, 조사할 곳, 등불, 어두운 정도 | `scenes/stages/*.tscn` — 위쪽 **2D** 단추를 누르고 끌어 옮김 |
| 대화창 · 단추 · 글자의 자리와 크기 | `scenes/main.tscn` 의 `UI` 아래 |
| 단추와 창의 색 · 테두리 | `scenes/theme.tres` |
| 체력 · 공격력 · 기술 · 적 · 경험치 | `data/game.json` |
| 그림 · 소리 | `assets/` 의 파일을 같은 이름 · 같은 크기로 바꿔 넣음 |

**조사할 곳 더하기**: 무대를 열고 `Hotspots` 아래의 것을 하나 복제(Ctrl+D)해서 옮긴 뒤, 오른쪽 속성에서 이름표(`label`)와 실행할 대본 라벨(`run`)을 적고, `story/ch0.txt` 에 `== 라벨` 을 씁니다. 노드 이름은 `seen_이름` 으로 대본 조건에 쓰이니, 이미 있는 것의 이름은 바꾸지 마세요. `must` 를 켜면 머리 위에 ! 가 뜹니다.

## 구조

- `scripts/game.gd` 전체 진행 · 저장 · 타이틀, `explore.gd` 탐색, `battle_view.gd` 전투 연출, `level_up.gd` 경험치
- `scripts/core/` 화면과 상관없는 것: 대본 해석(`story_parser`) · 실행(`story_vm`) · 조건식(`cond`) · 전투 규칙(`battle_core`) · 상태와 저장(`state`) · 소리(`audio`)
- `scripts/world/` 무대 · 인물 · 등불 · 효과, `scripts/ui/` 화면 위 글자와 단추
- 도트 화면은 480×270 으로 그려 두 배로 키우고, 글자는 960×540 에 그립니다. 가로 화면 전용입니다.

## 웹판과 다른 점

- 서장까지만 있습니다. 끝나면 걸어온 길을 보여 주고 타이틀로 돌아갑니다.
- 저장은 자동 저장 한 칸입니다 (대사 한 줄 단위로 이어짐). 웹판의 저장과는 이어지지 않습니다.
- 세로 화면, 엔딩 목록, 기술 나무 보기는 옮기지 않았습니다.

## 웹판에서 다시 가져오기 (`tools/`)

- `node godot/tools/export_assets.mjs` — 웹판이 코드로 그리는 그림과 소리를 파일로 뽑습니다 (Playwright · ffmpeg 필요). `assets/` · `data/` · `story/ch0.txt` 를 **덮어씁니다.**
- `godot --headless --path godot --script res://tools/build_stages.gd` — 무대 장면을 만듭니다. 이미 있는 장면은 그대로 둡니다 (끝에 `-- --force` 를 붙이면 새로 만듦).
