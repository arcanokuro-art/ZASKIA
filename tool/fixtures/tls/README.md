# Local TLS rejection fixture

This self-signed certificate and intentionally public test key are used only by
the loopback HTTP server in test_download_transport.py. The application must
reject it. They are never installed as trusted roots or included in app bundles.
