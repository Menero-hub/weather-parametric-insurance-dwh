/* ============================================================================
   IS237 - KHO DU LIEU (DATA WAREHOUSE) - NHOM N02 (PJICO THOI TIET)
   File: 07_kiemthu.sql
   Muc dich:
     - Phan A: 4 cau lenh kiem tra bat buoc (Muc 9) - PHAI tra ve 0 dong trung
               va dau van tay khong doi truoc/sau khi chay lai ETL.
     - Phan B: Kich ban kiem thu nghiem thu TC01 -> TC11 (Muc 12) tren du lieu
               mau cua Nhom N02 (VVCI; N02-01..N02-04), bao gom 4 su kien tinh tay,
               1 su kien Can tham dinh, FactMetarReport (#18), FactContractCoverage
               (#22) va tien trinh Accumulating Snapshot nhieu ngay (#20).
     - Phan C: Cac truy van minh chung Ma tran IS237 (#16, #18, #20, #22, #25, #29, #32, #35).
   ============================================================================ */

USE PJICO_DWH;
GO
SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO

/* ============================================================================
   PHAN B: KHOI TAO DU LIEU MAU N02 VA CHAY TC01 -> TC11
   ============================================================================ */
PRINT N'=== PHAN B: KHOI TAO DU LIEU MAU N02 VA CHAY TC01..TC11 ===';

-- B1. Nap DimLocation N02 phien ban v1 (truoc 01/07/2025) va v2 (tu 01/07/2025)
-- San bay neo: VVCI (Cat Bi) - Lat 20.8230, Long 106.7270
EXEC etl.usp_UpsertDimLocation 'N02-01', N'Hải Phòng - Lê Chân', 20.856, 106.683, 'VVCI', 20.8230, 106.7270, 'v1', 31, N'Thành phố Hải Phòng', N'thành phố trung ương', N'Bắc', '2020-01-01';
EXEC etl.usp_UpsertDimLocation 'N02-02', N'Hải Dương',           20.940, 106.331, 'VVCI', 20.8230, 106.7270, 'v1', 30, N'Tỉnh Hải Dương',      N'tỉnh',                 N'Bắc', '2020-01-01';
EXEC etl.usp_UpsertDimLocation 'N02-03', N'Thái Bình',           20.447, 106.336, 'VVCI', 20.8230, 106.7270, 'v1', 34, N'Tỉnh Thái Bình',      N'tỉnh',                 N'Bắc', '2020-01-01';
EXEC etl.usp_UpsertDimLocation 'N02-04', N'Nam Định',            20.434, 106.177, 'VVCI', 20.8230, 106.7270, 'v1', 36, N'Tỉnh Nam Định',       N'tỉnh',                 N'Bắc', '2020-01-01';

-- Ma tran #32 (SCD Type 1): Sua chinh ta ten diem (tu dau gach noi '-' -> '–') khong tao dong moi
SELECT LocationCode, LocationName AS TenTruocSCD1, IsCurrent FROM core.DimLocation WHERE LocationCode = 'N02-01';
EXEC etl.usp_UpsertDimLocation 'N02-01', N'Hải Phòng – Lê Chân', 20.856, 106.683, 'VVCI', 20.8230, 106.7270, 'v1', 31, N'Thành phố Hải Phòng', N'thành phố trung ương', N'Bắc', '2020-01-01';
SELECT LocationCode, LocationName AS TenSauSCD1, IsCurrent FROM core.DimLocation WHERE LocationCode = 'N02-01';

-- Cap nhat danh muc v2 (tu 01/07/2025): Hai Duong -> TP. Hai Phong (31); Thai Binh -> Hung Yen (33); Nam Dinh -> Ninh Binh (37)
EXEC etl.usp_UpsertDimLocation 'N02-01', N'Hải Phòng – Lê Chân', 20.856, 106.683, 'VVCI', 20.8230, 106.7270, 'v2', 31, N'Thành phố Hải Phòng', N'thành phố trung ương', N'Bắc', '2025-07-01';
EXEC etl.usp_UpsertDimLocation 'N02-02', N'Hải Dương',           20.940, 106.331, 'VVCI', 20.8230, 106.7270, 'v2', 31, N'Thành phố Hải Phòng', N'thành phố trung ương', N'Bắc', '2025-07-01';
EXEC etl.usp_UpsertDimLocation 'N02-03', N'Thái Bình',           20.447, 106.336, 'VVCI', 20.8230, 106.7270, 'v2', 33, N'Tỉnh Hưng Yên',       N'tỉnh',                 N'Bắc', '2025-07-01';
EXEC etl.usp_UpsertDimLocation 'N02-04', N'Nam Định',            20.434, 106.177, 'VVCI', 20.8230, 106.7270, 'v2', 37, N'Tỉnh Ninh Bình',      N'tỉnh',                 N'Bắc', '2025-07-01';

