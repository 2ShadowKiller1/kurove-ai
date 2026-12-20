#!/usr/bin/env python3
"""Kurove AI local workspace core: multi-runtime orchestration, state store, context, rooms, canvas, routines, and approvals."""

from __future__ import annotations

import argparse
import concurrent.futures
import datetime as dt
import fcntl
import hashlib
import json
import os
import re
import select
import shutil
import signal
import sqlite3
import subprocess
import sys
import tempfile
import threading
import tomllib
import uuid
from contextlib import contextmanager
from pathlib import Path
from typing import Any, Callable

_PLUGIN_DIR = str(Path(__file__).resolve().parent)
if _PLUGIN_DIR not in sys.path:
    sys.path.insert(0, _PLUGIN_DIR)
import marea_connectors as _mc

MAX_PROMPT_CHARS = 4000
MAX_HISTORY_MESSAGES_FOR_PROMPT = 16
MAX_MESSAGES_PER_SESSION = 120
MAX_SOURCE_FILE_BYTES = 512 * 1024
MAX_SOURCE_EXCERPT_CHARS = 8000
MAX_TOTAL_CONTEXT_CHARS = 20000
MAX_RESPONSE_CHARS = 24000
DEFAULT_TIMEOUT_SEC = 120

ACTION_TAG_RE = re.compile(r"<marea_action>\s*(\{.*?\})\s*</marea_action>", re.DOTALL)
CANVAS_TAG_RE = re.compile(r"<marea_canvas>\s*(\{.*?\})\s*</marea_canvas>", re.DOTALL)
CITE_RE = re.compile(r"\[Fuente:\s*([^\]\n]{1,120})\]")

BLOCKED_PREFIXES = (
    "/proc",
    "/sys",
    "/dev",
)

BLOCKED_HOME_SUBPATHS = (
    ".ssh",
    ".gnupg",
    ".pki",
    ".codex/auth.json",
    ".claude",
    ".gemini/oauth_creds.json",
    ".local/state/omarchy/agent-accounts",
    ".netrc",
)

DEFAULT_ROLE_ID = "marea-lead"
VALID_RUNTIMES = ("auto", "codex", "claude", "opencode", "gemini", "local")
VALID_NOOK_WIDGET_IDS = ("media", "calendar", "mirror", "todos", "reminders", "focus", "actions", "tray")
DEFAULT_NOOK_WIDGETS = ["media", "calendar", "mirror"]
VALID_DASHBOARD_WIDGET_IDS = ("ai", "tray", "reports", "decisions", "roles", "habits", "pomodoro", "finance", "health", "music")
VALID_PILLARS = ("personal", "work", "hobbies")
DEFAULT_DASHBOARD_WIDGETS = [
    {"id": "ai", "span": 2},
    {"id": "tray", "span": 2},
    {"id": "decisions", "span": 1},
    {"id": "roles", "span": 1},
    {"id": "reports", "span": 2},
]


def now_iso() -> str:
    return dt.datetime.now(dt.timezone.utc).astimezone().isoformat(timespec="seconds")


def home_dir() -> Path:
    return Path(os.environ.get("HOME") or Path.home()).resolve()


def data_dir() -> Path:
    override = os.environ.get("MAREA_DATA_DIR")
    if override:
        return Path(override).expanduser().resolve()
    xdg = os.environ.get("XDG_DATA_HOME")
    base = Path(xdg).expanduser() if xdg else (home_dir() / ".local/share")
    return (base / "marea").resolve()


def state_dir() -> Path:
    override = os.environ.get("MAREA_STATE_DIR")
    if override:
        return Path(override).expanduser().resolve()
    xdg = os.environ.get("XDG_STATE_HOME")
    base = Path(xdg).expanduser() if xdg else (home_dir() / ".local/state")
    return (base / "marea").resolve()


def systemd_user_dir() -> Path:
    override = os.environ.get("MAREA_SYSTEMD_USER_DIR")
    if override:
        return Path(override).expanduser().resolve()
    xdg = os.environ.get("XDG_CONFIG_HOME")
    base = Path(xdg).expanduser() if xdg else (home_dir() / ".config")
    return (base / "systemd/user").resolve()


def state_file_path() -> Path:
    return data_dir() / "state.json"


def audit_file_path() -> Path:
    return data_dir() / "audit.jsonl"


def notes_dir_path() -> Path:
    return data_dir() / "notes"


def snippets_dir_path() -> Path:
    return data_dir() / "snippets"


def conversations_dir_path() -> Path:
    return data_dir() / "conversations"


def connectors_file_path() -> Path:
    return data_dir() / "connectors.json"


def connector_secrets_file_path() -> Path:
    return data_dir() / ".connector_secrets.json"


def search_db_path() -> Path:
    return data_dir() / "search.sqlite"


def sandbox_empty_dir() -> Path:
    return state_dir() / "sandbox-empty"


def ensure_private_dirs() -> None:
    for path in (data_dir(), notes_dir_path(), snippets_dir_path(), conversations_dir_path(), state_dir(), sandbox_empty_dir()):
        path.mkdir(parents=True, exist_ok=True)
        try:
            os.chmod(path, 0o700)
        except OSError:
            pass


def atomic_write_text(path: Path, text: str) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    fd, tmp_name = tempfile.mkstemp(prefix=f".{path.name}.", dir=str(path.parent))
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as handle:
            handle.write(text)
            handle.flush()
            os.fsync(handle.fileno())
        os.chmod(tmp_name, 0o600)
        os.replace(tmp_name, path)
    finally:
        if os.path.exists(tmp_name):
            try:
                os.unlink(tmp_name)
            except OSError:
                pass


def append_jsonl(path: Path, record: dict[str, Any]) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    line = json.dumps(record, ensure_ascii=False) + "\n"
    fd = os.open(path, os.O_WRONLY | os.O_CREAT | os.O_APPEND, 0o600)
    try:
        os.write(fd, line.encode("utf-8"))
    finally:
        os.close(fd)


@contextmanager
def state_lock():
    ensure_private_dirs()
    lock_path = state_dir() / "store.lock"
    fd = os.open(lock_path, os.O_CREAT | os.O_RDWR, 0o600)
    try:
        fcntl.flock(fd, fcntl.LOCK_EX)
        yield
    finally:
        try:
            fcntl.flock(fd, fcntl.LOCK_UN)
        finally:
            os.close(fd)


def starter_roles() -> list[dict[str, Any]]:
    return [
        {
            "id": DEFAULT_ROLE_ID,
            "name": "Kurove",
            "title": "Orquestadora principal",
            "glyph": "✦",
            "instructions": (
                "Eres Kurove, la coordinadora principal de Kurove AI en un espacio personal privado en Linux. "
                "Responde siempre en español claro, directo y estructurado. "
                "Ayuda al usuario a organizar ideas, coordinar subagentes, redactar notas, preparar recordatorios, "
                "planificar agenda y revisar el contexto local compartido explícitamente."
            ),
            "runtime": "auto",
            "model": "",
            "reasoningEffort": "medium",
            "builtin": True,
        },
        {
            "id": "marea-research",
            "name": "Brújula",
            "title": "Análisis con fuentes",
            "glyph": "◈",
            "instructions": (
                "Eres Brújula, subagente especialista en análisis riguroso de archivos, código y notas adjuntas. "
                "Extrae hechos verificables, detecta incoherencias o vacíos y cita literalmente cada fuente usada "
                "con el formato [Fuente: nombre_exacto]. No inventes datos que no consten en el contexto."
            ),
            "runtime": "auto",
            "model": "",
            "reasoningEffort": "high",
            "builtin": False,
        },
        {
            "id": "marea-writer",
            "name": "Pluma",
            "title": "Redacción y síntesis",
            "glyph": "✎",
            "instructions": (
                "Eres Pluma, subagente especialista en escritura ejecutiva, documentación, correos y notas claras en español. "
                "Transforma ideas o hallazgos técnicos en textos nítidos, bien estructurados y listos para reutilizar."
            ),
            "runtime": "auto",
            "model": "",
            "reasoningEffort": "medium",
            "builtin": False,
        },
        {
            "id": "marea-planner",
            "name": "Foco",
            "title": "Agenda, finanzas y prioridades",
            "glyph": "◷",
            "instructions": (
                "Eres Foco, subagente especialista en planificación realista del día, finanzas personales y seguimiento de objetivos. "
                "Convierte metas amplias en listas verificables concretas, bloques horarios y propuestas accionables."
            ),
            "runtime": "auto",
            "model": "",
            "reasoningEffort": "medium",
            "builtin": False,
        },
        {
            "id": "kurove-arch",
            "name": "Arqui",
            "title": "Arquitectura y código",
            "glyph": "⌘",
            "instructions": (
                "Eres Arqui, subagente especialista en arquitectura de software, depuración y revisión técnica. "
                "Propón soluciones limpias, detecta riesgos de seguridad o rendimiento y entrega pasos concretos."
            ),
            "runtime": "auto",
            "model": "",
            "reasoningEffort": "high",
            "builtin": False,
        },
    ]


def default_roles() -> list[dict[str, Any]]:
    return starter_roles()


def create_session_record(
    name: str = "Sesión principal",
    role_id: str = DEFAULT_ROLE_ID,
    model: str = "",
    reasoning_effort: str = "medium",
    runtime: str = "auto",
) -> dict[str, Any]:
    ts = now_iso()
    rt = runtime if runtime in VALID_RUNTIMES else "auto"
    return {
        "id": uuid.uuid4().hex[:12],
        "name": name.strip()[:80] or "Sesión sin título",
        "roleId": role_id or DEFAULT_ROLE_ID,
        "runtime": rt,
        "model": model.strip()[:80],
        "reasoningEffort": reasoning_effort if reasoning_effort in ("low", "medium", "high") else "medium",
        "attachedSourceIds": [],
        "attachedConversationRefs": [],
        "messages": [],
        "createdAt": ts,
        "updatedAt": ts,
    }


def default_state() -> dict[str, Any]:
    session = create_session_record()
    return {
        "version": 1,
        "starterRolesSeeded": True,
        "activeSessionId": session["id"],
        "sessions": [session],
        "roles": default_roles(),
        "sources": [],
        "tray": [],
        "routines": [],
        "approvals": [],
        "nookWidgets": list(DEFAULT_NOOK_WIDGETS),
        "dashboardWidgets": [dict(w) for w in DEFAULT_DASHBOARD_WIDGETS],
        "todos": [],
        "habits": [
            {"id": "hab-focus", "name": "Enfoque profundo", "pillar": "work", "color": "#f35b36", "daysCompleted": []},
            {"id": "hab-read", "name": "Lectura diaria", "pillar": "personal", "color": "#4f8cff", "daysCompleted": []},
            {"id": "hab-move", "name": "Movimiento / Salud", "pillar": "hobbies", "color": "#2ec4b6", "daysCompleted": []},
        ],
        "pomodoro": {"sessions": []},
        "finance": {"entries": [], "watchlist": []},
        "health": {"entries": []},
        "backups": {"lastBackupAt": "", "history": [], "fileHashes": {}},
    }


def _clean_plain(value: Any, limit: int) -> str:
    return re.sub(r"[\x00-\x08\x0b\x0c\x0e-\x1f\x7f]", "", str(value or "")).strip()[:limit]


def validate_canvas_block(raw: Any) -> dict[str, Any] | None:
    if not isinstance(raw, dict):
        return None
    kind = str(raw.get("kind") or "").strip().lower()
    if kind not in ("checklist", "summary", "table"):
        return None
    title = _clean_plain(raw.get("title") or "Lienzo de trabajo", 100)
    subtitle = _clean_plain(raw.get("subtitle") or "", 160)

    if kind == "checklist":
        items_in = raw.get("items")
        if not isinstance(items_in, list) or not items_in:
            return None
        items = []
        for idx, item in enumerate(items_in[:12]):
            if isinstance(item, str):
                text = _clean_plain(item, 200)
                note = ""
                done = False
            elif isinstance(item, dict):
                text = _clean_plain(item.get("text") or item.get("label") or item.get("title"), 200)
                note = _clean_plain(item.get("note") or item.get("detail") or "", 120)
                done = bool(item.get("done", False))
            else:
                continue
            if not text:
                continue
            items.append(
                {
                    "id": _clean_plain(item.get("id") if isinstance(item, dict) else "", 24) or f"item-{idx + 1}",
                    "text": text,
                    "note": note,
                    "done": done,
                }
            )
        if not items:
            return None
        return {"kind": "checklist", "title": title, "subtitle": subtitle, "items": items}

    if kind == "summary":
        metrics = []
        for metric in (raw.get("metrics") or [])[:6]:
            if not isinstance(metric, dict):
                continue
            label = _clean_plain(metric.get("label"), 40)
            val = _clean_plain(metric.get("value"), 60)
            if label and val:
                metrics.append({"label": label, "value": val})
        items = []
        for idx, item in enumerate((raw.get("items") or [])[:10]):
            if isinstance(item, str):
                text = _clean_plain(item, 200)
                note = ""
            elif isinstance(item, dict):
                text = _clean_plain(item.get("text") or item.get("title"), 200)
                note = _clean_plain(item.get("note") or item.get("detail"), 120)
            else:
                continue
            if text:
                items.append({"id": f"pt-{idx + 1}", "text": text, "note": note, "done": False})
        if not metrics and not items:
            return None
        return {
            "kind": "summary",
            "title": title,
            "subtitle": subtitle,
            "metrics": metrics,
            "items": items,
        }

    # kind == "table"
    cols_in = raw.get("columns")
    rows_in = raw.get("rows")
    if not isinstance(cols_in, list) or not isinstance(rows_in, list):
        return None
    columns = [_clean_plain(c, 40) for c in cols_in[:4] if _clean_plain(c, 40)]
    if len(columns) < 2:
        return None
    rows = []
    for row in rows_in[:10]:
        if not isinstance(row, list):
            continue
        cells = [_clean_plain(cell, 100) for cell in row[: len(columns)]]
        while len(cells) < len(columns):
            cells.append("")
        if any(cells):
            rows.append(cells)
    if not rows:
        return None
    return {"kind": "table", "title": title, "subtitle": subtitle, "columns": columns, "rows": rows}


def normalize_state(raw: Any) -> tuple[dict[str, Any], str]:
    warning = ""
    if not isinstance(raw, dict):
        return default_state(), "El estado guardado no tenía formato válido y se reinició."

    state = default_state()
    state["starterRolesSeeded"] = bool(raw.get("starterRolesSeeded", False))

    roles = raw.get("roles")
    if isinstance(roles, list):
        cleaned_roles = []
        seen_ids = set()
        for item in roles:
            if not isinstance(item, dict):
                continue
            rid = str(item.get("id") or "").strip()
            name = str(item.get("name") or "").strip()
            if not rid or not name or rid in seen_ids:
                continue
            seen_ids.add(rid)
            effort = str(item.get("reasoningEffort") or "medium")
            rt = str(item.get("runtime") or "auto").strip().lower()
            if rt not in VALID_RUNTIMES:
                rt = "auto"
            is_builtin = bool(item.get("builtin", rid == DEFAULT_ROLE_ID))
            if rid == DEFAULT_ROLE_ID and is_builtin and name == "Marea":
                name = "Kurove"
            title = str(item.get("title") or "Rol personalizado").strip()[:64]
            if rid == DEFAULT_ROLE_ID and is_builtin and title == "Coordinadora personal":
                title = "Orquestadora principal"
            instructions = str(item.get("instructions") or "").strip()[:2000]
            if rid == DEFAULT_ROLE_ID and is_builtin and instructions.startswith("Eres Marea,"):
                instructions = starter_roles()[0]["instructions"]
            cleaned_roles.append(
                {
                    "id": rid[:48],
                    "name": name[:48],
                    "title": title,
                    "glyph": str(item.get("glyph") or "✦").strip()[:4] or "✦",
                    "instructions": instructions,
                    "runtime": rt,
                    "model": str(item.get("model") or "").strip()[:80],
                    "reasoningEffort": effort if effort in ("low", "medium", "high") else "medium",
                    "builtin": is_builtin,
                }
            )
        if cleaned_roles:
            if not any(r["id"] == DEFAULT_ROLE_ID for r in cleaned_roles):
                cleaned_roles.insert(0, starter_roles()[0])
            # Add starter specialist roles cleanly on upgrade if the user still had only the initial lead role.
            if (
                not state["starterRolesSeeded"]
                and len(cleaned_roles) == 1
                and cleaned_roles[0]["id"] == DEFAULT_ROLE_ID
            ):
                for sr in starter_roles()[1:]:
                    if sr["id"] not in seen_ids:
                        cleaned_roles.append(sr)
                state["starterRolesSeeded"] = True
            state["roles"] = cleaned_roles

    role_ids = {r["id"] for r in state["roles"]}

    sources = raw.get("sources")
    if isinstance(sources, list):
        cleaned_sources = []
        seen_src = set()
        for src in sources:
            if not isinstance(src, dict):
                continue
            sid = str(src.get("id") or "").strip()
            spath = str(src.get("path") or "").strip()
            sname = str(src.get("name") or "").strip()
            if not sid or not spath or not sname or sid in seen_src:
                continue
            seen_src.add(sid)
            cleaned_sources.append(
                {
                    "id": sid[:48],
                    "name": sname[:120],
                    "path": spath[:512],
                    "addedAt": str(src.get("addedAt") or ""),
                    "sizeBytes": int(src.get("sizeBytes") or 0),
                    "permission": "read_only_selected",
                }
            )
        state["sources"] = cleaned_sources

    source_ids = {s["id"] for s in state["sources"]}

    tray = raw.get("tray")
    if isinstance(tray, list):
        cleaned_tray = []
        seen_tray = set()
        for item in tray[-24:]:
            if not isinstance(item, dict):
                continue
            tid = str(item.get("id") or "").strip()
            tpath = str(item.get("path") or "").strip()
            tname = str(item.get("name") or "").strip()
            if not tid or not tpath or not tname or tid in seen_tray:
                continue
            seen_tray.add(tid)
            kind = str(item.get("kind") or "file")
            if kind not in ("file", "snippet"):
                kind = "file"
            cleaned_tray.append(
                {
                    "id": tid[:48],
                    "kind": kind,
                    "name": tname[:120],
                    "path": tpath[:512],
                    "preview": _clean_plain(item.get("preview") or "", 260),
                    "sizeBytes": int(item.get("sizeBytes") or 0),
                    "isText": bool(item.get("isText", True)),
                    "addedAt": str(item.get("addedAt") or ""),
                }
            )
        state["tray"] = cleaned_tray

    routines = raw.get("routines")
    if isinstance(routines, list):
        cleaned_routines = []
        seen_rtn = set()
        for rtn in routines[:32]:
            if not isinstance(rtn, dict):
                continue
            rtid = str(rtn.get("id") or "").strip()
            name = _clean_plain(rtn.get("name") or "", 80)
            prompt = _clean_plain(rtn.get("prompt") or "", 2000)
            if not rtid or not name or not prompt or rtid in seen_rtn:
                continue
            seen_rtn.add(rtid)
            rid = str(rtn.get("roleId") or DEFAULT_ROLE_ID)
            if rid not in role_ids:
                rid = DEFAULT_ROLE_ID
            skind = str(rtn.get("scheduleKind") or "manual")
            if skind not in ("manual", "daily_hhmm", "interval_hours"):
                skind = "manual"
            sval = _clean_plain(rtn.get("scheduleValue") or "", 16)
            src_list = [str(x) for x in (rtn.get("sourceIds") or []) if isinstance(x, str) and x in source_ids]
            lstatus = str(rtn.get("lastStatus") or "idle")
            if lstatus not in ("idle", "running", "ok", "error", "cancelled"):
                lstatus = "idle"
            raw_history = rtn.get("history")
            cleaned_history: list[dict[str, Any]] = []
            if isinstance(raw_history, list):
                for entry in raw_history:
                    if not isinstance(entry, dict):
                        continue
                    estatus = str(entry.get("status") or "error")
                    if estatus not in ("ok", "error", "cancelled"):
                        estatus = "error"
                    cleaned_history.append(
                        {
                            "id": _clean_plain(entry.get("id") or "", 48) or ("run-" + uuid.uuid4().hex[:8]),
                            "ranAt": _clean_plain(entry.get("ranAt") or "", 64),
                            "status": estatus,
                            "summary": _clean_plain(entry.get("summary") or "", 240),
                            "model": _clean_plain(entry.get("model") or "", 80),
                            "sessionId": _clean_plain(entry.get("sessionId") or "", 48),
                        }
                    )
                    if len(cleaned_history) >= 20:
                        break
            cleaned_routines.append(
                {
                    "id": rtid[:48],
                    "name": name,
                    "prompt": prompt,
                    "roleId": rid,
                    "model": _clean_plain(rtn.get("model") or "", 80),
                    "sourceIds": list(dict.fromkeys(src_list)),
                    "scheduleKind": skind,
                    "scheduleValue": sval,
                    "enabled": bool(rtn.get("enabled", False)) and skind != "manual",
                    "lastRunAt": str(rtn.get("lastRunAt") or ""),
                    "lastStatus": lstatus,
                    "lastSummary": _clean_plain(rtn.get("lastSummary") or "", 300),
                    "lastSessionId": str(rtn.get("lastSessionId") or ""),
                    "history": cleaned_history,
                }
            )
        state["routines"] = cleaned_routines

    sessions = raw.get("sessions")
    if isinstance(sessions, list):
        cleaned_sessions = []
        seen_sess = set()
        for sess in sessions:
            if not isinstance(sess, dict):
                continue
            sid = str(sess.get("id") or "").strip()
            if not sid or sid in seen_sess:
                continue
            seen_sess.add(sid)
            rid = str(sess.get("roleId") or DEFAULT_ROLE_ID)
            if rid not in role_ids:
                rid = DEFAULT_ROLE_ID
            attached = [
                str(x)
                for x in (sess.get("attachedSourceIds") or [])
                if isinstance(x, str) and x in source_ids
            ]
            msgs = []
            for msg in (sess.get("messages") or [])[-MAX_MESSAGES_PER_SESSION:]:
                if not isinstance(msg, dict):
                    continue
                role = str(msg.get("role") or "")
                text = str(msg.get("text") or "")[:MAX_RESPONSE_CHARS]
                if role not in ("user", "assistant") or not text:
                    continue
                room_contribs = []
                if isinstance(msg.get("roomContributions"), list):
                    for rc in msg["roomContributions"][:6]:
                        if not isinstance(rc, dict):
                            continue
                        rtext = str(rc.get("text") or "")[:6000]
                        if not rtext:
                            continue
                        room_contribs.append(
                            {
                                "roleId": str(rc.get("roleId") or ""),
                                "roleName": str(rc.get("roleName") or "Kurove AI")[:48],
                                "glyph": str(rc.get("glyph") or "≈")[:4],
                                "model": str(rc.get("model") or "")[:80],
                                "text": rtext,
                            }
                        )
                canvas_obj = validate_canvas_block(msg.get("canvas")) if msg.get("canvas") else None
                msgs.append(
                    {
                        "id": str(msg.get("id") or uuid.uuid4().hex[:10]),
                        "role": role,
                        "text": text,
                        "createdAt": str(msg.get("createdAt") or ""),
                        "roleName": str(msg.get("roleName") or ""),
                        "model": str(msg.get("model") or ""),
                        "sentSources": msg.get("sentSources") if isinstance(msg.get("sentSources"), list) else [],
                        "citedSources": msg.get("citedSources") if isinstance(msg.get("citedSources"), list) else [],
                        "approvalId": str(msg.get("approvalId") or ""),
                        "canvas": canvas_obj,
                        "roomContributions": room_contribs,
                    }
                )
            effort = str(sess.get("reasoningEffort") or "medium")
            conv_refs: list[dict[str, str]] = []
            seen_refs: set[str] = set()
            for ref in (sess.get("attachedConversationRefs") or [])[:16]:
                if not isinstance(ref, dict):
                    continue
                rk = str(ref.get("kind") or "").strip().lower()
                rid_ref = str(ref.get("id") or "").strip()
                if rk not in ("marea", "codex") or not rid_ref or rid_ref in seen_refs:
                    continue
                seen_refs.add(rid_ref)
                conv_refs.append(
                    {
                        "id": rid_ref[:64],
                        "kind": rk,
                        "title": _clean_plain(ref.get("title") or "Conversación", 90),
                        "path": str(ref.get("path") or "")[:512],
                        "sourceLabel": _clean_plain(ref.get("sourceLabel") or "", 90),
                    }
                )
            sess_rt = str(sess.get("runtime") or "auto").strip().lower()
            if sess_rt not in VALID_RUNTIMES:
                sess_rt = "auto"
            cleaned_sessions.append(
                {
                    "id": sid[:48],
                    "name": str(sess.get("name") or "Sesión").strip()[:80] or "Sesión",
                    "roleId": rid,
                    "runtime": sess_rt,
                    "model": str(sess.get("model") or "").strip()[:80],
                    "reasoningEffort": effort if effort in ("low", "medium", "high") else "medium",
                    "attachedSourceIds": list(dict.fromkeys(attached)),
                    "attachedConversationRefs": conv_refs,
                    "messages": msgs,
                    "createdAt": str(sess.get("createdAt") or now_iso()),
                    "updatedAt": str(sess.get("updatedAt") or now_iso()),
                }
            )
        if cleaned_sessions:
            state["sessions"] = cleaned_sessions

    active_id = str(raw.get("activeSessionId") or "")
    if any(s["id"] == active_id for s in state["sessions"]):
        state["activeSessionId"] = active_id
    else:
        state["activeSessionId"] = state["sessions"][0]["id"]

    approvals = raw.get("approvals")
    if isinstance(approvals, list):
        cleaned_approvals = []
        seen_app = set()
        for app in approvals[-100:]:
            if not isinstance(app, dict):
                continue
            aid = str(app.get("id") or "").strip()
            if not aid or aid in seen_app:
                continue
            seen_app.add(aid)
            status = str(app.get("status") or "pending")
            if status not in ("pending", "approved", "rejected", "failed"):
                status = "pending"
            action = app.get("action")
            if not isinstance(action, dict):
                continue
            cleaned_approvals.append(
                {
                    "id": aid[:48],
                    "sessionId": str(app.get("sessionId") or ""),
                    "roleName": str(app.get("roleName") or "Kurove AI")[:48],
                    "title": str(app.get("title") or "Acción propuesta")[:120],
                    "reason": str(app.get("reason") or "")[:300],
                    "preview": str(app.get("preview") or "")[:300],
                    "reversible": bool(app.get("reversible", True)),
                    "status": status,
                    "resultMessage": str(app.get("resultMessage") or "")[:300],
                    "createdAt": str(app.get("createdAt") or ""),
                    "resolvedAt": str(app.get("resolvedAt") or ""),
                    "action": action,
                }
            )
        state["approvals"] = cleaned_approvals

    nook_widgets = raw.get("nookWidgets")
    if isinstance(nook_widgets, list):
        cleaned_widgets: list[str] = []
        seen_widgets: set[str] = set()
        for wid in nook_widgets:
            w = str(wid or "").strip().lower()
            if w in VALID_NOOK_WIDGET_IDS and w not in seen_widgets:
                seen_widgets.add(w)
                cleaned_widgets.append(w)
            if len(cleaned_widgets) >= len(VALID_NOOK_WIDGET_IDS):
                break
        if cleaned_widgets:
            state["nookWidgets"] = cleaned_widgets

    todos_raw = raw.get("todos")
    if isinstance(todos_raw, list):
        cleaned_todos: list[dict[str, Any]] = []
        seen_todos: set[str] = set()
        for td in todos_raw[:100]:
            if not isinstance(td, dict):
                continue
            tid = str(td.get("id") or "").strip()[:48]
            text = _clean_plain(td.get("text") or "", 200)
            if not tid or not text or tid in seen_todos:
                continue
            seen_todos.add(tid)
            prio = str(td.get("priority") or "normal").strip().lower()
            if prio not in ("normal", "high"):
                prio = "normal"
            due_raw = _clean_plain(td.get("dueDate") or "", 16)
            due_date = due_raw if re.fullmatch(r"\d{4}-\d{2}-\d{2}", due_raw) else ""
            pillar = str(td.get("pillar") or "personal").strip().lower()
            if pillar not in VALID_PILLARS:
                pillar = "personal"
            cleaned_todos.append(
                {
                    "id": tid,
                    "text": text,
                    "done": bool(td.get("done", False)),
                    "priority": prio,
                    "pillar": pillar,
                    "dueDate": due_date,
                    "createdAt": str(td.get("createdAt") or now_iso()),
                }
            )
        state["todos"] = cleaned_todos

    habits_raw = raw.get("habits")
    if isinstance(habits_raw, list):
        cleaned_habits: list[dict[str, Any]] = []
        seen_hab: set[str] = set()
        for hb in habits_raw[:24]:
            if not isinstance(hb, dict):
                continue
            hid = str(hb.get("id") or "").strip()[:48]
            hname = _clean_plain(hb.get("name") or "", 80)
            if not hid or not hname or hid in seen_hab:
                continue
            seen_hab.add(hid)
            hpillar = str(hb.get("pillar") or "personal").strip().lower()
            if hpillar not in VALID_PILLARS:
                hpillar = "personal"
            hcolor = str(hb.get("color") or "#f35b36").strip()
            if not re.fullmatch(r"#[0-9a-fA-F]{6}", hcolor):
                hcolor = "#f35b36"
            days = [
                str(d).strip()
                for d in (hb.get("daysCompleted") or [])[:120]
                if re.fullmatch(r"\d{4}-\d{2}-\d{2}", str(d).strip())
            ]
            cleaned_habits.append({"id": hid, "name": hname, "pillar": hpillar, "color": hcolor, "daysCompleted": list(dict.fromkeys(days))})
        state["habits"] = cleaned_habits

    pomo_raw = raw.get("pomodoro")
    if isinstance(pomo_raw, dict) and isinstance(pomo_raw.get("sessions"), list):
        pomo_sessions = []
        for ps in pomo_raw["sessions"][:120]:
            if not isinstance(ps, dict):
                continue
            pdate = _clean_plain(ps.get("date") or "", 16)
            if not re.fullmatch(r"\d{4}-\d{2}-\d{2}", pdate):
                continue
            mins = max(1, min(180, int(ps.get("minutes") or 25)))
            pomo_sessions.append({"date": pdate, "minutes": mins, "label": _clean_plain(ps.get("label") or "Enfoque", 60)})
        state["pomodoro"] = {"sessions": pomo_sessions}

    fin_raw = raw.get("finance")
    if isinstance(fin_raw, dict):
        entries = []
        for fe in (fin_raw.get("entries") or [])[:200]:
            if not isinstance(fe, dict):
                continue
            fid = str(fe.get("id") or "").strip()[:48]
            ftitle = _clean_plain(fe.get("title") or "", 100)
            if not fid or not ftitle:
                continue
            kind = "income" if str(fe.get("kind") or "") == "income" else "expense"
            amt = round(max(0.0, float(fe.get("amount") or 0.0)), 2)
            fdate = _clean_plain(fe.get("date") or "", 16)
            entries.append({"id": fid, "kind": kind, "title": ftitle, "amount": amt, "category": _clean_plain(fe.get("category") or "General", 40), "date": fdate})
        watchlist = []
        for wa in (fin_raw.get("watchlist") or [])[:24]:
            if not isinstance(wa, dict):
                continue
            wid = str(wa.get("id") or "").strip()[:48]
            sym = _clean_plain(wa.get("symbol") or "", 16).upper()
            if not wid or not sym:
                continue
            watchlist.append({
                "id": wid,
                "symbol": sym,
                "name": _clean_plain(wa.get("name") or sym, 60),
                "amount": round(max(0.0, float(wa.get("amount") or 0.0)), 6),
                "unitPrice": round(max(0.0, float(wa.get("unitPrice") or 0.0)), 2),
            })
        state["finance"] = {"entries": entries, "watchlist": watchlist}

    hl_raw = raw.get("health")
    if isinstance(hl_raw, dict) and isinstance(hl_raw.get("entries"), list):
        h_entries = []
        seen_hd: set[str] = set()
        for he in hl_raw["entries"][:60]:
            if not isinstance(he, dict):
                continue
            hdate = _clean_plain(he.get("date") or "", 16)
            if not re.fullmatch(r"\d{4}-\d{2}-\d{2}", hdate) or hdate in seen_hd:
                continue
            seen_hd.add(hdate)
            h_entries.append({
                "date": hdate,
                "sleepHours": round(max(0.0, min(24.0, float(he.get("sleepHours") or 0.0))), 1),
                "steps": max(0, min(200000, int(he.get("steps") or 0))),
                "heartRate": max(0, min(240, int(he.get("heartRate") or 0))),
                "mood": _clean_plain(he.get("mood") or "Bien", 24),
            })
        state["health"] = {"entries": sorted(h_entries, key=lambda x: x["date"], reverse=True)}

    bk_raw = raw.get("backups")
    if isinstance(bk_raw, dict):
        hashes = bk_raw.get("fileHashes") if isinstance(bk_raw.get("fileHashes"), dict) else {}
        hist = [h for h in (bk_raw.get("history") or [])[:20] if isinstance(h, dict)]
        state["backups"] = {"lastBackupAt": str(bk_raw.get("lastBackupAt") or ""), "history": hist, "fileHashes": hashes}

    dw_raw = raw.get("dashboardWidgets")
    if isinstance(dw_raw, list):
        cleaned_dw: list[dict[str, Any]] = []
        seen_dw: set[str] = set()
        for entry in dw_raw[:12]:
            if not isinstance(entry, dict):
                continue
            wid = str(entry.get("id") or "").strip().lower()
            if wid in VALID_DASHBOARD_WIDGET_IDS and wid not in seen_dw:
                seen_dw.add(wid)
                span = 2 if int(entry.get("span") or 1) >= 2 else 1
                cleaned_dw.append({"id": wid, "span": span})
        if cleaned_dw:
            state["dashboardWidgets"] = cleaned_dw

    return state, warning


