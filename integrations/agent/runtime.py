#!/usr/bin/env python3
"""Phase C — Central Local Agent Runtime for AI Studio 1.7.

Model-agnostic agent orchestrator supporting:
- Model Capability Registry & 3-tier compatibility adaptation:
    1. native_tool_calling (structured OpenAI-compatible tool_calls)
    2. json_compat_adapter (strictly validated JSON tool call extraction from text)
    3. safe_chat_fallback (no tool execution; plain chat with honest notice)
- Context-bounded dynamic tool discovery & intelligent intent-to-tool routing.
- Bounded multi-step execution with safe parallel read-only dispatch,
  loop prevention, cancellation propagation, and failure recovery.
- Verified source citation & provenance assembly.
"""
from __future__ import annotations

import hashlib
import json
import re
import threading
import time
import uuid
from concurrent.futures import ThreadPoolExecutor
from dataclasses import dataclass
from typing import Any, Callable

from integrations.agent.gateway import ToolGateway

# Verified model capability profiles (never assumes universal native tool calling)
DEFAULT_MODEL_CAPABILITIES: dict[str, dict[str, Any]] = {
    "qwen2.5-coder": {"compat_mode": "native_tool_calling", "context_window": 32768, "max_tools": 8, "parallel_calls": True},
    "qwen3": {"compat_mode": "native_tool_calling", "context_window": 32768, "max_tools": 8, "parallel_calls": True},
    "llama-3.1": {"compat_mode": "native_tool_calling", "context_window": 16384, "max_tools": 6, "parallel_calls": False},
    "mistral": {"compat_mode": "json_compat_adapter", "context_window": 8192, "max_tools": 4, "parallel_calls": False},
    "gemma": {"compat_mode": "json_compat_adapter", "context_window": 8192, "max_tools": 4, "parallel_calls": False},
    "phi": {"compat_mode": "json_compat_adapter", "context_window": 4096, "max_tools": 3, "parallel_calls": False},
    "tinyllama": {"compat_mode": "safe_chat_fallback", "context_window": 2048, "max_tools": 0, "parallel_calls": False},
}


def resolve_model_capabilities(model_id: str, override: dict[str, Any] | None = None) -> dict[str, Any]:
    """Resolve model compatibility mode & context tool budget from verified metadata."""
    mid = (model_id or "").lower()
    profile = {"compat_mode": "json_compat_adapter", "context_window": 8192, "max_tools": 4, "parallel_calls": False}
    for prefix, spec in DEFAULT_MODEL_CAPABILITIES.items():
        if prefix in mid:
            profile = dict(spec)
            break
    if override:
        profile.update({k: v for k, v in override.items() if v is not None})
    return {"model_id": model_id, **profile}


def parse_compat_tool_calls(raw_text: str) -> list[dict[str, Any]]:
    """Strictly parse JSON compatibility tool calls from model text.

    Accepts ONLY a well-formed JSON object containing `{"tool_call": {"name": ..., "arguments": {...}}}`
    or `{"tool_calls": [{"name": ..., "arguments": {...}}]}`. Never executes arbitrary text or code.
    """
    if not isinstance(raw_text, str) or not raw_text.strip():
        return []
    candidates = re.findall(r"```(?:json)?\s*(\{.*?\})\s*```", raw_text, flags=re.DOTALL)
    if not candidates:
        stripped = raw_text.strip()
        if stripped.startswith("{") and stripped.endswith("}"):
            candidates = [stripped]
    parsed_calls: list[dict[str, Any]] = []
    for cand in candidates:
        try:
            obj = json.loads(cand)
        except json.JSONDecodeError:
            continue
        if not isinstance(obj, dict):
            continue
        if isinstance(obj.get("tool_call"), dict):
            tc = obj["tool_call"]
            if isinstance(tc.get("name"), str) and isinstance(tc.get("arguments"), dict):
                parsed_calls.append({"name": tc["name"], "arguments": tc["arguments"]})
        elif isinstance(obj.get("tool_calls"), list):
            for tc in obj["tool_calls"]:
                if isinstance(tc, dict) and isinstance(tc.get("name"), str) and isinstance(tc.get("arguments"), dict):
                    parsed_calls.append({"name": tc["name"], "arguments": tc["arguments"]})
    return parsed_calls


