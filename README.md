# Kho Dữ Liệu Bảo Hiểm Tham Số Thời Tiết PJICO — Nhóm N02 (IS237)

Kho lưu trữ mã nguồn hoàn chỉnh cho đồ án học phần **IS237 – Kho dữ liệu (Data Warehouse)**, Trường Đại học Thăng Long: xây dựng **Kho dữ liệu thời tiết mô hình Chòm sao (Kimball Star / Fact Constellation)** trên Microsoft SQL Server, **luồng ETL chống nạp trùng 5 lớp (Idempotent)** bằng Pentaho Data Integration (PDI 9.x) và **Data Mart + Dashboard BI / Excel OLAP PivotTable** phục vụ bài toán bảo hiểm chỉ số thời tiết cho PJICO (tình huống giả định).

- **Giảng viên hướng dẫn:** Nguyễn Xuân Thanh
- **Nhóm thực hiện:** Nhóm N02
  1. `A50403` – **Lê Hải Nam** (Nhóm trưởng)
  2. `A50470` – **Nguyễn Tiến Đạt**
  3. `A50045` – **Nguyễn Quang Hiệp**
- **Phạm vi địa lý Nhóm N02 (4 điểm quan trắc & sân bay neo `VVCI` Cát Bi – `20.8230°B, 106.7270°Đ`):**
  - `N02-01` **Hải Phòng – Lê Chân** (`5,86 km` ≤ 50 km → Nắng nóng dùng **METAR VVCI**)
  - `N02-02` **Hải Dương** (`43,05 km` ≤ 50 km → Nắng nóng dùng **METAR VVCI**; sáp nhập `Tỉnh Hải Dương (30)` → `Thành phố Hải Phòng (31)` từ `01/07/2025`)
  - `N02-03` **Thái Bình** (`58,34 km` > 50 km → Nắng nóng fallback **Open-Meteo**; sáp nhập `34` → `Tỉnh Hưng Yên (33)`)
  - `N02-04` **Nam Định** (`71,61 km` > 50 km → Nắng nóng fallback **Open-Meteo**; sáp nhập `36` → `Tỉnh Ninh Bình (37)`)

---

## 1. Quy tắc nghiệp vụ & Kiến trúc tổng thể

### 1.1. Bảng quy tắc kích hoạt chi trả (6 bậc trong `core.DimPayoutTier`)

| Sản phẩm | Điều kiện kích hoạt (UTC+7) | Mức | Tỷ lệ chi trả (% STBH) |
| :--- | :--- | :--- | :---: |
| **`MUA`** | Cả **Open-Meteo** & **NASA POWER** đều `> 100 mm/ngày` (lấy giá trị nhỏ hơn; chỉ 1 nguồn vượt → *Cần thẩm định*, chi 0 đ) | `100 < R ≤ 150 mm` | **20%** |
| **`MUA`** | Đồng thuận 2 nguồn | `150 < R ≤ 200 mm` | **40%** |
| **`MUA`** | Đồng thuận 2 nguồn | `R > 200 mm` | **70%** |
| **`NANG`** | Chuỗi từ **3 ngày liên tiếp** có `Tmax ≥ 37 °C` (METAR nếu cách sân bay ≤ 50 km, ngược lại OM) | `3–4 ngày` | **10%** |
| **`NANG`** | Mỗi đợt chi 1 lần theo độ dài cuối cùng (đợt đang diễn ra ở trạng thái *Đang theo dõi*) | `5–6 ngày` | **25%** |
| **`NANG`** | Tổng chi cộng dồn mọi sự kiện của 1 hợp đồng trong 1 năm **không vượt 100% STBH** | `Từ 7 ngày` | **50%** |

