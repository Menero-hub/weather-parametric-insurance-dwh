# GIẢI THÍCH MÃ NGUỒN VÀ HƯỚNG DẪN CHẠY CHI TIẾT — IS237 KHO DỮ LIỆU THỜI TIẾT (NHÓM N02)

Tài liệu này giải thích tường tận kiến trúc, từng tệp mã nguồn SQL Server (`N02/02_sql/`), 18 tệp điều phối Pentaho PDI (`N02/03_pentaho/`), bộ dữ liệu mẫu (`N02/04_staging_mau/`), tầng trình diễn Dashboard/OLAP (`N02/05_dashboard/`), cũng như quy trình chạy kiểm thử nghiệm thu toàn trình **TC01–TC11** để các thành viên Nhóm N02 nắm vững khi vận hành và bảo vệ đồ án.

---

## 1. Bảng ánh xạ Yêu cầu đề bài (Mục 1–13) → Tệp mã nguồn thực tế

| Yêu cầu đề bài IS237 | Thành phần triển khai trong Repository (`N02/`) |
| :--- | :--- |
| **Mục 1–2:** Nghiệp vụ PJICO 4 điểm N02 (`VVCI` Cát Bi), 6 bậc chi trả `MUA`/`NANG`, trần 100% STBH/năm & Dashboard | `02_dim.sql` (`DimPayoutTier`), `04_etl.sql` (`usp_RecalcPayoutEvents`), `05_dashboard/PJICO_N02_Dashboard.html`, `05_dashboard/PJICO_N02_Dashboard.xlsx` |
| **Mục 3 & 6:** Persistent Staging `C:\staging\`, 5 job Pentaho bắt buộc + `J_LOAD_CORE`, delay ≥ 1s, tách lỗi nguồn | `03_pentaho/setup_staging.ps1`, `setup_scheduler.ps1`, `J_MAIN.kjb`, `J_EXTRACT_AWC.kjb`, `J_EXTRACT_DAILY.kjb`, `J_EXTRACT_HISTORY.kjb`, `J_EXTRACT_REF.kjb`, `J_LOAD_CORE.kjb` |
| **Mục 4 & 5:** Làm sạch tỉnh v1 (63 tỉnh) → v2 (34 tỉnh) từ `provinces.open-api.vn`, kiểm chứng xã/phường, Haversine 50 km | `04_staging_mau/locations.csv`, `province_abbr.csv`, `dm_v1_p_live.json`, `dm_v2_p_live.json`, `dm_ward_verification_N02.json`, `03_pentaho/T_LOAD_DIM_LOCATION.ktr`, `04_etl.sql` (`fn_HaversineKm`, `usp_UpsertDimLocation`) |
| **Mục 7:** Mô hình Core dạng Chòm sao: 7 Dim + Role-Playing Views + 3 Fact bắt buộc + 2 Fact cộng điểm (#18, #22) | `01_create_db.sql`, `02_dim.sql`, `03_fact.sql` |
| **Mục 8:** Quy tắc biến đổi (°C, m/s, mm, %, UTC+7, Magnus RH, `-999`/`M` → `NULL`, `T` → `0`), thứ tự Dim → Fact | `03_pentaho/T_LOAD_FACT_*.ktr`, `T_RECALC_DAILY_PAYOUT.ktr`, `04_etl.sql` (`fn_MagnusHumidity`, `usp_RecalcWeatherDaily`) |
| **Mục 9:** Cơ chế chống nạp trùng **5 lớp** + 4 câu lệnh kiểm tra bắt buộc | `04_etl.sql` (`FileLog`, `BatchLog`, `Watermark`, `RejectLog`, `usp_UpsertWeatherHourly`), `06_index.sql` (`UX_*_Grain`), `07_kiemthu.sql` (Phần A) |
| **Mục 10:** 8 Data Mart Views (`mart.vw_*`) không dùng `SELECT *`, Gaps-and-Islands, Drill-across, Excel OLAP PivotTable | `05_mart_views.sql`, `05_dashboard/PJICO_N02_Dashboard.xlsx` (sheet `07_OLAP_PivotTable`) |
| **Mục 11–13:** Ma trận 50 khái niệm, 11 kịch bản `TC01–TC11`, Báo cáo chuẩn CS102 & Video demo | `07_kiemthu.sql` (Phần B, C), `01_baocao.pdf`, `01_baocao.docx`, `06_video_demo.mp4` |

---

## 2. Giải thích chi tiết 7 tệp T-SQL (`N02/02_sql/`)

> **Lưu ý về cài đặt phiên (`SET ANSI_NULLS ON; SET QUOTED_IDENTIFIER ON;`):** Cả 6 tệp `02_dim.sql` → `07_kiemthu.sql` đều bật sẵn `ANSI_NULLS ON` và `QUOTED_IDENTIFIER ON` ngay sau `USE PJICO_DWH;` để các **Filtered Unique Index (`WHERE IsCurrent = 1`)** và **Nonclustered Columnstore Index (`NCCI_FactWeatherHourly`)** luôn tạo và cập nhật hợp lệ trên mọi kết nối SSMS hoặc `sqlcmd`.

### 2.1. `01_create_db.sql` — Tạo CSDL & phân tầng 4 Schema
- Khởi tạo CSDL `PJICO_DWH` với Collation **`Vietnamese_CI_AS`** để so sánh, tìm kiếm và sắp xếp tên tỉnh/khách hàng tiếng Việt có dấu chính xác.
- Tạo 4 schema, mỗi schema một nhiệm vụ:
  - `stg`: Vùng đệm (staging) chứa 7 bảng dữ liệu thô đọc từ tệp nguồn, chưa làm sạch.
  - `core`: Single Point of Truth chứa 7 Dimension, 6 Role-Playing Views và 5 Fact.
  - `etl`: Tầng điều khiển vận hành ETL chứa 4 bảng nhật ký (`BatchLog`, `FileLog`, `Watermark`, `RejectLog`), 2 hàm tính toán và 6 Stored Procedure nạp idempotent.
  - `mart`: Tầng truy cập (Access Layer) chỉ gồm 8 View nghiệp vụ phục vụ Power BI / Excel / Dashboard.

---

### 2.2. `02_dim.sql` — 7 bảng Dimension & 6 Role-Playing Views

| Đối tượng | Cơ chế kỹ thuật & Thiết kế Kimball |
| :--- | :--- |
| **`core.DimDate`** | Dùng **Recursive CTE (`DateCTE`)** với `OPTION (MAXRECURSION 5000)` để tự động sinh trọn vẹn **4.018 ngày** (`2020-01-01` → `2030-12-31`), cộng 1 dòng đặc biệt `DateKey = 19000101` (*"Không xác định"*) giúp mọi khóa ngoại ngày đều `NOT NULL`. Tự động đánh dấu cuối tuần (`IsWeekend`), lễ cố định (`01/01`, `30/04`, `01/05`, `02/09`) và **Tết Nguyên đán 2020–2030**. Có cột ghép phân cấp `YearQuarter` (`2025-Q2`), `YearMonth` (`2025-06`). SCD Type 0. |
| **`core.vDimDate_*` (6 Views)** | Triển khai **Role-Playing Dimension** (Ma trận #30): cùng trỏ tới bảng vật lý `core.DimDate` nhưng đổi bí danh cột rõ vai trò cho `FactWeatherHourly` (`vDimDate_Observation`, `vDimDate_Load`) và `FactPayoutEvent` (`vDimDate_EventStart`, `vDimDate_EventEnd`, `vDimDate_Detected`, `vDimDate_Closed`). |
| **`core.DimHour`** | Chứa 24 giờ (`0..23`) + dòng `-1` (*"Không xác định"*), phân nhóm buổi (`Đêm`, `Sáng`, `Chiều`, `Tối`). SCD Type 0. |
| **`core.DimLocation`** | **Cấu trúc phẳng** (không snowflake) theo phân cấp `Điểm → Tỉnh → Vùng` kèm cột ghép `ProvinceRegion`. Dùng Surrogate Key `LocationKey INT IDENTITY` để tách khóa khỏi `ProvinceCode` không ổn định sau sáp nhập `01/07/2025`. Phối hợp **SCD Type 1** (`LocationName`), **SCD Type 2** (`CatalogVersion`, `ProvinceCode`, `ProvinceName`, `EffectiveDate`, `ExpiryDate = '2100-01-01'`, `IsCurrent`) và **SCD Type 3** (`ProvinceCodePrev`, `ProvinceNamePrev`). Ràng buộc `UNIQUE (LocationCode, EffectiveDate)` ngăn sinh phiên bản trùng. |
| **`core.DimSource`** | Chứa dòng `-1` và 3 nguồn chính: `1 = OM` (Open-Meteo, `HasPrecip = 1`), `2 = METAR` (dùng chung cho cả kênh định kỳ **AWC** và kênh lịch sử **IEM**, `HasPrecip = 0`), `3 = NP` (NASA POWER, `HasPrecip = 1`). SCD Type 0. |
| **`core.DimDataFlag`** | **Junk Dimension** (Ma trận #29) gom 3 cờ (`Channel`, `MsgType`, `Completeness`) thành 1 khóa `DataFlagKey`, chỉ sinh dòng `-1` + **7 tổ hợp thực tế** (tổng 8 dòng), loại bỏ tổ hợp vô nghĩa `Lịch sử – Sửa (COR) – Thiếu một phần`. |
| **`core.DimContract`** | **SCD Type 1** cho `CustomerName` và **SCD Type 2** cho `SumInsured_VND` khi có phụ lục sửa đổi bổ sung (SĐBS). Ràng buộc `CHECK (ProductType IN ('MUA','NANG','UNKNOWN'))` và `CHECK (ContractEndDate >= ContractStartDate)`. |
| **`core.DimPayoutTier`** | Chứa **6 bậc quy tắc chi trả** (+ dòng `-1 = UNKNOWN`) đúng theo Mục 1 đề bài (`1..3` cho `MUA`: 20% / 40% / 70% theo lượng mưa; `4..6` cho `NANG`: 10% [3–4 ngày] / 25% [5–6 ngày] / 50% [≥ 7 ngày]). Nhờ tách quy tắc ra bảng dữ liệu, PJICO có thể điều chỉnh tỷ lệ mà không phải sửa SQL. |

---

### 2.3. `03_fact.sql` — 3 Fact bắt buộc + 2 Fact nâng cao (+5 điểm)

1. **`core.FactWeatherHourly` (Periodic Snapshot – giờ UTC+7):**
   - Grain: `(DateKey, HourKey, LocationKey, SourceKey)`.
   - Mọi khóa ngoại (`DateKey`, `HourKey`, `LocationKey`, `SourceKey`, `DataFlagKey`, `LoadDateKey`) đều `NOT NULL`.
   - Các độ đo (`Temperature_C`, `Dewpoint_C`, `Humidity_Pct`, `Precip_mm`, `WindSpeed_ms`) để `NULL` khi thiếu (không đổi `-999`/`M` thành `0`) để phép `AVG` chính xác.
   - Lưu Degenerate Dimension `BatchId_DD`, mốc giờ gốc `ObservationUtc` và `UpdatedAt`.
2. **`core.FactWeatherDaily` (Periodic Snapshot – ngày UTC+7):**
   - Grain: `(DateKey, LocationKey, SourceKey)`. Lưu `Tmax_C`, `Tmin_C`, `Tavg_C`, `Precip_mm`, `HoursObserved`.
3. **`core.FactPayoutEvent` (Accumulating Snapshot):**
   - Grain: `(ContractKey, EventType, EventStartDateKey)`.
   - Gồm 4 khóa ngoại ngày (`EventStartDateKey`, `EventEndDateKey`, `DetectedDateKey`, `ClosedDateKey`), trong đó đợt nắng đang diễn ra có `ClosedDateKey = 19000101` và `Status = N'Đang theo dõi'`; khi kết thúc mới đóng ngày và chốt tỷ lệ chi trả. Lưu `ContractNo_DD` (Degenerate Dimension).
4. **`core.FactMetarReport` (Nâng cao – Ma trận #18 – Transactional Fact):**
   - Lưu toàn bộ điện văn METAR thô (cả phút `:00`, `:30` và bản tin `COR`) với `RawText` và `RawTextHash` (SHA-1) để Pháp chế đối soát gốc.
5. **`core.FactContractCoverage` (Nâng cao – Ma trận #22 – Factless Fact):**
   - Gồm 3 khóa ngoại ghép `(DateKey, ContractKey, LocationKey)` biểu thị hợp đồng còn hiệu lực theo ngày × điểm, phục vụ bài toán *"Tìm điểm có hợp đồng hiệu lực nhưng không phát sinh chi trả"*.

---

### 2.4. `04_etl.sql` — Bảng điều khiển, Hàm toán học & Stored Procedures Idempotent

#### Bốn bảng điều khiển (`schema etl`)
- `etl.BatchLog`: Lưu vết từng lần chạy (`BatchId`, `JobName`, `Status`: `RUNNING`/`SUCCESS`/`FAILED`, bộ đếm `RowsRead/Inserted/Updated/Skipped/Rejected`, `ErrorMessage`).
- `etl.FileLog`: Lưu thông tin tệp kèm ràng buộc **`UNIQUE (SourceCode, FileHash)`** — thực thi **Lớp 1 chống nạp trùng**.
- `etl.Watermark`: Lưu `LastDataUtc` (giờ mới nhất **có giá trị khác NULL**) và `LookbackHours` (`OM = 72`, `AWC = 24`, `NP = 168`) — thực thi **Lớp 4 chống trùng & đón dữ liệu về muộn**.
- `etl.RejectLog`: Cô lập các bản ghi hợp đồng/thời tiết vi phạm quy tắc nghiệp vụ.

#### Bảy bảng vùng đệm (`schema stg`)

| Bảng | Nguồn | Mỗi dòng là |
| :--- | :--- | :--- |
| `stg.OpenMeteoHourly` | OM (`om_*.json`) | 1 giờ × 1 điểm, gió còn là km/h |
| `stg.AwcMetar` | AWC (`awc_*.xml`) | 1 bản tin METAR, gió còn là knot |
| `stg.IemMetar` | IEM (`iem_*.csv`) | 1 bản tin METAR lịch sử, còn nguyên `M` và `T` |
| `stg.NasaPowerHourly` | NP (`np_*.csv`) | 1 giờ × 1 điểm, còn nguyên `-999` |
| `stg.Contract` | Hợp đồng (`.xlsx`) | 1 dòng trong sheet `HopDong` |
| `stg.Province` | Danh mục (`dm_v1_*`, `dm_v2_*`) | 1 tỉnh × 1 phiên bản danh mục |
| `stg.WardVerification` | Danh mục (`dm_ward_verification_*`) | 1 tỉnh cũ đối chiếu sang tỉnh mới |

- **Vì sao tách khỏi `etl`:** `etl` giữ nhật ký và thủ tục điều khiển, cần lưu lâu dài. `stg` giữ dữ liệu thô tạm thời, xóa trắng được trước mỗi lần nạp bằng `etl.usp_ClearStaging`.
- **Vì sao không có khóa ngoại và cho phép `NULL`:** để dòng xấu vẫn vào được vùng đệm. Việc kiểm tra và làm sạch nằm ở bước `stg → core`.
- `SourceFile` và `LoadedAt` cho biết dòng đến từ tệp nào, nạp lúc nào.
- **Hiện trạng:** bảng đã tạo, các luồng Pentaho vẫn đọc thẳng từ tệp và chưa nối qua `stg`.

#### Hai hàm vô hướng nghiệp vụ (`Scalar Functions`)
1. `etl.fn_HaversineKm(@Lat1, @Lon1, @Lat2, @Lon2)`: Tính khoảng cách cung tròn lớn theo bán kính Trái Đất $R = 6371\text{ km}$ từ 4 điểm N02 tới sân bay `VVCI (20.8230, 106.7270)`:
   - `N02-01` (Hải Phòng – Lê Chân): **5,86 km** ≤ 50 km → `IsStationRepresentative = 1` (dùng METAR VVCI).
   - `N02-02` (Hải Dương): **43,05 km** ≤ 50 km → `IsStationRepresentative = 1` (dùng METAR VVCI).
   - `N02-03` (Thái Bình): **58,34 km** > 50 km → `IsStationRepresentative = 0` (fallback sang OM).
   - `N02-04` (Nam Định): **71,61 km** > 50 km → `IsStationRepresentative = 0` (fallback sang OM).
2. `etl.fn_MagnusHumidity(@TempC, @DewpointC)`: Tính độ ẩm tương đối (%) cho AWC từ nhiệt độ `T` và điểm sương `Td`, kẹp trong `[0, 100]`.

#### Sáu Stored Procedures cốt lõi
1. **`etl.usp_UpsertDimLocation`:** Xử lý SCD Type 1 (`LocationName`, tọa độ/Haversine), Type 2 (mã/tên tỉnh, đóng bản cũ `ExpiryDate = @EffectiveDate, IsCurrent = 0`, mở bản mới `2100-01-01`), và Type 3 (lưu `ProvinceCodePrev`, `ProvinceNamePrev`). Nếu gọi lại cùng `CatalogVersion` + `ProvinceCode` → không tạo dòng thừa (**TC11**).
2. **`etl.usp_UpsertDimContract`:** Cập nhật đè `CustomerName` (**SCD Type 1**) và tách phiên bản mới nếu `SumInsured_VND` thay đổi tại `@EffectiveDate` (**SCD Type 2** – **TC09**).
3. **`etl.usp_UpsertWeatherHourly` (Lớp 3 – Đủ 5 quy tắc ghi đè Mục 9):**
   - Kiểm tra grain `(DateKey, HourKey, LocationKey, SourceKey)`: chưa có → `INSERT`.
   - **Quy tắc 4 (TC07):** Nếu dòng hiện tại thuộc kênh `Định kỳ` mà bản ghi đến thuộc `Lịch sử` → bỏ qua (`SKIPPED`).
   - **Quy tắc 2 & 3 (TC04, TC05):** Dùng `COALESCE(@New, @Old)` cho từng độ đo — giá trị mới `NULL` không đè mất số liệu tốt; ngược lại ô `NULL` cũ (`-999` của NP) sẽ được điền khi dữ liệu thật về sau 1–2 ngày.
   - **Quy tắc 5 (TC06):** Nếu bản tin đến có cờ `Sửa (COR)` thì nâng `DataFlagKey` tương ứng.
   - So sánh sau gộp bằng sentinel `-999.00` (tránh lỗi tràn `DECIMAL(5,2)`): nếu không đổi → trả `@ActionTaken = 'SKIPPED'` (**TC01**); nếu đổi → `UPDATE` cùng `BatchId_DD` mới.
4. **`etl.usp_RecalcWeatherDaily`:** `MERGE` từ `FactWeatherHourly` và áp dụng quy tắc **`>= 20` giờ quan trắc** — nếu số giờ khác `NULL` của nhiệt độ (hoặc mưa) nhỏ hơn `20`, đặt giá trị ngày thành `NULL`.
5. **`etl.usp_RecalcPayoutEvents (@AsOfDate)`:**
   - Lọc dữ liệu nguồn tới `d.FullDate <= @AsOfDate` để mô phỏng chính xác tiến trình từng ngày của Accumulating Snapshot (**Ma trận #20**).
   - **Nhánh `MUA`:** Xoay riêng `OM` và `NP` (không cộng giữa nguồn); cả 2 > 100 mm → `ConfirmedRain_mm = MIN(OM, NP)` (`Đã kích hoạt`); chỉ 1 nguồn > 100 mm → `Cần thẩm định` (0 đ).
   - **Nhánh `NANG` (Gaps-and-Islands):** Chọn `Tmax` theo `IsStationRepresentative` (ưu tiên `METAR` khi `= 1`, fallback `OM`), tính nhóm liên tiếp `DATEADD(DAY, -ROW_NUMBER() OVER (PARTITION BY LocationCode ORDER BY FullDate), FullDate)`, giữ `HAVING COUNT(*) >= 3`. Nếu `EndDate >= DATEADD(DAY, -1, @AsOfDate)` thì `ClosedDateKey = 19000101` (`Đang theo dõi`), ngược lại đóng bằng `EventEndDateKey` (`Đã kích hoạt`).
   - Tra **Point-in-time `DimContract`** (`EventStartDate >= c.EffectiveDate AND < c.ExpiryDate`) để sự kiện trước SĐBS tính STBH cũ, sau SĐBS tính STBH mới (**TC09**).
   - Áp trần **100% `SumInsured_VND`/hợp đồng/năm dương lịch** bằng hàm cửa sổ `SUM(RawPayout_VND) OVER (...)` rồi `MERGE` vào `FactPayoutEvent` (**TC10**).
6. **`etl.usp_RecalcContractCoverage`** & **`etl.usp_UpdateWatermark`:** Sinh bảng Factless `FactContractCoverage` chống trùng bằng `NOT EXISTS`, và cập nhật `etl.Watermark` theo `MAX(ObservationUtc)` **chỉ tính giờ có `Temperature_C IS NOT NULL OR Precip_mm IS NOT NULL`**.

---

### 2.5. `05_mart_views.sql` — 8 Data Mart Views (Không dùng `SELECT *`)

| View | Câu hỏi nghiệp vụ & Kỹ thuật SQL nổi bật |
| :--- | :--- |
| **`mart.vw_ChiTra`** | Nối 4 Role-Playing Views (`EventStart`, `EventEnd`, `Detected`, `Closed`). Tính lũy kế năm `LuyKeNam_VND` trực tiếp trong View bằng `SUM(f.PayoutAmount_VND) OVER (PARTITION BY f.ContractNo_DD, ds.EventStartYear ORDER BY ds.EventStartDate, f.PayoutEventId ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW)` thay vì lưu cột YTD trong Fact. |
| **`mart.vw_MuaLon`** | Xoay `OM` và `NP` bằng `MAX(CASE ...)` thành 2 cột `Mua_OM_mm` và `Mua_NP_mm`, tính `LuongMuaXacNhan_mm = MIN(OM, NP)` và gắn trạng thái `Kích hoạt` / `Cần thẩm định` / `Không kích hoạt`. |
| **`mart.vw_DotNangNong`** | Thực thi thuật toán **Gaps-and-Islands** trên `FactWeatherDaily` kết hợp `IsStationRepresentative`, nối `core.DimPayoutTier` theo số ngày để trả mức chi trả. |
| **`mart.vw_SoSanhNguon`** | Xoay 3 nguồn theo từng giờ VN, tính hiệu nhiệt độ giữa 3 cặp nguồn, gắn cờ `CoLechTren3C = 1` nếu `|\Delta T| > 3^\circ\text{C}`, và truy xuất tên tệp gốc từ `etl.FileLog` qua `BatchId_DD`. |
| **`mart.vw_ThongKeNam`** | **Drill-Across chuẩn Kimball:** Tổng hợp riêng `AggWeather` (từ `FactWeatherDaily`) và `AggPayout` (từ `FactPayoutEvent`) về cùng grain `(Nam, MaDiem)` rồi mới `FULL OUTER JOIN` — tuyệt đối không join trực tiếp hai bảng Fact khác độ hạt. |
| **`mart.vw_BatThuongThang`** | Tính `Baseline5Y` (`2021–2025`) cho từng `(Thang, MaDiem)` và đối chiếu với từng tháng năm `2026` ra `ChenhLechTmax_C`, `ChenhLechMua_mm`. |
| **`mart.vw_ChatLuongDuLieu`** | Nối `FactWeatherHourly`, `core.vDimDate_Load` và `etl.BatchLog` tính `%` đầy đủ trên 24 giờ, độ trễ giờ hiện tại và thống kê số dòng chèn/cập nhật/bỏ qua của lô ETL. |
| **`mart.vw_ThoiTietHienTai`** | Mô phỏng **ODS trên DWH**: dùng `ROW_NUMBER() OVER (PARTITION BY LocationCode, SourceKey ORDER BY ObservationUtc DESC)` với điều kiện `Temperature_C IS NOT NULL` lấy bản tin hợp lệ mới nhất của từng điểm × nguồn. |

---

### 2.6. `06_index.sql` & `07_kiemthu.sql`

- **`06_index.sql`:**
  - **4 Unique Nonclustered Index trên khóa grain (`UX_FactWeatherHourly_Grain`, `UX_FactWeatherDaily_Grain`, `UX_FactPayoutEvent_Grain`, `UX_FactMetarReport_Grain`):** Lưới an toàn cuối cùng ở tầng CSDL.
  - **2 Filtered Unique Index (`UX_DimLocation_Current`, `UX_DimContract_Current` với `WHERE IsCurrent = 1`):** Bảo đảm mỗi mã chỉ có tối đa 1 phiên bản hiện hành.
  - **3 B-tree Index phụ trợ (`IX_*`):** Tăng tốc truy vết `BatchId_DD`, tra cứu giờ mới nhất, và lọc trạng thái chi trả.
  - **`NCCI_FactWeatherHourly` (`NONCLUSTERED COLUMNSTORE INDEX`):** Nén dữ liệu theo cột và chạy **Batch Mode**, giúp giảm ~82,3% trang đọc và ~90,8% thời gian CPU trên tập 525.600 dòng kiểm thử (có sẵn khối truy vấn đo `SET STATISTICS IO, TIME ON` ở cuối tệp).
- **`07_kiemthu.sql`:**
  - **Phần B (`TC01`–`TC11` + `#20`):** Nạp 4 điểm N02 (`v1` & `v2`), hợp đồng SCD1/SCD2, 5 sự kiện mẫu (`271.000.000 đ` gồm Yagi 07/09/2024 `100 tr`, mưa lớn sau SĐBS 18/08/2025 `70 tr`, mưa không đồng thuận 23/07/2024 `Cần thẩm định`, nắng Hải Dương 15–19/06/2025 `75 tr`, nắng Thái Bình 14–16/06/2025 `26 tr`), mô phỏng **TC02** (`UQ_FileLog_Source_Hash`), **TC04** (`-999` về muộn), **TC05** (không đè NULL), **TC06** (`COR` vào `FactMetarReport` & `FactWeatherHourly`), **TC07** (IEM không đè AWC), **TC08** (`BEGIN TRAN` + `RAISERROR` + `ROLLBACK` + `BatchLog FAILED`), **TC09** (SĐBS), **TC10** + **#20** (tiến trình 3 ngày → 5 ngày Đang theo dõi → Đã kích hoạt), **TC11** (chạy lại v2 không sinh trùng).
  - **Phần A:** 4 câu lệnh kiểm tra bắt buộc Mục 9 (`0` dòng trùng và dấu vân tay `SoDong = 482`, `TongLuongMua = 700.80`, `VanTay = -1456685891`).
  - **Phần C:** Các truy vấn minh chứng Ma trận `#16` (`AVG` giữ NULL vs thay `0` trên `Precip_mm`: `1.941274` vs `1.453941`), `#18`, `#22` (`FactContractCoverage`), `#25` (`FK = -1`), `#29` (`DimDataFlag`), `#35` (tỉnh cũ/mới SCD3).

