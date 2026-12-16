/* ============================================================================
   IS237 - KHO DU LIEU (DATA WAREHOUSE) - NHOM N02 (PJICO THOI TIET)
   File: 02_dim.sql
   Muc dich: Tao 7 bang Dimension, nap dong -1 / 19000101 "Khong xac dinh",
             sinh DimDate (2020-2030 + ngay le VN), DimHour, DimSource,
             DimPayoutTier, DimDataFlag, DimLocation (N02), DimContract
             va cac Role-Playing Views cho DimDate.
   ============================================================================ */

USE PJICO_DWH;
GO
SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO

/* ============================================================================
   1. core.DimDate (SCD Type 0, Conformed & Role-Playing Dimension)
   ============================================================================ */
IF OBJECT_ID(N'core.DimDate', N'U') IS NULL
BEGIN
    CREATE TABLE core.DimDate (
        DateKey         INT           NOT NULL CONSTRAINT PK_DimDate PRIMARY KEY, -- YYYYMMDD
        FullDate        DATE          NOT NULL,
        DayOfMonth      TINYINT       NOT NULL,
        DayOfWeekNum    TINYINT       NOT NULL, -- 1 = Chu Nhat .. 7 = Thu Bay (hoac ISO 1..7)
        DayOfWeekName   NVARCHAR(20)  NOT NULL,
        WeekOfYear      TINYINT       NOT NULL,
        MonthNum        TINYINT       NOT NULL,
        MonthName       NVARCHAR(20)  NOT NULL,
        QuarterNum      TINYINT       NOT NULL,
        YearNum         SMALLINT      NOT NULL,
        YearQuarter     CHAR(7)       NOT NULL, -- VD: 2025-Q2 (Hierarchy ghep)
        YearMonth       CHAR(7)       NOT NULL, -- VD: 2025-06 (Hierarchy ghep)
        IsWeekend       BIT           NOT NULL,
        IsHoliday       BIT           NOT NULL,
        HolidayName     NVARCHAR(100) NULL
    );
END
GO

-- Dong Unknown 19000101 (khong de FK NULL)
IF NOT EXISTS (SELECT 1 FROM core.DimDate WHERE DateKey = 19000101)
BEGIN
    INSERT INTO core.DimDate (
        DateKey, FullDate, DayOfMonth, DayOfWeekNum, DayOfWeekName,
        WeekOfYear, MonthNum, MonthName, QuarterNum, YearNum,
        YearQuarter, YearMonth, IsWeekend, IsHoliday, HolidayName
    )
    VALUES (
        19000101, '1900-01-01', 1, 1, N'Không xác định',
        1, 1, N'Không xác định', 1, 1900,
        '1900-Q1', '1900-01', 0, 0, N'Không xác định'
    );
END
GO

