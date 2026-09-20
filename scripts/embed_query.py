# -*- coding: utf-8 -*-
"""
embed_query.py - 查询向量生成（供 retriever 调用）
将一条自然语言查询转为 BGE-M3 1024 维向量，输出到 JSON 文件或 stdout。

用途:
    步骤 6 retriever 的向量检索需要查询向量，本脚本提供 Python 侧生成。

运行方式:
    D:\\env\\anaconda3\\python.exe scripts\\embed_query.py "查询文本" [-o output.json]
    不指定 -o 时输出到 stdout（JSON: {"vector": [0.1, 0.2, ...]})

说明:
    - 复用步骤 4 下载的 BGE-M3 模型
    - 首次加载模型约 5-10 秒，之后每次查询约 0.1-1 秒
"""

import os
os.environ["KMP_DUPLICATE_LIB_OK"] = "TRUE"

import sys
import json
import argparse

MODEL_PATH = os.path.join(
    os.path.expanduser("~"), ".cache", "modelscope", "models", "BAAI--bge-m3", "snapshots", "master"
)

_model = None
_tokenizer = None


def load_model():
    global _model, _tokenizer
    if _model is not None:
        return _model, _tokenizer
    from sentence_transformers import SentenceTransformer
    _model = SentenceTransformer(MODEL_PATH)
    _tokenizer = _model.tokenizer
    return _model, _tokenizer


def embed(texts):
    model, _ = load_model()
    vectors = model.encode(
        texts,
        normalize_embeddings=True,
        batch_size=8,
        show_progress_bar=False,
    )
    return vectors


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("text", nargs="?", default=None, help="查询文本")
    ap.add_argument("-o", "--output", default=None, help="输出 JSON 文件路径")
    ap.add_argument("-f", "--file", default=None, help="从文件读取查询文本（UTF-8）")
    args = ap.parse_args()

    text = args.text
    if args.file:
        with open(args.file, "r", encoding="utf-8") as fh:
            text = fh.read().strip()
    if not text:
        # 从 stdin 读取（兼容 Lua io.popen 传参）
        text = sys.stdin.read().strip()
    if not text:
        print(json.dumps({"error": "empty query"}), flush=True)
        sys.exit(1)

    vec = embed([text])[0].tolist()
    result = {"vector": vec, "dim": len(vec)}

    if args.output:
        with open(args.output, "w", encoding="utf-8") as fh:
            json.dump(result, fh)
        print(json.dumps({"ok": True, "output": args.output}), flush=True)
    else:
        print(json.dumps(result), flush=True)


if __name__ == "__main__":
    main()