#!/usr/bin/env python3
"""Deterministic calculation engine (safe, bounded, no eval/exec).

Parses expressions with Python's ast module and walks an allowlist of node
types. Untrusted strings are never passed to eval, exec, sympify or parse_expr.

Runs under environments/math (sympy, pint). Exposes an `exec_request(dict)`
function used by both the HTTP service and the CLI.

Operations:
  eval      exact/float arithmetic, functions, percentages ("20% of 50")
  base      integer base conversion (2..36)
  convert   physical unit conversion (pint)
  stats     mean/median/stdev/variance/min/max/sum
  simplify  symbolic simplify / expand / factor / diff / integrate
  solve     solve an equation for a symbol
  matrix    det / inv / T / rref / eigenvals
  verify    compare a claimed value against an exact computation
"""
import ast
import json
import math
import re
import signal
import sys
from decimal import Decimal
from fractions import Fraction

MAX_EXPR_LEN = 512
MAX_NODES = 200
MAX_DEPTH = 40
MAX_POW = 10000
MAX_INT_BITS = 4096
MAX_COLLECTION = 1000
TIME_LIMIT_S = 3


class CalcError(Exception):
    pass


def _guard_timeout(signum, frame):
    raise CalcError("computation time limit exceeded")


FUNCS = {
    "abs": abs, "round": round, "min": min, "max": max,
    "sqrt": math.sqrt, "log": math.log, "log10": math.log10, "log2": math.log2,
    "exp": math.exp, "sin": math.sin, "cos": math.cos, "tan": math.tan,
    "asin": math.asin, "acos": math.acos, "atan": math.atan, "atan2": math.atan2,
    "floor": math.floor, "ceil": math.ceil, "trunc": math.trunc,
    "hypot": math.hypot, "degrees": math.degrees, "radians": math.radians,
    "factorial": math.factorial, "gcd": math.gcd, "lcm": math.lcm,
    "comb": math.comb, "perm": math.perm,
    "Fraction": Fraction, "Decimal": Decimal,
}
CONSTS = {"pi": math.pi, "e": math.e, "tau": math.tau}
BIN_OPS = {
    ast.Add: lambda a, b: a + b,
    ast.Sub: lambda a, b: a - b,
    ast.Mult: lambda a, b: a * b,
    ast.Div: lambda a, b: Fraction(a, b) if isinstance(a, int) and isinstance(b, int) else a / b,
    ast.FloorDiv: lambda a, b: a // b,
    ast.Mod: lambda a, b: a % b,
    ast.Pow: lambda a, b: a ** b,
    ast.BitAnd: lambda a, b: a & b,
    ast.BitOr: lambda a, b: a | b,
    ast.BitXor: lambda a, b: a ^ b,
    ast.LShift: lambda a, b: a << b,
    ast.RShift: lambda a, b: a >> b,
}
UNARY = {ast.UAdd: lambda a: +a, ast.USub: lambda a: -a, ast.Invert: lambda a: ~a}


def _check_size(value):
    if isinstance(value, int) and value.bit_length() > MAX_INT_BITS:
        raise CalcError("integer magnitude exceeds limit")
    if isinstance(value, float) and (math.isnan(value) or math.isinf(value)):
        raise CalcError("non-finite result")
    return value


def _walk(node, depth=0):
    if depth > MAX_DEPTH:
        raise CalcError("expression nesting too deep")
    if isinstance(node, ast.Expression):
        return _walk(node.body, depth + 1)
    if isinstance(node, ast.Constant):
        if isinstance(node.value, bool) or not isinstance(node.value, (int, float)):
            raise CalcError("only numeric literals are allowed")
        return _check_size(node.value)
    if isinstance(node, ast.Name):
        if node.id in CONSTS:
            return CONSTS[node.id]
        raise CalcError("unknown name: " + node.id)
    if isinstance(node, ast.UnaryOp) and type(node.op) in UNARY:
        return _check_size(UNARY[type(node.op)](_walk(node.operand, depth + 1)))
    if isinstance(node, ast.BinOp) and type(node.op) in BIN_OPS:
        left = _walk(node.left, depth + 1)
        right = _walk(node.right, depth + 1)
        if isinstance(node.op, ast.Pow):
            if not isinstance(right, int) or abs(right) > MAX_POW:
                raise CalcError("exponent out of bounds")
        if isinstance(node.op, ast.LShift) and (not isinstance(right, int) or right > MAX_POW):
            raise CalcError("shift out of bounds")
        try:
            return _check_size(BIN_OPS[type(node.op)](left, right))
        except ZeroDivisionError:
            raise CalcError("division by zero")
    if isinstance(node, ast.Call):
        if not isinstance(node.func, ast.Name) or node.func.id not in FUNCS:
            raise CalcError("function not allowed")
        if node.keywords:
            raise CalcError("keyword arguments not allowed")
        args = [_walk(a, depth + 1) for a in node.args]
        try:
            return _check_size(FUNCS[node.func.id](*args))
        except (ValueError, TypeError, OverflowError) as exc:
            raise CalcError("function error: %s" % exc)
    raise CalcError("disallowed expression element: " + type(node).__name__)


