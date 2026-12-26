# AI Studio Request Intelligence & Attribution

**Storage**: `request_logs` table (Schema v16, indexed on `started_at`, `client_id`, `device_id`, `status_code`)  
**Endpoints**: `GET /api/v1/requests`, `GET /api/v1/activity/stream` (SSE)

## 1. Attribution Guarantee
Every authenticated request through `StudioAPI/3` receives a unique `X-Request-Id: req_<16-hex>` header and writes a metadata-only audit record:
- `client_id`, `client_name`, `device_id`, `app_name`, `platform`, `credential_id`, `source_ip`
- `method`, `endpoint`, `requested_model`, `selected_model`, `provider`, `task_type`, `job_id`, `asset_ids`
- `status_code`, `status` (`completed`/`denied`/`failed`), `exec_ms`, `started_at`, `finished_at`

## 2. Privacy & Visibility
- **Zero secret/prompt capture**: Request bodies, prompts, and Bearer tokens are never written to `request_logs`.
- **Owner vs. Client View**: Master tokens see all devices and apps (`GET /api/v1/requests?client_id=&device_id=&app_name=&request_id=`); scoped clients see strictly their own `client_id`.
- **Live Streaming**: `GET /api/v1/activity/stream` emits real-time Server-Sent Events (`connected`, `request`, `device_paired`, `device_rotated`) via the thread-safe `ActivityEventBus`.
