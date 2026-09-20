# -*- coding: utf-8 -*-
"""
run_step4_vectors.py - 步骤 4：向量生成（断点续传版）

用 BGE-M3 将每张卡的效果文本转为 1024 维语义向量，存为二进制文件。
支持断点续传：每 200 条保存一次 checkpoint，中断后可从上次进度继续。

运行方式:
    D:\env\anaconda3\python.exe scripts\run_step4_vectors.py

产出:
    data/cards_vectors.bin      (14295 × 1024 × 4 bytes ≈ 56 MB)
    data/vector_index.json      (card_id → 行号映射)
    .temp/vec_ckpt.npy          (断点向量，可删除)
    .temp/vec_ckpt.json         (断点元数据，可删除)
"""

import os
os.environ["KMP_DUPLICATE_LIB_OK"] = "TRUE"

import json
import time
import struct
import glob
import numpy as np

# ==================== 配置 ====================

INPUT_PATH = "data/cards_clauses.json"
OUTPUT_VECTORS = "data/cards_vectors.bin"
OUTPUT_INDEX = "data/vector_index.json"
CHECKPOINT_PATH = ".temp/vectors_ckpt"
MODEL_PATH = os.path.join(
    os.path.expanduser("~"), ".cache", "modelscope", "models", "BAAI--bge-m3", "snapshots", "master"
)
BATCH_SIZE = 64
CHECKPOINT_EVERY = 200


# ==================== 构建向量化文本 ====================

def build_text(card):
    parts = []
    name = card.get("cn_name") or card.get("md_name") or card.get("nwbbs_n") or ""
    if name:
        parts.append(name)
    types = card.get("text", {}).get("types", "")
    if types:
        parts.append(types)
    pdesc = card.get("text", {}).get("pdesc", "")
    if pdesc and pdesc.strip():
        parts.append("灵摆效果：" + pdesc.strip())
    desc = card.get("text", {}).get("desc", "")
    if desc and desc.strip():
        parts.append("怪兽效果：" + desc.strip())
    return "\n".join(parts)


# ==================== 断点管理 ====================

def save_checkpoint(vectors, index_map, done_count):
    np.save(CHECKPOINT_PATH + ".npy", vectors)
    with open(CHECKPOINT_PATH + ".json", "w", encoding="utf-8") as f:
        json.dump({"index_map": index_map, "done_count": done_count}, f, ensure_ascii=False)


def load_checkpoint():
    npy_path = CHECKPOINT_PATH + ".npy"
    json_path = CHECKPOINT_PATH + ".json"
    if not os.path.exists(npy_path) or not os.path.exists(json_path):
        return None, None, 0
    try:
        vectors = np.load(npy_path)
        with open(json_path, "r", encoding="utf-8") as f:
            meta = json.load(f)
        return vectors, meta.get("index_map", {}), meta.get("done_count", 0)
    except Exception:
        return None, None, 0


def cleanup_checkpoint():
    for f in glob.glob(CHECKPOINT_PATH + "*"):
        try:
            os.remove(f)
        except Exception:
            pass


# ==================== 主流程 ====================

