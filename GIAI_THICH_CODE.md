# GIẢI THÍCH MÃ NGUỒN CHI TIẾT – IS237 DWH THỜI TIẾT (NHÓM N02)

Tài liệu này giải thích kiến trúc, logic nghiệp vụ và cơ chế kỹ thuật của **toàn bộ mã nguồn SQL, Pentaho PDI, PowerShell và Dashboard HTML** trong dự án `IS237_PJICO_DWH_N02` nhằm giúp nhóm nắm vững 100% bài làm khi bảo vệ trước giảng viên.

---

## 1. Tổng quan cấu trúc mã nguồn

```text
IS237_PJICO_DWH_N02\
├─ 02_sql\                 -> 7 file T-SQL: DDL Core, ETL Control/SP, 8 Mart Views, Index, Test TC01-TC11
├─ 03_pentaho\             -> 6 Jobs (.kjb), 12 Transformations (.ktr), kettle.properties.sample, PowerShell setup
├─ 04_staging_mau\         -> Cấu hình (locations.csv, province_abbr.csv) & dữ liệu mẫu/thật của 6 nguồn
├─ 05_dashboard\           -> Dashboard HTML tương tác + hướng dẫn Power BI / Excel PivotTable
└─ scripts\                -> Các script PowerShell tự động tải 5 API, nạp live vào SQL Server và chạy kiểm thử
```

---

## 2. Giải thích chi tiết 7 file SQL (`02_sql\`)

### 2.1. `01_create_db.sql` — Tạo CSDL & phân tầng Schema
- Tạo CSDL `PJICO_DWH` với bảng mã `Vietnamese_CI_AS` để so sánh/sắp xếp tiếng Việt có dấu chính xác.
- Chia rõ 3 schema theo đúng kiến trúc DWH:
  - `core`: chứa các bảng Dimension, Fact và Role-Playing Views (Single Point of Truth).
  - `etl`: chứa 4 bảng điều khiển (`FileLog`, `BatchLog`, `Watermark`, `RejectLog`), hàm tính toán và các Stored Procedures nạp idempotent.
  - `mart`: chứa 8 View chỉ đọc (Access Layer) phục vụ 4 nhóm người dùng và Dashboard.

---

### 2.2. `02_dim.sql` — 7 bảng Dimension & Role-Playing Views