def _prepare(expr):
    if not isinstance(expr, str) or not expr.strip():
        raise CalcError("expression required")
    if len(expr) > MAX_EXPR_LEN:
        raise CalcError("expression too long")
    text = expr.strip()
    # "20% of 50" -> (20/100)*50 ; "50 + 10%" -> 50 + (50*10/100)
    m = re.fullmatch(r"\s*([0-9.]+)\s*%\s*of\s*(.+)\s*", text, re.I)
    if m:
        text = "(%s/100)*(%s)" % (m.group(1), m.group(2))
    else:
        m = re.fullmatch(r"\s*(.+?)\s*([+\-])\s*([0-9.]+)\s*%\s*", text)
        if m:
            text = "(%s)%s((%s)*(%s)/100)" % (m.group(1), m.group(2), m.group(1), m.group(3))
    return text


def _parse(expr):
    text = _prepare(expr)
    try:
        tree = ast.parse(text, mode="eval")
    except SyntaxError as exc:
        raise CalcError("invalid syntax: %s" % exc.msg)
    count = sum(1 for _ in ast.walk(tree))
    if count > MAX_NODES:
        raise CalcError("expression too complex")
    return tree


def _num_out(value):
    if isinstance(value, Fraction):
        return {"exact": "%d/%d" % (value.numerator, value.denominator),
                "decimal": repr(float(value)), "is_exact": True}
    if isinstance(value, Decimal):
        return {"exact": str(value), "decimal": str(value), "is_exact": True}
    if isinstance(value, int):
        return {"exact": str(value), "decimal": str(value), "is_exact": True}
    if isinstance(value, float):
        return {"exact": None, "decimal": repr(value), "is_exact": False}
    return {"exact": None, "decimal": str(value), "is_exact": False}


def op_eval(req):
    value = _walk(_parse(req.get("expr", "")))
    out = _num_out(value)
    return {"op": "eval", "expr": req.get("expr"), "result": out["decimal"],
            "exact": out["exact"], "is_exact": out["is_exact"]}


def op_base(req):
    value = req.get("value")
    from_base = int(req.get("from_base", 10))
    to_base = int(req.get("to_base", 16))
    if not (2 <= from_base <= 36 and 2 <= to_base <= 36):
        raise CalcError("base must be 2..36")
    try:
        n = int(str(value).strip(), from_base)
    except ValueError:
        raise CalcError("value is not valid in base %d" % from_base)
    if abs(n).bit_length() > MAX_INT_BITS:
        raise CalcError("integer magnitude exceeds limit")
    digits = "0123456789abcdefghijklmnopqrstuvwxyz"
    sign = "-" if n < 0 else ""
    n = abs(n)
    if n == 0:
        s = "0"
    else:
        buf = []
        while n:
            buf.append(digits[n % to_base])
            n //= to_base
        s = "".join(reversed(buf))
    return {"op": "base", "result": sign + s, "decimal": str(int(str(value).strip(), from_base)),
            "from_base": from_base, "to_base": to_base}


_UNIT_RE = re.compile(r"^\s*([-+0-9.eE]+)\s*([A-Za-z0-9°µ/^*\- ]{1,24}?)\s*(?:to|in)\s*([A-Za-z0-9°µ/^*\- ]{1,24})\s*$")


