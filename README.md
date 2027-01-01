# BRAVIA Remote

macOS 桌面遙控器，透過 SwiftUI 和 WKWebView 顯示 Home Assistant 的 Sony BRAVIA 遙控器卡片。支援桌面小工具、一般視窗及置頂視窗。

## 建置

使用 Apple Silicon Mac、macOS 14 以上及 Xcode 或 Command Line Tools。

```sh
./build.command
open BRAVIA-Remote.app
```

建置腳本會產生 App 圖示、編譯 Swift 程式並在本機簽章。重新建置前請先結束 App。

## 連線與操作

1. 從選單列的電視圖示或視窗上方齒輪選擇「Home Assistant 網址…」。
2. 輸入完整儀表板網址，或輸入主機網址讓 App 自動加上 `/living-room/0`。按「儲存並連線」，在 App 內登入。
3. 使用方向鍵移動、Return 確認、Esc 返回，空白鍵播放或暫停。

桌面小工具可拖曳 Sony BRAVIA 標題及下方留白，也可按住 ⌥ Option 從任意位置拖曳。移動後會記住位置。如要固定，請在選單列的電視圖示勾選「鎖定位置與大小」。

此 App 依賴既有的 Home Assistant 儀表板。若要只顯示遙控器，需具備符合 [Remote.js](Remote.js) 的 Picture Elements 卡片及按鍵配置。專案未包含伺服器端的儀表板和自動化。

更多細節見 [使用說明](README.txt)。