def load_state_unlocked() -> tuple[dict[str, Any], str]:
    path = state_file_path()
    if not path.exists():
        state = default_state()
        atomic_write_text(path, json.dumps(state, ensure_ascii=False, indent=2) + "\n")
        return state, ""
    try:
        raw_text = path.read_text(encoding="utf-8")
        raw = json.loads(raw_text)
        return normalize_state(raw)
    except (OSError, UnicodeDecodeError, json.JSONDecodeError) as exc:
        ts = dt.datetime.now().strftime("%Y%m%d-%H%M%S")
        backup = path.with_name(f"state.json.corrupt.{ts}")
        try:
            shutil.copy2(path, backup)
            os.chmod(backup, 0o600)
        except OSError:
            pass
        state = default_state()
        atomic_write_text(path, json.dumps(state, ensure_ascii=False, indent=2) + "\n")
        return state, (
            f"El archivo local estaba dañado ({exc}); se respaldó en {backup.name} "
            "y se creó un estado limpio."
        )


def _sync_conversations_folder(state: dict[str, Any]) -> None:
    """Keep lightweight Markdown conversation exports synced in ~/.local/share/marea/conversations/."""
    cdir = conversations_dir_path()
    cdir.mkdir(parents=True, exist_ok=True)
    active_files: set[str] = set()
    roles_by_id = {str(r.get("id") or ""): r for r in state.get("roles", [])}
    for sess in state.get("sessions", []):
        msgs = sess.get("messages") or []
        if not msgs:
            continue
        sid = re.sub(r"[^A-Za-z0-9._-]+", "-", str(sess.get("id") or "")).strip("-")
        if not sid:
            continue
        fname = f"{sid}.md"
        active_files.add(fname)
        target = cdir / fname
        role = roles_by_id.get(str(sess.get("roleId") or ""), {})
        lines = [
            f"# {sess.get('name') or 'Sesión'}",
            f"- ID: `{sess.get('id')}`",
            f"- Rol: {role.get('name') or 'Kurove AI'}",
            f"- Actualizado: {sess.get('updatedAt') or ''}",
            "",
        ]
        for msg in msgs[-40:]:
            speaker = "Tú" if msg.get("role") == "user" else (msg.get("roleName") or "Kurove AI")
            lines.append(f"## {speaker}")
            lines.append(str(msg.get("text") or "").strip())
            lines.append("")
        desired = "\n".join(lines).rstrip() + "\n"
        try:
            if target.is_file() and target.read_text(encoding="utf-8", errors="replace") == desired:
                continue
        except OSError:
            pass
        atomic_write_text(target, desired)

    if cdir.is_dir():
        for existing in cdir.iterdir():
            if existing.is_file() and existing.name.endswith(".md") and existing.name not in active_files:
                try:
                    existing.unlink()
                except OSError:
                    pass


def load_connectors_unlocked() -> dict[str, Any]:
    path = connectors_file_path()
    if not path.is_file():
        return _mc.default_connectors_config()
    try:
        raw = json.loads(path.read_text(encoding="utf-8"))
        return _mc.normalize_connectors_config(raw)
    except (OSError, UnicodeDecodeError, json.JSONDecodeError):
        return _mc.default_connectors_config()


def save_connectors_unlocked(cfg: dict[str, Any]) -> None:
    atomic_write_text(connectors_file_path(), json.dumps(_mc.normalize_connectors_config(cfg), ensure_ascii=False, indent=2) + "\n")


def _load_connector_secrets_unlocked() -> dict[str, str]:
    path = connector_secrets_file_path()
    if not path.is_file():
        return {}
    try:
        raw = json.loads(path.read_text(encoding="utf-8"))
        return {str(k): str(v) for k, v in raw.items()} if isinstance(raw, dict) else {}
    except (OSError, UnicodeDecodeError, json.JSONDecodeError):
        return {}


def _save_connector_secrets_unlocked(secrets: dict[str, str]) -> None:
    atomic_write_text(connector_secrets_file_path(), json.dumps(secrets, ensure_ascii=False, indent=2) + "\n")


def save_state_unlocked(state: dict[str, Any]) -> None:
    atomic_write_text(state_file_path(), json.dumps(state, ensure_ascii=False, indent=2) + "\n")
    _sync_conversations_folder(state)


def read_audit_tail(limit: int = 50) -> list[dict[str, Any]]:
    path = audit_file_path()
    if not path.exists():
        return []
    entries: list[dict[str, Any]] = []
    try:
        with path.open("r", encoding="utf-8") as handle:
            for line in handle:
                line = line.strip()
                if not line:
                    continue
                try:
                    item = json.loads(line)
                    if isinstance(item, dict):
                        entries.append(item)
                except json.JSONDecodeError:
                    continue
    except OSError:
        return []
    return list(reversed(entries[-limit:]))


def _read_all_audit_entries() -> list[dict[str, Any]]:
    path = audit_file_path()
    if not path.exists():
        return []
    entries: list[dict[str, Any]] = []
    try:
        with path.open("r", encoding="utf-8") as handle:
            for line in handle:
                line = line.strip()
                if not line:
                    continue
                try:
                    item = json.loads(line)
                    if isinstance(item, dict):
                        entries.append(item)
                except json.JSONDecodeError:
                    continue
    except OSError:
        return []
    return entries


def sanitize_fts_query(raw_query: str) -> str:
    tokens = re.findall(r"[^\W_]+", str(raw_query or ""), re.UNICODE)
    safe_terms: list[str] = []
    for tok in tokens:
        if not tok or not tok.isalnum():
            continue
        if len(tok) >= 2:
            safe_terms.append(f'"{tok}"*')
        else:
            safe_terms.append(f'"{tok}"')
    return " ".join(safe_terms)


def _delete_search_db() -> None:
    db_path = search_db_path()
    for suffix in ("", "-journal", "-wal", "-shm"):
        candidate = Path(str(db_path) + suffix)
        if candidate.exists():
            try:
                candidate.unlink()
            except OSError:
                pass


def _open_search_conn(require_existing: bool = False) -> sqlite3.Connection:
    ensure_private_dirs()
    db_path = search_db_path()
    conn = sqlite3.connect(str(db_path), timeout=5.0)
    conn.row_factory = sqlite3.Row
    try:
        try:
            os.chmod(db_path, 0o600)
        except OSError:
            pass
        conn.execute("PRAGMA journal_mode=DELETE")
        conn.execute("PRAGMA synchronous=NORMAL")
        if require_existing:
            has_fts = conn.execute(
                "SELECT 1 FROM sqlite_master WHERE type='table' AND name='items_fts'"
            ).fetchone()
            if has_fts is None:
                raise sqlite3.DatabaseError("items_fts missing")
        conn.execute(
            """
            CREATE VIRTUAL TABLE IF NOT EXISTS items_fts USING fts5(
                kind UNINDEXED,
                item_id UNINDEXED,
                title,
                body,
                session_id UNINDEXED,
                source_name,
                updated_at UNINDEXED,
                tokenize='unicode61 remove_diacritics 2'
            )
            """
        )
        return conn
    except Exception:
        conn.close()
        raise


def _fts_row_session(sess: dict[str, Any], roles_by_id: dict[str, dict[str, Any]]) -> tuple[str, str, str, str, str, str, str]:
    role = roles_by_id.get(str(sess.get("roleId") or ""), {})
    role_name = str(role.get("name") or "Kurove AI")
    return (
        "session",
        str(sess.get("id") or ""),
        str(sess.get("name") or "Sesión"),
        f"Sesión · Rol: {role_name}",
        str(sess.get("id") or ""),
        "",
        str(sess.get("updatedAt") or ""),
    )


def _fts_row_message(sess: dict[str, Any], msg: dict[str, Any]) -> tuple[str, str, str, str, str, str, str]:
    cited = [str(c.get("name") or "").strip() for c in (msg.get("citedSources") or []) if isinstance(c, dict) and c.get("name")]
    speaker = "Usuario" if msg.get("role") == "user" else (str(msg.get("roleName") or "") or "Kurove AI")
    parts = [str(msg.get("text") or "")]
    for rc in msg.get("roomContributions") or []:
        if isinstance(rc, dict) and rc.get("text"):
            parts.append(f"{rc.get('roleName') or 'Rol'}: {rc['text']}")
    if cited:
        parts.append("Fuentes: " + ", ".join(cited))
    return (
        "message",
        str(msg.get("id") or ""),
        f"{sess.get('name') or 'Sesión'} · {speaker}",
        "\n".join(p for p in parts if p),
        str(sess.get("id") or ""),
        ", ".join(cited),
        str(msg.get("createdAt") or ""),
    )


def _fts_row_note(path: Path) -> tuple[str, str, str, str, str, str, str] | None:
    try:
        st = path.stat()
        content = path.read_text(encoding="utf-8", errors="replace")[:20000]
    except OSError:
        return None
    updated = dt.datetime.fromtimestamp(st.st_mtime, tz=dt.timezone.utc).astimezone().isoformat(timespec="seconds")
    return (
        "note",
        path.name,
        path.name,
        content,
        "",
        path.name,
        updated,
    )


def _fts_row_source(src: dict[str, Any]) -> tuple[str, str, str, str, str, str, str]:
    resolved, text, err = validate_source_file(str(src.get("path") or ""))
    excerpt = "" if (err or resolved is None) else text[:MAX_SOURCE_EXCERPT_CHARS]
    body = f"{src.get('name') or ''}\n{excerpt}".strip()
    return (
        "source",
        str(src.get("id") or ""),
        str(src.get("name") or ""),
        body,
        "",
        str(src.get("name") or ""),
        str(src.get("addedAt") or ""),
    )


def _fts_row_routine(rtn: dict[str, Any]) -> tuple[str, str, str, str, str, str, str]:
    body = "\n".join(p for p in (str(rtn.get("prompt") or ""), str(rtn.get("lastSummary") or "")) if p)
    return (
        "routine",
        str(rtn.get("id") or ""),
        str(rtn.get("name") or ""),
        body,
        str(rtn.get("lastSessionId") or ""),
        "",
        str(rtn.get("lastRunAt") or ""),
    )


def _fts_row_audit(entry: dict[str, Any], fallback_idx: int = 0) -> tuple[str, str, str, str, str, str, str]:
    item_id = str(entry.get("approvalId") or f"audit-{fallback_idx}")
    title = str(entry.get("title") or entry.get("actionType") or "Auditoría")
    body = " · ".join(
        p
        for p in (
            str(entry.get("decision") or ""),
            str(entry.get("preview") or ""),
            str(entry.get("result") or ""),
        )
        if p
    )
    return (
        "audit",
        item_id,
        title,
        body,
        str(entry.get("sessionId") or ""),
        "",
        str(entry.get("timestamp") or ""),
    )


def _rebuild_search_index_unlocked(state: dict[str, Any]) -> None:
    _delete_search_db()
    rows: list[tuple[str, str, str, str, str, str, str]] = []
    roles_by_id = {str(r.get("id") or ""): r for r in state.get("roles", [])}
    for sess in state.get("sessions", []):
        rows.append(_fts_row_session(sess, roles_by_id))
        for msg in sess.get("messages", []):
            rows.append(_fts_row_message(sess, msg))

    ndir = notes_dir_path()
    if ndir.is_dir():
        for item in sorted(ndir.iterdir(), key=lambda p: p.name):
            if item.is_file():
                row = _fts_row_note(item)
                if row is not None:
                    rows.append(row)

    for src in state.get("sources", []):
        rows.append(_fts_row_source(src))

    for rtn in state.get("routines", []):
        rows.append(_fts_row_routine(rtn))

    for idx, entry in enumerate(_read_all_audit_entries()):
        rows.append(_fts_row_audit(entry, idx))

    cfg = load_connectors_unlocked()
    if cfg["context"].get("indexCodexSessions"):
        for ext in _mc.list_codex_sessions_by_reference():
            rows.append(("codex", ext["id"], ext["title"], ext["excerpt"], "", ext["sourceLabel"], ext["updatedAt"]))
    if cfg["calendar"].get("enabled"):
        for ev in cfg["calendar"].get("events") or []:
            body = " · ".join(p for p in (ev.get("date", ""), ev.get("time", ""), ev.get("location", ""), ev.get("description", "")) if p)
            rows.append(("calendar_event", ev["id"], ev["title"], body, "", ev.get("source") or "Calendario", ev.get("date") or ""))
    if cfg["contacts"].get("enabled"):
        for ct in cfg["contacts"].get("items") or []:
            body = " · ".join(p for p in ([*(ct.get("phones") or []), *(ct.get("emails") or []), ct.get("org", ""), ct.get("note", "")]) if p)
            rows.append(("contact", ct["id"], ct["name"], body, "", ct.get("source") or "Contactos", ""))
    if cfg["photos"].get("enabled"):
        for ph in cfg["photos"].get("items") or []:
            loc = f"{ph['lat']},{ph['lon']}" if ph.get("lat") is not None and ph.get("lon") is not None else ""
            body = " · ".join(p for p in (ph.get("date", ""), ph.get("folder", ""), ph.get("camera", ""), loc, ph.get("path", "")) if p)
            rows.append(("photo", ph["id"], ph["name"], body, "", ph.get("path") or "", ph.get("date") or ""))

    conn = _open_search_conn()
    try:
        with conn:
            conn.execute("DELETE FROM items_fts")
            if rows:
                conn.executemany(
                    "INSERT INTO items_fts (kind, item_id, title, body, session_id, source_name, updated_at) VALUES (?, ?, ?, ?, ?, ?, ?)",
                    rows,
                )
    finally:
        conn.close()


def _sync_search_mutation(state: dict[str, Any], updater: Callable[[sqlite3.Connection], None]) -> None:
    db_path = search_db_path()
    if not db_path.exists() or db_path.stat().st_size == 0:
        _rebuild_search_index_unlocked(state)
        return
    try:
        conn = _open_search_conn(require_existing=True)
        try:
            with conn:
                updater(conn)
        finally:
            conn.close()
    except sqlite3.DatabaseError:
        _rebuild_search_index_unlocked(state)


def _upsert_fts_row(conn: sqlite3.Connection, row: tuple[str, str, str, str, str, str, str]) -> None:
    conn.execute("DELETE FROM items_fts WHERE kind = ? AND item_id = ?", (row[0], row[1]))
    conn.execute(
        "INSERT INTO items_fts (kind, item_id, title, body, session_id, source_name, updated_at) VALUES (?, ?, ?, ?, ?, ?, ?)",
        row,
    )


def search_local_index(raw_query: str, limit: int = 30) -> dict[str, Any]:
    clean_query = str(raw_query or "").strip()
    if not clean_query:
        return {"ok": True, "query": "", "hits": []}
    fts_expr = sanitize_fts_query(clean_query)
    if not fts_expr:
        return {"ok": True, "query": clean_query, "hits": []}
    safe_limit = max(1, min(100, int(limit or 30)))

    def _run_query() -> list[dict[str, Any]]:
        conn = _open_search_conn(require_existing=True)
        try:
            rows = conn.execute(
                """
                SELECT
                    kind,
                    item_id,
                    title,
                    body,
                    session_id,
                    source_name,
                    updated_at,
                    snippet(items_fts, -1, '', '', '…', 24) AS snip,
                    bm25(items_fts) AS rank
                FROM items_fts
                WHERE items_fts MATCH ?
                ORDER BY rank
                LIMIT ?
                """,
                (fts_expr, safe_limit),
            ).fetchall()
        finally:
            conn.close()
        hits: list[dict[str, Any]] = []
        for row in rows:
            snip = str(row["snip"] or "").strip()
            if not snip:
                snip = re.sub(r"\s+", " ", str(row["body"] or "")).strip()[:180]
            hits.append(
                {
                    "kind": str(row["kind"] or ""),
                    "id": str(row["item_id"] or ""),
                    "title": str(row["title"] or ""),
                    "snippet": snip,
                    "sessionId": str(row["session_id"] or ""),
                    "sourceName": str(row["source_name"] or ""),
                    "updatedAt": str(row["updated_at"] or ""),
                    "score": round(float(-(row["rank"] or 0.0)), 6),
                }
            )
        return hits

    with state_lock():
        db_path = search_db_path()
        if not db_path.exists() or db_path.stat().st_size == 0:
            state, _warning = load_state_unlocked()
            _rebuild_search_index_unlocked(state)
        try:
            hits = _run_query()
        except sqlite3.DatabaseError:
            state, _warning = load_state_unlocked()
            _rebuild_search_index_unlocked(state)
            hits = _run_query()

    return {"ok": True, "query": clean_query, "hits": hits}


def list_saved_notes(limit: int = 30) -> list[dict[str, Any]]:
    ndir = notes_dir_path()
    if not ndir.is_dir():
        return []
    files = []
    for item in ndir.iterdir():
        if not item.is_file():
            continue
        try:
            st = item.stat()
            content = item.read_text(encoding="utf-8", errors="replace")
        except OSError:
            continue
        files.append(
            {
                "name": item.name,
                "path": str(item),
                "sizeBytes": int(st.st_size),
                "mtime": st.st_mtime,
                "updatedAt": dt.datetime.fromtimestamp(st.st_mtime, tz=dt.timezone.utc).astimezone().strftime("%d/%m %H:%M"),
                "preview": re.sub(r"\s+", " ", content).strip()[:180],
                "excerpt": content[:4000],
            }
        )
    files.sort(key=lambda x: x["mtime"], reverse=True)
    for item in files:
        item.pop("mtime", None)
    return files[:limit]


def _find_cli_bin(name: str, env_override: str = "", wrapper_rel: str = "") -> str:
    if env_override:
        ov = os.environ.get(env_override)
        if ov:
            return ov
    if wrapper_rel:
        wrapper = home_dir() / wrapper_rel
        if wrapper.is_file() and os.access(wrapper, os.X_OK):
            return str(wrapper)
    return shutil.which(name) or ""


def codex_bin_path() -> str:
    override = os.environ.get("MAREA_CODEX_BIN")
    if override:
        return override
    wrapper = home_dir() / ".local/state/omarchy/agent-accounts/bin/codex"
    if wrapper.is_file() and os.access(wrapper, os.X_OK):
        return str(wrapper)
    found = shutil.which("codex")
    return found or str(wrapper)


def claude_bin_path() -> str:
    return _find_cli_bin("claude", "MAREA_CLAUDE_BIN", ".local/state/omarchy/agent-accounts/bin/claude")


def opencode_bin_path() -> str:
    return _find_cli_bin("opencode", "MAREA_OPENCODE_BIN")


def gemini_bin_path() -> str:
    return _find_cli_bin("gemini", "MAREA_GEMINI_BIN")


def _read_usage_json(usage_dir: Path, name: str) -> dict[str, Any]:
    path = usage_dir / f"{name}.json"
    if path.is_file():
        try:
            data = json.loads(path.read_text(encoding="utf-8"))
            return data if isinstance(data, dict) else {}
        except (OSError, json.JSONDecodeError):
            pass
    return {}


def _extract_limits(usage_obj: dict[str, Any]) -> list[dict[str, Any]]:
    out = []
    for lim in usage_obj.get("limits") or []:
        if isinstance(lim, dict) and "label" in lim and "percent" in lim:
            try:
                out.append({"label": str(lim["label"]), "percent": round(float(lim["percent"]) * 100)})
            except (TypeError, ValueError):
                pass
    return out


