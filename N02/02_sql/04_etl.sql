/* ============================================================================
   IS237 - KHO DU LIEU (DATA WAREHOUSE) - NHOM N02 (PJICO THOI TIET)
   File: 04_etl.sql
   Muc dich: Tao 4 bang dieu khien ETL (schema etl), 7 bang vung dem (schema stg)
             va cac Stored Procedure
             ho tro nap idempotent (5 lop chong nap trung), tinh Haversine,
             tinh lai FactWeatherDaily, FactPayoutEvent va FactContractCoverage.
   ============================================================================ */

USE PJICO_DWH;
GO
SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO

/* ============================================================================
   1. CAC BANG DIEU KHIEN ETL (Schema etl)
   ============================================================================ */
IF OBJECT_ID(N'etl.BatchLog', N'U') IS NULL
BEGIN
    CREATE TABLE etl.BatchLog (
        BatchId        BIGINT IDENTITY(1,1) NOT NULL CONSTRAINT PK_BatchLog PRIMARY KEY,
        JobName        NVARCHAR(100)        NOT NULL,
        StartedAt      DATETIME2(0)         NOT NULL CONSTRAINT DF_BatchLog_Start DEFAULT (SYSUTCDATETIME()),
        EndedAt        DATETIME2(0)         NULL,
        Status         VARCHAR(20)          NOT NULL CONSTRAINT CK_BatchLog_Status CHECK (Status IN ('RUNNING','SUCCESS','FAILED')),
        RowsRead       INT                  NOT NULL CONSTRAINT DF_BatchLog_Read DEFAULT (0),
        RowsInserted   INT                  NOT NULL CONSTRAINT DF_BatchLog_Ins  DEFAULT (0),
        RowsUpdated    INT                  NOT NULL CONSTRAINT DF_BatchLog_Upd  DEFAULT (0),
        RowsSkipped    INT                  NOT NULL CONSTRAINT DF_BatchLog_Skip DEFAULT (0),
        RowsRejected   INT                  NOT NULL CONSTRAINT DF_BatchLog_Rej  DEFAULT (0),
        ErrorMessage   NVARCHAR(MAX)        NULL
    );
END
GO

IF OBJECT_ID(N'etl.FileLog', N'U') IS NULL
BEGIN
    CREATE TABLE etl.FileLog (
        FileId         BIGINT IDENTITY(1,1) NOT NULL CONSTRAINT PK_FileLog PRIMARY KEY,
        SourceCode     VARCHAR(15)          NOT NULL, -- OM, AWC, IEM, NP, HD, DM
        FileName       NVARCHAR(260)        NOT NULL,
        FileHash       CHAR(40)             NOT NULL, -- SHA-1 (Lop 1 chong trung)
        FileSize       BIGINT               NOT NULL,
        WindowFromUtc  DATETIME2(0)         NULL,
        WindowToUtc    DATETIME2(0)         NULL,
        DownloadedAt   DATETIME2(0)         NOT NULL CONSTRAINT DF_FileLog_Dl DEFAULT (SYSUTCDATETIME()),
        Status         VARCHAR(20)          NOT NULL CONSTRAINT CK_FileLog_Status CHECK (Status IN ('NEW','LOADED','DUPLICATE','ERROR')),
        BatchId        BIGINT               NULL CONSTRAINT FK_FileLog_Batch REFERENCES etl.BatchLog(BatchId),
        RowsRead       INT                  NOT NULL CONSTRAINT DF_FileLog_Rows DEFAULT (0),
        CONSTRAINT UQ_FileLog_Source_Hash UNIQUE (SourceCode, FileHash)
    );
END
GO

IF OBJECT_ID(N'etl.Watermark', N'U') IS NULL
BEGIN
    CREATE TABLE etl.Watermark (
        SourceCode         VARCHAR(15)  NOT NULL, -- OM, AWC, NP
        LocationCode       VARCHAR(20)  NOT NULL, -- N02-01..N02-04 hoac VVCI
        LastDataUtc        DATETIME2(0) NOT NULL, -- Gio moi nhat CO GIA TRI KHAC NULL
        LookbackHours      INT          NOT NULL, -- OM: 72, AWC: 24, NP: 168 (7 ngay)
        LastSuccessBatchId BIGINT       NULL CONSTRAINT FK_Watermark_Batch REFERENCES etl.BatchLog(BatchId),
        UpdatedAt          DATETIME2(0) NOT NULL CONSTRAINT DF_Watermark_Upd DEFAULT (SYSUTCDATETIME()),
        CONSTRAINT PK_Watermark PRIMARY KEY (SourceCode, LocationCode)
    );
END
GO

IF OBJECT_ID(N'etl.RejectLog', N'U') IS NULL
BEGIN
    CREATE TABLE etl.RejectLog (
        RejectId     BIGINT IDENTITY(1,1) NOT NULL CONSTRAINT PK_RejectLog PRIMARY KEY,
        BatchId      BIGINT               NULL CONSTRAINT FK_RejectLog_Batch REFERENCES etl.BatchLog(BatchId),
        SourceCode   VARCHAR(15)          NOT NULL,
        FileName     NVARCHAR(260)        NOT NULL,
        RowContent   NVARCHAR(MAX)        NOT NULL,
        Reason       NVARCHAR(500)        NOT NULL,
        LoggedAt     DATETIME2(0)         NOT NULL CONSTRAINT DF_RejectLog_At DEFAULT (SYSUTCDATETIME())
    );
END
GO

-- Khoi tao Watermark mac dinh cho Nhom N02 (neu chua co)
MERGE etl.Watermark AS tgt
USING (VALUES
    ('OM',  'N02-01', '2021-01-01T00:00:00', 72),
    ('OM',  'N02-02', '2021-01-01T00:00:00', 72),
    ('OM',  'N02-03', '2021-01-01T00:00:00', 72),
    ('OM',  'N02-04', '2021-01-01T00:00:00', 72),
    ('AWC', 'VVCI',   '2021-01-01T00:00:00', 24),
    ('NP',  'N02-01', '2021-01-01T00:00:00', 168),
    ('NP',  'N02-02', '2021-01-01T00:00:00', 168),
    ('NP',  'N02-03', '2021-01-01T00:00:00', 168),
    ('NP',  'N02-04', '2021-01-01T00:00:00', 168)
) AS src (SourceCode, LocationCode, LastDataUtc, LookbackHours)
ON tgt.SourceCode = src.SourceCode AND tgt.LocationCode = src.LocationCode
WHEN NOT MATCHED THEN
    INSERT (SourceCode, LocationCode, LastDataUtc, LookbackHours)
    VALUES (src.SourceCode, src.LocationCode, src.LastDataUtc, src.LookbackHours);