_CONCEPTUAL_PREFIX_RE = re.compile(
    r"^\s*(?:explain|what\s+is|what\s+are|how\s+does|how\s+do|define|implement|"
    r"write\s+(?:a|an)\s+|write\s+code|describe\s+how|tell\s+me\s+(?:a\s+joke|a\s+haiku|about))\b",
    re.IGNORECASE,
)
_CONCEPTUAL_CS_TERMS_RE = re.compile(
    r"\b(?:binary\s+search|linear\s+search|breadth[- ]first\s+search|depth[- ]first\s+search|"
    r"bfs|dfs|search\s+tree|search\s+algorithm|search\s+function|search\s+engines?\s+work|"
    r"hash\s+table|symbol\s+table|browser\s+rendering|browser\s+engine|render\s+html|"
    r"database\s+indexing|query\s+planner|workspace\s+scheduling|file\s+system|"
    r"research\s+paper|computer\s+networks?|time\s+complexity|data\s+structure)\b",
    re.IGNORECASE,
)
_EXPLICIT_WEB_SEARCH_RE = re.compile(
    r"\b(?:search\s+(?:the\s+)?web|web\s+search|look\s+up\s+(?:online|current|latest|recent)|"
    r"find\s+online|find\s+official|find\s+(?:the\s+)?(?:latest|recent|current)\b|"
    r"search\s+for\b|search\s+and\b|search\s+latest|"
    r"research\s+(?:current|recent|latest|new)\b|"
    r"(?:current|recent|latest)\s+developments\s+in\b|"
    r"recent\s+updates\s+(?:about|on)\b|"
    r"(?:latest|recent|current|today'?s|breaking)\s+news\b|"
    r"news\s+(?:about|on|for)\b|"
    r"latest\s+official|latest\s+public|official\s+sources|"
    r"current\s+documentation|compare\s+the\s+latest|benchmark)\b",
    re.IGNORECASE,
)
_EXPLICIT_WEB_FETCH_RE = re.compile(
    r"\b(?:fetch\s+url|fetch\s+(?:this|the)|read\s+(?:this\s+|the\s+)?(?:public\s+)?(?:documentation\s+)?page|"
    r"summarize\s+url|official\s+docs|official\s+(?:\w+\s+)?documentation|public\s+documentation|"
    r"official\s+mcp\s+spec(?:ification)?|official\s+specification|specification\s+documentation|"
    r"(?:fetch|read|summarize)\b.{0,40}\b(?:url|page|docs?|documentation|spec|specification|article))\b",
    re.IGNORECASE,
)
_EXPLICIT_BROWSER_RE = re.compile(
    r"\b(?:playwright|open\s+website|navigate\s+to|take\s+screenshot|browser\s+session|"
    r"browser\s+automation|click\s+on\s+the\s+page)\b",
    re.IGNORECASE,
)
_EXPLICIT_GITHUB_RE = re.compile(
    r"\b(?:github|pull\s+request|list\s+releases|repo\s+info|github\s+repo|repository\s+metadata)\b",
    re.IGNORECASE,
)
_EXPLICIT_FS_RE = re.compile(
    r"(?:\b(?:local\s+file|project\s+folder|project\s+directory|"
    r"in\s+(?:my\s+|the\s+)?(?:project\s+)?workspace|workspace\s+files?|"
    r"in\s+(?:my\s+|the\s+)?(?:project\s+)?repository|in\s+(?:my\s+|the\s+)?repo|"
    r"read\s+file|list\s+dir|list\s+files|search\s+files|local\s+project)\b|"
    r"\b(?:read|open|show|inspect|find|list|check|view)\b.{0,45}\b(?:readme(?:\.md)?|config(?:uration)?\s+file|files?)\b"
    r"(?:.{0,45}\b(?:project|workspace|repo|repository|folder|directory|local)\b)?)",
    re.IGNORECASE,
)
_EXPLICIT_TERM_RE = re.compile(
    r"\b(?:git\s+status|git\s+log|git\s+diff|run\s+tests|terminal\s+command|current\s+branch)\b",
    re.IGNORECASE,
)
_EXPLICIT_SQLITE_RE = re.compile(
    r"\b(?:sqlite|list\s+tables|describe\s+table|query\s+database|studio\.db|sql\s+query|select\s+.+\s+from)\b",
    re.IGNORECASE,
)