-- Sinh ngay 2020-01-01 -> 2030-12-31
;WITH DateCTE AS (
    SELECT CAST('2020-01-01' AS DATE) AS d
    UNION ALL
    SELECT DATEADD(DAY, 1, d)
    FROM DateCTE
    WHERE d < '2030-12-31'
)
INSERT INTO core.DimDate (
    DateKey, FullDate, DayOfMonth, DayOfWeekNum, DayOfWeekName,
    WeekOfYear, MonthNum, MonthName, QuarterNum, YearNum,
    YearQuarter, YearMonth, IsWeekend, IsHoliday, HolidayName
)
SELECT
    CAST(CONVERT(CHAR(8), d, 112) AS INT) AS DateKey,
    d AS FullDate,
    DATEPART(DAY, d) AS DayOfMonth,
    ((DATEDIFF(DAY, '1900-01-01', d) % 7) + 1) AS DayOfWeekNum, -- 1=Thu 2 .. 7=Chu Nhat
    CASE ((DATEDIFF(DAY, '1900-01-01', d) % 7) + 1)
        WHEN 1 THEN N'Thứ Hai'
        WHEN 2 THEN N'Thứ Ba'
        WHEN 3 THEN N'Thứ Tư'
        WHEN 4 THEN N'Thứ Năm'
        WHEN 5 THEN N'Thứ Sáu'
        WHEN 6 THEN N'Thứ Bảy'
        WHEN 7 THEN N'Chủ Nhật'
    END AS DayOfWeekName,
    DATEPART(ISO_WEEK, d) AS WeekOfYear,
    DATEPART(MONTH, d) AS MonthNum,
    N'Tháng ' + CAST(DATEPART(MONTH, d) AS NVARCHAR(2)) AS MonthName,
    DATEPART(QUARTER, d) AS QuarterNum,
    DATEPART(YEAR, d) AS YearNum,
    CAST(DATEPART(YEAR, d) AS CHAR(4)) + '-Q' + CAST(DATEPART(QUARTER, d) AS CHAR(1)) AS YearQuarter,
    CONVERT(CHAR(7), d, 120) AS YearMonth,
    CASE WHEN ((DATEDIFF(DAY, '1900-01-01', d) % 7) + 1) IN (6, 7) THEN 1 ELSE 0 END AS IsWeekend,
    CASE
        WHEN (MONTH(d) = 1 AND DAY(d) = 1) THEN 1
        WHEN (MONTH(d) = 4 AND DAY(d) = 30) THEN 1
        WHEN (MONTH(d) = 5 AND DAY(d) = 1) THEN 1
        WHEN (MONTH(d) = 9 AND DAY(d) = 2) THEN 1
        ELSE 0
    END AS IsHoliday,
    CASE
        WHEN (MONTH(d) = 1 AND DAY(d) = 1) THEN N'Tết Dương lịch'
        WHEN (MONTH(d) = 4 AND DAY(d) = 30) THEN N'Ngày Giải phóng miền Nam (30/4)'
        WHEN (MONTH(d) = 5 AND DAY(d) = 1) THEN N'Ngày Quốc tế Lao động (1/5)'
        WHEN (MONTH(d) = 9 AND DAY(d) = 2) THEN N'Ngày Quốc khánh (2/9)'
        ELSE NULL
    END AS HolidayName
FROM DateCTE
WHERE NOT EXISTS (
    SELECT 1 FROM core.DimDate x WHERE x.DateKey = CAST(CONVERT(CHAR(8), d, 112) AS INT)
)
OPTION (MAXRECURSION 5000);
GO

-- Cap nhat cac ngay Tet Nguyen dan (Mung 1 - Mung 5 Am lich, 2020-2030)
UPDATE core.DimDate
SET IsHoliday = 1, HolidayName = N'Tết Nguyên đán'
WHERE FullDate IN (
    -- 2020
    '2020-01-25','2020-01-26','2020-01-27','2020-01-28','2020-01-29',
    -- 2021
    '2021-02-12','2021-02-13','2021-02-14','2021-02-15','2021-02-16',
    -- 2022
    '2022-02-01','2022-02-02','2022-02-03','2022-02-04','2022-02-05',
    -- 2023
    '2023-01-22','2023-01-23','2023-01-24','2023-01-25','2023-01-26',
    -- 2024
    '2024-02-10','2024-02-11','2024-02-12','2024-02-13','2024-02-14',
    -- 2025
    '2025-01-29','2025-01-30','2025-01-31','2025-02-01','2025-02-02',
    -- 2026
    '2026-02-17','2026-02-18','2026-02-19','2026-02-20','2026-02-21',
    -- 2027
    '2027-02-06','2027-02-07','2027-02-08','2027-02-09','2027-02-10',
    -- 2028
    '2028-01-26','2028-01-27','2028-01-28','2028-01-29','2028-01-30',
    -- 2029
    '2029-02-13','2029-02-14','2029-02-15','2029-02-16','2029-02-17',
    -- 2030
    '2030-02-03','2030-02-04','2030-02-05','2030-02-06','2030-02-07'
);
GO

/* Role-Playing Views tren core.DimDate (Ma tran #30) */
IF OBJECT_ID(N'core.vDimDate_Observation', N'V') IS NOT NULL
    DROP VIEW core.vDimDate_Observation;
GO
CREATE VIEW core.vDimDate_Observation AS
SELECT DateKey, FullDate, DayOfMonth, DayOfWeekNum, DayOfWeekName, WeekOfYear,
       MonthNum, MonthName, QuarterNum, YearNum, YearQuarter, YearMonth, IsWeekend, IsHoliday, HolidayName
