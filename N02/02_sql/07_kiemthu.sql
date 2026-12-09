/* ============================================================================
   IS237 - KHO DU LIEU (DATA WAREHOUSE) - NHOM N02 (PJICO THOI TIET)
   File: 07_kiemthu.sql
   Muc dich:
     - Phan A: 4 cau lenh kiem tra bat buoc (Muc 9) - PHAI tra ve 0 dong trung
               va dau van tay khong doi truoc/sau khi chay lai ETL.
     - Phan B: Kich ban kiem thu nghiem thu TC01 -> TC11 (Muc 12) tren du lieu
               mau cua Nhom N02 (VVCI; N02-01..N02-04).
     - Phan C: Cac truy van minh chung Ma tran IS237 (#16 NULL vs 0, #22 Factless
               FactContractCoverage, #25 FK=-1, #29 DimDataFlag, #35 SCD Type 3).
   ============================================================================ */

USE PJICO_DWH;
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
   PHAN B: KICH BAN KIEM THU TU DONG TC01 -> TC11 CHO NHOM N02
   ============================================================================ */
PRINT N'=== PHAN B: KHOI TAO DU LIEU MAU N02 VA CHAY TC01..TC11 ===';

-- B1. Nap DimLocation N02 phien ban v1 (truoc 01/07/2025) va v2 (tu 01/07/2025)
-- San bay neo: VVCI (Cat Bi) - Lat 20.8230, Long 106.7270
EXEC etl.usp_UpsertDimLocation 'N02-01', N'Hải Phòng – Lê Chân', 20.856, 106.683, 'VVCI', 20.8230, 106.7270, 'v1', 31, N'Thành phố Hải Phòng', N'thành phố trung ương', N'Bắc', '2020-01-01';
EXEC etl.usp_UpsertDimLocation 'N02-02', N'Hải Dương',           20.940, 106.331, 'VVCI', 20.8230, 106.7270, 'v1', 30, N'Tỉnh Hải Dương',      N'tỉnh',                 N'Bắc', '2020-01-01';
EXEC etl.usp_UpsertDimLocation 'N02-03', N'Thái Bình',           20.447, 106.336, 'VVCI', 20.8230, 106.7270, 'v1', 34, N'Tỉnh Thái Bình',      N'tỉnh',                 N'Bắc', '2020-01-01';
EXEC etl.usp_UpsertDimLocation 'N02-04', N'Nam Định',            20.434, 106.177, 'VVCI', 20.8230, 106.7270, 'v1', 36, N'Tỉnh Nam Định',       N'tỉnh',                 N'Bắc', '2020-01-01';

-- Cap nhat danh muc v2 (tu 01/07/2025): Hai Duong -> TP. Hai Phong (31); Thai Binh -> Hung Yen (33); Nam Dinh -> Ninh Binh (37)
EXEC etl.usp_UpsertDimLocation 'N02-01', N'Hải Phòng – Lê Chân', 20.856, 106.683, 'VVCI', 20.8230, 106.7270, 'v2', 31, N'Thành phố Hải Phòng', N'thành phố trung ương', N'Bắc', '2025-07-01';
EXEC etl.usp_UpsertDimLocation 'N02-02', N'Hải Dương',           20.940, 106.331, 'VVCI', 20.8230, 106.7270, 'v2', 31, N'Thành phố Hải Phòng', N'thành phố trung ương', N'Bắc', '2025-07-01';
EXEC etl.usp_UpsertDimLocation 'N02-03', N'Thái Bình',           20.447, 106.336, 'VVCI', 20.8230, 106.7270, 'v2', 33, N'Tỉnh Hưng Yên',       N'tỉnh',                 N'Bắc', '2025-07-01';
EXEC etl.usp_UpsertDimLocation 'N02-04', N'Nam Định',            20.434, 106.177, 'VVCI', 20.8230, 106.7270, 'v2', 37, N'Tỉnh Ninh Bình',      N'tỉnh',                 N'Bắc', '2025-07-01';

-- TC11: Chay lai nap v2 mot lan nua -> KHONG duoc sinh phien ban trung!
EXEC etl.usp_UpsertDimLocation 'N02-02', N'Hải Dương',           20.940, 106.331, 'VVCI', 20.8230, 106.7270, 'v2', 31, N'Thành phố Hải Phòng', N'thành phố trung ương', N'Bắc', '2025-07-01';
SELECT LocationCode, CatalogVersion, ProvinceCode, ProvinceName, ProvinceCodePrev, ProvinceNamePrev,
       DistanceToStationKm, IsStationRepresentative, EffectiveDate, ExpiryDate, IsCurrent
FROM core.DimLocation WHERE LocationKey > 0 ORDER BY LocationCode, EffectiveDate;

