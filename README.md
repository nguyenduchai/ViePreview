<div align="center">

<img src="docs/images/app-icon.png" width="128" alt="Biểu tượng ViePreview">

# ViePreview

**Trình xem ảnh native cho macOS — duyệt cả thư mục thật nhanh, so sánh, chỉnh ảnh chụp màn hình và xử lý hàng loạt.**

![Phiên bản](https://img.shields.io/badge/phi%C3%AAn%20b%E1%BA%A3n-0.1%20(build%201)-blue)
![macOS](https://img.shields.io/badge/macOS-26%2B-black?logo=apple)
![Swift](https://img.shields.io/badge/Swift-SwiftUI%20%2B%20AppKit-orange?logo=swift)
![Kiểm thử](https://img.shields.io/badge/ki%E1%BB%83m%20th%E1%BB%AD-26%20PASS-brightgreen)
![Thư viện ngoài](https://img.shields.io/badge/th%C6%B0%20vi%E1%BB%87n%20ngo%C3%A0i-0-brightgreen)
![Ngôn ngữ](https://img.shields.io/badge/giao%20di%E1%BB%87n-Ti%E1%BA%BFng%20Vi%E1%BB%87t-lightgrey)

[**⬇️ Tải ViePreview cho macOS**](https://github.com/nguyenduchai/ViePreview/releases/latest)

<img src="docs/images/viewer.png" width="820" alt="ViePreview đang xem một ảnh, có dải ảnh phía dưới và Inspector bên phải">

</div>

---

## Tải về và cài đặt

1. Tải tệp `ViePreview-<phiên bản>.dmg` tại [Releases](https://github.com/nguyenduchai/ViePreview/releases/latest).
2. Mở DMG, kéo **ViePreview** vào thư mục **Applications**.
3. Mở ViePreview lần đầu. Vì ứng dụng được ký ad-hoc và chưa notarize với Apple, macOS sẽ báo không xác minh được nhà phát triển. Bấm **Xong**, rồi vào **Cài đặt hệ thống → Quyền riêng tư & Bảo mật**, cuộn xuống và bấm **Vẫn mở** cạnh dòng ViePreview. Từ lần sau ứng dụng mở bình thường.

   Hoặc gỡ cờ cách ly bằng Terminal:

   ```bash
   xattr -dr com.apple.quarantine /Applications/ViePreview.app
   ```

4. Đặt làm trình xem ảnh mặc định (tùy chọn): **ViePreview → Cài đặt… → Chung → Trình xem mặc định**.

> [!NOTE]
> Bản phát hành chạy trên **macOS 26 trở lên**, cả Mac **Apple Silicon và Intel**. Mỗi bản phát hành có kèm tệp `.sha256` để đối chiếu.

## Giới thiệu

ViePreview lấy cảm hứng từ Preview của macOS nhưng tập trung vào việc làm với **nhiều ảnh cùng lúc**: mở cả thư mục, lướt bằng phím mũi tên, so sánh vài tấm cạnh nhau, chỉnh nhanh một ảnh chụp màn hình rồi xuất hàng loạt theo preset.

Ứng dụng viết hoàn toàn bằng Swift, chỉ dùng framework của Apple (ImageIO, Core Image, Vision, VisionKit, AppKit, SwiftUI, App Intents) và ưu tiên tốc độ duyệt thư mục. Phạm vi: **chỉ ảnh**, không đọc PDF; không có AI, bộ lọc hay chấm sao.

<table>
  <tr>
    <td width="50%"><img src="docs/images/browser.png" alt="Lưới thumbnail của một thư mục ảnh"></td>
    <td width="50%"><img src="docs/images/compare.png" alt="So sánh hai ảnh cạnh nhau với zoom đồng bộ"></td>
  </tr>
  <tr>
    <td align="center"><sub>Lưới thumbnail của cả thư mục</sub></td>
    <td align="center"><sub>So sánh ảnh, zoom và vị trí đồng bộ</sub></td>
  </tr>
</table>

## Tính năng chính

| | Tính năng | Mô tả |
|---|---|---|
| 📂 | **Duyệt thư mục** | Mở ảnh hoặc thư mục bằng ⌘O, kéo thả hay *Mở bằng* từ Finder; lưới thumbnail ⇄ xem từng ảnh bằng Space; tùy chọn gồm cả thư mục con |
| 🎞️ | **Dải ảnh & điều hướng** | Filmstrip phía dưới, ← → / Home / End để lướt; giữ mức zoom và vị trí khi chuyển ảnh |
| ↕️ | **Sắp xếp & tự cập nhật** | Theo tên, ngày sửa, ngày tạo, dung lượng, định dạng; tự làm mới khi thư mục thay đổi trên đĩa |
| ℹ️ | **Inspector** | Histogram, thông tin tệp, kích thước, hồ sơ màu, EXIF máy ảnh và GPS |
| 🔤 | **Live Text & OCR** | Bôi đen chữ ngay trên ảnh; ⇧⌘C sao chép toàn bộ chữ nhận dạng được |
| 🔍 | **So sánh 2–4 ảnh** | Đặt cạnh nhau, đồng bộ zoom và vị trí giữa các khung |
| 🗑️ | **Xóa an toàn** | ⌘⌫ chuyển vào Thùng rác, ⌘Z để khôi phục ngay |
| ✏️ | **Chỉnh ảnh chụp màn hình** | Cắt, xoay, lật; mũi tên, khung chữ nhật, elip, bút đánh dấu, chữ, số thứ tự; làm mờ và pixelate để che thông tin |
| 💾 | **Lưu linh hoạt** | ⌘S lưu đè, ⇧⌘S lưu bản sao; chọn chất lượng, giữ hoặc bỏ metadata gốc |
| 📦 | **Xuất hàng loạt** | Đổi cỡ, đổi định dạng, nén, xóa metadata hoặc chỉ xóa GPS, thêm watermark; ước tính dung lượng trước khi xuất; lưu thành preset |
| 🏷️ | **Đổi tên hàng loạt** | Theo mẫu `{ten}`, `{so:3}`, `{ngay}`, `{gio}`, `{rong}`, `{cao}`; xem trước và hoàn tác được |
| ⚡ | **Phím tắt (Shortcuts)** | Hành động “Xuất ảnh theo preset”; bật *Dùng làm Thao tác nhanh* để có trong menu chuột phải của Finder |

## Định dạng hỗ trợ

| | Định dạng | Ghi chú |
|---|---|---|
| **Mở / xem** | JPEG, PNG, HEIC, TIFF, GIF, WebP, BMP, AVIF, JPEG XL, RAW máy ảnh — mọi định dạng ImageIO của macOS đọc được | Giải mã nền, cache thumbnail và ảnh gốc trong RAM |
| **Lưu sau khi chỉnh** | JPEG, PNG, HEIC, TIFF | PNG/TIFF luôn không mất chất lượng; RAW, GIF, WebP luôn lưu thành bản sao |
| **Xuất hàng loạt** | PNG, JPEG, HEIC, TIFF hoặc “giữ gốc” | “Giữ gốc” với RAW ra JPEG, với GIF/WebP ra PNG |

Preset có sẵn:

- Web · cạnh dài 1600px · JPEG 80%
- Gửi nhanh · 1080px · JPEG 75%
- Giữ cỡ · HEIC 85% (tiết kiệm dung lượng)
- PNG · xóa toàn bộ metadata

## Hạn chế đã biết

- Trình chỉnh sửa chưa phóng to/thu nhỏ được và chú thích chưa có tay nắm để đổi kích thước.
- Chữ chú thích luôn đứng thẳng khi xoay ảnh.
- Lưu sau khi chỉnh sửa đưa ảnh 16-bit về 8-bit.
- Chưa kéo ảnh từ ViePreview thả sang ứng dụng khác.
- App Intent “Xuất ảnh theo preset” mới kiểm tra phần khai báo, chưa chạy thử trong app Phím tắt.

## Phím tắt

| Phím | Chức năng | Phím | Chức năng |
|---|---|---|---|
| `←` `→` | Ảnh trước / sau | `⌘=` `⌘-` | Phóng to / thu nhỏ |
| `Home` `End` | Ảnh đầu / cuối | `⌘0` | Kích thước thật |
| `Space` | Lưới ⇄ từng ảnh | `⌘9` | Vừa cửa sổ |
| `Return` | Mở ảnh đang chọn | `⌘I` | Inspector |
| `Esc` | Quay lại / thoát chỉnh sửa | `⇧⌘T` | Bật/tắt Live Text |
| `C` | So sánh | `⇧⌘C` | Sao chép chữ (OCR) |
| `⌘E` | Chỉnh sửa | `⇧⌘R` | Hiện trong Finder |
| `⌘L` `⌘R` | Xoay trái / phải (khi sửa) | `⌘⌫` | Chuyển vào Thùng rác |
| `⌥⌘E` | Xuất hàng loạt | `⌥⌘R` | Đổi tên hàng loạt |

## Build từ mã nguồn

### Yêu cầu

- macOS 26 trở lên
- Xcode bản hỗ trợ macOS 26 SDK
- Không cần thư viện hay công cụ ngoài

### Build

Mở `ViePreview.xcodeproj` và chọn scheme **ViePreview**, hoặc build Release bằng dòng lệnh:

```bash
xcodebuild -project ViePreview.xcodeproj -scheme ViePreview -configuration Release -derivedDataPath build/DerivedData CODE_SIGNING_ALLOWED=NO build
```

Để chạy bản build trên máy, ký cục bộ bằng `codesign --force --sign - build/DerivedData/Build/Products/Release/ViePreview.app`, hoặc chọn signing team của bạn trong Xcode.

## Kiểm thử

Phần lõi `ViePreviewCore` đạt **26/26 ca tự động** (Swift Testing):

| Bộ kiểm thử | Số ca | Nội dung |
|---|---:|---|
| `ViePreviewCoreTests` | 17 | Quét & sắp xếp tự nhiên, thumbnail, hướng ảnh, cache, khôi phục từ Thùng rác, chú thích & xoay/cắt, làm mờ, định dạng xuất, OCR, EXIF/GPS, histogram |
| `BatchTests` | 9 | Mẫu đổi tên, đổi cỡ, preset, chuyển định dạng, chính sách metadata, nền trắng cho JPEG, watermark, tên không trùng, đổi tên khi trùng/hoán đổi |

```bash
swift test --package-path Packages/ViePreviewCore
```

## Cấu trúc dự án

```text
ViePreview/
├── ViePreview/                   Mã nguồn ứng dụng (SwiftUI + AppKit)
│   ├── App/                      Điểm vào, menu và phím tắt
│   ├── Browser/                  Lưới thumbnail
│   ├── Viewer/                   Khung xem ảnh, zoom, Live Text
│   ├── Compare/                  Màn so sánh 2–4 ảnh
│   ├── Editor/                   Trình chỉnh sửa, lưu và lưu bản sao
│   ├── Batch/                    Xuất / đổi tên hàng loạt
│   ├── Inspector/                Histogram, thông tin tệp, EXIF, GPS
│   ├── Intents/                  App Intent “Xuất ảnh theo preset”
│   ├── Settings/                 Cài đặt
│   ├── Models/, Views/           Trạng thái và view dùng chung
│   └── AppIcon.icon              Biểu tượng (Icon Composer)
├── Packages/ViePreviewCore/      Swift Package lõi kèm test
│   └── Sources/ViePreviewCore/   Giải mã, cache, metadata, quét & theo dõi thư mục,
│                                 chú thích, xuất ảnh, batch, Thùng rác
├── Config/Info.plist             Đăng ký loại tệp (ảnh, thư mục)
├── scripts/ship.sh               Chốt build: tăng phiên bản → Release DMG → cài /Applications
├── scripts/release.sh            Build → ký → DMG → notarize → GitHub Release
├── scripts/install.sh            Cài vào /Applications, xoá mọi bản cũ
├── scripts/auto-push.sh          Tự commit + đẩy thay đổi lên GitHub
├── docs/images/                  Hình minh họa cho README
└── ViePreview.xcodeproj
```

## Phát hành

### Chốt build (một lệnh)

```bash
scripts/ship.sh
```

Lệnh này đẩy mọi thay đổi còn dở lên GitHub, tăng phiên bản (`0.1` → `0.1.1` → `0.1.2`…, build number +1), đăng DMG mới lên GitHub Release `v<phiên bản>`, rồi cài app vào `/Applications` — xoá mọi bản ViePreview cũ và các bản build còn sót, đăng ký lại LaunchServices để chỉ còn đúng một bản. Dùng `scripts/ship.sh 0.2` để đặt phiên bản cụ thể, hoặc `--no-bump` để giữ phiên bản và ghi đè DMG của release hiện tại.

### Tự động đẩy lên GitHub

- Cuối mỗi lượt làm việc của Claude Code, hook `Stop` trong `.claude/settings.json` chạy `scripts/auto-push.sh`: commit mọi thay đổi còn lại và `git push`.
- Commit từ Xcode hay Terminal được đẩy ngay nhờ hook `.githooks/post-commit`. Sau khi clone, bật một lần: `git config core.hooksPath .githooks`.

### Chỉ đóng gói DMG

Đóng gói DMG và phát hành lên GitHub bằng một lệnh. Script build universal (Apple Silicon + Intel), kiểm tra chữ ký, tạo DMG kèm lối tắt Applications và SHA-256, rồi gắn tag `v<phiên bản>` và tạo Release có hướng dẫn mở lần đầu:

```bash
scripts/release.sh --publish --allow-unnotarized
```

Bỏ `--publish` để chỉ tạo DMG trong `build/release/`. Cần commit và đẩy mã nguồn trước khi phát hành.

> [!TIP]
> Khi máy có chứng chỉ **Developer ID Application** và hồ sơ notarize (`xcrun notarytool store-credentials ViePreview …`), script tự ký bằng Developer ID, notarize và staple — người tải về mở được ngay, không cần bước *Vẫn mở*. Lúc đó chỉ cần `scripts/release.sh --publish`.

## Lịch sử phiên bản

| Phiên bản | Ngày | Nội dung chính |
|---|---|---|
| **0.1 (build 1)** | 02/12/2026 | Bản phát hành đầu tiên trên GitHub: DMG universal, script phát hành |
| Giai đoạn 4 | 25–26/11/2026 | Xuất hàng loạt với preset, ước tính dung lượng, watermark; đổi tên hàng loạt có hoàn tác; App Intent cho Phím tắt |
| Giai đoạn 3 | 25–26/11/2026 | Trình chỉnh sửa ảnh chụp màn hình: cắt, chú thích, làm mờ/pixelate, Live Text, OCR |
| Giai đoạn 2 | 25–26/11/2026 | So sánh 2–4 ảnh với zoom đồng bộ; xóa vào Thùng rác có hoàn tác |
| Giai đoạn 1 | 25/11/2026 | Trình duyệt thư mục: lưới thumbnail, xem từng ảnh, dải ảnh, Inspector |
