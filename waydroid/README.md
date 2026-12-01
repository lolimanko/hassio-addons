# Waydroid for Home Assistant OS

在 Home Assistant OS 上用 [Waydroid](https://waydro.id) 執行 Android（LineageOS 20 / Android 13），透過 VNC 操作，並以 HTTP 串流輸出聲音。

> 實測環境：Raspberry Pi 5（8GB）、HAOS（kernel 6.18 haos-raspi）、aarch64。
> amd64 理論上可用，但未測試。

## 功能

- Android 13（LineageOS 20），可選 VANILLA 或 GAPPS（含 Google Play）映像
- VNC 遠端畫面（port 5900）
- GPU 硬體加速（Pi 5 V3D 7.1，Mesa 26），或 CPU 軟體渲染
- MP3 音訊串流（port 4714）
- Android 資料持久化，重啟或重建 add-on 不會遺失

## ⚠️ 安全性警告

這個 add-on 需要：

- **關閉 Protection mode**
- **Docker API 存取權**（`docker_api: true`）
- 啟動一個 **`--privileged` 的容器**

這等同於讓 add-on 擁有 Home Assistant 主機的完整控制權。請只在你信任的環境使用，並不要把 5900 / 4714 埠暴露到網際網路（VNC 預設沒有密碼）。

## 安裝

[![Add repository to Home Assistant](https://my.home-assistant.io/badges/supervisor_add_addon_repository.svg)](https://my.home-assistant.io/redirect/supervisor_add_addon_repository/?repository_url=https%3A%2F%2Fgithub.com%2Flolimanko%2Fhassio-addons)

1. 點上方按鈕，或手動加入套件庫：
   設定 → 附加元件 → 附加元件商店 → 右上角 ⋮ → **套件庫（Repositories）**，加入：
   ```
   https://github.com/lolimanko/hassio-addons
   ```
2. 重新整理附加元件商店，找到 **Waydroid**，點選安裝。
   映像在你的裝置上本機建置，第一次大約需要 5–15 分鐘。
3. 在 add-on 頁面**關閉 Protection mode（保護模式）**。
4. 依需要調整設定（建議 Raspberry Pi 5 把 `gpu_mode` 設為 `host`），然後啟動。

第一次啟動會下載 Android 映像（約 1GB），並初始化 Android 的 `/data`，大約需要 5–10 分鐘。

### 更新

套件庫有新版本時，附加元件商店會顯示更新，按 **更新** 即可，Android 的資料會保留。
如果商店沒有顯示新版本，可在右上角 ⋮ 選 **檢查更新**。

## 設定選項

| 選項 | 預設值 | 說明 |
|---|---|---|
| `resolution` | `1280x720` | 螢幕解析度 |
| `image_type` | `VANILLA` | `VANILLA`（無 Google 服務）或 `GAPPS`（含 Google Play） |
| `gpu_mode` | `software` | `host`：使用 GPU（Pi 5 建議）；`software`：CPU 渲染 |

**變更 `image_type`** 不會自動重新下載映像。要切換時，先停止 add-on，刪除 `/addon_configs/<slug>_waydroid/waydroid-data/` 資料夾後再啟動。`waydroid-home`（App 與使用者資料）可保留。

**變更 `gpu_mode`** 只需重新啟動 add-on。

## 使用方式

### 畫面（VNC）

用任何 VNC 用戶端連線到：

```
<HA 的 IP>:5900
```

例如 RealVNC Viewer、TigerVNC，手機可用 bVNC / RealVNC。

### 聲音

用 VLC、瀏覽器或手機播放器開啟：

```
http://<HA 的 IP>:4714/stream.mp3
```

- 延遲約 1 秒；VLC 可在「偏好設定 → 輸入/編解碼器 → 網路快取」調小到 300ms。
- 同一時間只能有一個聽眾。

### Android root shell

需要能使用 `docker` 的終端（例如 Advanced SSH & Web Terminal，並關閉其保護模式）：

```bash
docker exec -it waydroid-runtime lxc-attach -P /var/lib/waydroid/lxc -n waydroid --clear-env -- /system/bin/sh
```

建議在 shell 設定檔加入函式，方便操作：

```bash
A() { docker exec waydroid-runtime lxc-attach -P /var/lib/waydroid/lxc -n waydroid --clear-env -- "$@"; }

A /system/bin/logcat -d | tail -50
A /system/bin/pm list packages
```

### 安裝 APK

把 APK 放到 `/addon_configs/<slug>_waydroid/`，然後：

```bash
docker exec waydroid-runtime runuser -u android -- \
  env XDG_RUNTIME_DIR=/run/user/1000 waydroid app install /config/你的檔案.apk
```

### 滑鼠當作觸控（部分遊戲需要）

有些 App 對滑鼠點擊沒有反應，可以指定它們把滑鼠事件當成觸控：

```bash
docker exec waydroid-runtime runuser -u android -- \
  env XDG_RUNTIME_DIR=/run/user/1000 waydroid prop set persist.waydroid.fake_touch "com.example.app"
```

多個 App 用逗號分隔，也支援萬用字元（例如 `com.example.*`）。設定後重新啟動 add-on。

### GAPPS：Google 裝置認證

使用 GAPPS 映像時，Play 商店需要先登錄裝置才能登入：

1. 取得 Android ID：
   ```bash
   docker exec waydroid-runtime runuser -u android -- \
     env XDG_RUNTIME_DIR=/run/user/1000 waydroid shell -- sh -c \
     'sqlite3 /data/data/com.google.android.gsf/databases/gservices.db "select value from main where name=\"android_id\";"'
   ```
2. 到 <https://www.google.com/android/uncertified> 登錄這個 ID。
3. 等幾分鐘後重新啟動 add-on。

## 檔案位置

所有資料都在 `/addon_configs/<slug>_waydroid/`（add-on 內的 `/config`）：

| 路徑 | 內容 |
|---|---|
| `waydroid-data/` | Android 系統映像、Waydroid 設定、LXC 設定 |
| `waydroid-home/data/` | Android 的 `/data`（App、使用者資料） |
| `logcat-stream.txt` | 本次啟動的完整 Android logcat（上限 60MB） |
| `crash-summary.txt` | 啟動 150 秒後的狀態摘要（開機狀態、GPU、音訊、crash） |
| `state-timeline.log` | Android 容器狀態變化紀錄 |
| `lxc-run.log` | LXC 日誌 |

> ⚠️ 不要對 `waydroid-home/data/` 執行 `chown -R` 或修改權限。裡面的檔案屬於許多不同的 Android 使用者（keystore、system、各個 App），權限被改掉 Android 就會無法開機。

## 架構

HAOS 的 add-on 無法取得 Android 需要的部分 Linux capability（例如 `CAP_BLOCK_SUSPEND`），所以 add-on 分成兩層：

```
HA add-on 容器（launcher）
  └─ 透過 Docker API 啟動 ──▶ waydroid-runtime（privileged，同一個映像）
                               ├─ binderfs
                               ├─ Waydroid container（LXC：Android）
                               ├─ Sway（headless）+ wayvnc  → :5900
                               └─ PulseAudio + ffmpeg       → :4714
```

- `waydroid-runtime` 共用 add-on 的網路命名空間，所以 add-on 宣告的埠可以直接使用。
- 停止 add-on 時，launcher 會一併停止並刪除 `waydroid-runtime`。
- Android 以 Waydroid 預設的 `waydroid0` 網橋（192.168.240.0/24）上網；因為 HAOS 核心沒有 `ip_tables`，`iptables-legacy` 會被轉接到 nf_tables。

## 疑難排解

| 症狀 | 處理方式 |
|---|---|
| 日誌出現 `no Docker socket` | Protection mode 沒關，關閉後重建 |
| VNC 灰畫面、只有游標 | Android 仍在開機，第一次可能需要數分鐘；超過 5 分鐘請看 `crash-summary.txt` |
| LineageOS 開機動畫後無限重啟 | 看 `crash-summary.txt` 的 crash 段落 |
| `gpu_mode: host` 黑屏或不斷重啟 | 改回 `software`，並回報 `crash-summary.txt` 的 GPU 段落 |
| Android 沒有網路 | 重新啟動 add-on；仍不行時，從 Android shell `ping 192.168.240.1` / `ping 8.8.8.8` 判斷斷在哪一層 |
| 串流沒有聲音 | 先產生測試音確認串流本身：<br>`docker exec -u android -e XDG_RUNTIME_DIR=/run/user/1000 waydroid-runtime pactl load-module module-sine sink=waydroid frequency=440`<br>（測完用 `pactl unload-module module-sine` 關閉） |
| App 對滑鼠沒反應 | 設定 `persist.waydroid.fake_touch`（見上方） |

## 已知限制

- VNC 只能傳送滑鼠與鍵盤事件，**不支援多點觸控**（雙指縮放等）。
- 音訊串流同時只能有一個聽眾，且有約 1 秒延遲。
- Android 的 lowmemorykiller 無法解析新版核心的 `/proc/zoneinfo`（log 會出現 `zoneinfo parse error`），記憶體不足時不會主動結束背景 App。
- Android `/data` 所在的檔案系統不支援 project quota，部分 App 查詢儲存空間時可能得到不正確的數值。
- Waydroid 映像是 `userdebug` / `test-keys` 版本，有 root 或模擬器偵測的 App（部分遊戲、銀行 App）可能無法使用。
- 沒有 Google Play 服務（VANILLA）時，部分依賴 GMS 的 App 會出錯，可改用 GAPPS 映像。
- 偶爾 Android 開機後沒有網路，重新啟動 add-on 即可。
