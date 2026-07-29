#!/bin/bash
# parallel-safety-check.sh — 判定多个 harness 任务能否并行推进
#
# 使用者：PM（编排多任务时）
# 使用时机：拆分任务后 / 每次决定同时推进多个任务前
# 用法：./parallel-safety-check.sh <task-id1> <task-id2> [task-id3 ...]
# 输出：
#   ✅ PARALLEL_OK  — 可并行，附建议批次划分（exit 0）
#   ❌ MUST_SERIAL  — 存在文件/模块冲突，必须串行，附冲突详情（exit 2）
#   用法/运行错误   — exit 1
#
# 判定依据（两层信号）：
#   1. module：manifest 的 module 字段（粗粒度）
#   2. design-handoff：计划新增或修改的文件（细粒度，DESIGN 完成后才有）
#
# 安全准则：两个并行任务若共用工作目录且改动文件重叠，CODE 态的 --changed 门禁
# （layer-guard / exception-check / converter-check）会把对方改动算进来 → 门禁污染。
# Worktrees or equivalent isolated working directories avoid cross-task gates.

set -e

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
TASKS_DIR="$ROOT/harness/runtime/tasks"
CTX_DIR="$ROOT/harness/runtime/context"

if [ $# -lt 2 ]; then
  echo "用法: $0 <task-id1> <task-id2> [task-id3 ...]"
  echo "示例: $0 TASK-ADMIN-015 TASK-ADMIN-016"
  exit 1
fi

export TASKS_DIR CTX_DIR

if ! command -v python3 &>/dev/null; then
  echo "错误: 需要 python3（解析 task manifest）"
  exit 1
fi

python3 - "$@" << 'PYEOF'
import json, os, re, sys
from collections import defaultdict

TASKS_DIR = os.environ['TASKS_DIR']
CTX_DIR = os.environ['CTX_DIR']
task_ids = sys.argv[1:]

# ── 载入每个 task 的 manifest ────────────────────────────
tasks = {}
missing = []
for tid in task_ids:
    p = os.path.join(TASKS_DIR, f"{tid}.json")
    if not os.path.isfile(p):
        missing.append(tid)
        continue
    with open(p) as f:
        tasks[tid] = json.load(f)

if missing:
    print("错误: 任务 manifest 不存在：" + ", ".join(missing))
    sys.exit(1)

# ── 提取 design-handoff 影响信号（java 类名 + 表名）─────
def extract_signals(tid):
    """从 design-handoff 的文件清单代码块提取本任务真实新增/修改的文件名。
    不含正文中“参考”“知识引用”里提及的文件，
    否则会把'参考的已有代码'误判成本任务要改的文件（曾误报）。"""
    sigs = set()
    cands = [f for f in os.listdir(CTX_DIR)
             if f.startswith(tid) and 'design-handoff' in f]
    if not cands:
        return sigs, None  # DESIGN 未完成
    cands.sort(key=lambda fn: os.path.getmtime(os.path.join(CTX_DIR, fn)),
               reverse=True)
    fp = os.path.join(CTX_DIR, cands[0])
    with open(fp, errors='ignore') as f:
        text = f.read()
    # 兼容中英文标题，取标题后的第一个 fenced code block。
    m = re.search(
        r'(?:计划新增或修改的文件|已创建的分包|planned files|files to change)'
        r'.*?```(?:\w+)?\s*(.*?)```',
        text,
        re.S | re.I,
    )
    block = m.group(1) if m else ''
    for tok in re.findall(
        r'([A-Za-z0-9_./-]+\.[A-Za-z0-9_+-]+)',
        block,
    ):
        sigs.add(tok)
    return sigs, fp

signals = {}
no_handoff = []
for tid in tasks:
    sig, fp = extract_signals(tid)
    signals[tid] = sig
    if fp is None:
        no_handoff.append(tid)

# ── 冲突检测 ─────────────────────────────────────────────
def isolated(d):
    """任务是否已用独立 worktree / branch 隔离。"""
    return bool(d.get('worktree_path') or d.get('branch'))

conflicts = []  # (tid_a, tid_b, 原因列表)

ids = list(tasks.keys())
for i in range(len(ids)):
    for j in range(i + 1, len(ids)):
        a, b = ids[i], ids[j]
        da, db = tasks[a], tasks[b]
        # 双方都已 worktree 隔离 → 物理隔离，--changed 门禁不会串扰，绝对安全
        if isolated(da) and isolated(db):
            continue
        reasons = []

        # 信号 1：同 module 且至少一方未隔离
        same_module = da.get('module') == db.get('module')
        if same_module and not (isolated(da) and isolated(db)):
            reasons.append(
                f"同 module [{da.get('module')}] 且未隔离 worktree"
                f"（{a}: {'隔离' if isolated(da) else '未隔离'},"
                f" {b}: {'隔离' if isolated(db) else '未隔离'}）"
                " → 同时推进会污染 --changed 门禁")

        # 信号 2：design-handoff 真实新建/修改文件重叠
        overlap = signals[a] & signals[b]
        if overlap:
            reasons.append(
                f"真实新建/修改文件重叠：{', '.join(sorted(overlap))}"
                "（两个任务同时写同一文件会冲突）")

        if reasons:
            conflicts.append((a, b, reasons))

# ── 输出 ─────────────────────────────────────────────────
print("# 并行安全判定")
print()
print("## 输入任务")
for tid in ids:
    d = tasks[tid]
    iso = "✅隔离" if isolated(d) else "❌未隔离"
    dh = f"{len(signals[tid])} 个新建/修改文件" if signals[tid] else "无 handoff"
    print(f"- {tid}: module={d.get('module','-')}, "
          f"stage={d.get('current_stage','-')}, worktree={iso}, {dh}")
print()

if conflicts:
    print("## 判定：❌ MUST_SERIAL")
    print()
    print("检测到冲突，禁止并行（同时推进会污染对方门禁）：")
    print()
    for a, b, reasons in conflicts:
        for r in reasons:
            print(f"  - {a} ↔ {b}：{r}")
    print()
    print("## 建议（二选一）")
    print("- 选项 A（推荐，最省心）：串行 —— 当前任务完成并 commit 后，"
          "再 advance 下一个")
    print("- 选项 B：为每个并行任务创建独立 worktree，"
          "确保各任务改动文件物理隔离后再并行")
    if no_handoff:
        print()
        print(f"（注：{', '.join(no_handoff)} 尚未完成 DESIGN，"
              "按 module 判定；DESIGN 完成后建议复检）")
    sys.exit(2)

# ── PARALLEL_OK：按 module 划分建议批次 ──────────────────
print("## 判定：✅ PARALLEL_OK")
print("已 worktree 隔离，或模块不同且真实文件无重叠，可并行推进。")
print()

# 按 module 分组，同 module 的（已隔离）仍可并行但需提醒
by_module = defaultdict(list)
for tid in ids:
    by_module[tasks[tid].get('module', '-')].append(tid)

print("## 建议并行批次")
print("> 并行任务务必各自挂独立 worktree（EnterWorktree），"
      "从根上杜绝 --changed 门禁串扰。")
print()
batch = 1
seen = set()
for tid in ids:
    if tid in seen:
        continue
    mod = tasks[tid].get('module', '-')
    grp = by_module[mod]
    seen.update(grp)
    members = " + ".join(grp)
    note = "" if len(grp) == 1 else "  ⚠ 同 module，务必各挂独立 worktree"
    print(f"- 可同时启动：{members} [module={mod}]{note}")

if no_handoff:
    print()
    print(f"（注：{', '.join(no_handoff)} 尚未完成 DESIGN，"
          "判定基于 module；DESIGN 完成后建议复检文件重叠）")
sys.exit(0)
PYEOF
