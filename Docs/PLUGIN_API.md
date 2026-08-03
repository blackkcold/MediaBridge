# MediaBridge plugin API 1.x

Plugins are JSON-lines subprocesses. A `plugin.json` declares identity, host API, capabilities, formats and permissions. The host sends one `PluginRequest` on stdin and expects one `PluginResponse` on stdout.

```json
{
  "plugin_id": "com.vendor.raw",
  "name": "Vendor RAW Adapter",
  "plugin_version": "1.0.0",
  "host_api": "1.0",
  "process_model": "isolated",
  "executable": "/absolute/path/to/worker",
  "capabilities": ["probe", "thumbnail", "decode_frame"],
  "formats": ["r3d"],
  "filesystem_permission": "read-granted",
  "network_allowed": false,
  "gpu_allowed": true
}
```

Requests contain `id`, `method`, and string parameters. Responses echo `id` and contain either `result` or `error`. Plugins must never write to a source-card path. SDK redistribution, runtime libraries, signatures and license notices remain the plugin vendor's responsibility.
