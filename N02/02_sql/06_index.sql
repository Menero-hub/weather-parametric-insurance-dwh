/* ============================================================================
   IS237 - KHO DU LIEU (DATA WAREHOUSE) - NHOM N02 (PJICO THOI TIET)
   File: 06_index.sql
   Muc dich: Tao Unique Index tren khoa grain cho moi bang Fact (luoi an toan
             cuoi cung cua Lop 3 chong nap trung), Filtered Unique Index cho
             IsCurrent=1 tren Dim SCD2, Nonclustered Columnstore Index (NCCI)
             tren FactWeatherHourly (Ma tran #47, #48) va truy van do hieu nang.
   ============================================================================ */

USE PJICO_DWH;
GO
SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO

/* ============================================================================
   1. UNIQUE INDEX TREN KHOA GRAIN (LUOI AN TOAN CUOI CUNG CHONG TRUNG)
   ============================================================================ */
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name = N'UX_FactWeatherHourly_Grain' AND object_id = OBJECT_ID(N'core.FactWeatherHourly'))
BEGIN
    CREATE UNIQUE NONCLUSTERED INDEX UX_FactWeatherHourly_Grain
    ON core.FactWeatherHourly (DateKey, HourKey, LocationKey, SourceKey);
END
GO

IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name = N'UX_FactWeatherDaily_Grain' AND object_id = OBJECT_ID(N'core.FactWeatherDaily'))
BEGIN
    CREATE UNIQUE NONCLUSTERED INDEX UX_FactWeatherDaily_Grain
    ON core.FactWeatherDaily (DateKey, LocationKey, SourceKey);
END
GO

IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name = N'UX_FactPayoutEvent_Grain' AND object_id = OBJECT_ID(N'core.FactPayoutEvent'))
BEGIN
    CREATE UNIQUE NONCLUSTERED INDEX UX_FactPayoutEvent_Grain
    ON core.FactPayoutEvent (ContractKey, EventType, EventStartDateKey);
END
GO

IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name = N'UX_FactMetarReport_Grain' AND object_id = OBJECT_ID(N'core.FactMetarReport'))
BEGIN
    CREATE UNIQUE NONCLUSTERED INDEX UX_FactMetarReport_Grain
    ON core.FactMetarReport (StationIcao, ObservationUtc, RawTextHash);
END
GO

/* ============================================================================
   2. FILTERED UNIQUE INDEX CHO SCD TYPE 2 (MOI MA CHI CO 1 BAN IsCurrent = 1)
   ============================================================================ */
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name = N'UX_DimLocation_Current' AND object_id = OBJECT_ID(N'core.DimLocation'))
BEGIN
    CREATE UNIQUE NONCLUSTERED INDEX UX_DimLocation_Current
    ON core.DimLocation (LocationCode)
    WHERE IsCurrent = 1;
END
GO

IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name = N'UX_DimContract_Current' AND object_id = OBJECT_ID(N'core.DimContract'))
BEGIN
    CREATE UNIQUE NONCLUSTERED INDEX UX_DimContract_Current
    ON core.DimContract (ContractNo)
    WHERE IsCurrent = 1;
END
GO

/* ============================================================================
   3. B-TREE INDEX PHU TRO TREN CAC COT THUONG XUYEN LOC / TRA CUU (Ma tran #47)
   ============================================================================ */
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name = N'IX_FactWeatherHourly_Batch' AND object_id = OBJECT_ID(N'core.FactWeatherHourly'))
BEGIN
    CREATE NONCLUSTERED INDEX IX_FactWeatherHourly_Batch
    ON core.FactWeatherHourly (BatchId_DD)
    INCLUDE (DateKey, LocationKey, SourceKey);
END
GO

IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name = N'IX_FactWeatherHourly_LocSrcUtc' AND object_id = OBJECT_ID(N'core.FactWeatherHourly'))
BEGIN
    CREATE NONCLUSTERED INDEX IX_FactWeatherHourly_LocSrcUtc
    ON core.FactWeatherHourly (LocationKey, SourceKey, ObservationUtc DESC)
    INCLUDE (Temperature_C, Precip_mm);
