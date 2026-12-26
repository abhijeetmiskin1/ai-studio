#!/usr/bin/env python3
"""AI Studio Compute Fabric 1.3 candidate — loopback provider/node/job service."""
import hashlib, http.server, ipaddress, json, os, re, secrets, socket, sqlite3, sys, time, urllib.error, urllib.parse, urllib.request
from datetime import datetime, timezone
import compute_scheduler_v4 as sched

_DEFAULT_ROOT=os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ROOT=os.environ.get("AI_STUDIO_COMPUTE_ROOT") or os.environ.get("AI_STUDIO_ROOT") or (os.path.join(_DEFAULT_ROOT,"candidate") if os.environ.get("AI_STUDIO_CANDIDATE")=="1" else _DEFAULT_ROOT)
DB=os.path.join(ROOT,"registry","compute.db")
PROVIDERS=os.path.join(ROOT,"config","compute_providers.json")
INVENTORY=os.path.join(ROOT,"config","remote_model_inventory.json")
TOKEN_FILE=os.path.join(ROOT,"config","compute_token")
OUT=os.path.join(ROOT,"outputs","compute")
HOST,PORT="127.0.0.1",int(os.environ.get("AI_STUDIO_COMPUTE_PORT","17808")); MAX_BODY=1_048_576
ALLOWED_HOSTS={"127.0.0.1:%d"%PORT,"localhost:%d"%PORT,"[::1]:%d"%PORT}
ALLOWED_ORIGINS={"http://127.0.0.1:%d"%PORT,"http://localhost:%d"%PORT}
ALLOWED={"resource_discovery","model_inventory","inference","evaluation","dataset","analysis","image","speech","audio","training"}
def now(): return datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")
def token():
 v=os.environ.get("AI_STUDIO_COMPUTE_TOKEN")
 if v: return v.strip()
 try:
  mode=os.stat(TOKEN_FILE).st_mode & 0o777
  if mode & 0o077: return None
  with open(TOKEN_FILE,"r",encoding="utf-8") as f: return f.read().strip()
 except Exception: return None
def token_owner():
 try:
  raw=os.environ.get("AI_STUDIO_COMPUTE_TOKEN")
  if not raw:
   with open(TOKEN_FILE,encoding="utf-8") as f: raw=f.read()
  return hashlib.sha256(raw.strip().encode()).hexdigest()[:12]
 except Exception: return "unknown"
def caller(h):
 return token_owner()
class _ClosingConnection(sqlite3.Connection):
 def __exit__(self,et,ev,tb):
  try: return super().__exit__(et,ev,tb)
  finally:
   try: self.close()
   except Exception: pass
def db():
 c=sqlite3.connect(DB,timeout=15,factory=_ClosingConnection); c.row_factory=sqlite3.Row; c.execute("PRAGMA busy_timeout=15000"); return c
def _detect_local_node():
 import platform, subprocess
 arch = platform.machine() or "arm64"
 cpus = os.cpu_count()
 chip = "Apple Silicon"
 ram_mb = None
 try:
  r = subprocess.run(["sysctl", "-n", "machdep.cpu.brand_string"], capture_output=True, text=True, timeout=2)
  if r.returncode == 0 and r.stdout.strip(): chip = r.stdout.strip()
 except Exception: pass
 try:
  r = subprocess.run(["sysctl", "-n", "hw.memsize"], capture_output=True, text=True, timeout=2)
  if r.returncode == 0 and r.stdout.strip().isdigit(): ram_mb = int(int(r.stdout.strip()) / (1024 * 1024))
 except Exception: pass
 return {"id":"local-mac-node","provider_id":"local-mac","display_name":f"{chip} local node","execution_environment":"macos","os":f"macOS {platform.mac_ver()[0] or ''}".strip(),"cpu_arch":arch,"cpu_count":cpus,"system_ram_mb":ram_mb,"gpu_vendor":"Apple" if arch=="arm64" else None,"gpu_name":chip,"vram_mb":int(ram_mb*0.75) if ram_mb else None,"persistent_storage":ROOT,"allowed_capabilities":["chat","image","speech","music","rag","codegen","dataset","evaluation","resource_discovery"],"status":"available","verification":"verified","quota_source":"local","session_id":None,"last_heartbeat":None}
