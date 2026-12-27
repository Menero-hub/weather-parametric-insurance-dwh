# HƯỚNG DẪN THAO TÁC THỰC HÀNH – IS237 DWH THỜI TIẾT (NHÓM N02)

Tài liệu này hướng dẫn từng bước cụ thể để khởi chạy, kiểm thử, sử dụng Dashboard/PivotTable và kiểm chứng nhanh bài thực hành **IS237 – Kho dữ liệu (PJICO Thời tiết – Nhóm N02)** trên máy Windows.

> Xem thêm hướng dẫn cài đặt môi trường từ đầu tại [`README.md`](./README.md) và giải thích chi tiết mã nguồn tại [`GIAI_THICH_CODE.md`](./GIAI_THICH_CODE.md).

---

## 0. Cấu trúc môi trường thực hành

| Thành phần | Vị trí / Giá trị |
| :--- | :--- |
| Thư mục bài nộp | `.\N02\` (tại thư mục gốc repository) |
| Thư mục Persistent Staging | `C:\staging\` (`_config\`, `inbox\`, `processed\`, `duplicate\`, `error\`) |
| SQL Server | Instance cục bộ `localhost` hoặc `.\SQLEXPRESS` (2016 SP1 trở lên) |
| Cơ sở dữ liệu | `PJICO_DWH` (4 schema: `stg`, `core`, `etl`, `mart`; collation `Vietnamese_CI_AS`) |
| Công cụ dòng lệnh SQL | `sqlcmd.exe` (luôn dùng kèm `-b -I -f 65001`) hoặc SSMS |
| Pentaho PDI 9.x CE | `C:\data-integration\` (`Spoon.bat`, `Kitchen.bat`, `Pan.bat`) + `mssql-jdbc-*.jar` trong `lib\` |
| Biến môi trường Pentaho | `%USERPROFILE%\.kettle\kettle.properties` (chép từ `N02\03_pentaho\kettle.properties.sample`) |

---

## 1. Kiểm tra dịch vụ SQL Server

Mở **PowerShell** và kiểm tra dịch vụ SQL Server (`MSSQLSERVER` hoặc `MSSQL$SQLEXPRESS`):

```powershell
Get-Service *SQL* | Where-Object { $_.Name -match 'MSSQL' }
```

- Nếu `Status` là **`Running`**: sẵn sàng làm việc.
- Nếu `Status` là **`Stopped`**: mở **Windows Services** (`Win + R` → gõ `services.msc`) → tìm dịch vụ SQL Server → chuột phải chọn **Start**.

---

## 2. Khởi tạo cấu trúc Persistent Staging (`C:\staging`) & Chép tệp mẫu

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File ".\N02\03_pentaho\setup_staging.ps1"

# Chép bộ dữ liệu mẫu N02 vào inbox để chạy thử ngoại tuyến
Copy-Item ".\N02\04_staging_mau\om_*.json"         "C:\staging\om\inbox\"      -Force
Copy-Item ".\N02\04_staging_mau\awc_*.xml"         "C:\staging\awc\inbox\"     -Force
Copy-Item ".\N02\04_staging_mau\iem_*.csv"         "C:\staging\iem\inbox\"     -Force
Copy-Item ".\N02\04_staging_mau\np_*.csv"          "C:\staging\np\inbox\"      -Force
Copy-Item ".\N02\04_staging_mau\hopdong_N02*.xlsx" "C:\staging\hopdong\inbox\" -Force
Copy-Item ".\N02\04_staging_mau\dm_*.json"         "C:\staging\danhmuc\inbox\" -Force
```

---

## 3. Triển khai toàn bộ 7 file SQL & chạy kịch bản kiểm thử tự động

Thực thi lần lượt 7 file trong `N02\02_sql\` bằng SSMS (F5 từng file) hoặc qua `sqlcmd` (lưu ý cờ `-b -I -f 65001` để hỗ trợ Columnstore/Filtered Index và tiếng Việt UTF-8):

```powershell
$srv = "localhost"   # hoặc ".\SQLEXPRESS" nếu dùng named instance Express
foreach ($f in @("01_create_db.sql","02_dim.sql","03_fact.sql","04_etl.sql","05_mart_views.sql","06_index.sql","07_kiemthu.sql")) {
    sqlcmd -S $srv -E -b -I -f 65001 -i ".\N02\02_sql\$f"
    if ($LASTEXITCODE -ne 0) { throw "Loi khi chay $f" }
}
```

- **Kết quả mong đợi:** Cả 7 file thoát mã `0`; tạo đủ 7 Dim + 6 Role-Playing Views, 5 Fact (3 bắt buộc + 2 nâng cao `#18`, `#22`), 4 bảng `etl.*`, 7 bảng `stg.*`, 8 View `mart.*`, bộ Index + `NCCI_FactWeatherHourly` và vượt qua toàn bộ `TC01–TC11`.

---

## 4. Vận hành luồng ETL trên Pentaho PDI 9.x CE (Spoon / Kitchen)

