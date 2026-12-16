/* ============================================================================
   IS237 - KHO DU LIEU (DATA WAREHOUSE) - NHOM N02 (PJICO THOI TIET)
   File: 03_fact.sql
   Muc dich: Tao 3 bang Fact bat buoc + 2 bang Fact nang cao (+5 diem cong):
             1. core.FactWeatherHourly   (Periodic snapshot - gio)
             2. core.FactWeatherDaily    (Periodic snapshot - ngay)
             3. core.FactPayoutEvent     (Accumulating snapshot - su kien chi tra)
             4. core.FactMetarReport     (Transactional fact - Ma tran #18)
             5. core.FactContractCoverage(Factless fact - Ma tran #22)
   ============================================================================ */

USE PJICO_DWH;
GO
SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO

/* ============================================================================
   1. core.FactWeatherHourly (Periodic Snapshot Fact)
   Grain: 1 gio (VN) x 1 diem x 1 nguon
   ============================================================================ */
IF OBJECT_ID(N'core.FactWeatherHourly', N'U') IS NULL
BEGIN
    CREATE TABLE core.FactWeatherHourly (
        WeatherHourlyId BIGINT IDENTITY(1,1) NOT NULL CONSTRAINT PK_FactWeatherHourly PRIMARY KEY,
        DateKey         INT           NOT NULL CONSTRAINT FK_FWH_Date     REFERENCES core.DimDate(DateKey),
        HourKey         INT           NOT NULL CONSTRAINT FK_FWH_Hour     REFERENCES core.DimHour(HourKey),
        LocationKey     INT           NOT NULL CONSTRAINT FK_FWH_Location REFERENCES core.DimLocation(LocationKey),
        SourceKey       INT           NOT NULL CONSTRAINT FK_FWH_Source   REFERENCES core.DimSource(SourceKey),
        DataFlagKey     INT           NOT NULL CONSTRAINT FK_FWH_Flag     REFERENCES core.DimDataFlag(DataFlagKey),
        LoadDateKey     INT           NOT NULL CONSTRAINT FK_FWH_LoadDate REFERENCES core.DimDate(DateKey),
        -- Do do: de NULL neu thieu, TUYET DOI khong thay bang 0 hay -999
        Temperature_C   DECIMAL(5,2)  NULL, -- Non-additive
        Dewpoint_C      DECIMAL(5,2)  NULL, -- Non-additive
        Humidity_Pct    DECIMAL(5,2)  NULL, -- Non-additive
        Precip_mm       DECIMAL(7,2)  NULL, -- Semi-additive (cong theo thoi gian & diem, KHONG cong giua cac nguon)
        WindSpeed_ms    DECIMAL(6,2)  NULL, -- Non-additive
        -- Degenerate dimension & truy vet
        BatchId_DD      BIGINT        NOT NULL,
        ObservationUtc  DATETIME2(0)  NOT NULL,
        UpdatedAt       DATETIME2(0)  NOT NULL CONSTRAINT DF_FWH_UpdatedAt DEFAULT (SYSUTCDATETIME())
    );
END
GO

/* ============================================================================
   2. core.FactWeatherDaily (Periodic Snapshot Fact - bang tong hop theo ngay VN)
   Grain: 1 ngay (VN) x 1 diem x 1 nguon
   ============================================================================ */
IF OBJECT_ID(N'core.FactWeatherDaily', N'U') IS NULL
BEGIN
    CREATE TABLE core.FactWeatherDaily (
        WeatherDailyId  BIGINT IDENTITY(1,1) NOT NULL CONSTRAINT PK_FactWeatherDaily PRIMARY KEY,
        DateKey         INT           NOT NULL CONSTRAINT FK_FWD_Date     REFERENCES core.DimDate(DateKey),
        LocationKey     INT           NOT NULL CONSTRAINT FK_FWD_Location REFERENCES core.DimLocation(LocationKey),
        SourceKey       INT           NOT NULL CONSTRAINT FK_FWD_Source   REFERENCES core.DimSource(SourceKey),
        -- Ngay co < 20 gio quan trac de NULL cho Tmax, Tmin, Tavg, Precip_mm
        Tmax_C          DECIMAL(5,2)  NULL,
        Tmin_C          DECIMAL(5,2)  NULL,
        Tavg_C          DECIMAL(5,2)  NULL,
        Precip_mm       DECIMAL(8,2)  NULL,
        HoursObserved   TINYINT       NOT NULL,
        UpdatedAt       DATETIME2(0)  NOT NULL CONSTRAINT DF_FWD_UpdatedAt DEFAULT (SYSUTCDATETIME())
    );
END
GO

/* ============================================================================
   3. core.FactPayoutEvent (Accumulating Snapshot Fact)
   Grain: 1 su kien (EventType + EventStartDateKey) x 1 hop dong (ContractKey)
   ============================================================================ */
