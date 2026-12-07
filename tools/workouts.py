"""The workout log every app appends to (apps/common/workout.gd): reading it, per-day totals, the hub's /workouts page."""
import datetime
import html
import json
import os
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
USERDIR = "godot/app_userdata/vive-hello"
LIVE_LOG = Path.home() / ".local/share" / USERDIR / "workouts.jsonl"
DAYS = 14


def log_path(port: int) -> Path:
    """The log of the app on `port`: run.sh gives a test instance its own user:// under .testdata/<port>."""
    if os.environ.get("VR_WORKOUTS"):
        return Path(os.environ["VR_WORKOUTS"])
    return LIVE_LOG if port == 8081 else ROOT / ".testdata" / str(port) / USERDIR / "workouts.jsonl"


def goal(log: Path) -> int:
    """The weekly goal in minutes: the shared "week_goal" setting beside the log (user://shared.json)."""
    try:
        return int(json.loads((log.parent / "shared.json").read_text()).get("week_goal", GOAL))
    except (OSError, ValueError):
        return GOAL


def append(path: Path, record: dict) -> None:
    with open(path, "a") as f:
        f.write(json.dumps(record) + "\n")


def read(path: Path) -> list[dict]:
    if not Path(path).exists():
        return []
    out = []
    for line in Path(path).read_text().splitlines():
        try:
            s = json.loads(line)
        except ValueError:
            continue
        if isinstance(s, dict) and "start" in s:
            out.append(s)
    return out


GOAL = 150


def sessions_only(log: list[dict]) -> list[dict]:
    return [s for s in log if s.get("type") != "circuit"]


def day_seconds(log: list[dict]) -> dict:
    out: dict = {}
    for s in sessions_only(log):
        out[s["start"][:10]] = out.get(s["start"][:10], 0) + s.get("active_s", 0)
    return out


def moderate_equivalent_s(s: dict) -> float:
    """WHO: a vigorous minute counts as two moderate ones (a log from before zones were kept: its active seconds)."""
    z = s.get("zones")
    return z.get("moderate", 0) + 2 * z.get("vigorous", 0) if z else s.get("active_s", 0)


def week_minutes(log: list[dict], today: str) -> float:
    """Moderate-equivalent minutes in today's week (Monday 00:00 on). A session crossing the week's edge counts the
    share of it inside, spread evenly over its length (the headset gets it from the hub's /week)."""
    d = datetime.date.fromisoformat(today)
    monday = datetime.datetime.combine(d - datetime.timedelta(days=d.weekday()), datetime.time())
    lo, hi = monday.timestamp(), (monday + datetime.timedelta(days=7)).timestamp()
    total = 0.0
    for s in sessions_only(log):
        t0 = datetime.datetime.fromisoformat(s["start"]).timestamp()
        dur = s.get("duration_s", 0)
        inside = min(t0 + dur, hi) - max(t0, lo)
        share = (inside / dur if dur else float(lo <= t0 < hi)) if inside >= 0 else 0.0
        total += moderate_equivalent_s(s) * max(share, 0.0)
    return round(total / 60, 1)


def week(log: list[dict], today: str, goal: int = GOAL) -> dict:
    """This week's moderate-equivalent minutes against the goal, today's active minutes, and the streak of days with an
    active minute ending today or, while today has none yet, yesterday; the week's kcal."""
    secs = day_seconds(log)
    end = datetime.date.fromisoformat(today)
    day = lambda i: (end - datetime.timedelta(days=i)).isoformat()  # noqa: E731
    i = 0 if secs.get(today, 0) >= 60 else 1
    streak = 0
    while secs.get(day(i), 0) >= 60:
        streak, i = streak + 1, i + 1
    d = datetime.date.fromisoformat(today)
    monday = (d - datetime.timedelta(days=d.weekday())).isoformat()
    kcal = sum(s.get("kcal", 0) for s in sessions_only(log) if monday <= s["start"][:10] <= today)
    return {"minutes": week_minutes(log, today), "today": round(secs.get(today, 0) / 60, 1), "goal": goal,
            "streak": streak, "kcal": round(kcal, 1)}


