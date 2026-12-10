"use strict";

const STATUS = {
  queued: ["대기열", "b-run"],
  running: ["실행 중", "b-run"],
  pending_approval: ["실행 전 승인 대기", "b-warn"],
  awaiting_approval: ["검토·승인 대기", "b-warn"],
  done: ["완료 (승인됨)", "b-ok"],
  failed: ["실패", "b-bad"],
  cancelled: ["중지됨", "b-bad"],
  rejected: ["반려됨", "b-bad"],
};
const BUCKET = {
  executable: ["바로 실행 가능", "b-ok"],
  approval: ["Founder 승인 필요", "b-warn"],
  blocked: ["에이전트 미연결", "b-bad"],
};
const TIMING = { today: "오늘 마감", carryover: "미완료 이월" };
const AGENT = { gpt: "GPT", codex: "Codex", claude: "Claude", vugen: "VUGEN" };

let state = null;
let busy = false;

function el(tag, attrs, ...children) {
  const node = document.createElement(tag);
  for (const [key, value] of Object.entries(attrs || {})) {
    if (value === null || value === undefined || value === false) continue;
    if (key === "class") node.className = value;
    else if (key === "text") node.textContent = String(value);
    else if (key.startsWith("on")) node.addEventListener(key.slice(2), value);
    else node.setAttribute(key, value === true ? "" : String(value));
  }
  for (const child of children.flat()) {
    if (child === null || child === undefined || child === false) continue;
    node.append(child instanceof Node ? child : document.createTextNode(String(child)));
  }
  return node;
}

function badge(text, cls) {
  return el("span", { class: `badge ${cls || ""}`, text });
}

function fill(id, nodes, emptyText) {
  const box = document.getElementById(id);
  box.replaceChildren(...(nodes.length ? nodes : [el("div", { class: "empty", text: emptyText })]));
}

function toast(message, kind) {
  const box = document.getElementById("toast");
  box.textContent = message;
  box.className = `toast ${kind || ""}`;
  clearTimeout(toast.timer);
  toast.timer = setTimeout(() => box.classList.add("hidden"), 6000);
}

function time(iso) {
  if (!iso) return "";
  return iso.replace("T", " ").slice(5, 16);
}

async function api(path, body) {
  const response = await fetch(path, {
    method: body === undefined ? "GET" : "POST",
    headers: body === undefined ? {} : { "Content-Type": "application/json", "X-VUDEX": "1" },
    body: body === undefined ? undefined : JSON.stringify(body),
  });
  let data = {};
  try { data = await response.json(); } catch (_) { /* empty body */ }
  if (!response.ok) throw new Error(data.error || data.detail || `HTTP ${response.status}`);
  return data;
}

async function act(path, body, okMessage) {
  if (busy) return;
  busy = true;
  document.querySelectorAll("button").forEach((b) => (b.disabled = true));
  try {
    const result = await api(path, body || {});
    toast(okMessage(result), "ok");
  } catch (error) {
    toast(error.message, "err");
  } finally {
    busy = false;
    await refresh();
  }
}

const ACTIONS = {
  sync: () => act("/api/sync", {}, (r) => `Notion 동기화 완료: 업무 ${r.tasks}건`),
  mission: () => act("/api/mission", {}, (r) => `Daily Mission 생성: ${r.counts.total}건`),
  "run-today": () => act("/api/run-today", {}, (r) => `시작 ${r.started.length}건 · 건너뜀 ${r.skipped.length}건`),
};

function renderHeader(s) {
  document.getElementById("dday").textContent = s.launch.label === "LAUNCH_DATE 미설정" ? "D-?" : s.launch.label;
  document.getElementById("launch-date").textContent = s.launch.date || "LAUNCH_DATE 미설정";
  const n = s.notion;
  const dot = document.getElementById("notion-dot");
  let text;
  if (!n.configured) { dot.className = "dot off"; text = "미연결 · NOTION_TOKEN 없음"; }
  else if (n.error) { dot.className = "dot off"; text = `오류 · ${n.error}`; }
  else if (n.synced_at) { dot.className = "dot on"; text = `동기화 ${time(n.synced_at)} · ${n.tasks}건`; }
  else { dot.className = "dot warn"; text = "토큰 있음 · 동기화 전"; }
  document.getElementById("notion-status").textContent = text;
}

function renderAgents(s) {
  fill("agents", s.agents.map((a) => el("div", { class: "stat flex flex-col gap-2" },
    el("div", { class: "flex items-center justify-between" },
      el("div", { class: "flex items-center gap-2" },
        el("span", { class: `dot ${a.connected ? "on" : "off"}` }),
        el("span", { class: "font-mono text-sm font-bold text-zinc-100", text: a.label })),
      badge(a.connected ? "CONNECTED" : "NOT CONNECTED", a.connected ? "b-ok" : "b-bad")),
    el("div", { class: "text-xs text-zinc-400", text: a.roles }),
    el("div", { class: "text-[11px] text-zinc-500", text: a.detail }),
  )), "에이전트 없음");
}