def classify_intent_and_route(
    user_query: str,
    available_tools: list[dict[str, Any]],
    max_tools: int = 6,
) -> dict[str, Any]:
    """Classify user intent using normalized tokens/phrase boundaries and select minimal bounded tools.

    Supports natural variations of research, news, fetch, and workspace inspection while
    preventing conceptual CS/programming questions (e.g., 'Explain binary search trees',
    'Explain workspace scheduling', 'What is a file system?') from falsely triggering tools.
    """
    q = re.sub(r"\s+", " ", (user_query or "")).strip()
    if not q:
        return {
            "needs_tools": False,
            "categories": ["general_chat"],
            "selected_tools": [],
            "rationale": ["Empty query; no external tool execution required."],
        }

    categories: list[str] = []
    rationale: list[str] = []

    has_url = bool(re.search(r"https?://\S+", q, re.IGNORECASE))
    is_conceptual_cs = bool(_CONCEPTUAL_CS_TERMS_RE.search(q))
    is_conceptual_prompt = bool(_CONCEPTUAL_PREFIX_RE.search(q))

    needs_fs = bool(_EXPLICIT_FS_RE.search(q)) and not (
        is_conceptual_cs and ("workspace scheduling" in q.lower() or "file system" in q.lower())
    )
    # Do not trigger web_search merely for "find ... in my workspace/repository"
    needs_search = bool(_EXPLICIT_WEB_SEARCH_RE.search(q)) and not (
        needs_fs and not re.search(r"\b(?:web|online|news|latest\s+(?:ai|model|mcp|swift)|current\s+developments)\b", q, re.IGNORECASE)
    )
    needs_fetch = has_url or bool(_EXPLICIT_WEB_FETCH_RE.search(q))
    needs_browser = bool(_EXPLICIT_BROWSER_RE.search(q)) and not (is_conceptual_cs and not has_url)
    needs_github = bool(_EXPLICIT_GITHUB_RE.search(q))
    needs_term = bool(_EXPLICIT_TERM_RE.search(q))
    needs_db = bool(_EXPLICIT_SQLITE_RE.search(q)) and not (is_conceptual_cs and "sqlite" not in q.lower())

    # Guard: purely conceptual / programming-explanation prompts without explicit live/workspace triggers stay tool-free
    if (is_conceptual_cs or is_conceptual_prompt) and not any(
        (has_url, needs_search, needs_fetch, needs_browser, needs_github, needs_fs, needs_term, needs_db)
    ):
        return {
            "needs_tools": False,
            "categories": ["general_chat"],
            "selected_tools": [],
            "rationale": ["Conceptual or programming explanation query; no external tool execution required."],
        }

    preferred_names: list[str] = []
    if needs_search:
        categories.append("web_research")
        preferred_names.extend(["web_search", "news_search"])
        rationale.append("Explicit external/current research intent -> selected web_search")
    if needs_fetch:
        categories.append("web_research")
        preferred_names.extend(["fetch_url", "extract_links"])
        rationale.append("Explicit URL or official documentation reading intent -> selected fetch_url / extract_links")
    if needs_browser:
        categories.append("browser_automation")
        preferred_names.extend(["browser_status", "browser_navigate"])
        rationale.append("Explicit browser automation intent -> selected browser tools")
    if needs_github:
        categories.append("developer")
        preferred_names.extend(["github_repo_info", "github_read_file", "github_list_issues", "github_list_commits", "github_list_releases"])
        rationale.append("Explicit GitHub repository inspection intent -> selected GitHub tools")
    if needs_fs:
        categories.append("workspace")
        preferred_names.extend(["fs_list_dir", "fs_read_file", "fs_search_files"])
        rationale.append("Explicit local workspace file intent -> selected jailed filesystem tools")
    if needs_term:
        categories.append("developer")
        preferred_names.append("terminal_run_readonly")
        rationale.append("Explicit read-only terminal/git inspection intent -> selected terminal_run_readonly")
    if needs_db:
        categories.append("data")
        preferred_names.extend(["sqlite_list_tables", "sqlite_describe_table", "sqlite_query_readonly"])
        rationale.append("Explicit SQLite database inspection intent -> selected read-only SQLite tools")

    if not preferred_names:
        return {
            "needs_tools": False,
            "categories": ["general_chat"],
            "selected_tools": [],
            "rationale": ["Ordinary conversational query; no external tool execution required."],
        }

    by_name = {t["name"]: t for t in available_tools}
    selected: list[dict[str, Any]] = []
    for name in preferred_names:
        if name in by_name and by_name[name] not in selected:
            selected.append(by_name[name])
            if len(selected) >= max(0, max_tools):
                break

    return {
        "needs_tools": True,
        "categories": sorted(set(categories)),
        "selected_tools": selected,
        "rationale": rationale,
    }


@dataclass
class AgentLimits:
    max_iterations: int = 5
    max_tool_calls: int = 8
    max_wall_clock_s: float = 60.0
    max_parallel_workers: int = 3


