"""Tests for compute_scheduler. Asserts only, stdlib only, runnable via python3.

Run:
    python3 compute_scheduler_test.py
"""

import os
import sys

# Make the sibling module importable regardless of cwd.
sys.path.insert(
    0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "scripts")
)

from compute_scheduler import (  # noqa: E402
    ActiveJob,
    Decision,
    JobRequest,
    NodeFacts,
    POLICY_AUTO,
    POLICY_HOSTED_API,
    POLICY_LOCAL_ONLY,
    POLICY_PREFER_LOCAL,
    POLICY_REMOTE_CPU,
    POLICY_REMOTE_GPU,
    PRIVACY_LOCAL,
    PRIVACY_PRIVATE,
    PRIVACY_PUBLIC,
    PRIVACY_SHARED,
    ProviderFacts,
    QuotaState,
    STATUS_NO_NODE,
    STATUS_OK,
    STATUS_REJECTED,
    STATUS_WAITING_FOR_EXTERNAL_APPROVAL,
    explain,
    quota_warning,
    schedule,
)

PASS = 0


def check(cond, msg):
    global PASS
    assert cond, "FAIL: " + msg
    PASS += 1


# ---------------------------------------------------------------------------
# Fixtures
# ---------------------------------------------------------------------------


def make_providers():
    local_cpu = NodeFacts(
        node_id="local-cpu",
        provider_id="local",
        capabilities=frozenset({"cpu"}),
        privacy_class=PRIVACY_LOCAL,
        is_local=True,
        is_paid=False,
        cost_per_unit=0.0,
        capacity=2,
    )
    local_gpu = NodeFacts(
        node_id="local-gpu",
        provider_id="local",
        capabilities=frozenset({"cpu", "gpu"}),
        privacy_class=PRIVACY_LOCAL,
        is_local=True,
        is_paid=False,
        cost_per_unit=0.0,
        capacity=1,
    )
    remote_cpu = NodeFacts(
        node_id="cloud-cpu",
        provider_id="cloud",
        capabilities=frozenset({"cpu"}),
        privacy_class=PRIVACY_PRIVATE,
        is_local=False,
        is_paid=True,
        cost_per_unit=1.0,
        capacity=4,
    )
    remote_gpu = NodeFacts(
        node_id="cloud-gpu",
        provider_id="cloud",
        capabilities=frozenset({"cpu", "gpu"}),
        privacy_class=PRIVACY_PRIVATE,
        is_local=False,
        is_paid=True,
        cost_per_unit=5.0,
        capacity=2,
    )
    hosted = NodeFacts(
        node_id="api-1",
        provider_id="apico",
        capabilities=frozenset({"cpu"}),
        privacy_class=PRIVACY_PUBLIC,
        is_local=False,
        is_paid=True,
        cost_per_unit=2.0,
        capacity=100,
    )
    return (
        ProviderFacts("local", "local", False, (local_cpu, local_gpu)),
        ProviderFacts("cloud", "cloud", True, (remote_cpu, remote_gpu)),
        ProviderFacts("apico", "hosted_api", True, (hosted,)),
    )


def job(policy, caps=None, privacy=PRIVACY_LOCAL, gpu=False, cost=1.0):
    return JobRequest(
        job_id="j1",
        required_capabilities=frozenset(caps or {"cpu"}),
        privacy=privacy,
        policy=policy,
        prefers_gpu=gpu,
        cost_estimate=cost,
    )


# ---------------------------------------------------------------------------
# Tests
# ---------------------------------------------------------------------------


def test_local_only():
    d = schedule(job(POLICY_LOCAL_ONLY), make_providers(), QuotaState(100, 100))
    check(d.status == STATUS_OK, "local_only ok")
    check(d.node_id in ("local-cpu", "local-gpu"), "local_only picks local node")
    check(d.provider_id == "local", "local_only provider local")


def test_local_only_no_local_node():
    providers = (ProviderFacts("cloud", "cloud", True, (
        NodeFacts("c", "cloud", frozenset({"cpu"}), PRIVACY_PRIVATE, False, True, 1.0),
    ),),)
    d = schedule(job(POLICY_LOCAL_ONLY), providers, QuotaState(100, 100))
    check(d.status == STATUS_NO_NODE, "local_only no local -> NO_NODE")


