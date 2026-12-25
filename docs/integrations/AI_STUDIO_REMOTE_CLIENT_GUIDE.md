# AI Studio Remote Client Guide (Second Laptop / Tailscale / LAN)

## 1. Opt-In Remote Exposure (Loopback-Only by Default)
AI Studio binds strictly to `127.0.0.1` by default. To accept connections from a trusted second laptop over Tailscale or LAN (ideally behind TLS reverse proxy such as Tailscale Serve or Caddy):

```bash
export AI_STUDIO_REMOTE_ENABLED=1
export AI_STUDIO_BIND_HOST="100.x.y.z"          # Tailscale interface IP (recommended over 0.0.0.0)
export AI_STUDIO_ALLOWED_HOSTS="100.x.y.z:17802,studio.tailnet.ts.net"
export AI_STUDIO_ALLOWED_ORIGINS="https://studio.tailnet.ts.net"
```

## 2. Python Remote Client Example
```python
from integrations.vantage.vantage_adapter import StudioClient

client = StudioClient(base_url="https://studio.tailnet.ts.net", token=os.environ["AI_STUDIO_TOKEN"])
models = client.models(modality="text")
decision = client.route("text_generation")
```

## 3. TypeScript / Node Remote Client Example
```ts
const base = process.env.AI_STUDIO_BASE_URL!;
const token = process.env.AI_STUDIO_TOKEN!;

const routeRes = await fetch(`${base}/api/v1/models/route`, {
  method: "POST",
  headers: {
    "Authorization": `Bearer ${token}`,
    "X-Studio-Request": "1",
    "Content-Type": "application/json",
  },
  body: JSON.stringify({ task_type: "text_generation" }),
});
console.log(await routeRes.json(), routeRes.headers.get("x-request-id"));
```