GO

/* ============================================================================
   2. VUNG DEM STAGING (Schema stg)
   Luong: tep trong C:\staging -> stg.* (nguyen gia tri nguon) -> lam sach -> core.*
   - Khong co khoa ngoai va cot du lieu deu cho phep NULL, de dong xau van vao
     duoc vung dem; viec kiem tra va lam sach nam o buoc stg -> core.
   - Xoa trang dau moi lan nap (etl.usp_ClearStaging). Tep goc van con trong C:\staging.
   ============================================================================ */
-- OM: 1 dong = 1 gio x 1 diem (tep om_*.json)
IF OBJECT_ID(N'stg.OpenMeteoHourly', N'U') IS NULL
BEGIN
    CREATE TABLE stg.OpenMeteoHourly (
        StgId         BIGINT IDENTITY(1,1) NOT NULL CONSTRAINT PK_stg_OpenMeteoHourly PRIMARY KEY,
        ObsTimeStr    NVARCHAR(20)         NULL,
        Temperature_C FLOAT                NULL,
        Humidity_Pct  FLOAT                NULL,
        Precip_mm     FLOAT                NULL,
        WindSpeed_kmh FLOAT                NULL,
        SourceFile    NVARCHAR(500)        NULL,
        LoadedAt      DATETIME2(0)         NOT NULL CONSTRAINT DF_stg_OpenMeteoHourly_At DEFAULT (SYSUTCDATETIME())
    );
END
GO

-- AWC: 1 dong = 1 ban tin METAR (tep awc_*.xml)
IF OBJECT_ID(N'stg.AwcMetar', N'U') IS NULL
BEGIN
    CREATE TABLE stg.AwcMetar (
        StgId         BIGINT IDENTITY(1,1) NOT NULL CONSTRAINT PK_stg_AwcMetar PRIMARY KEY,
        RawText       NVARCHAR(500)        NULL,
        StationIcao   NVARCHAR(10)         NULL,
        ObsTimeStr    NVARCHAR(30)         NULL,
        Temperature_C FLOAT                NULL,
        Dewpoint_C    FLOAT                NULL,
        WindSpeed_kt  FLOAT                NULL,
        SourceFile    NVARCHAR(500)        NULL,
        LoadedAt      DATETIME2(0)         NOT NULL CONSTRAINT DF_stg_AwcMetar_At DEFAULT (SYSUTCDATETIME())
    );
END
GO

-- IEM: 1 dong = 1 ban tin METAR lich su (tep iem_*.csv), con nguyen 'M' va 'T'
IF OBJECT_ID(N'stg.IemMetar', N'U') IS NULL
BEGIN
    CREATE TABLE stg.IemMetar (
        StgId      BIGINT IDENTITY(1,1) NOT NULL CONSTRAINT PK_stg_IemMetar PRIMARY KEY,
        station    NVARCHAR(10)         NULL,
        valid      NVARCHAR(20)         NULL,
        tmpf       NVARCHAR(20)         NULL,
        dwpf       NVARCHAR(20)         NULL,
        relh       NVARCHAR(20)         NULL,
        sknt       NVARCHAR(20)         NULL,
        p01m       NVARCHAR(20)         NULL,
        metar      NVARCHAR(500)        NULL,
        SourceFile NVARCHAR(500)        NULL,
        LoadedAt   DATETIME2(0)         NOT NULL CONSTRAINT DF_stg_IemMetar_At DEFAULT (SYSUTCDATETIME())
    );
END
GO

-- NP: 1 dong = 1 gio x 1 diem (tep np_*.csv, da bo khoi HEADER), con nguyen -999
IF OBJECT_ID(N'stg.NasaPowerHourly', N'U') IS NULL
BEGIN
    CREATE TABLE stg.NasaPowerHourly (
        StgId      BIGINT IDENTITY(1,1) NOT NULL CONSTRAINT PK_stg_NasaPowerHourly PRIMARY KEY,
        cYEAR      NVARCHAR(20)         NULL,
        cMO        NVARCHAR(20)         NULL,
        cDY        NVARCHAR(20)         NULL,
        cHR        NVARCHAR(20)         NULL,
        cT2M       NVARCHAR(20)         NULL,
        cRH2M      NVARCHAR(20)         NULL,
        cPRECTOT   NVARCHAR(20)         NULL,
        cWS10M     NVARCHAR(20)         NULL,
        SourceFile NVARCHAR(500)        NULL,
        LoadedAt   DATETIME2(0)         NOT NULL CONSTRAINT DF_stg_NasaPowerHourly_At DEFAULT (SYSUTCDATETIME())
    );
END
GO

-- HD: 1 dong = 1 dong hop dong (sheet HopDong trong tep .xlsx)
IF OBJECT_ID(N'stg.Contract', N'U') IS NULL
BEGIN
    CREATE TABLE stg.Contract (
        StgId         BIGINT IDENTITY(1,1) NOT NULL CONSTRAINT PK_stg_Contract PRIMARY KEY,
        SoHopDong     NVARCHAR(30)         NULL,
        KhachHang     NVARCHAR(150)        NULL,
        MaDiem        NVARCHAR(20)         NULL,
        SanPham       NVARCHAR(10)         NULL,
        SoTienBaoHiem DECIMAL(18,0)        NULL,
        NgayHieuLuc   DATE                 NULL,
        NgayHetHan    DATE                 NULL,
        NgayCapNhat   DATE                 NULL,
        SourceFile    NVARCHAR(500)        NULL,
        LoadedAt      DATETIME2(0)         NOT NULL CONSTRAINT DF_stg_Contract_At DEFAULT (SYSUTCDATETIME())
    );
END
GO