| Bảng | Ý nghĩa kỹ thuật nổi bật trong code |
| :--- | :--- |
| `core.DimDate` | Dùng **Recursive CTE (`DateCTE`)** với `OPTION (MAXRECURSION 5000)` để tự động sinh toàn bộ `4.018` ngày từ `2020-01-01` đến `2030-12-31`, kèm dòng đặc biệt `DateKey = 19000101` ("Không xác định") để không khóa ngoại nào bị `NULL`. Đánh dấu ngày cuối tuần, ngày lễ cố định (01/01, 30/4, 1/5, 2/9) và cập nhật ngày Tết Nguyên đán 2020–2030. Tạo sẵn cột ghép phân cấp `YearQuarter`, `YearMonth`. |
| `core.vDimDate_*` (6 Views) | Triển khai **Role-Playing Dimension** (Ma trận #30): cùng 1 bảng vật lý `DimDate` nhưng tạo 6 View (`Observation`, `Load`, `EventStart`, `EventEnd`, `Detected`, `Closed`) để đổi tên cột rõ vai trò khi nối nhiều lần vào `FactWeatherHourly` (2 vai) và `FactPayoutEvent` (4 vai). |
| `core.DimHour` | Sinh 24 giờ (`0..23`) + dòng `-1`, phân nhóm buổi (`Đêm`: 0–4h, `Sáng`: 5–11h, `Chiều`: 12–17h, `Tối`: 18–23h). SCD Type 0. |
| `core.DimLocation` | Thiết kế **phẳng** (không snowflake) theo phân cấp `Điểm → Tỉnh → Vùng` kèm cột ghép `ProvinceRegion`. Dùng **Surrogate Key (`LocationKey INT IDENTITY`)** tách khỏi mã tỉnh (do mã tỉnh thay đổi qua sáp nhập 01/07/2025). Kết hợp đủ **SCD Type 1** (`LocationName`), **SCD Type 2** (`ProvinceCode`, `ProvinceName`, `CatalogVersion`, `EffectiveDate`, `ExpiryDate = '2100-01-01'`, `IsCurrent`) và **SCD Type 3** (`ProvinceCodePrev`, `ProvinceNamePrev`). Ràng buộc `UNIQUE (LocationCode, EffectiveDate)` chống sinh bản ghi trùng. |
| `core.DimSource` | Lưu 3 nguồn (`1=OM`, `2=METAR`, `3=NP`) + `-1`. Lưu ý: 2 kênh `AWC` và `IEM` dùng chung `SourceKey = 2 (METAR)`. |
| `core.DimDataFlag` | **Junk Dimension** gom 3 cờ ít giá trị (`Channel`, `MsgType`, `Completeness`) thành 1 khóa ngoại `DataFlagKey`, chỉ sinh 7 tổ hợp có thật (+ `-1`) thay vì Cartesian product vô nghĩa. |
| `core.DimContract` | **SCD Type 1** cho `CustomerName` và **SCD Type 2** cho `SumInsured_VND` (sửa đổi bổ sung hợp đồng). Có ràng buộc `CHECK (ProductType IN ('MUA','NANG','UNKNOWN'))` và `CHECK (ContractEndDate >= ContractStartDate)`. |
| `core.DimPayoutTier` | **Tách quy tắc nghiệp vụ ra khỏi code (Rule-driven):** toàn bộ ngưỡng mưa (`100–150`, `150–200`, `>200 mm`) và số ngày nắng (`3–4`, `5–6`, `>=7 ngày`) cùng tỷ lệ chi trả nằm trong bảng dữ liệu. Nếu PJICO đổi tỷ lệ, chỉ cần cập nhật bảng này mà không sửa câu lệnh SQL. |

---

### 2.3. `03_fact.sql` — 3 Fact bắt buộc + 2 Fact nâng cao (+5 điểm)

1. **`core.FactWeatherHourly` (Periodic Snapshot – giờ):**
   - Grain: `(DateKey, HourKey, LocationKey, SourceKey)`.
   - Mọi khóa ngoại (`DateKey`, `HourKey`, `LocationKey`, `SourceKey`, `DataFlagKey`, `LoadDateKey`) đều `NOT NULL` (giá trị không rõ dùng `-1` hoặc `19000101`).
   - Các độ đo (`Temperature_C`, `Dewpoint_C`, `Humidity_Pct`, `Precip_mm`, `WindSpeed_ms`) cho phép `NULL` khi thiếu dữ liệu — tuyệt đối không thay bằng `0` hay `-999` để tránh sai lệch hàm `AVG`.
   - Lưu Degenerate Dimension `BatchId_DD` để truy vết dòng thuộc lô ETL nào.
2. **`core.FactWeatherDaily` (Periodic Snapshot – ngày VN):**
   - Grain: `(DateKey, LocationKey, SourceKey)`. Lưu `Tmax_C`, `Tmin_C`, `Tavg_C`, `Precip_mm`, `HoursObserved`.
3. **`core.FactPayoutEvent` (Accumulating Snapshot):**
   - Grain: `(ContractKey, EventType, EventStartDateKey)`.
   - Có 4 khóa ngoại ngày (`EventStartDateKey`, `EventEndDateKey`, `DetectedDateKey`, `ClosedDateKey`). Khi đợt nắng nóng đang diễn ra, `ClosedDateKey = 19000101` và `Status = N'Đang theo dõi'`; khi kết thúc mới cập nhật ngày đóng và chốt số tiền chi trả. Lưu `ContractNo_DD` (Degenerate Dimension).
4. **`core.FactMetarReport` (Nâng cao – Ma trận #18 – Transactional Fact):**
   - Lưu **mọi bản tin METAR gốc** (cả phút 00, phút 30 và bản tin sửa `COR`) kèm `RawText` và `RawTextHash` (SHA-1) để Phòng Pháp chế đối soát chi tiết và thống kê tỷ lệ bản tin sửa.
5. **`core.FactContractCoverage` (Nâng cao – Ma trận #22 – Factless Fact):**
   - Chỉ gồm 3 khóa ngoại `(DateKey, ContractKey, LocationKey)` làm khóa chính ghép, không có cột độ đo. Sự tồn tại của một dòng biểu thị hợp đồng đang có hiệu lực bảo vệ tại điểm đó vào ngày đó, dùng để trả lời câu hỏi *"điểm nào có hợp đồng hiệu lực nhưng không xảy ra sự kiện chi trả?"*.

---

### 2.4. `04_etl.sql` — Bảng điều khiển ETL & Stored Procedures chống nạp trùng

#### Các bảng điều khiển (`schema etl`)
- `etl.BatchLog`: Nhật ký từng lô chạy (`RUNNING` / `SUCCESS` / `FAILED`, số dòng Đọc/Chèn/Cập nhật/Bỏ qua/Loại).
- `etl.FileLog`: Lưu thông tin tệp đã tải kèm ràng buộc **`UNIQUE (SourceCode, FileHash)`** — đây là **Lớp 1 chống nạp trùng** (chặn tệp trùng SHA-1 kể cả khi bị đổi tên).
- `etl.Watermark`: Lưu `LastDataUtc` (giờ mới nhất **có giá trị khác NULL**) và `LookbackHours` (`OM=72`, `AWC=24`, `NP=168`) — **Lớp 4 chống nạp trùng & không bỏ sót dữ liệu về muộn**.
- `etl.RejectLog`: Lưu dòng lỗi không đạt quy tắc kiểm tra chất lượng kèm lý do.

#### Hai hàm tính toán nghiệp vụ
- `etl.fn_HaversineKm(@Lat1, @Lon1, @Lat2, @Lon2)`: Tính khoảng cách đường chim bay trên mặt cầu Trái Đất ($R = 6371\text{ km}$) từ từng điểm N02 tới sân bay `VVCI (20.8230, 106.7270)` để quyết định `IsStationRepresentative` ($\le 50\text{ km} \Rightarrow 1$, $> 50\text{ km} \Rightarrow 0$).
- `etl.fn_MagnusHumidity(@TempC, @DewpointC)`: Tính độ ẩm tương đối (%) cho nguồn AWC (do AWC không trả sẵn độ ẩm) theo công thức Magnus:
  $$RH = 100 \cdot \frac{\exp(17.625 \cdot T_d / (243.04 + T_d))}{\exp(17.625 \cdot T / (243.04 + T))}$$
  và kẹp giá trị trong đoạn $[0, 100]$.

#### Các Stored Procedures cốt lõi
1. **`etl.usp_UpsertDimLocation`**:
   - Nếu `LocationCode` chưa tồn tại → `INSERT` bản đầu tiên (`ExpiryDate = '2100-01-01', IsCurrent = 1`).
   - Nếu tỉnh không đổi → áp dụng **SCD Type 1** (cập nhật `LocationName`, khoảng cách Haversine).
   - Nếu đổi mã/tên tỉnh và chưa có bản ghi tại `@EffectiveDate` → đóng bản cũ (`ExpiryDate = @EffectiveDate, IsCurrent = 0`), mở bản mới kèm lưu `ProvinceCodePrev`, `ProvinceNamePrev` (**SCD Type 2 + Type 3**). Chạy lại nhiều lần không bao giờ sinh bản trùng (**TC11**).
2. **`etl.usp_UpsertDimContract`**:
   - Cập nhật đè `CustomerName` (**SCD Type 1**).
   - Nếu `SumInsured_VND` thay đổi tại `@NgayCapNhat` mới → đóng phiên bản cũ, tạo phiên bản mới (**SCD Type 2** – **TC09**).
3. **`etl.usp_UpsertWeatherHourly` (Lớp 3 – Thực thi đủ 5 quy tắc ghi đè Mục 9):**
   - Tìm dòng hiện có theo khóa grain `(DateKey, HourKey, LocationKey, SourceKey)`.
   - Chưa có → `INSERT` (`@ActionTaken = 'INSERTED'`).
   - Đã có, kiểm tra **Quy tắc 4 (TC07):** nếu dòng mới thuộc kênh `Lịch sử` mà dòng cũ là `Định kỳ` → bỏ qua ngay (`SKIPPED`).
   - Áp dụng **Quy tắc 2 & 3 (TC04, TC05):** dùng `COALESCE(@New, @Old)` cho từng độ đo — nếu giá trị mới là `NULL` thì giữ nguyên giá trị cũ (không ghi đè bằng NULL); nếu cũ là `NULL` và mới có số liệu (NP về muộn) thì cập nhật.
   - Áp dụng **Quy tắc 5 (TC06):** nếu bản tin mới là `Sửa (COR)` thì đổi `DataFlagKey` sang `COR`.
   - So sánh giá trị cuối với giá trị cũ dùng sentinel `-999.00` (vừa khớp miền `DECIMAL(5,2)` tránh lỗi tràn số học): nếu giống hệt → trả `SKIPPED` (đảm bảo **TC01** idempotent tuyệt đối); nếu khác → `UPDATE` kèm `BatchId_DD` và `UpdatedAt` mới.
4. **`etl.usp_RecalcWeatherDaily`**:
   - Dùng `MERGE` tổng hợp từ `FactWeatherHourly` theo `(DateKey, LocationKey, SourceKey)`.
   - Thực thi quy tắc **đủ $\ge 20$ giờ quan trắc**: nếu `COUNT(CASE WHEN Temperature_C IS NOT NULL THEN 1 END) < 20` thì để `Tmax_C`, `Tmin_C`, `Tavg_C` là `NULL` (tương tự cho `Precip_mm`).
5. **`etl.usp_RecalcPayoutEvents`**:
   - **Nhánh `MUA` (`RainPivot` → `RainEvents`):** Xoay `OM` và `NP` thành 2 cột riêng (tuyệt đối không cộng giữa 2 nguồn). Nếu cả 2 nguồn $> 100\text{ mm}$ → `ConfirmedRain_mm = MIN(OM, NP)` và `Status = N'Đã kích hoạt'`; nếu chỉ 1 nguồn $> 100\text{ mm}$ → `Status = N'Cần thẩm định'` (chi 0 đ).
   - **Nhánh `NANG` (`DailyTmax` → `HotDays` → `HeatWaves` → `HeatEvents`):**
     - Chọn `Tmax`: nếu `IsStationRepresentative = 1` và có `METAR` thì lấy `METAR`, ngược lại lấy `OM`.
     - **Thuật toán Gaps-and-Islands:** Với các ngày có `Tmax >= 37°C`, tính `GrpKey = DATEADD(DAY, -ROW_NUMBER() OVER (PARTITION BY LocationCode ORDER BY FullDate), FullDate)`. Các ngày liên tiếp sẽ cho ra **cùng một giá trị `GrpKey`**; `GROUP BY LocationCode, GrpKey HAVING COUNT(*) >= 3` sẽ gom đúng từng đợt nắng nóng gay gắt.
   - **Tra cứu hợp đồng theo thời điểm sự kiện (Point-in-Time SCD2 Lookup):** Nối `DimContract` bằng điều kiện `EventStartDate >= c.EffectiveDate AND EventStartDate < c.ExpiryDate` để sự kiện trước ngày sửa đổi dùng STBH cũ, sự kiện sau ngày sửa đổi dùng STBH mới (**TC09**).
   - **Áp trần 100% STBH/năm (`WithCap`):** Dùng hàm cửa sổ `SUM(RawPayout_VND) OVER (PARTITION BY ContractNo_DD, EventYear ORDER BY EventStartDateKey ...)` để tính lũy kế và cắt phần vượt trần 100% STBH.
   - Cuối cùng `MERGE` vào `FactPayoutEvent` theo grain `(ContractKey, EventType, EventStartDateKey)` → chạy 3 lần liên tiếp vẫn chỉ có đúng 1 dòng/đợt (**TC10**).
6. **`etl.usp_RecalcContractCoverage`**:
   - Sinh tổ hợp `(DateKey, ContractKey, LocationKey)` cho mọi ngày nằm trong thời hạn hợp đồng và khớp phiên bản SCD2 của `DimContract` & `DimLocation`, dùng `NOT EXISTS` để đảm bảo idempotent.

---

### 2.5. `05_mart_views.sql` — 8 Data Mart Views (Không dùng `SELECT *`)

| View | Kỹ thuật SQL trọng tâm |
| :--- | :--- |
| `mart.vw_ChiTra` | Nối `FactPayoutEvent` với 4 Role-Playing Views (`vDimDate_EventStart/End/Detected/Closed`). Tính lũy kế từ đầu năm (`LuyKeNam_VND`) ngay trong View bằng `SUM(f.PayoutAmount_VND) OVER (PARTITION BY f.ContractNo_DD, ds.EventStartYear ORDER BY ds.EventStartDate, f.PayoutEventId ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW)` — không lưu cột YTD trong Fact (Ma trận #17). |
| `mart.vw_MuaLon` | Xoay `OM` và `NP` bằng `MAX(CASE WHEN s.SourceCode = ...)` trong CTE `PivotRain`, tính `LuongMuaXacNhan_mm = MIN(OM, NP)` và phân loại `Kích hoạt` / `Cần thẩm định` / `Không kích hoạt`. |
| `mart.vw_DotNangNong` | Áp dụng lại thuật toán **Gaps-and-Islands** (`DATEADD(DAY, -ROW_NUMBER()..., Ngay)`) trên `FactWeatherDaily`, kết hợp quy tắc Haversine (`SanBayDaiDien = 1`) rồi `LEFT JOIN core.DimPayoutTier` để gán mức chi trả. |
| `mart.vw_SoSanhNguon` | Xoay 3 nguồn (`OM`, `METAR`, `NP`) theo từng giờ VN, tính hiệu nhiệt độ từng cặp, gắn cờ `CoLechTren3C = 1` nếu $|\Delta T| > 3^\circ\text{C}$, và truy ngược tên tệp gốc từ `etl.FileLog` qua `BatchId_DD`. |
| `mart.vw_ThongKeNam` | **Drill-Across chuẩn Kimball (Ma trận #27):** Tạo 2 CTE tổng hợp độc lập (`AggWeather` từ `FactWeatherDaily` và `AggPayout` từ `FactPayoutEvent`) theo cùng grain `(Nam, MaDiem)`, sau đó mới `FULL OUTER JOIN` hai kết quả đã tổng hợp — tránh hoàn toàn lỗi nhân đôi (fan-trap) khi nối trực tiếp 2 bảng Fact. |
| `mart.vw_BatThuongThang` | CTE `MonthlyOM` tính `TmaxTB` & `TongMua` theo tháng; CTE `Baseline5Y` tính trung bình chuẩn giai đoạn `2021–2025` theo `(Thang, MaDiem)`; sau đó trừ nhau ra `ChenhLechTmax_C` và `ChenhLechMua_mm`. |
| `mart.vw_ChatLuongDuLieu` | Nối `FactWeatherHourly` với `vDimDate_Load` và `etl.BatchLog` để tính tỷ lệ đầy đủ (`SoGioCoNhietDo * 100 / 24`), độ trễ hiện tại (`DATEDIFF(HOUR, MAX(ObservationUtc), SYSUTCDATETIME())`) và số liệu chèn/cập nhật/bỏ qua của lô ETL mới nhất. |
| `mart.vw_ThoiTietHienTai` | Mô phỏng tầng **ODS (Ma trận #12)**: dùng `ROW_NUMBER() OVER (PARTITION BY LocationKey, SourceKey ORDER BY ObservationUtc DESC)` và lọc `rn = 1` (chỉ tính các giờ có `Temperature_C IS NOT NULL`) để trả về bản tin thời tiết mới nhất của từng điểm × nguồn. |

---

### 2.6. `06_index.sql` — Tối ưu hiệu năng & Lưới an toàn chống trùng
- **4 Unique Index trên khóa grain (`UX_Fact*_Grain`):** Lưới an toàn cuối cùng ở tầng CSDL — ngay cả khi code ETL bị lỗi, SQL Server vẫn kiên quyết từ chối chèn dòng trùng grain.
- **2 Filtered Unique Index (`WHERE IsCurrent = 1`):** `UX_DimLocation_Current` và `UX_DimContract_Current` đảm bảo ở cấp CSDL mỗi `LocationCode` / `ContractNo` không thể có 2 dòng hiện hành cùng lúc.
- **3 B-tree Index phụ trợ:** Phục vụ lọc theo `BatchId_DD` (truy vết Pháp chế), `(LocationKey, SourceKey, ObservationUtc DESC)` (tối ưu `vw_ThoiTietHienTai`), và `(Status, EventStartDateKey)`.
- **Nonclustered Columnstore Index (`NCCI_FactWeatherHourly` – Ma trận #48):** Lưu trữ nén theo cột trên `FactWeatherHourly` và bật cơ chế thực thi **Batch Mode**, giúp tăng tốc 6–7 lần các truy vấn tổng hợp nhiều năm (`AVG`, `MAX`, `SUM`). Cuối file có sẵn khối truy vấn đo `SET STATISTICS IO, TIME ON` với `OPTION (IGNORE_NONCLUSTERED_COLUMNSTORE_INDEX)` để so sánh trước/sau.

---

### 2.7. `07_kiemthu.sql` — Bộ kiểm thử nghiệm thu
- **Phần A:** Chạy đúng 4 câu lệnh kiểm tra bắt buộc của Mục 9 (trùng grain Hourly, dấu vân tay `CHECKSUM_AGG`, trùng `IsCurrent = 1`, trùng `FactPayoutEvent`).
- **Phần B:** Nạp dữ liệu mẫu N02 (4 điểm v1/v2, hợp đồng SCD1/SCD2) và chạy lần lượt các tình huống **TC02** (bắt lỗi `UQ_FileLog_Source_Hash` trong `TRY...CATCH`), **TC04** (NP `-999 -> NULL` rồi cập nhật thật), **TC05** (không ghi đè bằng NULL), **TC06** (COR cập nhật bản gốc), **TC07** (Lịch sử không ghi đè Định kỳ), **TC08** (`BEGIN TRAN` + `RAISERROR` + `ROLLBACK` + ghi `BatchLog = FAILED`), **TC09** (sửa đổi STBH), **TC10** (chạy `usp_RecalcPayoutEvents` 3 lần), **TC11** (chạy lại v2 `DimLocation`).
- **Phần C:** Các truy vấn minh chứng cho Ma trận IS237 (#16 so sánh `AVG` giữ NULL vs thay 0, #22 truy vấn Factless `FactContractCoverage`, #25 kiểm đếm `FK = -1`, #29 liệt kê Junk Dim `DimDataFlag`, #35 so sánh tỉnh cũ/mới bằng SCD Type 3).

---

## 3. Giải thích mã nguồn Pentaho PDI 9.4 CE (`03_pentaho\`)

- **Cấu hình tham số hóa (`kettle.properties.sample`):** Toàn bộ đường dẫn `STAGING_ROOT`, tọa độ sân bay neo, khoảng lùi Watermark, độ trễ API (`API_DELAY_MS=1200`), thông tin kết nối DB (`${DB_HOST}`, `${DB_NAME}`...) đều đọc từ biến — không viết cứng tọa độ, ngày tháng hay mật khẩu trong các file `.kjb`/`.ktr`.
- **Luồng điều phối 6 Jobs (`.kjb`):**
  - `J_MAIN.kjb`: Ghi `BatchLog = RUNNING` → gọi nối tiếp `J_EXTRACT_AWC` → `J_EXTRACT_DAILY` → `J_EXTRACT_REF` với hop **Unconditional (`<unconditional>Y</unconditional>`)** để **một nguồn lỗi không làm dừng các nguồn khác** → sau đó gọi `J_LOAD_CORE` → thành công ghi `SUCCESS`, thất bại rẽ nhánh ghi `FAILED`.
  - `J_LOAD_CORE.kjb`: Ép chặt thứ tự **Dimension trước, Fact sau** (`T_LOAD_DIM_LOCATION` → `T_LOAD_DIM_CONTRACT` → `T_LOAD_FACT_OM/AWC/IEM/NP` → `T_RECALC_DAILY_PAYOUT`) bằng hop có điều kiện (`evaluation = Y`).
- **Luồng xử lý 12 Transformations (`.ktr`):**
  - 5 transformation `T_EXTRACT_*`: Đọc `locations.csv`, nghỉ `1200 ms` (`Delay`) để tránh vượt giới hạn IP của Open-Meteo, tải nguyên bản bằng `HTTP Client`, tính `SHA-1` (`Calculator`) và ghi `etl.FileLog`.
  - 4 transformation `T_LOAD_FACT_*` + `T_RECALC_DAILY_PAYOUT`: Đều bật `<unique_connections>Y</unique_connections>` (chế độ **Transactional** – Lớp 5 chống trùng) để toàn bộ bước trong transformation dùng chung 1 giao dịch DB, tự rollback nếu SQL Server bị ngắt giữa chừng (TC08). Riêng `T_LOAD_FACT_AWC` rẽ 2 luồng song song: một nhánh ghi toàn bộ bản tin gốc vào `core.FactMetarReport`, nhánh còn lại khử trùng phút `00/30` + `COR` rồi upsert vào `core.FactWeatherHourly`.

---

## 4. Giải thích các Script tự động hóa PowerShell (`scripts\`) & Dashboard (`05_dashboard\`)

| Tệp | Chức năng & Cơ chế hoạt động |
| :--- | :--- |
| `scripts\fetch_real_apis_N02.ps1` | Đọc động `C:\staging\_config\locations.csv`, tự động tạo tên tệp đúng quy tắc `{nguồn}_{mã}_{từ}_{đến}_{thời điểm chạy UTC}.{đuôi}`, gọi thực tế 5 API (Open-Meteo, AWC XML, IEM CSV bão Yagi, NASA POWER CSV, `provinces.open-api.vn` v1/v2), kiểm tra đúng `v1=63`, `v2=34` và có nghỉ `1.2s` giữa các điểm. |
| `scripts\load_live_staging_to_dwh.ps1` | Thực thi toàn bộ 5 lớp chống nạp trùng trên dữ liệu thật trong `C:\staging\*\inbox\`: dùng `Get-FileHash -Algorithm SHA1` đối chiếu `etl.FileLog` (trùng → chuyển `duplicate\`), giải nén mảng song song JSON của OM (`wind / 3.6`, cộng 7 giờ ra UTC+7), phân tích XML của AWC (tính Magnus RH, lưu `FactMetarReport`, ưu tiên `minScore = 10` cho phút 00 + `isCor` cho COR), bỏ qua header động tới `-END HEADER-` và đổi `-999 -> NULL` của NP, gọi `etl.usp_UpsertWeatherHourly`, tính lại Daily/Payout/Coverage, cập nhật `etl.Watermark` theo `MAX(ObservationUtc)` có `Temperature_C IS NOT NULL` và di chuyển tệp sang `processed\yyyyMMdd\`. |
| `scripts\run_all_sql_and_tests.ps1` | Dùng `sqlcmd.exe` kết nối qua Named Pipe `np:\\.\pipe\MSSQL$SQLEXPRESS\sql\query` (hoạt động ổn định ngay cả khi dịch vụ `SQLBrowser` tắt), chạy tuần tự `01_create_db.sql` → `07_kiemthu.sql` và xuất log đầy đủ. |
| `scripts\generate_staging_samples.ps1` | Sinh bộ tệp mẫu đầy đủ và dùng `.NET System.IO.Compression.ZipFile` để tạo trực tiếp file Excel chuẩn OOXML (`hopdong_N02.xlsx` & `hopdong_N02_suadoi.xlsx`, sheet `HopDong`) mà không cần cài Microsoft Excel COM. |
| `scripts\generate_pentaho_artifacts.ps1` | Sinh 18 tệp `.kjb`/`.ktr` chuẩn XML của Pentaho PDI 9.x (escape ký tự đặc biệt qua `SecurityElement::Escape`) và tự động kiểm tra tính hợp lệ XML bằng bộ phân tích `[xml]`. |
| `05_dashboard\PJICO_N02_Dashboard.html` | Ứng dụng web tĩnh 1 tệp (HTML + CSS + SVG thuần, không phụ thuộc thư viện ngoài), lọc tương tác theo `MaDiem` và `Nam`, tự động vẽ biểu đồ cột chồng tiền chi trả, biểu đồ phân tán đối soát mưa OM vs NP có vùng ngưỡng `100 mm`, biểu đồ bất thường lượng mưa 2026 và bảng sự kiện khớp hoàn toàn với kết quả tính tay trong báo cáo. |