def live_session(moderate_s: float, vigorous_s: float, kcal: float) -> dict:
    """An app's running session, not logged yet, for week() (the hub's /week)."""
    return {"start": datetime.datetime.now().isoformat(timespec="seconds"), "duration_s": 0,
            "zones": {"moderate": moderate_s, "vigorous": vigorous_s}, "active_s": moderate_s + vigorous_s,
            "kcal": kcal}


def per_day(sessions: list[dict], today: str, days: int = DAYS) -> list[dict]:
    """The last `days` days up to `today` (YYYY-MM-DD), empty days included: active minutes, kcal, sessions."""
    end = datetime.date.fromisoformat(today)
    out = {(end - datetime.timedelta(days=i)).isoformat(): {"minutes": 0.0, "kcal": 0.0, "sessions": 0}
           for i in range(days - 1, -1, -1)}
    for s in sessions_only(sessions):
        d = out.get(s["start"][:10])
        if d is None:
            continue
        d["minutes"] += round(s.get("active_s", 0) / 60, 1)
        d["kcal"] += s.get("kcal", 0)
        d["sessions"] += 1
    return [{"day": day, **{k: round(v, 1) if k != "sessions" else v for k, v in d.items()}} for day, d in out.items()]


def mmss(seconds: float) -> str:
    t = round(seconds or 0)
    return f"{t // 60}:{t % 60:02d}"


def bars(days: list[dict], key: str, title: str, unit: str, line: float = 0, line_label: str = "") -> str:
    """One measure per chart (minutes and kcal have different scales): bars on a baseline, a tooltip per day, and an
    optional dashed target line."""
    w, h, top, base = 28, 120, 18, 140
    peak = max([d[key] for d in days] + [line]) or 1
    marks = []
    for i, d in enumerate(days):
        bh = h * d[key] / peak
        x = 4 + i * w
        marks.append(f'<g><title>{d["day"]}: {d[key]:g} {unit}</title>'
                     f'<rect x="{x}" y="{top}" width="{w - 2}" height="{h}" fill="transparent"/>'
                     f'<rect x="{x + 4}" y="{base - bh:.1f}" width="{w - 10}" height="{bh:.1f}" rx="3" fill="#6cc07f"/>'
                     + (f'<text x="{x + w / 2 - 1}" y="{base - bh - 3:.1f}" fill="#ccc" font-size="9" '
                        f'text-anchor="middle">{d[key]:.0f}</text>' if round(d[key]) else "") +
                     f'<text x="{x + w / 2 - 1}" y="{base + 14}" fill="#999" font-size="10" text-anchor="middle">'
                     f'{d["day"][8:]}</text></g>')
    width = 8 + w * len(days)
    if line:
        y = base - h * line / peak
        marks.append(f'<line x1="0" x2="{width}" y1="{y:.1f}" y2="{y:.1f}" stroke="#bbb" stroke-dasharray="4 3"/>'
                     f'<text x="{width - 2}" y="{y - 3:.1f}" fill="#bbb" font-size="10" text-anchor="end">'
                     f'{html.escape(line_label)}</text>')
    empty = "" if any(d[key] for d in days) else ' <small style="color:#999">nothing yet</small>'
    return (f'<h3>{html.escape(title)}{empty}</h3>'
            f'<svg viewBox="0 0 {width} {base + 20}" width="100%" style="max-width:560px" role="img" '
            f'aria-label="{html.escape(title)}"><line x1="0" x2="{width}" y1="{base}" y2="{base}" stroke="#555"/>'
            f'{"".join(marks)}</svg>')


def vs_last(before: list[dict], run: dict) -> str:
    """This circuit run against the last run of the same circuit: kcal and time."""
    last = next((s for s in reversed(before) if s.get("id") == run.get("id")), None)
    if last is None:
        return "first run"
    dt = run.get("duration_s", 0) - last.get("duration_s", 0)
    return f'{run.get("kcal", 0) - last.get("kcal", 0):+.0f} kcal vs last · {"+" if dt >= 0 else "-"}{mmss(abs(dt))}'


def form(path: str, label: str, cls: str = "s") -> str:
    return f'<form method="post" action="{html.escape(path)}"><button class={cls}>{label}</button></form>'