-- DM: 1 dong = 1 tinh x 1 phien ban danh muc (tep dm_v1_*.json, dm_v2_*.json)
IF OBJECT_ID(N'stg.Province', N'U') IS NULL
BEGIN
    CREATE TABLE stg.Province (
        StgId          BIGINT IDENTITY(1,1) NOT NULL CONSTRAINT PK_stg_Province PRIMARY KEY,
        CatalogVersion NVARCHAR(10)         NULL,
        ProvinceCode   INT                  NULL,
        ProvinceName   NVARCHAR(100)        NULL,
        DivisionType   NVARCHAR(50)         NULL,
        Codename       NVARCHAR(100)        NULL,
        SourceFile     NVARCHAR(500)        NULL,
        LoadedAt       DATETIME2(0)         NOT NULL CONSTRAINT DF_stg_Province_At DEFAULT (SYSUTCDATETIME())
    );
END
GO

-- DM: 1 dong = 1 tinh cu doi chieu sang tinh moi (tep dm_ward_verification_*.json)
IF OBJECT_ID(N'stg.WardVerification', N'U') IS NULL
BEGIN
    CREATE TABLE stg.WardVerification (
        StgId           BIGINT IDENTITY(1,1) NOT NULL CONSTRAINT PK_stg_WardVerification PRIMARY KEY,
        OldProvinceCode INT                  NULL,
        NewProvinceCode INT                  NULL,
        IsConsistent    BIT                  NULL,
        SourceFile      NVARCHAR(500)        NULL,
        LoadedAt        DATETIME2(0)         NOT NULL CONSTRAINT DF_stg_WardVerification_At DEFAULT (SYSUTCDATETIME())
    );
END
GO

IF OBJECT_ID(N'etl.usp_ClearStaging', N'P') IS NOT NULL
    DROP PROCEDURE etl.usp_ClearStaging;
GO
CREATE PROCEDURE etl.usp_ClearStaging
AS
BEGIN
    SET NOCOUNT ON;
    TRUNCATE TABLE stg.OpenMeteoHourly;
    TRUNCATE TABLE stg.AwcMetar;
    TRUNCATE TABLE stg.IemMetar;
    TRUNCATE TABLE stg.NasaPowerHourly;
    TRUNCATE TABLE stg.Contract;
    TRUNCATE TABLE stg.Province;
    TRUNCATE TABLE stg.WardVerification;
END;
GO

/* ============================================================================
   3. HAM TINH KHOANG CACH HAVERSINE (KM) & DO AM MAGNUS (%)
   ============================================================================ */
IF OBJECT_ID(N'etl.fn_HaversineKm', N'FN') IS NOT NULL
    DROP FUNCTION etl.fn_HaversineKm;
GO
CREATE FUNCTION etl.fn_HaversineKm (
    @Lat1 FLOAT, @Lon1 FLOAT, @Lat2 FLOAT, @Lon2 FLOAT
)
RETURNS DECIMAL(7,2)
AS
BEGIN
    DECLARE @R FLOAT = 6371.0;
    DECLARE @dLat FLOAT = RADIANS(@Lat2 - @Lat1);
    DECLARE @dLon FLOAT = RADIANS(@Lon2 - @Lon1);
    DECLARE @a FLOAT = SIN(@dLat / 2.0) * SIN(@dLat / 2.0)
                     + COS(RADIANS(@Lat1)) * COS(RADIANS(@Lat2))
                     * SIN(@dLon / 2.0) * SIN(@dLon / 2.0);
    DECLARE @c FLOAT = 2.0 * ATN2(SQRT(@a), SQRT(1.0 - @a));
    RETURN CAST(@R * @c AS DECIMAL(7,2));
END;
GO

IF OBJECT_ID(N'etl.fn_MagnusHumidity', N'FN') IS NOT NULL
    DROP FUNCTION etl.fn_MagnusHumidity;
GO
CREATE FUNCTION etl.fn_MagnusHumidity (
    @TempC FLOAT, @DewpointC FLOAT
)
RETURNS DECIMAL(5,2)
AS
BEGIN
    IF @TempC IS NULL OR @DewpointC IS NULL RETURN NULL;
    DECLARE @rh FLOAT = 100.0 * EXP(17.625 * @DewpointC / (243.04 + @DewpointC))
                              / EXP(17.625 * @TempC / (243.04 + @TempC));
    IF @rh > 100.0 SET @rh = 100.0;
    IF @rh < 0.0   SET @rh = 0.0;
    RETURN CAST(@rh AS DECIMAL(5,2));
END;
GO

/* ============================================================================
   4. THU TUC NAP DimLocation (SCD Type 1, 2, 3) - IDEMPOTENT (TC11)
   ============================================================================ */
IF OBJECT_ID(N'etl.usp_UpsertDimLocation', N'P') IS NOT NULL
    DROP PROCEDURE etl.usp_UpsertDimLocation;
