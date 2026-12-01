<div align="center">

# 🖼️ ViePreview

**Trình xem ảnh native cho macOS — nhanh như Preview, tiện hơn cho người làm việc với nhiều ảnh.**

![macOS](https://img.shields.io/badge/macOS-26%2B-black?logo=apple)
![Swift](https://img.shields.io/badge/Swift-6-F05138?logo=swift&logoColor=white)
![SwiftUI](https://img.shields.io/badge/UI-SwiftUI%20%2B%20AppKit-0A84FF)
![Dependencies](https://img.shields.io/badge/dependencies-0-brightgreen)

Duyệt cả thư mục ảnh · So sánh 2–4 ảnh · Chỉnh sửa ảnh chụp màn hình · Xử lý hàng loạt

</div>

---

## 📥 Tải về

Tải file **`ViePreview-x.y.dmg`** ở trang [Releases](../../releases/latest), mở ra rồi kéo **ViePreview** vào **Applications**. Yêu cầu macOS 26 trở lên.

---

## ✨ Tính năng

### 📂 Duyệt thư mục
- Mở ảnh hoặc thư mục bằng **⌘O**, kéo thả, hoặc *Mở bằng* từ Finder.
- Lưới thumbnail ⇄ xem từng ảnh bằng **Space**, kèm dải ảnh (filmstrip) phía dưới.
- Sắp xếp theo tên, ngày sửa, ngày tạo, dung lượng, loại tệp, tùy chọn bao gồm thư mục con.
- Tự cập nhật khi thư mục thay đổi trên đĩa.
- Inspector (**⌘I**): histogram, thông tin tệp, kích thước, EXIF, GPS.
- **Live Text** — bôi đen chữ ngay trên ảnh; **⇧⌘C** sao chép toàn bộ chữ (OCR).
- **⌘⌫** chuyển vào Thùng rác, **⌘Z** để khôi phục.

### 🔍 So sánh
- Bấm **C** để so sánh 2–4 ảnh cạnh nhau.
- Đồng bộ zoom và vị trí giữa các khung.

### ✏️ Chỉnh sửa ảnh (⌘E)
| Công cụ | |
|---|---|
| ✂️ Cắt, xoay, lật | 🔢 Số thứ tự (bước 1, 2, 3…) |
| ➡️ Mũi tên | 🖍️ Bút đánh dấu |
| ⬜ Khung chữ nhật / ⭕ elip | 🔤 Chữ |
| 🌫️ Làm mờ | 🟦 Pixelate (che thông tin) |

- **⌘S** lưu đè, **⇧⌘S** lưu bản sao. Có thể giữ hoặc bỏ metadata gốc khi lưu.
- PNG/TIFF luôn lưu không mất chất lượng; RAW, GIF, WebP luôn lưu thành bản sao.

### 📦 Xử lý hàng loạt
- **Xuất hàng loạt (⌥⌘E)** — đổi cỡ (cạnh dài / rộng / cao / %), đổi định dạng (PNG, JPEG, HEIC, TIFF), nén, xóa metadata hoặc chỉ xóa vị trí GPS, thêm watermark. Ước tính dung lượng trước khi xuất.
- **Preset** có sẵn và tự tạo:
  - Web · cạnh dài 1600px · JPEG 80%
  - Gửi nhanh · 1080px · JPEG 75%
  - Giữ cỡ · HEIC 85%
  - PNG · xóa toàn bộ metadata
- **Đổi tên hàng loạt (⌥⌘R)** theo mẫu, xem trước và hoàn tác được:

  | Mẫu | Ý nghĩa |
  |---|---|
  | `{ten}` | tên gốc |
  | `{so}` · `{so:3}` | số thứ tự · đệm 3 chữ số |
  | `{ngay}` · `{gio}` | ngày / giờ chụp |
  | `{rong}` · `{cao}` | kích thước (px) |

### ⚡ Phím tắt (Shortcuts)
Hành động **“Xuất ảnh theo preset”** dùng được trong app Phím tắt. Bật *Dùng làm Thao tác nhanh* để có ngay trong menu chuột phải của Finder.

---

## ⌨️ Phím tắt

| Phím | Chức năng | Phím | Chức năng |
|---|---|---|---|
| `←` `→` | Ảnh trước / sau | `⌘=` `⌘-` | Phóng to / thu nhỏ |
| `Home` `End` | Ảnh đầu / cuối | `⌘0` | Kích thước thật |
| `Space` | Lưới ⇄ từng ảnh | `⌘9` | Vừa cửa sổ |
| `Return` | Mở ảnh đang chọn | `⌘I` | Inspector |
| `Esc` | Quay lại / thoát sửa | `⇧⌘T` | Bật/tắt Live Text |
| `C` | So sánh | `⇧⌘C` | Sao chép chữ (OCR) |
| `⌘E` | Chỉnh sửa | `⇧⌘R` | Hiện trong Finder |
| `⌘L` `⌘R` | Xoay trái / phải (khi sửa) | `⌘⌫` | Chuyển vào Thùng rác |

---

## 🚀 Build & chạy

**Yêu cầu:** macOS 26+, Xcode 26+.

```bash
open ViePreview.xcodeproj
```

Chọn scheme **ViePreview** → **⌘R**. Hoặc build bằng dòng lệnh:

```bash
xcodebuild -project ViePreview.xcodeproj -scheme ViePreview -configuration Release build
```

Chạy unit test của phần lõi:

```bash
swift test --package-path Packages/ViePreviewCore
```

Đóng gói DMG để phát hành (ký số, notarize, đăng GitHub Release):

```bash
scripts/release.sh            # chỉ tạo build/release/ViePreview-<version>.dmg
scripts/release.sh --publish  # tạo và đăng lên GitHub Release v<version>
```

Muốn người khác mở được ngay mà không bị Gatekeeper chặn, máy cần có chứng chỉ **Developer ID Application** và hồ sơ notarize (`xcrun notarytool store-credentials ViePreview …`). Chi tiết ở đầu [scripts/release.sh](scripts/release.sh).

> Muốn đặt ViePreview làm trình xem mặc định: **Cài đặt (⌘,) → Chung → Trình xem mặc định**, hoặc Finder → *Lấy thông tin* → *Mở bằng*.

---

## 🗂️ Cấu trúc dự án

```
ViePreview/
├── ViePreview/                 # App (SwiftUI + AppKit)
│   ├── App/                    # Entry point, menu & phím tắt
│   ├── Browser/                # Lưới thumbnail
│   ├── Viewer/                 # Khung xem ảnh, zoom, Live Text
│   ├── Compare/                # Màn so sánh
│   ├── Editor/                 # Trình chỉnh sửa & lưu
│   ├── Batch/                  # Xuất / đổi tên hàng loạt
│   ├── Inspector/              # Thông tin ảnh, histogram
│   ├── Intents/                # App Intents cho Phím tắt
│   ├── Settings/               # Cài đặt
│   ├── Models/  Views/         # State & view dùng chung
│   └── AppIcon.icon            # Icon (Icon Composer)
├── Packages/ViePreviewCore/    # Swift Package: giải mã, cache, metadata,
│                               # quét thư mục, xuất ảnh, batch — kèm test
├── Config/Info.plist           # Đăng ký loại tệp (ảnh, thư mục)
├── scripts/release.sh          # Build → ký → DMG → notarize → GitHub Release
└── ViePreview.xcodeproj
```

Toàn bộ dùng framework của Apple — **ImageIO, Core Image, Vision, VisionKit, AppKit, SwiftUI, App Intents** — không có thư viện bên thứ ba.

---

<div align="center">
<sub>Dự án cá nhân · Made with ❤️ in Swift</sub>
</div>
