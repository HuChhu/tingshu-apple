# 1.5.43 CI/归档/IPA 检查记录

> **已解除（2026-11-30 10:11）**：私有仓库 billing 仍不可用，但已将**不含逆向文档的干净源码分支** `ios-1.5.43` 推送到公开仓库 `HuChhu/tingshu-apple`；公开仓库的 `archive-ipa` run `46338999546` **completed/success**，产出 `Tingshu-unsigned.ipa`（2,757,504 B），版本 `1.5.43 / 193`。已发布 release `v1.5.43` 并上传 `Tingshu-unsigned-v1.5.43.ipa`（SHA-256 `0a07c65d...cfad9`），公开 main 也已加入该 IPA。

> 任务：task-80（1.5.43 CI/归档检查）
> 目标 commit：a293dab（feat: 1.5.43 三款App精华整合优化）
> 仓库：HuChhu/tingshu-apple-private（private）
> 检查时间：2026-11-30（Asia/Shanghai）

## 0. 结论

- 远端 CI 全部失败，原因是 GitHub Billing，不是代码失败：commit a293dab 触发的 5 个 workflow（jvm-tests、ios-klib、ios-whitelist、ios-framework、archive-ipa）全部为 completed/failure，run_number 均为 29，created_at 2026-11-30T00:15:30Z。
- 失败 job 没有分配 runner：每个 job 的 runner_name 为空、steps 为空，说明 job 在启动前就被计费系统拒绝。
- GitHub annotation 明确写明：The job was not started because recent account payments have failed or your spending limit needs to be increased. Please check the 'Billing & plans' section in your settings。
- 没有 1.5.43 归档/IPA：private repo 的 actions artifacts 为空，private releases 为空；public repo 只有 v1.5.42 的 Tingshu-unsigned-v1.5.42.ipa（2,710,984 bytes），没有 1.5.43 IPA。
- 建议：先修复 GitHub Billing/Spending limit，再重跑全部 workflow；当前不要重试（会继续失败并产生无意义 run）。

## 1. 版本与本地状态

- ios/Tingshu.xcodeproj/project.pbxproj：
  - MARKETING_VERSION = 1.5.43
  - CURRENT_PROJECT_VERSION = 193
- HEAD = a293dab1eea324a33ee0b37389a707bff7a1a9e7
- git status 在审计时不是 clean：存在 task-80 P1 的未提交修改（SharedBridge/DetailCache/MultiSourceSearch/PlayerView/SourcesView/SourceRegistry/AggregateSearch/AlbumNormalizer/TrackNormalizer 等）以及未跟踪的 CrossSourceDedup 文件；这些修改不属于 a293dab commit，CI 远端 run 对应的是已推送的 a293dab，不是本地脏工作区。
- 本地无 ios/build、无 build/Tingshu.xcarchive、无任何 .ipa 文件；find 未找到 IPA。

## 2. GitHub Actions 实际运行

查询方式：GitHub REST API /repos/HuChhu/tingshu-apple-private/actions/runs?head_sha=a293dab1eea324a33ee0b37389a707bff7a1a9e7（token 来自本机 git remote，未写入报告）。

| workflow | run # | run_id | 状态 | 结论 | job_id | check_id |
|---|---:|---:|---|---|---:|---:|
| jvm-tests | 29 | 46327807307 | completed | failure | 141550519025 | 141550519025 |
| ios-klib | 29 | 46327807383 | completed | failure | 141550519284 | 141550519284 |
| ios-whitelist | 29 | 46327807298 | completed | failure | 141550519006 | 141550519006 |
| ios-framework | 29 | 46327807464 | completed | failure | 141550519214 | 141550519214 |
| archive-ipa | 29 | 46327807325 | completed | failure | 141550519414 | 141550519414 |

所有 workflow 的 created_at 均为 2026-11-30T00:15:30Z；head_sha=a293dab1；event=push；head_branch=main。

### 2.1 job/steps 证据

每个 run 的 /actions/runs/{id}/jobs 返回：
- job 名称存在（build/check/test/archive）；
- status=completed，conclusion=failure；
- runner_name 为空；
- steps 数组为空。

这排除了代码/测试失败或编译失败的可能：job 根本没有开始执行。

### 2.2 annotations 证据

对 commit a293dab 的 5 个 check-runs 查询 /check-runs/{id}/annotations，全部返回同一条 failure：

