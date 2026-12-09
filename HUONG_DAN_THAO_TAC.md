# HƯỚNG DẪN THAO TÁC THỰC HÀNH – IS237 DWH THỜI TIẾT (NHÓM N02)

Tài liệu này hướng dẫn từng bước cụ thể để khởi chạy, kiểm thử, làm dashboard, quay video demo và đóng gói nộp bài thực hành **IS237 – Kho dữ liệu (PJICO Thời tiết – Nhóm N02)** trên máy Windows của bạn.

---

## 0. Thông tin môi trường đã cài sẵn trên máy

| Thành phần | Vị trí / Giá trị |
| :--- | :--- |
| Thư mục dự án | `C:\Users\ADMIN\.gemini\antigravity\scratch\IS237_PJICO_DWH_N02\` |
| Thư mục Persistent Staging | `C:\staging\` |
| SQL Server 2022 Express | Instance `.\SQLEXPRESS` (Named Pipe: `np:\\.\pipe\MSSQL$SQLEXPRESS\sql\query`) |
| Cơ sở dữ liệu | `PJICO_DWH` (gồm 3 schema: `core`, `etl`, `mart`) |
| Công cụ dòng lệnh SQL | `C:\Program Files\SqlCmd\sqlcmd.exe` |
| Pentaho PDI 9.4 CE | `C:\data-integration\` (`Spoon.bat`, `Kitchen.bat`, `Pan.bat`) |
| JDBC Driver SQL Server | `C:\data-integration\lib\mssql-jdbc-12.6.1.jre8.jar` |
| Biến môi trường Pentaho | `C:\Users\ADMIN\.kettle\kettle.properties` |

---

## 1. Kiểm tra dịch vụ SQL Server Express

Mở **PowerShell** và kiểm tra dịch vụ `MSSQL$SQLEXPRESS`:

```powershell
Get-Service MSSQL`$SQLEXPRESS
```

- Nếu `Status` là **`Running`**: sẵn sàng làm việc.
- Nếu `Status` là **`Stopped`**: mở **Windows Services** (`Win + R` → gõ `services.msc`) → tìm **SQL Server (SQLEXPRESS)** → chuột phải chọn **Start**.

---

## 2. Khởi tạo lại (hoặc kiểm tra) cấu trúc `C:\staging`

Nếu chuyển sang máy mới hoặc cần tạo lại cây thư mục staging chuẩn theo Mục 6 đề bài:

```powershell
powershell -ExecutionPolicy Bypass -File "C:\Users\ADMIN\.gemini\antigravity\scratch\IS237_PJICO_DWH_N02\03_pentaho\setup_staging.ps1"
```