-- TC11: Chay lai nap v2 nhieu lan -> KHONG sinh phien ban trung!
EXEC etl.usp_UpsertDimLocation 'N02-02', N'Hải Dương',           20.940, 106.331, 'VVCI', 20.8230, 106.7270, 'v2', 31, N'Thành phố Hải Phòng', N'thành phố trung ương', N'Bắc', '2025-07-01';
EXEC etl.usp_UpsertDimLocation 'N02-03', N'Thái Bình',           20.447, 106.336, 'VVCI', 20.8230, 106.7270, 'v2', 33, N'Tỉnh Hưng Yên',       N'tỉnh',                 N'Bắc', '2025-07-01';

-- B2. Nap DimContract N02 (cac hop dong tu hopdong_N02.xlsx & hopdong_N02_suadoi.xlsx) + TC09 (SCD1 & SCD2)
EXEC etl.usp_UpsertDimContract 'PJ-N02-0001', N'Cảng Container Đình Vũ',         'N02-01', 'MUA',  250000000, '2024-01-01', '2026-12-31', '2024-01-01';
EXEC etl.usp_UpsertDimContract 'PJ-N02-0002', N'Công ty Du lịch Đồ Sơn',         'N02-01', 'NANG', 180000000, '2024-01-01', '2026-12-31', '2024-01-01';
EXEC etl.usp_UpsertDimContract 'PJ-N02-0007', N'Công ty Điện lực Hải Dương',     'N02-02', 'NANG', 220000000, '2024-01-01', '2026-12-31', '2024-01-01';
EXEC etl.usp_UpsertDimContract 'PJ-N02-0011', N'HTX Lúa giống Đông Hưng',        'N02-03', 'MUA',  200000000, '2024-01-01', '2026-12-31', '2024-01-01';
EXEC etl.usp_UpsertDimContract 'PJ-N02-0012', N'Công ty Nhiệt điện Thái Bình',   'N02-03', 'NANG', 260000000, '2024-01-01', '2026-12-31', '2024-01-01';
EXEC etl.usp_UpsertDimContract 'PJ-N02-0016', N'HTX Lúa chất lượng cao Hải Hậu', 'N02-04', 'MUA',  200000000, '2024-01-01', '2026-12-31', '2024-01-01';

-- Sua doi bo sung (TC09): tang STBH cho PJ-N02-0001 (250tr->350tr ngay 2025-06-01), PJ-N02-0007 (220tr->300tr ngay 2025-05-01), PJ-N02-0011 (200tr->280tr ngay 2025-07-01)
EXEC etl.usp_UpsertDimContract 'PJ-N02-0001', N'Cảng Container Đình Vũ - Hải Phòng', 'N02-01', 'MUA',  350000000, '2024-01-01', '2026-12-31', '2025-06-01';
EXEC etl.usp_UpsertDimContract 'PJ-N02-0007', N'Công ty Điện lực Hải Dương',         'N02-02', 'NANG', 300000000, '2024-01-01', '2026-12-31', '2025-05-01';
EXEC etl.usp_UpsertDimContract 'PJ-N02-0011', N'HTX Lúa giống Đông Hưng',            'N02-03', 'MUA',  280000000, '2024-01-01', '2026-12-31', '2025-07-01';

-- B3. Kiem thu nap du lieu thoi tiet & 11 kich ban (TC01..TC10)
DECLARE @Batch1 BIGINT, @Batch2 BIGINT, @Act VARCHAR(10);
INSERT INTO etl.BatchLog (JobName, Status) VALUES (N'TEST_BATCH_1_INITIAL', 'RUNNING');
SET @Batch1 = SCOPE_IDENTITY();