END
GO

IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name = N'IX_FactPayoutEvent_Status' AND object_id = OBJECT_ID(N'core.FactPayoutEvent'))
BEGIN
    CREATE NONCLUSTERED INDEX IX_FactPayoutEvent_Status
    ON core.FactPayoutEvent (Status, EventStartDateKey)
    INCLUDE (ContractNo_DD, PayoutAmount_VND);
END
GO

/* ============================================================================
   4. NONCLUSTERED COLUMNSTORE INDEX TREN FactWeatherHourly (Ma tran #48)
   Ghi chu: SQL Server Express 2016 SP1 tro len ho tro Columnstore Index.
   Day la co che luu theo cot tuong duong voi phan "Column-oriented DB" trong slide.
   ============================================================================ */
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name = N'NCCI_FactWeatherHourly' AND object_id = OBJECT_ID(N'core.FactWeatherHourly'))
BEGIN
    CREATE NONCLUSTERED COLUMNSTORE INDEX NCCI_FactWeatherHourly
    ON core.FactWeatherHourly (
        DateKey, HourKey, LocationKey, SourceKey, DataFlagKey, LoadDateKey,
        Temperature_C, Dewpoint_C, Humidity_Pct, Precip_mm, WindSpeed_ms, BatchId_DD
    );
END
GO

PRINT N'[06_index.sql] Da tao du Unique Index, Filtered Index, B-tree Index va Columnstore Index thanh cong.';
GO

/* ============================================================================
   5. TRUY VAN DO HIEU NANG TRUOC / SAU INDEX (CHAY THU CONG DE GHI BAO CAO)
   Huong dan:
     Buoc 1: Chay truy van duoi voi OPTION (IGNORE_NONCLUSTERED_COLUMNSTORE_INDEX)
             de do thoi gian & logical reads KHI CHUA DUNG Columnstore.
     Buoc 2: Chay lai truy van binh thuong (co dung NCCI_FactWeatherHourly).
     Buoc 3: Ghi nhan CPU time, elapsed time va logical reads vao Bao cao muc 11.
   ============================================================================ */
/*
SET STATISTICS IO ON;
SET STATISTICS TIME ON;

-- (A) Truoc khi dung Columnstore Index (Rowstore scan)
SELECT
    d.YearNum,
    d.MonthNum,
    l.LocationCode,
    s.SourceCode,
    AVG(f.Temperature_C) AS Tavg_C,
    MAX(f.Temperature_C) AS Tmax_C,
    SUM(f.Precip_mm)     AS TotalPrecip_mm,
    COUNT(*)             AS TotalHours
FROM core.FactWeatherHourly f
JOIN core.DimDate d     ON d.DateKey = f.DateKey
JOIN core.DimLocation l ON l.LocationKey = f.LocationKey
JOIN core.DimSource s   ON s.SourceKey = f.SourceKey
GROUP BY d.YearNum, d.MonthNum, l.LocationCode, s.SourceCode
OPTION (IGNORE_NONCLUSTERED_COLUMNSTORE_INDEX);

-- (B) Sau khi dung Nonclustered Columnstore Index (Batch mode execution)
SELECT
    d.YearNum,
    d.MonthNum,
    l.LocationCode,
    s.SourceCode,
    AVG(f.Temperature_C) AS Tavg_C,
    MAX(f.Temperature_C) AS Tmax_C,
    SUM(f.Precip_mm)     AS TotalPrecip_mm,
    COUNT(*)             AS TotalHours
FROM core.FactWeatherHourly f
JOIN core.DimDate d     ON d.DateKey = f.DateKey
JOIN core.DimLocation l ON l.LocationKey = f.LocationKey
JOIN core.DimSource s   ON s.SourceKey = f.SourceKey
GROUP BY d.YearNum, d.MonthNum, l.LocationCode, s.SourceCode;

SET STATISTICS IO OFF;
SET STATISTICS TIME OFF;
*/
