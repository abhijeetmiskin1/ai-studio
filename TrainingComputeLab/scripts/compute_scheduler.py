"""Deterministic, explainable compute scheduler policy engine.

Pure functions, stdlib only. No LLM, no shell, no network, no I/O.

The scheduler selects a provider/node for a unit of work given:
  - a registry of provider/node facts (capabilities, privacy class, cost)
  - quota / budget state
  - privacy requirements of the job
  - currently active jobs (capacity pressure)

It always returns an explainable decision object. When nothing can run the
job the decision is WAITING_FOR_EXTERNAL_APPROVAL or NO_NODE.

Design invariants (enforced in code, see _auto_select):
  * AUTO (and every other policy) NEVER overrides a privacy violation.
  * AUTO (and every other policy) NEVER admits when the paid budget is zero
    for a paid provider (remaining budget <= 0 => rejected / not admitted).
"""

from __future__ import annotations

from dataclasses import dataclass, field
from typing import Any, Dict, List, Optional, Tuple

# ---------------------------------------------------------------------------
# Constants / enums (string-valued for determinism and easy serialization)
# ---------------------------------------------------------------------------

POLICY_LOCAL_ONLY = "local_only"
POLICY_PREFER_LOCAL = "prefer_local"
POLICY_REMOTE_CPU = "remote_cpu"
POLICY_REMOTE_GPU = "remote_gpu"
POLICY_HOSTED_API = "hosted_api"
POLICY_AUTO = "auto"

VALID_POLICIES = frozenset(
    {
        POLICY_LOCAL_ONLY,
        POLICY_PREFER_LOCAL,
        POLICY_REMOTE_CPU,
        POLICY_REMOTE_GPU,
        POLICY_HOSTED_API,
        POLICY_AUTO,
    }
)

# Decision statuses
STATUS_OK = "OK"
STATUS_WAITING_FOR_EXTERNAL_APPROVAL = "WAITING_FOR_EXTERNAL_APPROVAL"
STATUS_NO_NODE = "NO_NODE"
STATUS_REJECTED = "REJECTED"

# Privacy classes, ordered from most-private to least-private.
PRIVACY_LOCAL = "local"
PRIVACY_PRIVATE = "private"
PRIVACY_SHARED = "shared"
PRIVACY_PUBLIC = "public"

# A provider/node can satisfy a job privacy requirement when the node's
# privacy class is at least as private as the requirement. Lower rank = more
# private. A node satisfies if node_rank <= requirement_rank.
_PRIVACY_RANK = {
    PRIVACY_LOCAL: 0,
    PRIVACY_PRIVATE: 1,
    PRIVACY_SHARED: 2,
    PRIVACY_PUBLIC: 3,
}

# Quota warning thresholds as a fraction of the original limit consumed.
QUOTA_WARN_FRACTIONS: Tuple[Tuple[float, str], ...] = (
    (0.75, "info"),
    (0.90, "warning"),
    (1.00, "critical"),
)

# Node capacity / health states.
NODE_READY = "ready"
NODE_DRAINING = "draining"
NODE_OFFLINE = "offline"


# ---------------------------------------------------------------------------
# Data carriers (plain dataclasses; treated as immutable facts by convention)
# ---------------------------------------------------------------------------


@dataclass(frozen=True)
class NodeFacts:
    """Static facts about a single compute node."""

    node_id: str
    provider_id: str
    capabilities: frozenset  # e.g. {"cpu", "gpu", "tpu"}
    privacy_class: str  # one of PRIVACY_*
    is_local: bool  # local to the requester (vs remote)
    is_paid: bool  # consumes paid budget when used
    cost_per_unit: float = 0.0
    state: str = NODE_READY  # ready / draining / offline
    capacity: int = 1  # max concurrent jobs
    requires_approval: bool = False  # external approval gate before use


@dataclass(frozen=True)
class ProviderFacts:
    """Static facts about a provider (a group of nodes)."""

    provider_id: str
    kind: str  # e.g. "local", "cloud", "hosted_api"
    is_paid: bool
    nodes: Tuple[NodeFacts, ...] = ()


@dataclass(frozen=True)
class QuotaState:
    """Budget / quota state for a provider (or the whole system)."""

    limit: float  # original budget; may be None-like via math.inf
    remaining: float
    unit: str = "credits"


@dataclass(frozen=True)
class JobRequest:
    """The unit of work to schedule."""

    job_id: str
    required_capabilities: frozenset  # e.g. {"gpu"}
    privacy: str  # required privacy class, one of PRIVACY_*
    policy: str  # one of VALID_POLICIES
    prefers_gpu: bool = False
    cost_estimate: float = 1.0