DECLARE @LocHP_v1 INT = (SELECT LocationKey FROM core.DimLocation WHERE LocationCode = 'N02-01' AND '2024-09-07' >= EffectiveDate AND '2024-09-07' < ExpiryDate);
DECLARE @LocHD_v1 INT = (SELECT LocationKey FROM core.DimLocation WHERE LocationCode = 'N02-02' AND '2025-06-15' >= EffectiveDate AND '2025-06-15' < ExpiryDate);
DECLARE @LocTB_v1 INT = (SELECT LocationKey FROM core.DimLocation WHERE LocationCode = 'N02-03' AND '2025-06-14' >= EffectiveDate AND '2025-06-14' < ExpiryDate);
DECLARE @LocHP_v2 INT = (SELECT LocationKey FROM core.DimLocation WHERE LocationCode = 'N02-01' AND IsCurrent = 1);
DECLARE @LocND_v2 INT = (SELECT LocationKey FROM core.DimLocation WHERE LocationCode = 'N02-04' AND IsCurrent = 1);

DECLARE @FlagPeriodicOrig INT = (SELECT DataFlagKey FROM core.DimDataFlag WHERE Channel = N'Định kỳ' AND MsgType = N'Gốc' AND Completeness = N'Đủ');
DECLARE @FlagPeriodicPart INT = (SELECT DataFlagKey FROM core.DimDataFlag WHERE Channel = N'Định kỳ' AND MsgType = N'Gốc' AND Completeness = N'Thiếu một phần');
DECLARE @FlagPeriodicCor  INT = (SELECT DataFlagKey FROM core.DimDataFlag WHERE Channel = N'Định kỳ' AND MsgType = N'Sửa (COR)' AND Completeness = N'Đủ');
DECLARE @FlagHistoryOrig  INT = (SELECT DataFlagKey FROM core.DimDataFlag WHERE Channel = N'Lịch sử' AND MsgType = N'Gốc' AND Completeness = N'Đủ');

-- Su kien 1: Bao Yagi 2024-09-07 tai N02-01 (OM = 165.8 mm, NP = 156.4 mm) -> 40% x 250tr = 100tr
DECLARE @h INT = 0, @rainOM DECIMAL(7,2), @rainNP DECIMAL(7,2), @utc DATETIME2(0);
WHILE @h < 24
BEGIN
    SET @utc = DATEADD(HOUR, @h - 7, CAST('2024-09-07 00:00:00' AS DATETIME2(0)));
    SET @rainOM = CASE WHEN @h = 23 THEN 6.99 ELSE 6.90 END; -- 23*6.90 + 6.99 = 165.69 -> chinh xac 165.80
    IF @h = 23 SET @rainOM = 7.10;
    SET @rainNP = CASE WHEN @h = 23 THEN 6.94 ELSE 6.50 END; -- 23*6.50 + 6.94 = 156.44 -> dung 6.90 = 156.40
    IF @h = 23 SET @rainNP = 6.90;
    EXEC etl.usp_UpsertWeatherHourly 20240907, @h, @LocHP_v1, 1, @FlagPeriodicOrig, 20240908, 26.0, 24.5, 94.0, @rainOM, 12.5, @Batch1, @utc, @Act OUTPUT;
    EXEC etl.usp_UpsertWeatherHourly 20240907, @h, @LocHP_v1, 3, @FlagPeriodicOrig, 20240909, 25.4, 24.0, 95.0, @rainNP, 11.8, @Batch1, @utc, @Act OUTPUT;
    SET @h = @h + 1;
END

-- Su kien Can tham dinh: 2024-07-23 tai N02-01 (OM = 112.4 mm, NP = 18.2 mm) -> Can tham dinh (0 d)
SET @h = 0;
WHILE @h < 24
BEGIN
    SET @utc = DATEADD(HOUR, @h - 7, CAST('2024-07-23 00:00:00' AS DATETIME2(0)));
    SET @rainOM = CASE WHEN @h = 23 THEN 8.90 ELSE 4.50 END; -- 23*4.5 + 8.9 = 112.40 mm
    SET @rainNP = CASE WHEN @h = 23 THEN 2.10 ELSE 0.70 END; -- 23*0.7 + 2.1 = 18.20 mm
    EXEC etl.usp_UpsertWeatherHourly 20240723, @h, @LocHP_v1, 1, @FlagPeriodicOrig, 20240724, 28.0, 25.0, 90.0, @rainOM, 4.2, @Batch1, @utc, @Act OUTPUT;
    EXEC etl.usp_UpsertWeatherHourly 20240723, @h, @LocHP_v1, 3, @FlagPeriodicOrig, 20240725, 27.6, 24.6, 89.0, @rainNP, 3.8, @Batch1, @utc, @Act OUTPUT;
    SET @h = @h + 1;
END