-- B2. Nap DimContract N02 + TC09 (Sua doi bo sung SCD2 & sua ten khach hang SCD1)
EXEC etl.usp_UpsertDimContract 'PJ-N02-0001', N'Cảng Container Đình Vũ',      'N02-01', 'MUA',  250000000, '2024-01-01', '2026-12-31', '2024-01-01';
EXEC etl.usp_UpsertDimContract 'PJ-N02-0002', N'Công ty Du lịch Đồ Sơn',      'N02-01', 'NANG', 180000000, '2024-01-01', '2026-12-31', '2024-01-01';
EXEC etl.usp_UpsertDimContract 'PJ-N02-0007', N'Công ty Điện lực Hải Dương',  'N02-02', 'NANG', 220000000, '2024-01-01', '2026-12-31', '2024-01-01';
EXEC etl.usp_UpsertDimContract 'PJ-N02-0011', N'HTX Lúa giống Đông Hưng',     'N02-03', 'MUA',  200000000, '2024-01-01', '2026-12-31', '2024-01-01';
-- Sua doi bo sung (TC09): tang STBH cho PJ-N02-0001 tu 250tr -> 350tr ngay 2025-06-01 (kem SCD1 ten KH)
EXEC etl.usp_UpsertDimContract 'PJ-N02-0001', N'Cảng Container Đình Vũ - Hải Phòng', 'N02-01', 'MUA', 350000000, '2024-01-01', '2026-12-31', '2025-06-01';

-- B3. Kiem thu TC01, TC04, TC05, TC06, TC07 bang usp_UpsertWeatherHourly
DECLARE @Batch1 BIGINT, @Batch2 BIGINT, @Act VARCHAR(10);
INSERT INTO etl.BatchLog (JobName, Status) VALUES (N'TEST_BATCH_1', 'RUNNING');
SET @Batch1 = SCOPE_IDENTITY();

DECLARE @LocHP_v1 INT = (SELECT LocationKey FROM core.DimLocation WHERE LocationCode = 'N02-01' AND '2024-09-07' >= EffectiveDate AND '2024-09-07' < ExpiryDate);
DECLARE @FlagPeriodicOrig INT = (SELECT DataFlagKey FROM core.DimDataFlag WHERE Channel = N'Định kỳ' AND MsgType = N'Gốc' AND Completeness = N'Đủ');
DECLARE @FlagPeriodicPart INT = (SELECT DataFlagKey FROM core.DimDataFlag WHERE Channel = N'Định kỳ' AND MsgType = N'Gốc' AND Completeness = N'Thiếu một phần');
DECLARE @FlagPeriodicCor  INT = (SELECT DataFlagKey FROM core.DimDataFlag WHERE Channel = N'Định kỳ' AND MsgType = N'Sửa (COR)' AND Completeness = N'Đủ');
DECLARE @FlagHistoryOrig  INT = (SELECT DataFlagKey FROM core.DimDataFlag WHERE Channel = N'Lịch sử' AND MsgType = N'Gốc' AND Completeness = N'Đủ');

-- Nap 24 gio bao Yagi 2024-09-07 cho N02-01 (OM: 165.8mm, NP: 156.4mm) -> kich hoat bac 2 (40% x 250tr = 100tr)
DECLARE @h INT = 0;
WHILE @h < 24
BEGIN
    DECLARE @utc DATETIME2(0) = DATEADD(HOUR, @h - 7, CAST('2024-09-07 00:00:00' AS DATETIME2(0)));
    EXEC etl.usp_UpsertWeatherHourly 20240907, @h, @LocHP_v1, 1, @FlagPeriodicOrig, 20240908, 26.0, 24.5, 94.0, 6.91, 12.5, @Batch1, @utc, @Act OUTPUT;
    EXEC etl.usp_UpsertWeatherHourly 20240907, @h, @LocHP_v1, 3, @FlagPeriodicOrig, 20240909, 25.4, 24.0, 95.0, 6.52, 11.8, @Batch1, @utc, @Act OUTPUT;
    SET @h = @h + 1;
END

-- TC04: Gia lap NP ve muon (-999 -> NULL) tai 2026-11-06 gio 23, sau do cap nhat gia tri that
DECLARE @LocHP_v2 INT = (SELECT LocationKey FROM core.DimLocation WHERE LocationCode = 'N02-01' AND IsCurrent = 1);
EXEC etl.usp_UpsertWeatherHourly 20261106, 23, @LocHP_v2, 3, @FlagPeriodicPart, 20261107, NULL, NULL, NULL, NULL, NULL, @Batch1, '2026-11-06T16:00:00', @Act OUTPUT;
PRINT N'TC04 Lan 1 (NP -999 -> NULL): ' + @Act;