@dataclass(frozen=True)
class ActiveJob:
    """A currently running job, for capacity accounting."""

    node_id: str
    job_id: str


@dataclass(frozen=True)
class Decision:
    """Explainable scheduling decision."""

    status: str
    policy: str
    reason: str
    provider_id: Optional[str] = None
    node_id: Optional[str] = None
    quota_level: str = "none"  # none / info / warning / critical
    quota_message: Optional[str] = None
    rejection_code: Optional[str] = None
    trace: Tuple[str, ...] = field(default_factory=tuple)


# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------


def _privacy_satisfies(node_privacy: str, required: str) -> bool:
    """True if a node of node_privacy can serve a job requiring `required`."""
    node_rank = _PRIVACY_RANK.get(node_privacy)
    req_rank = _PRIVACY_RANK.get(required)
    if node_rank is None or req_rank is None:
        return False
    return node_rank <= req_rank


def _capabilities_satisfied(node: NodeFacts, required: frozenset) -> bool:
    return required.issubset(node.capabilities)


def _node_active_load(node_id: str, active_jobs: Tuple[ActiveJob, ...]) -> int:
    return sum(1 for j in active_jobs if j.node_id == node_id)


def _node_has_capacity(
    node: NodeFacts, active_jobs: Tuple[ActiveJob, ...]
) -> bool:
    if node.state != NODE_READY:
        return False
    return _node_active_load(node.node_id, active_jobs) < node.capacity


def quota_warning(quota: QuotaState) -> Tuple[str, Optional[str]]:
    """Return (level, message) for a quota state.

    Levels: none / info / warning / critical.
    """
    if quota.limit is None:
        return ("none", None)
    # Infinite limit => no warning.
    if quota.limit == float("inf"):
        return ("none", None)
    if quota.limit <= 0:
        # Degenerate limit: treat any non-positive remaining as critical.
        if quota.remaining <= 0:
            return ("critical", "quota limit is zero and budget is exhausted")
        return ("none", None)

    consumed = quota.limit - quota.remaining
    fraction = consumed / quota.limit
    level = "none"
    for threshold, lvl in QUOTA_WARN_FRACTIONS:
        if fraction >= threshold:
            level = lvl
    if level == "none":
        return ("none", None)
    pct = int(round(fraction * 100))
    return (level, "quota {0}% consumed ({1} of {2} {3} remaining)".format(
        pct, consumed, quota.limit, quota.unit))


def _budget_rejects(quota: QuotaState) -> bool:
    """True when remaining budget is exhausted (<= 0)."""
    return quota.remaining <= 0


def _fmt_trace(steps: List[str]) -> Tuple[str, ...]:
    return tuple(steps)


# ---------------------------------------------------------------------------
# Core selection
# ---------------------------------------------------------------------------


def _eligible_nodes(
    request: JobRequest,
    providers: Tuple[ProviderFacts, ...],
    active_jobs: Tuple[ActiveJob, ...],
    trace: List[str],
    require_local: bool,
    allowed_kinds: Optional[frozenset] = None,
) -> List[Tuple[ProviderFacts, NodeFacts]]:
    """Collect nodes that pass hard gates: privacy, capability, capacity,
    state, and (optionally) locality / provider-kind filters.

    Budget is NOT checked here; it is a policy-level gate handled by caller.
    """
    out: List[Tuple[ProviderFacts, NodeFacts]] = []
    for prov in providers:
        if allowed_kinds is not None and prov.kind not in allowed_kinds:
            trace.append(
                "skip provider {0}: kind {1} not in allowed set".format(
                    prov.provider_id, prov.kind
                )
            )
            continue
        for node in prov.nodes:
            if not _privacy_satisfies(node.privacy_class, request.privacy):
                trace.append(
                    "skip node {0}: privacy {1} < required {2}".format(
                        node.node_id, node.privacy_class, request.privacy
                    )
                )
                continue
            if not _capabilities_satisfied(node, request.required_capabilities):
                trace.append(
                    "skip node {0}: missing capabilities {1}".format(
                        node.node_id,
                        sorted(request.required_capabilities - node.capabilities),
                    )
                )
                continue
            if not _node_has_capacity(node, active_jobs):
                trace.append(
                    "skip node {0}: state={1} or at capacity".format(
                        node.node_id, node.state
                    )
                )
                continue
            if require_local and not node.is_local:
                trace.append(
                    "skip node {0}: not local (local_only)".format(node.node_id)
                )
                continue
            out.append((prov, node))
    return out