1. Sao chép `N02\03_pentaho\kettle.properties.sample` sang `%USERPROFILE%\.kettle\kettle.properties` và điền thông tin kết nối DB cục bộ (`DB_HOST`, `DB_PORT`, `DB_USER`, `DB_PASS`).
2. Bảo đảm đã chép driver `mssql-jdbc-*.jar` vào `C:\data-integration\lib\` và cấu hình JDK 8 hoặc 11 (`PENTAHO_JAVA_HOME`).
3. Mở giao diện Spoon bằng `C:\data-integration\Spoon.bat` → **File → Open**, mở các Job trong `N02\03_pentaho\`:
   - `J_MAIN.kjb` (Job tổng gọi ETL① rồi ETL②, cô lập lỗi nguồn)
   - `J_LOAD_CORE.kjb` (chạy đúng thứ tự Dim trước → Fact sau → Archive `processed\yyyyMMdd\`)
   - `J_EXTRACT_AWC.kjb`, `J_EXTRACT_DAILY.kjb`, `J_EXTRACT_HISTORY.kjb`, `J_EXTRACT_REF.kjb`
4. Hoặc chạy qua dòng lệnh `Kitchen.bat`:
   ```powershell
   & "C:\data-integration\Kitchen.bat" /file:"$PWD\N02\03_pentaho\J_MAIN.kjb" /level:Basic
   ```
5. **Đăng ký lịch chạy tự động (Windows Task Scheduler):** Mở PowerShell bằng quyền **Run as Administrator**, chạy:
   ```powershell
   powershell -NoProfile -ExecutionPolicy Bypass -File ".\N02\03_pentaho\setup_scheduler.ps1"
   ```

---

## 5. Kiểm chứng 4 câu lệnh bắt buộc (Mục 9 đề bài)

Chạy truy vấn sau trong SSMS hoặc `sqlcmd` trước và sau mỗi lần chạy lại ETL (hoặc chạy lại `07_kiemthu.sql` lần 2):

```sql
USE PJICO_DWH;
GO
-- 1. Không trùng khóa grain FactWeatherHourly (0 dòng)
SELECT DateKey, HourKey, LocationKey, SourceKey, COUNT(*) AS SoDong
FROM core.FactWeatherHourly
GROUP BY DateKey, HourKey, LocationKey, SourceKey HAVING COUNT(*) > 1;

-- 2. Dấu vân tay CHECKSUM_AGG (khớp tuyệt đối trước/sau: SoDong=482, TongLuongMua=700.80, VanTay=-1456685891)
SELECT COUNT(*) AS SoDong, SUM(Precip_mm) AS TongLuongMua,
       CHECKSUM_AGG(CHECKSUM(DateKey, HourKey, LocationKey, SourceKey,
                             Temperature_C, Humidity_Pct, Precip_mm, WindSpeed_ms)) AS VanTay
FROM core.FactWeatherHourly;

-- 3. Mỗi điểm chỉ 1 phiên bản hiện hành (0 dòng)
SELECT LocationCode FROM core.DimLocation
WHERE IsCurrent = 1 GROUP BY LocationCode HAVING COUNT(*) > 1;

-- 4. Không chi trả lặp (0 dòng)
SELECT ContractKey, EventType, EventStartDateKey, COUNT(*) AS SoDong
FROM core.FactPayoutEvent
GROUP BY ContractKey, EventType, EventStartDateKey HAVING COUNT(*) > 1;
```

---

## 6. Thao tác trên Dashboard Excel, PivotTable OLAP & Dashboard HTML

1. **Mở Dashboard Excel & PivotTable OLAP:** Mở trực tiếp `N02\05_dashboard\PJICO_N02_Dashboard.xlsx` bằng Microsoft Excel để xem đủ 6 khu vực phân tích (đọc từ 8 View `mart.*`) và sheet `07_OLAP_PivotTable` chứng minh **Slice**, **Dice**, **Drill-down (`Nam → NamThang → Ngay`)**, **Roll-up**, **Pivot**.
2. **Mở Dashboard HTML tương tác:** Nháy đúp `N02\05_dashboard\PJICO_N02_Dashboard.html` bằng Edge/Chrome để lọc tương tác theo **Điểm quan trắc** (`N02-01` → `N02-04`) và **Năm** (`2021` → `2026`).
3. **Hướng dẫn kết nối Power BI Desktop / Excel trực tiếp tới SQL Server:** Xem chi tiết tại `N02\05_dashboard\HUONG_DAN_POWERBI_EXCEL.md`.

---

## 7. Cấu trúc thư mục nộp bài `N02\`

```text
N02\
├─ 01_baocao.pdf            (Báo cáo chuẩn CS102, đầy đủ Ma trận 50 dòng & 7 câu hỏi)
├─ 01_baocao.docx           (Tệp Word nguồn báo cáo)
├─ 02_sql\                  (01_create_db .. 07_kiemthu .sql)
├─ 03_pentaho\              (6 .kjb, 12 .ktr, kettle.properties.sample — KHÔNG mật khẩu)
├─ 04_staging_mau\          (>= 2 tệp mẫu/nguồn + locations.csv + province_abbr.csv + hopdong_N02*.xlsx)
├─ 05_dashboard\            (PJICO_N02_Dashboard.xlsx, PJICO_N02_Dashboard.html, diagrams_drawio\, screenshots\)
└─ 06_video_demo.mp4        (Video demo vận hành & kiểm thử)
```