def page(sessions: list[dict], today: str, circuits: list, running: dict | None, message: str = "",
         goal: int = GOAL) -> str:
    e = html.escape
    days = per_day(sessions, today)
    w = week(sessions, today, goal)
    share = min(w["minutes"] / max(w["goal"], 1), 1)
    head = (f'<p><b>{w["minutes"]:.0f} of {w["goal"]} min this week</b> · {w["kcal"]:.0f} kcal · '
            f'today {w["today"]:g} active · '
            f'streak {w["streak"]} day{"" if w["streak"] == 1 else "s"}</p>'
            f'<div class=goal><div style="width:{share * 100:.0f}%"></div></div>'
            '<p class=note>The WHO guideline: 150 minutes a week of moderate effort (3 to 6 MET), a vigorous minute '
            'counting as two; the week starts on Monday. Effort is estimated from how your head and hands move.</p>')
    flash = f'<div class=flash>{e(message)}</div>' if message else ""
    run = ""
    if running and running["state"] == "running":
        what = "break" if running["phase"] == "rest" else running["phase"]
        run = (f'<div class=warn>{e(running["name"])}: step {running["step"]}/{running["steps"]} '
               f'{e(running["app"])}, {e(what)}, {mmss(running["left"])} left'
               f'<div class=row>{form("/circuit/skip", "skip this step")}{form("/circuit/stop", "stop")}</div></div>')
    stopped = ""
    if running and running["state"] == "stopped" and running.get("reason"):
        stopped = f'<div class=flash>workout stopped: {e(running["reason"])} ({e(running["name"])}, step {running["step"]})</div>'
    starts = ""
    if not run:
        def chain(c) -> str:
            return " → ".join(f'{e(s.app)} {mmss(s.minutes * 60)}' + (f' (break {s.rest_s:g} s)' if s.rest_s and i + 1 < len(c.steps) else "")
                              for i, s in enumerate(c.steps))
        starts = "".join(f'<div class=card><b>{e(c.name)}</b> · {int(c.minutes() + 0.5)} min<p>{e(c.description)}</p>'
                         f'<p class=note>{chain(c)}</p>{form(f"/circuit/start?name={c.id}", "Start", "b")}</div>'
                         for c in circuits) or "<p>no circuits</p>"
    done = [s for s in sessions if s.get("type") == "circuit"]
    circ_rows = "".join(f'<tr><td>{e(s["start"][:16].replace("T", " "))}</td><td>{e(s.get("name", ""))}</td>'
                        f'<td>{mmss(s.get("duration_s", 0))}</td><td>{s.get("kcal", 0):.0f}</td>'
                        f'<td>{s.get("steps_done", 0)}/{s.get("steps", 0)}</td>'
                        f'<td>{"done" if s.get("completed") else "stopped"}</td><td>{vs_last(done[:i], s)}</td></tr>'
                        for i, s in reversed(list(enumerate(done))[-10:]))
    circ_table = ('<h2>past circuits</h2><table><tr><th>start</th><th>circuit</th><th>time</th><th>kcal</th>'
                  f'<th>steps</th><th></th><th></th></tr>{circ_rows}</table>') if circ_rows else ""
    rows = "".join(f'<tr><td>{e(s["start"][:16].replace("T", " "))}</td><td>{e(s.get("app", ""))}</td>'
                   f'<td>{mmss(s.get("duration_s", 0))}</td><td>{mmss(s.get("active_s", 0))}</td>'
                   f'<td>{s.get("kcal", 0):.0f}</td><td>{s.get("avg_met", 0):.1f}</td><td>{s.get("peak_met", 0):.1f}</td>'
                   f'<td>{e(s.get("circuit", ""))}</td></tr>' for s in reversed(sessions_only(sessions)[-30:]))
    table = ('<table><tr><th>start</th><th>app</th><th>time</th><th>active</th><th>kcal</th><th>avg MET</th>'
             f'<th>peak</th><th>circuit</th></tr>{rows}</table>') if rows else '<p>no sessions logged yet</p>'
    return (f'<h2>workouts</h2>{flash}{stopped}{run}{head}'
            f'{bars(days, "minutes", "active minutes per day", "min", GOAL / 7, "goal pace")}'
            f'{bars(days, "kcal", "kcal per day", "kcal")}<h2>circuits</h2>{starts}{circ_table}'
            f'<h2>sessions</h2>{table}')