def _pick_cheapest(
    candidates: List[Tuple[ProviderFacts, NodeFacts]]
) -> Tuple[ProviderFacts, NodeFacts]:
    # Deterministic: sort by (cost, provider_id, node_id).
    return sorted(
        candidates,
        key=lambda pn: (pn[1].cost_per_unit, pn[0].provider_id, pn[1].node_id),
    )[0]


def _pick_first_local(
    candidates: List[Tuple[ProviderFacts, NodeFacts]]
) -> Optional[Tuple[ProviderFacts, NodeFacts]]:
    locals_ = [(p, n) for (p, n) in candidates if n.is_local]
    if not locals_:
        return None
    return sorted(
        locals_, key=lambda pn: (pn[1].cost_per_unit, pn[0].provider_id, pn[1].node_id)
    )[0]


def _approval_needed(
    prov: ProviderFacts, node: NodeFacts
) -> bool:
    return node.requires_approval


def _finalize(
    status: str,
    request: JobRequest,
    reason: str,
    quota: QuotaState,
    trace: List[str],
    prov: Optional[ProviderFacts] = None,
    node: Optional[NodeFacts] = None,
    rejection_code: Optional[str] = None,
) -> Decision:
    level, message = quota_warning(quota)
    return Decision(
        status=status,
        policy=request.policy,
        reason=reason,
        provider_id=prov.provider_id if prov else None,
        node_id=node.node_id if node else None,
        quota_level=level,
        quota_message=message,
        rejection_code=rejection_code,
        trace=_fmt_trace(trace),
    )


def _budget_gate(
    request: JobRequest,
    quota: QuotaState,
    prov_is_paid: bool,
    trace: List[str],
) -> Optional[Decision]:
    """Return a rejection Decision if budget forbids use, else None.

    Rule: if the provider is paid and remaining budget <= 0, reject.
    Also reject if the job's cost estimate exceeds remaining budget for a paid
    provider (cannot afford this unit of work).
    """
    if prov_is_paid:
        if _budget_rejects(quota):
            trace.append(
                "reject: paid provider and remaining budget <= 0"
            )
            return _finalize(
                STATUS_REJECTED,
                request,
                "paid budget exhausted (remaining <= 0)",
                quota,
                trace,
                rejection_code="BUDGET_EXHAUSTED",
            )
        if request.cost_estimate > quota.remaining:
            trace.append(
                "reject: cost {0} exceeds remaining {1}".format(
                    request.cost_estimate, quota.remaining
                )
            )
            return _finalize(
                STATUS_REJECTED,
                request,
                "insufficient remaining budget for this job",
                quota,
                trace,
                rejection_code="BUDGET_INSUFFICIENT",
            )
    return None


# ---------------------------------------------------------------------------
# Policy implementations
# ---------------------------------------------------------------------------


def _select_local_only(
    request: JobRequest,
    providers: Tuple[ProviderFacts, ...],
    quota: QuotaState,
    active_jobs: Tuple[ActiveJob, ...],
    trace: List[str],
) -> Decision:
    cands = _eligible_nodes(
        request, providers, active_jobs, trace, require_local=True
    )
    if not cands:
        return _finalize(
            STATUS_NO_NODE,
            request,
            "local_only: no eligible local node",
            quota,
            trace,
        )
    # Enforce budget on the chosen (local) provider.
    prov, node = _pick_cheapest(cands)
    gate = _budget_gate(request, quota, prov.is_paid, trace)
    if gate is not None:
        return gate
    if _approval_needed(prov, node):
        return _finalize(
            STATUS_WAITING_FOR_EXTERNAL_APPROVAL,
            request,
            "local_only: node requires external approval",
            quota,
            trace,
            prov,
            node,
        )
    return _finalize(
        STATUS_OK,
        request,
        "local_only: selected local node",
        quota,
        trace,
        prov,
        node,
    )


def _select_prefer_local(
    request: JobRequest,
    providers: Tuple[ProviderFacts, ...],
    quota: QuotaState,
    active_jobs: Tuple[ActiveJob, ...],
    trace: List[str],
) -> Decision:
    cands = _eligible_nodes(
        request, providers, active_jobs, trace, require_local=False
    )
    if not cands:
        return _finalize(
            STATUS_NO_NODE,
            request,
            "prefer_local: no eligible node (local or remote)",
            quota,
            trace,
        )
    chosen = _pick_first_local(cands)
    if chosen is None:
        # Fall back to cheapest remote.
        chosen = _pick_cheapest(cands)
        trace.append("prefer_local: no local node, using remote fallback")
    prov, node = chosen
    gate = _budget_gate(request, quota, prov.is_paid, trace)
    if gate is not None:
        return gate
    if _approval_needed(prov, node):
        return _finalize(
            STATUS_WAITING_FOR_EXTERNAL_APPROVAL,
            request,
            "prefer_local: chosen node requires external approval",
            quota,
            trace,
            prov,
            node,
        )
    return _finalize(
        STATUS_OK,
        request,
        "prefer_local: selected node",
        quota,
        trace,
        prov,
        node,
    )