---

## 3. Giải thích 18 tệp Pentaho PDI 9.x & Script PowerShell (`N02/03_pentaho/`)

### 3.1. Tham số hóa (`kettle.properties.sample`) & PowerShell
- Toàn bộ tham số đường dẫn (`STAGING_ROOT`, `CONFIG_LOCATIONS`, `CONFIG_PROVINCE_ABBR`), thông tin DB (`DB_HOST`, `DB_PORT`, `DB_NAME`, `DB_USER`, `DB_PASS`), khoảng lùi (`LOOKBACK_OM_HOURS=72`, `LOOKBACK_AWC_HOURS=24`, `LOOKBACK_NP_HOURS=168`), độ trễ API (`API_DELAY_MS=1200`), tọa độ sân bay neo (`VVCI`, `20.8230`, `106.7270`) đều được tham số hóa — **tuyệt đối không lưu mật khẩu hay đường dẫn cứng trong `.kjb`/`.ktr`**.
- `setup_staging.ps1`: Tạo tự động `C:\staging\_config\` và 4 thư mục con (`inbox\`, `processed\`, `duplicate\`, `error\`) cho cả 6 nhánh (`om`, `awc`, `iem`, `np`, `hopdong`, `danhmuc`), rồi chép `locations.csv` & `province_abbr.csv` vào `_config\`.
- `setup_scheduler.ps1`: Dùng `$PSScriptRoot` để đăng ký 3 tác vụ Windows Task Scheduler gọi `Kitchen.bat`: `PJICO_N02_Extract_AWC_Hourly` (mỗi giờ phút 10), `PJICO_N02_Main_Daily` (05:00 sáng), `PJICO_N02_Extract_Ref_Monthly` (định kỳ).

### 3.2. Sáu Job điều phối (`.kjb`)
1. `J_EXTRACT_AWC.kjb`: Gọi `T_EXTRACT_AWC.ktr` tải METAR XML 24h gần nhất của sân bay `VVCI`.
2. `J_EXTRACT_DAILY.kjb`: Gọi `T_EXTRACT_OM.ktr` rồi `T_EXTRACT_NP.ktr` nối bằng **Unconditional Hop (`<unconditional>Y</unconditional>`)** — đảm bảo OM lỗi không làm dừng NP.
3. `J_EXTRACT_HISTORY.kjb`: Nạp lịch sử 2021–2026 qua `T_EXTRACT_OM.ktr`, `T_EXTRACT_IEM.ktr`, `T_EXTRACT_NP.ktr`.
4. `J_EXTRACT_REF.kjb`: Gọi `T_EXTRACT_PROVINCES.ktr` tải danh mục tỉnh `v1` (63 tỉnh) và `v2` (34 tỉnh).
5. `J_LOAD_CORE.kjb`: Ép chặt thứ tự **Dimension trước, Fact sau**: `T_LOAD_DIM_LOCATION` → `T_LOAD_DIM_CONTRACT` → `T_LOAD_FACT_OM` → `T_LOAD_FACT_AWC` → `T_LOAD_FACT_IEM` → `T_LOAD_FACT_NP` → `T_RECALC_DAILY_PAYOUT` → `Archive Inbox to Processed` (chỉ di chuyển tệp từ `inbox\` sang `processed\yyyyMMdd\` khi toàn bộ các bước trước đều thành công).
6. `J_MAIN.kjb`: Ghi `etl.BatchLog (Status='RUNNING')` → gọi nối tiếp `J_EXTRACT_AWC`, `J_EXTRACT_DAILY`, `J_EXTRACT_REF` với **Unconditional Hop** (cô lập lỗi từng nguồn) → gọi `J_LOAD_CORE` → thành công ghi `SUCCESS`, thất bại rẽ nhánh ghi `FAILED`.

### 3.3. Mười hai Transformation xử lý (`.ktr`)
- **Nhóm Extract (`T_EXTRACT_OM/AWC/IEM/NP/PROVINCES.ktr`):** Tất cả 5 transformation đều có bước **`Delay 1.2s` (`${API_DELAY_MS} = 1200` ms)** trước khi gọi bước `HTTP Client`, ghi tệp nguyên bản vào `inbox/` (hoặc `error/` nếu HTTP ≠ 200), tính mã băm **SHA-1** bằng `Calculator` và ghi `etl.FileLog`. Riêng `T_EXTRACT_NP.ktr` tra cứu `etl.Watermark` qua `DBLookup` để dựng cửa sổ lùi 7 ngày (`168h`).
- **Nhóm Dimension (`T_LOAD_DIM_LOCATION.ktr`, `T_LOAD_DIM_CONTRACT.ktr`):** Đều bật `<unique_connections>Y</unique_connections>`.
  - `T_LOAD_DIM_LOCATION.ktr`: Chuẩn hóa tên tỉnh thô (`Replace`, bỏ dấu Unicode NFD, `đ → d`, khoảng trắng/gạch nối → `_`), tra `province_abbr.csv` (`Resolve Clean Key`), bỏ tiền tố `tinh_/thanh_pho_` ở `v1` (`Strip v1 Codename Prefix`), nạp phiên bản `v1` (`2020-01-01`), sau đó đối chiếu `dm_ward_verification_N02.json` + `dm_v2_*.json` để nạp phiên bản `v2` (`2025-07-01`) qua `etl.usp_UpsertDimLocation`.
  - `T_LOAD_DIM_CONTRACT.ktr`: Đọc `hopdong_N02*.xlsx` (sheet `HopDong`), kiểm tra `NgayHetHan >= NgayHieuLuc` (vi phạm đẩy sang `etl.RejectLog`), sắp xếp theo `NgayCapNhat` và gọi `etl.usp_UpsertDimContract`.
- **Nhóm Fact & Recalc (`T_LOAD_FACT_*.ktr`, `T_RECALC_DAILY_PAYOUT.ktr`):** Toàn bộ bật `<unique_connections>Y</unique_connections>` (chế độ **Transactional** – Lớp 5), thực hiện đổi đơn vị (`km/h ÷ 3.6`, `knot × 0.514444`, `(°F - 32) × 5/9`), tính **Magnus RH** (`AWC`), phân nhánh song song ghi bản tin thô vào `FactMetarReport` + ưu tiên `:00 > :30` và `COR` (`Sort Rows` + `Unique`), cắt header `-END HEADER-` và đổi `-999 -> NULL` (`NP`), đổi `M -> NULL` và `T -> 0` (`IEM`), tra `DimLocation` theo **ngày hiệu lực** (`EffectiveDate <= ObsDate < ExpiryDate`) và gọi `etl.usp_UpsertWeatherHourly` rồi `T_RECALC_DAILY_PAYOUT`.

---

## 4. Dữ liệu mẫu (`N02/04_staging_mau/`) & Dashboard (`N02/05_dashboard/`)

- **`04_staging_mau/`:** Có đủ cấu hình `locations.csv` (giữ nguyên chuỗi thô `ProvinceNameRaw`: `TP. Hải Phòng`, `Hải Dương`, `Thái Bình`, `Nam Định`), `province_abbr.csv`, và **≥ 2 tệp mẫu/thật cho mỗi nguồn** (`om_*`, `awc_*`, `iem_*`, `np_*`, `dm_v1/v2*` + `dm_ward_verification_N02.json`, `hopdong_N02.xlsx` + `hopdong_N02_suadoi.xlsx`) đặt tên đúng chuẩn `{nguồn}_{mã}_{từ}_{đến}_{lúc chạy UTC}.{đuôi}`.
- **`05_dashboard/PJICO_N02_Dashboard.html`:** Giao diện web tĩnh độc lập SVG tương tác, có bộ lọc `MaDiem` và `Nam`, thể hiện đủ 4 khu vực nghiệp vụ (Bồi thường, Mưa lớn đối soát, Nắng nóng + Heat-strip Tmax, Định phí Drill-across Loss Ratio + Bất thường 2026 2-panel, Giám sát độ đầy đủ + 3 nguồn theo giờ + Watermark/BatchLog).
- **`05_dashboard/PJICO_N02_Dashboard.xlsx`:** Workbook Excel 7 sheet kết xuất từ 8 View `mart.*`, trong đó sheet `07_OLAP_PivotTable` chứa bảng **`PT_ChiTra_OLAP`** thực hiện thật đủ 6 phép toán **Slice, Dice, Drill-down (`Nam → NamThang → Ngay`), Roll-up, Pivot và Drill-across**.

---

## 5. Hướng dẫn chạy toàn trình & Kịch bản kiểm thử bảo vệ

### Bước 1: Chuẩn bị thư mục Staging và tệp mẫu
```powershell
powershell -ExecutionPolicy Bypass -File ".\N02\03_pentaho\setup_staging.ps1"
Copy-Item ".\N02\04_staging_mau\om_*.json" "C:\staging\om\inbox\"
Copy-Item ".\N02\04_staging_mau\awc_*.xml" "C:\staging\awc\inbox\"
Copy-Item ".\N02\04_staging_mau\iem_*.csv" "C:\staging\iem\inbox\"
Copy-Item ".\N02\04_staging_mau\np_*.csv" "C:\staging\np\inbox\"
Copy-Item ".\N02\04_staging_mau\hopdong_N02*.xlsx" "C:\staging\hopdong\inbox\"
Copy-Item ".\N02\04_staging_mau\dm_*.json" "C:\staging\danhmuc\inbox\"
```

### Bước 2: Tạo CSDL, Core, ETL, 8 Views, Index & Chạy `TC01–TC11`
```powershell
foreach ($f in @("01_create_db.sql","02_dim.sql","03_fact.sql","04_etl.sql","05_mart_views.sql","06_index.sql","07_kiemthu.sql")) {
    sqlcmd -S localhost -E -b -I -f 65001 -i ".\N02\02_sql\$f"
    if ($LASTEXITCODE -ne 0) { throw "Loi o $f" }
}
```
> *Mẹo bảo vệ đồ án:* Hãy chạy lại riêng `07_kiemthu.sql` thêm một lần nữa ngay trước mặt giảng viên để chứng minh `VanTay = -1456685891`, `SoDong = 482`, `TongLuongMua = 700.80` hoàn toàn bất biến (`TC01`), và cả 3 truy vấn trùng grain đều trả `(0 rows affected)`.

### Bước 3: Chạy luồng Pentaho (`Kitchen.bat` hoặc `Spoon.bat`)
1. Sao chép `N02\03_pentaho\kettle.properties.sample` thành `%USERPROFILE%\.kettle\kettle.properties` và cập nhật `DB_HOST`, `DB_USER`, `DB_PASS` (nếu dùng Windows Authentication, xóa user/pass hoặc bật `IntegratedSecurity` trong connection).
2. Mở `C:\data-integration\Spoon.bat` để trình bày sơ đồ `J_MAIN.kjb` và `J_LOAD_CORE.kjb`, hoặc chạy trực tiếp qua dòng lệnh:
   ```powershell
   & "C:\data-integration\Kitchen.bat" /file:"C:\duong_dan_toi\N02\03_pentaho\J_MAIN.kjb" /level:Basic
   ```

### Bước 4: Kiểm chứng kết quả trên Dashboard & Excel PivotTable
- Mở `N02\05_dashboard\PJICO_N02_Dashboard.html` trên Edge/Chrome, thử lọc riêng điểm `N02-01` hoặc năm `2025`.
- Mở `N02\05_dashboard\PJICO_N02_Dashboard.xlsx`, chuyển tới sheet `07_OLAP_PivotTable` và thao tác thu gọn/mở rộng (`+/-`) từ `2024` → `2024-09` → `2024-09-07` để minh họa Drill-down/Roll-up.
- Xem thêm chi tiết cài đặt môi trường từ con số 0 tại [`README.md`](./README.md) và hướng dẫn vận hành ngắn gọn tại [`HUONG_DAN_THAO_TAC.md`](./HUONG_DAN_THAO_TAC.md).
