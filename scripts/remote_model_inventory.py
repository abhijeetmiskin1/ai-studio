#!/usr/bin/env python3
"""AI Studio remote model inventory (stdlib only).

Validates a model inventory manifest for remote nodes. No network, no shell,
no model download. Model ids are validated; runtime and memory class are a
closed vocabulary. The local Mac's unified memory is never merged with remote
VRAM/RAM pools.
"""
import argparse
import json
import re
import sys

SCHEMA = "ai-studio.remote-model-inventory/1"
MODEL_RE = re.compile(r"^[A-Za-z0-9._/-]{1,120}$")
RUNTIMES = {"mlx", "vllm", "llama_cpp", "transformers", "cpu", "unknown"}
MEMORY_CLASSES = {"unified", "vram", "ram"}


class InventoryError(Exception):
    pass


def validate_model_id(model_id):
    if not isinstance(model_id, str) or not MODEL_RE.match(model_id):
        raise InventoryError("invalid model id")
    if model_id.startswith("/") or model_id.endswith("/") or ".." in model_id.split("/"):
        raise InventoryError("model id has invalid path segments")
    return model_id


def validate(inventory):
    if not isinstance(inventory, dict):
        raise InventoryError("inventory must be an object")
    if inventory.get("schema_version") != SCHEMA:
        raise InventoryError("schema_version mismatch")
    nodes = inventory.get("nodes")
    if not isinstance(nodes, list) or not nodes:
        raise InventoryError("nodes must be a non-empty list")
    seen_nodes = set()
    for node in nodes:
        if not isinstance(node, dict):
            raise InventoryError("node must be an object")
        node_id = node.get("node_id")
        if not isinstance(node_id, str) or not node_id or node_id in seen_nodes:
            raise InventoryError("duplicate or missing node_id")
        seen_nodes.add(node_id)
        if node.get("runtime") not in RUNTIMES:
            raise InventoryError("unsupported runtime")
        if node.get("memory_class") not in MEMORY_CLASSES:
            raise InventoryError("unsupported memory class")
        models = node.get("models")
        if not isinstance(models, list):
            raise InventoryError("models must be a list")
        for model in models:
            if not isinstance(model, dict):
                raise InventoryError("model entry must be an object")
            validate_model_id(model.get("id"))
            revision = model.get("revision", "main")
            if not isinstance(revision, str) or not revision:
                raise InventoryError("revision must be a non-empty string")
    return True


def main():
    p = argparse.ArgumentParser()
    sub = p.add_subparsers(dest="cmd", required=True)
    sub.add_parser("validate")
    args = p.parse_args()
    try:
        if args.cmd == "validate":
            inventory = json.load(sys.stdin)
            validate(inventory)
            print(json.dumps({"ok": True}))
            return 0
    except (InventoryError, json.JSONDecodeError) as exc:
        print(json.dumps({"ok": False, "error": str(exc)}))
        return 1
    return 2


if __name__ == "__main__":
    sys.exit(main())