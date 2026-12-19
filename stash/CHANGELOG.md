# Changelog

## 0.32.1

升級 Stash 至 [v0.32.1](https://github.com/stashapp/stash/releases/tag/v0.32.1)

- 修正 stash-box「Max requests per minute」設定沒有生效的問題
- 修正同一個 stash-box endpoint 在多個任務同時執行時，速率限制沒有共用的問題
- Surf HTTP client 相依套件改用新的 Codeberg 位置
- 改用 Go 1.27 建置

## 0.32.0

升級 Stash 至 [v0.32.0](https://github.com/stashapp/stash/releases/tag/v0.32.0)

- ⚠️ 未設定帳號密碼時，來自公網 IP 的請求會直接回 403，不再關閉 Stash；可用新的 `public_whitelist`、`trusted_proxies` 設定放行
- 改由 GitHub Actions 預先建置 amd64 / aarch64 映像並推送至 ghcr.io
