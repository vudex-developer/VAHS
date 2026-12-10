# VUDEX AI Orchestrator v0.1 (MVP)

Founder 1인이 GPT · Codex · Claude · VUGEN으로 VU:DECK의 개발·운영·콘텐츠·마케팅을 돌리기 위한 최소 오케스트레이터입니다.
Notion `Daily Launch Kanban`(data source `432e0bb4-e7f4-81fc-9f85-000ba93bc31f`)을 읽어 오늘의 미션을 만들고, 업무별로 에이전트를 실행하고, 결과를 저장한 뒤 Founder 승인 후에만 Notion 카드를 완료로 바꿉니다.

## 실행 방법

```bash
cd vudex
python3 -m venv .venv && source .venv/bin/activate
pip install -r requirements.txt
cp .env.example .env        # 값은 로컬 .env에만 입력 (커밋 금지, .gitignore 처리됨)
python3 -m app.main         # http://127.0.0.1:8787
python3 -m pytest           # 테스트
```

가짜 데이터·가짜 에이전트로 화면 흐름만 보려면 `python3 scripts/demo_fake.py` (http://127.0.0.1:8788, `/tmp/vudex-demo` 사용, 실제 AI 아님).

## 연결 (모두 로컬에서)

| 대상 | 필요한 것 | 확인 방법 |
| --- | --- | --- |
| Notion | `.env`의 `NOTION_TOKEN` (Internal integration 토큰). Notion에서 Project Hub/Daily Launch Kanban 페이지에 해당 integration을 **연결(Connections 추가)** 해야 합니다. | "Notion 동기화" 성공, 업무 건수 표시 |
| GPT | `.env`의 `OPENAI_API_KEY` (선택: `OPENAI_MODEL`) | 시작 시 `GET /v1/models/{model}` 확인 → CONNECTED |
| Codex | `npm i -g @openai/codex` 후 `codex login` (또는 `OPENAI_API_KEY`) | `codex --version` 성공 → CONNECTED |
| Claude | `npm i -g @anthropic-ai/claude-code` 후 `claude` 로그인 (또는 `ANTHROPIC_API_KEY`) | `claude --version` 성공 → CONNECTED |
| VUGEN | `.env`의 `VUGEN_API_BASE`, `VUGEN_API_KEY` | `GET {base}/v1/health` 200 → CONNECTED |

- 선택: `LAUNCH_DATE=2026-12-24` 처럼 넣으면 Launch D-Day가 표시됩니다.
- 연결되지 않은 에이전트는 **NOT CONNECTED**로 표시되고 실행하지 않습니다(실패 사유가 기록된 실행으로만 남음).
- **VUGEN API 계약은 가정입니다.** `app/adapters/vugen.py` 상단의 `/v1/health`, `/v1/estimate`, `/v1/generate` 경로·필드를 실제 VUGEN API에 맞춰 수정해야 합니다.

## 동작 규칙

- Daily Mission: 오늘 마감 + 미완료 이월 업무를 P0 → P2, 마감 순으로 정렬. 업무별 실행 프롬프트, 바로 실행 / Founder 승인 필요 / 미연결 구분.
- 라우팅: GPT=사업·운영·마케팅·세일즈·문서, Codex=개발·코드·테스트·웹, Claude=리뷰·분석·디자인 QA, VUGEN=이미지·영상. `담당 역할`에 에이전트 이름이 있으면 우선.
- 실행: 개별/오늘 전체, 세마포어로 병렬(`MAX_PARALLEL`), 타임아웃(`TASK_TIMEOUT_SECONDS`), 재시도+백오프(`MAX_RETRIES`), 같은 업무 중복 실행 차단, 중지, 실패 사유 기록.
- 코드 실행(Codex/Claude): `ALLOWED_WORK_ROOT`(기본 `vudex/workspace`) 샌드박스 git 저장소에서 실행마다 별도 worktree + `vudex/<run_id>` 브랜치. 커밋만 하고 **병합하지 않습니다.** 코드 에이전트는 잠금으로 한 번에 하나만 실행합니다(동시 파일 편집 방지). CLI에는 자기 키만 전달하고 Notion 등 다른 키는 전달하지 않습니다.
- 승인: 배포·병합·이메일·광고·유료 생성은 실행 전 Founder 승인. VUGEN은 항상 비용 견적 후 승인.
- AI 성공 ≠ 업무 완료: 성공 시 `results/<run_id>/result.md`와 파일을 저장하고, Notion 카드를 "검토" 계열 상태로 바꾸고 증빙·점검일·본문 메모를 남깁니다. Founder가 승인하고 증빙 파일이 실제로 있을 때만 "완료"로 바꿉니다.
- 보안: 키는 `.env`에만, 로그·결과·오류에서 비밀값 마스킹, 비-GET 요청은 `X-VUDEX: 1` 헤더 필요, CSP/보안 헤더, 127.0.0.1 바인딩, 파일 열람은 결과/작업 경로로 제한.