FROM core.DimDate;
GO

IF OBJECT_ID(N'core.vDimDate_Load', N'V') IS NOT NULL
    DROP VIEW core.vDimDate_Load;
GO
CREATE VIEW core.vDimDate_Load AS
SELECT DateKey AS LoadDateKey, FullDate AS LoadDate, YearMonth AS LoadYearMonth, YearNum AS LoadYear
FROM core.DimDate;
GO

IF OBJECT_ID(N'core.vDimDate_EventStart', N'V') IS NOT NULL
    DROP VIEW core.vDimDate_EventStart;
GO
CREATE VIEW core.vDimDate_EventStart AS
SELECT DateKey AS EventStartDateKey, FullDate AS EventStartDate, YearMonth AS EventStartYearMonth, YearNum AS EventStartYear
FROM core.DimDate;
GO

IF OBJECT_ID(N'core.vDimDate_EventEnd', N'V') IS NOT NULL
    DROP VIEW core.vDimDate_EventEnd;
GO
CREATE VIEW core.vDimDate_EventEnd AS
SELECT DateKey AS EventEndDateKey, FullDate AS EventEndDate, YearMonth AS EventEndYearMonth, YearNum AS EventEndYear
FROM core.DimDate;
GO

IF OBJECT_ID(N'core.vDimDate_Detected', N'V') IS NOT NULL
    DROP VIEW core.vDimDate_Detected;
GO
CREATE VIEW core.vDimDate_Detected AS
SELECT DateKey AS DetectedDateKey, FullDate AS DetectedDate
FROM core.DimDate;
GO

IF OBJECT_ID(N'core.vDimDate_Closed', N'V') IS NOT NULL
    DROP VIEW core.vDimDate_Closed;
GO
CREATE VIEW core.vDimDate_Closed AS
SELECT DateKey AS ClosedDateKey, FullDate AS ClosedDate
FROM core.DimDate;
GO

/* ============================================================================
   2. core.DimHour (SCD Type 0)
   ============================================================================ */
IF OBJECT_ID(N'core.DimHour', N'U') IS NULL
BEGIN
    CREATE TABLE core.DimHour (
        HourKey     INT          NOT NULL CONSTRAINT PK_DimHour PRIMARY KEY, -- -1, 0..23
        HourLabel   NVARCHAR(20) NOT NULL, -- '00:00'..'23:00'
        TimeOfDay   NVARCHAR(20) NOT NULL  -- Đêm, Sáng, Chiều, Tối
    );
END
GO

IF NOT EXISTS (SELECT 1 FROM core.DimHour WHERE HourKey = -1)
    INSERT INTO core.DimHour (HourKey, HourLabel, TimeOfDay) VALUES (-1, N'Không xác định', N'Không xác định');

;WITH Hr AS (
    SELECT 0 AS h UNION ALL SELECT h + 1 FROM Hr WHERE h < 23
)
INSERT INTO core.DimHour (HourKey, HourLabel, TimeOfDay)
SELECT
    h,
    RIGHT('0' + CAST(h AS VARCHAR(2)), 2) + ':00',
    CASE
        WHEN h BETWEEN 0 AND 4   THEN N'Đêm'
        WHEN h BETWEEN 5 AND 11  THEN N'Sáng'
        WHEN h BETWEEN 12 AND 17 THEN N'Chiều'
        ELSE N'Tối'
    END
FROM Hr
WHERE NOT EXISTS (SELECT 1 FROM core.DimHour x WHERE x.HourKey = h);
GO

/* ============================================================================
   3. core.DimLocation (Conformed Dimension; SCD Type 1, 2, 3; Flat Hierarchy)
   Hierarchy phang: Diem -> Tinh -> Vung (khong snowflake)
   ============================================================================ */