Lệnh trên sẽ tự tạo đủ các thư mục `inbox`, `processed`, `duplicate`, `error` cho 6 nhánh (`om`, `awc`, `iem`, `np`, `hopdong`, `danhmuc`) và chép sẵn `locations.csv`, `province_abbr.csv` vào `C:\staging\_config\`.

---

## 3. Triển khai toàn bộ 7 file SQL & chạy kịch bản kiểm thử tự động

Chạy lệnh sau để thực thi lần lượt từ `01_create_db.sql` đến `07_kiemthu.sql` trên `.\SQLEXPRESS`:

```powershell
powershell -ExecutionPolicy Bypass -File "C:\Users\ADMIN\.gemini\antigravity\scratch\IS237_PJICO_DWH_N02\scripts\run_all_sql_and_tests.ps1"
```

- **Kết quả mong đợi:** Cả 7 file chạy không có lỗi; log chi tiết lưu tại `scripts\ketqua_kiemthu_N02.txt`.
- **Chạy thủ công trên SSMS (nếu muốn demo từng bước):** Mở SSMS → kết nối `.\SQLEXPRESS` (Windows Authentication) → mở và nhấn **Execute (F5)** lần lượt `01_create_db.sql` → `02_dim.sql` → `03_fact.sql` → `04_etl.sql` → `05_mart_views.sql` → `06_index.sql` → `07_kiemthu.sql`.

---

## 4. Chạy luồng ETL tải dữ liệu thật từ 5 API & nạp vào `PJICO_DWH`

### Cách A: Chạy nhanh bằng PowerShell (khuyến nghị khi demo trực tiếp)

**Bước 4.1 – ETL① (Tải tệp nguyên bản về `C:\staging\*\inbox\`):**
```powershell
powershell -ExecutionPolicy Bypass -File "C:\Users\ADMIN\.gemini\antigravity\scratch\IS237_PJICO_DWH_N02\scripts\fetch_real_apis_N02.ps1"
```
- Lệnh tự gọi Open-Meteo (4 điểm N02, có nghỉ 1,2 giây giữa các lần gọi), AviationWeather.gov (`VVCI`), IEM (`VVCI`), NASA POWER (4 điểm N02) và `provinces.open-api.vn` (v1 63 tỉnh, v2 34 tỉnh).

**Bước 4.2 – ETL② (Biến đổi, kiểm tra 5 lớp chống trùng, nạp Core & chuyển `processed\`):**
```powershell
powershell -ExecutionPolicy Bypass -File "C:\Users\ADMIN\.gemini\antigravity\scratch\IS237_PJICO_DWH_N02\scripts\load_live_staging_to_dwh.ps1"
```
- Lệnh tự tính SHA-1 ghi `etl.FileLog`, khử trùng METAR (phút 00 > 30, COR > gốc), nạp `FactWeatherHourly` & `FactMetarReport`, tính lại `FactWeatherDaily`, `FactPayoutEvent`, `FactContractCoverage`, cập nhật `etl.Watermark` (chỉ giờ khác NULL) và chuyển tệp sang `processed\yyyyMMdd\`.

### Cách B: Mở và vận hành trên giao diện Pentaho PDI 9.4 CE (Spoon / Kitchen)

1. Mở giao diện Spoon bằng cách nháy đúp `C:\data-integration\Spoon.bat`.
2. Chọn **File → Open**, mở các Job trong thư mục `03_pentaho\`:
   - `J_MAIN.kjb` (Job tổng gọi ETL① rồi ETL②)
   - `J_LOAD_CORE.kjb` (chạy đúng thứ tự Dim trước → Fact sau)
   - `J_EXTRACT_AWC.kjb`, `J_EXTRACT_DAILY.kjb`, `J_EXTRACT_HISTORY.kjb`, `J_EXTRACT_REF.kjb`
3. Chạy qua dòng lệnh `Kitchen.bat` (giống Windows Task Scheduler):
   ```powershell
   & "C:\data-integration\Kitchen.bat" /file:"C:\Users\ADMIN\.gemini\antigravity\scratch\IS237_PJICO_DWH_N02\03_pentaho\J_MAIN.kjb" /level:Basic
   ```
4. **Đăng ký lịch chạy tự động (Windows Task Scheduler):** Mở PowerShell bằng quyền **Run as Administrator**, chạy:
   ```powershell
   powershell -ExecutionPolicy Bypass -File "C:\Users\ADMIN\.gemini\antigravity\scratch\IS237_PJICO_DWH_N02\03_pentaho\setup_scheduler.ps1"
   ```
   Sau đó mở **Task Scheduler** → chụp ảnh 3 tác vụ `PJICO_N02_*` đã tạo để đưa vào báo cáo (Ma trận #44).

---

## 5. Thao tác kiểm chứng các tình huống trọng tâm (TC01, TC02, TC08 & 4 câu lệnh kiểm tra)

### 5.1. Chạy 4 câu lệnh kiểm tra bắt buộc (Mục 9 đề bài)
Chạy lệnh sau trước và sau mỗi kịch bản kiểm thử để chụp ảnh minh chứng:

```powershell
& "C:\Program Files\SqlCmd\sqlcmd.exe" -S "np:\\.\pipe\MSSQL`$SQLEXPRESS\sql\query" -d PJICO_DWH -E -C -Q "
SELECT DateKey, HourKey, LocationKey, SourceKey, COUNT(*) AS SoDong FROM core.FactWeatherHourly GROUP BY DateKey, HourKey, LocationKey, SourceKey HAVING COUNT(*) > 1;
SELECT COUNT(*) AS SoDong, SUM(Precip_mm) AS TongLuongMua, CHECKSUM_AGG(CHECKSUM(DateKey, HourKey, LocationKey, SourceKey, Temperature_C, Humidity_Pct, Precip_mm, WindSpeed_ms)) AS VanTay FROM core.FactWeatherHourly;
SELECT LocationCode FROM core.DimLocation WHERE IsCurrent = 1 GROUP BY LocationCode HAVING COUNT(*) > 1;
SELECT ContractKey, EventType, EventStartDateKey, COUNT(*) AS SoDong FROM core.FactPayoutEvent GROUP BY ContractKey, EventType, EventStartDateKey HAVING COUNT(*) > 1;
"
```
- **Điều kiện ĐẠT:** Câu 1, 3, 4 trả về **0 dòng**; Câu 2 (`SoDong`, `TongLuongMua`, `VanTay`) **giống hệt nhau** trước và sau khi chạy lại ETL.

### 5.2. Thao tác demo TC01 (Chạy lại ngay)
1. Chạy câu lệnh Mục 5.1 → ghi nhận `SoDong`, `TongLuongMua`, `VanTay`.
2. Chạy lại `load_live_staging_to_dwh.ps1` (hoặc `J_MAIN.kjb`).
3. Chạy lại câu lệnh Mục 5.1 → chứng minh `Ins=0`, `Upd=0` và `VanTay` không đổi.

### 5.3. Thao tác demo TC02 (Tệp trùng nội dung đổi tên)
1. Lấy 1 tệp `.json` bất kỳ trong `C:\staging\om\processed\<yyyyMMdd>\`, chép về `C:\staging\om\inbox\` và đổi tên thành `TEST_TRUNG_TC02.json`.
2. Chạy `load_live_staging_to_dwh.ps1`.
3. Kiểm tra: màn hình báo `[DUP] OM TEST_TRUNG_TC02.json -> duplicate\`, tệp nằm trong `C:\staging\om\duplicate\`, bảng `core.FactWeatherHourly` không tăng dòng.

### 5.4. Thao tác demo TC08 (Lỗi giữa chừng & Khôi phục)
- **Cách 1 (trên SQL):** Khối `TEST_TC08_ROLLBACK` trong `07_kiemthu.sql` mở `BEGIN TRAN`, chèn 1 dòng rồi chủ động phát sinh lỗi → `ROLLBACK TRAN`, ghi `etl.BatchLog.Status = 'FAILED'`, dữ liệu Core không bị dở dang.
- **Cách 2 (trực tiếp):** Dừng dịch vụ `SQL Server (SQLEXPRESS)` trong `services.msc` → chạy ETL (ghi lỗi, tệp giữ nguyên ở `inbox\`, `etl.Watermark` không đổi) → bật lại dịch vụ SQL Server → chạy lại ETL → kiểm tra `VanTay` khớp lần chạy sạch.

---

## 6. Thao tác trên Dashboard, Power BI Desktop & Excel PivotTable

### 6.1. Mở Dashboard HTML tương tác (chạy ngay không cần cấu hình)
- Nháy đúp tệp `05_dashboard\PJICO_N02_Dashboard.html` bằng Microsoft Edge hoặc Google Chrome.
- Thử lọc **Điểm quan trắc** (`N02-01` → `N02-04`) và **Năm** (`2021` → `2026`) để xem đủ 6 khu vực KPI, Bồi thường, Mưa lớn, Nắng nóng, Định phí và Giám sát dữ liệu.

### 6.2. Kết nối Excel PivotTable (Chứng minh OLAP Slice / Dice / Drill-down – Ma trận #10)
1. Mở **Microsoft Excel** → chọn tab **Data → Get Data → From Database → From SQL Server Database**.
2. Điền **Server:** `.\SQLEXPRESS`, **Database:** `PJICO_DWH` → chọn **Windows Authentication** → **Connect**.
3. Chỉ tích chọn View trong schema `mart` (ví dụ `mart.vw_MuaLon` và `mart.vw_ChiTra`) → chọn **Load To… → PivotTable Report**.
4. Thực hiện 3 thao tác và chụp ảnh:
   - **Slice:** Kéo `MaDiem` vào *Filters*, lọc riêng `N02-01`.
   - **Dice:** Kéo `MaDiem` vào *Columns* (chọn `N02-01`, `N02-02`) và `TrangThaiDoiSoat` vào *Filters*.
   - **Drill-down:** Kéo `Nam` → `NamThang` → `Ngay` vào *Rows*, kéo `Mua_OM_mm` vào *Values*, bấm dấu `+` để khoan sâu từ Năm → Tháng → Ngày.
5. Lưu tệp Excel vào thư mục `05_dashboard\`.

### 6.3. Kết nối Power BI Desktop
1. Mở **Power BI Desktop → Get Data → SQL Server** → Server `.\SQLEXPRESS`, Database `PJICO_DWH`.
2. Chỉ tích chọn **đúng 8 View `mart.vw_*`** (tuyệt đối không chọn bảng `core.*`).
3. Tạo 2 Slicer dùng chung (`MaDiem`, `Nam`) và dựng các biểu đồ theo bảng chi tiết ở `05_dashboard\HUONG_DAN_POWERBI_EXCEL.md`.
4. Chạy lại ETL rồi bấm **Refresh** trên Power BI để chứng minh các con số giữ nguyên (TC01). Lưu thành `05_dashboard\PJICO_N02_Dashboard.pbix`.

---

## 7. Xuất lại `01_baocao.pdf` (nếu có chỉnh sửa báo cáo)

Nếu bạn bổ sung ảnh chụp SSMS/Power BI vào báo cáo và muốn xuất lại PDF:
- Mở `scripts\01_baocao_print.html` trên Edge/Chrome → nhấn `Ctrl + P` → chọn **Save as PDF** (khổ A4, bỏ Headers and footers) → lưu đè vào `01_baocao.pdf`.

---

## 8. Quay video demo & đóng gói nộp bài

1. Mở kịch bản chi tiết 10 phút tại `06_video_demo_script.md`, dùng OBS Studio / Windows Snipping Tool (`Win + Shift + R`) quay lại các cảnh:
   - Giới thiệu Nhóm N02 & `C:\staging` (1 phút)
   - Chạy ETL 2 lần liên tiếp + 4 câu lệnh kiểm tra chứng minh **TC01** (2,5 phút)
   - Demo **TC08** lỗi giữa chừng & khôi phục (2 phút)
   - Mở Dashboard / Excel PivotTable, lọc điểm & năm, bấm Refresh (3 phút)
   - Trình bày 2 bảng nâng cao `FactMetarReport` & `FactContractCoverage` (1 phút)
   Lưu thành `06_video_demo.mp4`.
2. **Kiểm tra cây thư mục nộp bài trước khi nén thành `N02.zip`:**
   ```text
   N02\
   ├─ 01_baocao.pdf
   ├─ 02_sql\            (01_create_db .. 07_kiemthu .sql)
   ├─ 03_pentaho\        (6 .kjb, 12 .ktr, kettle.properties.sample — KHÔNG mật khẩu)
   ├─ 04_staging_mau\    (>= 2 tệp mẫu/nguồn + locations.csv + province_abbr.csv + hopdong_N02.xlsx)
   ├─ 05_dashboard\      (PJICO_N02_Dashboard.pbix / .xlsx / .html + ảnh chụp từng trang)
   └─ 06_video_demo.mp4  (<= 10 phút)
   ```
