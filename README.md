# VTX Quick

EdgeTX + ELRS 環境で VTX チャンネルをスイッチ一発で切り替える Lua スクリプト集。

---

## ファイル構成

| ファイル | 配置場所 | 用途 |
|----------|----------|------|
| `VTXQuick.lua` | `/SCRIPTS/TOOLS/` | タッチ UI ツール（Tools メニュー）バンド・チャンネル・出力をまとめて変更 |
| `VTX_R2.lua` | `/SCRIPTS/FUNCTIONS/` | スイッチ割り当て用　Race 2ch　5695 MHz |
| `VTX_R3.lua` | `/SCRIPTS/FUNCTIONS/` | スイッチ割り当て用　Race 3ch　5732 MHz |
| `VTX_R4.lua` | `/SCRIPTS/FUNCTIONS/` | スイッチ割り当て用　Race 4ch　5769 MHz |
| `VTX_R5.lua` | `/SCRIPTS/FUNCTIONS/` | スイッチ割り当て用　Race 5ch　5806 MHz |
| `VTX_E1.lua` | `/SCRIPTS/FUNCTIONS/` | スイッチ割り当て用　Europ 1ch　5705 MHz |
| `VTX_F1.lua` | `/SCRIPTS/FUNCTIONS/` | スイッチ割り当て用　FatShark 1ch　5740 MHz |
| `VTX_F4.lua` | `/SCRIPTS/FUNCTIONS/` | スイッチ割り当て用　FatShark 4ch　5800 MHz |

---

## インストール

SD カードの以下のパスにコピーしてください。

```
/SCRIPTS/TOOLS/VTXQuick.lua
/SCRIPTS/FUNCTIONS/VTX_R2.lua
/SCRIPTS/FUNCTIONS/VTX_R3.lua
/SCRIPTS/FUNCTIONS/VTX_R4.lua
/SCRIPTS/FUNCTIONS/VTX_R5.lua
/SCRIPTS/FUNCTIONS/VTX_E1.lua
/SCRIPTS/FUNCTIONS/VTX_F1.lua
/SCRIPTS/FUNCTIONS/VTX_F4.lua
```

---

## TX15MAX 設定方法

### スイッチスクリプト（VTX_Rxx / VTX_Exx / VTX_Fxx）

1. **MDL → スペシャルファンクション** を開く
2. 使用したいスロットに以下を設定する

| 項目 | 設定値 |
|------|--------|
| スイッチ | 使用するスイッチ・方向を選択 |
| スクリプト | 対応する VTX_Xxx を選択 |
| **実行モード** | **`1x`** |

> **実行モードは `1x` を推奨します。**（`On` でも動作します。どちらでもスイッチ 1 回の操作で書き込みは 1 回だけです）

#### 設定例

| スロット | スイッチ | スクリプト | チャンネル |
|----------|----------|-----------|------------|
| SF1 | SA↓ | VTX_R2 | Race 2　5695 MHz |
| SF2 | SA↑ | VTX_R3 | Race 3　5732 MHz |
| SF3 | SB↓ | VTX_R4 | Race 4　5769 MHz |
| SF4 | SB↑ | VTX_R5 | Race 5　5806 MHz |

### タッチ UI ツール（VTXQuick）

1. **Tools メニュー** から `VTXQuick` を起動
2. タッチでバンド・チャンネル・出力を自由に変更

---

## 動作の仕組み

### スイッチスクリプトの動作フロー

全 VTX_xx スクリプトは **1 つの通信エンジンを共有** します。
（ELRS からの応答キューは全スクリプト共通なので、各スクリプトが別々に通信すると応答を奪い合い、
 動かない・違うチャンネルになる原因になるため）

```
プロポ起動
  └─ 通信エンジン：ELRS モジュールを探し（見つかるまで再試行）、VTX 設定項目を読み込む

スイッチ操作
  └─ 「このチャンネルにして」という要求を登録
       ├─ 準備完了なら       → すぐに Band → Channel → Send VTx を書き込み
       └─ 読み込み中・書き込み中なら → 終わり次第実行（最後に押したスイッチが優先）

書き込みの確実性（ELRS 3.x の仕様に合わせた手順）
  ├─ Band → Channel を書き込み（ELRS はこの 2 項目の書き込みに応答を返さない）
  ├─ Band / Channel を読み戻して値を確認（違っていれば書き込みからやり直し）
  ├─ 確認できてから Send VTx を 1 回だけ実行（応答がなければ再送）
  └─ 送信バッファが空いていなければ再送
```

---

## 動作環境

- EdgeTX 2.11 以上
- ELRS TX モジュール（CRSF 接続）
- RadioMaster TX15 MAX（他の EdgeTX 対応機でも動作可）

---

## License

MIT