def ensure_token():
 if os.environ.get("AI_STUDIO_COMPUTE_TOKEN"): return
 if os.path.exists(TOKEN_FILE) and os.path.getsize(TOKEN_FILE) > 0: return
 os.makedirs(os.path.dirname(TOKEN_FILE), exist_ok=True)
 fd = os.open(TOKEN_FILE, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
 with os.fdopen(fd, "w", encoding="utf-8") as f:
  f.write(secrets.token_urlsafe(32) + "\n")
 try: os.chmod(TOKEN_FILE, 0o600)
 except Exception: pass
def ensure_default_providers():
 if os.path.exists(PROVIDERS): return
 os.makedirs(os.path.dirname(PROVIDERS), exist_ok=True)
 host_scheme = "https" + ":" + "//"
 seed = {
  "schema_version": 1,
  "providers": [
   {"id":"local-mac","kind":"local","display_name":"This Mac","execution_environment":"macos","connection_method":"local","credential_ref":None,"status":"available","verification":"verified","notes":"Existing AI Studio local runtime and scheduler."},
   {"id":"modelscope-hosted","kind":"hosted_api","display_name":"ModelScope Hosted Inference","execution_environment":"linux","connection_method":"https","base_url":f"{host_scheme}api-inference.modelscope.ai/v1","credential_ref":"env:MODELSCOPE_API_TOKEN","status":"unverified","verification":"not_connected","notes":"Hosted API models are not owned GPU nodes. Private data requires explicit approval."},
   {"id":"modelscope-gpu-notebook","kind":"notebook","display_name":"ModelScope GPU Notebook","execution_environment":"linux","connection_method":"manual_job_package","credential_ref":None,"status":"unverified","verification":"not_connected","notes":"Owner starts the instance. No public tunnel is created."},
   {"id":"modelscope-cpu-notebook","kind":"notebook","display_name":"ModelScope CPU Notebook","execution_environment":"linux","connection_method":"manual_job_package","credential_ref":None,"status":"unverified","verification":"not_connected","notes":"CPU research and dataset preparation."},
   {"id":"generic-ssh","kind":"ssh","display_name":"Authorized SSH Linux","execution_environment":"linux","connection_method":"ssh","credential_ref":None,"status":"unverified","verification":"not_connected","notes":"Requires owner-provided host and authorized key. Does not open SSH automatically."},
   {"id":"generic-openai","kind":"hosted_api","display_name":"OpenAI-compatible Endpoint","execution_environment":"linux","connection_method":"https","base_url":None,"credential_ref":"env:AI_STUDIO_REMOTE_TOKEN","status":"unverified","verification":"not_connected","notes":"Base URL is configured per node. HTTPS and public hosts only."},
  ],
  "nodes": [
   _detect_local_node(),
   {"id":"modelscope-hosted-node","provider_id":"modelscope-hosted","display_name":"ModelScope hosted endpoint (not connected)","execution_environment":"linux","os":None,"cpu_arch":None,"cpu_count":None,"system_ram_mb":None,"gpu_vendor":None,"gpu_name":None,"vram_mb":None,"persistent_storage":None,"allowed_capabilities":["chat","evaluation","analysis"],"status":"unverified","verification":"not_connected","quota_source":"provider","session_id":None,"last_heartbeat":None},
   {"id":"modelscope-gpu-placeholder","provider_id":"modelscope-gpu-notebook","display_name":"GPU notebook (not connected)","execution_environment":"linux","os":None,"cpu_arch":None,"cpu_count":None,"system_ram_mb":None,"gpu_vendor":None,"gpu_name":None,"vram_mb":None,"persistent_storage":"/mnt/workspace","allowed_capabilities":["chat","evaluation","training","image"],"status":"unverified","verification":"not_connected","quota_source":"provider","session_id":None,"last_heartbeat":None},
   {"id":"modelscope-cpu-placeholder","provider_id":"modelscope-cpu-notebook","display_name":"CPU notebook (not connected)","execution_environment":"linux","os":None,"cpu_arch":None,"cpu_count":None,"system_ram_mb":None,"gpu_vendor":None,"gpu_name":None,"vram_mb":None,"persistent_storage":"/mnt/workspace","allowed_capabilities":["dataset","evaluation","analysis"],"status":"unverified","verification":"not_connected","quota_source":"provider","session_id":None,"last_heartbeat":None},
  ],
 }
 with open(PROVIDERS, "w", encoding="utf-8") as f:
  json.dump(seed, f, indent=2)
def init_db():
 os.makedirs(os.path.dirname(DB),exist_ok=True); os.makedirs(OUT+"/artifacts",exist_ok=True); c=db()
 ensure_token()
 ensure_default_providers()
 c.executescript("CREATE TABLE IF NOT EXISTS compute_jobs(id TEXT PRIMARY KEY,created_at TEXT,updated_at TEXT,provider_id TEXT,node_id TEXT,capability TEXT,state TEXT,payload TEXT,result TEXT,error TEXT,owner TEXT,privacy TEXT,execution_policy TEXT,reservation_id TEXT); CREATE TABLE IF NOT EXISTS compute_reservations(id TEXT PRIMARY KEY,node_id TEXT,job_id TEXT,state TEXT,acquired_at TEXT,expires_at TEXT); CREATE TABLE IF NOT EXISTS compute_quota(provider_id TEXT PRIMARY KEY,gpu_hours_total REAL,gpu_hours_used REAL,source TEXT,updated_at TEXT); CREATE TABLE IF NOT EXISTS compute_usage(id TEXT PRIMARY KEY,job_id TEXT,provider_id TEXT,node_id TEXT,capability TEXT,model TEXT,client TEXT,state TEXT,started_at TEXT,ended_at TEXT); CREATE TABLE IF NOT EXISTS compute_providers_custom(record TEXT PRIMARY KEY); CREATE TABLE IF NOT EXISTS compute_nodes_custom(record TEXT PRIMARY KEY); CREATE TABLE IF NOT EXISTS compute_nodes_registered(node_id TEXT PRIMARY KEY, record TEXT);")
 try: c.execute("ALTER TABLE compute_jobs ADD COLUMN trust TEXT")
 except Exception: pass
 try: c.execute("ALTER TABLE compute_jobs ADD COLUMN idempotency_key TEXT")
 except Exception: pass
 c.execute("UPDATE compute_reservations SET state='expired' WHERE state='active' AND expires_at < ?", (now(),))
 c.execute("UPDATE compute_jobs SET state='INTERRUPTED',updated_at=? WHERE state='QUEUED' AND reservation_id IN (SELECT id FROM compute_reservations WHERE state='expired')", (now(),))
 c.execute("INSERT OR IGNORE INTO compute_quota(provider_id,gpu_hours_total,gpu_hours_used,source,updated_at) VALUES(?,?,?,?,?)",("modelscope-gpu-notebook",36.0,0.0,"hardcoded-default-unverified",now())); c.commit(); c.close()
def reg():
 try:
  with open(PROVIDERS,"r",encoding="utf-8") as f: data=json.load(f)
 except Exception: data={"providers":[],"nodes":[]}
 try:
  c=db()
  prov={p.get("id"):p for p in data.setdefault("providers",[]) if p.get("id")}
  for (raw,) in c.execute("SELECT record FROM compute_providers_custom"):
   p=json.loads(raw); prov[p.get("id")]=p
  nodes={n.get("id"):n for n in data.setdefault("nodes",[]) if n.get("id")}
  for (raw,) in c.execute("SELECT record FROM compute_nodes_custom"):
   n=json.loads(raw); nodes[n.get("id")]=n
  for (_,raw) in c.execute("SELECT node_id,record FROM compute_nodes_registered"):
   n=json.loads(raw); nodes[n.get("id")]=n
  c.close()
  data["providers"]=list(prov.values()); data["nodes"]=list(nodes.values())
 except Exception: pass
 return data
def provider(pid): return next((p for p in reg().get("providers",[]) if p.get("id")==pid),None)
def node(nid): return next((n for n in reg().get("nodes",[]) if n.get("id")==nid),None)
def public_url(value):
 try:
  u=urllib.parse.urlparse(value)
  if u.scheme!="https" or not u.hostname: return False
  h=u.hostname.lower()
  if h=="localhost" or h.endswith(".localhost"): return False
  infos=socket.getaddrinfo(h,443,type=socket.SOCK_STREAM)
  if not infos: return False
  for info in infos:
   ip=ipaddress.ip_address(info[4][0])
   if ip.is_private or ip.is_loopback or ip.is_link_local or ip.is_reserved or ip.is_multicast: return False
  return True
 except Exception: return False
class NoRedirect(urllib.request.HTTPRedirectHandler):
 def redirect_request(self, req, fp, code, msg, headers, newurl): return None
def secret(p):
 ref=(p or {}).get("credential_ref") or ""
 if ref.startswith("env:"): return os.environ.get(ref[4:],"").strip() or None
 return None
def local_typed_result(cap,payload):
 if cap=="resource_discovery":
  return {"ok":True,"os":sys.platform,"python":sys.version.split()[0],"cpu_count":os.cpu_count()}
 if cap=="dataset":
  text=str(payload.get("text") or ""); op=str(payload.get("operation") or "wordcount")
  if op=="upper": result=text.upper()
  elif op=="reverse": result=text[::-1]
  else: result=len(text.split())
  return {"ok":True,"operation":op,"result":result}
 if cap=="evaluation":
  expected=payload.get("expected"); actual=payload.get("actual")
  return {"ok":actual==expected,"expected":expected,"actual":actual}
 return {"ok":False,"error":"unsupported local capability"}
class H(http.server.BaseHTTPRequestHandler):
 server_version="AIStudioCompute/1.3"; protocol_version="HTTP/1.1"
 def send_json(self,code,obj):
  b=json.dumps(obj).encode(); self.send_response(code); self.send_header("Content-Type","application/json"); self.send_header("Content-Length",str(len(b))); self.end_headers(); self.wfile.write(b)
 def log_message(self,*a): pass
 def auth(self):
  e=token()
  if not e: self.send_json(503,{"ok":False,"error":"compute token not configured"}); return False
  g=self.headers.get("Authorization","")
  if not g.startswith("Bearer ") or not secrets.compare_digest(g[7:].strip(),e): self.send_json(401,{"ok":False,"error":"unauthorized"}); return False
  return True
 def body(self):
  try: n=int(self.headers.get("Content-Length") or 0)
  except Exception: return None
  if n<=0 or n>MAX_BODY: return None
  try: return json.loads(self.rfile.read(n))
  except Exception: return None
 def host_ok(self):
  return (self.headers.get("Host") or "").strip().lower() in ALLOWED_HOSTS
 def origin_ok(self):
  origin=self.headers.get("Origin")
  return (not origin) or origin.strip().lower() in ALLOWED_ORIGINS
 def do_GET(self):
  if not self.host_ok(): return self.send_json(421,{"ok":False,"error":"unexpected Host header"})
  p0=urllib.parse.urlparse(self.path).path
  if p0=="/healthz": return self.send_json(200,{"ok":True,"service":"compute"})
  if not self.auth(): return
  p=p0
  if p=="/api/compute/providers": return self.send_json(200,{"ok":True,"providers":reg().get("providers",[])})
  if p=="/api/compute/nodes": return self.send_json(200,{"ok":True,"nodes":reg().get("nodes",[])})
  if p=="/api/compute/models":
   try:
    with open(INVENTORY,"r",encoding="utf-8") as f: inv=json.load(f)
   except Exception: inv={"schema_version":"ai-studio.remote-model-inventory/1","nodes":[]}
   return self.send_json(200,{"ok":True,"inventory":inv})
  if p=="/api/compute/jobs":
   owner=caller(self); c=db(); rows=[dict(r) for r in c.execute("SELECT * FROM compute_jobs WHERE owner=? ORDER BY created_at DESC LIMIT 100",(owner,))]; c.close(); return self.send_json(200,{"ok":True,"jobs":rows})
  if p=="/api/compute/quota":
   c=db(); rows=[dict(r) for r in c.execute("SELECT * FROM compute_quota ORDER BY provider_id")]; c.close(); return self.send_json(200,{"ok":True,"quota":rows})
  if p=="/api/compute/usage":
   c=db(); rows=[dict(r) for r in c.execute("SELECT * FROM compute_usage ORDER BY started_at DESC LIMIT 200")]; c.close(); return self.send_json(200,{"ok":True,"usage":rows})
  if p.startswith("/api/compute/jobs/") and p.endswith("/package"):
   jid=p.split("/")[4]; owner=caller(self); c=db(); r=c.execute("SELECT * FROM compute_jobs WHERE id=? AND owner=?",(jid,owner)).fetchone(); c.close()
   if not r: return self.send_json(404,{"ok":False,"error":"job not found"})
   pkg={"job_id":jid,"provider_id":r["provider_id"],"node_id":r["node_id"],"capability":r["capability"],"payload":json.loads(r["payload"] or "{}")}
   return self.send_json(200,{"ok":True,"package":pkg})
  if p.startswith("/api/compute/jobs/"):
   jid=p.split("/")[4]; owner=caller(self); c=db(); r=c.execute("SELECT * FROM compute_jobs WHERE id=? AND owner=?",(jid,owner)).fetchone(); c.close()
   if not r: return self.send_json(404,{"ok":False,"error":"job not found"})
   return self.send_json(200,{"ok":True,"job":dict(r)})
  return self.send_json(404,{"ok":False,"error":"not found"})
 def do_POST(self):
  if not self.host_ok(): return self.send_json(421,{"ok":False,"error":"unexpected Host header"})
  if not self.origin_ok(): return self.send_json(403,{"ok":False,"error":"cross-origin rejected"})
  if not self.auth(): return
  p=urllib.parse.urlparse(self.path).path; d=self.body()
  if d is None: return self.send_json(400,{"ok":False,"error":"bad json"})
  if p=="/api/compute/providers/test": return self.test_provider(d)
  if p=="/api/compute/jobs": return self.submit(d)
  if p=="/api/compute/dry-run": return self.dry_run(d)
  if p=="/api/compute/nodes/register": return self.register_node(d)
  if p=="/api/compute/providers": return self.add_provider(d)
  if p.startswith("/api/compute/jobs/") and p.endswith("/cancel"): return self.cancel(p.split("/")[4])
  if p.startswith("/api/compute/jobs/") and p.endswith("/result"): return self.result(p.split("/")[4],d)
  if p=="/api/compute/quota": return self.quota(d)
  return self.send_json(404,{"ok":False,"error":"not found"})
 def dry_run(self,d):
  payload=d.get("payload") or {}; facts=d.get("facts") or {}
  if not isinstance(payload,dict): return self.send_json(400,{"ok":False,"error":"payload must be object"})
  if not isinstance(facts,dict): return self.send_json(400,{"ok":False,"error":"facts must be object"})
  return self.send_json(200,{"ok":True,"decision":sched.decide(payload,facts)})
 def register_node(self,d):
  pid=str(d.get("provider_id") or "").strip(); nid=str(d.get("node_id") or "").strip()
  if not provider(pid): return self.send_json(400,{"ok":False,"error":"unknown provider"})
  if not re.match(r"^[a-z][a-z0-9._-]{1,60}$",nid): return self.send_json(400,{"ok":False,"error":"invalid node id"})
  name=str(d.get("display_name") or "").strip()
  if not name or len(name)>80: return self.send_json(400,{"ok":False,"error":"display name required"})
  caps=[c for c in (d.get("allowed_capabilities") or []) if c in ALLOWED]
  node={"id":nid,"provider_id":pid,"display_name":name,"execution_environment":"linux","os":d.get("os"),"cpu_arch":d.get("cpu_arch"),"cpu_count":d.get("cpu_count"),"system_ram_mb":d.get("system_ram_mb"),"gpu_vendor":d.get("gpu_vendor"),"gpu_name":d.get("gpu_name"),"vram_mb":d.get("vram_mb"),"persistent_storage":d.get("persistent_storage"),"allowed_capabilities":caps,"status":"available","verification":"owner_imported","quota_source":"manual","session_id":d.get("session_id"),"instance_id":d.get("instance_id"),"worker_version":d.get("worker_version"),"protocol_version":d.get("protocol_version"),"last_heartbeat":d.get("measured_at") or now()}
  c=db(); c.execute("INSERT OR REPLACE INTO compute_nodes_registered(node_id,record) VALUES(?,?)",(nid,json.dumps(node))); c.commit(); c.close()
  return self.send_json(200,{"ok":True,"node":node})
 def add_provider(self,d):
  pid=str(d.get("id") or "").strip(); name=str(d.get("display_name") or "").strip()
  kind=str(d.get("kind") or "").strip()
  if not re.match(r"^[a-z][a-z0-9._-]{1,40}$",pid): return self.send_json(400,{"ok":False,"error":"invalid provider id"})
  if not name or len(name)>80: return self.send_json(400,{"ok":False,"error":"display name required"})
  if kind not in {"notebook","ssh","hosted_api","private_worker","manual"}: return self.send_json(400,{"ok":False,"error":"unsupported provider kind"})
  r=reg()
  if any(p.get("id")==pid for p in r.get("providers",[])): return self.send_json(409,{"ok":False,"error":"provider already exists"})
  base=str(d.get("base_url") or "").strip() or None
  if base and not public_url(base): return self.send_json(400,{"ok":False,"error":"base URL must be public HTTPS"})
  ref=str(d.get("credential_ref") or "").strip() or None
  if ref and not ref.startswith("env:"): return self.send_json(400,{"ok":False,"error":"credential_ref must be env:NAME"})
  if ref:
   host=urllib.parse.urlparse(base or "").hostname or ""
   if ref!="env:MODELSCOPE_API_TOKEN" or host.lower()!="api-inference.modelscope.ai":
    return self.send_json(400,{"ok":False,"error":"credential reference is bound to an approved provider host"})
  caps=[c for c in (d.get("allowed_capabilities") or []) if c in ALLOWED]
  provider={"id":pid,"kind":kind,"display_name":name,"execution_environment":"linux","connection_method":kind,"base_url":base,"credential_ref":ref,"status":"unverified","verification":"not_connected","notes":"Owner-added via Add Provider wizard."}
  node={"id":pid+"-node","provider_id":pid,"display_name":name+" node","execution_environment":"linux","os":None,"cpu_arch":None,"cpu_count":None,"system_ram_mb":None,"gpu_vendor":None,"gpu_name":None,"vram_mb":None,"persistent_storage":None,"allowed_capabilities":caps,"status":"unverified","verification":"not_connected","quota_source":"manual","session_id":None,"last_heartbeat":None}
  c=db(); c.execute("INSERT INTO compute_providers_custom(record) VALUES(?)",(json.dumps(provider),)); c.execute("INSERT INTO compute_nodes_custom(record) VALUES(?)",(json.dumps(node),)); c.commit(); c.close()
  return self.send_json(201,{"ok":True,"provider":provider,"node":node})
 def test_provider(self,d):
  pid=str(d.get("provider_id") or ""); p=provider(pid)
  if not p: return self.send_json(404,{"ok":False,"error":"provider not found"})
  if p.get("kind")=="local": return self.send_json(200,{"ok":True,"provider":pid,"status":"available"})
  base=p.get("base_url")
  if not base or not public_url(base): return self.send_json(400,{"ok":False,"error":"provider base URL is not a public HTTPS endpoint"})
  s=secret(p)
  if not s: return self.send_json(401,{"ok":False,"error":"provider credential not configured"})
  if p.get("credential_ref")=="env:MODELSCOPE_API_TOKEN":
   host=urllib.parse.urlparse(base).hostname or ""
   if host.lower()!="api-inference.modelscope.ai": return self.send_json(400,{"ok":False,"error":"ModelScope credential is bound to its official host"})
  if p.get("credential_ref") and p.get("credential_ref")!="env:MODELSCOPE_API_TOKEN":
   return self.send_json(400,{"ok":False,"error":"generic credential refs are not enabled for remote tests"})
  req=urllib.request.Request(base.rstrip("/")+"/models",headers={"Authorization":"Bearer "+s})
  opener=urllib.request.build_opener(NoRedirect)
  try:
   with opener.open(req,timeout=15) as r:
    r.read(4096)
    if not public_url(r.geturl()): return self.send_json(200,{"ok":False,"provider":pid,"error":"redirect rejected"})
   return self.send_json(200,{"ok":True,"provider":pid,"status":"connected","http":200})
  except urllib.error.HTTPError as e: return self.send_json(200,{"ok":False,"provider":pid,"http":e.code})
  except Exception: return self.send_json(200,{"ok":False,"provider":pid,"error":"connection failed"})
 def submit(self,d):
  pid=str(d.get("provider_id") or ""); nid=str(d.get("node_id") or ""); cap=str(d.get("capability") or "")
  p=provider(pid); n=node(nid)
  if not p or not n or n.get("provider_id")!=pid: return self.send_json(400,{"ok":False,"error":"unknown provider/node"})
  if cap not in ALLOWED: return self.send_json(400,{"ok":False,"error":"unsupported capability"})
  target=str(d.get("target") or "")
  if target and target not in sched.TARGETS: return self.send_json(400,{"ok":False,"error":"unsupported execution target"})
  idem=str(d.get("idempotency_key") or "")
  owner=caller(self); c=db()
  if idem:
   r=c.execute("SELECT id,state FROM compute_jobs WHERE idempotency_key=? AND owner=?",(idem,owner)).fetchone()
   if r: c.close(); return self.send_json(200,{"ok":True,"id":r["id"],"state":r["state"],"deduplicated":True})
  c.execute("UPDATE compute_reservations SET state='expired' WHERE state='active' AND expires_at < ?", (now(),))
  payload=d.get("payload") or {}
  if not isinstance(payload,dict): c.close(); return self.send_json(400,{"ok":False,"error":"payload must be object"})
  facts=d.get("facts") or {}
  if target and isinstance(facts,dict) and facts:
   decision=sched.decide(dict(payload,target=target),facts)
   if decision.get("state")!="READY": c.close(); return self.send_json(409,{"ok":False,"error":"scheduler blocked","decision":decision})
   target=decision["target"]
  policy=str(d.get("execution_policy") or "local_only"); privacy="external-approved" if p.get("kind")=="hosted_api" and d.get("privacy")=="external-approved" else "local"
  if policy not in {"local_only","prefer_local","remote_gpu","remote_cpu","hosted_api","auto"}: c.close(); return self.send_json(400,{"ok":False,"error":"bad policy"})
  if p.get("kind")=="hosted_api" and privacy!="external-approved": c.close(); return self.send_json(202,{"ok":True,"state":"WAITING_FOR_EXTERNAL_APPROVAL"})
  jid="cf"+secrets.token_hex(6); rid="cr"+secrets.token_hex(6); t=now()
  c.execute("INSERT INTO compute_jobs(id,created_at,updated_at,provider_id,node_id,capability,state,payload,owner,privacy,execution_policy,reservation_id,idempotency_key) VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?)",(jid,t,t,pid,nid,cap,"QUEUED",json.dumps(dict(payload,target=target) if target else payload),owner,privacy,policy,rid,idem or None))
  c.execute("UPDATE compute_jobs SET trust=? WHERE id=?",("service" if p.get("kind")=="local" else "unverified",jid))
  c.execute("INSERT INTO compute_reservations(id,node_id,job_id,state,acquired_at,expires_at) VALUES(?,?,?,?,?,?)",(rid,nid,jid,"active",t,datetime.fromtimestamp(time.time()+900,timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")))
  if p.get("kind")=="local":
   result=local_typed_result(cap,payload); state="COMPLETED" if result.get("ok") else "FAILED"
   c.execute("UPDATE compute_jobs SET state=?,result=?,updated_at=? WHERE id=?",(state,json.dumps(result),now(),jid))
   c.execute("UPDATE compute_reservations SET state=? WHERE job_id=?",("released",jid))
   c.execute("INSERT INTO compute_usage(id,job_id,provider_id,node_id,capability,model,client,state,started_at,ended_at) VALUES(?,?,?,?,?,?,?,?,?,?)",("cu"+secrets.token_hex(6),jid,pid,nid,cap,"local-typed-worker","local",state,t,now()))
  c.commit(); c.close()
  state="QUEUED" if p.get("kind")!="local" else state
  return self.send_json(202,{"ok":True,"id":jid,"state":state,"reservation_id":rid})
 def cancel(self,jid):
  owner=caller(self); c=db(); c.execute("BEGIN IMMEDIATE")
  r=c.execute("SELECT state,owner FROM compute_jobs WHERE id=?",(jid,)).fetchone()
  if not r or r["owner"]!=owner: c.rollback(); c.close(); return self.send_json(404,{"ok":False,"error":"job not found"})
  if r["state"] in {"COMPLETED","FAILED","CANCELLED","INTERRUPTED"}:
   state=r["state"]; c.rollback(); c.close(); return self.send_json(200,{"ok":True,"state":state})
  cur=c.execute("UPDATE compute_jobs SET state=?,updated_at=? WHERE id=? AND state NOT IN ('COMPLETED','FAILED','CANCELLED','INTERRUPTED')",("CANCELLED",now(),jid))
  if cur.rowcount==0: c.rollback(); c.close(); return self.send_json(409,{"ok":False,"error":"job changed concurrently"})
  c.execute("UPDATE compute_reservations SET state=? WHERE job_id=?",("released",jid)); c.commit(); c.close(); return self.send_json(200,{"ok":True,"state":"CANCELLED"})
 def result(self,jid,d):
  st=str(d.get("state") or "COMPLETED")
  if st not in {"COMPLETED","FAILED","INCOMPLETE","INTERRUPTED"}: return self.send_json(400,{"ok":False,"error":"bad state"})
  owner=caller(self); c=db(); c.execute("BEGIN IMMEDIATE")
  r=c.execute("SELECT * FROM compute_jobs WHERE id=?",(jid,)).fetchone()
  if not r or r["owner"]!=owner: c.rollback(); c.close(); return self.send_json(404,{"ok":False,"error":"job not found"})
  if r["state"] in {"COMPLETED","FAILED","CANCELLED","INTERRUPTED"}:
   state=r["state"]; c.rollback(); c.close(); return self.send_json(409,{"ok":False,"error":"job already terminal","state":state})
  cur=c.execute("UPDATE compute_jobs SET state=?,result=?,trust=?,updated_at=? WHERE id=? AND state NOT IN ('COMPLETED','FAILED','CANCELLED','INTERRUPTED')",(st,json.dumps(d.get("result")),"owner-imported",now(),jid))
  if cur.rowcount==0: c.rollback(); c.close(); return self.send_json(409,{"ok":False,"error":"job changed concurrently"})
  c.execute("UPDATE compute_reservations SET state=? WHERE job_id=?",("released",jid))
  c.execute("INSERT INTO compute_usage(id,job_id,provider_id,node_id,capability,model,client,state,started_at,ended_at) VALUES(?,?,?,?,?,?,?,?,?,?)",("cu"+secrets.token_hex(6),jid,r["provider_id"],r["node_id"],r["capability"],"remote-worker","owner-imported",st,r["created_at"],now()))
  c.commit(); c.close(); return self.send_json(200,{"ok":True,"state":st})
 def quota(self,d):
  try: pid=str(d.get("provider_id") or ""); total=float(d.get("gpu_hours_total") or 0); used=float(d.get("gpu_hours_used") or 0)
  except Exception: return self.send_json(400,{"ok":False,"error":"bad quota"})
  if total<0 or used<0 or used>total: return self.send_json(400,{"ok":False,"error":"bad quota"})
  c=db(); c.execute("INSERT INTO compute_quota(provider_id,gpu_hours_total,gpu_hours_used,source,updated_at) VALUES(?,?,?,?,?) ON CONFLICT(provider_id) DO UPDATE SET gpu_hours_total=excluded.gpu_hours_total,gpu_hours_used=excluded.gpu_hours_used,source=excluded.source,updated_at=excluded.updated_at",(pid,total,used,"manual-unverified",now())); c.commit(); c.close(); return self.send_json(200,{"ok":True})
def main():
 init_db()
 if not token(): print("compute token not configured",file=sys.stderr); return 1
 s=http.server.ThreadingHTTPServer((HOST,PORT),H); print("compute fabric %s:%s"%(HOST,PORT),file=sys.stderr); s.serve_forever(); return 0
if __name__=="__main__": sys.exit(main())