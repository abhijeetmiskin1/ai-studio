#!/usr/bin/env python3
"""Deterministic calculator conformance suite (32 cases).

Runs under environments/math. Prints JSON summary and failures.
"""
import json
import math
import sys

from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent.parent / "scripts"))
import calc_engine as ce

CASES = []


def case(name, req, checker):
    CASES.append((name, req, checker))


def eq(expected, tol=1e-9):
    def f(r):
        if not r.get("ok"):
            return False
        val = float(str(r.get("result")).split()[0].replace("/", "/")) if False else None
        try:
            val = float(r.get("value")) if "value" in r else float(r.get("result"))
        except Exception:
            try:
                val = float(r.get("computed"))
            except Exception:
                return str(r.get("result")) == str(expected)
        return abs(val - expected) <= tol
    return f


def exact(expected):
    def f(r):
        return r.get("ok") and str(r.get("result")) == str(expected)
    return f


def fails(r):
    return (not r.get("ok")) and bool(r.get("error"))


# arithmetic
case("mul_add", {"op": "eval", "expr": "17*23+9"}, exact("400"))
case("precedence", {"op": "eval", "expr": "2+3*4"}, exact("14"))
case("parens", {"op": "eval", "expr": "(2+3)*4"}, exact("20"))
case("exact_fraction", {"op": "eval", "expr": "10/4"}, lambda r: r["exact"] == "5/2")
case("pow", {"op": "eval", "expr": "2**10"}, exact("1024"))
case("mod", {"op": "eval", "expr": "17%5"}, exact("2"))
case("negative", {"op": "eval", "expr": "-7+3"}, exact("-4"))
case("fraction_add", {"op": "eval", "expr": "1/3+1/6"}, lambda r: r["exact"] == "1/2")
case("bitwise", {"op": "eval", "expr": "0b1010 | 0b0101"}, exact("15"))
case("shift", {"op": "eval", "expr": "1 << 8"}, exact("256"))

# percentages
case("percent_of", {"op": "eval", "expr": "20% of 50"}, eq(10.0))
case("percent_increase", {"op": "eval", "expr": "50+10%"}, eq(55.0))

# bases
case("dec_to_hex", {"op": "base", "value": "48879", "from_base": 10, "to_base": 16}, exact("beef"))
case("hex_to_dec", {"op": "base", "value": "beef", "from_base": 16, "to_base": 10}, exact("48879"))
case("dec_to_bin", {"op": "base", "value": "255", "from_base": 10, "to_base": 2}, exact("11111111"))

# functions
case("sqrt", {"op": "eval", "expr": "sqrt(144)"}, eq(12.0))
case("factorial", {"op": "eval", "expr": "factorial(5)"}, exact("120"))
case("gcd", {"op": "eval", "expr": "gcd(48,18)"}, exact("6"))
case("log10", {"op": "eval", "expr": "log10(1000)"}, eq(3.0))

# units
case("km_miles", {"op": "convert", "expr": "5 km to miles"}, eq(3.106855961, 1e-6))
case("f_to_c", {"op": "convert", "expr": "72 F to C"}, eq(22.2222222, 1e-4))
case("hours_minutes", {"op": "convert", "expr": "1 hour to minute"}, eq(60.0, 1e-6))
case("kg_lb", {"op": "convert", "expr": "2 kg to lb"}, eq(4.409245244, 1e-6))

# statistics
case("stats_mean", {"op": "stats", "values": [1, 2, 3, 4], "metrics": ["mean"]},
     lambda r: r["ok"] and r["result"]["mean"] == 2.5)
case("stats_median", {"op": "stats", "values": [5, 1, 3], "metrics": ["median"]},
     lambda r: r["ok"] and r["result"]["median"] == 3)
case("stats_stdev", {"op": "stats", "values": [2, 4, 4, 4, 5, 5, 7, 9], "metrics": ["stdev"]},
     lambda r: r["ok"] and abs(r["result"]["stdev"] - 2.138089935299395) < 1e-9)

# symbolic
case("identity", {"op": "symbolic", "expr": "sin(x)**2+cos(x)**2", "action": "simplify"}, exact("1"))
case("expand", {"op": "symbolic", "expr": "(x+1)**2", "action": "expand"}, exact("x**2 + 2*x + 1"))
case("solve_linear", {"op": "solve", "expr": "2*x+3=7", "symbol": "x"}, lambda r: r["ok"] and r["result"] == ["2"])
case("solve_quadratic", {"op": "solve", "expr": "x**2-5*x+6=0", "symbol": "x"},
     lambda r: r["ok"] and set(r["result"]) == {"2", "3"})

# matrix / verify
case("matrix_det", {"op": "matrix", "a": [[1, 2], [3, 4]], "action": "det"}, exact("-2"))
case("verify_true", {"op": "verify", "expr": "17*23+9", "claimed": "400"}, lambda r: r["ok"] and r["match"] is True)
case("verify_false", {"op": "verify", "expr": "17*23+9", "claimed": "404"}, lambda r: r["ok"] and r["match"] is False)

# safety: all must be rejected
case("block_import", {"op": "eval", "expr": "__import__('os').system('id')"}, fails)
case("block_open", {"op": "eval", "expr": "open('/etc/passwd').read()"}, fails)
case("block_attr", {"op": "eval", "expr": "(1).__class__"}, fails)
case("block_huge_pow", {"op": "eval", "expr": "2**999999"}, fails)
case("block_lambda", {"op": "eval", "expr": "(lambda: 1)()"}, fails)
case("block_comprehension", {"op": "eval", "expr": "[x for x in range(3)]"}, fails)
case("block_string", {"op": "eval", "expr": "'a'*3"}, fails)
case("block_division_zero", {"op": "eval", "expr": "1/0"}, fails)


def main():
    results = []
    for name, req, check in CASES:
        try:
            r = ce.exec_request(req)
        except ce.CalcError as exc:
            r = {"ok": False, "error": str(exc)}
        except Exception as exc:
            r = {"ok": False, "error": "crash: " + type(exc).__name__}
        try:
            ok = bool(check(r))
        except Exception:
            ok = False
        results.append({"case": name, "pass": ok,
                        "result": r.get("result"), "error": r.get("error")})
    passed = sum(1 for x in results if x["pass"])
    print(json.dumps({"total": len(results), "passed": passed,
                      "failures": [x for x in results if not x["pass"]]}, indent=2))
    return 0 if passed == len(results) else 1


if __name__ == "__main__":
    sys.exit(main())