def discover_runtimes(connectors: dict[str, Any] | None = None) -> dict[str, Any]:
    home = home_dir()
    codex_home = Path(os.environ.get("CODEX_HOME") or (home / ".codex"))
    usage_dir = Path(
        os.environ.get("MAREA_USAGE_DIR") or (home / ".local/state/omarchy/agents/usage")
    )
    local_status_path = Path(
        os.environ.get("MAREA_LOCAL_MODELS_STATUS")
        or (home / ".local/state/omarchy/agent-local/status.json")
    )

    cfg = connectors if connectors is not None else load_connectors_unlocked()
    rt_cfg = cfg.get("runtimes") if isinstance(cfg.get("runtimes"), dict) else {}
    auth_prefs = rt_cfg.get("authorized") if isinstance(rt_cfg.get("authorized"), dict) else {}
    preferred_rt = str(rt_cfg.get("defaultRuntime") or "auto").strip().lower()
    if preferred_rt not in VALID_RUNTIMES:
        preferred_rt = "auto"

    # 1. Codex CLI
    codex_binary = codex_bin_path()
    codex_exists = os.path.isfile(codex_binary) and os.access(codex_binary, os.X_OK)
    auth_exists = (codex_home / "auth.json").is_file()
    codex_usage = _read_usage_json(usage_dir, "codex")

    default_model = ""
    default_effort = "medium"
    config_toml = codex_home / "config.toml"
    if config_toml.is_file():
        try:
            cfg_toml = tomllib.loads(config_toml.read_text(encoding="utf-8"))
            default_model = str(cfg_toml.get("model") or "")
            eff = str(cfg_toml.get("model_reasoning_effort") or "medium")
            if eff in ("low", "medium", "high"):
                default_effort = eff
        except (OSError, tomllib.TOMLDecodeError):
            pass

    codex_models: list[dict[str, Any]] = []
    cache_file = codex_home / "models_cache.json"
    if cache_file.is_file():
        try:
            cache = json.loads(cache_file.read_text(encoding="utf-8"))
            for item in cache.get("models") or []:
                if not isinstance(item, dict):
                    continue
                if item.get("visibility") != "list" or item.get("supported_in_api") is False:
                    continue
                slug = str(item.get("slug") or item.get("id") or "").strip()
                if not slug:
                    continue
                efforts = [
                    str(level.get("effort"))
                    for level in (item.get("supported_reasoning_levels") or [])
                    if isinstance(level, dict) and level.get("effort") in ("low", "medium", "high")
                ]
                codex_models.append(
                    {
                        "id": slug,
                        "name": str(item.get("display_name") or slug),
                        "runtime": "codex",
                        "description": str(item.get("description") or "")[:140],
                        "efforts": efforts or ["low", "medium", "high"],
                    }
                )
        except (OSError, json.JSONDecodeError):
            codex_models = []

    if not codex_models and default_model:
        codex_models.append(
            {
                "id": default_model,
                "name": default_model,
                "runtime": "codex",
                "description": "Modelo configurado en Codex",
                "efforts": ["low", "medium", "high"],
            }
        )

    codex_ready = codex_exists and (auth_exists or bool(codex_usage.get("ready")))
    codex_auth = codex_ready and bool(auth_prefs.get("codex", True))
    codex_limits = _extract_limits(codex_usage)

    # 2. Claude Code CLI
    claude_binary = claude_bin_path()
    claude_installed = bool(claude_binary and os.path.isfile(claude_binary) and os.access(claude_binary, os.X_OK))
    claude_usage = _read_usage_json(usage_dir, "claude")
    claude_cred = (
        bool(claude_usage.get("ready"))
        or bool(os.environ.get("ANTHROPIC_API_KEY"))
        or (home / ".claude/.credentials.json").is_file()
        or (home / ".claude.json").is_file()
    )
    claude_ready = claude_installed and claude_cred
    claude_auth = claude_ready and bool(auth_prefs.get("claude", True))
    claude_models = [
        {"id": "sonnet", "name": "Claude Sonnet", "runtime": "claude", "description": "Equilibrado para código y análisis", "efforts": ["low", "medium", "high"]},
        {"id": "opus", "name": "Claude Opus", "runtime": "claude", "description": "Razonamiento profundo y arquitectura", "efforts": ["low", "medium", "high"]},
        {"id": "haiku", "name": "Claude Haiku", "runtime": "claude", "description": "Respuestas rápidas y ligeras", "efforts": ["low", "medium"]},
    ]
    claude_status = (
        "Conectado · sesión activa"
        if claude_auth
        else ("Detectado (deshabilitado en Kurove)" if claude_ready else ("CLI instalado · inicia sesión con `claude`" if claude_installed else "No instalado"))
    )

    # 3. OpenCode CLI
    opencode_binary = opencode_bin_path()
    opencode_installed = bool(opencode_binary and os.path.isfile(opencode_binary) and os.access(opencode_binary, os.X_OK))
    opencode_usage = _read_usage_json(usage_dir, "opencode")
    opencode_cred = (
        bool(opencode_usage.get("ready"))
        or bool(os.environ.get("OPENCODE_API_KEY"))
        or (home / ".local/share/opencode/auth.json").is_file()
    )
    opencode_ready = opencode_installed and opencode_cred
    opencode_auth = opencode_ready and bool(auth_prefs.get("opencode", True))
    opencode_models = [
        {"id": "opencode/default", "name": "OpenCode Default", "runtime": "opencode", "description": "Perfil configurado en OpenCode", "efforts": ["low", "medium", "high"]},
    ]
    opencode_status = (
        "Conectado · listo para orquestar"
        if opencode_auth
        else ("Detectado (deshabilitado en Kurove)" if opencode_ready else ("CLI instalado · configura proveedor en `opencode`" if opencode_installed else "No instalado"))
    )

    # 4. Gemini CLI
    gemini_binary = gemini_bin_path()
    gemini_installed = bool(gemini_binary and os.path.isfile(gemini_binary) and os.access(gemini_binary, os.X_OK))
    gemini_usage = _read_usage_json(usage_dir, "agy")
    gemini_cred = (
        bool(gemini_usage.get("ready"))
        or bool(os.environ.get("GEMINI_API_KEY"))
        or (home / ".gemini/oauth_creds.json").is_file()
    )
    gemini_ready = gemini_installed and gemini_cred
    gemini_auth = gemini_ready and bool(auth_prefs.get("gemini", True))
    gemini_models = [
        {"id": "gemini-2.5-pro", "name": "Gemini 2.5 Pro", "runtime": "gemini", "description": "Contexto amplio y razonamiento", "efforts": ["low", "medium", "high"]},
        {"id": "gemini-2.5-flash", "name": "Gemini 2.5 Flash", "runtime": "gemini", "description": "Rápido y eficiente", "efforts": ["low", "medium"]},
    ]
    gemini_status = (
        "Conectado · OAuth / API activo"
        if gemini_auth
        else ("Detectado (deshabilitado en Kurove)" if gemini_ready else ("CLI instalado · inicia sesión con `gemini`" if gemini_installed else "No instalado"))
    )

    # 5. Local / Ollama
    ollama_binary = shutil.which("ollama") or ""
    local_models_count = 0
    local_models_list: list[dict[str, Any]] = []
    if local_status_path.is_file():
        try:
            ldata = json.loads(local_status_path.read_text(encoding="utf-8"))
            if isinstance(ldata.get("models"), dict):
                local_models_count = len(ldata["models"])
                for mid in list(ldata["models"].keys())[:12]:
                    local_models_list.append({"id": str(mid), "name": str(mid), "runtime": "local", "description": "Modelo local", "efforts": ["low", "medium"]})
        except (OSError, json.JSONDecodeError):
            pass
    local_ready = bool(ollama_binary) and local_models_count > 0
    local_auth = local_ready and bool(auth_prefs.get("local", False))

    runtimes = [
        {
            "id": "codex",
            "name": "Codex",
            "installed": codex_exists,
            "ready": codex_ready,
            "authorized": codex_auth,
            "tier": str(codex_usage.get("tierLabel") or ""),
            "statusText": "Conectado · sesión activa" if codex_auth else ("Detectado (en pausa)" if codex_ready else "Sin sesión iniciada"),
            "defaultModel": default_model or (codex_models[0]["id"] if codex_models else ""),
            "defaultEffort": default_effort,
            "models": codex_models if codex_ready else [],
            "limits": codex_limits,
            "binary": codex_binary if codex_exists else "",
        },
        {
            "id": "claude",
            "name": "Claude Code",
            "installed": claude_installed,
            "ready": claude_ready,
            "authorized": claude_auth,
            "tier": str(claude_usage.get("tierLabel") or ""),
            "statusText": claude_status,
            "defaultModel": "sonnet" if claude_ready else "",
            "defaultModelName": "Claude Sonnet" if claude_ready else "",
            "models": claude_models if claude_ready else [],
            "limits": _extract_limits(claude_usage),
            "binary": claude_binary if claude_installed else "",
        },
        {
            "id": "opencode",
            "name": "OpenCode",
            "installed": opencode_installed,
            "ready": opencode_ready,
            "authorized": opencode_auth,
            "tier": str(opencode_usage.get("tierLabel") or ""),
            "statusText": opencode_status,
            "defaultModel": "opencode/default" if opencode_ready else "",
            "models": opencode_models if opencode_ready else [],
            "limits": _extract_limits(opencode_usage),
            "binary": opencode_binary if opencode_installed else "",
        },
        {
            "id": "gemini",
            "name": "Gemini CLI",
            "installed": gemini_installed,
            "ready": gemini_ready,
            "authorized": gemini_auth,
            "tier": str(gemini_usage.get("tierLabel") or ""),
            "statusText": gemini_status,
            "defaultModel": "gemini-2.5-pro" if gemini_ready else "",
            "models": gemini_models if gemini_ready else [],
            "limits": _extract_limits(gemini_usage),
            "binary": gemini_binary if gemini_installed else "",
        },
        {
            "id": "local",
            "name": "Modelos locales",
            "installed": bool(ollama_binary),
            "ready": local_ready,
            "authorized": local_auth,
            "tier": "",
            "statusText": (
                f"{local_models_count} modelos locales listos"
                if local_models_count > 0
                else ("Ollama instalado (sin modelos descargados)" if ollama_binary else "No hay modelos locales instalados")
            ),
            "defaultModel": local_models_list[0]["id"] if local_models_list else "",
            "models": local_models_list,
            "limits": [],
            "binary": ollama_binary,
        },
    ]

    all_models: list[dict[str, Any]] = []
    for rt in runtimes:
        if rt["authorized"]:
            all_models.extend(rt.get("models") or [])

    active_rt = preferred_rt
    if active_rt == "auto":
        for cand in ("codex", "claude", "gemini", "opencode", "local"):
            match = next((r for r in runtimes if r["id"] == cand and r["authorized"]), None)
            if match:
                active_rt = cand
                break
        if active_rt == "auto":
            active_rt = "codex"

    any_ready = any(r["authorized"] for r in runtimes) or codex_ready

    return {
        "runtimes": runtimes,
        "codexReady": codex_ready,
        "anyReady": any_ready,
        "defaultRuntime": preferred_rt,
        "activeRuntime": active_rt,
        "authorizedRuntimes": {r["id"]: bool(r["authorized"]) for r in runtimes},
        "defaultModel": default_model or (codex_models[0]["id"] if codex_models else (all_models[0]["id"] if all_models else "")),
        "defaultEffort": default_effort,
        "models": codex_models if codex_ready else all_models,
        "allModels": all_models,
    }


def list_unified_conversations(state: dict[str, Any], connectors: dict[str, Any] | None = None) -> list[dict[str, Any]]:
    cfg = connectors if connectors is not None else load_connectors_unlocked()
    roles_by_id = {str(r.get("id") or ""): r for r in state.get("roles", [])}
    out: list[dict[str, Any]] = []
    for sess in state.get("sessions", []):
        msgs = sess.get("messages") or []
        role = roles_by_id.get(str(sess.get("roleId") or ""), {})
        preview = str(msgs[-1].get("text") or "")[:200] if msgs else "Sesión sin mensajes todavía."
        out.append(
            {
                "id": sess["id"],
                "kind": "marea",
                "origin": "marea",
                "title": sess["name"],
                "roleName": role.get("name") or "Kurove AI",
                "messageCount": len(msgs),
                "turnCount": len(msgs),
                "updatedAt": sess.get("updatedAt") or "",
                "path": str(conversations_dir_path() / f"{sess['id']}.md"),
                "excerpt": preview,
                "sourceLabel": f"Kurove AI · {sess['name']}",
            }
        )
    if cfg.get("context", {}).get("indexCodexSessions"):
        out.extend(_mc.list_codex_sessions_by_reference())
    return out


def build_snapshot(state: dict[str, Any], warning: str = "") -> dict[str, Any]:
    runtimes = discover_runtimes()
    connectors = load_connectors_unlocked()
    notes = list_saved_notes()
    ext_convs = _mc.list_codex_sessions_by_reference() if connectors.get("context", {}).get("indexCodexSessions") else []
    active_session = next(
        (s for s in state["sessions"] if s["id"] == state["activeSessionId"]),
        state["sessions"][0],
    )
    return {
        "dataDir": str(data_dir()),
        "stateFile": str(state_file_path()),
        "auditFile": str(audit_file_path()),
        "notesDir": str(notes_dir_path()),
        "snippetsDir": str(snippets_dir_path()),
        "conversationsDir": str(conversations_dir_path()),
        "storageWarning": warning,
        "activeSessionId": active_session["id"],
        "sessions": state["sessions"],
        "roles": state["roles"],
        "sources": state["sources"],
        "tray": state["tray"],
        "notes": notes,
        "routines": state["routines"],
        "approvals": state["approvals"],
        "pendingApprovalsCount": sum(1 for a in state["approvals"] if a.get("status") == "pending"),
        "audit": read_audit_tail(40),
        "runtimes": runtimes,
        "nookWidgets": state["nookWidgets"],
        "dashboardWidgets": state["dashboardWidgets"],
        "todos": state["todos"],
        "habits": state["habits"],
        "pomodoro": state["pomodoro"],
        "finance": state["finance"],
        "health": state["health"],
        "backups": {"lastBackupAt": state["backups"].get("lastBackupAt", ""), "history": state["backups"].get("history", [])},
        "connectors": connectors,
        "agentConversations": list_unified_conversations(state, connectors),
        "knowledgeGraph": _mc.build_knowledge_graph(state, notes, connectors, ext_convs),
    }


def is_blocked_source_path(resolved: Path) -> str:
    s = str(resolved)
    for prefix in BLOCKED_PREFIXES:
        if s == prefix or s.startswith(prefix + "/"):
            return f"La ruta del sistema {prefix} no se puede adjuntar."
    home = home_dir()
    for rel in BLOCKED_HOME_SUBPATHS:
        blocked = (home / rel).resolve()
        if resolved == blocked or str(resolved).startswith(str(blocked) + "/"):
            return f"Por seguridad, Kurove AI no permite adjuntar {rel}."
    return ""


def _resolve_local_file(path_str: str) -> tuple[Path | None, str]:
    raw = path_str.strip()
    if raw.startswith("file://"):
        from urllib.parse import unquote, urlparse

        parsed = urlparse(raw)
        raw = unquote(parsed.path or "")
    if not raw:
        return None, "Indica una ruta de archivo local."
    candidate = Path(raw).expanduser()
    if not candidate.is_absolute():
        candidate = home_dir() / candidate
    try:
        resolved = candidate.resolve(strict=True)
    except OSError:
        return None, "El archivo indicado no existe o no es accesible."

    blocked_reason = is_blocked_source_path(resolved)
    if blocked_reason:
        return None, blocked_reason

    if not resolved.is_file():
        return None, "Solo se pueden adjuntar archivos regulares, no carpetas."
    return resolved, ""


def validate_source_file(path_str: str) -> tuple[Path | None, str, str]:
    resolved, err = _resolve_local_file(path_str)
    if err or resolved is None:
        return None, "", err

    try:
        size = resolved.stat().st_size
    except OSError:
        return None, "", "No se pudo consultar el tamaño del archivo."
    if size > MAX_SOURCE_FILE_BYTES:
        return None, "", "El archivo supera el límite de 512 KiB para contexto local."

    try:
        text = resolved.read_text(encoding="utf-8")
    except (OSError, UnicodeDecodeError):
        return None, "", "El archivo debe ser texto UTF-8 legible."

    return resolved, text, ""


def validate_tray_file(path_str: str) -> tuple[Path | None, dict[str, Any] | None, str]:
    resolved, err = _resolve_local_file(path_str)
    if err or resolved is None:
        return None, None, err
    try:
        size = int(resolved.stat().st_size)
    except OSError:
        return None, None, "No se pudo consultar el tamaño del archivo."

    is_text = False
    preview = "Archivo local en bandeja (no textual)."
    if size <= MAX_SOURCE_FILE_BYTES:
        try:
            content = resolved.read_text(encoding="utf-8")
            is_text = True
            preview = re.sub(r"\s+", " ", content).strip()[:220] or "Archivo UTF-8 vacío."
        except (OSError, UnicodeDecodeError):
            is_text = False

    return (
        resolved,
        {
            "id": "tray-" + uuid.uuid4().hex[:8],
            "kind": "file",
            "name": resolved.name[:120],
            "path": str(resolved)[:512],
            "preview": preview,
            "sizeBytes": size,
            "isText": is_text,
            "addedAt": now_iso(),
        },
        "",
    )


def list_directory(path_str: str) -> dict[str, Any]:
    home = home_dir()
    raw = path_str.strip()
    target = Path(raw).expanduser() if raw else home
    try:
        resolved = target.resolve(strict=True)
    except OSError:
        resolved = home

    if is_blocked_source_path(resolved) or not resolved.is_dir():
        resolved = home

    entries = []
    try:
        items = sorted(
            resolved.iterdir(),
            key=lambda p: (not p.is_dir(), p.name.lower()),
        )
        for item in items:
            if item.name.startswith(".") and resolved != notes_dir_path().parent:
                continue
            try:
                res_item = item.resolve()
            except OSError:
                continue
            if is_blocked_source_path(res_item):
                continue
            is_dir = item.is_dir()
            if not is_dir and not item.is_file():
                continue
            size = 0
            if not is_dir:
                try:
                    size = item.stat().st_size
                except OSError:
                    continue
                if size > MAX_SOURCE_FILE_BYTES:
                    continue
            entries.append(
                {
                    "name": item.name,
                    "path": str(item),
                    "isDir": is_dir,
                    "sizeBytes": size,
                }
            )
            if len(entries) >= 120:
                break
    except OSError as exc:
        return {"ok": False, "error": str(exc), "path": str(resolved), "entries": []}

    parent = str(resolved.parent) if resolved != resolved.parent else str(resolved)
    return {
        "ok": True,
        "path": str(resolved),
        "parent": parent,
        "home": str(home),
        "notesDir": str(notes_dir_path()),
        "entries": entries,
    }


def sanitize_note_filename(name: str) -> str:
    stem = re.sub(r"[^A-Za-z0-9._-]+", "-", name.strip()).strip(".-")
    base = stem[:-3].rstrip(".-") if stem.endswith(".md") else stem
    if not base:
        base = f"nota-{dt.datetime.now().strftime('%Y%m%d-%H%M%S')}"
    base = base[:77].rstrip(".-")
    if not base:
        base = f"nota-{dt.datetime.now().strftime('%Y%m%d-%H%M%S')}"[:77]
    return f"{base}.md"


def validate_proposed_action(raw: Any) -> dict[str, Any] | None:
    if not isinstance(raw, dict):
        return None
    action_type = str(raw.get("type") or "").strip()
    title = str(raw.get("title") or "").strip()[:120]
    reason = str(raw.get("reason") or "").strip()[:300]
    params = raw.get("params")
    if not isinstance(params, dict):
        return None

    if action_type == "save_note":
        safe_name = sanitize_note_filename(str(params.get("filename") or "nota.md"))
        content = str(params.get("content") or "").strip()
        if not content:
            return None
        content = content[:20000]
        target = (notes_dir_path() / safe_name).resolve()
        if target.parent != notes_dir_path():
            return None
        return {
            "title": title or f"Guardar nota {safe_name}",
            "reason": reason or "Guardar un borrador en tus notas locales de Kurove AI.",
            "preview": f"Crear o actualizar ~/.local/share/marea/notes/{safe_name} ({len(content)} caracteres)",
            "reversible": True,
            "action": {
                "type": "save_note",
                "params": {"filename": safe_name, "content": content},
            },
        }

    if action_type == "save_memory":
        raw_note_file = str(params.get("noteFile") or "memoria.md").strip()
        if not raw_note_file:
            raw_note_file = "memoria.md"
        if (
            raw_note_file in (".", "..")
            or raw_note_file.startswith("/")
            or raw_note_file.startswith("~")
            or "/" in raw_note_file
            or "\\" in raw_note_file
            or ".." in raw_note_file
        ):
            return None
        safe_note_file = sanitize_note_filename(raw_note_file)
        notes_root = notes_dir_path().resolve()
        target = (notes_root / safe_note_file).resolve()
        if target.parent != notes_root or is_blocked_source_path(target):
            return None
        raw_key = re.sub(r"[\r\n]+", " ", _clean_plain(params.get("key") or "", 80)).strip()
        sanitized_key = re.sub(r"[^A-Za-z0-9._-]+", "_", raw_key).strip("._-").lower()[:64]
        if not raw_key or not sanitized_key:
            return None
        display_key = re.sub(r"[*`<>]+", "", raw_key).strip()[:80] or sanitized_key
        fact = re.sub(r"[\r\n]+", " ", _clean_plain(params.get("fact") or "", 600)).strip()
        if not fact:
            return None
        return {
            "title": title or f"Guardar en memoria: {display_key}",
            "reason": reason or "Conservar un dato curado en tus notas de memoria de Kurove AI.",
            "preview": f"~/.local/share/marea/notes/{safe_note_file} · {display_key} → {fact[:140]}",
            "reversible": True,
            "action": {
                "type": "save_memory",
                "params": {
                    "key": display_key,
                    "sanitizedKey": sanitized_key,
                    "fact": fact,
                    "noteFile": safe_note_file,
                },
            },
        }

    if action_type == "create_reminder":
        try:
            minutes = int(params.get("minutes"))
        except (TypeError, ValueError):
            return None
        if minutes < 1 or minutes > 10080:
            return None
        message = re.sub(r"[\r\n\t]+", " ", str(params.get("message") or "")).strip()[:180]
        if not message:
            return None
        return {
            "title": title or f"Recordatorio en {minutes} min",
            "reason": reason or "Programar un aviso local con omarchy-reminder.",
            "preview": f'omarchy-reminder {minutes} "{message}"',
            "reversible": True,
            "action": {
                "type": "create_reminder",
                "params": {"minutes": minutes, "message": message},
            },
        }

    if action_type == "capture_screen":
        mode = str(params.get("mode") or "screenshot").strip()
        mode_map = {
            "screenshot": ("Capturar pantalla", "omarchy-capture-screenshot"),
            "record": ("Grabar pantalla", "omarchy-capture-screenrecording"),
            "record_webcam": ("Grabar con cámara", "omarchy-capture-screenrecording --with-webcam"),
        }
        if mode not in mode_map:
            return None
        label, cmd_preview = mode_map[mode]
        return {
            "title": title or label,
            "reason": reason or "Iniciar una captura bajo tu control.",
            "preview": cmd_preview,
            "reversible": True,
            "action": {
                "type": "capture_screen",
                "params": {"mode": mode},
            },
        }

    if action_type == "compose_email":
        to_addr = re.sub(r"[\r\n\s]+", "", str(params.get("to") or ""))[:160]
        subject = re.sub(r"[\r\n]+", " ", str(params.get("subject") or "")).strip()[:160]
        body = str(params.get("body") or "").strip()[:2000]
        if not subject and not body:
            return None
        return {
            "title": title or "Abrir borrador de correo",
            "reason": reason or "Abrir tu aplicación de correo con un borrador sin enviarlo.",
            "preview": f"xdg-email (asunto: {subject or 'sin asunto'})",
            "reversible": True,
            "action": {
                "type": "compose_email",
                "params": {"to": to_addr, "subject": subject, "body": body},
            },
        }

    if action_type == "add_todo":
        text = re.sub(r"[\r\n]+", " ", _clean_plain(params.get("text") or "", 200)).strip()
        if not text:
            return None
        pillar = str(params.get("pillar") or "personal").strip().lower()
        if pillar not in VALID_PILLARS:
            pillar = "personal"
        prio = str(params.get("priority") or "normal").strip().lower()
        if prio not in ("normal", "high"):
            prio = "normal"
        due = _clean_plain(params.get("dueDate") or "", 16)
        if not re.fullmatch(r"\d{4}-\d{2}-\d{2}", due):
            due = ""
        return {
            "title": title or f"Añadir pendiente: {text[:50]}",
            "reason": reason or "Registrar tarea en el pilar correspondiente.",
            "preview": f"[{pillar}] {text}" + (f" · {due}" if due else ""),
            "reversible": True,
            "action": {
                "type": "add_todo",
                "params": {"text": text, "pillar": pillar, "priority": prio, "dueDate": due},
            },
        }

    if action_type == "add_calendar_event":
        ev_title = re.sub(r"[\r\n]+", " ", _clean_plain(params.get("title") or "", 120)).strip()
        ev_date = _clean_plain(params.get("date") or "", 16)
        if not ev_title or not re.fullmatch(r"\d{4}-\d{2}-\d{2}", ev_date):
            return None
        ev_time = _clean_plain(params.get("time") or "09:00", 8)
        if not re.fullmatch(r"\d{2}:\d{2}", ev_time):
            ev_time = "09:00"
        try:
            dur = max(15, min(720, int(params.get("durationMin") or 60)))
        except (TypeError, ValueError):
            dur = 60
        cat = str(params.get("category") or "work").strip().lower()
        if cat not in VALID_PILLARS:
            cat = "work"
        loc = _clean_plain(params.get("location") or "", 120)
        return {
            "title": title or f"Agendar evento: {ev_title[:50]}",
            "reason": reason or "Añadir evento al calendario unificado de Kurove.",
            "preview": f"{ev_date} {ev_time} · {ev_title} ({cat})",
            "reversible": True,
            "action": {
                "type": "add_calendar_event",
                "params": {"title": ev_title, "date": ev_date, "time": ev_time, "durationMin": dur, "category": cat, "location": loc},
            },
        }

    if action_type == "add_finance_entry":
        ftitle = _clean_plain(params.get("title") or "", 100)
        kind = "income" if str(params.get("kind") or "") == "income" else "expense"
        try:
            amt = round(max(0.0, float(params.get("amount") or 0.0)), 2)
        except (TypeError, ValueError):
            amt = 0.0
        if not ftitle or amt <= 0:
            return None
        cat = _clean_plain(params.get("category") or "General", 40) or "General"
        fdate = _clean_plain(params.get("date") or "", 16)
        if not re.fullmatch(r"\d{4}-\d{2}-\d{2}", fdate):
            fdate = dt.date.today().isoformat()
        return {
            "title": title or f"Registrar {'ingreso' if kind == 'income' else 'gasto'}: {ftitle}",
            "reason": reason or "Guardar movimiento en el libro financiero local.",
            "preview": f"{'+' if kind == 'income' else '-'}${amt:.2f} · {ftitle} ({cat})",
            "reversible": True,
            "action": {
                "type": "add_finance_entry",
                "params": {"kind": kind, "title": ftitle, "amount": amt, "category": cat, "date": fdate},
            },
        }

    return None


def parse_action_from_response(text: str) -> tuple[str, dict[str, Any] | None]:
    match = ACTION_TAG_RE.search(text)
    if not match:
        return text.strip(), None
    cleaned_text = (text[: match.start()] + text[match.end() :]).strip()
    try:
        raw_obj = json.loads(match.group(1))
    except json.JSONDecodeError:
        return cleaned_text, None
    validated = validate_proposed_action(raw_obj)
    return cleaned_text, validated


def parse_structured_tags(text: str) -> tuple[str, dict[str, Any] | None, dict[str, Any] | None]:
    canvas_obj: dict[str, Any] | None = None
    work = text
    cmatch = CANVAS_TAG_RE.search(work)
    if cmatch:
        work = (work[: cmatch.start()] + work[cmatch.end() :]).strip()
        try:
            canvas_obj = validate_canvas_block(json.loads(cmatch.group(1)))
        except json.JSONDecodeError:
            canvas_obj = None
    cleaned_text, proposed = parse_action_from_response(work)
    return cleaned_text, proposed, canvas_obj


