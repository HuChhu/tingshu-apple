# 我的听书 — 公开构建仓

本仓库只用于 GitHub Actions 免费构建（公开仓库标准 runner 免费）。

- 源码与全部资料在私有仓库，不在本仓库。
- `.github/workflows/archive-ipa.yml` 通过只读 Deploy Key 检出私有源码，产出未签名 IPA。
- 本仓库不含任何源码、文档或个人数据。