GO
CREATE PROCEDURE etl.usp_UpsertDimLocation
    @LocationCode     VARCHAR(20),
    @LocationName     NVARCHAR(100),
    @Latitude         DECIMAL(9,6),
    @Longitude        DECIMAL(9,6),
    @StationIcao      CHAR(4),
    @StationLat       DECIMAL(9,6),
    @StationLong      DECIMAL(9,6),
    @CatalogVersion   VARCHAR(10),
    @ProvinceCode     INT,
    @ProvinceName     NVARCHAR(100),
    @DivisionType     NVARCHAR(50),
    @Region           NVARCHAR(20),
    @EffectiveDate    DATE
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @DistKm DECIMAL(7,2) = etl.fn_HaversineKm(@Latitude, @Longitude, @StationLat, @StationLong);
    DECLARE @IsRep  BIT          = CASE WHEN @DistKm <= 50.0 THEN 1 ELSE 0 END;
    DECLARE @ProvReg NVARCHAR(130) = @ProvinceName + N' – ' + @Region;

    DECLARE @CurKey INT, @CurProvCode INT, @CurProvName NVARCHAR(100), @CurEffDate DATE;

    SELECT TOP (1)
        @CurKey      = LocationKey,
        @CurProvCode = ProvinceCode,
        @CurProvName = ProvinceName,
        @CurEffDate  = EffectiveDate
    FROM core.DimLocation
    WHERE LocationCode = @LocationCode AND IsCurrent = 1;

    -- Truong hop 1: Chua ton tai -> Insert ban ghi dau tien
    IF @CurKey IS NULL
    BEGIN
        INSERT INTO core.DimLocation (
            LocationCode, LocationName, Latitude, Longitude,
            StationIcao, StationLat, StationLong, DistanceToStationKm, IsStationRepresentative,
            CatalogVersion, ProvinceCode, ProvinceName, DivisionType, Region, ProvinceRegion,
            ProvinceCodePrev, ProvinceNamePrev, EffectiveDate, ExpiryDate, IsCurrent
        )
        VALUES (
            @LocationCode, @LocationName, @Latitude, @Longitude,
            @StationIcao, @StationLat, @StationLong, @DistKm, @IsRep,
            @CatalogVersion, @ProvinceCode, @ProvinceName, @DivisionType, @Region, @ProvReg,
            NULL, NULL, @EffectiveDate, '2100-01-01', 1
        );
        RETURN;
    END

    -- Truong hop 2: Khong doi tinh (Ma tinh & Ten tinh giu nguyen) -> chi SCD Type 1 cho ten diem
    IF @CurProvCode = @ProvinceCode AND @CurProvName = @ProvinceName
    BEGIN
        UPDATE core.DimLocation
        SET LocationName = @LocationName,
            DistanceToStationKm = @DistKm,
            IsStationRepresentative = @IsRep
        WHERE LocationCode = @LocationCode; -- SCD Type 1: sua chinh ta ten diem tren cac phien ban
        RETURN;
    END

    -- Truong hop 3: Doi ma tinh / ten tinh (SCD Type 2 + SCD Type 3)
    -- Chong tao phien ban trung neu EffectiveDate da ton tai
    IF NOT EXISTS (SELECT 1 FROM core.DimLocation WHERE LocationCode = @LocationCode AND EffectiveDate = @EffectiveDate)
    BEGIN
        UPDATE core.DimLocation
        SET ExpiryDate = @EffectiveDate,
            IsCurrent  = 0
        WHERE LocationKey = @CurKey;

        INSERT INTO core.DimLocation (
            LocationCode, LocationName, Latitude, Longitude,
            StationIcao, StationLat, StationLong, DistanceToStationKm, IsStationRepresentative,
            CatalogVersion, ProvinceCode, ProvinceName, DivisionType, Region, ProvinceRegion,
            ProvinceCodePrev, ProvinceNamePrev, EffectiveDate, ExpiryDate, IsCurrent
        )
        VALUES (
            @LocationCode, @LocationName, @Latitude, @Longitude,
            @StationIcao, @StationLat, @StationLong, @DistKm, @IsRep,
            @CatalogVersion, @ProvinceCode, @ProvinceName, @DivisionType, @Region, @ProvReg,
            @CurProvCode, @CurProvName, @EffectiveDate, '2100-01-01', 1
        );
    END
END;
GO

/* ============================================================================
   5. THU TUC NAP DimContract (SCD Type 1 CustomerName, SCD Type 2 SumInsured)
   ============================================================================ */
IF OBJECT_ID(N'etl.usp_UpsertDimContract', N'P') IS NOT NULL
    DROP PROCEDURE etl.usp_UpsertDimContract;
GO
CREATE PROCEDURE etl.usp_UpsertDimContract
    @ContractNo        VARCHAR(30),
    @CustomerName      NVARCHAR(150),
    @LocationCode      VARCHAR(20),
    @ProductType       VARCHAR(10),
    @SumInsured_VND    DECIMAL(18,0),
    @ContractStartDate DATE,
    @ContractEndDate   DATE,
    @NgayCapNhat       DATE
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @CurKey INT, @CurSum DECIMAL(18,0);

    SELECT TOP (1)
        @CurKey = ContractKey,
        @CurSum = SumInsured_VND
    FROM core.DimContract
    WHERE ContractNo = @ContractNo AND IsCurrent = 1;

    IF @CurKey IS NULL
    BEGIN
        INSERT INTO core.DimContract (
            ContractNo, CustomerName, LocationCode, ProductType, SumInsured_VND,
            ContractStartDate, ContractEndDate, EffectiveDate, ExpiryDate, IsCurrent
        )
        VALUES (
            @ContractNo, @CustomerName, @LocationCode, @ProductType, @SumInsured_VND,
            @ContractStartDate, @ContractEndDate, @NgayCapNhat, '2100-01-01', 1
        );
        RETURN;
    END

    -- SCD Type 1: Cap nhat ten khach hang
    UPDATE core.DimContract
    SET CustomerName = @CustomerName
    WHERE ContractNo = @ContractNo;

    -- SCD Type 2: Neu thay doi SoTienBaoHiem va chua co phien ban tai @NgayCapNhat
    IF @CurSum <> @SumInsured_VND
       AND NOT EXISTS (SELECT 1 FROM core.DimContract WHERE ContractNo = @ContractNo AND EffectiveDate = @NgayCapNhat)
    BEGIN
        UPDATE core.DimContract
        SET ExpiryDate = @NgayCapNhat,
            IsCurrent  = 0
        WHERE ContractKey = @CurKey;

        INSERT INTO core.DimContract (
            ContractNo, CustomerName, LocationCode, ProductType, SumInsured_VND,
            ContractStartDate, ContractEndDate, EffectiveDate, ExpiryDate, IsCurrent
        )
        VALUES (
            @ContractNo, @CustomerName, @LocationCode, @ProductType, @SumInsured_VND,
            @ContractStartDate, @ContractEndDate, @NgayCapNhat, '2100-01-01', 1
        );
    END
END;
GO

/* ============================================================================
   6. THU TUC UPSERT FactWeatherHourly (LOP 3 - DU 5 QUY TAC GHI DE MUC 9)
   ============================================================================ */
IF OBJECT_ID(N'etl.usp_UpsertWeatherHourly', N'P') IS NOT NULL
    DROP PROCEDURE etl.usp_UpsertWeatherHourly;