def op_convert(req):
    import pint
    ureg = pint.UnitRegistry()
    text = req.get("expr") or ""
    if text:
        m = _UNIT_RE.match(text)
        if not m:
            raise CalcError("expected '5 km to miles'")
        value, src, dst = m.group(1), m.group(2), m.group(3)
    else:
        value, src, dst = req.get("value"), req.get("from"), req.get("to")
    for u in (str(src), str(dst)):
        if not re.fullmatch(r"[A-Za-z0-9°µ/^*\- ]{1,24}", u):
            raise CalcError("invalid unit")
    # Practical temperature aliases: bare F/C mean Fahrenheit/Celsius here.
    alias = {"F": "degF", "°F": "degF", "C": "degC", "°C": "degC"}
    src = alias.get(str(src).strip(), str(src).strip())
    dst = alias.get(str(dst).strip(), str(dst).strip())
    try:
        q = ureg.Quantity(float(value), src)
        converted = q.to(dst)
    except Exception as exc:
        raise CalcError("unit conversion failed: %s" % str(exc)[:120])
    return {"op": "convert", "result": "%.10g %s" % (converted.magnitude, converted.units),
            "value": float(converted.magnitude), "unit": str(converted.units),
            "from": src, "to": dst}


def op_stats(req):
    values = req.get("values")
    if not isinstance(values, list) or not values or len(values) > MAX_COLLECTION:
        raise CalcError("values must be a non-empty list (<=1000)")
    nums = []
    for v in values:
        if isinstance(v, bool) or not isinstance(v, (int, float)):
            raise CalcError("values must be numbers")
        nums.append(v)
    import statistics as st
    metrics = req.get("metrics") or ["mean", "median", "stdev", "min", "max", "sum"]
    fn = {"mean": st.mean, "median": st.median, "min": min, "max": max, "sum": sum,
          "variance": st.variance, "stdev": st.stdev, "pstdev": st.pstdev}
    out = {}
    for m in metrics:
        if m not in fn:
            raise CalcError("unsupported metric: " + str(m))
        out[m] = fn[m](nums) if len(nums) > 1 or m not in ("stdev", "variance") else 0.0
    return {"op": "stats", "n": len(nums), "result": out}


def _to_sympy(node, sp, depth=0):
    if depth > MAX_DEPTH:
        raise CalcError("expression too deep")
    if isinstance(node, ast.Expression):
        return _to_sympy(node.body, sp, depth + 1)
    if isinstance(node, ast.Constant):
        if isinstance(node.value, bool) or not isinstance(node.value, (int, float)):
            raise CalcError("numeric literals only")
        return sp.Integer(node.value) if isinstance(node.value, int) else sp.Float(node.value)
    if isinstance(node, ast.Name):
        if not re.fullmatch(r"[A-Za-z]{1,3}", node.id):
            raise CalcError("symbol names must be 1-3 letters")
        if node.id == "pi":
            return sp.pi
        if node.id == "e":
            return sp.E
        return sp.Symbol(node.id)
    if isinstance(node, ast.UnaryOp) and type(node.op) in UNARY:
        v = _to_sympy(node.operand, sp, depth + 1)
        return -v if isinstance(node.op, ast.USub) else v
    if isinstance(node, ast.BinOp):
        a = _to_sympy(node.left, sp, depth + 1)
        b = _to_sympy(node.right, sp, depth + 1)
        if isinstance(node.op, ast.Add):
            return a + b
        if isinstance(node.op, ast.Sub):
            return a - b
        if isinstance(node.op, ast.Mult):
            return a * b
        if isinstance(node.op, ast.Div):
            return a / b
        if isinstance(node.op, ast.Pow):
            if isinstance(node.right, ast.Constant) and isinstance(node.right.value, int):
                if abs(node.right.value) > 100:
                    raise CalcError("symbolic exponent out of bounds")
            return a ** b
    if isinstance(node, ast.Call):
        if not isinstance(node.func, ast.Name) or node.keywords:
            raise CalcError("function not allowed")
        name = node.func.id
        allowed = {"sin": sp.sin, "cos": sp.cos, "tan": sp.tan, "exp": sp.exp,
                   "log": sp.log, "sqrt": sp.sqrt, "Abs": sp.Abs}
        if name not in allowed or len(node.args) != 1:
            raise CalcError("symbolic function not allowed: " + name)
        return allowed[name](_to_sympy(node.args[0], sp, depth + 1))
    raise CalcError("disallowed symbolic element: " + type(node).__name__)