def _select_remote(
    request: JobRequest,
    providers: Tuple[ProviderFacts, ...],
    quota: QuotaState,
    active_jobs: Tuple[ActiveJob, ...],
    trace: List[str],
    want_gpu: bool,
) -> Decision:
    # Remote nodes only.
    cands_all = _eligible_nodes(
        request, providers, active_jobs, trace, require_local=False
    )
    remote = [(p, n) for (p, n) in cands_all if not n.is_local]
    if not remote:
        return _finalize(
            STATUS_NO_NODE,
            request,
            "{0}: no eligible remote node".format(request.policy),
            quota,
            trace,
        )
    # Filter by GPU preference/capability if requested.
    if want_gpu:
        gpu = [(p, n) for (p, n) in remote if "gpu" in n.capabilities]
        if not gpu:
            return _finalize(
                STATUS_NO_NODE,
                request,
                "remote_gpu: no remote node with gpu capability",
                quota,
                trace,
            )
        remote = gpu
    prov, node = _pick_cheapest(remote)
    gate = _budget_gate(request, quota, prov.is_paid, trace)
    if gate is not None:
        return gate
    if _approval_needed(prov, node):
        return _finalize(
            STATUS_WAITING_FOR_EXTERNAL_APPROVAL,
            request,
            "{0}: node requires external approval".format(request.policy),
            quota,
            trace,
            prov,
            node,
        )
    return _finalize(
        STATUS_OK,
        request,
        "{0}: selected remote node".format(request.policy),
        quota,
        trace,
        prov,
        node,
    )


def _select_hosted_api(
    request: JobRequest,
    providers: Tuple[ProviderFacts, ...],
    quota: QuotaState,
    active_jobs: Tuple[ActiveJob, ...],
    trace: List[str],
) -> Decision:
    cands = _eligible_nodes(
        request,
        providers,
        active_jobs,
        trace,
        require_local=False,
        allowed_kinds=frozenset({"hosted_api"}),
    )
    if not cands:
        return _finalize(
            STATUS_NO_NODE,
            request,
            "hosted_api: no eligible hosted_api provider",
            quota,
            trace,
        )
    prov, node = _pick_cheapest(cands)
    gate = _budget_gate(request, quota, prov.is_paid, trace)
    if gate is not None:
        return gate
    if _approval_needed(prov, node):
        return _finalize(
            STATUS_WAITING_FOR_EXTERNAL_APPROVAL,
            request,
            "hosted_api: provider requires external approval",
            quota,
            trace,
            prov,
            node,
        )
    return _finalize(
        STATUS_OK,
        request,
        "hosted_api: selected hosted_api provider",
        quota,
        trace,
        prov,
        node,
    )