def test_prefer_local_uses_local():
    d = schedule(job(POLICY_PREFER_LOCAL), make_providers(), QuotaState(100, 100))
    check(d.status == STATUS_OK and d.node_id == "local-cpu",
          "prefer_local uses local cheapest")


def test_prefer_local_falls_back_remote():
    providers = (ProviderFacts("cloud", "cloud", True, (
        NodeFacts("c", "cloud", frozenset({"cpu"}), PRIVACY_PRIVATE, False, True, 1.0),
    ),),)
    d = schedule(job(POLICY_PREFER_LOCAL, privacy=PRIVACY_PRIVATE), providers,
                 QuotaState(100, 100))
    check(d.status == STATUS_OK and d.node_id == "c",
          "prefer_local remote fallback")


def test_remote_cpu():
    d = schedule(job(POLICY_REMOTE_CPU, privacy=PRIVACY_PRIVATE), make_providers(),
                 QuotaState(100, 100))
    check(d.status == STATUS_OK and d.node_id == "cloud-cpu",
          "remote_cpu picks cloud-cpu")


def test_remote_gpu():
    d = schedule(job(POLICY_REMOTE_GPU, caps={"gpu"}, privacy=PRIVACY_PRIVATE),
                 make_providers(), QuotaState(100, 100))
    check(d.status == STATUS_OK and d.node_id == "cloud-gpu",
          "remote_gpu picks cloud-gpu")


def test_remote_gpu_none_available():
    providers = (ProviderFacts("cloud", "cloud", True, (
        NodeFacts("c", "cloud", frozenset({"cpu"}), PRIVACY_PRIVATE, False, True, 1.0),
    ),),)
    d = schedule(job(POLICY_REMOTE_GPU, caps={"gpu"}, privacy=PRIVACY_PRIVATE),
                 providers, QuotaState(100, 100))
    check(d.status == STATUS_NO_NODE, "remote_gpu no gpu -> NO_NODE")


def test_hosted_api():
    d = schedule(job(POLICY_HOSTED_API, privacy=PRIVACY_PUBLIC), make_providers(),
                 QuotaState(100, 100))
    check(d.status == STATUS_OK and d.provider_id == "apico",
          "hosted_api picks apico")


def test_auto_prefers_local():
    d = schedule(job(POLICY_AUTO), make_providers(), QuotaState(100, 100))
    check(d.status == STATUS_OK and d.node_id == "local-cpu",
          "auto prefers local")


def test_auto_privacy_never_overridden():
    # Job requires LOCAL privacy; only public hosted node exists.
    providers = (ProviderFacts("apico", "hosted_api", True, (
        NodeFacts("api-1", "apico", frozenset({"cpu"}), PRIVACY_PUBLIC, False, True, 2.0),
    ),),)
    d = schedule(job(POLICY_AUTO, privacy=PRIVACY_LOCAL), providers,
                 QuotaState(100, 100))
    check(d.status == STATUS_NO_NODE,
          "auto never overrides privacy -> NO_NODE (not the public node)")
    check(d.node_id is None, "auto privacy: no node selected")


def test_auto_zero_paid_budget_rejected():
    # Only paid remote nodes; remaining budget 0.
    providers = (ProviderFacts("cloud", "cloud", True, (
        NodeFacts("c", "cloud", frozenset({"cpu"}), PRIVACY_PRIVATE, False, True, 1.0),
    ),),)
    d = schedule(job(POLICY_AUTO, privacy=PRIVACY_PRIVATE), providers,
                 QuotaState(100, 0))
    check(d.status == STATUS_REJECTED, "auto zero paid budget -> REJECTED")
    check(d.rejection_code == "BUDGET_EXHAUSTED", "auto zero budget code")


def test_auto_uses_free_local_even_if_paid_budget_zero():
    # Local free node exists; paid budget is zero. Auto must still use local.
    d = schedule(job(POLICY_AUTO), make_providers(), QuotaState(100, 0))
    check(d.status == STATUS_OK and d.node_id == "local-cpu",
          "auto uses free local despite zero paid budget")


