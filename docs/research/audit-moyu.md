# 摸鱼听书全量复核报告（task-70）

> **复审收口（2026-11-30 07:19）**：旧 `moyu-*` 报告已加 SUPERSEDED 历史标记；当前权威为 `moyu-jni-harness-final.md` 与 147/147 明文。

> 复核对象：摸鱼听书 V1.29（com.crawler.listener）的 moyu 明文/映射/keystream/JNI harness 产物
> 复核时间：2026-11-30 07:02–07:30（Asia/Shanghai）
> 方式：只读文件清单、逐文件 JSON 解析、逐 flow 对账、复跑校验脚本；未修改任何数据文件。
> 结论先行：JNI harness 的 147/147 条明文产物完整且可解析；历史报告存在新旧结论冲突，详见第 5 节。

## 0. 复核结论

| 检查项 | 结果 |
|---|---|
| 147 明文文件数量 | 147 个（0000.json 到 0146.json），无缺号、无多余 |
| JSON 解析 | 147/147 可 json.loads；125 dict + 22 list |
| 汇总一致性 | moyu-jni-harness-plain-all.json 147 行；每行 plaintext 与对应文件完全一致（mismatch=0） |
| 147 flow 映射 | moyu-147-meta.tsv 147 行；147 个唯一 flow_id；与 /tmp/moyu.flows 的 147 条非空 data 完全对齐（0 错位） |
| 148 flow 总表 | moyu-dynamic-flow-map.tsv 148 行：147 个 200 + 1 个 401（bookmarks/download，无 data） |
| 空值 | 11 个 payload 为 {}，全部是 usage-log-v2；另有 79 个字段级空值 |
| 重复 | 147 条只有 10 个唯一 payload；重复来自同一端点多次调用，不是缺文件 |
| JNI harness | 成功 147/147；plugin、check-update 两条与动态明文精确一致 |
| 未解接口 | 无遗漏的非空 data；bookmarks/download 是 401，无业务数据 |
| 旧结论 | 多份早期报告仍写 147 未全解，已被 moyu-jni-harness-final.md 覆盖 |

## 1. 147 个明文文件

目录：docs/research/moyu-jni-harness-plain/

    files = 147
    names = 0000.json ... 0146.json
    missing = []
    extra = []
    json_valid = 147
    types = dict 125, list 22
    empty_file_count = 11   # 均为 2 字节的 {}

逐文件校验：

- 147 个文件全部存在且编号连续；
- 147 个文件全部可 JSON 解析；
- 每个文件与 moyu-jni-harness-plain-all.json 同一 index 的 plaintext 完全相等；
- 只有 11 个空对象 {}，没有 null、空数组或空字符串 payload。

## 2. 147 flow 映射

### 2.1 moyu-147-meta.tsv

    rows = 147
    unique flow_id = 147
    unique URL = 11
    columns = index, flow_id, code, message, url, data_len

与 /tmp/moyu.flows 逐条比对：

- /tmp/moyu.flows 共 233 条 flow，其中 47.103.62.118 API 148 条，147 条含非空 data，1 条 bookmarks/download 为 401（无 data）；
- moyu-147-meta.tsv 正是这 147 条非空 data；
- flow_id、URL、data_len 与原始 flow 均为 0 mismatch；
- 序号 0 到 146 连续。

### 2.2 moyu-dynamic-flow-map.tsv / joined

    moyu-dynamic-flow-map.tsv:
      rows = 148
      unique flow_id = 148
      status = 200:147, 401:1
      unique URL strings = 12
      logical endpoints = 11
      labels = inner-json 122, outer-envelope 26

    moyu-dynamic-flow-map-joined.tsv:
      rows = 148
      unique flow_id = 148
      missing stage/action = 0
      与 moyu-ui-action-map.tsv 完全匹配

说明：12 个唯一 URL 字符串中有两个 bookmarks/info 变体（一个带 _t），按逻辑端点归并为 11 个；148 行中只有 bookmarks/download 是 401，没有 data，不应算作明文缺失。

### 2.3 端点覆盖