IF OBJECT_ID(N'core.DimLocation', N'U') IS NULL
BEGIN
    CREATE TABLE core.DimLocation (
        LocationKey             INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_DimLocation PRIMARY KEY,
        LocationCode            VARCHAR(20)       NOT NULL, -- Natural key (N02-01..N02-04)
        LocationName            NVARCHAR(100)     NOT NULL, -- SCD Type 1
        Latitude                DECIMAL(9,6)      NOT NULL,
        Longitude               DECIMAL(9,6)      NOT NULL,
        StationIcao             CHAR(4)           NOT NULL,
        StationLat              DECIMAL(9,6)      NOT NULL,
        StationLong             DECIMAL(9,6)      NOT NULL,
        DistanceToStationKm     DECIMAL(7,2)      NOT NULL, -- Cong thuc Haversine
        IsStationRepresentative BIT               NOT NULL, -- 1 neu <= 50 km, 0 neu > 50 km
        CatalogVersion          VARCHAR(10)       NOT NULL, -- 'v1' (<2025-07-01) / 'v2' (>=2025-07-01)
        ProvinceCode            INT               NOT NULL, -- Ma tinh theo GCTK (-1 neu chua xac dinh)
        ProvinceName            NVARCHAR(100)     NOT NULL, -- SCD Type 2
        DivisionType            NVARCHAR(50)      NOT NULL, -- 'tỉnh' / 'thành phố trung ương'
        Region                  NVARCHAR(20)      NOT NULL, -- 'Bắc' / 'Trung' / 'Nam'
        ProvinceRegion          NVARCHAR(130)     NOT NULL, -- Cot ghep 'Tỉnh – Vùng'
        ProvinceCodePrev        INT               NULL,     -- SCD Type 3 (ma tinh truoc sap nhap)
        ProvinceNamePrev        NVARCHAR(100)     NULL,     -- SCD Type 3 (ten tinh truoc sap nhap)
        EffectiveDate           DATE              NOT NULL,
        ExpiryDate              DATE              NOT NULL, -- '2100-01-01' cho ban hien hanh
        IsCurrent               BIT               NOT NULL,
        CONSTRAINT UQ_DimLocation_Nat_Eff UNIQUE (LocationCode, EffectiveDate)
    );
END
GO

-- Dong Unknown -1
IF NOT EXISTS (SELECT 1 FROM core.DimLocation WHERE LocationKey = -1)
BEGIN
    SET IDENTITY_INSERT core.DimLocation ON;
    INSERT INTO core.DimLocation (
        LocationKey, LocationCode, LocationName, Latitude, Longitude,
        StationIcao, StationLat, StationLong, DistanceToStationKm, IsStationRepresentative,
        CatalogVersion, ProvinceCode, ProvinceName, DivisionType, Region, ProvinceRegion,
        ProvinceCodePrev, ProvinceNamePrev, EffectiveDate, ExpiryDate, IsCurrent
    )
    VALUES (
        -1, 'UNKNOWN', N'Không xác định', 0, 0,
        'NONE', 0, 0, 0, 0,
        'NA', -1, N'Chưa xác định', N'Không xác định', N'Không xác định', N'Chưa xác định – Không xác định',
        -1, N'Chưa xác định', '1900-01-01', '2100-01-01', 1
    );
    SET IDENTITY_INSERT core.DimLocation OFF;
END
GO

/* ============================================================================
   4. core.DimSource (SCD Type 0)
   ============================================================================ */
IF OBJECT_ID(N'core.DimSource', N'U') IS NULL
BEGIN
    CREATE TABLE core.DimSource (
        SourceKey     INT           NOT NULL CONSTRAINT PK_DimSource PRIMARY KEY,
        SourceCode    VARCHAR(10)   NOT NULL CONSTRAINT UQ_DimSource_Code UNIQUE,
        SourceName    NVARCHAR(100) NOT NULL,
        DataNature    NVARCHAR(150) NOT NULL,
        FileFormat    VARCHAR(30)   NOT NULL,
        Resolution    NVARCHAR(80)  NOT NULL,
        HasPrecip     BIT           NOT NULL
    );
END
GO

IF NOT EXISTS (SELECT 1 FROM core.DimSource WHERE SourceKey = -1)
    INSERT INTO core.DimSource VALUES (-1, 'UNKNOWN', N'Không xác định', N'Không xác định', 'NA', N'Không xác định', 0);