def test_paid_node_rejected_when_budget_insufficient():
    providers = (ProviderFacts("cloud", "cloud", True, (
        NodeFacts("c", "cloud", frozenset({"cpu"}), PRIVACY_PRIVATE, False, True, 1.0),
    ),),)
    d = schedule(job(POLICY_REMOTE_CPU, privacy=PRIVACY_PRIVATE, cost=50.0),
                 providers, QuotaState(100, 10))
    check(d.status == STATUS_REJECTED, "insufficient budget -> REJECTED")
    check(d.rejection_code == "BUDGET_INSUFFICIENT", "insufficient budget code")


def test_approval_gate():
    node = NodeFacts(
        node_id="locked",
        provider_id="local",
        capabilities=frozenset({"cpu"}),
        privacy_class=PRIVACY_LOCAL,
        is_local=True,
        is_paid=False,
        requires_approval=True,
    )
    providers = (ProviderFacts("local", "local", False, (node,)),)
    d = schedule(job(POLICY_LOCAL_ONLY), providers, QuotaState(100, 100))
    check(d.status == STATUS_WAITING_FOR_EXTERNAL_APPROVAL,
          "approval-required node -> WAITING_FOR_EXTERNAL_APPROVAL")


def test_capacity_full_skips_node():
    node = NodeFacts(
        node_id="busy",
        provider_id="local",
        capabilities=frozenset({"cpu"}),
        privacy_class=PRIVACY_LOCAL,
        is_local=True,
        is_paid=False,
        capacity=1,
    )
    providers = (ProviderFacts("local", "local", False, (node,)),)
    active = (ActiveJob(node_id="busy", job_id="other"),)
    d = schedule(job(POLICY_LOCAL_ONLY), providers, QuotaState(100, 100), active)
    check(d.status == STATUS_NO_NODE, "node at capacity -> NO_NODE")


def test_draining_node_skipped():
    node = NodeFacts(
        node_id="drain",
        provider_id="local",
        capabilities=frozenset({"cpu"}),
        privacy_class=PRIVACY_LOCAL,
        is_local=True,
        is_paid=False,
        state="draining",
    )
    providers = (ProviderFacts("local", "local", False, (node,)),)
    d = schedule(job(POLICY_LOCAL_ONLY), providers, QuotaState(100, 100))
    check(d.status == STATUS_NO_NODE, "draining node -> NO_NODE")


def test_invalid_policy_rejected():
    d = schedule(job("nonsense"), make_providers(), QuotaState(100, 100))
    check(d.status == STATUS_REJECTED and d.rejection_code == "INVALID_POLICY",
          "invalid policy rejected")


def test_invalid_privacy_rejected():
    d = schedule(job(POLICY_AUTO, privacy="weird"), make_providers(),
                 QuotaState(100, 100))
    check(d.status == STATUS_REJECTED and d.rejection_code == "INVALID_PRIVACY",
          "invalid privacy rejected")


def test_quota_warning_levels():
    check(quota_warning(QuotaState(100, 100))[0] == "none", "quota none")
    check(quota_warning(QuotaState(100, 20))[0] == "info", "quota info")
    check(quota_warning(QuotaState(100, 5))[0] == "warning", "quota warning")
    check(quota_warning(QuotaState(100, 0))[0] == "critical", "quota critical")


def test_quota_warning_attached_to_decision():
    d = schedule(job(POLICY_LOCAL_ONLY), make_providers(), QuotaState(100, 5))
    check(d.quota_level == "warning", "decision carries quota warning level")


def test_determinism():
    a = schedule(job(POLICY_AUTO), make_providers(), QuotaState(100, 100))
    b = schedule(job(POLICY_AUTO), make_providers(), QuotaState(100, 100))
    check(a == b, "deterministic identical output")


def test_explain_returns_string():
    d = schedule(job(POLICY_AUTO), make_providers(), QuotaState(100, 100))
    s = explain(d)
    check(isinstance(s, str) and "auto" in s, "explain renders string")


def test_decision_is_frozen():
    d = schedule(job(POLICY_AUTO), make_providers(), QuotaState(100, 100))
    try:
        d.status = "x"  # type: ignore
        raised = False
    except Exception:
        raised = True
    check(raised, "Decision is immutable")


def main():
    tests = [v for k, v in sorted(globals().items()) if k.startswith("test_")]
    for t in tests:
        t()
    print("OK: {0} checks across {1} tests".format(PASS, len(tests)))


if __name__ == "__main__":
    main()