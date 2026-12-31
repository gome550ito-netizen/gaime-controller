# G’AIM’E ハードウェア調査記録

## 1. 調査対象

Tassei Denki製 USBガンコントローラー G’AIM’E

## 2. USBデバイス情報

macOSにUSB接続し、`hidutil list` で確認した情報。

| 項目 | 値 |
|---|---|
| デバイス名 | GAIME v1 |
| Vendor ID | `0x2e2c` |
| Product ID | `0x0631` |
| Transport | USB |

## 3. 確認されたHID情報

`hidutil list` の出力から、以下のUsage PageとUsageを確認した。

| Usage Page | Usage | 内容 |
|---|---|---|
| `0x0D` | `0x04` | Touch Screen |
| `0x01` | `0x06` | Generic Desktop / Keyboard（Usage値からの標準上の名称。実際の役割は未確定） |
| `0xFF00` | `0x01` | Vendor-defined |

※ Usage PageとUsageは確認できたHID情報。`0x01 / 0x06` はHID Usage Tables上ではKeyboardを表すため、以前の「Mouse」という記録は不正確だった。実機でマウスポインタ移動とクリックが確認されている事実はあるが、どのインターフェースが担うかは未確定。

### 3.1 IOHIDManagerによる要素列挙（2026/12/31）

Vendor ID `0x2e2c` / Product ID `0x0631` で絞り込み、デバイスをオープンせずに `IOHIDManagerCopyDevices` と `IOHIDDeviceCopyMatchingElements` で確認した。

| Primary Usage Page / Usage | 要素数 | 観測した要素情報 | 現時点の判断 |
|---|---:|---|---|
| `0xFF00 / 0x01` | 5 | Usage `0x01` の入力・出力要素（各512 bit × 64 count、Report ID 0）など | Vendor-defined。具体的なデータ形式・用途は不明 |
| `0x0D / 0x04` | 11 | Generic Desktop Usage `0x30` / `0x31`、Report ID 1、各16 bit、論理範囲0〜65536。Digitizers Usage `0x42` / `0x32` の1 bit要素も確認 | 座標・Digitizers関連要素がある。実際の用途やイベントとの対応は未検証 |
| `0x01 / 0x06` | 取得不可 | `IOHIDDeviceCopyMatchingElements` が要素を返さなかった | KeyboardというUsage値と実際のマウス動作の関係は未解明 |

列挙処理は要素プロパティを読み取るだけで、入力レポートの受信や入力抑止は行っていない。要素の存在だけでは、照準やトリガーとの対応は判断できない。

## 4. 実機で確認した動作

iMacにG’AIM’EをUSB-Cで直接接続して確認した。

### 4.1 マウスとしての動作

- 接続するとmacOSがマウスのような入力デバイスとして認識する。
- 銃口を画面に向けるとマウスポインタが動き始める。
- ポインタが細かく振動するような動きになる。
- トリガーを引くとマウスクリックとして動作することを確認した。

### 4.2 画面外に向けた場合

- 銃口を画面外に向ける。
- しばらくするとマウスポインタの振動が止まる。
- 通常のトラックパッド操作ができる状態に戻る。
- 再び画面に銃口を向けると、マウス入力が再開する。

画面外に向けてから入力が停止するまでの時間や、内部的な動作条件は未調査。

## 5. macOS側の確認

### 5.1 接続確認

`hidutil list` により、G’AIM’EのHIDインターフェースが複数確認できた。

### 5.2 USB情報の取得

`system_profiler SPUSBDataType` を実行したが、期待したUSBデバイス情報は表示されなかった。

原因は未調査。

## 6. 現時点での考察

- G’AIM’EはmacOS上でUSB HIDデバイスとして認識されている。
- マウス入力として動作するインターフェースが存在すると考えられる。
- トリガー操作がマウスクリックとして認識されている可能性が高い。
- Touch ScreenおよびVendor-definedのインターフェースについては、用途を特定できていない。

これらの考察は、今後のHIDイベント調査によって検証する必要がある。

## 7. 今後の調査項目

- HIDインターフェースごとの詳細情報取得
- 各インターフェースの入力レポート調査
- 照準移動時の入力イベント調査
- トリガー操作時の入力イベント調査
- 座標情報の形式と範囲の確認
- HIDデバイスの排他的確保が可能か確認
- 入力を抑止した場合のトラックパッドへの影響確認

## 8. 調査上の注意

実機で確認した事実と、技術的な推測を区別する。

未確認のHID仕様やOSの挙動を確定事項として扱わない。

G’AIM’E以外の入力デバイスに影響を与えないことを最優先とする。