IF NOT EXISTS (SELECT 1 FROM core.DimSource WHERE SourceCode = 'OM')
    INSERT INTO core.DimSource VALUES (1, 'OM', N'Open-Meteo', N'Mô hình dự báo kết hợp tái phân tích ERA5 theo ô lưới', 'JSON', N'1 giờ', 1);
IF NOT EXISTS (SELECT 1 FROM core.DimSource WHERE SourceCode = 'METAR')
    INSERT INTO core.DimSource VALUES (2, 'METAR', N'METAR (AWC & IEM)', N'Quan trắc thực tế tại sân bay (AWC định kỳ, IEM lịch sử)', 'XML / CSV', N'30 phút -> quy về 1 giờ', 0);
IF NOT EXISTS (SELECT 1 FROM core.DimSource WHERE SourceCode = 'NP')
    INSERT INTO core.DimSource VALUES (3, 'NP', N'NASA POWER', N'Tái phân tích vệ tinh MERRA-2, ô lưới 0.5° x 0.625°', 'CSV', N'1 giờ (trễ 1–2 ngày)', 1);
GO

/* ============================================================================
   5. core.DimDataFlag (Junk Dimension - chi sinh cac to hop co that)
   ============================================================================ */
IF OBJECT_ID(N'core.DimDataFlag', N'U') IS NULL
BEGIN
    CREATE TABLE core.DimDataFlag (
        DataFlagKey   INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_DimDataFlag PRIMARY KEY,
        Channel       NVARCHAR(20)      NOT NULL, -- 'Định kỳ' / 'Lịch sử'
        MsgType       NVARCHAR(20)      NOT NULL, -- 'Gốc' / 'Sửa (COR)'
        Completeness  NVARCHAR(30)      NOT NULL, -- 'Đủ' / 'Thiếu một phần'
        CONSTRAINT UQ_DimDataFlag UNIQUE (Channel, MsgType, Completeness)
    );
END
GO

IF NOT EXISTS (SELECT 1 FROM core.DimDataFlag WHERE DataFlagKey = -1)
BEGIN
    SET IDENTITY_INSERT core.DimDataFlag ON;
    INSERT INTO core.DimDataFlag (DataFlagKey, Channel, MsgType, Completeness)
    VALUES (-1, N'Không xác định', N'Không xác định', N'Không xác định');
    SET IDENTITY_INSERT core.DimDataFlag OFF;
END
GO

-- Cac to hop co that trong du lieu (Pentaho Combination lookup/update tu dong bo sung neu phat sinh)
MERGE core.DimDataFlag AS tgt
USING (VALUES
    (N'Định kỳ', N'Gốc',       N'Đủ'),
    (N'Định kỳ', N'Gốc',       N'Thiếu một phần'),
    (N'Định kỳ', N'Sửa (COR)', N'Đủ'),
    (N'Định kỳ', N'Sửa (COR)', N'Thiếu một phần'),
    (N'Lịch sử', N'Gốc',       N'Đủ'),
    (N'Lịch sử', N'Gốc',       N'Thiếu một phần'),
    (N'Lịch sử', N'Sửa (COR)', N'Đủ')
) AS src (Channel, MsgType, Completeness)
ON tgt.Channel = src.Channel AND tgt.MsgType = src.MsgType AND tgt.Completeness = src.Completeness
WHEN NOT MATCHED THEN
    INSERT (Channel, MsgType, Completeness) VALUES (src.Channel, src.MsgType, src.Completeness);
GO

/* ============================================================================
   6. core.DimContract (SCD Type 1 CustomerName, SCD Type 2 SumInsured_VND)
   ============================================================================ */