### 1.2. Kiến trúc 3 tầng & Cơ chế Idempotency 5 lớp
1. **Tầng 1 — Persistent Staging (`C:\staging\`):** Lưu tệp nguyên bản tại `inbox/`, nạp xong chuyển vào `processed\yyyyMMdd\`, tệp trùng mã băm SHA-1 chuyển sang `duplicate\`, tệp hỏng cô lập vào `error\`.
   - **Vùng đệm trong CSDL (schema `stg`):** 7 bảng giữ dữ liệu thô đọc từ tệp, tách riêng khỏi `etl` và `core`. *Hiện trạng: bảng đã tạo, các luồng Pentaho vẫn đọc thẳng từ tệp và chưa nối qua `stg`.*
2. **Tầng 2 — Core DWH (`PJICO_DWH`, schema `core` & `etl`):**
   - **7 Dimension:** `DimDate` (2020–2030 + `19000101` + lễ/Tết VN + 6 Role-Playing Views), `DimHour`, `DimLocation` (phẳng + Haversine + **SCD Type 1/2/3** sáp nhập 63 → 34 tỉnh), `DimSource` (gộp AWC & IEM vào `METAR`), `DimDataFlag` (Junk Dim 8 dòng), `DimContract` (SCD Type 1/2 SĐBS STBH), `DimPayoutTier` (6 bậc).
   - **5 Fact (3 bắt buộc + 2 nâng cao):** `FactWeatherHourly` (có `NCCI_FactWeatherHourly`), `FactWeatherDaily` (`>= 20` giờ mới tính), `FactPayoutEvent` (Accumulating Snapshot), `FactMetarReport` (Transactional Fact `#18`), `FactContractCoverage` (Factless Fact `#22`).
   - **5 lớp chống nạp trùng:** (1) `etl.FileLog` `UNIQUE (SourceCode, FileHash)` SHA-1; (2) Khử trùng nội lô `:00 > :30` & `COR` bằng `Sort + Unique`; (3) `usp_UpsertWeatherHourly` (`COALESCE` chống NULL đè số, lịch sử không đè định kỳ) + `Unique Index` khóa grain; (4) `etl.Watermark` chỉ tiến khi giá trị khác `NULL` + cửa sổ lùi (`OM 72h`, `AWC 24h`, `NP 168h`); (5) Giao dịch ACID (`<unique_connections>Y</unique_connections>`) + `etl.BatchLog` tự `ROLLBACK` khi lỗi giữa chừng (`TC08`).
3. **Tầng 3 — Data Mart (`mart.vw_*`) & Dashboard:** 8 View nghiệp vụ tiếng Việt (`vw_ChiTra`, `vw_MuaLon`, `vw_DotNangNong`, `vw_SoSanhNguon`, `vw_ThongKeNam` drill-across, `vw_BatThuongThang`, `vw_ChatLuongDuLieu`, `vw_ThoiTietHienTai`), kết nối tới Power BI / Excel OLAP PivotTable & Dashboard HTML.

---

## 2. Cấu trúc thư mục Repository

```text
weather-parametric-insurance-dwh-main/
├─ README.md                                  # Tài liệu tổng quan & hướng dẫn cài đặt môi trường (tệp này)
├─ GIAI_THICH_CODE.md                         # Giải thích chi tiết từng tệp SQL, Pentaho, Dashboard & cách kiểm thử
├─ HUONG_DAN_THAO_TAC.md                      # Sổ tay lệnh thao tác nhanh trên Windows
├─ .gitignore                                 # Loại trừ kettle.properties thật, *.log, *.wbk, ~$*
└─ N02/
   ├─ 01_baocao.pdf                           # Báo cáo học thuật chuẩn CS102 (69 trang, đầy đủ Ma trận 50 dòng & TC01-TC11)
   ├─ 01_baocao.docx                          # Tệp Word nguồn báo cáo
   ├─ 02_sql/                                 # 7 kịch bản T-SQL chạy từ 01 -> 07
   │  ├─ 01_create_db.sql                     # Tạo CSDL PJICO_DWH & 4 schema (stg, core, etl, mart)
   │  ├─ 02_dim.sql                           # 7 bảng Dim + 6 Role-Playing Views
   │  ├─ 03_fact.sql                          # 5 bảng Fact (3 bắt buộc + 2 nâng cao #18, #22)
   │  ├─ 04_etl.sql                           # 4 bảng etl.*, 7 bảng stg.*, hàm Haversine/Magnus & các Stored Procedures idempotent
   │  ├─ 05_mart_views.sql                    # 8 Data Mart Views (Gaps-and-Islands, Drill-across, YTD...)
   │  ├─ 06_index.sql                         # Unique grain index, Filtered index & Nonclustered Columnstore Index
   │  └─ 07_kiemthu.sql                       # Bộ kiểm thử TC01-TC11, 4 câu kiểm tra Mục 9 & truy vấn Ma trận
   ├─ 03_pentaho/                             # 6 Jobs (.kjb), 12 Transformations (.ktr) & scripts cấu hình
   │  ├─ J_MAIN.kjb, J_LOAD_CORE.kjb          # Master Job & Job nạp Core (Dim trước, Fact sau)
   │  ├─ J_EXTRACT_{AWC,DAILY,HISTORY,REF}.kjb# 4 Sub-job trích xuất 6 nguồn (cô lập lỗi từng nguồn)
   │  ├─ T_EXTRACT_*.ktr, T_LOAD_*.ktr        # 12 Transformation biến đổi, SHA-1, SCD 1/2/3 & Transactional upsert
   │  ├─ kettle.properties.sample             # Mẫu biến môi trường (không chứa mật khẩu)
   │  ├─ setup_staging.ps1                    # Tự động tạo cây thư mục C:\staging\
   │  └─ setup_scheduler.ps1                  # Đăng ký 3 tác vụ Windows Task Scheduler cho Kitchen.bat
   ├─ 04_staging_mau/                         # >= 2 tệp mẫu mỗi nguồn + locations.csv + province_abbr.csv + hợp đồng XLSX
   ├─ 05_dashboard/                           # Dashboard HTML, Workbook Excel PivotTable & Draw.io diagrams
   │  ├─ PJICO_N02_Dashboard.html             # Dashboard tương tác SVG (mở trực tiếp trên trình duyệt)
   │  ├─ PJICO_N02_Dashboard.xlsx             # Dashboard Excel 7 sheet + PivotTable OLAP thật (Slice/Dice/Drill-down)
   │  ├─ HUONG_DAN_POWERBI_EXCEL.md           # Hướng dẫn kết nối Power BI Desktop & Excel tới 8 View mart.*
   │  ├─ diagrams_drawio/                     # 10 sơ đồ .drawio gốc có thể chỉnh sửa trên app.diagrams.net
   │  └─ screenshots/                         # Ảnh chụp thực nghiệm SQL Server 2016, Pentaho, Dashboard & OLAP
   └─ 06_video_demo.mp4                       # Video demo vận hành hệ thống
```

---

## 3. Hướng dẫn cài đặt môi trường chi tiết (Windows 10 / 11)

Để biên dịch, chạy luồng Pentaho PDI và kiểm thử đầy đủ CSDL trên máy mới, hãy cài đặt tuần tự các thành phần sau:

### Bước 3.1. Cài đặt Microsoft SQL Server (2016 SP1 trở lên) & Công cụ quản trị
> **Tại sao cần 2016 SP1+?** Đồ án sử dụng **Nonclustered Columnstore Index (`NCCI_FactWeatherHourly`)** và **Filtered Unique Index** — được Microsoft hỗ trợ miễn phí từ phiên bản **SQL Server Express / Developer 2016 SP1** trở lên.
1. Tải và cài đặt **SQL Server Express** (hoặc **Developer Edition**):
   - Tải tại: https://www.microsoft.com/en-us/sql-server/sql-server-downloads
   - Chọn chế độ cài **Basic** hoặc **Custom** (Database Engine Services).
   - Ở bước *Authentication Mode*, khuyến nghị chọn **Mixed Mode** (vừa dùng Windows Authentication `-E`, vừa tạo mật khẩu tài khoản `sa` để Pentaho PDI kết nối qua JDBC).
2. Cài đặt **SQL Server Management Studio (SSMS)** (tùy chọn kèm theo `sqlcmd.exe`):
   - Tải tại: https://aka.ms/ssmsfullsetup
3. **Bắt buộc bật TCP/IP (cổng `1433`) để Pentaho JDBC kết nối được:**
   - Nhấn `Win + R`, mở **SQL Server Configuration Manager** (`SQLServerManager16.msc` hoặc tìm trong Start Menu).
   - Vào **SQL Server Network Configuration → Protocols for SQLEXPRESS** (hoặc `MSSQLSERVER`).
   - Nhấp chuột phải vào **TCP/IP** → chọn **Enable**.
   - Mở **TCP/IP Properties → tab IP Addresses → mục IPAll**: xóa `TCP Dynamic Ports`, nhập **`1433`** vào ô `TCP Port`.
   - Khởi động lại dịch vụ **SQL Server** và **SQL Server Browser** trong *Services*.
4. Kiểm tra trong PowerShell rằng SQL Server và `sqlcmd` đã sẵn sàng:
   ```powershell
   Get-Service *SQL* | Select-Object Name, Status
   sqlcmd -S localhost -E -Q "SELECT @@VERSION;"
   ```
   *(Nếu dùng named instance Express, thay `localhost` bằng `localhost\SQLEXPRESS`.)*

### Bước 3.2. Cài đặt Java JDK/JRE 8 hoặc 11 (Bắt buộc cho Pentaho PDI 9.x)
> **Cảnh báo quan trọng:** Pentaho Data Integration 9.x (9.3 / 9.4 CE) **chỉ chạy ổn định trên Java 8 hoặc Java 11 (64-bit)**. Nếu máy chỉ cài Java 17 hoặc 21, `Spoon.bat` sẽ tự đóng hoặc báo lỗi thư viện phản chiếu khi mở bước Java/Janino.
1. Tải **Eclipse Temurin JDK 11 (LTS, Windows x64 `.msi`)** hoặc JDK 8 từ https://adoptium.net/.
2. Cài đặt xong, mở *Environment Variables* của Windows (Biến môi trường hệ thống), thêm:
   - `JAVA_HOME` = `C:\Program Files\Eclipse Adoptium\jdk-11.x.x-hotspot`
   - `PENTAHO_JAVA_HOME` = cùng đường dẫn như `JAVA_HOME`
   - Thêm `%JAVA_HOME%\bin` vào đầu biến `Path`.
3. Mở cửa sổ PowerShell **mới** và kiểm tra:
   ```powershell
   java -version
   ```

### Bước 3.3. Cài đặt Pentaho Data Integration (PDI 9.x CE) & Driver SQL Server JDBC
1. Tải **Pentaho Data Integration Community Edition 9.4 (`pdi-ce-9.4.0.0-343.zip`)** từ SourceForge / Hitachi Vantara Community.
2. Giải nén vào thư mục ngắn không dấu, không khoảng trắng: **`C:\data-integration\`**.
3. **Cài đặt Microsoft JDBC Driver cho SQL Server (bắt buộc để Pentaho nối tới `PJICO_DWH`):**
   - Tải **Microsoft JDBC Driver for SQL Server** (file `.zip`, ví dụ bản `12.6` hoặc `11.2`) tại: https://learn.microsoft.com/en-us/sql/connect/jdbc/download-microsoft-jdbc-driver-for-sql-server
   - Chép tệp `mssql-jdbc-xx.x.x.jre11.jar` (hoặc `.jre8.jar` nếu dùng Java 8) vào **`C:\data-integration\lib\`**.
   - Nếu chọn `MSSQLNATIVE` trong kết nối PDI, chép thêm tệp `mssql-jdbc_auth-xx.x.x.x64.dll` (trong thư mục `auth\x64` của gói driver) vào `C:\data-integration\libswt\win64\` (chỉ cần nếu dùng Integrated Security).
4. **Cấu hình tệp thuộc tính cục bộ `kettle.properties`:**
   ```powershell
   New-Item -ItemType Directory -Force -Path "$env:USERPROFILE\.kettle" | Out-Null
   Copy-Item ".\N02\03_pentaho\kettle.properties.sample" "$env:USERPROFILE\.kettle\kettle.properties"
   notepad "$env:USERPROFILE\.kettle\kettle.properties"
   ```
   Điền giá trị `DB_HOST`, `DB_PORT=1433`, `DB_NAME=PJICO_DWH`, `DB_USER=sa`, `DB_PASS=<mat_khau_cua_ban>`. *(Không bao giờ commit tệp này lên Git.)*

### Bước 3.4. Công cụ phân tích BI & Xem sơ đồ (Tùy chọn)
- **Microsoft Excel 2016+** hoặc **Power BI Desktop** (tải miễn phí từ Microsoft Store) để mở `N02/05_dashboard/PJICO_N02_Dashboard.xlsx` hoặc kết nối trực tiếp tới 8 View `mart.*`.
- Trình duyệt **Microsoft Edge / Google Chrome** để mở `N02/05_dashboard/PJICO_N02_Dashboard.html`.
- **Draw.io Desktop** (hoặc https://app.diagrams.net/) nếu muốn mở/chỉnh sửa 10 tệp sơ đồ trong `N02/05_dashboard/diagrams_drawio/`.

---

## 4. Hướng dẫn triển khai & Chạy nhanh (5 bước)

Mở PowerShell tại thư mục gốc repository (`weather-parametric-insurance-dwh-main`):

### Bước 1 — Khởi tạo cấu trúc Staging bền vững (`C:\staging\`) & chép dữ liệu mẫu
```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File ".\N02\03_pentaho\setup_staging.ps1"

# Chép bộ dữ liệu mẫu N02 vào inbox để kiểm thử ngoại tuyến (offline) hoặc bổ sung từ API:
Copy-Item ".\N02\04_staging_mau\om_*.json"           "C:\staging\om\inbox\"      -Force
Copy-Item ".\N02\04_staging_mau\awc_*.xml"           "C:\staging\awc\inbox\"     -Force
Copy-Item ".\N02\04_staging_mau\iem_*.csv"           "C:\staging\iem\inbox\"     -Force
Copy-Item ".\N02\04_staging_mau\np_*.csv"            "C:\staging\np\inbox\"      -Force
Copy-Item ".\N02\04_staging_mau\hopdong_N02*.xlsx"   "C:\staging\hopdong\inbox\" -Force
Copy-Item ".\N02\04_staging_mau\dm_*.json"           "C:\staging\danhmuc\inbox\" -Force
```

### Bước 2 — Triển khai 7 tệp T-SQL & Chạy kịch bản nghiệm thu `TC01–TC11`
```powershell
$srv = "localhost"   # Đổi thành ".\SQLEXPRESS" nếu cài SQL Server Express named instance
foreach ($f in @("01_create_db.sql","02_dim.sql","03_fact.sql","04_etl.sql","05_mart_views.sql","06_index.sql","07_kiemthu.sql")) {
    Write-Host ">>> Dang chay $f ..." -ForegroundColor Cyan
    sqlcmd -S $srv -E -b -I -f 65001 -i ".\N02\02_sql\$f"
    if ($LASTEXITCODE -ne 0) { throw "That bai tai $f (exit=$LASTEXITCODE)" }
}
```
> **Giải thích cờ `sqlcmd`:** `-b` dừng ngay nếu có lỗi; `-I` bật `QUOTED_IDENTIFIER ON` (bắt buộc cho Filtered Index & Columnstore Index); `-f 65001` đọc đúng mã hóa **UTF-8 tiếng Việt**.

### Bước 3 — Thực thi luồng ETL trên Pentaho PDI
- **Chạy thủ công với giao diện đồ họa:** Mở `C:\data-integration\Spoon.bat` → *File → Open* → chọn `N02\03_pentaho\J_MAIN.kjb` → nhấn **Run (F9)**.
- **Chạy tự động qua CLI (`Kitchen.bat`):**
  ```powershell
  & "C:\data-integration\Kitchen.bat" /file:"$PWD\N02\03_pentaho\J_MAIN.kjb" /level:Basic
  ```
- **Lập lịch tự động trên Windows Task Scheduler** (chạy PowerShell bằng **Run as Administrator**):
  ```powershell
  powershell -NoProfile -ExecutionPolicy Bypass -File ".\N02\03_pentaho\setup_scheduler.ps1"
  ```

### Bước 4 — Kiểm chứng 4 câu lệnh bắt buộc (Mục 9 đề bài)
Chạy truy vấn dưới đây **trước và sau** khi chạy lại ETL (hoặc chạy lại `07_kiemthu.sql` lần 2):

```sql
USE PJICO_DWH;
GO
-- 1. Không trùng khóa grain FactWeatherHourly (phải trả về 0 dòng)
SELECT DateKey, HourKey, LocationKey, SourceKey, COUNT(*) AS SoDong
FROM core.FactWeatherHourly
GROUP BY DateKey, HourKey, LocationKey, SourceKey HAVING COUNT(*) > 1;

-- 2. Dấu vân tay CHECKSUM_AGG (giá trị trước và sau chạy lại PHẢI bằng nhau)
SELECT COUNT(*) AS SoDong,
       SUM(Precip_mm) AS TongLuongMua,
       CHECKSUM_AGG(CHECKSUM(DateKey, HourKey, LocationKey, SourceKey,
                             Temperature_C, Humidity_Pct, Precip_mm, WindSpeed_ms)) AS VanTay
FROM core.FactWeatherHourly;

-- 3. Mỗi điểm chỉ có 1 phiên bản hiện hành (phải trả về 0 dòng)
SELECT LocationCode FROM core.DimLocation
WHERE IsCurrent = 1 GROUP BY LocationCode HAVING COUNT(*) > 1;

-- 4. Không chi trả hai lần cho cùng một sự kiện (phải trả về 0 dòng)
SELECT ContractKey, EventType, EventStartDateKey, COUNT(*) AS SoDong
FROM core.FactPayoutEvent
GROUP BY ContractKey, EventType, EventStartDateKey HAVING COUNT(*) > 1;
```

**Kết quả thực nghiệm đã kiểm chứng trực tiếp trên SQL Server 2016 (`localhost`):**
- Câu 1, Câu 3, Câu 4: **`(0 rows affected)`**.
- Câu 2 (trước và sau chạy lại `TC01`): **`SoDong = 482`**, **`TongLuongMua = 700.80`**, **`VanTay = -1456685891`**.
- Tổng số sự kiện kiểm thử `07_kiemthu.sql`: **5 sự kiện (`271.000.000 đ` + 1 Cần thẩm định)**; tiến trình Accumulating Snapshot `PJ-N02-0007` ghi nhận 3 mốc `EventDays=3 (10%, Đang theo dõi)` → `EventDays=5 (25%, Đang theo dõi)` → `ClosedDateKey=20250619 (25%, Đã kích hoạt)`.
- Kết quả đo `NCCI_FactWeatherHourly` trên 525.600 dòng kiểm thử: giảm **82,3% trang đọc Columnstore** (`3.451` Rowstore pages → `611` LOB pages) và **90,8% CPU time** (`512 ms` → `47 ms`).

### Bước 5 — Mở Dashboard & Excel OLAP PivotTable
- Mở `N02\05_dashboard\PJICO_N02_Dashboard.html` trên Edge/Chrome để xem giao diện tương tác theo Điểm & Năm.
- Mở `N02\05_dashboard\PJICO_N02_Dashboard.xlsx` bằng Excel để thao tác trên `PT_ChiTra_OLAP` (`Slice`, `Dice`, `Drill-down Nam → NamThang → Ngay`) và xem hướng dẫn nối trực tiếp Power BI Desktop tại [`N02/05_dashboard/HUONG_DAN_POWERBI_EXCEL.md`](./N02/05_dashboard/HUONG_DAN_POWERBI_EXCEL.md).

---

## 5. Xử lý lỗi thường gặp (Troubleshooting)

| Triệu chứng lỗi | Nguyên nhân | Cách khắc phục |
| :--- | :--- | :--- |
| `sqlcmd: Named Pipes Provider: Could not open a connection to SQL Server` | Dịch vụ SQL chưa chạy, sai tên instance (`localhost` vs `.\SQLEXPRESS`), hoặc chạy từ môi trường bị chặn truy cập mạng cục bộ | Kiểm tra `Get-Service *SQL*` phải ở trạng thái `Running`; thử truyền `-S .\SQLEXPRESS` hoặc `-S "localhost,1433"`. |
| `CREATE INDEX failed because QUOTED_IDENTIFIER is set to OFF` | Chạy `sqlcmd` thiếu tham số `-I` | Luôn truyền cờ `-I` khi gọi `sqlcmd` (cả 6 file `02..07.sql` cũng đã tự thêm `SET QUOTED_IDENTIFIER ON;`). |
| Tên tỉnh / khách hàng bị lỗi font tiếng Việt khi chạy `sqlcmd` | `sqlcmd` mặc định không đọc UTF-8 | Luôn truyền cờ `-f 65001` cho `sqlcmd`, hoặc chạy trực tiếp trong SSMS. |
| `Spoon.bat` chớp tắt ngay khi mở | Đang trỏ tới Java 17/21 hoặc thiếu `PENTAHO_JAVA_HOME` | Cài JDK 8 hoặc JDK 11 (64-bit) và trỏ `PENTAHO_JAVA_HOME` + `JAVA_HOME` tới thư mục JDK đó. |
| Pentaho báo `Driver class 'com.microsoft.sqlserver.jdbc.SQLServerDriver' could not be found` | Chưa chép file `.jar` JDBC driver của Microsoft vào PDI | Chép `mssql-jdbc-*.jre11.jar` vào `C:\data-integration\lib\` và khởi động lại Spoon. |
| PowerShell báo `running scripts is disabled on this system` | Chính sách ExecutionPolicy mặc định của Windows | Thêm `-ExecutionPolicy Bypass` vào lệnh `powershell` như hướng dẫn ở Bước 1 & Bước 3. |

---

## 6. Tài liệu chi tiết kèm theo & Nguồn dữ liệu

- **[`GIAI_THICH_CODE.md`](./GIAI_THICH_CODE.md):** Giải thích chi tiết từng dòng thiết kế SQL (`01..07.sql`), 18 tệp Pentaho PDI, các thuật toán Haversine, Magnus, Gaps-and-Islands, Drill-across và kịch bản Demo.
- **[`HUONG_DAN_THAO_TAC.md`](./HUONG_DAN_THAO_TAC.md):** Sổ tay thao tác ngắn gọn khi chạy demo thực tế.
- **Nguồn dữ liệu công khai & Ghi công:** Open-Meteo (CC BY 4.0), NASA POWER (MERRA-2), AviationWeather.gov (AWC METAR XML), Iowa Environmental Mesonet (IEM ASOS/METAR CSV), và `provinces.open-api.vn` (danh mục hành chính v1/v2). Dữ liệu hợp đồng, khách hàng và số tiền chi trả trong bài là **dữ liệu giả lập** phục vụ mục đích học tập cho học phần IS237.