GO
CREATE PROCEDURE etl.usp_UpsertWeatherHourly
    @DateKey        INT,
    @HourKey        INT,
    @LocationKey    INT,
    @SourceKey      INT,
    @DataFlagKey    INT,
    @LoadDateKey    INT,
    @Temperature_C  DECIMAL(5,2),
    @Dewpoint_C     DECIMAL(5,2),
    @Humidity_Pct   DECIMAL(5,2),
    @Precip_mm      DECIMAL(7,2),
    @WindSpeed_ms   DECIMAL(6,2),
    @BatchId_DD     BIGINT,
    @ObservationUtc DATETIME2(0),
    @ActionTaken    VARCHAR(10) OUTPUT -- 'INSERTED', 'UPDATED', 'SKIPPED'
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @OldId BIGINT, @OldFlagKey INT,
            @OldTemp DECIMAL(5,2), @OldDew DECIMAL(5,2), @OldHum DECIMAL(5,2),
            @OldPrec DECIMAL(7,2), @OldWind DECIMAL(6,2),
            @OldChannel NVARCHAR(20), @NewChannel NVARCHAR(20),
            @NewMsgType NVARCHAR(20);

    SELECT
        @OldId      = f.WeatherHourlyId,
        @OldFlagKey = f.DataFlagKey,
        @OldTemp    = f.Temperature_C,
        @OldDew     = f.Dewpoint_C,
        @OldHum     = f.Humidity_Pct,
        @OldPrec    = f.Precip_mm,
        @OldWind    = f.WindSpeed_ms,
        @OldChannel = df.Channel
    FROM core.FactWeatherHourly f
    JOIN core.DimDataFlag df ON df.DataFlagKey = f.DataFlagKey
    WHERE f.DateKey = @DateKey
      AND f.HourKey = @HourKey
      AND f.LocationKey = @LocationKey
      AND f.SourceKey = @SourceKey;

    -- Chua ton tai -> INSERT
    IF @OldId IS NULL
    BEGIN
        INSERT INTO core.FactWeatherHourly (
            DateKey, HourKey, LocationKey, SourceKey, DataFlagKey, LoadDateKey,
            Temperature_C, Dewpoint_C, Humidity_Pct, Precip_mm, WindSpeed_ms,
            BatchId_DD, ObservationUtc, UpdatedAt
        )
        VALUES (
            @DateKey, @HourKey, @LocationKey, @SourceKey, @DataFlagKey, @LoadDateKey,
            @Temperature_C, @Dewpoint_C, @Humidity_Pct, @Precip_mm, @WindSpeed_ms,
            @BatchId_DD, @ObservationUtc, SYSUTCDATETIME()
        );
        SET @ActionTaken = 'INSERTED';
        RETURN;
    END

    SELECT @NewChannel = Channel, @NewMsgType = MsgType
    FROM core.DimDataFlag WHERE DataFlagKey = @DataFlagKey;

    -- Quy tac 4 (Muc 9): Kenh Lich su KHONG ghi de kenh Dinh ky
    IF @NewChannel = N'Lịch sử' AND @OldChannel = N'Định kỳ'
    BEGIN
        SET @ActionTaken = 'SKIPPED';
        RETURN;
    END

    -- Quy tac 1, 2, 3, 5: Khong ghi de bang NULL (COALESCE(@New, @Old)); COR cap nhat DataFlagKey
    DECLARE @FinTemp DECIMAL(5,2) = COALESCE(@Temperature_C, @OldTemp);
    DECLARE @FinDew  DECIMAL(5,2) = COALESCE(@Dewpoint_C,    @OldDew);
    DECLARE @FinHum  DECIMAL(5,2) = COALESCE(@Humidity_Pct,  @OldHum);
    DECLARE @FinPrec DECIMAL(7,2) = COALESCE(@Precip_mm,     @OldPrec);
    DECLARE @FinWind DECIMAL(6,2) = COALESCE(@WindSpeed_ms,  @OldWind);
    DECLARE @FinFlag INT = CASE WHEN @NewMsgType = N'Sửa (COR)' THEN @DataFlagKey
                                WHEN @OldTemp IS NULL AND @FinTemp IS NOT NULL THEN @DataFlagKey
                                ELSE @OldFlagKey END;

    -- Neu gia tri giong het -> SKIPPED (dam bao idempotent 100%)
    IF ISNULL(@FinTemp, -999.00) = ISNULL(@OldTemp, -999.00)
       AND ISNULL(@FinDew,  -999.00) = ISNULL(@OldDew,  -999.00)
       AND ISNULL(@FinHum,  -999.00) = ISNULL(@OldHum,  -999.00)
       AND ISNULL(@FinPrec, -999.00) = ISNULL(@OldPrec, -999.00)
       AND ISNULL(@FinWind, -999.00) = ISNULL(@OldWind, -999.00)
       AND @FinFlag = @OldFlagKey
    BEGIN
        SET @ActionTaken = 'SKIPPED';
        RETURN;
    END

    UPDATE core.FactWeatherHourly
    SET Temperature_C = @FinTemp,
        Dewpoint_C    = @FinDew,
        Humidity_Pct  = @FinHum,
        Precip_mm     = @FinPrec,
        WindSpeed_ms  = @FinWind,
        DataFlagKey   = @FinFlag,
        LoadDateKey   = @LoadDateKey,
        BatchId_DD    = @BatchId_DD,
        UpdatedAt     = SYSUTCDATETIME()
    WHERE WeatherHourlyId = @OldId;

    SET @ActionTaken = 'UPDATED';
END;
GO

/* ============================================================================
   7. THU TUC TINH LAI FactWeatherDaily TU FactWeatherHourly
   Quy tac: Ngay co < 20 gio quan trac khong tinh Tmax, Tmin, Tavg, Precip_mm
   ============================================================================ */
IF OBJECT_ID(N'etl.usp_RecalcWeatherDaily', N'P') IS NOT NULL
    DROP PROCEDURE etl.usp_RecalcWeatherDaily;
GO
CREATE PROCEDURE etl.usp_RecalcWeatherDaily
    @FromDateKey INT = 20200101,
    @ToDateKey   INT = 20301231