function renderMission(s) {
  const m = s.mission;
  document.getElementById("mission-date").textContent = m ? `${m.date} (${m.timezone}) · 생성 ${time(m.generated_at)}` : "";
  const counts = m ? m.counts : {};
  const stats = [["총", counts.total], ["오늘", counts.today], ["이월", counts.carryover], ["P0", counts.p0], ["P1", counts.p1], ["P2", counts.p2],
    ["실행 가능", counts.executable], ["승인 필요", counts.approval], ["미연결", counts.blocked]];
  document.getElementById("mission-counts").replaceChildren(...stats.map(([k, v]) =>
    el("div", { class: "stat" }, el("div", { class: "label", text: k }), el("div", { class: "v", text: v ?? "—" }))));
  document.getElementById("mission-analysis").textContent = m
    ? m.analysis
    : (s.notion.tasks ? "Daily Mission 생성 버튼을 눌러 오늘 업무를 분석하세요." : "Notion 동기화 후 Daily Mission을 생성합니다.");
}

function activeRunFor(s, pageId) {
  return s.runs.find((r) => r.page_id === pageId && ["queued", "running", "pending_approval", "awaiting_approval"].includes(r.status));
}

function renderTasks(s) {
  const items = (s.mission && s.mission.tasks) || [];
  fill("tasks", items.map((t) => {
    const active = activeRunFor(s, t.page_id);
    const done = s.runs.some((r) => r.page_id === t.page_id && r.status === "done");
    const [bText, bCls] = done ? ["완료 (Founder 승인)", "b-ok"] : (BUCKET[t.bucket] || [t.bucket, ""]);
    return el("div", { class: "row" },
      el("div", { class: "flex flex-wrap items-center gap-2" },
        badge(t.priority, `b-${t.priority.toLowerCase()}`),
        el("span", { class: "font-mono text-xs text-zinc-500", text: t.task_key || "" }),
        el("span", { class: "text-sm font-medium text-zinc-100", text: t.title }),
        el("div", { class: "ml-auto flex items-center gap-2" },
          badge(TIMING[t.timing] || t.timing, t.timing === "carryover" ? "b-bad" : ""),
          badge(AGENT[t.agent] || t.agent, t.agent_connected ? "b-ok" : "b-bad"),
          badge(bText, bCls),
          el("button", {
            class: "btn btn-sm",
            disabled: Boolean(active) || done || busy,
            title: active ? "이미 진행 중인 실행이 있습니다" : "",
            onclick: () => act(`/api/tasks/${encodeURIComponent(t.page_id)}/run`, {}, (r) => `실행 등록: ${STATUS[r.status]?.[0] || r.status}`),
            text: t.bucket === "approval" ? "승인 요청" : "개별 실행",
          }))),
      el("div", { class: "mt-1 flex flex-wrap gap-x-4 text-xs text-zinc-500" },
        el("span", { text: `마감 ${t.due_date || "-"}` }),
        el("span", { text: `분류 ${t.category || "-"}` }),
        el("span", { text: `담당 ${t.role || "-"}` }),
        t.approval_reason ? el("span", { class: "text-amber-400/90", text: `승인 사유: ${t.approval_reason}` }) : null,
        /^https:\/\/([a-z]+\.)?notion\.(so|com|site)\//.test(t.url || "") ? el("a", { class: "text-zinc-400 underline hover:text-amber-400", href: t.url, target: "_blank", rel: "noopener noreferrer", text: "Notion 카드" }) : null),
      el("details", { class: "mt-2" },
        el("summary", { class: "text-[11px] text-zinc-500", text: "실행 프롬프트 보기" }),
        el("pre", { class: "mt-2 whitespace-pre-wrap border border-zinc-800 bg-black/40 p-3 font-mono text-[11px] text-zinc-400", text: t.prompt })));
  }), s.mission ? "오늘 마감·이월된 미완료 업무가 없습니다." : "Daily Mission이 아직 없습니다.");
}

function renderRuns(s) {
  fill("runs", s.runs.map((r) => {
    const [label, cls] = STATUS[r.status] || [r.status, ""];
    const canStop = ["queued", "running", "pending_approval"].includes(r.status);
    const canRetry = ["failed", "cancelled", "rejected"].includes(r.status);
    return el("div", { class: "row" },
      el("div", { class: "flex flex-wrap items-center gap-2" },
        badge(label, cls),
        badge(AGENT[r.agent] || r.agent, r.connected ? "" : "b-bad"),
        el("span", { class: "text-sm text-zinc-100", text: r.title }),
        r.attempt > 1 ? badge(`재시도 #${r.attempt}`, "") : null,
        el("div", { class: "ml-auto flex gap-2" },
          canStop ? el("button", { class: "btn btn-sm btn-danger", onclick: () => act(`/api/runs/${r.id}/stop`, {}, () => "중지했습니다"), text: "중지" }) : null,
          canRetry ? el("button", { class: "btn btn-sm", onclick: () => act(`/api/runs/${r.id}/retry`, {}, (x) => `재시도: ${STATUS[x.status]?.[0] || x.status}`), text: "재시도" }) : null)),
      el("div", { class: "mt-1 flex flex-wrap gap-x-4 font-mono text-[11px] text-zinc-500" },
        el("span", { text: r.id.slice(0, 8) }),
        el("span", { text: r.executed ? "AI 실행됨" : "AI 실행 안 됨" }),
        r.started_at ? el("span", { text: `시작 ${time(r.started_at)}` }) : null,
        r.finished_at ? el("span", { text: `종료 ${time(r.finished_at)}` }) : null,
        r.branch ? el("span", { text: `브랜치 ${r.branch}` }) : null,
        r.commit_sha ? el("span", { text: `커밋 ${r.commit_sha.slice(0, 10)}` }) : null),
      r.error ? el("div", { class: "mt-1 text-xs text-red-400", text: `사유: ${r.error}` }) : null,
      r.notion_note ? el("div", { class: "mt-1 text-xs text-zinc-400", text: r.notion_note }) : null);
  }), "실행 기록이 없습니다.");
}

function renderApprovals(s) {
  const pending = s.approvals.filter((a) => a.status === "pending");
  const recent = s.approvals.filter((a) => a.status !== "pending").slice(0, 6);
  fill("approvals", [...pending, ...recent].map((a) => {
    const kind = a.kind === "pre_execution" ? "실행 전 승인" : "완료 승인";
    const cost = a.cost ? `예상 비용: ${a.cost.amount ?? "-"} ${a.cost.currency || ""} / 크레딧 ${a.cost.credits ?? "-"}` : null;
    return el("div", { class: "row" },
      el("div", { class: "flex flex-wrap items-center gap-2" },
        badge(kind, a.kind === "pre_execution" ? "b-warn" : "b-run"),
        badge(AGENT[a.agent] || a.agent, ""),
        el("span", { class: "text-sm text-zinc-100", text: a.title }),
        a.status === "pending"
          ? el("div", { class: "ml-auto flex gap-2" },
              el("button", { class: "btn btn-sm btn-ok", onclick: () => act(`/api/approvals/${a.id}/approve`, { note: "" }, (r) => `승인: ${STATUS[r.status]?.[0] || r.status}`), text: "승인" }),
              el("button", { class: "btn btn-sm btn-danger", onclick: () => {
                const note = window.prompt("반려 사유 (선택)") ?? null;
                if (note !== null) act(`/api/approvals/${a.id}/reject`, { note }, () => "반려했습니다");
              }, text: "반려" }))
          : el("span", { class: "ml-auto" }, badge(a.status === "approved" ? "승인됨" : a.status === "rejected" ? "반려됨" : "취소됨", a.status === "approved" ? "b-ok" : "b-bad"))),
      el("div", { class: "mt-1 text-xs text-zinc-400", text: a.reason }),
      cost ? el("div", { class: "mt-1 text-xs text-amber-400", text: cost }) : null);
  }), "승인 대기 항목이 없습니다.");
}

function renderAssets(s) {
  fill("assets", s.assets.map((a) => el("div", { class: "row flex items-center gap-2" },
    badge(a.kind, a.kind === "code" ? "b-run" : a.kind === "media" ? "b-warn" : ""),
    el("a", { class: "text-sm text-zinc-200 underline decoration-zinc-600 hover:text-amber-400", href: `/api/assets/${a.id}`, target: "_blank", rel: "noopener noreferrer", text: a.name }),
    el("span", { class: "truncate text-xs text-zinc-500", text: a.title }),
    el("span", { class: "ml-auto font-mono text-[11px] text-zinc-600", text: time(a.created_at) }))), "생성된 결과물이 없습니다.");
}

function renderLogs(s) {
  const box = document.getElementById("logs");
  const stick = box.scrollTop + box.clientHeight >= box.scrollHeight - 20;
  fill("logs", s.logs.map((l) => el("div", { class: "flex gap-3" },
    el("span", { class: "text-zinc-600", text: time(l.created_at) }),
    el("span", { class: l.level === "error" ? "text-red-400" : l.level === "warn" ? "text-amber-400" : "text-emerald-400", text: l.level.toUpperCase().padEnd(5) }),
    el("span", { class: "text-zinc-500", text: l.run_id ? l.run_id.slice(0, 8) : "system  " }),
    el("span", { class: "text-zinc-300", text: l.message }))), "로그가 없습니다.");
  if (stick) box.scrollTop = box.scrollHeight;
}

async function refresh() {
  try {
    state = await api("/api/state");
  } catch (error) {
    toast(`상태를 불러오지 못했습니다: ${error.message}`, "err");
    return;
  }
  renderHeader(state);
  renderAgents(state);
  renderMission(state);
  renderTasks(state);
  renderRuns(state);
  renderApprovals(state);
  renderAssets(state);
  renderLogs(state);
  document.querySelectorAll("header button").forEach((b) => (b.disabled = busy));
}

document.querySelectorAll("[data-action]").forEach((button) => {
  button.addEventListener("click", () => ACTIONS[button.dataset.action]());
});
refresh();
setInterval(() => { if (!busy) refresh(); }, 3000);