def execute_validated_action(action: dict[str, Any], state: dict[str, Any] | None = None) -> tuple[bool, str]:
    atype = str(action.get("type") or "")
    params = action.get("params") or {}

    if atype == "save_note":
        safe_name = sanitize_note_filename(str(params.get("filename") or ""))
        content = str(params.get("content") or "")
        target = (notes_dir_path() / safe_name).resolve()
        if target.parent != notes_dir_path() or not content:
            return False, "Ruta o contenido de nota inválido."
        atomic_write_text(target, content + ("\n" if not content.endswith("\n") else ""))
        return True, f"Nota guardada en {target}"

    if atype == "save_memory":
        raw_note_file = str(params.get("noteFile") or "memoria.md").strip() or "memoria.md"
        if (
            raw_note_file in (".", "..")
            or raw_note_file.startswith("/")
            or raw_note_file.startswith("~")
            or "/" in raw_note_file
            or "\\" in raw_note_file
            or ".." in raw_note_file
        ):
            return False, "Archivo de memoria inválido."
        safe_note_file = sanitize_note_filename(raw_note_file)
        notes_root = notes_dir_path().resolve()
        target = (notes_root / safe_note_file).resolve()
        if target.parent != notes_root or is_blocked_source_path(target):
            return False, "Ruta de memoria fuera del directorio de notas."
        raw_key = re.sub(r"[\r\n]+", " ", _clean_plain(params.get("key") or "", 80)).strip()
        sanitized_key = re.sub(
            r"[^A-Za-z0-9._-]+", "_", str(params.get("sanitizedKey") or raw_key)
        ).strip("._-").lower()[:64]
        display_key = re.sub(r"[*`<>]+", "", raw_key).strip()[:80] or sanitized_key
        fact = re.sub(r"[\r\n]+", " ", _clean_plain(params.get("fact") or "", 600)).strip()
        if not sanitized_key or not fact:
            return False, "Clave o dato de memoria inválido."
        existing = ""
        if target.is_file():
            try:
                existing = target.read_text(encoding="utf-8", errors="replace")
            except OSError:
                return False, "No se pudo leer el archivo de memoria."
        block = f"<!-- marea:key={sanitized_key} -->\n- **{display_key}**: {fact}"
        marker_re = re.compile(rf"<!--\s*marea:key={re.escape(sanitized_key)}\s*-->\r?\n[^\n]*")
        if marker_re.search(existing):
            updated = marker_re.sub(lambda _m: block, existing, count=1)
        elif existing.strip():
            updated = existing.rstrip("\n") + "\n\n" + block + "\n"
        else:
            updated = block + "\n"
        if not updated.endswith("\n"):
            updated += "\n"
        atomic_write_text(target, updated)
        return True, f"Memoria guardada en {target.name} ({sanitized_key})."

    if atype == "create_reminder":
        minutes = int(params.get("minutes") or 0)
        message = str(params.get("message") or "").strip()
        if minutes < 1 or minutes > 10080 or not message:
            return False, "Parámetros de recordatorio inválidos."
        binary = os.environ.get("MAREA_REMINDER_BIN") or "omarchy-reminder"
        proc = subprocess.run(
            [binary, str(minutes), message],
            capture_output=True,
            text=True,
            timeout=15,
            check=False,
        )
        if proc.returncode == 0:
            return True, f"Recordatorio programado para {minutes} min."
        detail = (proc.stderr or proc.stdout or "").strip()[:180]
        return False, f"omarchy-reminder falló: {detail or proc.returncode}"

    if atype == "capture_screen":
        mode = str(params.get("mode") or "")
        cmd_map = {
            "screenshot": [os.environ.get("MAREA_SCREENSHOT_BIN") or "omarchy-capture-screenshot"],
            "record": [os.environ.get("MAREA_SCREENRECORD_BIN") or "omarchy-capture-screenrecording"],
            "record_webcam": [
                os.environ.get("MAREA_SCREENRECORD_BIN") or "omarchy-capture-screenrecording",
                "--with-webcam",
            ],
        }
        cmd = cmd_map.get(mode)
        if not cmd:
            return False, "Modo de captura no permitido."
        if os.environ.get("MAREA_SYNC_ACTION") == "1":
            proc = subprocess.run(cmd, capture_output=True, text=True, timeout=15, check=False)
            return (proc.returncode == 0, "Captura iniciada." if proc.returncode == 0 else "No se pudo iniciar la captura.")
        subprocess.Popen(cmd, stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, start_new_session=True)
        return True, "Herramienta de captura iniciada."

    if atype == "compose_email":
        to_addr = str(params.get("to") or "").strip()
        subject = str(params.get("subject") or "").strip()
        body = str(params.get("body") or "").strip()
        cmd = [os.environ.get("MAREA_EMAIL_BIN") or "xdg-email"]
        if subject:
            cmd.extend(["--subject", subject])
        if body:
            cmd.extend(["--body", body])
        cmd.append(f"mailto:{to_addr}" if to_addr else "mailto:")
        if os.environ.get("MAREA_SYNC_ACTION") == "1":
            proc = subprocess.run(cmd, capture_output=True, text=True, timeout=15, check=False)
            return (proc.returncode == 0, "Redactor de correo abierto." if proc.returncode == 0 else "No se pudo abrir xdg-email.")
        subprocess.Popen(cmd, stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, start_new_session=True)
        return True, "Redactor de correo abierto sin enviar mensajes."

    if atype == "add_todo" and state is not None:
        todo = {
            "id": "todo-" + uuid.uuid4().hex[:8],
            "text": _clean_plain(params.get("text") or "", 200),
            "done": False,
            "priority": "high" if params.get("priority") == "high" else "normal",
            "pillar": params.get("pillar") if params.get("pillar") in VALID_PILLARS else "personal",
            "dueDate": str(params.get("dueDate") or ""),
            "createdAt": now_iso(),
        }
        state["todos"] = ([todo] + list(state.get("todos") or []))[:100]
        return True, f"Pendiente «{todo['text']}» añadido."

    if atype == "add_calendar_event":
        cfg = load_connectors_unlocked()
        cal = cfg["calendar"]
        cal["enabled"] = True
        ev = {
            "id": "local-" + uuid.uuid4().hex[:8],
            "title": _clean_plain(params.get("title") or "", 120),
            "date": str(params.get("date") or ""),
            "time": str(params.get("time") or "09:00"),
            "durationMin": int(params.get("durationMin") or 60),
            "location": _clean_plain(params.get("location") or "", 120),
            "category": params.get("category") if params.get("category") in VALID_PILLARS else "work",
            "source": "Local",
            "origin": "local",
        }
        local_evs = list(cal.get("localEvents") or [])
        local_evs.append(ev)
        cal["localEvents"] = local_evs[: _mc.MAX_CALENDAR_EVENTS]
        events = list(cal["localEvents"])
        for p_str in cal.get("icsPaths") or []:
            res_p, txt_p, err_p = validate_source_file(p_str)
            if not err_p and res_p is not None:
                events.extend(_mc.parse_ics_text(txt_p, source_label=res_p.name))
        cal["events"] = sorted(events, key=lambda e: (e.get("date") or "", e.get("time") or ""))[: _mc.MAX_CALENDAR_EVENTS]
        cal["lastSyncAt"] = now_iso()
        cal["status"] = f"{len(cal['events'])} eventos locales"
        save_connectors_unlocked(cfg)
        return True, f"Evento «{ev['title']}» agendado para {ev['date']}."

    if atype == "add_finance_entry" and state is not None:
        fin = state.setdefault("finance", {"entries": [], "watchlist": []})
        entry = {
            "id": "fin-" + uuid.uuid4().hex[:8],
            "kind": "income" if params.get("kind") == "income" else "expense",
            "title": _clean_plain(params.get("title") or "", 100),
            "amount": round(max(0.0, float(params.get("amount") or 0.0)), 2),
            "category": _clean_plain(params.get("category") or "General", 40) or "General",
            "date": str(params.get("date") or dt.date.today().isoformat()),
        }
        fin["entries"] = ([entry] + list(fin.get("entries") or []))[:200]
        return True, f"Movimiento «{entry['title']}» registrado."

    return False, "Tipo de acción no soportado."


def _routine_unit_stem(routine_id: str) -> str:
    clean = re.sub(r"[^A-Za-z0-9_-]+", "-", routine_id).strip("-") or "default"
    return f"marea-routine-{clean}"


def _sync_routine_systemd(routine: dict[str, Any], enable: bool) -> tuple[bool, str]:
    unit_dir = systemd_user_dir()
    stem = _routine_unit_stem(routine["id"])
    service_path = unit_dir / f"{stem}.service"
    timer_path = unit_dir / f"{stem}.timer"
    systemctl_bin = os.environ.get("MAREA_SYSTEMCTL_BIN") or shutil.which("systemctl") or "systemctl"

    if not enable or routine.get("scheduleKind") == "manual":
        if os.path.exists(timer_path) or os.path.exists(service_path):
            subprocess.run(
                [systemctl_bin, "--user", "disable", "--now", f"{stem}.timer"],
                capture_output=True,
                text=True,
                timeout=10,
                check=False,
            )
            for path in (timer_path, service_path):
                try:
                    path.unlink()
                except FileNotFoundError:
                    pass
            subprocess.run(
                [systemctl_bin, "--user", "daemon-reload"],
                capture_output=True,
                text=True,
                timeout=10,
                check=False,
            )
        return True, "Rutina pausada y temporizador desactivado."

    skind = routine.get("scheduleKind")
    sval = str(routine.get("scheduleValue") or "").strip()
    if skind == "daily_hhmm":
        if not re.match(r"^([01]\d|2[0-3]):[0-5]\d$", sval):
            return False, "Indica hora válida HH:MM (ej. 09:00)."
        on_spec = f"OnCalendar=*-*-* {sval}:00"
    elif skind == "interval_hours":
        try:
            hours = int(sval or "6")
        except ValueError:
            return False, "Indica intervalo en horas entre 1 y 168."
        if hours < 1 or hours > 168:
            return False, "Indica intervalo en horas entre 1 y 168."
        on_spec = f"OnUnitActiveSec={hours}h\nOnBootSec=5m"
    else:
        return False, "La programación automática requiere horario diario o por horas."

    core_path = Path(__file__).resolve()
    unit_dir.mkdir(parents=True, exist_ok=True)
    service_text = (
        "[Unit]\n"
        f"Description=Kurove AI rutina: {routine['name']}\n\n"
        "[Service]\n"
        "Type=oneshot\n"
        f'ExecStart="{sys.executable}" "{core_path}" run-routine --routine-id "{routine["id"]}"\n'
    )
    timer_text = (
        "[Unit]\n"
        f"Description=Temporizador Kurove AI: {routine['name']}\n\n"
        "[Timer]\n"
        f"{on_spec}\n"
        "Persistent=true\n\n"
        "[Install]\n"
        "WantedBy=timers.target\n"
    )
    atomic_write_text(service_path, service_text)
    atomic_write_text(timer_path, timer_text)
    os.chmod(service_path, 0o644)
    os.chmod(timer_path, 0o644)

    reload_proc = subprocess.run(
        [systemctl_bin, "--user", "daemon-reload"],
        capture_output=True,
        text=True,
        timeout=10,
        check=False,
    )
    if reload_proc.returncode != 0:
        return False, f"systemctl daemon-reload falló: {(reload_proc.stderr or reload_proc.stdout).strip()[:160]}"
    en_proc = subprocess.run(
        [systemctl_bin, "--user", "enable", "--now", f"{stem}.timer"],
        capture_output=True,
        text=True,
        timeout=10,
        check=False,
    )
    if en_proc.returncode != 0:
        return False, f"No se pudo activar el timer systemd: {(en_proc.stderr or en_proc.stdout).strip()[:160]}"
    return True, f"Rutina programada en systemd --user ({stem}.timer)."


def build_codex_command(model: str = "", effort: str = "medium") -> list[str]:
    home_str = str(home_dir()).replace("\\", "\\\\").replace('"', '\\"')
    fs_table = f'{{":minimal" = "read", "{home_str}" = "none"}}'
    cmd = [
        codex_bin_path(),
        "exec",
        "--ephemeral",
        "--sandbox",
        "read-only",
        "--skip-git-repo-check",
        "--ignore-user-config",
        "--ignore-rules",
        "-c",
        'approval_policy="never"',
        "-c",
        'web_search="disabled"',
        "-c",
        "mcp_servers={}",
        "-c",
        "include_environment_context=false",
        "-c",
        "include_apps_instructions=false",
        "-c",
        "include_collaboration_mode_instructions=false",
        "-c",
        'default_permissions="isolated"',
        "-c",
        f"permissions.isolated.filesystem={fs_table}",
        "-c",
        "permissions.isolated.network.enabled=false",
        "--disable",
        "shell_tool",
        "--disable",
        "unified_exec",
        "--disable",
        "apps",
        "--disable",
        "plugins",
        "--disable",
        "hooks",
        "--disable",
        "view_image",
        "--disable",
        "multi_agent",
        "--disable",
        "image_generation",
        "--disable",
        "goals",
        "--disable",
        "sleep_tool",
        "--disable",
        "apply_patch_freeform",
        "--disable",
        "default_mode_request_user_input",
        "-C",
        str(sandbox_empty_dir()),
        "--json",
    ]
    if model:
        cmd.extend(["-m", model])
    if effort in ("low", "medium", "high"):
        cmd.extend(["-c", f'model_reasoning_effort="{effort}"'])
    cmd.append("-")
    return cmd


def prepare_context_block(
    sources: list[dict[str, Any]],
    attached_ids: list[str],
    state: dict[str, Any] | None = None,
    attached_conv_refs: list[dict[str, Any]] | None = None,
    user_prompt: str = "",
) -> tuple[str, list[dict[str, Any]], list[str]]:
    by_id = {s["id"]: s for s in sources}
    sent_sources: list[dict[str, Any]] = []
    warnings: list[str] = []
    blocks: list[str] = []
    total_chars = 0

    for sid in attached_ids:
        src = by_id.get(sid)
        if not src:
            continue
        resolved, text, err = validate_source_file(src["path"])
        if err or resolved is None:
            warnings.append(f"{src['name']}: {err}")
            continue
        remaining = MAX_TOTAL_CONTEXT_CHARS - total_chars
        if remaining <= 0:
            warnings.append(f"{src['name']}: omitido por límite total de contexto.")
            continue
        excerpt = text[: min(MAX_SOURCE_EXCERPT_CHARS, remaining)]
        truncated = len(text) > len(excerpt)
        total_chars += len(excerpt)
        digest = hashlib.sha256(excerpt.encode("utf-8")).hexdigest()[:12]
        sent_sources.append(
            {
                "id": src["id"],
                "name": src["name"],
                "path": str(resolved),
                "charsSent": len(excerpt),
                "truncated": truncated,
                "sha256": digest,
            }
        )
        blocks.append(
            f'<fuente nombre="{src["name"]}" ruta="{resolved}" truncado="{str(truncated).lower()}">\n'
            f"{excerpt}\n</fuente>"
        )

    # Accumulated conversations (Marea sessions or opt-in Codex CLI sessions by reference).
    sessions_by_id = {str(s.get("id") or ""): s for s in (state or {}).get("sessions", [])}
    for ref in (attached_conv_refs or []):
        remaining = MAX_TOTAL_CONTEXT_CHARS - total_chars
        if remaining <= 200:
            break
        rkind = str(ref.get("kind") or "")
        rid = str(ref.get("id") or "")
        title = str(ref.get("title") or "Conversación")
        conv_text = ""
        if rkind == "marea" and rid in sessions_by_id:
            s_obj = sessions_by_id[rid]
            lines = []
            for m in (s_obj.get("messages") or [])[-12:]:
                sp = "Tú" if m.get("role") == "user" else (m.get("roleName") or "Kurove AI")
                lines.append(f"{sp}: {str(m.get('text') or '')[:800]}")
            conv_text = "\n".join(lines)
        elif rkind == "codex" and ref.get("path"):
            cpath = Path(str(ref["path"])).expanduser()
            if cpath.is_file() and not is_blocked_source_path(cpath.resolve()):
                parsed = _mc.parse_codex_session_summary(cpath)
                if parsed:
                    conv_text = parsed.get("excerpt") or ""
        if not conv_text:
            continue
        excerpt = conv_text[: min(4000, remaining)]
        total_chars += len(excerpt)
        label = f"Conv: {title}"
        sent_sources.append({"id": rid, "name": label, "path": str(ref.get("path") or ""), "charsSent": len(excerpt), "truncated": len(conv_text) > len(excerpt), "sha256": hashlib.sha256(excerpt.encode("utf-8")).hexdigest()[:12]})
        blocks.append(f'<fuente nombre="{label}" ruta="referencia-conversacion">\n{excerpt}\n</fuente>')

    # Opt-in ecosystem connectors: inject matching contacts / events / photo refs only when explicitly enabled.
    if user_prompt and total_chars < MAX_TOTAL_CONTEXT_CHARS - 200:
        cfg = load_connectors_unlocked()
        q_tokens = [t.lower() for t in re.findall(r"[A-Za-zÀ-ÿ0-9]{2,}", user_prompt)]
        if cfg.get("contacts", {}).get("enabled") and cfg["contacts"].get("items"):
            matches = [
                c for c in cfg["contacts"]["items"]
                if any(tok in (c.get("name", "") + " " + c.get("org", "")).lower() for tok in q_tokens)
            ][:8]
            if matches:
                txt = "\n".join(
                    f"- {c['name']}: tel={', '.join(c.get('phones') or []) or 'n/a'} | email={', '.join(c.get('emails') or []) or 'n/a'}"
                    + (f" | {c['org']}" if c.get("org") else "")
                    for c in matches
                )
                blocks.append(f'<fuente nombre="Contactos" ruta="conector-vcard">\n{txt}\n</fuente>')
                sent_sources.append({"id": "conn-contacts", "name": "Contactos", "path": "conector-vcard", "charsSent": len(txt), "truncated": False, "sha256": ""})
        if cfg.get("calendar", {}).get("enabled") and cfg["calendar"].get("events"):
            evs = cfg["calendar"]["events"][:10]
            txt = "\n".join(f"- {e['date']} {e.get('time', '')} {e['title']}" + (f" ({e['location']})" if e.get("location") else "") for e in evs)
            blocks.append(f'<fuente nombre="Calendario" ruta="conector-calendario">\n{txt}\n</fuente>')
            sent_sources.append({"id": "conn-calendar", "name": "Calendario", "path": "conector-calendario", "charsSent": len(txt), "truncated": False, "sha256": ""})
        if cfg.get("photos", {}).get("enabled") and cfg["photos"].get("items"):
            pmatches = [
                p for p in cfg["photos"]["items"]
                if any(tok in (p.get("name", "") + " " + p.get("date", "") + " " + p.get("folder", "") + " " + p.get("camera", "")).lower() for tok in q_tokens)
            ][:8]
            if pmatches:
                txt = "\n".join(
                    f"- {p['name']} ({p.get('date', '')}, carpeta {p.get('folder', '')}) -> {p['path']}"
                    + (f" [GPS {p['lat']},{p['lon']}]" if p.get("lat") is not None else "")
                    for p in pmatches
                )
                blocks.append(f'<fuente nombre="Fotos" ruta="conector-fotos-exif">\n{txt}\n</fuente>')
                sent_sources.append({"id": "conn-photos", "name": "Fotos", "path": "conector-fotos-exif", "charsSent": len(txt), "truncated": False, "sha256": ""})

    if not blocks:
        return "", sent_sources, warnings
    return (
        "<contexto_local_autorizado>\n"
        + "\n".join(blocks)
        + "\n</contexto_local_autorizado>\n",
        sent_sources,
        warnings,
    )


def _format_transcript(history: list[dict[str, Any]], role: dict[str, Any], user_prompt: str) -> str:
    transcript_lines = []
    for msg in history[-MAX_HISTORY_MESSAGES_FOR_PROMPT:]:
        speaker = "Usuario" if msg["role"] == "user" else (msg.get("roleName") or role["name"])
        transcript_lines.append(f"{speaker}: {msg['text']}")
    transcript_lines.append(f"Usuario: {user_prompt}")
    return "\n\n".join(transcript_lines)


def build_prompt_payload(
    role: dict[str, Any],
    history: list[dict[str, Any]],
    user_prompt: str,
    context_block: str,
    extra_room_block: str = "",
    allow_structured_outputs: bool = True,
) -> str:
    instructions = role.get("instructions") or starter_roles()[0]["instructions"]
    system_header = (
        f"[Rol activo: {role['name']} — {role['title']}]\n"
        f"{instructions}\n\n"
        "Reglas estrictas de seguridad y veracidad:\n"
        "- Estás ejecutándose sin herramientas ni acceso al sistema de archivos ni a la red.\n"
        "- Nunca afirmes haber leído archivos, correos, calendario o pantalla salvo los incluidos "
        "explícitamente dentro de <contexto_local_autorizado>.\n"
        "- Si usas información de una fuente incluida, cítala literalmente como [Fuente: nombre_exacto].\n"
        "- Nunca afirmes haber ejecutado una acción en el sistema.\n"
    )
    if allow_structured_outputs:
        system_header += (
            "- Cuando el usuario pida explícitamente guardar una nota en Kurove, guardar un dato curado en memoria, "
            "programar un recordatorio, crear una tarea pendiente, agendar un evento, registrar un movimiento financiero, "
            "iniciar una captura o redactar un borrador de correo, propón UNA acción al final con:\n"
            '<marea_action>{"type":"save_note|save_memory|create_reminder|add_todo|add_calendar_event|add_finance_entry|capture_screen|compose_email","title":"...","reason":"...","params":{...}}</marea_action>\n'
            "Parámetros permitidos:\n"
            '- save_note: {"filename":"archivo.md","content":"..."}\n'
            '- save_memory: {"key":"clave_corta","fact":"Hecho conciso","noteFile":"memoria.md"}\n'
            '- create_reminder: {"minutes":15,"message":"..."}\n'
            '- add_todo: {"text":"...","pillar":"personal|work|hobbies","dueDate":"YYYY-MM-DD","priority":"normal|high"}\n'
            '- add_calendar_event: {"title":"...","date":"YYYY-MM-DD","time":"HH:MM","durationMin":60,"category":"personal|work|hobbies","location":""}\n'
            '- add_finance_entry: {"kind":"expense|income","title":"...","amount":25.0,"category":"General"}\n'
            '- capture_screen: {"mode":"screenshot|record|record_webcam"}\n'
            '- compose_email: {"to":"","subject":"...","body":"..."}\n'
            "- Cuando una lista verificable, resumen con métricas o tabla comparativa ayude a visualizar el resultado, "
            "puedes añadir opcionalmente UN bloque declarativo al final:\n"
            '<marea_canvas>{"kind":"checklist|summary|table","title":"...","subtitle":"...","items":[{"text":"...","note":""}],"metrics":[{"label":"...","value":"..."}],"columns":[...],"rows":[[...]]}</marea_canvas>\n'
        )
    parts = [system_header]
    if context_block:
        parts.append(context_block)
    if extra_room_block:
        parts.append(extra_room_block)
    parts.append("<conversacion>\n" + _format_transcript(history, role, user_prompt) + "\n</conversacion>")
    return "\n\n".join(parts)


_EMIT_LOCK = threading.Lock()


def emit_event(payload: dict[str, Any]) -> None:
    with _EMIT_LOCK:
        sys.stdout.write(json.dumps(payload, ensure_ascii=False) + "\n")
        sys.stdout.flush()


class _StreamingTagSuppressor:
    """Suppress <marea_action>...</marea_action> and <marea_canvas>...</marea_canvas> mid-stream."""

    _OPEN_ACTION = "<marea_action>"
    _CLOSE_ACTION = "</marea_action>"
    _OPEN_CANVAS = "<marea_canvas>"
    _CLOSE_CANVAS = "</marea_canvas>"

    def __init__(self) -> None:
        self._state = "normal"  # normal | maybe | in_action | in_canvas
        self._buf = ""

    def feed(self, chunk: str) -> str:
        if not chunk:
            return ""
        out: list[str] = []
        idx = 0
        n = len(chunk)
        while idx < n:
            ch = chunk[idx]
            idx += 1
            if self._state == "normal":
                if ch == "<":
                    self._state = "maybe"
                    self._buf = "<"
                else:
                    out.append(ch)
            elif self._state == "maybe":
                self._buf += ch
                if self._buf == self._OPEN_ACTION:
                    self._state = "in_action"
                    self._buf = ""
                elif self._buf == self._OPEN_CANVAS:
                    self._state = "in_canvas"
                    self._buf = ""
                elif self._OPEN_ACTION.startswith(self._buf) or self._OPEN_CANVAS.startswith(self._buf):
                    continue
                else:
                    remainder = self._buf[1:]
                    out.append("<")
                    self._state = "normal"
                    self._buf = ""
                    if remainder:
                        out.append(self.feed(remainder))
            elif self._state == "in_action":
                self._buf = (self._buf + ch)[-len(self._CLOSE_ACTION):]
                if self._buf == self._CLOSE_ACTION:
                    self._state = "normal"
                    self._buf = ""
            elif self._state == "in_canvas":
                self._buf = (self._buf + ch)[-len(self._CLOSE_CANVAS):]
                if self._buf == self._CLOSE_CANVAS:
                    self._state = "normal"
                    self._buf = ""
        return "".join(out)

    def finish(self) -> str:
        if self._state == "maybe":
            buf = self._buf
            self._state = "normal"
            self._buf = ""
            if not buf.startswith("<marea"):
                return buf
        self._state = "normal"
        self._buf = ""
        return ""


