{{flutter_js}}
{{flutter_build_config}}

// No service worker: Cloudflare serves every file with `no-cache` + ETag, so
// browsers revalidate cheaply and always run the deployed build. Updates are
// handled by lib/services/app_update (see web/index.html → zendaUpdate).
_flutter.loader.load();