def main():
    print("=" * 50)
    print("  步骤 4：向量生成 (BGE-M3) - 断点续传版")
    print("=" * 50)

    # 1. 读取数据
    print(f"[1/5] 读取 {INPUT_PATH} ...")
    with open(INPUT_PATH, "r", encoding="utf-8") as f:
        cards = json.load(f)
    total_count = len(cards)
    print(f"  卡片数: {total_count}")

    # 2. 构建向量化文本
    print("[2/5] 构建向量化文本 ...")
    cids = []
    texts = []
    for cid, card in cards.items():
        text = build_text(card)
        cids.append(str(cid))
        texts.append(text if text.strip() else (card.get("cn_name") or f"card_{cid}"))
    print(f"  文本数: {len(texts)}")
    if texts:
        print(f"  示例: {texts[0][:60]}...")

    # 3. 检查断点
    ckpt_vectors, ckpt_index, done_count = load_checkpoint()
    if done_count > 0:
        print(f"[3/5] 发现断点: 已完成 {done_count}/{total_count}，继续...")
        vectors = ckpt_vectors
        index_map = ckpt_index
        start = done_count
    else:
        print("[3/5] 无断点，从零开始...")
        vectors = None
        index_map = {}
        start = 0

    # 4. 加载模型
    print("[4/5] 加载 BGE-M3 模型 ...")
    if os.path.exists(MODEL_PATH):
        from FlagEmbedding import BGEM3FlagModel
        model = BGEM3FlagModel(MODEL_PATH, use_fp16=False)
        print("  模型加载完成 (本地)")
    else:
        print("  本地模型不存在，尝试 modelscope...")
        from FlagEmbedding import BGEM3FlagModel
        model = BGEM3FlagModel("BAAI/bge-m3", use_fp16=False)
        print("  模型加载完成 (在线)")

    # 5. 批量生成向量（含断点续传）
    print(f"[5/5] 批量生成向量 (batch_size={BATCH_SIZE}, checkpoint_every={CHECKPOINT_EVERY}) ...")
    t0 = time.time()

    if vectors is None:
        vectors = np.zeros((total_count, 1024), dtype=np.float32)

    for i in range(start, total_count, BATCH_SIZE):
        batch = texts[i:i + BATCH_SIZE]
        result = model.encode(batch, batch_size=len(batch))
        vecs = result["dense_vecs"]
        vectors[i:i + len(batch)] = vecs

        # 记录 index
        for j in range(i, min(i + BATCH_SIZE, total_count)):
            index_map[cids[j]] = {"row": j, "status": "active"}

        done = i + BATCH_SIZE
        elapsed = time.time() - t0
        speed = (done - start) / elapsed if elapsed > 0 else 0
        eta = (total_count - done) / speed if speed > 0 else 0

        # 定期保存 checkpoint + 进度报告
        if done % CHECKPOINT_EVERY < BATCH_SIZE or done >= total_count:
            save_checkpoint(vectors, index_map, done)
            print(f"  [{done}/{total_count}] ({100*done//total_count}%) "
                  f"{speed:.1f} texts/s ETA {eta/60:.0f}min [checkpoint saved]")

    t1 = time.time()
    print(f"  生成完成: {total_count} 条向量, shape={vectors.shape}, 耗时 {(t1-t0)/60:.1f} min")

    # 6. 写入最终文件
    print("\n[写入] 最终文件 ...")
    print(f"  {OUTPUT_VECTORS} ...")
    with open(OUTPUT_VECTORS, "wb") as f:
        f.write(struct.pack("<II", vectors.shape[0], vectors.shape[1]))
        vectors.astype(np.float32).tofile(f)
    file_size = os.path.getsize(OUTPUT_VECTORS)
    print(f"  文件大小: {file_size:,} bytes ({file_size/1024/1024:.1f} MB)")

    print(f"  {OUTPUT_INDEX} ...")
    with open(OUTPUT_INDEX, "w", encoding="utf-8") as f:
        json.dump(index_map, f, ensure_ascii=False)
    print(f"  条目数: {len(index_map)}")

    # 清理 checkpoint
    cleanup_checkpoint()

    # 7. 验证
    print("\n  --- 验证 ---")
    def cosine(a, b):
        return float(np.dot(a, b) / (np.linalg.norm(a) * np.linalg.norm(b)))

    row_bye = index_map.get("4007", {}).get("row")
    if row_bye is not None:
        vec_bye = vectors[row_bye]
        vec_random = vectors[min(100, total_count - 1)]
        print(f"  青眼白龙 vs 随机卡: cos={cosine(vec_bye, vec_random):.4f} (期望 < 0.5)")
        for cid_check, card in cards.items():
            cn = card.get("cn_name", "")
            if "青眼" in cn and cid_check != "4007":
                row_check = index_map.get(str(cid_check), {}).get("row")
                if row_check is not None:
                    sim = cosine(vec_bye, vectors[row_check])
                    print(f"  青眼白龙 vs {cn} (cid={cid_check}): cos={sim:.4f} (期望 > 0.6)")
                    break

    norms = np.linalg.norm(vectors, axis=1)
    print(f"  向量范数: min={norms.min():.4f} max={norms.max():.4f} mean={norms.mean():.4f}")

    print(f"\n{'=' * 50}")
    print(f"  步骤 4 完成")
    print(f"{'=' * 50}")
    print(f"  输出: {OUTPUT_VECTORS} ({file_size/1024/1024:.1f} MB)")
    print(f"         {OUTPUT_INDEX} ({len(index_map)} 条)")
    print(f"  向量数: {vectors.shape[0]}, 维度: {vectors.shape[1]}")


if __name__ == "__main__":
    main()