def _execute_hardened_codex_prompt(
    prompt_payload: str,
    model: str = "",
    effort: str = "medium",
    timeout_sec: int = DEFAULT_TIMEOUT_SEC,
    on_live_note: Callable[[str], None] | None = None,
    on_delta: Callable[[str, int], None] | None = None,
    cancel_event: threading.Event | None = None,
) -> tuple[str, str, str]:
    """Run one hardened ephemeral Codex turn with closed stdin.

    Returns (outcome, text_or_error, error_detail) where outcome in {"ok","cancelled","timeout","error"}.
    """
    cmd = build_codex_command(model=model, effort=effort)
    child: subprocess.Popen[str] | None = None
    cancelled = False
    is_main = threading.current_thread() is threading.main_thread()

    def handle_signal(_signum: int, _frame: Any) -> None:
        nonlocal cancelled
        cancelled = True
        if cancel_event is not None:
            cancel_event.set()
        if child is not None and child.poll() is None:
            try:
                os.killpg(child.pid, signal.SIGTERM)
            except OSError:
                try:
                    child.terminate()
                except OSError:
                    pass

    prev_term = signal.signal(signal.SIGTERM, handle_signal) if is_main else None
    prev_int = signal.signal(signal.SIGINT, handle_signal) if is_main else None

    answer_text = ""
    streamed_raw_text = ""
    saw_delta_events = False
    visible_acc_len = 0
    suppressor = _StreamingTagSuppressor()
    codex_errors: list[str] = []
    stderr_text = ""
    timed_out = False
    returncode = 1

    def _emit_visible(raw_chunk: str) -> None:
        nonlocal visible_acc_len
        if not raw_chunk:
            return
        vis = suppressor.feed(raw_chunk)
        if vis:
            visible_acc_len += len(vis)
            if on_delta is not None:
                on_delta(vis, visible_acc_len)

    try:
        child = subprocess.Popen(
            cmd,
            cwd=str(sandbox_empty_dir()),
            stdin=subprocess.PIPE,
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            text=True,
            encoding="utf-8",
            errors="replace",
            start_new_session=True,
        )
        assert child.stdin is not None
        assert child.stdout is not None
        child.stdin.write(prompt_payload)
        child.stdin.close()

        deadline = dt.datetime.now().timestamp() + timeout_sec
        while True:
            if cancelled or (cancel_event is not None and cancel_event.is_set()):
                cancelled = True
                try:
                    os.killpg(child.pid, signal.SIGTERM)
                except OSError:
                    child.terminate()
                break
            remaining = deadline - dt.datetime.now().timestamp()
            if remaining <= 0:
                timed_out = True
                try:
                    os.killpg(child.pid, signal.SIGTERM)
                except OSError:
                    child.terminate()
                break

            ready, _, _ = select.select([child.stdout], [], [], min(0.1, remaining))
            if not ready:
                if child.poll() is not None:
                    break
                continue
            raw_line = child.stdout.readline()
            if raw_line == "":
                break
            line = raw_line.strip()
            if not line:
                continue
            try:
                event = json.loads(line)
            except json.JSONDecodeError:
                continue
            if not isinstance(event, dict):
                continue
            etype = str(event.get("type") or "")
            if etype in (
                "item.agent_message.delta",
                "agent_message.delta",
                "response.output_text.delta",
                "content_part.delta",
            ):
                delta_val = event.get("delta")
                if isinstance(delta_val, dict):
                    chunk = str(delta_val.get("text") or "")
                elif delta_val is not None:
                    chunk = str(delta_val)
                else:
                    chunk = str(event.get("text") or "")
                if chunk and len(streamed_raw_text) < MAX_RESPONSE_CHARS:
                    chunk = chunk[: MAX_RESPONSE_CHARS - len(streamed_raw_text)]
                    streamed_raw_text += chunk
                    saw_delta_events = True
                    _emit_visible(chunk)
            elif etype == "item.updated":
                item = event.get("item") or {}
                if isinstance(item, dict) and item.get("type") == "agent_message":
                    full_text = str(item.get("text") or "")[:MAX_RESPONSE_CHARS]
                    if len(full_text) > len(streamed_raw_text):
                        delta_part = full_text[len(streamed_raw_text) :]
                        streamed_raw_text = full_text
                        saw_delta_events = True
                        _emit_visible(delta_part)
            elif etype == "item.completed":
                item = event.get("item") or {}
                itype = item.get("type") if isinstance(item, dict) else ""
                if itype == "agent_message":
                    completed_text = str(item.get("text") or "")[:MAX_RESPONSE_CHARS]
                    if saw_delta_events and len(completed_text) > len(streamed_raw_text):
                        tail_part = completed_text[len(streamed_raw_text) :]
                        streamed_raw_text = completed_text
                        _emit_visible(tail_part)
                    answer_text = completed_text
                elif itype == "reasoning" and on_live_note is not None:
                    summary_txt = _clean_plain(item.get("text") or "", 140)
                    if summary_txt:
                        on_live_note(summary_txt)
                elif itype == "error":
                    msg = str(item.get("message") or "").strip()
                    if msg:
                        codex_errors.append(msg)
            elif etype in ("error", "turn.failed"):
                err_obj = event.get("error") if isinstance(event.get("error"), dict) else {}
                msg = str(event.get("message") or err_obj.get("message") or "").strip()
                if msg:
                    codex_errors.append(msg)

        if child.stderr is not None:
            try:
                stderr_text = child.stderr.read().strip()
            except OSError:
                stderr_text = ""

        try:
            returncode = child.wait(timeout=2)
        except subprocess.TimeoutExpired:
            try:
                os.killpg(child.pid, signal.SIGKILL)
            except OSError:
                child.kill()
            returncode = child.wait(timeout=2)
    finally:
        if is_main and prev_term is not None:
            signal.signal(signal.SIGTERM, prev_term)
        if is_main and prev_int is not None:
            signal.signal(signal.SIGINT, prev_int)

    if cancelled:
        return "cancelled", "Consulta cancelada por el usuario.", ""
    if timed_out:
        return "timeout", f"La consulta superó el tiempo límite ({timeout_sec} s) y se canceló.", ""
    if saw_delta_events:
        tail_vis = suppressor.finish()
        if tail_vis:
            visible_acc_len += len(tail_vis)
            if on_delta is not None:
                on_delta(tail_vis, visible_acc_len)
    if not answer_text.strip() and streamed_raw_text.strip():
        answer_text = streamed_raw_text
    if returncode != 0 or not answer_text.strip():
        detail = (codex_errors[-1] if codex_errors else "") or (stderr_text.splitlines()[-1] if stderr_text else "")
        msg = "No se pudo obtener respuesta de Codex."
        if detail:
            msg = f"{msg} ({detail[:220]})"
        return "error", msg, detail[:220]
    return "ok", answer_text, ""


def _run_streaming_cli(
    cmd: list[str],
    prompt_payload: str,
    *,
    runtime_label: str,
    line_parser: Callable[[str, Callable[[str], None], Callable[[str], None]], str],
    timeout_sec: int = DEFAULT_TIMEOUT_SEC,
    on_live_note: Callable[[str], None] | None = None,
    on_delta: Callable[[str, int], None] | None = None,
    cancel_event: threading.Event | None = None,
) -> tuple[str, str, str]:
    """Run one hardened non-interactive CLI runtime in sandbox_empty_dir() with streaming."""
    child: subprocess.Popen[str] | None = None
    cancelled = False
    is_main = threading.current_thread() is threading.main_thread()

    def handle_signal(_signum: int, _frame: Any) -> None:
        nonlocal cancelled
        cancelled = True
        if cancel_event is not None:
            cancel_event.set()
        if child is not None and child.poll() is None:
            try:
                os.killpg(child.pid, signal.SIGTERM)
            except OSError:
                try:
                    child.terminate()
                except OSError:
                    pass

    prev_term = signal.signal(signal.SIGTERM, handle_signal) if is_main else None
    prev_int = signal.signal(signal.SIGINT, handle_signal) if is_main else None

    suppressor = _StreamingTagSuppressor()
    streamed_raw = ""
    final_answer = ""
    visible_acc_len = 0
    cli_errors: list[str] = []
    stderr_text = ""
    timed_out = False
    returncode = 1

    def _emit_chunk(raw_chunk: str) -> None:
        nonlocal streamed_raw, visible_acc_len
        if not raw_chunk or len(streamed_raw) >= MAX_RESPONSE_CHARS:
            return
        chunk = raw_chunk[: MAX_RESPONSE_CHARS - len(streamed_raw)]
        streamed_raw += chunk
        vis = suppressor.feed(chunk)
        if vis:
            visible_acc_len += len(vis)
            if on_delta is not None:
                on_delta(vis, visible_acc_len)

    def _record_err(err_msg: str) -> None:
        if err_msg.strip():
            cli_errors.append(err_msg.strip())

    try:
        child = subprocess.Popen(
            cmd,
            cwd=str(sandbox_empty_dir()),
            stdin=subprocess.PIPE,
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            text=True,
            encoding="utf-8",
            errors="replace",
            start_new_session=True,
        )
        assert child.stdin is not None
        assert child.stdout is not None
        child.stdin.write(prompt_payload)
        child.stdin.close()

        deadline = dt.datetime.now().timestamp() + timeout_sec
        while True:
            if cancelled or (cancel_event is not None and cancel_event.is_set()):
                cancelled = True
                try:
                    os.killpg(child.pid, signal.SIGTERM)
                except OSError:
                    child.terminate()
                break
            remaining = deadline - dt.datetime.now().timestamp()
            if remaining <= 0:
                timed_out = True
                try:
                    os.killpg(child.pid, signal.SIGTERM)
                except OSError:
                    child.terminate()
                break
            ready, _, _ = select.select([child.stdout], [], [], min(0.1, remaining))
            if not ready:
                if child.poll() is not None:
                    break
                continue
            raw_line = child.stdout.readline()
            if raw_line == "":
                break
            parsed_final = line_parser(raw_line, _emit_chunk, _record_err)
            if parsed_final:
                final_answer = parsed_final[:MAX_RESPONSE_CHARS]

        if child.stderr is not None:
            try:
                stderr_text = child.stderr.read().strip()
            except OSError:
                stderr_text = ""

        try:
            returncode = child.wait(timeout=2)
        except subprocess.TimeoutExpired:
            try:
                os.killpg(child.pid, signal.SIGKILL)
            except OSError:
                child.kill()
            returncode = child.wait(timeout=2)
    except OSError as exc:
        return "error", f"No se pudo iniciar {runtime_label}: {exc}", str(exc)[:220]
    finally:
        if is_main and prev_term is not None:
            signal.signal(signal.SIGTERM, prev_term)
        if is_main and prev_int is not None:
            signal.signal(signal.SIGINT, prev_int)

    if cancelled:
        return "cancelled", "Consulta cancelada por el usuario.", ""
    if timed_out:
        return "timeout", f"La consulta superó el tiempo límite ({timeout_sec} s) y se canceló.", ""
    tail_vis = suppressor.finish()
    if tail_vis and streamed_raw:
        visible_acc_len += len(tail_vis)
        if on_delta is not None:
            on_delta(tail_vis, visible_acc_len)
    if not final_answer.strip() and streamed_raw.strip():
        final_answer = streamed_raw
    if returncode != 0 or not final_answer.strip():
        detail = (cli_errors[-1] if cli_errors else "") or (stderr_text.splitlines()[-1] if stderr_text else "")
        msg = f"No se pudo obtener respuesta de {runtime_label}."
        if detail:
            msg = f"{msg} ({detail[:220]})"
        return "error", msg, detail[:220]
    return "ok", final_answer, ""


def _execute_claude_prompt(
    prompt_payload: str,
    model: str = "",
    timeout_sec: int = DEFAULT_TIMEOUT_SEC,
    on_live_note: Callable[[str], None] | None = None,
    on_delta: Callable[[str, int], None] | None = None,
    cancel_event: threading.Event | None = None,
) -> tuple[str, str, str]:
    cbin = claude_bin_path()
    if not cbin:
        return "error", "Claude Code CLI no está instalado.", ""
    cmd = [
        cbin, "-p",
        "--output-format", "stream-json",
        "--verbose",
        "--include-partial-messages",
        "--permission-mode", "plan",
        "--tools", "",
    ]
    if model and model in ("sonnet", "opus", "haiku") or model.startswith("claude-"):
        cmd.extend(["--model", model])

    def parse_line(raw: str, emit_chunk: Callable[[str], None], rec_err: Callable[[str], None]) -> str:
        s = raw.strip()
        if not s:
            return ""
        try:
            ev = json.loads(s)
        except json.JSONDecodeError:
            return ""
        if not isinstance(ev, dict):
            return ""
        etype = str(ev.get("type") or "")
        if etype == "stream_event":
            inner = ev.get("event") if isinstance(ev.get("event"), dict) else {}
            if inner.get("type") == "content_block_delta":
                delta = inner.get("delta") if isinstance(inner.get("delta"), dict) else {}
                if delta.get("type") == "text_delta":
                    emit_chunk(str(delta.get("text") or ""))
        elif etype == "result":
            if ev.get("is_error"):
                rec_err(str(ev.get("result") or "Error en Claude"))
                return ""
            return str(ev.get("result") or "")
        elif etype == "error":
            err_obj = ev.get("error") if isinstance(ev.get("error"), dict) else {}
            rec_err(str(err_obj.get("message") or ev.get("message") or ""))
        return ""

    return _run_streaming_cli(
        cmd, prompt_payload, runtime_label="Claude Code", line_parser=parse_line,
        timeout_sec=timeout_sec, on_live_note=on_live_note, on_delta=on_delta, cancel_event=cancel_event,
    )


def _execute_opencode_prompt(
    prompt_payload: str,
    model: str = "",
    timeout_sec: int = DEFAULT_TIMEOUT_SEC,
    on_live_note: Callable[[str], None] | None = None,
    on_delta: Callable[[str, int], None] | None = None,
    cancel_event: threading.Event | None = None,
) -> tuple[str, str, str]:
    obin = opencode_bin_path()
    if not obin:
        return "error", "OpenCode CLI no está instalado.", ""
    cmd = [obin, "run", "--format", "json"]
    if model and "/" in model and model != "opencode/default":
        cmd.extend(["--model", model])
    cmd.append(prompt_payload)

    def parse_line(raw: str, emit_chunk: Callable[[str], None], rec_err: Callable[[str], None]) -> str:
        s = raw.strip()
        if not s:
            return ""
        try:
            ev = json.loads(s)
        except json.JSONDecodeError:
            emit_chunk(raw)
            return ""
        if not isinstance(ev, dict):
            return ""
        etype = str(ev.get("type") or "")
        part = ev.get("part") if isinstance(ev.get("part"), dict) else {}
        if etype in ("text", "message.part.updated") or part.get("type") == "text":
            txt = str(part.get("text") or ev.get("text") or ev.get("delta") or "")
            if txt:
                emit_chunk(txt)
        elif etype == "error":
            rec_err(str(ev.get("message") or ev.get("error") or ""))
        return ""

    return _run_streaming_cli(
        cmd, "", runtime_label="OpenCode", line_parser=parse_line,
        timeout_sec=timeout_sec, on_live_note=on_live_note, on_delta=on_delta, cancel_event=cancel_event,
    )


def _execute_gemini_prompt(
    prompt_payload: str,
    model: str = "",
    timeout_sec: int = DEFAULT_TIMEOUT_SEC,
    on_live_note: Callable[[str], None] | None = None,
    on_delta: Callable[[str, int], None] | None = None,
    cancel_event: threading.Event | None = None,
) -> tuple[str, str, str]:
    gbin = gemini_bin_path()
    if not gbin:
        return "error", "Gemini CLI no está instalado.", ""
    cmd = [gbin, "-p", " ", "--approval-mode", "plan"]
    if model and model.startswith("gemini-"):
        cmd.extend(["-m", model])

    def parse_line(raw: str, emit_chunk: Callable[[str], None], _rec_err: Callable[[str], None]) -> str:
        emit_chunk(raw)
        return ""

    return _run_streaming_cli(
        cmd, prompt_payload, runtime_label="Gemini CLI", line_parser=parse_line,
        timeout_sec=timeout_sec, on_live_note=on_live_note, on_delta=on_delta, cancel_event=cancel_event,
    )


def _resolve_target_runtime(
    requested_runtime: str,
    runtimes_info: dict[str, Any],
) -> tuple[str, dict[str, Any] | None]:
    rt_id = (requested_runtime or "auto").strip().lower()
    if rt_id not in VALID_RUNTIMES:
        rt_id = "auto"
    if rt_id == "auto":
        rt_id = str(runtimes_info.get("activeRuntime") or "codex")
    rt_obj = next((r for r in (runtimes_info.get("runtimes") or []) if r.get("id") == rt_id), None)
    return rt_id, rt_obj


def _execute_runtime_prompt(
    runtime_id: str,
    prompt_payload: str,
    model: str = "",
    effort: str = "medium",
    timeout_sec: int = DEFAULT_TIMEOUT_SEC,
    on_live_note: Callable[[str], None] | None = None,
    on_delta: Callable[[str, int], None] | None = None,
    cancel_event: threading.Event | None = None,
) -> tuple[str, str, str]:
    rt = (runtime_id or "codex").strip().lower()
    if rt == "claude":
        return _execute_claude_prompt(
            prompt_payload, model=model, timeout_sec=timeout_sec,
            on_live_note=on_live_note, on_delta=on_delta, cancel_event=cancel_event,
        )
    if rt == "opencode":
        return _execute_opencode_prompt(
            prompt_payload, model=model, timeout_sec=timeout_sec,
            on_live_note=on_live_note, on_delta=on_delta, cancel_event=cancel_event,
        )
    if rt == "gemini":
        return _execute_gemini_prompt(
            prompt_payload, model=model, timeout_sec=timeout_sec,
            on_live_note=on_live_note, on_delta=on_delta, cancel_event=cancel_event,
        )
    return _execute_hardened_codex_prompt(
        prompt_payload, model=model, effort=effort, timeout_sec=timeout_sec,
        on_live_note=on_live_note, on_delta=on_delta, cancel_event=cancel_event,
    )


def _record_turn_outcome(
    *,
    sid: str,
    role: dict[str, Any],
    user_prompt: str,
    raw_answer: str,
    model_used: str,
    sent_sources: list[dict[str, Any]],
    room_contributions: list[dict[str, Any]] | None = None,
) -> tuple[dict[str, Any], dict[str, Any], dict[str, Any] | None]:
    cleaned_answer, proposed, canvas_obj = parse_structured_tags(raw_answer)
    if not cleaned_answer and proposed:
        cleaned_answer = f"Propongo la siguiente acción para tu aprobación: {proposed['title']}."
    if not cleaned_answer and canvas_obj:
        cleaned_answer = canvas_obj["title"]

    sent_names = {s["name"]: s for s in sent_sources}
    cite_corpus = cleaned_answer + "\n" + "\n".join(str(c.get("text") or "") for c in (room_contributions or []))
    cited_sources: list[dict[str, Any]] = []
    for match_name in CITE_RE.findall(cite_corpus):
        clean_name = match_name.strip()
        if clean_name in sent_names and not any(c["name"] == clean_name for c in cited_sources):
            cited_sources.append(sent_names[clean_name])

    with state_lock():
        state, warning = load_state_unlocked()
        sess = next((s for s in state["sessions"] if s["id"] == sid), state["sessions"][0])
        ts = now_iso()

        approval_record = None
        if proposed:
            approval_record = {
                "id": "apr-" + uuid.uuid4().hex[:8],
                "sessionId": sess["id"],
                "roleName": role["name"],
                "title": proposed["title"],
                "reason": proposed["reason"],
                "preview": proposed["preview"],
                "reversible": proposed["reversible"],
                "status": "pending",
                "resultMessage": "",
                "createdAt": ts,
                "resolvedAt": "",
                "action": proposed["action"],
            }
            state["approvals"].insert(0, approval_record)

        user_msg = {
            "id": "msg-" + uuid.uuid4().hex[:8],
            "role": "user",
            "text": user_prompt,
            "createdAt": ts,
            "roleName": "Usuario",
            "model": "",
            "sentSources": sent_sources,
            "citedSources": [],
            "approvalId": "",
            "canvas": None,
            "roomContributions": [],
        }
        assistant_msg = {
            "id": "msg-" + uuid.uuid4().hex[:8],
            "role": "assistant",
            "text": cleaned_answer,
            "createdAt": now_iso(),
            "roleName": role["name"] if not room_contributions else f"Sala ({len(room_contributions)} roles) · {role['name']}",
            "model": model_used,
            "sentSources": sent_sources,
            "citedSources": cited_sources,
            "approvalId": approval_record["id"] if approval_record else "",
            "canvas": canvas_obj,
            "roomContributions": room_contributions or [],
        }
        sess["messages"] = (sess["messages"] + [user_msg, assistant_msg])[-MAX_MESSAGES_PER_SESSION:]
        sess["updatedAt"] = assistant_msg["createdAt"]
        state["activeSessionId"] = sess["id"]
        save_state_unlocked(state)
        roles_by_id = {str(r.get("id") or ""): r for r in state.get("roles", [])}

        def _sync_turn(conn: sqlite3.Connection) -> None:
            _upsert_fts_row(conn, _fts_row_session(sess, roles_by_id))
            _upsert_fts_row(conn, _fts_row_message(sess, user_msg))
            _upsert_fts_row(conn, _fts_row_message(sess, assistant_msg))

        _sync_search_mutation(state, _sync_turn)
        snapshot = build_snapshot(state, warning)

    return snapshot, assistant_msg, approval_record


def cmd_snapshot() -> int:
    with state_lock():
        state, warning = load_state_unlocked()
        print(json.dumps(build_snapshot(state, warning), ensure_ascii=False))
    return 0


def cmd_list_dir(args: argparse.Namespace) -> int:
    print(json.dumps(list_directory(args.path or ""), ensure_ascii=False))
    return 0