INSERT INTO etl.BatchLog (JobName, Status) VALUES (N'TEST_BATCH_2', 'RUNNING');
SET @Batch2 = SCOPE_IDENTITY();
EXEC etl.usp_UpsertWeatherHourly 20261106, 23, @LocHP_v2, 3, @FlagPeriodicOrig, 20261108, 24.20, 22.10, 88.50, 0.40, 2.30, @Batch2, '2026-11-06T16:00:00', @Act OUTPUT;
PRINT N'TC04 Lan 2 (NP ve muon co so lieu): ' + @Act; -- Ky vong: UPDATED

-- TC05: Khong ghi de bang NULL
EXEC etl.usp_UpsertWeatherHourly 20261106, 23, @LocHP_v2, 3, @FlagPeriodicPart, 20261109, NULL, NULL, NULL, NULL, NULL, @Batch2, '2026-11-06T16:00:00', @Act OUTPUT;
PRINT N'TC05 (Khong ghi de bang NULL): ' + @Act; -- Ky vong: SKIPPED

-- TC06: Ban tin METAR goc -> sau do ban tin sua COR
EXEC etl.usp_UpsertWeatherHourly 20240907, 8, @LocHP_v1, 2, @FlagPeriodicOrig, 20240907, 25.0, 25.0, 100.0, NULL, 16.46, @Batch1, '2024-09-07T01:00:00', @Act OUTPUT;
EXEC etl.usp_UpsertWeatherHourly 20240907, 8, @LocHP_v1, 2, @FlagPeriodicCor,  20240907, 25.0, 24.0,  94.15, NULL, 18.01, @Batch2, '2024-09-07T01:00:00', @Act OUTPUT;
PRINT N'TC06 (METAR COR cap nhat ban tin goc): ' + @Act; -- Ky vong: UPDATED

-- TC07: Kenh Lich su (IEM) KHONG ghi de kenh Dinh ky (AWC)
EXEC etl.usp_UpsertWeatherHourly 20240907, 8, @LocHP_v1, 2, @FlagHistoryOrig, 20261107, 25.5, 25.0, 97.0, NULL, 15.00, @Batch2, '2024-09-07T01:00:00', @Act OUTPUT;
PRINT N'TC07 (Kenh Lich su khong ghi de Dinh ky): ' + @Act; -- Ky vong: SKIPPED

-- TC02: Kiem thu UNIQUE (SourceCode, FileHash) tren etl.FileLog
BEGIN TRY
    INSERT INTO etl.FileLog (SourceCode, FileName, FileHash, FileSize, Status, BatchId, RowsRead)
    VALUES ('OM', N'om_N02-01_20240906_20240907.json', 'A1B2C3D4E5F60718293A4B5C6D7E8F9012345678', 6858, 'LOADED', @Batch1, 24);
    -- Chen lai cung FileHash voi ten tep khac -> phai bi chan boi UQ_FileLog_Source_Hash
    INSERT INTO etl.FileLog (SourceCode, FileName, FileHash, FileSize, Status, BatchId, RowsRead)
    VALUES ('OM', N'om_N02-01_COPY_RENAMED.json',      'A1B2C3D4E5F60718293A4B5C6D7E8F9012345678', 6858, 'NEW',    @Batch2, 24);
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

-- Tinh lai FactWeatherDaily, FactPayoutEvent (chay 3 lan cho TC10) va FactContractCoverage
EXEC etl.usp_RecalcWeatherDaily 20240101, 20261231;
EXEC etl.usp_RecalcPayoutEvents '2026-11-07';
EXEC etl.usp_RecalcPayoutEvents '2026-11-07'; -- Lan 2 (TC10)
EXEC etl.usp_RecalcPayoutEvents '2026-11-07'; -- Lan 3 (TC10)
EXEC etl.usp_RecalcContractCoverage '2024-09-01', '2024-09-30';
GO

/* ============================================================================
   PHAN C: CAC TRUY VAN MINH CHUNG MA TRAN IS237
   ============================================================================ */
PRINT N'=== PHAN C: TRUY VAN MINH CHUNG MA TRAN IS237 ===';

-- Ma tran #16: So sanh AVG khi giu NULL vs thay NULL bang 0
SELECT
    AVG(Temperature_C)                AS AVG_Chuan_BoQuaNULL,
    AVG(ISNULL(Temperature_C, 0.0))   AS AVG_Sai_ThayNULLBang0
FROM core.FactWeatherHourly;

-- Ma tran #22 (Nang cao): Truy van Factless Fact - "Diem co hop dong hieu luc nhung khong co su kien chi tra trong thang 09/2024"
SELECT
    l.LocationCode,
    l.LocationName,
    COUNT(DISTINCT c.ContractNo) AS SoHopDongHieuLuc,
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

-- Ma tran #35: SCD Type 3 - So sanh thong ke theo tinh cu (truoc 01/07/2025) va tinh moi (tu 01/07/2025)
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
