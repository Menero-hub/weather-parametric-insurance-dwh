# Hướng dẫn kết nối Power BI Desktop & Excel PivotTable vào `PJICO_DWH` (Nhóm N02)

> **Nguyên tắc bắt buộc (Mục 2 & Mục 10 đề bài):** Power BI Desktop và Excel **chỉ kết nối đọc từ 8 View trong schema `mart`**, không đọc trực tiếp bảng `core.*` hay tệp trong `C:\staging`.

## 1. Kết nối Power BI Desktop vào SQL Server Express
1. Mở **Power BI Desktop** → chọn **Get Data → SQL Server**.
2. Nhập thông tin kết nối:
   - **Server:** `localhost\SQLEXPRESS` (hoặc tên instance trên máy).
   - **Database:** `PJICO_DWH`.
   - **Data Connectivity mode:** `Import` (khuyến nghị) hoặc `DirectQuery`.
3. Trong cửa sổ **Navigator**, chỉ tích chọn đúng **8 View trong schema `mart`**:
   - `mart.vw_ChiTra`
   - `mart.vw_MuaLon`
   - `mart.vw_DotNangNong`
   - `mart.vw_SoSanhNguon`
   - `mart.vw_ThongKeNam`
   - `mart.vw_BatThuongThang`
   - `mart.vw_ChatLuongDuLieu`
   - `mart.vw_ThoiTietHienTai`
4. Nhấn **Load**. Tạo 2 Slicer dùng chung cho toàn bộ các trang:
   - **Điểm quan trắc (`MaDiem`):** `N02-01` (Hải Phòng – Lê Chân), `N02-02` (Hải Dương), `N02-03` (Thái Bình), `N02-04` (Nam Định).
   - **Năm (`Nam`):** `2021` → `2026`.

## 2. Thiết kế 6 trang Dashboard (tương ứng Mục 2 đề bài)
| Trang | Biểu đồ / Bảng | View nguồn | Cột sử dụng |
| :--- | :--- | :--- | :--- |
| **1. Tổng quan (KPI)** | 4 Card KPI (Tổng tiền đã chi, Số sự kiện chi trả, Ngày mưa cần thẩm định, Số đợt nắng nóng) | `vw_ChiTra`, `vw_MuaLon`, `vw_DotNangNong` | `SoTienChiTra_VND`, `MaSuKien`, `TrangThaiDoiSoat`, `TuNgay` |
| **2. Bồi thường** | Stacked Column Chart (Tiền chi theo `Nam` & `SanPham`); Table danh sách sự kiện có `TyLe_pct`, `SoTienChiTra_VND`, `LuyKeNam_VND`, `TrangThai` | `vw_ChiTra` | `Nam`, `SanPham`, `SoHopDong`, `TuNgay`, `DenNgay`, `GiaTriXacNhan`, `TyLe_pct`, `SoTienBaoHiem_VND`, `SoTienChiTra_VND`, `LuyKeNam_VND`, `TrangThai` |
| **3. Mưa lớn & Đối soát** | Scatter Chart (X = `Mua_OM_mm`, Y = `Mua_NP_mm`, Legend = `TrangThaiDoiSoat`), thêm 2 Constant Line tại `100 mm` | `vw_MuaLon` | `Ngay`, `MaDiem`, `Mua_OM_mm`, `Mua_NP_mm`, `LuongMuaXacNhan_mm`, `TrangThaiDoiSoat` |
| **4. Nắng nóng** | Matrix lịch Tmax + Table các đợt nắng nóng gay gắt | `vw_DotNangNong` | `MaDiem`, `TuNgay`, `DenNgay`, `SoNgay`, `TmaxCaoNhat_C`, `NguonNhietDo`, `MucChiTra`, `TrangThai` |
| **5. Định phí** | Table thống kê năm (drill-across) + Clustered Column Chart chênh lệch tháng 2026 so với TB 2021–2025 | `vw_ThongKeNam`, `vw_BatThuongThang` | `Nam`, `NgayMuaTo`, `NgayMuaRatTo`, `NgayNangNong`, `NgayGayGat`, `TongTienChiTra_VND`, `ChenhLechTmax_C`, `ChenhLechMua_mm` |
| **6. Giám sát dữ liệu** | Matrix độ đầy đủ theo tháng, Line Chart nhiệt độ 3 nguồn theo giờ, Table độ trễ & số dòng chèn/cập nhật/bỏ qua của từng lô ETL | `vw_ChatLuongDuLieu`, `vw_SoSanhNguon`, `vw_ThoiTietHienTai` | `NamThang`, `MaNguon`, `TyLeDayDu_pct`, `DoTreHienTai_Gio`, `LoMoiNhat_Chen`, `LoMoiNhat_CapNhat`, `Temp_OM_C`, `Temp_METAR_C`, `Temp_NP_C` |

## 3. Chứng minh thao tác OLAP trên Excel PivotTable (Ma trận #10 & Mục 10.6)
1. Mở **Microsoft Excel** → tab **Data → Get Data → From Database → From SQL Server Database**.
2. Kết nối tới `localhost\SQLEXPRESS`, CSDL `PJICO_DWH`, chọn View `mart.vw_MuaLon` (hoặc `mart.vw_ChatLuongDuLieu`) → **Load To… → PivotTable Report**.
3. Thực hiện đủ 3 thao tác OLAP và chụp ảnh đưa vào báo cáo:
   - **Slice:** Kéo `MaDiem` vào vùng **Filters**, lọc riêng `N02-01` (Hải Phòng – Lê Chân).
   - **Dice:** Kéo `MaDiem` vào **Columns** (chọn `N02-01` và `N02-02`) và `TrangThaiDoiSoat` vào **Filters** (chọn `Kích hoạt`, `Cần thẩm định`).
   - **Drill-down (Năm → Tháng → Ngày):** Kéo lần lượt `Nam` → `NamThang` → `Ngay` vào vùng **Rows**, kéo `Mua_OM_mm` (Sum) và `Mua_NP_mm` (Sum) vào **Values**, sau đó nhấn dấu `+` để mở rộng từ `2024` → `2024-09` → `2024-09-07` (bão Yagi).

## 4. Kiểm chứng TC01 trên Dashboard
1. Ghi lại 4 chỉ số KPI và bảng sự kiện trên Dashboard.
2. Chạy lại `J_MAIN.kjb` trên Pentaho (hoặc `07_kiemthu.sql`).
3. Nhấn **Refresh** trên Power BI / Excel → toàn bộ số liệu giữ nguyên 100%, chứng minh tính idempotent.

## 5. Tệp Dashboard Excel & Bản Dashboard tương tác HTML đi kèm
- **Tệp Excel Dashboard & PivotTable OLAP:** [PJICO_N02_Dashboard.xlsx](./PJICO_N02_Dashboard.xlsx) — chứa dữ liệu kết xuất từ 8 View `mart.*` của `PJICO_DWH`, các biểu đồ BI tương tác theo `MaDiem`/`Nam` và sheet `07_OLAP_PivotTable` thực hiện sẵn **Slice, Dice, Drill-down (`Năm → Tháng → Ngày`)**.
- **Bản Dashboard tương tác HTML:** [PJICO_N02_Dashboard.html](./PJICO_N02_Dashboard.html) — mô phỏng đầy đủ 6 phần báo cáo cho 4 điểm của Nhóm N02 (có thể mở trực tiếp trên Edge/Chrome mà không cần cài thêm phần mềm).