def cmd_mutate(payload: dict[str, Any]) -> int:
    op = str(payload.get("op") or "")
    with state_lock():
        state, warning = load_state_unlocked()
        ok = True
        message = ""
        search_ops: list[Callable[[sqlite3.Connection], None]] = []
        wiped = False

        if op == "select_session":
            sid = str(payload.get("sessionId") or "")
            if any(s["id"] == sid for s in state["sessions"]):
                state["activeSessionId"] = sid
            else:
                ok, message = False, "Sesión no encontrada."

        elif op == "create_session":
            name = str(payload.get("name") or "").strip() or f"Sesión {len(state['sessions']) + 1}"
            rid = str(payload.get("roleId") or DEFAULT_ROLE_ID)
            if not any(r["id"] == rid for r in state["roles"]):
                rid = DEFAULT_ROLE_ID
            role = next(r for r in state["roles"] if r["id"] == rid)
            sess = create_session_record(
                name=name,
                role_id=rid,
                model=str(payload.get("model") or role.get("model") or ""),
                reasoning_effort=str(payload.get("reasoningEffort") or role.get("reasoningEffort") or "medium"),
            )
            state["sessions"].insert(0, sess)
            state["activeSessionId"] = sess["id"]
            message = f"Sesión «{sess['name']}» creada."
            roles_by_id = {str(r.get("id") or ""): r for r in state["roles"]}
            search_ops.append(lambda conn, s=sess, rb=roles_by_id: _upsert_fts_row(conn, _fts_row_session(s, rb)))

        elif op == "update_session":
            sid = str(payload.get("sessionId") or state["activeSessionId"])
            sess = next((s for s in state["sessions"] if s["id"] == sid), None)
            if not sess:
                ok, message = False, "Sesión no encontrada."
            else:
                renamed = False
                if "name" in payload and str(payload["name"]).strip():
                    sess["name"] = str(payload["name"]).strip()[:80]
                    renamed = True
                if "roleId" in payload and any(r["id"] == payload["roleId"] for r in state["roles"]):
                    sess["roleId"] = str(payload["roleId"])
                if "runtime" in payload:
                    rt_val = str(payload.get("runtime") or "auto").strip().lower()
                    if rt_val in VALID_RUNTIMES:
                        sess["runtime"] = rt_val
                if "model" in payload:
                    sess["model"] = str(payload["model"] or "").strip()[:80]
                if payload.get("reasoningEffort") in ("low", "medium", "high"):
                    sess["reasoningEffort"] = str(payload["reasoningEffort"])
                sess["updatedAt"] = now_iso()
                roles_by_id = {str(r.get("id") or ""): r for r in state["roles"]}

                def _upd_sess(conn: sqlite3.Connection, s=sess, rb=roles_by_id, rn=renamed) -> None:
                    _upsert_fts_row(conn, _fts_row_session(s, rb))
                    if rn:
                        for m in s.get("messages", []):
                            _upsert_fts_row(conn, _fts_row_message(s, m))

                search_ops.append(_upd_sess)

        elif op == "clear_session":
            sid = str(payload.get("sessionId") or state["activeSessionId"])
            sess = next((s for s in state["sessions"] if s["id"] == sid), None)
            if not sess:
                ok, message = False, "Sesión no encontrada."
            else:
                sess["messages"] = []
                sess["updatedAt"] = now_iso()
                message = "Mensajes de la sesión eliminados."
                roles_by_id = {str(r.get("id") or ""): r for r in state["roles"]}

                def _clr_sess(conn: sqlite3.Connection, target_sid=sid, s=sess, rb=roles_by_id) -> None:
                    conn.execute("DELETE FROM items_fts WHERE kind = 'message' AND session_id = ?", (target_sid,))
                    _upsert_fts_row(conn, _fts_row_session(s, rb))

                search_ops.append(_clr_sess)

        elif op == "delete_session":
            sid = str(payload.get("sessionId") or "")
            remaining = [s for s in state["sessions"] if s["id"] != sid]
            if not remaining:
                remaining = [create_session_record()]
            state["sessions"] = remaining
            if state["activeSessionId"] == sid:
                state["activeSessionId"] = remaining[0]["id"]
            state["approvals"] = [a for a in state["approvals"] if a.get("sessionId") != sid]
            message = "Sesión eliminada de Kurove AI."
            roles_by_id = {str(r.get("id") or ""): r for r in state["roles"]}

            def _del_sess(conn: sqlite3.Connection, target_sid=sid, rem=remaining[0], rb=roles_by_id) -> None:
                conn.execute(
                    "DELETE FROM items_fts WHERE kind IN ('session', 'message') AND session_id = ?",
                    (target_sid,),
                )
                _upsert_fts_row(conn, _fts_row_session(rem, rb))

            search_ops.append(_del_sess)

        elif op == "save_role":
            rid = str(payload.get("id") or "").strip()
            name = str(payload.get("name") or "").strip()[:48]
            title = str(payload.get("title") or "").strip()[:64] or "Rol personalizado"
            glyph = str(payload.get("glyph") or "✦").strip()[:4] or "✦"
            instructions = str(payload.get("instructions") or "").strip()[:2000]
            rt = str(payload.get("runtime") or "auto").strip().lower()
            if rt not in VALID_RUNTIMES:
                rt = "auto"
            model = str(payload.get("model") or "").strip()[:80]
            effort = str(payload.get("reasoningEffort") or "medium")
            if effort not in ("low", "medium", "high"):
                effort = "medium"
            if not name or not instructions:
                ok, message = False, "El rol necesita nombre e instrucciones."
            else:
                existing = next((r for r in state["roles"] if r["id"] == rid), None) if rid else None
                if existing:
                    existing.update(
                        {
                            "name": name,
                            "title": title,
                            "glyph": glyph,
                            "instructions": instructions,
                            "runtime": rt,
                            "model": model,
                            "reasoningEffort": effort,
                        }
                    )
                    message = f"Rol «{name}» actualizado."
                else:
                    new_role = {
                        "id": "role-" + uuid.uuid4().hex[:8],
                        "name": name,
                        "title": title,
                        "glyph": glyph,
                        "instructions": instructions,
                        "runtime": rt,
                        "model": model,
                        "reasoningEffort": effort,
                        "builtin": False,
                    }
                    state["roles"].append(new_role)
                    message = f"Rol «{name}» creado."

        elif op == "restore_starter_roles":
            existing_ids = {r["id"] for r in state["roles"]}
            added = 0
            for sr in starter_roles():
                if sr["id"] not in existing_ids:
                    state["roles"].append(sr)
                    added += 1
            state["starterRolesSeeded"] = True
            message = f"Se añadieron {added} roles sugeridos." if added else "Todos los roles sugeridos ya estaban presentes."

        elif op == "delete_role":
            rid = str(payload.get("roleId") or "")
            if rid == DEFAULT_ROLE_ID:
                ok, message = False, "El rol principal de Kurove AI no se puede eliminar."
            else:
                before = len(state["roles"])
                state["roles"] = [r for r in state["roles"] if r["id"] != rid]
                if len(state["roles"]) == before:
                    ok, message = False, "Rol no encontrado."
                else:
                    for sess in state["sessions"]:
                        if sess.get("roleId") == rid:
                            sess["roleId"] = DEFAULT_ROLE_ID
                    for rtn in state["routines"]:
                        if rtn.get("roleId") == rid:
                            rtn["roleId"] = DEFAULT_ROLE_ID
                    message = "Rol eliminado."

        elif op == "add_source":
            resolved, _text, err = validate_source_file(str(payload.get("path") or ""))
            if err or resolved is None:
                ok, message = False, err
            else:
                sid = str(payload.get("sessionId") or state["activeSessionId"])
                existing = next((s for s in state["sources"] if s["path"] == str(resolved)), None)
                if not existing:
                    existing = {
                        "id": "src-" + uuid.uuid4().hex[:8],
                        "name": resolved.name[:120],
                        "path": str(resolved),
                        "addedAt": now_iso(),
                        "sizeBytes": int(resolved.stat().st_size),
                        "permission": "read_only_selected",
                    }
                    state["sources"].append(existing)
                sess = next((s for s in state["sessions"] if s["id"] == sid), None)
                if sess and existing["id"] not in sess["attachedSourceIds"]:
                    sess["attachedSourceIds"].append(existing["id"])
                message = f"Fuente «{existing['name']}» adjuntada en solo lectura."
                search_ops.append(lambda conn, src=existing: _upsert_fts_row(conn, _fts_row_source(src)))

        elif op == "toggle_source":
            source_id = str(payload.get("sourceId") or "")
            sid = str(payload.get("sessionId") or state["activeSessionId"])
            sess = next((s for s in state["sessions"] if s["id"] == sid), None)
            if not sess or not any(s["id"] == source_id for s in state["sources"]):
                ok, message = False, "Fuente o sesión no encontrada."
            else:
                attached = sess["attachedSourceIds"]
                if source_id in attached:
                    sess["attachedSourceIds"] = [x for x in attached if x != source_id]
                    message = "Fuente desvinculada de esta sesión (sigue sin enviarse)."
                else:
                    attached.append(source_id)
                    message = "Fuente habilitada para esta sesión."

        elif op == "remove_source":
            source_id = str(payload.get("sourceId") or "")
            state["sources"] = [s for s in state["sources"] if s["id"] != source_id]
            for sess in state["sessions"]:
                sess["attachedSourceIds"] = [x for x in sess["attachedSourceIds"] if x != source_id]
            for rtn in state["routines"]:
                rtn["sourceIds"] = [x for x in rtn.get("sourceIds", []) if x != source_id]
            message = "Fuente retirada de Kurove AI."
            search_ops.append(
                lambda conn, sid_rm=source_id: conn.execute(
                    "DELETE FROM items_fts WHERE kind = 'source' AND item_id = ?", (sid_rm,)
                )
            )

        elif op == "add_tray_file":
            resolved, item, err = validate_tray_file(str(payload.get("path") or ""))
            if err or resolved is None or item is None:
                ok, message = False, err
            else:
                existing = next((t for t in state["tray"] if t["path"] == item["path"]), None)
                if existing:
                    state["tray"] = [existing] + [t for t in state["tray"] if t["id"] != existing["id"]]
                    message = f"«{existing['name']}» movido al frente de la bandeja."
                else:
                    state["tray"] = ([item] + state["tray"])[:24]
                    message = f"«{item['name']}» añadido a la bandeja."

        elif op == "add_tray_snippet":
            raw_text = str(payload.get("text") or "").strip()
            if not raw_text:
                ok, message = False, "No hay texto para guardar en la bandeja."
            else:
                content = raw_text[:20000]
                title = _clean_plain(payload.get("title") or "", 64)
                stamp = dt.datetime.now().strftime("%Y%m%d-%H%M%S")
                stem = sanitize_note_filename(title or f"recorte-{stamp}").removesuffix(".md") + ".txt"
                target = (snippets_dir_path() / stem).resolve()
                if target.parent != snippets_dir_path():
                    ok, message = False, "Ruta de recorte inválida."
                else:
                    atomic_write_text(target, content + ("\n" if not content.endswith("\n") else ""))
                    item = {
                        "id": "tray-" + uuid.uuid4().hex[:8],
                        "kind": "snippet",
                        "name": target.name[:120],
                        "path": str(target),
                        "preview": re.sub(r"\s+", " ", content).strip()[:220],
                        "sizeBytes": len(content.encode("utf-8")),
                        "isText": True,
                        "addedAt": now_iso(),
                    }
                    state["tray"] = ([item] + state["tray"])[:24]
                    message = f"Recorte «{item['name']}» guardado en la bandeja."

        elif op == "remove_tray_item":
            tid = str(payload.get("trayId") or "")
            item = next((t for t in state["tray"] if t["id"] == tid), None)
            if not item:
                ok, message = False, "Elemento de bandeja no encontrado."
            else:
                state["tray"] = [t for t in state["tray"] if t["id"] != tid]
                if item.get("kind") == "snippet":
                    p = Path(item.get("path") or "")
                    try:
                        if p.resolve().parent == snippets_dir_path() and p.is_file():
                            p.unlink()
                    except OSError:
                        pass
                message = "Elemento retirado de la bandeja."

        elif op == "remove_tray_batch":
            raw_ids = payload.get("trayIds")
            if not isinstance(raw_ids, list):
                ok, message = False, "Lista de elementos inválida."
            else:
                id_set = {str(x or "").strip() for x in raw_ids if str(x or "").strip()}
                kept: list[dict[str, Any]] = []
                removed_count = 0
                for item in state["tray"]:
                    if item.get("id") in id_set:
                        removed_count += 1
                        if item.get("kind") == "snippet":
                            p = Path(item.get("path") or "")
                            try:
                                if p.resolve().parent == snippets_dir_path() and p.is_file():
                                    p.unlink()
                            except OSError:
                                pass
                    else:
                        kept.append(item)
                state["tray"] = kept
                message = f"{removed_count} archivo(s) movidos fuera de la bandeja." if removed_count else ""

        elif op == "clear_tray":
            state["tray"] = []
            if snippets_dir_path().is_dir():
                for item in snippets_dir_path().iterdir():
                    if item.is_file():
                        try:
                            item.unlink()
                        except OSError:
                            pass
            message = "Bandeja vaciada."

        elif op == "save_note_direct":
            safe_name = sanitize_note_filename(str(payload.get("filename") or ""))
            content = str(payload.get("content") or "").strip()[:20000]
            if not content:
                ok, message = False, "La nota no puede estar vacía."
            else:
                target = (notes_dir_path() / safe_name).resolve()
                if target.parent != notes_dir_path():
                    ok, message = False, "Nombre de nota inválido."
                else:
                    atomic_write_text(target, content + ("\n" if not content.endswith("\n") else ""))
                    message = f"Nota guardada en {target.name}."

                    def _idx_note(conn: sqlite3.Connection, p=target) -> None:
                        row = _fts_row_note(p)
                        if row is not None:
                            _upsert_fts_row(conn, row)

                    search_ops.append(_idx_note)

        elif op == "delete_note":
            safe_name = sanitize_note_filename(str(payload.get("filename") or ""))
            target = (notes_dir_path() / safe_name).resolve()
            if target.parent != notes_dir_path() or not target.is_file():
                ok, message = False, "Nota no encontrada."
            else:
                target.unlink()
                removed_ids = {s["id"] for s in state["sources"] if s["path"] == str(target)}
                if removed_ids:
                    state["sources"] = [s for s in state["sources"] if s["id"] not in removed_ids]
                    for sess in state["sessions"]:
                        sess["attachedSourceIds"] = [x for x in sess["attachedSourceIds"] if x not in removed_ids]
                message = f"Nota «{safe_name}» eliminada."

                def _del_note_idx(conn: sqlite3.Connection, nm=safe_name, rids=removed_ids) -> None:
                    conn.execute("DELETE FROM items_fts WHERE kind = 'note' AND item_id = ?", (nm,))
                    for rem_sid in rids:
                        conn.execute("DELETE FROM items_fts WHERE kind = 'source' AND item_id = ?", (rem_sid,))

                search_ops.append(_del_note_idx)

        elif op == "toggle_canvas_item":
            sid = str(payload.get("sessionId") or state["activeSessionId"])
            mid = str(payload.get("messageId") or "")
            try:
                idx = int(payload.get("index"))
            except (TypeError, ValueError):
                idx = -1
            sess = next((s for s in state["sessions"] if s["id"] == sid), None)
            msg = next((m for m in sess["messages"] if m["id"] == mid), None) if sess else None
            canvas = msg.get("canvas") if msg else None
            items = canvas.get("items") if isinstance(canvas, dict) else None
            if not isinstance(items, list) or idx < 0 or idx >= len(items):
                ok, message = False, "Elemento del lienzo no encontrado."
            else:
                items[idx]["done"] = not bool(items[idx].get("done", False))
                sess["updatedAt"] = now_iso()

        elif op == "save_routine":
            rtid = str(payload.get("id") or "").strip()
            name = _clean_plain(payload.get("name") or "", 80)
            prompt = _clean_plain(payload.get("prompt") or "", 2000)
            rid = str(payload.get("roleId") or DEFAULT_ROLE_ID)
            if not any(r["id"] == rid for r in state["roles"]):
                rid = DEFAULT_ROLE_ID
            skind = str(payload.get("scheduleKind") or "manual")
            if skind not in ("manual", "daily_hhmm", "interval_hours"):
                skind = "manual"
            sval = _clean_plain(payload.get("scheduleValue") or "", 16)
            existing = next((r for r in state["routines"] if r["id"] == rtid), None) if rtid else None
            has_model = "model" in payload
            model = (
                _clean_plain(payload.get("model") or "", 80)
                if has_model
                else (existing.get("model", "") if existing else "")
            )
            valid_src = {s["id"] for s in state["sources"]}
            if "sourceIds" in payload:
                raw_src = payload.get("sourceIds")
                src_ids = list(
                    dict.fromkeys(
                        str(x)
                        for x in (raw_src if isinstance(raw_src, list) else [])
                        if isinstance(x, str) and x in valid_src
                    )
                )
            else:
                src_ids = list(existing.get("sourceIds") or []) if existing else []

            if not name or not prompt:
                ok, message = False, "La rutina necesita nombre e instrucción."
            else:
                if has_model and model:
                    runtimes = discover_runtimes()
                    valid_models = {m["id"] for m in (runtimes.get("models") or [])}
                    if model not in valid_models:
                        ok, message = False, f"El modelo «{model}» no está configurado en Codex."
                if ok:
                    if existing:
                        existing.update(
                            {
                                "name": name,
                                "prompt": prompt,
                                "roleId": rid,
                                "model": model,
                                "sourceIds": src_ids,
                                "scheduleKind": skind,
                                "scheduleValue": sval,
                            }
                        )
                        if skind == "manual" and existing.get("enabled"):
                            existing["enabled"] = False
                            _sync_routine_systemd(existing, False)
                        elif existing.get("enabled"):
                            sync_ok, sync_msg = _sync_routine_systemd(existing, True)
                            if not sync_ok:
                                existing["enabled"] = False
                                ok, message = False, sync_msg
                            else:
                                message = f"Rutina «{name}» actualizada ({sync_msg})."
                        if ok and not message:
                            message = f"Rutina «{name}» actualizada."
                        if ok:
                            search_ops.append(lambda conn, r=existing: _upsert_fts_row(conn, _fts_row_routine(r)))
                    else:
                        new_rtn = {
                            "id": "rtn-" + uuid.uuid4().hex[:8],
                            "name": name,
                            "prompt": prompt,
                            "roleId": rid,
                            "model": model,
                            "sourceIds": src_ids,
                            "scheduleKind": skind,
                            "scheduleValue": sval,
                            "enabled": False,
                            "lastRunAt": "",
                            "lastStatus": "idle",
                            "lastSummary": "",
                            "lastSessionId": "",
                            "history": [],
                        }
                        state["routines"].append(new_rtn)
                        message = f"Rutina «{name}» creada (en pausa hasta que la ejecutes o programes)."
                        search_ops.append(lambda conn, r=new_rtn: _upsert_fts_row(conn, _fts_row_routine(r)))

        elif op == "toggle_routine_schedule":
            rtid = str(payload.get("routineId") or "")
            rtn = next((r for r in state["routines"] if r["id"] == rtid), None)
            if not rtn:
                ok, message = False, "Rutina no encontrada."
            else:
                want_enabled = bool(payload.get("enabled", not rtn.get("enabled", False)))
                sync_ok, sync_msg = _sync_routine_systemd(rtn, want_enabled)
                if not sync_ok:
                    ok, message = False, sync_msg
                else:
                    rtn["enabled"] = bool(want_enabled and rtn.get("scheduleKind") != "manual")
                    message = sync_msg

        elif op == "delete_routine":
            rtid = str(payload.get("routineId") or "")
            rtn = next((r for r in state["routines"] if r["id"] == rtid), None)
            if not rtn:
                ok, message = False, "Rutina no encontrada."
            else:
                _sync_routine_systemd(rtn, False)
                state["routines"] = [r for r in state["routines"] if r["id"] != rtid]
                message = "Rutina eliminada."
                search_ops.append(
                    lambda conn, r_id=rtid: conn.execute(
                        "DELETE FROM items_fts WHERE kind = 'routine' AND item_id = ?", (r_id,)
                    )
                )

        elif op == "resolve_approval":
            aid = str(payload.get("approvalId") or "")
            decision = str(payload.get("decision") or "")
            app = next((a for a in state["approvals"] if a["id"] == aid), None)
            if not app:
                ok, message = False, "Solicitud no encontrada."
            elif app["status"] != "pending":
                ok, message = False, "Esta solicitud ya fue resuelta."
            elif decision == "reject":
                app["status"] = "rejected"
                app["resolvedAt"] = now_iso()
                app["resultMessage"] = "Rechazada por el usuario. No se ejecutó ninguna acción."
                audit_rec = {
                    "timestamp": app["resolvedAt"],
                    "approvalId": app["id"],
                    "sessionId": app.get("sessionId", ""),
                    "roleName": app.get("roleName", ""),
                    "title": app["title"],
                    "actionType": app["action"].get("type", ""),
                    "preview": app["preview"],
                    "decision": "rejected",
                    "result": app["resultMessage"],
                }
                append_jsonl(audit_file_path(), audit_rec)
                search_ops.append(lambda conn, rec=audit_rec: _upsert_fts_row(conn, _fts_row_audit(rec)))
                message = app["resultMessage"]
            elif decision == "approve":
                validated = validate_proposed_action(
                    {
                        "type": app["action"].get("type"),
                        "title": app["title"],
                        "reason": app["reason"],
                        "params": app["action"].get("params"),
                    }
                )
                if not validated:
                    app["status"] = "failed"
                    app["resolvedAt"] = now_iso()
                    app["resultMessage"] = "La acción ya no supera la validación de seguridad."
                    ok, message = False, app["resultMessage"]
                else:
                    exec_ok, exec_msg = execute_validated_action(validated["action"], state=state)
                    app["status"] = "approved" if exec_ok else "failed"
                    app["resolvedAt"] = now_iso()
                    app["resultMessage"] = exec_msg
                    ok, message = exec_ok, exec_msg
                    if exec_ok:
                        atype = validated["action"].get("type")
                        aparams = validated["action"].get("params") or {}
                        note_path: Path | None = None
                        if atype == "save_note":
                            note_path = (
                                notes_dir_path() / sanitize_note_filename(str(aparams.get("filename") or ""))
                            ).resolve()
                        elif atype == "save_memory":
                            note_path = (
                                notes_dir_path() / sanitize_note_filename(str(aparams.get("noteFile") or "memoria.md"))
                            ).resolve()
                        if note_path is not None and note_path.parent == notes_dir_path().resolve() and note_path.is_file():

                            def _idx_approved_note(conn: sqlite3.Connection, np=note_path) -> None:
                                row = _fts_row_note(np)
                                if row is not None:
                                    _upsert_fts_row(conn, row)

                            search_ops.append(_idx_approved_note)
                audit_rec = {
                    "timestamp": app["resolvedAt"],
                    "approvalId": app["id"],
                    "sessionId": app.get("sessionId", ""),
                    "roleName": app.get("roleName", ""),
                    "title": app["title"],
                    "actionType": app["action"].get("type", ""),
                    "preview": app["preview"],
                    "decision": "approved" if app["status"] == "approved" else "failed",
                    "result": app["resultMessage"],
                }
                append_jsonl(audit_file_path(), audit_rec)
                search_ops.append(lambda conn, rec=audit_rec: _upsert_fts_row(conn, _fts_row_audit(rec)))
            else:
                ok, message = False, "Decisión inválida."

        elif op == "clear_resolved_approvals":
            state["approvals"] = [a for a in state["approvals"] if a.get("status") == "pending"]
            message = "Solicitudes resueltas limpiadas de la vista."

        elif op == "set_nook_widgets":
            if bool(payload.get("reset", False)):
                state["nookWidgets"] = list(DEFAULT_NOOK_WIDGETS)
                message = "Widgets del Nook restaurados."
            else:
                raw_widgets = payload.get("widgets")
                if not isinstance(raw_widgets, list):
                    ok, message = False, "Lista de widgets inválida."
                else:
                    cleaned_w: list[str] = []
                    seen_w: set[str] = set()
                    for wid in raw_widgets:
                        w = str(wid or "").strip().lower()
                        if w in VALID_NOOK_WIDGET_IDS and w not in seen_w:
                            seen_w.add(w)
                            cleaned_w.append(w)
                    if not cleaned_w:
                        ok, message = False, "El Nook necesita al menos un widget activo."
                    else:
                        state["nookWidgets"] = cleaned_w
                        message = "Widgets del Nook actualizados."

        elif op == "add_todo":
            text = _clean_plain(payload.get("text") or "", 200)
            if not text:
                ok, message = False, "Escribe una tarea antes de añadirla."
            else:
                prio = str(payload.get("priority") or "normal").strip().lower()
                if prio not in ("normal", "high"):
                    prio = "normal"
                due_raw = _clean_plain(payload.get("dueDate") or "", 16)
                due_date = due_raw if re.fullmatch(r"\d{4}-\d{2}-\d{2}", due_raw) else ""
                pillar = str(payload.get("pillar") or "personal").strip().lower()
                if pillar not in VALID_PILLARS:
                    pillar = "personal"
                todo = {
                    "id": "todo-" + uuid.uuid4().hex[:8],
                    "text": text,
                    "done": False,
                    "priority": prio,
                    "pillar": pillar,
                    "dueDate": due_date,
                    "createdAt": now_iso(),
                }
                state["todos"] = ([todo] + state["todos"])[:100]
                message = f"Tarea añadida: «{text}»."

        elif op == "toggle_todo":
            tid = str(payload.get("todoId") or "").strip()
            todo = next((t for t in state["todos"] if t["id"] == tid), None)
            if not todo:
                ok, message = False, "Tarea no encontrada."
            else:
                todo["done"] = not bool(todo.get("done", False))
                message = ""

        elif op == "set_todo_due_date":
            tid = str(payload.get("todoId") or "").strip()
            todo = next((t for t in state["todos"] if t["id"] == tid), None)
            if not todo:
                ok, message = False, "Tarea no encontrada."
            else:
                due_raw = _clean_plain(payload.get("dueDate") or "", 16)
                todo["dueDate"] = due_raw if re.fullmatch(r"\d{4}-\d{2}-\d{2}", due_raw) else ""
                message = f"Tarea programada para {todo['dueDate']}." if todo["dueDate"] else "Fecha de tarea limpiada."

        elif op == "set_dashboard_widgets":
            if bool(payload.get("reset", False)):
                state["dashboardWidgets"] = [dict(w) for w in DEFAULT_DASHBOARD_WIDGETS]
                message = "Widgets de Inicio restaurados."
            else:
                raw_dw = payload.get("widgets")
                if not isinstance(raw_dw, list):
                    ok, message = False, "Lista de widgets de Inicio inválida."
                else:
                    cleaned_dw: list[dict[str, Any]] = []
                    seen_dw: set[str] = set()
                    for entry in raw_dw[:12]:
                        if not isinstance(entry, dict):
                            continue
                        wid = str(entry.get("id") or "").strip().lower()
                        if wid in VALID_DASHBOARD_WIDGET_IDS and wid not in seen_dw:
                            seen_dw.add(wid)
                            span = 2 if int(entry.get("span") or 1) >= 2 else 1
                            cleaned_dw.append({"id": wid, "span": span})
                    if not cleaned_dw:
                        ok, message = False, "Inicio necesita al menos un widget activo."
                    else:
                        state["dashboardWidgets"] = cleaned_dw
                        message = "Distribución de widgets guardada."

        elif op == "delete_todo":
            tid = str(payload.get("todoId") or "").strip()
            before = len(state["todos"])
            state["todos"] = [t for t in state["todos"] if t["id"] != tid]
            if len(state["todos"]) == before:
                ok, message = False, "Tarea no encontrada."
            else:
                message = "Tarea eliminada."

        elif op == "clear_done_todos":
            before = len(state["todos"])
            state["todos"] = [t for t in state["todos"] if not bool(t.get("done", False))]
            removed = before - len(state["todos"])
            message = f"{removed} tareas completadas limpiadas." if removed else "No hay tareas completadas para limpiar."

        elif op == "attach_conversation":
            sid = str(payload.get("sessionId") or state["activeSessionId"])
            sess = next((s for s in state["sessions"] if s["id"] == sid), None)
            rkind = str(payload.get("kind") or payload.get("origin") or "").strip().lower()
            rid_ref = str(payload.get("conversationId") or "").strip()
            if not sess or rkind not in ("marea", "codex") or not rid_ref:
                ok, message = False, "Conversación de contexto inválida."
            elif rkind == "marea" and rid_ref == sid:
                ok, message = False, "La sesión actual ya incluye su propio historial."
            else:
                refs = list(sess.get("attachedConversationRefs") or [])
                if any(r.get("id") == rid_ref and r.get("kind") == rkind for r in refs):
                    message = "La conversación ya estaba acumulada en el contexto."
                else:
                    title = _clean_plain(payload.get("title") or "Conversación", 90)
                    rpath = str(payload.get("path") or "")[:512]
                    if rkind == "marea":
                        target_s = next((s for s in state["sessions"] if s["id"] == rid_ref), None)
                        if not target_s:
                            ok, message = False, "Sesión origen no encontrada."
                        else:
                            title = target_s["name"]
                            rpath = str(conversations_dir_path() / f"{rid_ref}.md")
                    elif rkind == "codex":
                        cpath, err_c = _resolve_local_file(rpath)
                        if err_c or cpath is None:
                            ok, message = False, err_c or "Archivo de sesión Codex inválido."
                        else:
                            rpath = str(cpath)
                    if ok:
                        refs.append({"id": rid_ref[:64], "kind": rkind, "title": title, "path": rpath, "sourceLabel": _clean_plain(payload.get("sourceLabel") or title, 90)})
                        sess["attachedConversationRefs"] = refs[:16]
                        sess["updatedAt"] = now_iso()
                        message = f"Conversación «{title}» acumulada como contexto."

        elif op == "detach_conversation":
            sid = str(payload.get("sessionId") or state["activeSessionId"])
            sess = next((s for s in state["sessions"] if s["id"] == sid), None)
            rid_ref = str(payload.get("conversationId") or "").strip()
            if not sess or not rid_ref:
                ok, message = False, "Conversación no encontrada."
            else:
                sess["attachedConversationRefs"] = [r for r in (sess.get("attachedConversationRefs") or []) if r.get("id") != rid_ref]
                sess["updatedAt"] = now_iso()
                message = "Conversación quitada del contexto acumulado."

        elif op == "set_ecosystem":
            eco = str(payload.get("ecosystem") or "omarchy").strip().lower()
            if eco not in _mc.VALID_ECOSYSTEMS:
                ok, message = False, "Ecosistema no soportado."
            else:
                cfg = load_connectors_unlocked()
                cfg["ecosystem"] = eco
                save_connectors_unlocked(cfg)
                message = f"Perfil de ecosistema actualizado a {eco}."

        elif op == "set_codex_context_indexing":
            enabled = bool(payload.get("enabled", False))
            cfg = load_connectors_unlocked()
            cfg["context"]["indexCodexSessions"] = enabled
            save_connectors_unlocked(cfg)
            _rebuild_search_index_unlocked(state)
            message = "Lectura de sesiones Codex activada." if enabled else "Lectura de sesiones Codex desactivada."

        elif op == "configure_calendar":
            cfg = load_connectors_unlocked()
            cal = cfg["calendar"]
            if "enabled" in payload:
                cal["enabled"] = bool(payload["enabled"])
            if "localIcsPaths" in payload and isinstance(payload["localIcsPaths"], list):
                new_ics: list[str] = []
                for item_p in payload["localIcsPaths"]:
                    raw_p = str(item_p or "").strip()
                    if not raw_p:
                        continue
                    resolved, _, err_ics = validate_source_file(raw_p)
                    if err_ics or resolved is None:
                        ok, message = False, err_ics
                        break
                    if str(resolved) not in new_ics:
                        new_ics.append(str(resolved))
                if ok:
                    cal["icsPaths"] = new_ics
            if "addIcsPath" in payload and str(payload["addIcsPath"]).strip():
                resolved, text, err_ics = validate_source_file(str(payload["addIcsPath"]))
                if err_ics or resolved is None:
                    ok, message = False, err_ics
                else:
                    if str(resolved) not in cal["icsPaths"]:
                        cal["icsPaths"].append(str(resolved))
            if "removeIcsPath" in payload:
                rm_p = str(payload["removeIcsPath"]).strip()
                cal["icsPaths"] = [p for p in cal["icsPaths"] if p != rm_p]
            if "caldavUrl" in payload:
                url = str(payload["caldavUrl"] or "").strip()
                if url and not url.startswith("https://"):
                    ok, message = False, "CalDAV requiere https://."
                else:
                    cal["caldavUrl"] = url[:512]
            if "username" in payload:
                cal["username"] = str(payload["username"] or "").strip()[:160]
            if "password" in payload and str(payload["password"]):
                secs = _load_connector_secrets_unlocked()
                secs["caldav_password"] = str(payload["password"])
                _save_connector_secrets_unlocked(secs)
            if ok:
                events: list[dict[str, Any]] = list(cal.get("localEvents") or [])
                for p_str in cal["icsPaths"]:
                    res_p, txt_p, err_p = validate_source_file(p_str)
                    if not err_p and res_p is not None:
                        events.extend(_mc.parse_ics_text(txt_p, source_label=res_p.name))
                cal["events"] = sorted(events, key=lambda e: (e.get("date") or "", e.get("time") or ""))[: _mc.MAX_CALENDAR_EVENTS]
                cal["lastSyncAt"] = now_iso()
                cal["status"] = f"{len(cal['events'])} eventos locales" if cal["enabled"] else "En pausa"
                save_connectors_unlocked(cfg)
                _rebuild_search_index_unlocked(state)
                if not message:
                    message = f"Calendario actualizado ({len(cal['events'])} eventos)."

        elif op == "sync_calendar":
            cfg = load_connectors_unlocked()
            cal = cfg["calendar"]
            events = list(cal.get("localEvents") or [])
            for p_str in cal.get("icsPaths") or []:
                res_p, txt_p, err_p = validate_source_file(p_str)
                if not err_p and res_p is not None:
                    events.extend(_mc.parse_ics_text(txt_p, source_label=res_p.name))
            if cal.get("caldavUrl"):
                secs = _load_connector_secrets_unlocked()
                try:
                    events.extend(_mc.fetch_caldav_events(cal["caldavUrl"], cal.get("username", ""), secs.get("caldav_password", "")))
                except Exception as exc:
                    ok, message = False, f"Error CalDAV: {exc}"
            if ok:
                cal["enabled"] = True
                cal["events"] = sorted(events, key=lambda e: (e.get("date") or "", e.get("time") or ""))[: _mc.MAX_CALENDAR_EVENTS]
                cal["lastSyncAt"] = now_iso()
                cal["status"] = f"{len(cal['events'])} eventos sincronizados"
                save_connectors_unlocked(cfg)
                _rebuild_search_index_unlocked(state)
                append_jsonl(audit_file_path(), {"id": "aud-" + uuid.uuid4().hex[:8], "timestamp": now_iso(), "actionType": "sync_calendar", "title": "Sincronizar calendario", "decision": "approved", "preview": cal["status"], "result": "OK", "sessionId": state["activeSessionId"]})
                message = f"Calendario sincronizado: {len(cal['events'])} eventos."

        elif op == "add_calendar_event":
            title = _clean_plain(payload.get("title") or "", 120)
            date_iso = _clean_plain(payload.get("date") or "", 16)
            time_str = _clean_plain(payload.get("time") or "09:00", 10)
            loc = _clean_plain(payload.get("location") or "", 120)
            dur = max(15, min(720, int(payload.get("durationMin") or 60)))
            if not title or not re.fullmatch(r"\d{4}-\d{2}-\d{2}", date_iso):
                ok, message = False, "Indica título y fecha válida (YYYY-MM-DD)."
            else:
                cat = str(payload.get("category") or "work").strip().lower()
                if cat not in VALID_PILLARS:
                    cat = "work"
                cfg = load_connectors_unlocked()
                cal = cfg["calendar"]
                cal["enabled"] = True
                ev = {
                    "id": "lev-" + uuid.uuid4().hex[:8],
                    "title": title,
                    "date": date_iso,
                    "time": time_str if re.fullmatch(r"\d{2}:\d{2}", time_str) else "09:00",
                    "durationMin": dur,
                    "category": cat,
                    "allDay": False,
                    "location": loc,
                    "description": "",
                    "source": cfg.get("ecosystem", "omarchy").capitalize(),
                    "local": True,
                }
                local_evs = list(cal.get("localEvents") or [])
                local_evs.append(ev)
                cal["localEvents"] = local_evs[: _mc.MAX_CALENDAR_EVENTS]
                merged = [e for e in (cal.get("events") or []) if not e.get("local")] + cal["localEvents"]
                cal["events"] = sorted(merged, key=lambda e: (e.get("date") or "", e.get("time") or ""))[: _mc.MAX_CALENDAR_EVENTS]
                cal["status"] = f"{len(cal['events'])} eventos"
                save_connectors_unlocked(cfg)
                _rebuild_search_index_unlocked(state)
                message = f"Evento «{title}» añadido al {date_iso}."

        elif op == "move_calendar_event":
            ev_id = str(payload.get("eventId") or "").strip()
            new_date = _clean_plain(payload.get("date") or "", 16)
            new_time = _clean_plain(payload.get("time") or "", 10)
            cfg = load_connectors_unlocked()
            cal = cfg["calendar"]
            target = next((e for e in (cal.get("localEvents") or []) if e.get("id") == ev_id), None)
            if target is None:
                # Copy external event into local override or fail gracefully if unknown
                ext = next((e for e in (cal.get("events") or []) if e.get("id") == ev_id), None)
                if ext is None:
                    ok, message = False, "Evento no encontrado."
                else:
                    if re.fullmatch(r"\d{4}-\d{2}-\d{2}", new_date):
                        ext["date"] = new_date
                    if re.fullmatch(r"\d{2}:\d{2}", new_time):
                        ext["time"] = new_time
                    cal["events"] = sorted(cal["events"], key=lambda e: (e.get("date") or "", e.get("time") or ""))
                    save_connectors_unlocked(cfg)
                    _rebuild_search_index_unlocked(state)
                    message = f"Evento movido a {ext.get('date')} {ext.get('time', '')}."
            else:
                if re.fullmatch(r"\d{4}-\d{2}-\d{2}", new_date):
                    target["date"] = new_date
                if re.fullmatch(r"\d{2}:\d{2}", new_time):
                    target["time"] = new_time
                merged = [e for e in (cal.get("events") or []) if not e.get("local")] + list(cal.get("localEvents") or [])
                cal["events"] = sorted(merged, key=lambda e: (e.get("date") or "", e.get("time") or ""))[: _mc.MAX_CALENDAR_EVENTS]
                save_connectors_unlocked(cfg)
                _rebuild_search_index_unlocked(state)
                message = f"Evento movido a {target.get('date')} {target.get('time', '')}."

        elif op == "delete_calendar_event":
            ev_id = str(payload.get("eventId") or "").strip()
            cfg = load_connectors_unlocked()
            cal = cfg["calendar"]
            before = len(cal.get("localEvents") or [])
            cal["localEvents"] = [e for e in (cal.get("localEvents") or []) if e.get("id") != ev_id]
            cal["events"] = [e for e in (cal.get("events") or []) if e.get("id") != ev_id]
            if len(cal["localEvents"]) == before and len(cal["events"]) == before:
                ok, message = False, "Solo se pueden eliminar eventos locales o cargados."
            else:
                save_connectors_unlocked(cfg)
                _rebuild_search_index_unlocked(state)
                message = "Evento eliminado del calendario."

        elif op == "configure_contacts":
            cfg = load_connectors_unlocked()
            cnt = cfg["contacts"]
            if "enabled" in payload:
                cnt["enabled"] = bool(payload["enabled"])
            if "localVcfPaths" in payload and isinstance(payload["localVcfPaths"], list):
                new_vcf: list[str] = []
                for item_p in payload["localVcfPaths"]:
                    raw_p = str(item_p or "").strip()
                    if not raw_p:
                        continue
                    resolved, _, err_v = validate_source_file(raw_p)
                    if err_v or resolved is None:
                        ok, message = False, err_v
                        break
                    if str(resolved) not in new_vcf:
                        new_vcf.append(str(resolved))
                if ok:
                    cnt["vcfPaths"] = new_vcf
            if "addVcfPath" in payload and str(payload["addVcfPath"]).strip():
                resolved, text, err_v = validate_source_file(str(payload["addVcfPath"]))
                if err_v or resolved is None:
                    ok, message = False, err_v
                else:
                    if str(resolved) not in cnt["vcfPaths"]:
                        cnt["vcfPaths"].append(str(resolved))
            if "removeVcfPath" in payload:
                rm_p = str(payload["removeVcfPath"]).strip()
                cnt["vcfPaths"] = [p for p in cnt["vcfPaths"] if p != rm_p]
            if "carddavUrl" in payload:
                url = str(payload["carddavUrl"] or "").strip()
                if url and not url.startswith("https://"):
                    ok, message = False, "CardDAV requiere https://."
                else:
                    cnt["carddavUrl"] = url[:512]
            if "username" in payload:
                cnt["username"] = str(payload["username"] or "").strip()[:160]
            if "password" in payload and str(payload["password"]):
                secs = _load_connector_secrets_unlocked()
                secs["carddav_password"] = str(payload["password"])
                _save_connector_secrets_unlocked(secs)
            if ok:
                items: list[dict[str, Any]] = []
                for p_str in cnt["vcfPaths"]:
                    res_p, txt_p, err_p = validate_source_file(p_str)
                    if not err_p and res_p is not None:
                        items.extend(_mc.parse_vcf_text(txt_p, source_label=res_p.name))
                cnt["items"] = items[: _mc.MAX_CONTACTS]
                cnt["lastSyncAt"] = now_iso()
                cnt["status"] = f"{len(cnt['items'])} contactos locales" if cnt["enabled"] else "En pausa"
                save_connectors_unlocked(cfg)
                _rebuild_search_index_unlocked(state)
                message = f"Contactos actualizados ({len(cnt['items'])})."

        elif op == "sync_contacts":
            cfg = load_connectors_unlocked()
            cnt = cfg["contacts"]
            items = []
            for p_str in cnt.get("vcfPaths") or []:
                res_p, txt_p, err_p = validate_source_file(p_str)
                if not err_p and res_p is not None:
                    items.extend(_mc.parse_vcf_text(txt_p, source_label=res_p.name))
            if cnt.get("carddavUrl"):
                secs = _load_connector_secrets_unlocked()
                try:
                    items.extend(_mc.fetch_carddav_contacts(cnt["carddavUrl"], cnt.get("username", ""), secs.get("carddav_password", "")))
                except Exception as exc:
                    ok, message = False, f"Error CardDAV: {exc}"
            if ok:
                cnt["enabled"] = True
                cnt["items"] = items[: _mc.MAX_CONTACTS]
                cnt["lastSyncAt"] = now_iso()
                cnt["status"] = f"{len(cnt['items'])} contactos sincronizados"
                save_connectors_unlocked(cfg)
                _rebuild_search_index_unlocked(state)
                append_jsonl(audit_file_path(), {"id": "aud-" + uuid.uuid4().hex[:8], "timestamp": now_iso(), "actionType": "sync_contacts", "title": "Sincronizar contactos", "decision": "approved", "preview": cnt["status"], "result": "OK", "sessionId": state["activeSessionId"]})
                message = f"Contactos sincronizados: {len(cnt['items'])}."

        elif op == "configure_photos":
            cfg = load_connectors_unlocked()
            pho = cfg["photos"]
            if "enabled" in payload:
                pho["enabled"] = bool(payload["enabled"])
            if "folders" in payload and isinstance(payload["folders"], list):
                new_folders: list[str] = []
                for raw_f in payload["folders"]:
                    f_str = str(raw_f or "").strip()
                    if not f_str:
                        continue
                    cand = Path(f_str).expanduser()
                    if not cand.is_absolute():
                        cand = home_dir() / cand
                    try:
                        res_d = cand.resolve(strict=True)
                    except OSError:
                        ok, message = False, "La carpeta de fotos no existe."
                        break
                    blk = is_blocked_source_path(res_d)
                    if blk or not res_d.is_dir():
                        ok, message = False, blk or "Selecciona una carpeta válida."
                        break
                    if str(res_d) not in new_folders:
                        new_folders.append(str(res_d))
                if ok:
                    pho["folders"] = new_folders
            if "addFolder" in payload and str(payload["addFolder"]).strip():
                cand = Path(str(payload["addFolder"]).strip()).expanduser()
                if not cand.is_absolute():
                    cand = home_dir() / cand
                try:
                    res_d = cand.resolve(strict=True)
                except OSError:
                    ok, message = False, "La carpeta de fotos no existe."
                else:
                    blk = is_blocked_source_path(res_d)
                    if blk or not res_d.is_dir():
                        ok, message = False, blk or "Selecciona una carpeta válida."
                    elif str(res_d) not in pho["folders"]:
                        pho["folders"].append(str(res_d))
            if "removeFolder" in payload:
                rm_f = str(payload["removeFolder"]).strip()
                pho["folders"] = [f for f in pho["folders"] if f != rm_f]
            if ok:
                p_items, p_warns = _mc.scan_photo_folders(pho["folders"], is_blocked_source_path, home_dir)
                pho["items"] = p_items
                pho["lastSyncAt"] = now_iso()
                pho["status"] = f"{len(p_items)} fotos indexadas" if pho["enabled"] else "En pausa"
                save_connectors_unlocked(cfg)
                _rebuild_search_index_unlocked(state)
                message = f"Índice de fotos actualizado ({len(p_items)})." + (f" ({p_warns[0]})" if p_warns else "")

        elif op == "add_habit":
            hname = _clean_plain(payload.get("name") or "", 80)
            hpillar = str(payload.get("pillar") or "personal").strip().lower()
            if hpillar not in VALID_PILLARS:
                hpillar = "personal"
            hcolor = str(payload.get("color") or "#f35b36").strip()
            if not re.fullmatch(r"#[0-9a-fA-F]{6}", hcolor):
                hcolor = "#f35b36"
            if not hname:
                ok, message = False, "Indica un nombre para el hábito."
            else:
                hab = {"id": "hab-" + uuid.uuid4().hex[:8], "name": hname, "pillar": hpillar, "color": hcolor, "daysCompleted": []}
                state["habits"] = (state.get("habits", []) + [hab])[:24]
                message = f"Hábito «{hname}» añadido."

        elif op == "toggle_habit_day":
            hid = str(payload.get("habitId") or "").strip()
            d_iso = _clean_plain(payload.get("date") or "", 16)
            hab = next((h for h in state.get("habits", []) if h.get("id") == hid), None)
            if not hab or not re.fullmatch(r"\d{4}-\d{2}-\d{2}", d_iso):
                ok, message = False, "Hábito o fecha inválida."
            else:
                days = list(hab.get("daysCompleted") or [])
                if d_iso in days:
                    days = [d for d in days if d != d_iso]
                else:
                    days = (days + [d_iso])[-120:]
                hab["daysCompleted"] = days
                message = ""

        elif op == "delete_habit":
            hid = str(payload.get("habitId") or "").strip()
            before = len(state.get("habits", []))
            state["habits"] = [h for h in state.get("habits", []) if h.get("id") != hid]
            if len(state["habits"]) == before:
                ok, message = False, "Hábito no encontrado."
            else:
                message = "Hábito eliminado."

        elif op == "log_pomodoro":
            mins = max(1, min(180, int(payload.get("minutes") or 25)))
            label = _clean_plain(payload.get("label") or "Enfoque", 60) or "Enfoque"
            d_iso = _clean_plain(payload.get("date") or "", 16)
            if not re.fullmatch(r"\d{4}-\d{2}-\d{2}", d_iso):
                d_iso = dt.date.today().isoformat()
            pomo = state.setdefault("pomodoro", {"sessions": []})
            pomo["sessions"] = ([{"date": d_iso, "minutes": mins, "label": label}] + list(pomo.get("sessions") or []))[:120]
            message = f"Sesión Pomodoro de {mins}m registrada."

        elif op == "add_finance_entry":
            ftitle = _clean_plain(payload.get("title") or "", 100)
            kind = "income" if str(payload.get("kind") or "") == "income" else "expense"
            amt = round(max(0.0, float(payload.get("amount") or 0.0)), 2)
            cat = _clean_plain(payload.get("category") or "General", 40) or "General"
            fdate = _clean_plain(payload.get("date") or "", 16)
            if not re.fullmatch(r"\d{4}-\d{2}-\d{2}", fdate):
                fdate = dt.date.today().isoformat()
            if not ftitle or amt <= 0:
                ok, message = False, "Indica concepto y monto positivo."
            else:
                fin = state.setdefault("finance", {"entries": [], "watchlist": []})
                entry = {"id": "fin-" + uuid.uuid4().hex[:8], "kind": kind, "title": ftitle, "amount": amt, "category": cat, "date": fdate}
                fin["entries"] = ([entry] + list(fin.get("entries") or []))[:200]
                message = f"Movimiento «{ftitle}» guardado."

        elif op == "delete_finance_entry":
            fid = str(payload.get("entryId") or "").strip()
            fin = state.setdefault("finance", {"entries": [], "watchlist": []})
            before = len(fin.get("entries") or [])
            fin["entries"] = [e for e in (fin.get("entries") or []) if e.get("id") != fid]
            if len(fin["entries"]) == before:
                ok, message = False, "Movimiento no encontrado."
            else:
                message = "Movimiento eliminado."

        elif op == "upsert_finance_asset":
            sym = _clean_plain(payload.get("symbol") or "", 16).upper()
            name = _clean_plain(payload.get("name") or sym, 60) or sym
            amt = round(max(0.0, float(payload.get("amount") or 0.0)), 6)
            unit_p = round(max(0.0, float(payload.get("unitPrice") or 0.0)), 2)
            if not sym:
                ok, message = False, "Indica el símbolo del activo (ej. BTC, ETF)."
            else:
                fin = state.setdefault("finance", {"entries": [], "watchlist": []})
                wl = list(fin.get("watchlist") or [])
                existing = next((a for a in wl if a.get("symbol") == sym), None)
                if existing:
                    existing["name"] = name
                    existing["amount"] = amt
                    existing["unitPrice"] = unit_p
                else:
                    wl.append({"id": "ast-" + uuid.uuid4().hex[:8], "symbol": sym, "name": name, "amount": amt, "unitPrice": unit_p})
                fin["watchlist"] = wl[:24]
                message = f"Activo {sym} actualizado."

        elif op == "delete_finance_asset":
            aid = str(payload.get("assetId") or "").strip()
            fin = state.setdefault("finance", {"entries": [], "watchlist": []})
            fin["watchlist"] = [a for a in (fin.get("watchlist") or []) if a.get("id") != aid]
            message = "Activo eliminado del monitor."

        elif op == "log_health_day":
            hdate = _clean_plain(payload.get("date") or "", 16)
            if not re.fullmatch(r"\d{4}-\d{2}-\d{2}", hdate):
                hdate = dt.date.today().isoformat()
            sleep_h = round(max(0.0, min(24.0, float(payload.get("sleepHours") or 0.0))), 1)
            steps = max(0, min(200000, int(payload.get("steps") or 0)))
            hr = max(0, min(240, int(payload.get("heartRate") or 0)))
            mood = _clean_plain(payload.get("mood") or "Bien", 24) or "Bien"
            hl = state.setdefault("health", {"entries": []})
            entries = [e for e in (hl.get("entries") or []) if e.get("date") != hdate]
            entries.append({"date": hdate, "sleepHours": sleep_h, "steps": steps, "heartRate": hr, "mood": mood})
            hl["entries"] = sorted(entries, key=lambda x: x["date"], reverse=True)[:60]
            message = f"Métricas de salud ({hdate}) registradas."

        elif op == "export_delta_backup":
            target_raw = _clean_plain(payload.get("targetDir") or "", 512)
            base_dir = data_dir() / "backups"
            if target_raw:
                cand, err = _resolve_local_file(target_raw) if Path(target_raw).is_file() else (Path(os.path.expanduser(target_raw)).resolve(), "")
                if err:
                    ok, message = False, err
                else:
                    blk = is_blocked_source_path(cand)
                    if blk:
                        ok, message = False, blk
                    else:
                        base_dir = cand
            if ok:
                base_dir.mkdir(parents=True, exist_ok=True)
                bk_cfg = state.setdefault("backups", {"lastBackupAt": "", "history": [], "fileHashes": {}})
                prev_hashes = dict(bk_cfg.get("fileHashes") or {})
                new_hashes: dict[str, str] = {}
                copied = 0
                skipped = 0
                snap_tag = dt.datetime.now().strftime("%Y%m%d-%H%M%S-%f")[:18]
                dest_dir = base_dir / f"delta-{snap_tag}"
                dest_dir.mkdir(parents=True, exist_ok=True)
                # Hash logical workspace state excluding backups metadata so consecutive delta runs don't self-dirty
                logical_state_bytes = json.dumps({k: v for k, v in state.items() if k != "backups"}, ensure_ascii=False, sort_keys=True).encode("utf-8")
                state_digest = hashlib.sha256(logical_state_bytes).hexdigest()
                new_hashes["state.json"] = state_digest
                if prev_hashes.get("state.json") == state_digest:
                    skipped += 1
                else:
                    atomic_write_text(dest_dir / "state.json", json.dumps(state, ensure_ascii=False, indent=2) + "\n")
                    copied += 1

                src_files = [connectors_file_path(), audit_file_path()]
                for folder in (notes_dir_path(), snippets_dir_path(), conversations_dir_path()):
                    if folder.exists():
                        src_files.extend([p for p in folder.iterdir() if p.is_file()])
                for fpath in src_files:
                    if not fpath.exists() or not fpath.is_file():
                        continue
                    rel = str(fpath.relative_to(data_dir())) if str(fpath).startswith(str(data_dir())) else fpath.name
                    digest = hashlib.sha256(fpath.read_bytes()).hexdigest()
                    new_hashes[rel] = digest
                    if prev_hashes.get(rel) == digest:
                        skipped += 1
                        continue
                    out_p = dest_dir / rel
                    out_p.parent.mkdir(parents=True, exist_ok=True)
                    shutil.copy2(fpath, out_p)
                    copied += 1
                manifest = {"createdAt": now_iso(), "copied": copied, "unchangedSkipped": skipped, "hashes": new_hashes}
                atomic_write_text(dest_dir / "manifest.json", json.dumps(manifest, ensure_ascii=False, indent=2) + "\n")
                bk_cfg["lastBackupAt"] = now_iso()
                bk_cfg["fileHashes"] = new_hashes
                bk_cfg["history"] = ([{"id": snap_tag, "createdAt": bk_cfg["lastBackupAt"], "path": str(dest_dir), "copied": copied, "unchanged": skipped}] + list(bk_cfg.get("history") or []))[:20]
                message = f"Respaldo incremental completado ({copied} modificado(s), {skipped} sin cambios)."

        elif op == "set_runtime_config":
            cfg = load_connectors_unlocked()
            rt_cfg = cfg.setdefault("runtimes", {"defaultRuntime": "auto", "authorized": {}, "executionMode": "isolated"})
            if "defaultRuntime" in payload:
                drt = str(payload.get("defaultRuntime") or "auto").strip().lower()
                if drt in VALID_RUNTIMES:
                    rt_cfg["defaultRuntime"] = drt
                    sess_id = str(payload.get("sessionId") or state["activeSessionId"])
                    sess = next((s for s in state["sessions"] if s["id"] == sess_id), None)
                    if sess:
                        sess["runtime"] = drt
            if "runtimeId" in payload and "authorized" in payload:
                rid_cfg = str(payload.get("runtimeId") or "").strip().lower()
                if rid_cfg in ("codex", "claude", "opencode", "gemini", "local"):
                    rt_cfg.setdefault("authorized", {})[rid_cfg] = bool(payload.get("authorized"))
            save_connectors_unlocked(cfg)
            message = "Configuración de motores Kurove AI actualizada."

        elif op == "wipe_all":
            for rtn in state.get("routines", []):
                _sync_routine_systemd(rtn, False)
            state = default_state()
            if audit_file_path().exists():
                audit_file_path().unlink()
            if connectors_file_path().exists():
                connectors_file_path().unlink()
            if connector_secrets_file_path().exists():
                connector_secrets_file_path().unlink()
            for folder in (notes_dir_path(), snippets_dir_path(), conversations_dir_path()):
                if folder.exists():
                    for file_item in folder.iterdir():
                        if file_item.is_file():
                            file_item.unlink()
            _delete_search_db()
            wiped = True
            message = "Historial local, notas, bandeja, rutinas, conectores y auditoría de Kurove AI eliminados."

        else:
            ok, message = False, f"Operación desconocida: {op}"

        if ok:
            save_state_unlocked(state)
            if not wiped and search_ops:
                _sync_search_mutation(state, lambda conn: [fn(conn) for fn in search_ops])
        elif search_ops:
            _sync_search_mutation(state, lambda conn: [fn(conn) for fn in search_ops])
        result = {"ok": ok, "message": message, "snapshot": build_snapshot(state, warning)}
        print(json.dumps(result, ensure_ascii=False))
    return 0 if ok else 1