AS
BEGIN
    SET NOCOUNT ON;

    ;WITH DailyAgg AS (
        SELECT
            DateKey,
            LocationKey,
            SourceKey,
            COUNT(CASE WHEN Temperature_C IS NOT NULL OR Precip_mm IS NOT NULL THEN 1 END) AS HoursObserved,
            CASE WHEN COUNT(CASE WHEN Temperature_C IS NOT NULL THEN 1 END) >= 20
                 THEN MAX(Temperature_C) ELSE NULL END AS Tmax_C,
            CASE WHEN COUNT(CASE WHEN Temperature_C IS NOT NULL THEN 1 END) >= 20
                 THEN MIN(Temperature_C) ELSE NULL END AS Tmin_C,
            CASE WHEN COUNT(CASE WHEN Temperature_C IS NOT NULL THEN 1 END) >= 20
                 THEN CAST(AVG(Temperature_C) AS DECIMAL(5,2)) ELSE NULL END AS Tavg_C,
            CASE WHEN COUNT(CASE WHEN Precip_mm IS NOT NULL THEN 1 END) >= 20
                 THEN SUM(Precip_mm) ELSE NULL END AS Precip_mm
        FROM core.FactWeatherHourly
        WHERE DateKey BETWEEN @FromDateKey AND @ToDateKey
        GROUP BY DateKey, LocationKey, SourceKey
    )
    MERGE core.FactWeatherDaily AS tgt
    USING DailyAgg AS src
       ON tgt.DateKey     = src.DateKey
      AND tgt.LocationKey = src.LocationKey
      AND tgt.SourceKey   = src.SourceKey
    WHEN MATCHED AND (
        ISNULL(tgt.Tmax_C, -999.00)     <> ISNULL(src.Tmax_C, -999.00) OR
        ISNULL(tgt.Tmin_C, -999.00)     <> ISNULL(src.Tmin_C, -999.00) OR
        ISNULL(tgt.Tavg_C, -999.00)     <> ISNULL(src.Tavg_C, -999.00) OR
        ISNULL(tgt.Precip_mm, -999.00)  <> ISNULL(src.Precip_mm, -999.00) OR
        tgt.HoursObserved               <> src.HoursObserved
    ) THEN
        UPDATE SET
            tgt.Tmax_C        = src.Tmax_C,
            tgt.Tmin_C        = src.Tmin_C,
            tgt.Tavg_C        = src.Tavg_C,
            tgt.Precip_mm     = src.Precip_mm,
            tgt.HoursObserved = src.HoursObserved,
            tgt.UpdatedAt     = SYSUTCDATETIME()
    WHEN NOT MATCHED THEN
        INSERT (DateKey, LocationKey, SourceKey, Tmax_C, Tmin_C, Tavg_C, Precip_mm, HoursObserved, UpdatedAt)
        VALUES (src.DateKey, src.LocationKey, src.SourceKey, src.Tmax_C, src.Tmin_C, src.Tavg_C, src.Precip_mm, src.HoursObserved, SYSUTCDATETIME());
END;
GO

/* ============================================================================
   8. THU TUC TINH LAI FactPayoutEvent (Accumulating Snapshot)
   Ap dung:
   - MUA: MIN(OM, NP) > 100 mm; 1 nguon > 100 -> 'Cần thẩm định' (0%)
   - NANG: >= 3 ngay lien tiep Tmax >= 37 C (METAR neu IsStationRepresentative=1, nguoc lai OM)
   - Tra DimContract theo hieu luc tai EventStartDate (EffectiveDate <= d < ExpiryDate)
   - Tran chi tra: <= 100% SumInsured / hop dong / nam duong lich
   ============================================================================ */
IF OBJECT_ID(N'etl.usp_RecalcPayoutEvents', N'P') IS NOT NULL
    DROP PROCEDURE etl.usp_RecalcPayoutEvents;
GO
CREATE PROCEDURE etl.usp_RecalcPayoutEvents
    @AsOfDate DATE = NULL