def _auto_select(
    request: JobRequest,
    providers: Tuple[ProviderFacts, ...],
    quota: QuotaState,
    active_jobs: Tuple[ActiveJob, ...],
    trace: List[str],
) -> Decision:
    """AUTO policy.

    Hard rules (never overridden):
      1. Privacy: only nodes satisfying the required privacy class are used.
      2. Paid budget: if the only viable providers are paid and remaining
         budget <= 0, do NOT admit -> REJECTED (BUDGET_EXHAUSTED).
    Preference order among viable, affordable candidates:
      local (cheapest) -> remote cpu (cheapest) -> remote gpu -> hosted_api.
    """
    # Gather all eligible nodes (privacy/capability/capacity/state gates).
    cands = _eligible_nodes(
        request, providers, active_jobs, trace, require_local=False
    )
    if not cands:
        return _finalize(
            STATUS_NO_NODE,
            request,
            "auto: no node satisfies privacy/capability/capacity gates",
            quota,
            trace,
        )

    # Partition into preference tiers. Each tier is filtered for affordability
    # (paid tiers drop out if budget exhausted) but privacy is already enforced.
    local = [(p, n) for (p, n) in cands if n.is_local]
    remote_cpu = [
        (p, n)
        for (p, n) in cands
        if (not n.is_local) and ("gpu" not in n.capabilities)
    ]
    remote_gpu = [
        (p, n)
        for (p, n) in cands
        if (not n.is_local) and ("gpu" in n.capabilities)
    ]
    hosted = [
        (p, n) for (p, n) in cands if p.kind == "hosted_api"
    ]

    def _affordable(tier: List[Tuple[ProviderFacts, NodeFacts]]) -> List[Tuple[ProviderFacts, NodeFacts]]:
        out = []
        for prov, node in tier:
            if prov.is_paid:
                if _budget_rejects(quota):
                    trace.append(
                        "auto: drop paid node {0} (budget exhausted)".format(
                            node.node_id
                        )
                    )
                    continue
                if request.cost_estimate > quota.remaining:
                    trace.append(
                        "auto: drop paid node {0} (cannot afford)".format(
                            node.node_id
                        )
                    )
                    continue
            out.append((prov, node))
        return out

    tiers = [
        ("local", local),
        ("remote_cpu", remote_cpu),
        ("remote_gpu", remote_gpu),
        ("hosted_api", hosted),
    ]

    for tier_name, tier in tiers:
        affordable = _affordable(tier)
        if not affordable:
            trace.append("auto: tier {0} empty or unaffordable".format(tier_name))
            continue
        prov, node = _pick_cheapest(affordable)
        if _approval_needed(prov, node):
            trace.append(
                "auto: tier {0} node {1} needs approval".format(
                    tier_name, node.node_id
                )
            )
            return _finalize(
                STATUS_WAITING_FOR_EXTERNAL_APPROVAL,
                request,
                "auto: selected node requires external approval",
                quota,
                trace,
                prov,
                node,
            )
        return _finalize(
            STATUS_OK,
            request,
            "auto: selected {0} node".format(tier_name),
            quota,
            trace,
            prov,
            node,
        )

    # All tiers exhausted/unaffordable.
    if _budget_rejects(quota):
        return _finalize(
            STATUS_REJECTED,
            request,
            "auto: paid budget exhausted and no free node available",
            quota,
            trace,
            rejection_code="BUDGET_EXHAUSTED",
        )
    return _finalize(
        STATUS_NO_NODE,
        request,
        "auto: no affordable node in any tier",
        quota,
        trace,
    )


# ---------------------------------------------------------------------------
# Public API
# ---------------------------------------------------------------------------


def schedule(
    request: JobRequest,
    providers: Tuple[ProviderFacts, ...],
    quota: QuotaState,
    active_jobs: Tuple[ActiveJob, ...] = (),
) -> Decision:
    """Produce an explainable scheduling Decision for `request`.

    Pure and deterministic: identical inputs always yield an identical Decision.
    """
    trace: List[str] = ["policy={0}".format(request.policy)]

    if request.policy not in VALID_POLICIES:
        return _finalize(
            STATUS_REJECTED,
            request,
            "unknown policy: {0}".format(request.policy),
            quota,
            trace,
            rejection_code="INVALID_POLICY",
        )

    # Global privacy sanity: if requirement itself is invalid, no node can serve.
    if request.privacy not in _PRIVACY_RANK:
        return _finalize(
            STATUS_REJECTED,
            request,
            "invalid privacy requirement: {0}".format(request.privacy),
            quota,
            trace,
            rejection_code="INVALID_PRIVACY",
        )

    if request.policy == POLICY_LOCAL_ONLY:
        return _select_local_only(request, providers, quota, active_jobs, trace)
    if request.policy == POLICY_PREFER_LOCAL:
        return _select_prefer_local(request, providers, quota, active_jobs, trace)
    if request.policy == POLICY_REMOTE_CPU:
        return _select_remote(
            request, providers, quota, active_jobs, trace, want_gpu=False
        )
    if request.policy == POLICY_REMOTE_GPU:
        return _select_remote(
            request, providers, quota, active_jobs, trace, want_gpu=True
        )
    if request.policy == POLICY_HOSTED_API:
        return _select_hosted_api(request, providers, quota, active_jobs, trace)
    if request.policy == POLICY_AUTO:
        return _auto_select(request, providers, quota, active_jobs, trace)

    # Unreachable, but keeps the function total.
    return _finalize(
        STATUS_REJECTED,
        request,
        "unhandled policy",
        quota,
        trace,
        rejection_code="INVALID_POLICY",
    )


def explain(decision: Decision) -> str:
    """Render a human-readable one-line explanation of a decision."""
    where = (
        "{0}/{1}".format(decision.provider_id, decision.node_id)
        if decision.provider_id
        else "-"
    )
    return "[{0}] policy={1} target={2} reason={3} quota={4}".format(
        decision.status,
        decision.policy,
        where,
        decision.reason,
        decision.quota_level,
    )