The job was not started because recent account payments have failed or your spending limit needs to be increased. Please check the 'Billing & plans' section in your settings

archive-ipa 的 check-run 额外有一条 notice：

Due to capacity constraints, jobs targeting macOS arm64 runners may experience longer queue times.

结论：GitHub Billing 是唯一已记录失败原因；不是 workflow YAML、KMP 编译、Swift 编译或测试失败。

## 3. 归档/IPA 状态

### 3.1 artifacts

private repo /actions/artifacts?per_page=10 返回 0 条；archive-ipa run 29 未启动，上传步骤不存在，因此没有 Tingshu-unsigned-ipa 或 build-logs artifact。

### 3.2 releases

- private repo /releases：0 个 release（archive-ipa 的 publish to release 步骤从未执行）。
- public repo /releases：最新只有 v1.5.42，资产 Tingshu-unsigned-v1.5.42.ipa（2,710,984 bytes，2026-11-29T12:05:08Z）；没有 v1.5.43 或 build-29。
- 所以 1.5.43 的 unsigned IPA 没有生成、没有归档、没有 release。

### 3.3 workflow 设计（供恢复后核对）

- .github/workflows/archive-ipa.yml：on push branches [main]；runs-on macos-latest；xcodebuild archive（CODE_SIGNING_ALLOWED=NO）→ Payload zip → IPA structure verify（arm64 / CFBundleIdentifier / UIBackgroundModes / MinimumOSVersion）→ gh release create TAG=build-<run_number> → upload artifacts Tingshu-unsigned-ipa、shared-header、build-logs。
- 恢复后 1.5.43 对应 archive-ipa run #29 的 TAG 应为 build-29；产物应为 Tingshu-unsigned.ipa / Tingshu-unsigned-ipa artifact。

## 4. 本地检查（可复核项）

- jvm-tests：本地 cd shared && ./gradlew jvmTest --no-daemon --console=plain → BUILD SUCCESSFUL in 18s（4 tasks up-to-date）；这是工作区本地状态，不等同于远端 a293dab 的 CI 结果。
- ios-whitelist：本地 cd ios && ./check-whitelist.sh → PASS。
- ios-klib / archive-ipa：本机不是 x86_64 Linux/macOS runner，未本地执行；远端因 billing 未启动。
- 文件存在性：.github/workflows/jvm-tests.yml、ios-klib.yml、ios-whitelist.yml、ios-framework.yml、archive-ipa.yml 均存在。
- 版本：project.pbxproj MARKETING_VERSION=1.5.43、CURRENT_PROJECT_VERSION=193。

## 5. 处理建议

1. 在 GitHub 账号 Settings → Billing & plans 修复支付方式/提高 spending limit；这是所有 5 个 job 的共同阻断。
2. Billing 恢复后，对 commit a293dab 重新触发 push 或手动 workflow_dispatch，确认 5 个 run 均为 success。
3. 重点核对 archive-ipa run：job 分配 runner、Xcode archive 成功、IPA arm64/Info.plist 1.5.43（CFBundleShortVersionString=1.5.43、CFBundleVersion=193）、artifact Tingshu-unsigned-ipa 存在、release build-29 附件存在。
4. 在 billing 修复前不要重复 retry：annotation 已明确是账户级计费问题，重试不会改变 runner 分配。
5. 本报告只记录检查结果，未修改 workflow、代码或 release；本地未提交的 task-80 P1 改动不属于本次 commit/CI 结论。

## 6. 证据路径

- GitHub Actions run URLs：
  - https://github.com/HuChhu/tingshu-apple-private/actions/runs/46327807307
  - https://github.com/HuChhu/tingshu-apple-private/actions/runs/46327807383
  - https://github.com/HuChhu/tingshu-apple-private/actions/runs/46327807298
  - https://github.com/HuChhu/tingshu-apple-private/actions/runs/46327807464
  - https://github.com/HuChhu/tingshu-apple-private/actions/runs/46327807325
- 本地 workflow：.github/workflows/archive-ipa.yml、jvm-tests.yml、ios-klib.yml、ios-whitelist.yml、ios-framework.yml
- 本地版本：ios/Tingshu.xcodeproj/project.pbxproj:417/430/450/463

---
*只读检查；未重试、未修改代码/数据。*