IF OBJECT_ID(N'core.DimContract', N'U') IS NULL
BEGIN
    CREATE TABLE core.DimContract (
        ContractKey       INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_DimContract PRIMARY KEY,
        ContractNo        VARCHAR(30)       NOT NULL, -- Natural key
        CustomerName      NVARCHAR(150)     NOT NULL, -- SCD Type 1
        LocationCode      VARCHAR(20)       NOT NULL,
        ProductType       VARCHAR(10)       NOT NULL, -- 'MUA' / 'NANG'
        SumInsured_VND    DECIMAL(18,0)     NOT NULL, -- SCD Type 2
        ContractStartDate DATE              NOT NULL,
        ContractEndDate   DATE              NOT NULL,
        EffectiveDate     DATE              NOT NULL,
        ExpiryDate        DATE              NOT NULL, -- '2100-01-01'
        IsCurrent         BIT               NOT NULL,
        CONSTRAINT CK_DimContract_Product CHECK (ProductType IN ('MUA','NANG','UNKNOWN')),
        CONSTRAINT CK_DimContract_Dates   CHECK (ContractEndDate >= ContractStartDate),
        CONSTRAINT UQ_DimContract_Nat_Eff UNIQUE (ContractNo, EffectiveDate)
    );
END
GO

IF NOT EXISTS (SELECT 1 FROM core.DimContract WHERE ContractKey = -1)
BEGIN
    SET IDENTITY_INSERT core.DimContract ON;
    INSERT INTO core.DimContract (
        ContractKey, ContractNo, CustomerName, LocationCode, ProductType,
        SumInsured_VND, ContractStartDate, ContractEndDate, EffectiveDate, ExpiryDate, IsCurrent
    )
    VALUES (
        -1, 'UNKNOWN', N'Không xác định', 'UNKNOWN', 'UNKNOWN',
        0, '1900-01-01', '1900-01-01', '1900-01-01', '2100-01-01', 1
    );
    SET IDENTITY_INSERT core.DimContract OFF;
END
GO

/* ============================================================================
   7. core.DimPayoutTier (Bang quy tac chi tra - khong viet cung trong code)
   ============================================================================ */
IF OBJECT_ID(N'core.DimPayoutTier', N'U') IS NULL
BEGIN
    CREATE TABLE core.DimPayoutTier (
        PayoutTierKey INT           NOT NULL CONSTRAINT PK_DimPayoutTier PRIMARY KEY,
        ProductType   VARCHAR(10)   NOT NULL, -- 'MUA' / 'NANG'
        TierName      NVARCHAR(80)  NOT NULL,
        LowerBound    DECIMAL(10,2) NOT NULL, -- Nguong duoi (MUA: > LowerBound; NANG: >= LowerBound)
        UpperBound    DECIMAL(10,2) NULL,     -- Nguong tren (NULL = khong gioi han tren)
        PayoutRate    DECIMAL(5,4)  NOT NULL  -- 0.2000 = 20%
    );
END
GO

MERGE core.DimPayoutTier AS tgt
USING (VALUES
    (-1, 'UNKNOWN', N'Không kích hoạt / Cần thẩm định', 0.00,   0.00,   0.0000),
    ( 1, 'MUA',     N'Mưa rất to bậc 1 (100 < R <= 150 mm)', 100.00, 150.00, 0.2000),
    ( 2, 'MUA',     N'Mưa rất to bậc 2 (150 < R <= 200 mm)', 150.00, 200.00, 0.4000),
    ( 3, 'MUA',     N'Mưa rất to bậc 3 (R > 200 mm)',        200.00, NULL,   0.7000),
    ( 4, 'NANG',    N'Nắng nóng gay gắt bậc 1 (3–4 ngày)',     3.00,   4.00, 0.1000),
    ( 5, 'NANG',    N'Nắng nóng gay gắt bậc 2 (5–6 ngày)',     5.00,   6.00, 0.2500),
    ( 6, 'NANG',    N'Nắng nóng gay gắt bậc 3 (>= 7 ngày)',    7.00,   NULL, 0.5000)
) AS src (PayoutTierKey, ProductType, TierName, LowerBound, UpperBound, PayoutRate)
ON tgt.PayoutTierKey = src.PayoutTierKey
WHEN NOT MATCHED THEN
    INSERT (PayoutTierKey, ProductType, TierName, LowerBound, UpperBound, PayoutRate)
    VALUES (src.PayoutTierKey, src.ProductType, src.TierName, src.LowerBound, src.UpperBound, src.PayoutRate);
GO

PRINT N'[02_dim.sql] Da khoi tao 7 bang Dimension va cac Role-Playing Views thanh cong.';
GO