AS
BEGIN
    SET NOCOUNT ON;
    IF @AsOfDate IS NULL SET @AsOfDate = CAST(DATEADD(HOUR, 7, SYSUTCDATETIME()) AS DATE);
    DECLARE @AsOfDateKey INT = CAST(CONVERT(CHAR(8), @AsOfDate, 112) AS INT);

    -- A. Tinh cac su kien MUA (> 100 mm o it nhat 1 nguon)
    -- Gom nhom theo LocationCode de tranh tach dong neu khac LocationKey SCD2, sau do tra LocationKey dung ngay hieu luc
    ;WITH RainPivot AS (
        SELECT
            d.DateKey,
            d.FullDate,
            l.LocationCode,
            MAX(CASE WHEN s.SourceCode = 'OM' THEN f.Precip_mm END) AS Rain_OM,
            MAX(CASE WHEN s.SourceCode = 'NP' THEN f.Precip_mm END) AS Rain_NP
        FROM core.FactWeatherDaily f
        JOIN core.DimDate d     ON d.DateKey = f.DateKey
        JOIN core.DimLocation l ON l.LocationKey = f.LocationKey
        JOIN core.DimSource s   ON s.SourceKey = f.SourceKey
        WHERE s.SourceCode IN ('OM','NP')
          AND d.FullDate <= @AsOfDate
        GROUP BY d.DateKey, d.FullDate, l.LocationCode
        HAVING MAX(CASE WHEN s.SourceCode = 'OM' THEN f.Precip_mm END) > 100.0
            OR MAX(CASE WHEN s.SourceCode = 'NP' THEN f.Precip_mm END) > 100.0
    ),
    RainEvents AS (
        SELECT
            r.DateKey AS EventStartDateKey,
            r.DateKey AS EventEndDateKey,
            @AsOfDateKey AS DetectedDateKey,
            r.DateKey AS ClosedDateKey,
            c.ContractKey,
            l.LocationKey,
            'MUA' AS EventType,
            1 AS EventDays,
            CASE WHEN r.Rain_OM > 100.0 AND r.Rain_NP > 100.0
                 THEN CASE WHEN r.Rain_OM <= r.Rain_NP THEN r.Rain_OM ELSE r.Rain_NP END
                 ELSE NULL END AS ConfirmedRain_mm,
            CAST(NULL AS DECIMAL(5,2)) AS MaxTemp_C,
            CASE WHEN r.Rain_OM > 100.0 AND r.Rain_NP > 100.0 THEN N'Đã kích hoạt'
                 ELSE N'Cần thẩm định' END AS Status,
            c.ContractNo AS ContractNo_DD,
            c.SumInsured_VND,
            YEAR(r.FullDate) AS EventYear
        FROM RainPivot r
        JOIN core.DimLocation l
          ON l.LocationCode = r.LocationCode
         AND r.FullDate >= l.EffectiveDate AND r.FullDate < l.ExpiryDate
        JOIN core.DimContract c
          ON c.LocationCode = r.LocationCode
         AND c.ProductType = 'MUA'
         AND r.FullDate BETWEEN c.ContractStartDate AND c.ContractEndDate
         AND r.FullDate >= c.EffectiveDate AND r.FullDate < c.ExpiryDate
    ),
    -- B. Tinh cac dot NANG (Gaps-and-Islands: >= 3 ngay lien tiep Tmax >= 37 C)
    DailyTmax AS (
        SELECT
            d.DateKey,
            d.FullDate,
            l.LocationKey,
            l.LocationCode,
            CASE
                WHEN l.IsStationRepresentative = 1
                     AND MAX(CASE WHEN s.SourceCode = 'METAR' THEN f.Tmax_C END) IS NOT NULL
                THEN MAX(CASE WHEN s.SourceCode = 'METAR' THEN f.Tmax_C END)
                ELSE MAX(CASE WHEN s.SourceCode = 'OM' THEN f.Tmax_C END)
            END AS TmaxUsed
        FROM core.FactWeatherDaily f
        JOIN core.DimDate d     ON d.DateKey = f.DateKey
        JOIN core.DimLocation l ON l.LocationKey = f.LocationKey
        JOIN core.DimSource s   ON s.SourceKey = f.SourceKey
        WHERE s.SourceCode IN ('METAR','OM')
          AND d.FullDate <= @AsOfDate
        GROUP BY d.DateKey, d.FullDate, l.LocationKey, l.LocationCode, l.IsStationRepresentative
    ),
    HotDays AS (
        SELECT
            DateKey, FullDate, LocationCode, LocationKey, TmaxUsed,
            DATEADD(DAY, -ROW_NUMBER() OVER (PARTITION BY LocationCode ORDER BY FullDate), FullDate) AS GrpKey
        FROM DailyTmax
        WHERE TmaxUsed >= 37.0
    ),
    HeatWaves AS (
        SELECT
            LocationCode,
            MIN(DateKey) AS EventStartDateKey,
            MAX(DateKey) AS EventEndDateKey,
            MIN(FullDate) AS StartDate,
            MAX(FullDate) AS EndDate,
            COUNT(*) AS EventDays,
            MAX(TmaxUsed) AS MaxTemp_C
        FROM HotDays
        GROUP BY LocationCode, GrpKey
        HAVING COUNT(*) >= 3
    ),
    HeatEvents AS (
        SELECT
            w.EventStartDateKey,
            w.EventEndDateKey,
            @AsOfDateKey AS DetectedDateKey,
            CASE WHEN w.EndDate >= DATEADD(DAY, -1, @AsOfDate) THEN 19000101 ELSE w.EventEndDateKey END AS ClosedDateKey,
            c.ContractKey,
            l.LocationKey,
            'NANG' AS EventType,
            w.EventDays,
            CAST(NULL AS DECIMAL(8,2)) AS ConfirmedRain_mm,
            w.MaxTemp_C,
            CASE WHEN w.EndDate >= DATEADD(DAY, -1, @AsOfDate) THEN N'Đang theo dõi' ELSE N'Đã kích hoạt' END AS Status,
            c.ContractNo AS ContractNo_DD,
            c.SumInsured_VND,
            YEAR(w.StartDate) AS EventYear
        FROM HeatWaves w
        JOIN core.DimLocation l
          ON l.LocationCode = w.LocationCode
         AND w.StartDate >= l.EffectiveDate AND w.StartDate < l.ExpiryDate
        JOIN core.DimContract c
          ON c.LocationCode = w.LocationCode
         AND c.ProductType = 'NANG'
         AND w.StartDate BETWEEN c.ContractStartDate AND c.ContractEndDate
         AND w.StartDate >= c.EffectiveDate AND w.StartDate < c.ExpiryDate
    ),
    AllEvents AS (
        SELECT * FROM RainEvents
        UNION ALL
        SELECT * FROM HeatEvents
    ),
    WithTier AS (
        SELECT
            e.*,
            ISNULL(t.PayoutTierKey, -1) AS PayoutTierKey,
            ISNULL(t.PayoutRate, 0.0000) AS PayoutRate,
            CAST(ROUND(ISNULL(t.PayoutRate, 0.0000) * e.SumInsured_VND, 0) AS DECIMAL(18,0)) AS RawPayout_VND
        FROM AllEvents e
        LEFT JOIN core.DimPayoutTier t
          ON t.ProductType = e.EventType
         AND (
               (e.EventType = 'MUA'  AND e.ConfirmedRain_mm IS NOT NULL
                                     AND e.ConfirmedRain_mm > t.LowerBound
                                     AND (t.UpperBound IS NULL OR e.ConfirmedRain_mm <= t.UpperBound))
            OR (e.EventType = 'NANG' AND e.EventDays >= t.LowerBound
                                     AND (t.UpperBound IS NULL OR e.EventDays <= t.UpperBound))
         )
    ),
    -- Ap tran 100% SumInsured theo ContractNo va nam duong lich
    WithCap AS (
        SELECT
            wt.*,
            SUM(wt.RawPayout_VND) OVER (
                PARTITION BY wt.ContractNo_DD, wt.EventYear
                ORDER BY wt.EventStartDateKey, wt.EventType
                ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW
            ) AS CumRaw_VND
        FROM WithTier wt
    ),
    FinalEvents AS (
        SELECT
            EventStartDateKey, EventEndDateKey, DetectedDateKey, ClosedDateKey,
            ContractKey, LocationKey, PayoutTierKey, EventType, EventDays,
            ConfirmedRain_mm, MaxTemp_C, PayoutRate,
            CASE
                WHEN RawPayout_VND = 0 THEN 0
                WHEN CumRaw_VND <= SumInsured_VND THEN RawPayout_VND
                WHEN (CumRaw_VND - RawPayout_VND) >= SumInsured_VND THEN 0
                ELSE SumInsured_VND - (CumRaw_VND - RawPayout_VND)
            END AS PayoutAmount_VND,
            Status,
            ContractNo_DD
        FROM WithCap
    )
    MERGE core.FactPayoutEvent AS tgt
    USING FinalEvents AS src
       ON tgt.ContractKey       = src.ContractKey
      AND tgt.EventType         = src.EventType
      AND tgt.EventStartDateKey = src.EventStartDateKey
    WHEN MATCHED AND (
        tgt.EventEndDateKey   <> src.EventEndDateKey OR
        tgt.ClosedDateKey     <> src.ClosedDateKey OR
        tgt.PayoutTierKey     <> src.PayoutTierKey OR
        tgt.EventDays         <> src.EventDays OR
        ISNULL(tgt.ConfirmedRain_mm, -1) <> ISNULL(src.ConfirmedRain_mm, -1) OR
        ISNULL(tgt.MaxTemp_C, -999)      <> ISNULL(src.MaxTemp_C, -999) OR
        tgt.PayoutRate        <> src.PayoutRate OR
        tgt.PayoutAmount_VND  <> src.PayoutAmount_VND OR
        tgt.Status            <> src.Status
    ) THEN
        UPDATE SET
            tgt.EventEndDateKey  = src.EventEndDateKey,
            tgt.ClosedDateKey    = src.ClosedDateKey,
            tgt.PayoutTierKey    = src.PayoutTierKey,
            tgt.EventDays        = src.EventDays,
            tgt.ConfirmedRain_mm = src.ConfirmedRain_mm,
            tgt.MaxTemp_C        = src.MaxTemp_C,
            tgt.PayoutRate       = src.PayoutRate,
            tgt.PayoutAmount_VND = src.PayoutAmount_VND,
            tgt.Status           = src.Status,
            tgt.UpdatedAt        = SYSUTCDATETIME()
    WHEN NOT MATCHED THEN
        INSERT (
            EventStartDateKey, EventEndDateKey, DetectedDateKey, ClosedDateKey,
            ContractKey, LocationKey, PayoutTierKey, EventType, EventDays,
            ConfirmedRain_mm, MaxTemp_C, PayoutRate, PayoutAmount_VND, Status, ContractNo_DD, UpdatedAt
        )
        VALUES (
            src.EventStartDateKey, src.EventEndDateKey, src.DetectedDateKey, src.ClosedDateKey,
            src.ContractKey, src.LocationKey, src.PayoutTierKey, src.EventType, src.EventDays,
            src.ConfirmedRain_mm, src.MaxTemp_C, src.PayoutRate, src.PayoutAmount_VND, src.Status, src.ContractNo_DD, SYSUTCDATETIME()
        );