def _read_stdin_json() -> tuple[dict[str, Any] | None, str]:
    line = sys.stdin.readline()
    if not line:
        return None, "No se recibieron datos de la consulta."
    try:
        req = json.loads(line)
        if not isinstance(req, dict):
            return None, "Solicitud JSON inválida."
        return req, ""
    except json.JSONDecodeError:
        return None, "Solicitud JSON inválida."


def cmd_run_turn(args: argparse.Namespace) -> int:
    ensure_private_dirs()
    if args.stdin_json:
        req, err = _read_stdin_json()
        if req is None:
            emit_event({"type": "error", "code": "bad_input", "message": err})
            return 1
    else:
        req = {"sessionId": args.session_id or "", "prompt": args.prompt or ""}

    user_prompt = str(req.get("prompt") or "").strip()[:MAX_PROMPT_CHARS]
    if not user_prompt:
        emit_event({"type": "error", "code": "empty_prompt", "message": "Escribe un mensaje antes de enviar."})
        return 1

    timeout_sec = int(req.get("timeoutSec") or os.environ.get("MAREA_CODEX_TIMEOUT") or DEFAULT_TIMEOUT_SEC)
    timeout_sec = max(1, min(600, timeout_sec))

    with state_lock():
        state, _warning = load_state_unlocked()
        runtimes = discover_runtimes()
        sid = str(req.get("sessionId") or state["activeSessionId"])
        sess = next((s for s in state["sessions"] if s["id"] == sid), state["sessions"][0])
        sid = sess["id"]
        role = next((r for r in state["roles"] if r["id"] == sess["roleId"]), state["roles"][0])
        requested_rt = str(req.get("runtime") or sess.get("runtime") or role.get("runtime") or "auto").strip().lower()
        target_rt, rt_obj = _resolve_target_runtime(requested_rt, runtimes)
        rt_ok = bool(rt_obj and (rt_obj.get("authorized") or rt_obj.get("ready")))
        if not rt_ok and not runtimes["codexReady"] and not os.environ.get("MAREA_ALLOW_FAKE_CODEX"):
            emit_event(
                {
                    "type": "error",
                    "code": "runtime_unavailable",
                    "message": "Ningún motor AI (Codex, Claude, OpenCode o Gemini) tiene sesión activa en este equipo.",
                }
            )
            return 1

        model = str(req.get("model") or sess.get("model") or role.get("model") or "").strip()
        effort = str(req.get("reasoningEffort") or sess.get("reasoningEffort") or role.get("reasoningEffort") or "medium")
        if effort not in ("low", "medium", "high"):
            effort = "medium"

        rt_models = {m["id"] for m in ((rt_obj or {}).get("models") or runtimes["models"])}
        if model and rt_models and model not in rt_models:
            model = str((rt_obj or {}).get("defaultModel") or "")

        context_block, sent_sources, ctx_warnings = prepare_context_block(
            state["sources"],
            sess["attachedSourceIds"],
            state=state,
            attached_conv_refs=sess.get("attachedConversationRefs"),
            user_prompt=user_prompt,
        )
        prompt_payload = build_prompt_payload(role, sess["messages"], user_prompt, context_block)

    rt_label = str((rt_obj or {}).get("name") or target_rt.capitalize())
    model_label = model or str((rt_obj or {}).get("defaultModel") or runtimes["defaultModel"] or "predeterminado")
    emit_event(
        {
            "type": "status",
            "runtime": target_rt,
            "message": f"Consultando {rt_label} con {role['name']} ({model_label})…",
            "warnings": ctx_warnings,
            "sentSources": sent_sources,
        }
    )

    outcome, payload_text, _detail = _execute_runtime_prompt(
        target_rt,
        prompt_payload,
        model=model,
        effort=effort,
        timeout_sec=timeout_sec,
        on_live_note=lambda note: emit_event({"type": "status", "message": f"{role['name']}: {note}"}),
        on_delta=lambda chunk, acc_len: emit_event(
            {
                "type": "delta",
                "text": chunk,
                "roleId": role["id"],
                "roleName": role["name"],
                "runtime": target_rt,
                "step": 1,
                "accumulatedLength": acc_len,
            }
        ),
    )

    if outcome == "cancelled":
        emit_event({"type": "cancelled", "message": payload_text})
        return 130
    if outcome == "timeout":
        emit_event({"type": "error", "code": "timeout", "message": payload_text})
        return 124
    if outcome != "ok":
        emit_event({"type": "error", "code": "runtime_error", "message": payload_text})
        return 1

    snapshot, assistant_msg, approval_record = _record_turn_outcome(
        sid=sid,
        role=role,
        user_prompt=user_prompt,
        raw_answer=payload_text,
        model_used=f"{target_rt}:{model_label}" if target_rt != "codex" else (model or runtimes["defaultModel"]),
        sent_sources=sent_sources,
    )
    emit_event(
        {
            "type": "done",
            "snapshot": snapshot,
            "assistantMessage": assistant_msg,
            "proposedApproval": approval_record,
        }
    )
    return 0


def _extract_orchestration_plan(raw_text: str, specialists: list[dict[str, Any]], user_prompt: str) -> dict[str, str]:
    tasks: dict[str, str] = {}
    match = re.search(r"<kurove_plan>\s*(\[.*?\])\s*</kurove_plan>", raw_text, re.DOTALL)
    if match:
        try:
            items = json.loads(match.group(1))
            if isinstance(items, list):
                valid_ids = {r["id"] for r in specialists}
                for it in items:
                    if isinstance(it, dict):
                        rid = str(it.get("roleId") or "").strip()
                        task = _clean_plain(it.get("task") or "", 600)
                        if rid in valid_ids and task:
                            tasks[rid] = task
        except json.JSONDecodeError:
            pass
    for sp in specialists:
        if sp["id"] not in tasks:
            tasks[sp["id"]] = (
                f"Objetivo principal: {user_prompt}\n"
                f"Analiza y resuelve la parte que corresponde a tu especialidad ({sp['title']}). Sé concreto, técnico y verificable."
            )
    return tasks