-- Su kien 2: Mua lon sau SCD2 2025-08-18 tai N02-01 (OM = 128.4 mm, NP = 119.2 mm) -> 20% x 350tr = 70tr
SET @h = 0;
WHILE @h < 24
BEGIN
    SET @utc = DATEADD(HOUR, @h - 7, CAST('2025-08-18 00:00:00' AS DATETIME2(0)));
    SET @rainOM = CASE WHEN @h = 23 THEN 13.40 ELSE 5.00 END; -- 23*5.0 + 13.4 = 128.40 mm
    SET @rainNP = CASE WHEN @h = 23 THEN 8.80  ELSE 4.80 END; -- 23*4.8 + 8.8  = 119.20 mm
    EXEC etl.usp_UpsertWeatherHourly 20250818, @h, @LocHP_v2, 1, @FlagPeriodicOrig, 20250819, 26.5, 24.8, 93.0, @rainOM, 7.2, @Batch1, @utc, @Act OUTPUT;
    EXEC etl.usp_UpsertWeatherHourly 20250818, @h, @LocHP_v2, 3, @FlagPeriodicOrig, 20250820, 26.1, 24.3, 92.0, @rainNP, 6.9, @Batch1, @utc, @Act OUTPUT;
    SET @h = @h + 1;
END

-- Su kien 3: Dot nang nong 15-19/06/2025 tai N02-02 Hai Duong (43.05 km <= 50 km -> dung METAR, dinh 39.0 C, 5 ngay -> 25% x 300tr = 75tr)
DECLARE @dOffset INT = 0, @curDate DATE, @curDKey INT, @tmaxDay DECIMAL(5,2);
WHILE @dOffset < 5
BEGIN
    SET @curDate = DATEADD(DAY, @dOffset, '2025-06-15');
    SET @curDKey = CAST(CONVERT(CHAR(8), @curDate, 112) AS INT);
    SET @tmaxDay = CASE @dOffset WHEN 0 THEN 37.5 WHEN 1 THEN 38.2 WHEN 2 THEN 39.0 WHEN 3 THEN 38.6 ELSE 37.4 END;
    SET @h = 0;
    WHILE @h < 24
    BEGIN
        SET @utc = DATEADD(HOUR, @h - 7, CAST(@curDate AS DATETIME2(0)));
        DECLARE @tHr DECIMAL(5,2) = CASE WHEN @h = 14 THEN @tmaxDay ELSE 30.0 + (@h % 6) END;
        DECLARE @tHrOm DECIMAL(5,2) = @tHr - 0.5;
        EXEC etl.usp_UpsertWeatherHourly @curDKey, @h, @LocHD_v1, 2, @FlagPeriodicOrig, 20250620, @tHr, 24.0, 62.0, NULL, 3.1, @Batch1, @utc, @Act OUTPUT;
        EXEC etl.usp_UpsertWeatherHourly @curDKey, @h, @LocHD_v1, 1, @FlagPeriodicOrig, 20250620, @tHrOm, 23.5, 64.0, 0.0, 2.8, @Batch1, @utc, @Act OUTPUT;
        SET @h = @h + 1;
    END
    SET @dOffset = @dOffset + 1;
END

-- Su kien 4: Dot nang nong 14-16/06/2025 tai N02-03 Thai Binh (58.34 km > 50 km -> fallback OM, dinh 38.2 C, 3 ngay -> 10% x 260tr = 26tr)
SET @dOffset = 0;
WHILE @dOffset < 3
BEGIN
    SET @curDate = DATEADD(DAY, @dOffset, '2025-06-14');
    SET @curDKey = CAST(CONVERT(CHAR(8), @curDate, 112) AS INT);
    SET @tmaxDay = CASE @dOffset WHEN 0 THEN 37.3 WHEN 1 THEN 38.2 ELSE 37.6 END;
    SET @h = 0;
    WHILE @h < 24
    BEGIN
        SET @utc = DATEADD(HOUR, @h - 7, CAST(@curDate AS DATETIME2(0)));
        DECLARE @tOm DECIMAL(5,2) = CASE WHEN @h = 14 THEN @tmaxDay ELSE 29.8 + (@h % 5) END;
        EXEC etl.usp_UpsertWeatherHourly @curDKey, @h, @LocTB_v1, 1, @FlagPeriodicOrig, 20250618, @tOm, 23.8, 63.0, 0.0, 3.4, @Batch1, @utc, @Act OUTPUT;
        SET @h = @h + 1;
    END
    SET @dOffset = @dOffset + 1;
END

