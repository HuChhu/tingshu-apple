#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""喜马「分类 / 筛选 / 排序 / 榜单」接口验收脚本（review-swift-a / task-105 的 curl 结论固化版）。

用途：T1（引擎）改完分类/榜单接口后，先跑一遍这个脚本自查，避免再出现
「请求漏了 device+version，于是断言接口不可用」这一类误判（XimalayaCategoryFacets.kt 的教训）。

纪律：
  · 只读：只发这 8 类 GET/POST，不写任何文件、不改任何状态；
  · 匿名：不带 Cookie、不带登录态；
  · 请求量很小（pageSize=5 为主），对上游友好；单次运行 < 30 秒。

用法：
  python3 tools/verify-category-api.py              # 全部检查，PASS/FAIL 汇总
  python3 tools/verify-category-api.py --verbose    # FAIL 时额外打印响应片段
  python3 tools/verify-category-api.py --category 5 # 换一个一级分类（默认 3）

退出码：0 = 全部 PASS；1 = 有 FAIL；2 = 运行环境/网络问题导致全部无法验证。
"""

import argparse
import json
import sys
import urllib.error
import urllib.parse
import urllib.request

UA = "ting_9.5.31.3"
DEVICE_AND_VERSION = "device=android&version=9.5.31.3"
TIMEOUT = 15

V2_BASE = "https://mobile.ximalaya.com/mobile/discovery/v2/category/metadata/albums"
SEARCH_URL = "https://mobile.ximalaya.com/mobile-category/v1/search?" + DEVICE_AND_VERSION
RANK_GROUP = ("https://mobile.ximalaya.com/mobile/discovery/v1/rankGroup/categories"
              "?msg_type=366&category_id={cat}&source=3&scene_id=5")
RANK_LIST = ("https://mobile.ximalaya.com/mobile/discovery/v3/rankingList/album"
             "?rankingListId={rid}&target=main&pageId=1&pageSize=5")


def http(url, method="GET", body=None):
    """返回 (status, raw_bytes)。任何异常都折算成 status=0，不让脚本崩。"""
    req = urllib.request.Request(url, method=method)
    req.add_header("User-Agent", UA)
    req.add_header("Accept", "application/json")
    if body is not None:
        req.data = json.dumps(body).encode("utf-8")
        req.add_header("Content-Type", "application/json")
    try:
        with urllib.request.urlopen(req, timeout=TIMEOUT) as resp:
            return resp.status, resp.read()
    except urllib.error.HTTPError as e:          # 400/403 等：body 也要拿到，便于诊断
        try:
            return e.code, e.read()
        except Exception:
            return e.code, b""
    except Exception as e:                        # DNS/超时/断网
        return 0, str(e).encode("utf-8", "ignore")


def jload(raw):
    try:
        return json.loads(raw.decode("utf-8", "ignore"))
    except Exception:
        return None


def album_list(doc):
    """v2 用 list[]；search 用 data.body[]。"""
    if not isinstance(doc, dict):
        return []
    if isinstance(doc.get("list"), list):
        return doc["list"]
    data = doc.get("data")
    if isinstance(data, dict) and isinstance(data.get("body"), list):
        return data["body"]
    return []


def first_album_id(doc):
    for it in album_list(doc):
        if isinstance(it, dict):
            v = it.get("albumId", it.get("id"))
            if v is not None:
                return v
    return None


def v2_url(cat, extra=""):
    base = (V2_BASE + "?categoryId=" + str(cat) + "&" + DEVICE_AND_VERSION
            + "&calcDimension=hot&pageId=1&pageSize=5")
    return base + ("&" + extra if extra else "")


def run(cat):
    results = []

    def record(name, ok, detail):
        results.append((name, ok, detail))
        print(("[PASS] " if ok else "[FAIL] ") + name.ljust(34) + " " + detail)
        return ok

    # 基线：带 device+version 的 v2（后面 AND 的 totalCount 要跟它比）
    st, raw = http(v2_url(cat))
    doc = jload(raw)
    base_list = album_list(doc)
    base_total = doc.get("totalCount") if isinstance(doc, dict) else None
    ok_c1a = st == 200 and len(base_list) > 0 and isinstance(base_total, int) and base_total > 0
    # 不带 device+version：必须 400（规格：缺一 HTTP 400）
    st_bad, raw_bad = http(V2_BASE + "?categoryId=" + str(cat) + "&calcDimension=hot&pageId=1&pageSize=5")
    ok_c1b = st_bad == 400
    record("C1 v2 device+version 必带",
           ok_c1a and ok_c1b,
           "with=%s/list=%d/total=%s  without=%s" % (st, len(base_list), base_total, st_bad))

    # C2 多组 metadatas AND：两种写法都要 200 且 total 是全量的真子集
    and_extra = "metadatas=132:2560&metadatas=11050:4363"
    st2, raw2 = http(v2_url(cat, and_extra))
    d2 = jload(raw2)
    t_rep = d2.get("totalCount") if isinstance(d2, dict) else None
    st3, raw3 = http(v2_url(cat, "metadatas=132:2560,11050:4363"))
    d3 = jload(raw3)
    t_comma = d3.get("totalCount") if isinstance(d3, dict) else None
    ok_c2 = (st2 == 200 and isinstance(t_rep, int) and t_rep > 0
             and st3 == 200 and isinstance(t_comma, int) and t_comma > 0
             and isinstance(base_total, int) and t_rep < base_total and t_comma < base_total)
    record("C2 metadatas 多组 AND（两写法）",
           ok_c2,
           "重复参数=%s/total=%s  逗号跨组=%s/total=%s  全量=%s"
           % (st2, t_rep, st3, t_comma, base_total))

    # C3 同组多值：必须 400
    st4, _ = http(v2_url(cat, "metadatas=132:2560,2559"))
    record("C3 同组多值必须 400", st4 == 400, "same-group-comma=%s（期望 400）" % st4)

    # C4 分页上限：pageSize 被钳到 100；pageId>100 返回空页
    st5, raw5 = http(V2_BASE + "?categoryId=" + str(cat) + "&" + DEVICE_AND_VERSION
                     + "&calcDimension=hot&pageId=1&pageSize=200")
    n5 = len(album_list(jload(raw5)))
    st6, raw6 = http(V2_BASE + "?categoryId=" + str(cat) + "&" + DEVICE_AND_VERSION
                     + "&calcDimension=hot&pageId=101&pageSize=5")
    n6 = len(album_list(jload(raw6)))
    record("C4 分页上限（100/100）",
           st5 == 200 and n5 == 100 and st6 == 200 and n6 == 0,
           "pageSize=200→返回 %d 条（期望 100）；pageId=101→返回 %d 条（期望 0）" % (n5, n6))

    # C5 search 六种排序：4/3/5/6/2 都必须 200 且首条互不相同
    ids = {}
    stat = {}
    for st_type in (4, 3, 5, 6, 2):
        body = {"categoryId": cat, "sortType": st_type, "paidType": 0, "finishedType": 0,
                "tags": [], "pageId": 1, "pageSize": 5}
        code, raw7 = http(SEARCH_URL, method="POST", body=body)
        doc7 = jload(raw7)
        ids[st_type] = first_album_id(doc7)
        stat[st_type] = (code, len(album_list(doc7)))
    ok_c5 = all(c == 200 and n > 0 for c, n in stat.values()) and len(set(ids.values())) == 5
    record("C5 search 排序 4/3/5/6/2 互异",
           ok_c5,
           "首条 albumId: " + ", ".join("%s=%s" % (k, ids[k]) for k in (4, 3, 5, 6, 2)))

    # C6 榜单第一跳：rankGroup 必须给出 432/488/534
    st8, raw8 = http(RANK_GROUP.format(cat=cat))
    found = set()

    def walk(o):
        if isinstance(o, dict):
            for k in ("rankingListId", "id"):
                v = o.get(k)
                if isinstance(v, int):
                    found.add(v)
            for v in o.values():
                walk(v)
        elif isinstance(o, list):
            for v in o:
                walk(v)

    walk(jload(raw8))
    need = {432, 488, 534}
    record("C6 榜单第一跳 432/488/534",
           st8 == 200 and need.issubset(found),
           "http=%s 命中=%s 缺=%s" % (st8, sorted(need & found), sorted(need - found)))

    # C7 榜单第二跳：带 device+version 200，不带 400
    st9, raw9 = http(RANK_LIST.format(rid=432) + "&" + DEVICE_AND_VERSION)
    n9 = len(album_list(jload(raw9)))
    st10, _ = http(RANK_LIST.format(rid=432))
    record("C7 榜单第二跳 device+version",
           st9 == 200 and n9 > 0 and st10 == 400,
           "with=%s/list=%d  without=%s" % (st9, n9, st10))

    # C8 albumSubscript 是 JSON 字符串，真正的角标在 albumSubscriptValue
    first = base_list[0] if base_list else {}
    raw_sub = first.get("albumSubscript") if isinstance(first, dict) else None
    parsed = None
    if isinstance(raw_sub, str):
        try:
            parsed = json.loads(raw_sub)
        except Exception:
            parsed = None
    sub_val = parsed.get("albumSubscriptValue") if isinstance(parsed, dict) else None
    record("C8 albumSubscript 是 JSON 字符串",
           isinstance(raw_sub, str) and isinstance(sub_val, int),
           "type=%s albumSubscriptValue=%s（2=VIP / 4=付费）"
           % (type(raw_sub).__name__, sub_val))

    return results


def main():
    ap = argparse.ArgumentParser(description="喜马分类/筛选/排序/榜单接口验收（只读）")
    ap.add_argument("--category", type=int, default=3, help="一级分类 id，默认 3（有声书）")
    ap.add_argument("--verbose", action="store_true", help="预留：打印更多诊断")
    args = ap.parse_args()

    print("== 喜马分类 API 验收（只读）category=" + str(args.category) + " ==")
    try:
        results = run(args.category)
    except KeyboardInterrupt:
        print("中断")
        return 2

    passed = sum(1 for _, ok, _ in results if ok)
    total = len(results)
    print("-" * 72)
    print("结果：%d/%d PASS" % (passed, total))
    if passed == 0:
        print(">>> 全部失败：优先检查网络/DNS（脚本没有写任何文件）")
        return 2
    return 0 if passed == total else 1


if __name__ == "__main__":
    sys.exit(main())