IF OBJECT_ID(N'core.FactPayoutEvent', N'U') IS NULL
BEGIN
    CREATE TABLE core.FactPayoutEvent (
        PayoutEventId     BIGINT IDENTITY(1,1) NOT NULL CONSTRAINT PK_FactPayoutEvent PRIMARY KEY,
        -- Role-playing DimDate (4 vai tro)
        EventStartDateKey INT           NOT NULL CONSTRAINT FK_FPE_StartDate    REFERENCES core.DimDate(DateKey),
        EventEndDateKey   INT           NOT NULL CONSTRAINT FK_FPE_EndDate      REFERENCES core.DimDate(DateKey),
        DetectedDateKey   INT           NOT NULL CONSTRAINT FK_FPE_DetectedDate REFERENCES core.DimDate(DateKey),
        ClosedDateKey     INT           NOT NULL CONSTRAINT FK_FPE_ClosedDate   REFERENCES core.DimDate(DateKey), -- 19000101 neu dang theo doi
        ContractKey       INT           NOT NULL CONSTRAINT FK_FPE_Contract     REFERENCES core.DimContract(ContractKey),
        LocationKey       INT           NOT NULL CONSTRAINT FK_FPE_Location     REFERENCES core.DimLocation(LocationKey),
        PayoutTierKey     INT           NOT NULL CONSTRAINT FK_FPE_Tier         REFERENCES core.DimPayoutTier(PayoutTierKey),
        EventType         VARCHAR(10)   NOT NULL CONSTRAINT CK_FPE_EventType CHECK (EventType IN ('MUA','NANG')),
        EventDays         INT           NOT NULL,
        ConfirmedRain_mm  DECIMAL(8,2)  NULL, -- Chi co gia tri voi MUA
        MaxTemp_C         DECIMAL(5,2)  NULL, -- Chi co gia tri voi NANG
        PayoutRate        DECIMAL(5,4)  NOT NULL,
        PayoutAmount_VND  DECIMAL(18,0) NOT NULL, -- Additive theo moi chieu; da ap tran 100% STBH/nam
        Status            NVARCHAR(40)  NOT NULL, -- 'Đã kích hoạt' / 'Đang theo dõi' / 'Cần thẩm định'
        ContractNo_DD     VARCHAR(30)   NOT NULL, -- Degenerate dimension
        UpdatedAt         DATETIME2(0)  NOT NULL CONSTRAINT DF_FPE_UpdatedAt DEFAULT (SYSUTCDATETIME())
    );
END
GO

/* ============================================================================
   4. [NANG CAO - MA TRAN #18] core.FactMetarReport (Transactional Fact)
   Grain: 1 ban tin METAR goc (ke ca phut 00, phut 30 va ban tin sua COR)
   Muc dich: Phuc vu doi soat chi tiet phong Phap che & tinh ty le ban tin COR
   ============================================================================ */
IF OBJECT_ID(N'core.FactMetarReport', N'U') IS NULL
BEGIN
    CREATE TABLE core.FactMetarReport (
        MetarReportId   BIGINT IDENTITY(1,1) NOT NULL CONSTRAINT PK_FactMetarReport PRIMARY KEY,
        DateKey         INT           NOT NULL CONSTRAINT FK_FMR_Date     REFERENCES core.DimDate(DateKey),
        HourKey         INT           NOT NULL CONSTRAINT FK_FMR_Hour     REFERENCES core.DimHour(HourKey),
        LocationKey     INT           NOT NULL CONSTRAINT FK_FMR_Location REFERENCES core.DimLocation(LocationKey),
        SourceKey       INT           NOT NULL CONSTRAINT FK_FMR_Source   REFERENCES core.DimSource(SourceKey),
        DataFlagKey     INT           NOT NULL CONSTRAINT FK_FMR_Flag     REFERENCES core.DimDataFlag(DataFlagKey),
        StationIcao     CHAR(4)       NOT NULL,
        ObservationUtc  DATETIME2(0)  NOT NULL,
        ReportMinute    TINYINT       NOT NULL, -- 0 hoac 30
        IsCor           BIT           NOT NULL, -- 1 neu ban tin co 'COR'
        Temperature_C   DECIMAL(5,2)  NULL,
        Dewpoint_C      DECIMAL(5,2)  NULL,
        WindSpeed_ms    DECIMAL(6,2)  NULL,
        RawText         NVARCHAR(500) NOT NULL,
        RawTextHash     CHAR(40)      NOT NULL, -- SHA-1 chong nap trung ban tin goc
        BatchId_DD      BIGINT        NOT NULL,
        LoadedAt        DATETIME2(0)  NOT NULL CONSTRAINT DF_FMR_LoadedAt DEFAULT (SYSUTCDATETIME())
    );
END
GO

/* ============================================================================
   5. [NANG CAO - MA TRAN #22] core.FactContractCoverage (Factless Fact)
   Grain: 1 ngay x 1 hop dong x 1 diem (ghi nhan hop dong dang co hieu luc)
   Muc dich: Tra loi "diem co hop dong hieu luc nhung khong xay ra su kien nao"
   ============================================================================ */
IF OBJECT_ID(N'core.FactContractCoverage', N'U') IS NULL
BEGIN
    CREATE TABLE core.FactContractCoverage (
        DateKey         INT NOT NULL CONSTRAINT FK_FCC_Date     REFERENCES core.DimDate(DateKey),
        ContractKey     INT NOT NULL CONSTRAINT FK_FCC_Contract REFERENCES core.DimContract(ContractKey),
        LocationKey     INT NOT NULL CONSTRAINT FK_FCC_Location REFERENCES core.DimLocation(LocationKey),
        CONSTRAINT PK_FactContractCoverage PRIMARY KEY (DateKey, ContractKey, LocationKey)
    );
END
GO

PRINT N'[03_fact.sql] Da tao 3 bang Fact bat buoc + 2 bang Fact nang cao thanh cong.';
GO