def cmd_run_room(args: argparse.Namespace) -> int:
    ensure_private_dirs()
    req, err = _read_stdin_json()
    if req is None:
        emit_event({"type": "error", "code": "bad_input", "message": err})
        return 1

    user_prompt = str(req.get("prompt") or "").strip()[:MAX_PROMPT_CHARS]
    if not user_prompt:
        emit_event({"type": "error", "code": "empty_prompt", "message": "Escribe un objetivo para la sala."})
        return 1

    timeout_sec = int(req.get("timeoutSec") or os.environ.get("MAREA_CODEX_TIMEOUT") or DEFAULT_TIMEOUT_SEC)
    timeout_sec = max(5, min(600, timeout_sec))
    mode = str(req.get("mode") or "sequential").strip().lower()
    if mode not in ("sequential", "orchestrate"):
        mode = "sequential"

    with state_lock():
        state, _warning = load_state_unlocked()
        runtimes = discover_runtimes()
        if not runtimes.get("anyReady") and not runtimes["codexReady"] and not os.environ.get("MAREA_ALLOW_FAKE_CODEX"):
            emit_event(
                {
                    "type": "error",
                    "code": "runtime_unavailable",
                    "message": "Ningún motor AI tiene una sesión activa en este equipo.",
                }
            )
            return 1

        sid = str(req.get("sessionId") or state["activeSessionId"])
        sess = next((s for s in state["sessions"] if s["id"] == sid), state["sessions"][0])
        sid = sess["id"]

        by_rid = {r["id"]: r for r in state["roles"]}
        requested_ids = [str(r) for r in (req.get("roleIds") or []) if str(r) in by_rid]
        room_roles: list[dict[str, Any]] = []
        seen_rids = set()
        for rid in requested_ids:
            if rid not in seen_rids:
                seen_rids.add(rid)
                room_roles.append(by_rid[rid])
        if len(room_roles) < 2:
            for candidate in state["roles"]:
                if candidate["id"] not in seen_rids:
                    seen_rids.add(candidate["id"])
                    room_roles.append(candidate)
                if len(room_roles) >= 2:
                    break
        room_roles = room_roles[:5]
        if len(room_roles) < 2:
            emit_event({"type": "error", "code": "need_roles", "message": "Crea o activa al menos 2 roles para usar una Sala."})
            return 1

        override_rt = str(req.get("runtime") or sess.get("runtime") or "auto").strip().lower()
        override_model = str(req.get("model") or "").strip()
        override_effort = str(req.get("reasoningEffort") or "").strip()
        context_block, sent_sources, ctx_warnings = prepare_context_block(
            state["sources"],
            sess["attachedSourceIds"],
            state=state,
            attached_conv_refs=sess.get("attachedConversationRefs"),
            user_prompt=user_prompt,
        )
        history_copy = list(sess["messages"])

    start_ts = dt.datetime.now().timestamp()

    if mode == "orchestrate":
        lead_role = next((r for r in room_roles if r["id"] == DEFAULT_ROLE_ID), by_rid.get(DEFAULT_ROLE_ID) or room_roles[-1])
        specialists = [r for r in room_roles if r["id"] != lead_role["id"]]
        if not specialists:
            specialists = room_roles[:-1]
        ordered_roles = specialists + [lead_role]
        emit_event(
            {
                "type": "room_start",
                "mode": "orchestrate",
                "roles": [{"id": r["id"], "name": r["name"], "title": r["title"], "glyph": r["glyph"]} for r in ordered_roles],
                "warnings": ctx_warnings,
                "sentSources": sent_sources,
            }
        )

        # Phase 1: Coordinator decomposes goal for specialist subagents.
        spec_desc = "\n".join(f'- roleId="{s["id"]}" ({s["name"]}): {s["title"]}' for s in specialists)
        plan_prompt = (
            f"Divide el siguiente objetivo en subtareas concretas y complementarias para estos subagentes:\n{spec_desc}\n\n"
            f"Objetivo del usuario: {user_prompt}\n\n"
            'Responde SOLO con un bloque XML exacto: <kurove_plan>[{"roleId":"...","task":"..."}]</kurove_plan>'
        )
        lead_rt, lead_rt_obj = _resolve_target_runtime(
            override_rt if override_rt != "auto" else str(lead_role.get("runtime") or "auto"),
            runtimes,
        )
        lead_model = override_model or str(lead_role.get("model") or sess.get("model") or "")
        lead_valid = {m["id"] for m in ((lead_rt_obj or {}).get("models") or runtimes["models"])}
        if lead_model and lead_valid and lead_model not in lead_valid:
            lead_model = str((lead_rt_obj or {}).get("defaultModel") or "")

        emit_event({
            "type": "room_step",
            "step": 0,
            "total": len(ordered_roles),
            "roleId": lead_role["id"],
            "roleName": lead_role["name"],
            "glyph": lead_role["glyph"],
            "message": f"Orquesta: {lead_role['name']} planificando subtareas para {len(specialists)} subagentes…",
        })
        plan_outcome, plan_text, _ = _execute_runtime_prompt(
            lead_rt,
            build_prompt_payload(lead_role, [], plan_prompt, context_block, allow_structured_outputs=False),
            model=lead_model,
            effort="low",
            timeout_sec=min(25, max(8, int(timeout_sec * 0.25))),
        )
        if plan_outcome == "cancelled":
            emit_event({"type": "cancelled", "message": "Orquesta cancelada por el usuario."})
            return 130
        assigned_tasks = _extract_orchestration_plan(plan_text if plan_outcome == "ok" else "", specialists, user_prompt)

        # Phase 2: Parallel execution of specialist subagents.
        cancel_ev = threading.Event()
        prev_term = signal.signal(signal.SIGTERM, lambda _s, _f: cancel_ev.set())
        prev_int = signal.signal(signal.SIGINT, lambda _s, _f: cancel_ev.set())

        def _run_subagent(idx_sp: int, sp_role: dict[str, Any]) -> tuple[int, str, dict[str, Any] | None, str]:
            t0 = dt.datetime.now().timestamp()
            sp_rt_req = override_rt if override_rt != "auto" else str(sp_role.get("runtime") or "auto")
            sp_rt, sp_rt_obj = _resolve_target_runtime(sp_rt_req, runtimes)
            sp_model = override_model or str(sp_role.get("model") or sess.get("model") or "").strip()
            sp_valid = {m["id"] for m in ((sp_rt_obj or {}).get("models") or runtimes["models"])}
            if sp_model and sp_valid and sp_model not in sp_valid:
                sp_model = str((sp_rt_obj or {}).get("defaultModel") or "")
            sp_effort = override_effort or str(sp_role.get("reasoningEffort") or sess.get("reasoningEffort") or "medium")
            if sp_effort not in ("low", "medium", "high"):
                sp_effort = "medium"

            emit_event({
                "type": "room_step",
                "step": idx_sp + 1,
                "total": len(ordered_roles),
                "roleId": sp_role["id"],
                "roleName": sp_role["name"],
                "glyph": sp_role["glyph"],
                "runtime": sp_rt,
                "message": f"Subagente {sp_role['name']} ({sp_rt}) ejecutando en paralelo…",
            })
            sub_prompt = (
                f"{assigned_tasks[sp_role['id']]}\n\n"
                "(Responde con tu análisis especializado en máximo 10 líneas claras y accionables.)"
            )
            payload_sub = build_prompt_payload(
                sp_role, history_copy[-4:], sub_prompt, context_block, allow_structured_outputs=False
            )
            remaining_sub = int(max(5, timeout_sec - (dt.datetime.now().timestamp() - start_ts)))
            out_code, out_txt, _ = _execute_runtime_prompt(
                sp_rt,
                payload_sub,
                model=sp_model,
                effort=sp_effort,
                timeout_sec=remaining_sub,
                cancel_event=cancel_ev,
            )
            elapsed_ms = int((dt.datetime.now().timestamp() - t0) * 1000)
            if out_code != "ok":
                return idx_sp, out_code, None, out_txt
            clean_sub, _, _ = parse_structured_tags(out_txt)
            contrib = {
                "roleId": sp_role["id"],
                "roleName": sp_role["name"],
                "glyph": sp_role["glyph"],
                "runtime": sp_rt,
                "model": sp_model or str((sp_rt_obj or {}).get("defaultModel") or runtimes["defaultModel"]),
                "durationMs": elapsed_ms,
                "text": (clean_sub or out_txt)[:6000],
            }
            emit_event({
                "type": "room_contribution",
                "step": idx_sp + 1,
                "total": len(ordered_roles),
                "contribution": contrib,
            })
            return idx_sp, "ok", contrib, ""

        results_map: dict[int, dict[str, Any]] = {}
        try:
            with concurrent.futures.ThreadPoolExecutor(max_workers=min(4, len(specialists))) as pool:
                futs = [pool.submit(_run_subagent, idx, sp) for idx, sp in enumerate(specialists)]
                for fut in concurrent.futures.as_completed(futs):
                    idx_res, res_code, res_contrib, res_err = fut.result()
                    if res_code == "cancelled" or cancel_ev.is_set():
                        cancel_ev.set()
                        emit_event({"type": "cancelled", "message": "Orquesta cancelada por el usuario."})
                        return 130
                    if res_code == "timeout":
                        cancel_ev.set()
                        emit_event({"type": "error", "code": "timeout", "message": res_err})
                        return 124
                    if res_code != "ok" or res_contrib is None:
                        cancel_ev.set()
                        emit_event({"type": "error", "code": "runtime_error", "message": f"{specialists[idx_res]['name']}: {res_err}"})
                        return 1
                    results_map[idx_res] = res_contrib
        finally:
            signal.signal(signal.SIGTERM, prev_term)
            signal.signal(signal.SIGINT, prev_int)

        contributions = [results_map[i] for i in range(len(specialists))]

        # Phase 3: Lead Coordinator synthesizes subagent outputs.
        emit_event({
            "type": "room_step",
            "step": len(ordered_roles),
            "total": len(ordered_roles),
            "roleId": lead_role["id"],
            "roleName": lead_role["name"],
            "glyph": lead_role["glyph"],
            "runtime": lead_rt,
            "message": f"Síntesis final: {lead_role['name']} integrando {len(contributions)} reportes…",
        })
        reports_xml = "<reportes_subagentes>\n" + "\n\n".join(
            f"[{c['roleName']} · {c.get('runtime', 'codex')} · {c.get('durationMs', 0)}ms]\n{c['text']}"
            for c in contributions
        ) + "\n</reportes_subagentes>"
        synth_prompt = (
            f"{user_prompt}\n\n"
            "(Integra los reportes paralelos de tus subagentes en una solución maestra clara, coherente y accionable. "
            "Si corresponde, incluye un bloque <marea_canvas> o una propuesta <marea_action>.)"
        )
        synth_payload = build_prompt_payload(
            lead_role, history_copy, synth_prompt, context_block,
            extra_room_block=reports_xml, allow_structured_outputs=True,
        )
        remaining_final = int(max(5, timeout_sec - (dt.datetime.now().timestamp() - start_ts)))
        lead_effort = override_effort or str(lead_role.get("reasoningEffort") or sess.get("reasoningEffort") or "medium")
        if lead_effort not in ("low", "medium", "high"):
            lead_effort = "medium"

        outcome, text_out, _ = _execute_runtime_prompt(
            lead_rt,
            synth_payload,
            model=lead_model,
            effort=lead_effort,
            timeout_sec=remaining_final,
            on_live_note=lambda note: emit_event({"type": "status", "message": f"{lead_role['name']}: {note}"}),
            on_delta=lambda chunk, acc_len: emit_event({
                "type": "delta",
                "text": chunk,
                "roleId": lead_role["id"],
                "roleName": lead_role["name"],
                "runtime": lead_rt,
                "step": len(ordered_roles),
                "accumulatedLength": acc_len,
            }),
        )
        if outcome == "cancelled":
            emit_event({"type": "cancelled", "message": "Orquesta cancelada por el usuario."})
            return 130
        if outcome == "timeout":
            emit_event({"type": "error", "code": "timeout", "message": text_out})
            return 124
        if outcome != "ok":
            emit_event({"type": "error", "code": "runtime_error", "message": f"{lead_role['name']}: {text_out}"})
            return 1

        clean_final, _, _ = parse_structured_tags(text_out)
        lead_contrib = {
            "roleId": lead_role["id"],
            "roleName": lead_role["name"],
            "glyph": lead_role["glyph"],
            "runtime": lead_rt,
            "model": lead_model or str((lead_rt_obj or {}).get("defaultModel") or runtimes["defaultModel"]),
            "text": (clean_final or text_out)[:6000],
        }
        contributions.append(lead_contrib)
        emit_event({
            "type": "room_contribution",
            "step": len(ordered_roles),
            "total": len(ordered_roles),
            "contribution": lead_contrib,
        })
        snapshot, assistant_msg, approval_record = _record_turn_outcome(
            sid=sid,
            role=lead_role,
            user_prompt=user_prompt,
            raw_answer=text_out,
            model_used=f"{lead_rt}:{lead_contrib['model']}" if lead_rt != "codex" else lead_contrib["model"],
            sent_sources=sent_sources,
            room_contributions=contributions,
        )
        emit_event({
            "type": "done",
            "snapshot": snapshot,
            "assistantMessage": assistant_msg,
            "proposedApproval": approval_record,
        })
        return 0

    # Sequential Sala mode (preserves full backward compatibility + multi-runtime routing).
    emit_event(
        {
            "type": "room_start",
            "mode": "sequential",
            "roles": [{"id": r["id"], "name": r["name"], "title": r["title"], "glyph": r["glyph"]} for r in room_roles],
            "warnings": ctx_warnings,
            "sentSources": sent_sources,
        }
    )

    contributions = []
    text_out = ""
    for idx, role in enumerate(room_roles):
        elapsed = dt.datetime.now().timestamp() - start_ts
        remaining = int(max(1, timeout_sec - elapsed))
        if elapsed >= timeout_sec:
            emit_event({"type": "error", "code": "timeout", "message": f"La sala superó el tiempo límite ({timeout_sec} s)."})
            return 124

        role_rt_req = override_rt if override_rt != "auto" else str(role.get("runtime") or "auto")
        role_rt, role_rt_obj = _resolve_target_runtime(role_rt_req, runtimes)
        is_final = idx == len(room_roles) - 1
        emit_event(
            {
                "type": "room_step",
                "step": idx + 1,
                "total": len(room_roles),
                "roleId": role["id"],
                "roleName": role["name"],
                "glyph": role["glyph"],
                "runtime": role_rt,
                "message": (
                    f"Sala ({idx + 1}/{len(room_roles)}): {role['name']} "
                    + ("integrando síntesis final…" if is_final else "aportando su perspectiva…")
                ),
            }
        )

        room_block = ""
        if contributions:
            lines = [f"[{c['roleName']}]\n{c['text']}" for c in contributions]
            room_block = "<aportes_previos_de_sala>\n" + "\n\n".join(lines) + "\n</aportes_previos_de_sala>"

        if is_final:
            role_prompt = (
                f"{user_prompt}\n\n"
                "(Como cierre de la sala, integra los puntos clave de los roles anteriores en una respuesta clara y útil.)"
            )
        else:
            role_prompt = (
                f"{user_prompt}\n\n"
                "(Participas en una sala colaborativa. Aporta un análisis breve y específico desde tu rol en máx. 6 líneas.)"
            )

        payload_txt = build_prompt_payload(
            role,
            history_copy,
            role_prompt,
            context_block,
            extra_room_block=room_block,
            allow_structured_outputs=is_final,
        )

        model = override_model or str(role.get("model") or sess.get("model") or "").strip()
        valid_models = {m["id"] for m in ((role_rt_obj or {}).get("models") or runtimes["models"])}
        if model and valid_models and model not in valid_models:
            model = ""
        effort = override_effort or str(role.get("reasoningEffort") or sess.get("reasoningEffort") or "medium")
        if effort not in ("low", "medium", "high"):
            effort = "medium"

        outcome, text_out, _detail = _execute_runtime_prompt(
            role_rt,
            payload_txt,
            model=model,
            effort=effort,
            timeout_sec=remaining,
            on_live_note=lambda note, r=role: emit_event({"type": "status", "message": f"{r['name']}: {note}"}),
            on_delta=lambda chunk, acc_len, r=role, step_n=idx + 1, rt=role_rt: emit_event(
                {
                    "type": "delta",
                    "text": chunk,
                    "roleId": r["id"],
                    "roleName": r["name"],
                    "runtime": rt,
                    "step": step_n,
                    "accumulatedLength": acc_len,
                }
            ),
        )
        if outcome == "cancelled":
            emit_event({"type": "cancelled", "message": "Sala cancelada por el usuario."})
            return 130
        if outcome == "timeout":
            emit_event({"type": "error", "code": "timeout", "message": text_out})
            return 124
        if outcome != "ok":
            emit_event({"type": "error", "code": "runtime_error", "message": f"{role['name']}: {text_out}"})
            return 1

        clean_step_text, _, _ = parse_structured_tags(text_out)
        contrib = {
            "roleId": role["id"],
            "roleName": role["name"],
            "glyph": role["glyph"],
            "runtime": role_rt,
            "model": model or str((role_rt_obj or {}).get("defaultModel") or runtimes["defaultModel"]),
            "text": (clean_step_text or text_out)[:6000],
        }
        contributions.append(contrib)
        emit_event(
            {
                "type": "room_contribution",
                "step": idx + 1,
                "total": len(room_roles),
                "contribution": contrib,
            }
        )

    final_role = room_roles[-1]
    snapshot, assistant_msg, approval_record = _record_turn_outcome(
        sid=sid,
        role=final_role,
        user_prompt=user_prompt,
        raw_answer=text_out,
        model_used=contributions[-1]["model"],
        sent_sources=sent_sources,
        room_contributions=contributions,
    )
    emit_event(
        {
            "type": "done",
            "snapshot": snapshot,
            "assistantMessage": assistant_msg,
            "proposedApproval": approval_record,
        }
    )
    return 0


def _append_routine_history(
    rtn: dict[str, Any],
    *,
    ran_at: str,
    status: str,
    summary: str,
    model: str,
    session_id: str,
) -> None:
    history = list(rtn.get("history") or [])
    history.insert(
        0,
        {
            "id": "run-" + uuid.uuid4().hex[:8],
            "ranAt": _clean_plain(ran_at, 64),
            "status": status if status in ("ok", "error", "cancelled") else "error",
            "summary": _clean_plain(re.sub(r"\s+", " ", str(summary or "")), 240),
            "model": _clean_plain(model, 80),
            "sessionId": _clean_plain(session_id, 48),
        },
    )
    rtn["history"] = history[:20]


def cmd_run_routine(args: argparse.Namespace) -> int:
    ensure_private_dirs()
    routine_id = str(args.routine_id or "").strip()
    if not routine_id:
        emit_event({"type": "error", "code": "bad_input", "message": "Indica --routine-id."})
        return 1

    with state_lock():
        state, warning = load_state_unlocked()
        runtimes = discover_runtimes()
        rtn = next((r for r in state["routines"] if r["id"] == routine_id), None)
        if not rtn:
            emit_event({"type": "error", "code": "not_found", "message": "Rutina no encontrada."})
            return 1
        role = next((r for r in state["roles"] if r["id"] == rtn["roleId"]), state["roles"][0])
        model = str(rtn.get("model") or role.get("model") or "").strip()
        valid_models = {m["id"] for m in runtimes["models"]}
        if model and valid_models and model not in valid_models:
            model = ""
        display_model = _clean_plain(model or runtimes.get("defaultModel", ""), 80)

        if not runtimes["codexReady"] and not os.environ.get("MAREA_ALLOW_FAKE_CODEX"):
            ran_at = now_iso()
            summary = "Codex no tiene sesión activa."
            rtn["lastRunAt"] = ran_at
            rtn["lastStatus"] = "error"
            rtn["lastSummary"] = summary
            _append_routine_history(
                rtn,
                ran_at=ran_at,
                status="error",
                summary=summary,
                model=display_model,
                session_id="",
            )
            save_state_unlocked(state)
            _sync_search_mutation(state, lambda conn, r=rtn: _upsert_fts_row(conn, _fts_row_routine(r)))
            err_snapshot = build_snapshot(state, warning)
            emit_event(
                {
                    "type": "error",
                    "code": "runtime_unavailable",
                    "message": rtn["lastSummary"],
                    "snapshot": err_snapshot,
                }
            )
            return 1

        session_title = f"Rutina · {rtn['name']}"[:80]
        sess = next((s for s in state["sessions"] if s["name"] == session_title), None)
        if not sess:
            sess = create_session_record(name=session_title, role_id=rtn["roleId"])
            state["sessions"].insert(0, sess)
        sess["attachedSourceIds"] = list(dict.fromkeys(rtn.get("sourceIds") or []))

        rtn["lastStatus"] = "running"
        rtn["lastRunAt"] = now_iso()
        save_state_unlocked(state)

        context_block, sent_sources, _ = prepare_context_block(
            state["sources"],
            sess["attachedSourceIds"],
            state=state,
            attached_conv_refs=sess.get("attachedConversationRefs"),
            user_prompt=rtn["prompt"],
        )
        payload_txt = build_prompt_payload(role, sess["messages"], rtn["prompt"], context_block)
        sid = sess["id"]
        effort = str(role.get("reasoningEffort") or "medium")
        routine_prompt = rtn["prompt"]

    emit_event({"type": "status", "message": f"Ejecutando rutina «{rtn['name']}»…"})
    outcome, text_out, _detail = _execute_hardened_codex_prompt(
        payload_txt,
        model=model,
        effort=effort,
        timeout_sec=DEFAULT_TIMEOUT_SEC,
        on_live_note=lambda note: emit_event({"type": "status", "message": f"{role['name']}: {note}"}),
        on_delta=lambda chunk, acc_len: emit_event(
            {
                "type": "delta",
                "text": chunk,
                "roleId": role["id"],
                "roleName": role["name"],
                "step": 1,
                "accumulatedLength": acc_len,
            }
        ),
    )

    if outcome != "ok":
        err_snapshot = None
        err_status = "cancelled" if outcome == "cancelled" else "error"
        err_summary = _clean_plain(re.sub(r"\s+", " ", str(text_out or "")), 240)
        ran_at = now_iso()
        with state_lock():
            state, warning = load_state_unlocked()
            rtn_upd = next((r for r in state["routines"] if r["id"] == routine_id), None)
            if rtn_upd:
                rtn_upd["lastRunAt"] = ran_at
                rtn_upd["lastStatus"] = err_status
                rtn_upd["lastSummary"] = text_out[:280]
                _append_routine_history(
                    rtn_upd,
                    ran_at=ran_at,
                    status=err_status,
                    summary=err_summary,
                    model=display_model,
                    session_id=sid or "",
                )
                save_state_unlocked(state)
                _sync_search_mutation(state, lambda conn, r=rtn_upd: _upsert_fts_row(conn, _fts_row_routine(r)))
                err_snapshot = build_snapshot(state, warning)
        emit_event(
            {
                "type": "error" if outcome != "cancelled" else "cancelled",
                "code": outcome,
                "message": text_out,
                "snapshot": err_snapshot,
            }
        )
        return 130 if outcome == "cancelled" else 1

    snapshot, assistant_msg, approval_record = _record_turn_outcome(
        sid=sid,
        role=role,
        user_prompt=routine_prompt,
        raw_answer=text_out,
        model_used=display_model,
        sent_sources=sent_sources,
    )
    with state_lock():
        state, warning = load_state_unlocked()
        rtn_upd = next((r for r in state["routines"] if r["id"] == routine_id), None)
        if rtn_upd:
            ok_summary = re.sub(r"\s+", " ", assistant_msg["text"]).strip()[:240]
            rtn_upd["lastRunAt"] = assistant_msg["createdAt"]
            rtn_upd["lastStatus"] = "ok"
            rtn_upd["lastSummary"] = ok_summary
            rtn_upd["lastSessionId"] = sid
            _append_routine_history(
                rtn_upd,
                ran_at=assistant_msg["createdAt"],
                status="ok",
                summary=ok_summary,
                model=display_model,
                session_id=sid,
            )
            save_state_unlocked(state)
            _sync_search_mutation(state, lambda conn, r=rtn_upd: _upsert_fts_row(conn, _fts_row_routine(r)))
            snapshot = build_snapshot(state, warning)

    emit_event(
        {
            "type": "done",
            "snapshot": snapshot,
            "assistantMessage": assistant_msg,
            "proposedApproval": approval_record,
        }
    )
    return 0


def cmd_search(args: argparse.Namespace) -> int:
    query = args.query or ""
    limit = args.limit
    if args.stdin_json:
        req, err = _read_stdin_json()
        if req is None:
            print(json.dumps({"ok": False, "query": "", "hits": [], "message": err}, ensure_ascii=False))
            return 1
        query = str(req.get("query") or "")
        if "limit" in req and req.get("limit") is not None:
            try:
                limit = int(req["limit"])
            except (TypeError, ValueError):
                limit = args.limit
    res = search_local_index(query, limit=limit)
    print(json.dumps(res, ensure_ascii=False))
    return 0


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="Kurove AI local runtime and workspace store")
    sub = parser.add_subparsers(dest="command", required=True)

    sub.add_parser("snapshot")
    sub.add_parser("runtimes")

    ld = sub.add_parser("list-dir")
    ld.add_argument("--path", default="")

    mut = sub.add_parser("mutate")
    mut.add_argument("--json", default="")
    mut.add_argument("--stdin-json", action="store_true")

    srch = sub.add_parser("search")
    srch.add_argument("--query", default="")
    srch.add_argument("--stdin-json", action="store_true")
    srch.add_argument("--limit", type=int, default=30)

    turn = sub.add_parser("run-turn")
    turn.add_argument("--stdin-json", action="store_true")
    turn.add_argument("--session-id", default="")
    turn.add_argument("--prompt", default="")

    room = sub.add_parser("run-room")
    room.add_argument("--stdin-json", action="store_true")

    rtn = sub.add_parser("run-routine")
    rtn.add_argument("--routine-id", required=True)

    cb = sub.add_parser("context-bundle")
    cb.add_argument("--session-id", default="")

    sub.add_parser("graph")

    args = parser.parse_args(argv)
    if args.command == "snapshot":
        return cmd_snapshot()
    if args.command == "runtimes":
        print(json.dumps(discover_runtimes(), ensure_ascii=False))
        return 0
    if args.command == "context-bundle":
        with state_lock():
            st, _ = load_state_unlocked()
            sid = args.session_id or st["activeSessionId"]
            sess = next((s for s in st["sessions"] if s["id"] == sid), st["sessions"][0])
            blk, sents, warns = prepare_context_block(st["sources"], sess["attachedSourceIds"], state=st, attached_conv_refs=sess.get("attachedConversationRefs"))
            print(json.dumps({"sessionId": sess["id"], "sessionName": sess["name"], "sentSources": sents, "warnings": warns, "contextBlock": blk}, ensure_ascii=False, indent=2))
        return 0
    if args.command == "graph":
        with state_lock():
            st, _ = load_state_unlocked()
            cfg = load_connectors_unlocked()
            ext = _mc.list_codex_sessions_by_reference() if cfg.get("context", {}).get("indexCodexSessions") else []
            print(json.dumps(_mc.build_knowledge_graph(st, list_saved_notes(), cfg, ext), ensure_ascii=False, indent=2))
        return 0
    if args.command == "list-dir":
        return cmd_list_dir(args)
    if args.command == "mutate":
        raw = sys.stdin.readline() if args.stdin_json else args.json
        try:
            payload = json.loads(raw)
        except json.JSONDecodeError:
            print(json.dumps({"ok": False, "message": "JSON inválido."}))
            return 1
        return cmd_mutate(payload)
    if args.command == "search":
        return cmd_search(args)
    if args.command == "run-turn":
        return cmd_run_turn(args)
    if args.command == "run-room":
        return cmd_run_room(args)
    if args.command == "run-routine":
        return cmd_run_routine(args)
    return 1


if __name__ == "__main__":
    raise SystemExit(main())