| 端点 | flow 数 | payload 形态 | 唯一 payload |
|---|---:|---|---:|
| /api/app/plugin/?bundleId=sources.core | 22 | list（bundle 清单） | 1 |
| /api/app/card/download-info/ | 22 | dict | 1 |
| /api/app/check-update/ | 22 | dict | 1 |
| /api/app/card/vip-status/ | 34 | dict | 1 |
| /api/app/ad/params/?ad_type=jlgg | 11 | dict | 1 |
| /api/app/notice/v2/?type=system | 11 | dict | 1 |
| /api/app/usage-log-v2/ | 11 | dict（{}） | 1 |
| /api/app/auth/device-status/ | 11 | dict | 1 |
| /api/app/bookmarks/info/（两个 URL 变体） | 2 | dict | 1 |
| /api/app/auth/nonce/ | 1 | dict（piracy 提示） | 1 |
| /api/app/bookmarks/download/ | 1（401） | 无 data | — |

合计：147 个非空 data + 1 个 401 = 148 条 API flow；10 个非空数据端点；11 个逻辑 API 端点（含 401）。

## 3. 内容质量检查

### 3.1 类型

125 个 dict；22 个 list（全部为 plugin bundle 清单）；无顶层字符串/数值 payload。

### 3.2 重复

147 条 payload 去重结果：

    unique payloads = 10
    duplicate groups = 9
    duplicate counts:
      34 vip-status
      22 plugin
      22 download-info
      22 check-update
      11 ad/params
      11 notice/v2
      11 usage-log-v2
      11 device-status
       2 bookmarks/info（两个 URL 变体）
       1 auth/nonce（唯一）

重复来自同一端点在多次启动/刷新中返回同一业务对象，不是重复文件或串数据。

### 3.3 空值

- payload 级 {}：11 个，全部为 usage-log-v2；
- 字段级空值共 79 处：
  - plugin 的 update_log 空字符串 22；
  - check-update 的 apk_url 空字符串 22；
  - notice 的 expired_at 为 null 11；
  - device-status 的 title 空 11、message 空 11；
  - bookmarks/info 的 last_sync_time 为 null 2。
- 没有 null payload、空字符串 payload 或空 list payload；device-status 的空 title/message 是服务端业务值。

### 3.4 明文与动态样本比对

| 动态明文文件 | 端点 | harness 匹配 |
|---|---|---:|
| moyu-dynamic-plain/plain-plugin.json | plugin | 22/22 |
| moyu-dynamic-plain/plain-check-update.json | check-update | 22/22 |
| moyu-dynamic-plain/plain-vip-status.json | vip-status | 34/34 |
| moyu-dynamic-plain/plain-download-info.json | download-info | 22/22 |
| moyu-dynamic-plain/plain-ad-params.json | ad/params | 11/11 |
| moyu-dynamic-plain/plain-device-status.json | device-status | 11/11 |

两条已知 PLAIN/CIPHER：

    plugin 0000.json = plain-plugin.json，302 B；
    check-update 0003.json = plain-check-update.json，372 B。

### 3.5 复跑 JNI 校验脚本

执行 docs/research/moyu_jni_harness_check.py，实际输出：

    files 147
    json_valid 147 list 22 dict 125
    all_rows 147
    endpoints 10 个非空数据端点
    sample_plugin_bytes 302
    sample_check_bytes 372
    ALL 147 JSON OK

## 4. 动态明文 / JNI harness / keystream 关系

- moyu-dynamic-plain-all.md（00:19）是早期快照：只从 UTF-16 内存抓到 6 类内层明文，notice/usage/bookmarks 当时只有外层信封；该结论在其时点成立。
- moyu-jni-harness-final.md（01:00）用 ptrace 注入真实 App 进程、直接调用 libmediacore 0x5a0bc，已把 147/147 条 data 全部解出；这是当前完整结论。
- moyu-dynamic-plain/ 有 6 个 plain-*.json 和 11 个 raw-*.json；前者与 harness 对应端点完全一致，后者是外层信封/401 的真实记录，不是明文缺失。
- keystream/PLAIN/CIPHER：
  - check-update：plain UTF-8 372，cipher 384，差值 12；nonce 2d5660901912c54a52bc5e6e；
  - plugin：plain 302，cipher 314，差值 12；nonce 8039eb290e5c6071cd23610d；
  - 证据在 moyu-ptrace-plain-samples.txt 与 moyu-ptrace-raw.txt。

