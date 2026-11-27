#!/usr/bin/env node
// Хуки проекта хакатона (идеи ECC: memory-persistence, pre:compact, mcp-health-check), облегчённые под слабый ноутбук.
// Один быстрый node-процесс, без зависимостей. Никогда не валит сессию: любые ошибки глотаются, выход 0.
//   start   — SessionStart: показать тимлиду docs/PLAN.md + авто-снимок из .claude/session-state.md
//   snap    — PreCompact / Stop: обновить авто-снимок (git, статусы задач) в session-state.md
//   mcp-pre — PreToolUse ^mcp__: не дёргать MCP-сервер, который только что сбоил 3+ раз (пауза 5 мин)
//   mcp-fail— PostToolUseFailure ^mcp__: записать сбой сервера
const fs = require('fs');
const path = require('path');
const { execFileSync } = require('child_process');

const root = process.env.CLAUDE_PROJECT_DIR || process.cwd();
const dir = path.join(root, '.claude');
const stateFile = path.join(dir, 'session-state.md');
const healthFile = path.join(dir, 'mcp-health.json');
const AUTO = '<!-- авто-снимок: обновляется хуком, не редактировать ниже -->';

function readStdin() {
  try { return JSON.parse(fs.readFileSync(0, 'utf8') || '{}'); } catch { return {}; }
}
function git(args) {
  try { return execFileSync('git', args, { cwd: root, encoding: 'utf8', timeout: 4000, stdio: ['ignore', 'pipe', 'ignore'] }).trim(); }
  catch { return ''; }
}
function taskStatuses() {
  const out = [];
  try {
    const runs = path.join(root, 'runs');
    for (const id of fs.readdirSync(runs).sort()) {
      const f = path.join(runs, id, 'result.json');
      if (!fs.existsSync(f)) continue;
      try { const r = JSON.parse(fs.readFileSync(f, 'utf8').replace(/^﻿/, '')); out.push(`${id}: ${r.status || '?'}${r.engine ? ' (' + r.engine + ')' : ''}`); } catch {}
    }
  } catch {}
  let total = 0;
  try { total = fs.readdirSync(path.join(root, 'tasks')).filter(f => /^T\d+.*\.md$/.test(f)).length; } catch {}
  return { out, total };
}
function snapshot(reason) {
  const t = taskStatuses();
  const lines = [
    AUTO,
    `## Авто-снимок (${new Date().toLocaleString('ru-RU')}, ${reason})`,
    `- Ветка: ${git(['branch', '--show-current']) || '?'}; незакоммичено файлов: ${git(['status', '--porcelain']).split('\n').filter(Boolean).length}`,
    `- Задач в tasks/: ${t.total}; запусков: ${t.out.length}`,
    ...t.out.slice(-15).map(s => `  - ${s}`),
    '- Последние коммиты:',
    ...git(['log', '--oneline', '-5']).split('\n').filter(Boolean).map(s => `  - ${s}`),
  ];
  let head = '# Состояние сессии (план и решения — в docs/PLAN.md, его ведёт тимлид)\n';
  try { const cur = fs.readFileSync(stateFile, 'utf8'); const i = cur.indexOf(AUTO); head = i >= 0 ? cur.slice(0, i) : cur + '\n'; } catch {}
  fs.mkdirSync(dir, { recursive: true });
  fs.writeFileSync(stateFile, head.replace(/\s*$/, '\n\n') + lines.join('\n') + '\n', 'utf8');
}
function loadHealth() { try { return JSON.parse(fs.readFileSync(healthFile, 'utf8')); } catch { return {}; } }
function serverOf(tool) { const p = String(tool || '').split('__'); return p[0] === 'mcp' && p[1] ? p[1] : null; }

try {
  const mode = process.argv[2];
  const input = readStdin();
  if (mode === 'start') {
    if (!fs.existsSync(stateFile)) snapshot('первый запуск');
    let plan = '';
    try { plan = fs.readFileSync(path.join(root, 'docs', 'PLAN.md'), 'utf8').slice(0, 5000); } catch { plan = '(docs/PLAN.md ещё нет — создай его на /hack-mvp)'; }
    const snap = fs.readFileSync(stateFile, 'utf8').slice(0, 2500);
    process.stdout.write('Продолжай с этого места. План и решения (docs/PLAN.md — обновляй после каждого этапа):\n\n' + plan + '\n\n' + snap);
  } else if (mode === 'snap') {
    snapshot(input.hook_event_name === 'PreCompact' ? 'перед сжатием' : 'после ответа');
  } else if (mode === 'mcp-fail') {
    const s = serverOf(input.tool_name);
    if (s) { const h = loadHealth(); const now = Date.now(); h[s] = (h[s] || []).filter(x => now - x < 600000).concat(now); fs.mkdirSync(dir, { recursive: true }); fs.writeFileSync(healthFile, JSON.stringify(h)); }
  } else if (mode === 'mcp-pre') {
    const s = serverOf(input.tool_name);
    const fails = s ? (loadHealth()[s] || []).filter(x => Date.now() - x < 300000) : [];
    if (fails.length >= 3) {
      process.stdout.write(JSON.stringify({ hookSpecificOutput: { hookEventName: 'PreToolUse', permissionDecision: 'deny',
        permissionDecisionReason: `MCP-сервер «${s}» сбоил ${fails.length} раз за 5 минут — пауза. Работай без него или попроси человека перезапустить его через /mcp. Счётчик: .claude/mcp-health.json (удали файл, чтобы сбросить).` } }));
    }
  }
} catch { /* хук не должен ломать сессию */ }
process.exit(0);