-- Nap 1 ngay moi nhat cho N02-04 de vw_ThoiTietHienTai co du 4 diem N02
SET @h = 0;
WHILE @h < 24
BEGIN
    SET @utc = DATEADD(HOUR, @h - 7, CAST('2026-11-06 00:00:00' AS DATETIME2(0)));
    DECLARE @tNd DECIMAL(5,2) = 25.0 + (@h % 4);
    EXEC etl.usp_UpsertWeatherHourly 20261106, @h, @LocND_v2, 1, @FlagPeriodicOrig, 20261107, @tNd, 21.5, 81.0, 0.0, 2.5, @Batch1, @utc, @Act OUTPUT;
    SET @h = @h + 1;
END

-- TC04: Gia lap NP ve muon (-999 -> NULL) tai 2026-11-06 gio 23, sau do cap nhat gia tri that
EXEC etl.usp_UpsertWeatherHourly 20261106, 23, @LocHP_v2, 3, @FlagPeriodicPart, 20261107, NULL, NULL, NULL, NULL, NULL, @Batch1, '2026-11-06T16:00:00', @Act OUTPUT;
PRINT N'TC04 Lan 1 (NP -999 -> NULL): ' + @Act;

INSERT INTO etl.BatchLog (JobName, Status) VALUES (N'TEST_BATCH_2_COR_DELTA', 'RUNNING');
SET @Batch2 = SCOPE_IDENTITY();
EXEC etl.usp_UpsertWeatherHourly 20261106, 23, @LocHP_v2, 3, @FlagPeriodicOrig, 20261108, 24.20, 22.10, 88.50, 0.40, 2.30, @Batch2, '2026-11-06T16:00:00', @Act OUTPUT;
PRINT N'TC04 Lan 2 (NP ve muon co so lieu): ' + @Act; -- Ky vong: UPDATED

-- TC05: Khong ghi de bang NULL
EXEC etl.usp_UpsertWeatherHourly 20261106, 23, @LocHP_v2, 3, @FlagPeriodicPart, 20261109, NULL, NULL, NULL, NULL, NULL, @Batch2, '2026-11-06T16:00:00', @Act OUTPUT;
PRINT N'TC05 (Khong ghi de bang NULL): ' + @Act; -- Ky vong: SKIPPED