END;
GO

/* ============================================================================
   9. [NANG CAO - MA TRAN #22] THU TUC NAP FactContractCoverage (Factless Fact)
   ============================================================================ */
IF OBJECT_ID(N'etl.usp_RecalcContractCoverage', N'P') IS NOT NULL
    DROP PROCEDURE etl.usp_RecalcContractCoverage;
GO
CREATE PROCEDURE etl.usp_RecalcContractCoverage
    @FromDate DATE = '2024-01-01',
    @ToDate   DATE = '2026-12-31'
AS
BEGIN
    SET NOCOUNT ON;
    INSERT INTO core.FactContractCoverage (DateKey, ContractKey, LocationKey)
    SELECT d.DateKey, c.ContractKey, l.LocationKey
    FROM core.DimDate d
    JOIN core.DimContract c
      ON d.FullDate BETWEEN c.ContractStartDate AND c.ContractEndDate
     AND d.FullDate >= c.EffectiveDate AND d.FullDate < c.ExpiryDate
     AND c.ContractKey <> -1
    JOIN core.DimLocation l
      ON l.LocationCode = c.LocationCode
     AND d.FullDate >= l.EffectiveDate AND d.FullDate < l.ExpiryDate
    WHERE d.FullDate BETWEEN @FromDate AND @ToDate
      AND NOT EXISTS (
          SELECT 1 FROM core.FactContractCoverage x
          WHERE x.DateKey = d.DateKey AND x.ContractKey = c.ContractKey AND x.LocationKey = l.LocationKey
      );
END;
GO

/* ============================================================================
   10. THU TUC CAP NHAT MOC NUOC (etl.Watermark) - CHI TINH GIO CO DU LIEU THAT
   Muc dich: Dam bao khong bo sot gio -999 cua NASA POWER va chi tien moc nuoc
             khi lo ETL thanh cong (Lop 4 & Lop 5 chong nap trung).
   ============================================================================ */
IF OBJECT_ID(N'etl.usp_UpdateWatermark', N'P') IS NOT NULL
    DROP PROCEDURE etl.usp_UpdateWatermark;
GO
CREATE PROCEDURE etl.usp_UpdateWatermark
    @BatchId BIGINT = NULL
AS
BEGIN
    SET NOCOUNT ON;

    ;WITH LatestValid AS (
        SELECT
            s.SourceCode,
            l.LocationCode,
            MAX(f.ObservationUtc) AS MaxValidUtc
        FROM core.FactWeatherHourly f
        JOIN core.DimSource s   ON s.SourceKey = f.SourceKey
        JOIN core.DimLocation l ON l.LocationKey = f.LocationKey
        WHERE f.Temperature_C IS NOT NULL OR f.Precip_mm IS NOT NULL
        GROUP BY s.SourceCode, l.LocationCode
    )
    UPDATE w
    SET w.LastDataUtc        = CASE WHEN mx.MaxValidUtc > w.LastDataUtc THEN mx.MaxValidUtc ELSE w.LastDataUtc END,
        w.LastSuccessBatchId = COALESCE(@BatchId, w.LastSuccessBatchId),
        w.UpdatedAt          = SYSUTCDATETIME()
    FROM etl.Watermark w
    CROSS APPLY (
        SELECT MAX(v.MaxValidUtc) AS MaxValidUtc
        FROM LatestValid v
        WHERE v.SourceCode = CASE WHEN w.SourceCode = 'AWC' THEN 'METAR' ELSE w.SourceCode END
          AND (v.LocationCode = w.LocationCode OR w.LocationCode = 'VVCI')
    ) mx
    WHERE mx.MaxValidUtc IS NOT NULL;
END;
GO

PRINT N'[04_etl.sql] Da tao 4 bang dieu khien ETL, 7 bang staging va cac thu tuc nap idempotent thanh cong.';
GO