def op_symbolic(req):
    import sympy as sp
    expr = req.get("expr") or ""
    action = req.get("action") or ("solve" if req.get("op") == "solve" else "simplify")
    sym = req.get("symbol") or "x"
    if not re.fullmatch(r"[A-Za-z]{1,3}", sym):
        raise CalcError("invalid symbol")
    if action == "solve":
        eq = expr.split("=")
        if len(eq) != 2:
            raise CalcError("solve needs an equation with '='")
        lhs = _to_sympy(_parse(eq[0]), sp)
        rhs = _to_sympy(_parse(eq[1]), sp)
        sols = sp.solve(sp.Eq(lhs, rhs), sp.Symbol(sym), dict=False)
        return {"op": "solve", "result": [str(s) for s in sols], "symbol": sym}

    tree = _parse(expr)
    sx = _to_sympy(tree, sp)
    if action == "simplify":
        res = sp.simplify(sx)
    elif action == "expand":
        res = sp.expand(sx)
    elif action == "factor":
        res = sp.factor(sx)
    elif action == "diff":
        res = sp.diff(sx, sp.Symbol(sym))
    elif action == "integrate":
        res = sp.integrate(sx, sp.Symbol(sym))
    else:
        raise CalcError("unsupported symbolic action")
    return {"op": "symbolic", "action": action, "result": str(res), "symbol": sym}


def op_matrix(req):
    import sympy as sp
    a = req.get("a")
    if not isinstance(a, list) or not a or len(a) > 4 or any(not isinstance(r, list) for r in a):
        raise CalcError("matrix must be a list of rows (<=4)")
    if any(len(r) != len(a[0]) or len(r) > 4 for r in a):
        raise CalcError("matrix must be rectangular")
    for row in a:
        for v in row:
            if isinstance(v, bool) or not isinstance(v, (int, float, str)):
                raise CalcError("matrix values must be numbers")
    m = sp.Matrix(a)
    action = req.get("action", "det")
    if action == "det":
        if m.rows != m.cols:
            raise CalcError("det needs a square matrix")
        res = m.det()
    elif action == "inv":
        if m.rows != m.cols or m.det() == 0:
            raise CalcError("inverse needs a non-singular square matrix")
        res = m.inv()
    elif action == "T":
        res = m.T
    elif action == "rref":
        res = m.rref()[0]
    elif action == "eigenvals":
        res = m.eigenvals()
    elif action == "multiply":
        b = req.get("b")
        if not isinstance(b, list):
            raise CalcError("multiply needs matrix b")
        res = m * sp.Matrix(b)
    else:
        raise CalcError("unsupported matrix action")
    return {"op": "matrix", "action": action, "result": str(res)}


def op_verify(req):
    expr = req.get("expr") or ""
    claimed = req.get("claimed")
    if claimed is None:
        raise CalcError("claimed value required")
    value = _walk(_parse(expr))
    tol = float(req.get("tolerance", 0))
    try:
        claim = Fraction(str(claimed)) if "." not in str(claimed) and "/" in str(claimed) else float(claimed)
    except Exception:
        raise CalcError("claimed value is not numeric")
    if isinstance(claim, Fraction) and isinstance(value, Fraction):
        match = claim == value
    else:
        match = abs(float(claim) - float(value)) <= tol
    return {"op": "verify", "match": bool(match), "computed": _num_out(value)["decimal"],
            "claimed": str(claimed), "tolerance": tol}


OPS = {
    "eval": op_eval, "base": op_base, "convert": op_convert, "stats": op_stats,
    "symbolic": op_symbolic, "solve": op_symbolic, "matrix": op_matrix,
    "verify": op_verify,
}


def exec_request(req):
    if not isinstance(req, dict):
        raise CalcError("request must be an object")
    op = req.get("op")
    if op not in OPS:
        raise CalcError("unsupported op")
    armed = False
    try:
        old = signal.signal(signal.SIGALRM, _guard_timeout)
        signal.setitimer(signal.ITIMER_REAL, TIME_LIMIT_S)
        armed = True
    except (ValueError, AttributeError):
        # Not in the main thread (e.g. threaded server): rely on bounds only.
        armed = False
    try:
        result = OPS[op](req)
        result["ok"] = True
        result["engine"] = "calc-v1"
        result["timed"] = armed
        return result
    finally:
        if armed:
            signal.setitimer(signal.ITIMER_REAL, 0)
            signal.signal(signal.SIGALRM, old)


def main():
    raw = sys.stdin.read() if len(sys.argv) == 1 else " ".join(sys.argv[1:])
    try:
        req = json.loads(raw)
    except Exception:
        req = {"op": "eval", "expr": raw}
    try:
        print(json.dumps(exec_request(req), indent=2))
    except CalcError as exc:
        print(json.dumps({"ok": False, "error": str(exc)}, indent=2))
        return 2
    return 0


if __name__ == "__main__":
    sys.exit(main())