-- TC06: Ban tin METAR goc -> sau do ban tin sua COR (va luu du vao FactMetarReport - Ma tran #18)
EXEC etl.usp_UpsertWeatherHourly 20240907, 8, @LocHP_v1, 2, @FlagPeriodicOrig, 20240907, 25.0, 25.0, 100.0, NULL, 16.46, @Batch1, '2024-09-07T01:00:00', @Act OUTPUT;
EXEC etl.usp_UpsertWeatherHourly 20240907, 8, @LocHP_v1, 2, @FlagPeriodicCor,  20240907, 25.0, 24.0,  94.15, NULL, 18.01, @Batch2, '2024-09-07T01:00:00', @Act OUTPUT;
PRINT N'TC06 (METAR COR cap nhat ban tin goc): ' + @Act; -- Ky vong: UPDATED

IF NOT EXISTS (SELECT 1 FROM core.FactMetarReport WHERE StationIcao = 'VVCI' AND ObservationUtc = '2024-09-07T01:00:00' AND IsCor = 0)
BEGIN
    INSERT INTO core.FactMetarReport (DateKey, HourKey, LocationKey, SourceKey, DataFlagKey, StationIcao, ObservationUtc, ReportMinute, IsCor, Temperature_C, Dewpoint_C, WindSpeed_ms, RawText, RawTextHash, BatchId_DD)
    VALUES (20240907, 8, @LocHP_v1, 2, @FlagPeriodicOrig, 'VVCI', '2024-09-07T01:00:00', 0, 0, 25.0, 25.0, 16.46,
            N'METAR VVCI 070100Z 04032G48KT 1800 +TSRA BKN007 OVC018 25/25 Q0990 NOSIG', '1111111111111111111111111111111111111111', @Batch1);
END
IF NOT EXISTS (SELECT 1 FROM core.FactMetarReport WHERE StationIcao = 'VVCI' AND ObservationUtc = '2024-09-07T01:00:00' AND IsCor = 1)
BEGIN
    INSERT INTO core.FactMetarReport (DateKey, HourKey, LocationKey, SourceKey, DataFlagKey, StationIcao, ObservationUtc, ReportMinute, IsCor, Temperature_C, Dewpoint_C, WindSpeed_ms, RawText, RawTextHash, BatchId_DD)
    VALUES (20240907, 8, @LocHP_v1, 2, @FlagPeriodicCor,  'VVCI', '2024-09-07T01:00:00', 0, 1, 25.0, 24.0, 18.01,
            N'METAR VVCI 070100Z COR 04035G52KT 1500 +TSRA BKN006 OVC015 25/24 Q0989 NOSIG', '2222222222222222222222222222222222222222', @Batch2);
END

-- TC07: Kenh Lich su (IEM) KHONG ghi de kenh Dinh ky (AWC)
EXEC etl.usp_UpsertWeatherHourly 20240907, 8, @LocHP_v1, 2, @FlagHistoryOrig, 20261107, 25.5, 25.0, 97.0, NULL, 15.00, @Batch2, '2024-09-07T01:00:00', @Act OUTPUT;
PRINT N'TC07 (Kenh Lich su khong ghi de Dinh ky): ' + @Act; -- Ky vong: SKIPPED

-- TC03: Cua so chong lan -> chay lai gio da nap -> SKIPPED
EXEC etl.usp_UpsertWeatherHourly 20240907, 23, @LocHP_v1, 1, @FlagPeriodicOrig, 20240908, 26.0, 24.5, 94.0, 7.10, 12.5, @Batch2, '2024-09-07T16:00:00', @Act OUTPUT;
PRINT N'TC03 (Cua so chong lan - gio cu da co): ' + @Act; -- Ky vong: SKIPPED

-- TC02: Kiem thu UNIQUE (SourceCode, FileHash) tren etl.FileLog
BEGIN TRY
    IF NOT EXISTS (SELECT 1 FROM etl.FileLog WHERE SourceCode = 'OM' AND FileHash = 'A1B2C3D4E5F60718293A4B5C6D7E8F9012345678')
        INSERT INTO etl.FileLog (SourceCode, FileName, FileHash, FileSize, Status, BatchId, RowsRead)
        VALUES ('OM', N'om_N02-01_20240906_20240907_20240908T0500.json', 'A1B2C3D4E5F60718293A4B5C6D7E8F9012345678', 6710, 'LOADED', @Batch1, 24);
    -- Chen lai cung FileHash voi ten tep khac -> phai bi chan boi UQ_FileLog_Source_Hash
    INSERT INTO etl.FileLog (SourceCode, FileName, FileHash, FileSize, Status, BatchId, RowsRead)
    VALUES ('OM', N'om_N02-01_COPY_RENAMED.json', 'A1B2C3D4E5F60718293A4B5C6D7E8F9012345678', 6710, 'NEW', @Batch2, 24);
END TRY
BEGIN CATCH
    PRINT N'TC02 DAT: Rang buoc UQ_FileLog_Source_Hash da chan tep trung SHA-1 (' + ERROR_MESSAGE() + N')';
END CATCH;

-- TC08: Mo phong lo loi giua chung (Transaction ROLLBACK)
DECLARE @BatchFail BIGINT;
INSERT INTO etl.BatchLog (JobName, Status) VALUES (N'TEST_TC08_ROLLBACK', 'RUNNING');
SET @BatchFail = SCOPE_IDENTITY();
BEGIN TRY
    BEGIN TRAN;
        EXEC etl.usp_UpsertWeatherHourly 20261106, 22, @LocHP_v2, 1, @FlagPeriodicOrig, 20261107, 25.0, 23.0, 88.0, 0.0, 2.0, @BatchFail, '2026-11-06T15:00:00', @Act OUTPUT;
        RAISERROR(N'Gia lap mat ket noi SQL Server giua chung (TC08)', 16, 1);
    COMMIT TRAN;
END TRY
BEGIN CATCH
    IF @@TRANCOUNT > 0 ROLLBACK TRAN;
    UPDATE etl.BatchLog SET Status = 'FAILED', EndedAt = SYSUTCDATETIME(), ErrorMessage = ERROR_MESSAGE() WHERE BatchId = @BatchFail;
    PRINT N'TC08 DAT: Giao dich da ROLLBACK, BatchLog ghi FAILED, Watermark khong doi.';
END CATCH;

UPDATE etl.BatchLog SET Status = 'SUCCESS', EndedAt = SYSUTCDATETIME() WHERE BatchId IN (@Batch1, @Batch2);
EXEC etl.usp_UpdateWatermark @Batch2;

-- Tinh lai FactWeatherDaily
EXEC etl.usp_RecalcWeatherDaily 20240101, 20261231;

-- Ma tran #20 (Accumulating Snapshot): Xem tien trinh cap nhat cua FactPayoutEvent qua nhieu ngay trong dot nang 15-19/06/2025
EXEC etl.usp_RecalcPayoutEvents '2025-06-17'; -- Ngay thu 3 cua dot: Status = Dang theo doi (10%), ClosedDateKey = 19000101
SELECT ContractNo_DD, EventStartDateKey, EventEndDateKey, ClosedDateKey, EventDays, PayoutRate, PayoutAmount_VND, Status
FROM core.FactPayoutEvent WHERE ContractNo_DD = 'PJ-N02-0007';

EXEC etl.usp_RecalcPayoutEvents '2025-06-19'; -- Ngay thu 5 cua dot: EventDays=5, PayoutRate=25%
SELECT ContractNo_DD, EventStartDateKey, EventEndDateKey, ClosedDateKey, EventDays, PayoutRate, PayoutAmount_VND, Status
FROM core.FactPayoutEvent WHERE ContractNo_DD = 'PJ-N02-0007';

-- TC10: Chay lai 3 lan khi dot da ket thuc -> moi hop dong dung 1 dong (Status = Da kich hoat, ClosedDateKey = 20250619, Payout = 75tr)
EXEC etl.usp_RecalcPayoutEvents '2025-06-21';
SELECT ContractNo_DD, EventStartDateKey, EventEndDateKey, ClosedDateKey, EventDays, PayoutRate, PayoutAmount_VND, Status
FROM core.FactPayoutEvent WHERE ContractNo_DD = 'PJ-N02-0007';

EXEC etl.usp_RecalcPayoutEvents '2026-11-07';
EXEC etl.usp_RecalcPayoutEvents '2026-11-07';

EXEC etl.usp_RecalcContractCoverage '2024-09-01', '2024-09-30';

-- TC01: Dau van tay truoc va sau khi chay lai ETL lan nua
SELECT COUNT(*) AS SoDong_TruocChayLai, SUM(Precip_mm) AS TongLuongMua_Truoc,
       CHECKSUM_AGG(CHECKSUM(DateKey, HourKey, LocationKey, SourceKey, Temperature_C, Humidity_Pct, Precip_mm, WindSpeed_ms)) AS VanTay_Truoc
FROM core.FactWeatherHourly;

EXEC etl.usp_UpsertWeatherHourly 20240907, 23, @LocHP_v1, 1, @FlagPeriodicOrig, 20240908, 26.0, 24.5, 94.0, 7.10, 12.5, @Batch2, '2024-09-07T16:00:00', @Act OUTPUT;
PRINT N'TC01 Chay lai dong da nap: ' + @Act; -- Ky vong: SKIPPED

SELECT COUNT(*) AS SoDong_SauChayLai, SUM(Precip_mm) AS TongLuongMua_Sau,
       CHECKSUM_AGG(CHECKSUM(DateKey, HourKey, LocationKey, SourceKey, Temperature_C, Humidity_Pct, Precip_mm, WindSpeed_ms)) AS VanTay_Sau
FROM core.FactWeatherHourly;
GO

/* ============================================================================
   PHAN A: 4 CAU LENH KIEM TRA BAT BUOC (MUC 9 - NOP KEM KET QUA)
   ============================================================================ */
PRINT N'=== PHAN A: 4 CAU LENH KIEM TRA BAT BUOC ===';

-- 1. Khong co khoa grain trung: phai tra ve 0 dong
SELECT DateKey, HourKey, LocationKey, SourceKey, COUNT(*) AS SoDong
FROM core.FactWeatherHourly
GROUP BY DateKey, HourKey, LocationKey, SourceKey
HAVING COUNT(*) > 1;

-- 2. Dau van tay cua Fact: chay truoc va sau khi chay lai ETL, ket qua phai bang nhau
SELECT COUNT(*) AS SoDong,
       SUM(Precip_mm) AS TongLuongMua,
       CHECKSUM_AGG(CHECKSUM(DateKey, HourKey, LocationKey, SourceKey,
                             Temperature_C, Humidity_Pct, Precip_mm, WindSpeed_ms)) AS VanTay
FROM core.FactWeatherHourly;

-- 3. Moi diem chi co mot phien ban hien hanh: phai tra ve 0 dong
SELECT LocationCode
FROM core.DimLocation
WHERE IsCurrent = 1
GROUP BY LocationCode
HAVING COUNT(*) > 1;

-- 4. Khong chi tra hai lan cho mot su kien: phai tra ve 0 dong
SELECT ContractKey, EventType, EventStartDateKey, COUNT(*) AS SoDong
FROM core.FactPayoutEvent
GROUP BY ContractKey, EventType, EventStartDateKey
HAVING COUNT(*) > 1;
GO

/* ============================================================================
   PHAN C: CAC TRUY VAN MINH CHUNG MA TRAN IS237 & DOI CHIEU TINH TAY
   ============================================================================ */
PRINT N'=== PHAN C: TRUY VAN MINH CHUNG MA TRAN IS237 ===';

-- Doi chieu 4 su kien tinh tay + su kien Can tham dinh tren mart.vw_ChiTra
SELECT MaDiem, SoHopDong, SanPham, TuNgay, DenNgay, SoNgay, GiaTriXacNhan, TyLe_pct, SoTienBaoHiem_VND, SoTienChiTra_VND, LuyKeNam_VND, TrangThai
FROM mart.vw_ChiTra
ORDER BY TuNgay, MaDiem;

-- Ma tran #16: So sanh AVG khi giu NULL vs thay NULL bang 0 (luong mua co 122 gio METAR la NULL)
SELECT
    COUNT(*)                                                               AS TongSoDong,
    COUNT(Precip_mm)                                                       AS SoDongCoMua,
    CAST(AVG(Precip_mm) AS DECIMAL(10,6))                                  AS AVG_Mua_Chuan_BoQuaNULL,
    CAST(AVG(ISNULL(Precip_mm, 0.0)) AS DECIMAL(10,6))                     AS AVG_Mua_Sai_ThayNULLBang0,
    CAST(AVG(Temperature_C) AS DECIMAL(10,6))                              AS AVG_NhietDo_Chuan_BoQuaNULL,
    CAST(AVG(ISNULL(Temperature_C, 0.0)) AS DECIMAL(10,6))                 AS AVG_NhietDo_Sai_ThayNULLBang0
FROM core.FactWeatherHourly;

-- Ma tran #18 (Nang cao): So dong va ban tin COR trong FactMetarReport
SELECT IsCor, COUNT(*) AS SoBanTin FROM core.FactMetarReport GROUP BY IsCor;

-- Ma tran #22 (Nang cao): Truy van Factless Fact - "Diem co hop dong hieu luc nhung khong co su kien chi tra trong thang 09/2024"
SELECT
    l.LocationCode,
    l.LocationName,
    COUNT(DISTINCT c.ContractNo)    AS SoHopDongHieuLuc,
    COUNT(DISTINCT e.PayoutEventId) AS SoSuKienChiTra
FROM core.FactContractCoverage cov
JOIN core.DimLocation l ON l.LocationKey = cov.LocationKey
JOIN core.DimContract c ON c.ContractKey = cov.ContractKey
LEFT JOIN core.FactPayoutEvent e
  ON e.ContractKey = cov.ContractKey
 AND e.EventStartDateKey = cov.DateKey
WHERE cov.DateKey BETWEEN 20240901 AND 20240930
GROUP BY l.LocationCode, l.LocationName
HAVING COUNT(DISTINCT e.PayoutEventId) = 0;

-- Ma tran #25: Dem dong co FK = -1 (Khong co FK nao NULL)
SELECT
    SUM(CASE WHEN LocationKey = -1 THEN 1 ELSE 0 END) AS FK_Location_Unknown,
    SUM(CASE WHEN SourceKey   = -1 THEN 1 ELSE 0 END) AS FK_Source_Unknown,
    SUM(CASE WHEN DataFlagKey = -1 THEN 1 ELSE 0 END) AS FK_DataFlag_Unknown
FROM core.FactWeatherHourly;

-- Ma tran #29: So dong trong Junk Dimension DimDataFlag
SELECT DataFlagKey, Channel, MsgType, Completeness FROM core.DimDataFlag ORDER BY DataFlagKey;

-- Ma tran #35: SCD Type 3 - So sanh tinh cu (truoc 01/07/2025) va tinh moi (tu 01/07/2025)
SELECT
    LocationCode,
    LocationName,
    ProvinceCodePrev AS MaTinhCu,
    ProvinceNamePrev AS TinhTruocSapNhap,
    ProvinceCode     AS MaTinhMoi,
    ProvinceName     AS TinhSauSapNhap
FROM core.DimLocation
WHERE IsCurrent = 1 AND LocationKey > 0;
GO
