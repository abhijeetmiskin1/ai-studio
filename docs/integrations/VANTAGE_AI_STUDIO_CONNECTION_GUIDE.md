# Vantage <-> AI Studio Connection Guide

**Adapter**: `integrations/vantage/vantage_adapter.py` (`StudioClient`)  
**Default Endpoint**: `http://127.0.0.1:17802` (configurable via `AI_STUDIO_BASE_URL` and `AI_STUDIO_TOKEN`)

## 1. Pairing Vantage with AI Studio
1. Open AI Studio -> **API Server** -> **Device pairing**.
2. Enter Device Name `Vantage Desktop`, App `Vantage`, Platform `macOS`, and scopes `status:read,models:read,chat:execute,jobs:read,artifacts:read,assets:upload`.
3. Click **Generate code** and exchange it once from Vantage:

```python
from integrations.vantage.vantage_adapter import StudioClient

paired = StudioClient.claim_pairing(
    base_url="http://127.0.0.1:17802",
    pairing_code="ais_pair_...",
    token_ttl_days=90,
)
# Persist paired["token"] securely in macOS Keychain
client = StudioClient(base_url="http://127.0.0.1:17802", token=paired["token"])
print(client.health())
print(client.route("text_generation"))
```

## 2. Uploading & Streaming Media from Vantage
```python
with open("frame.png", "rb") as f:
    res = client.upload_asset("frame.png", f.read(), mime_type="image/png", collection="vantage")
asset_id = res["asset"]["asset_id"]
first_chunk = client.download_asset(asset_id, byte_range=(0, 4095))
```

## 3. Attribution Guarantee
All Vantage calls are recorded in `request_logs` under Vantage's verified `client_id`, `device_id`, and `app_name="Vantage"` (forged `X-Studio-Client` headers are ignored).