class LocalAgentRuntime:
    """Central multi-step agent execution engine over `ToolGateway`."""

    def __init__(self, gateway: ToolGateway, limits: AgentLimits | None = None):
        self.gateway = gateway
        self.limits = limits or AgentLimits()

    def run(
        self,
        user_query: str,
        model_id: str,
        model_step_fn: Callable[[list[dict[str, Any]], list[dict[str, Any]], str], dict[str, Any]],
        conversation_id: str = "",
        request_id: str | None = None,
        model_override: dict[str, Any] | None = None,
        approved_once_tools: set[str] | None = None,
        cancel_event: threading.Event | None = None,
    ) -> dict[str, Any]:
        """Run a bounded multi-step agent loop with any model provider adapter.

        `model_step_fn(messages, tools, compat_mode)` returns:
          - For `native_tool_calling`: `{"content": "...", "tool_calls": [{"name": ..., "arguments": {...}}]}`
          - For `json_compat_adapter`: `{"content": "..."}` (parsed strictly by `parse_compat_tool_calls`)
          - For `safe_chat_fallback`: `{"content": "..."}`
        """
        req_id = request_id or f"req-{uuid.uuid4().hex[:10]}"
        t_start = time.monotonic()
        caps = resolve_model_capabilities(model_id, override=model_override)
        compat_mode = caps["compat_mode"]

        all_tools = self.gateway.discover_tools(only_enabled=True, conversation_id=conversation_id)
        routing = classify_intent_and_route(user_query, all_tools, max_tools=int(caps["max_tools"]))

        timeline: list[dict[str, Any]] = [
            {"event": "task_started", "request_id": req_id, "model_id": model_id, "compat_mode": compat_mode},
            {
                "event": "tools_discovered",
                "total_enabled_tools": len(all_tools),
                "selected_tools": [t["name"] for t in routing["selected_tools"]],
                "rationale": routing["rationale"],
            },
        ]

        selected_tools = [] if compat_mode == "safe_chat_fallback" else routing["selected_tools"]
        allowed_names = {t["name"] for t in selected_tools}
        messages: list[dict[str, Any]] = [{"role": "user", "content": user_query}]

        citations_by_url: dict[str, dict[str, Any]] = {}
        executed_calls: list[dict[str, Any]] = []
        seen_signatures: set[str] = set()
        total_calls = 0
        final_answer = ""
        status = "completed"
        stop_reason = "final_answer"

        for iteration in range(1, self.limits.max_iterations + 1):
            if cancel_event and cancel_event.is_set():
                status = "cancelled"
                stop_reason = "user_cancelled"
                timeline.append({"event": "cancelled", "iteration": iteration})
                break

            if (time.monotonic() - t_start) > self.limits.max_wall_clock_s:
                status = "partial"
                stop_reason = "wall_clock_timeout"
                timeline.append({"event": "timeout", "iteration": iteration})
                break

            step = model_step_fn(messages, selected_tools, compat_mode) or {}
            content = str(step.get("content") or "")

            if compat_mode == "native_tool_calling":
                requested_calls = list(step.get("tool_calls") or [])
            elif compat_mode == "json_compat_adapter":
                requested_calls = parse_compat_tool_calls(content)
            else:
                requested_calls = []

            if not requested_calls:
                final_answer = content
                timeline.append({"event": "final_answer_generated", "iteration": iteration})
                break

            # Filter and check loop prevention + call budget
            batch: list[dict[str, Any]] = []
            for tc in requested_calls:
                if total_calls >= self.limits.max_tool_calls:
                    stop_reason = "max_tool_calls_reached"
                    break
                tname = str(tc.get("name") or "")
                targs = tc.get("arguments") if isinstance(tc.get("arguments"), dict) else {}
                sig = hashlib.sha256(f"{tname}:{json.dumps(targs, sort_keys=True, default=str)}".encode()).hexdigest()[:16]
                if sig in seen_signatures:
                    timeline.append({"event": "loop_prevented", "tool": tname, "iteration": iteration})
                    self.gateway.record_rejection(
                        tool_name=tname,
                        arguments=targs,
                        error_code="LOOP_PREVENTED",
                        error_message=f"Duplicate tool call '{tname}' blocked by loop prevention",
                        request_id=req_id,
                        conversation_id=conversation_id,
                        model_id=model_id,
                        compat_mode=compat_mode,
                        policy_decision="loop_prevented",
                        status="blocked",
                    )
                    continue
                seen_signatures.add(sig)
                batch.append({"name": tname, "arguments": targs})
                total_calls += 1

            if not batch:
                final_answer = content or "Stopped to prevent duplicate tool-call loop."
                status = "partial" if not content else "completed"
                stop_reason = "loop_prevented"
                break

            # Safe parallel execution ONLY if all tools in batch are idempotent read-only
            all_idempotent = len(batch) > 1 and all(
                any(t["name"] == c["name"] and t.get("idempotent") for t in selected_tools)
                for c in batch
            )

            def _run_one(call: dict[str, Any]) -> dict[str, Any]:
                if cancel_event and cancel_event.is_set():
                    rec = self.gateway.record_rejection(
                        tool_name=call["name"],
                        arguments=call["arguments"],
                        error_code="CANCELLED",
                        error_message="Execution cancelled before tool dispatch",
                        request_id=req_id,
                        conversation_id=conversation_id,
                        model_id=model_id,
                        compat_mode=compat_mode,
                        policy_decision="cancelled",
                        status="cancelled",
                    )
                    return {
                        "ok": False,
                        "execution_id": rec["execution_id"],
                        "code": "CANCELLED",
                        "error": "Execution cancelled",
                        "tool_name": call["name"],
                        "audit_recorded": rec["audit_recorded"],
                        "audit_error": rec["audit_error"],
                    }
                if call["name"] not in allowed_names:
                    msg = f"Tool '{call['name']}' was not in the authorized discovery scope for this request"
                    rec = self.gateway.record_rejection(
                        tool_name=call["name"],
                        arguments=call["arguments"],
                        error_code="TOOL_OUT_OF_SCOPE",
                        error_message=msg,
                        request_id=req_id,
                        conversation_id=conversation_id,
                        model_id=model_id,
                        compat_mode=compat_mode,
                        policy_decision="out_of_scope",
                        status="denied",
                    )
                    return {
                        "ok": False,
                        "execution_id": rec["execution_id"],
                        "code": "TOOL_OUT_OF_SCOPE",
                        "error": msg,
                        "tool_name": call["name"],
                        "audit_recorded": rec["audit_recorded"],
                        "audit_error": rec["audit_error"],
                    }
                return self.gateway.execute_tool(
                    tool_name=call["name"],
                    arguments=call["arguments"],
                    request_id=req_id,
                    conversation_id=conversation_id,
                    model_id=model_id,
                    compat_mode=compat_mode,
                    approved_once=bool(approved_once_tools and call["name"] in approved_once_tools),
                )

            if all_idempotent:
                with ThreadPoolExecutor(max_workers=min(self.limits.max_parallel_workers, len(batch))) as pool:
                    batch_results = list(pool.map(_run_one, batch))
            else:
                batch_results = [_run_one(c) for c in batch]

            for call, res in zip(batch, batch_results):
                executed_calls.append({
                    "iteration": iteration,
                    "tool": call["name"],
                    "ok": bool(res.get("ok")),
                    "execution_id": res.get("execution_id"),
                    "code": res.get("code"),
                    "duration_ms": res.get("duration_ms", 0),
                })
                timeline.append({
                    "event": "tool_executed",
                    "iteration": iteration,
                    "tool": call["name"],
                    "ok": bool(res.get("ok")),
                    "code": res.get("code"),
                    "execution_id": res.get("execution_id"),
                })
                for src in res.get("provenance") or []:
                    curl = src.get("canonical_url")
                    if curl:
                        # Prefer full-page fetch provenance over snippet-only record
                        existing = citations_by_url.get(curl)
                        if not existing or (existing.get("snippet_only") and not src.get("snippet_only")):
                            citations_by_url[curl] = src
                messages.append({
                    "role": "tool",
                    "name": call["name"],
                    "content": json.dumps(res, default=str),
                })
        else:
            status = "partial"
            stop_reason = "max_iterations_reached"

        return {
            "ok": status in ("completed", "partial"),
            "status": status,
            "stop_reason": stop_reason,
            "request_id": req_id,
            "model_id": model_id,
            "compat_mode": compat_mode,
            "answer": final_answer,
            "routing": {
                "needs_tools": routing["needs_tools"],
                "categories": routing["categories"],
                "selected_tools": [t["name"] for t in selected_tools],
                "rationale": routing["rationale"],
            },
            "executed_calls": executed_calls,
            "citations": list(citations_by_url.values()),
            "timeline": timeline,
            "duration_ms": int((time.monotonic() - t_start) * 1000),
        }
