# -*- coding: utf-8 -*-
"""
embed_server.py - 查询向量常驻服务（HTTP）
将 BGE-M3 模型常驻内存，避免每次查询重新加载模型（约 5-10s → 秒回）。

运行方式:
    D:\\env\\anaconda3\\python.exe scripts\\embed_server.py [--port 8788]

API:
    POST /embed   {"text": "查询文本"}  ->  {"vector": [0.1, ...], "dim": 1024}
    GET  /health                        ->  {"ok": true, "model": "BGE-M3"}

与 retriever.lua 集成:
    retriever.init({
        embed_server = "http://127.0.0.1:8788",   -- 常驻服务地址（可选）
        python_path = "...", embed_script = "...", -- 无服务时回退子进程
    })
"""

import os
os.environ["KMP_DUPLICATE_LIB_OK"] = "TRUE"

import argparse
import json
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

MODEL_PATH = os.path.join(
    os.path.expanduser("~"), ".cache", "modelscope", "models", "BAAI--bge-m3", "snapshots", "master"
)

_model = None
_model_name = "BGE-M3"


def load_model():
    global _model
    if _model is not None:
        return _model
    from sentence_transformers import SentenceTransformer
    print("[embed_server] loading model ...", flush=True)
    _model = SentenceTransformer(MODEL_PATH)
    print("[embed_server] model ready", flush=True)
    return _model


class Handler(BaseHTTPRequestHandler):
    server_version = "embed_server/1.0"

    def log_message(self, fmt, *args):
        pass  # 静默访问日志

    def _send_json(self, obj, status=200):
        body = json.dumps(obj, ensure_ascii=False).encode("utf-8")
        self.send_response(status)
        self.send_header("Content-Type", "application/json; charset=utf-8")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def do_GET(self):
        if self.path == "/health" or self.path.startswith("/health"):
            self._send_json({"ok": True, "model": "BGE-M3", "dim": 1024})
        else:
            self._send_json({"error": "not found"}, 404)

    def do_POST(self):
        try:
            length = int(self.headers.get("Content-Length", 0))
            raw = self.rfile.read(length)
            data = json.loads(raw.decode("utf-8"))
            text = (data.get("text") or "").strip()
            if not text:
                self._send_json({"error": "empty text"}, 400)
                return
            model = load_model()
            vec = model.encode([text], normalize_embeddings=True, batch_size=1,
                               show_progress_bar=False)[0].tolist()
            self._send_json({"vector": vec, "dim": len(vec)})
        except Exception as e:  # noqa: BLE001
            self._send_json({"error": str(e)}, 500)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--port", type=int, default=8788)
    args = ap.parse_args()
    load_model()
    srv = ThreadingHTTPServer(("127.0.0.1", args.port), Handler)
    print(f"[embed_server] listening on http://127.0.0.1:{args.port}", flush=True)
    try:
        srv.serve_forever()
    except KeyboardInterrupt:
        pass


if __name__ == "__main__":
    main()