## 5. 旧结论 / 重复报告清单

| 文件 | 时间 | 状态 |
|---|---|---|
| moyu-jni-harness-final.md | 01:00 | **当前有效**：147/147，125 dict + 22 list |
| moyu-ptrace-inject-final.md | 01:00 | 与 moyu-jni-harness-final.md **字节级相同**（SHA-256 7f558365...ac9a69），冗余但不冲突 |
| moyu-actual-kdf-final.md | 00:21 | 旧：仍称 147 未全解；已被 01:00 harness 覆盖 |
| moyu-dynamic-plain-all.md | 00:19 | 旧快照：仅 6 类内层明文；被 harness 覆盖 |
| moyu-response-final.md | 00:08 | 旧：147 未全解；被 harness 覆盖 |
| moyu-final-all.md | 23:21 | 旧：147 未全解；被 harness 覆盖 |
| moyu-kdf-ptrace-final.md | 23:39 | 旧：KDF 未闭环；被 harness 覆盖 |
| moyu-response-closed.md / moyu-response-deep.md | 22:24–22:41 | 早期：只有 2 条样本/未全解 |
| moyu-kdf-final.md | 22:57 | 早期：只有 2 条样本/147 未全解 |
| moyu-xor-arx-final.md | 00:02 | 否定 0x43480 为 KDF，结论正确，可保留 |
| moyu-keystream-final.md | 23:47 | keystream 分析材料，不构成 147 完整结论 |

审计建议：以 moyu-jni-harness-final.md + moyu-jni-harness-plain-all.json + moyu-147-meta.tsv 为当前事实源；旧报告只作历史记录，不应再作为「147 未解」的当前状态。

## 6. 遗漏 / 未提交检查

- 非空 data 147/147 均有明文文件；无未解的非空接口。
- bookmarks/download 是唯一 401，响应无 data，属于预期缺失，不是解密遗漏。
- moyu-jni-harness-final.md 引用的文件全部存在：
  - moyu_jni_harness_ctor.c
  - moyu_ptrace_inject.c
  - moyu_jni_harness_check.py
  - moyu-jni-harness-plain/（147 文件）
  - moyu-jni-harness-plain-all.json
  - moyu-147-meta.tsv
- moyu-dynamic-plain-all.md 引用的 flow-map.tsv / joined / plain / raw 文件均存在。
- moyu-ptrace-inject-final.md 与 moyu-jni-harness-final.md 内容重复，建议后续保留一份，避免读者误以为有两套不同结果。

## 7. 最终审计结论

1. 147 明文产物通过：147/147 文件存在且可解析，147/147 与 all 汇总一致，125 dict + 22 list。
2. 147 flow 映射通过：moyu-147-meta 147 行与 /tmp/moyu.flows 的 147 条非空 data 全部对齐；148 行总表多出的 1 条是 bookmarks/download 401，无 data。
3. 内容质量有保留地通过：11 个 usage-log-v2 为空对象，79 个字段级空值均有明确业务来源；147 条只有 10 个唯一 payload，重复来自同端点多次调用，不是数据丢失。
4. 旧结论必须淘汰：moyu-kdf-final / moyu-final-all / moyu-kdf-ptrace-final / moyu-response-final / moyu-actual-kdf-final 等仍写 147 未全解，与 01:00 的 JNI harness 成功结果冲突；当前以 moyu-jni-harness-final.md 为准。
5. 没有未解的非空接口；bookmarks/download 401 是唯一无 data 的 API flow。

## 8. 复核命令

    cd /root/workspace/tingshu-apple/docs/research
    python3 moyu_jni_harness_check.py
    # 期望 ALL 147 JSON OK

    python3 - <<'PY'
    import json
    rows=json.load(open('moyu-jni-harness-plain-all.json',encoding='utf-8'))
    assert len(rows)==147
    for i,x in enumerate(rows):
        d=json.load(open(f'moyu-jni-harness-plain/{i:04d}.json',encoding='utf-8'))
        assert d==x['plaintext']
    print('147 files vs all OK')
    PY
